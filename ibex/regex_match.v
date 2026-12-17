module ibex

import encoding.utf8

// String positions inside a Unicode pattern count scalar values. Otherwise
// the matcher visits each UTF-16 code unit. Map back to bytes only for output.
struct RxInput {
	re    &RegexProgram
	text  string
	chars []rune
	bytes []int
	units []int
mut:
	budget int = 4_000_000
}

struct RxMatch {
	start int = -1
	end   int
	slots []int
}

struct RxChoice {
	pc    int
	pos   int
	slots []int
}

fn rx_characters(s string, unicode bool) []rune {
	mut chars := []rune{cap: s.len}
	for pos := 0; pos < s.len; {
		lone := wtf8_surrogate_at(s, pos)
		if lone >= 0 {
			chars << rune(lone)
			pos += 3
			continue
		}
		r, width := utf8.decode_rune_at(s, pos)
		pos += width
		if r <= 0xffff || unicode {
			chars << r
		} else {
			chars << rune(0xd800 + ((r - 0x10000) >> 10))
			chars << rune(0xdc00 + ((r - 0x10000) & 0x3ff))
		}
	}
	return chars
}

fn (mut vm Machine) rx_input(re &RegexProgram, s string) !RxInput {
	if s.len > 1_048_576 { return error('RangeError: regular expression input exceeds 1 MiB') }
	vm.charge(128 + s.len * 24)!
	chars := rx_characters(s, re.unicode)
	mut bytes := []int{len: chars.len + 1}
	mut units := []int{len: chars.len + 1}
	mut low_half := false
	for i, c in chars {
		units[i + 1] = units[i] + if c > 0xffff { 2 } else { 1 }
		mut width := c.length_in_bytes()
		if low_half {
			width = 0
			low_half = false
		} else if c >= 0xd800 && c <= 0xdfff {
			low_half = wtf8_surrogate_at(s, bytes[i]) < 0
			width = if low_half { 4 } else { 3 }
		}
		bytes[i + 1] = bytes[i] + width
		if width < 0 || bytes[i + 1] > s.len {
			return error('TypeError: invalid UTF-8 regular expression input')
		}
	}
	return RxInput{ re: re, text: s, chars: chars, bytes: bytes, units: units }
}

// A legacy (non-Unicode) match can start or end inside a surrogate pair.
// Keep whole scalars in UTF-8 and expose only the cut boundary units as WTF-8.
fn (mut vm Machine) rx_slice(input &RxInput, lo int, hi int) !string {
	if lo >= hi { return '' }
	left, right := input.bytes[lo], input.bytes[hi]
	split_left := input.bytes[lo + 1] == left
	split_right := hi < input.chars.len && input.bytes[hi + 1] == right
	vm.charge(right - left + if split_left { 3 } else { 0 })!
	if !split_left && !split_right { return input.text[left..right] }
	before := if split_left { wtf8_scalar(int(input.chars[lo])) } else { '' }
	after := if split_right { wtf8_scalar(int(input.chars[hi - 1])) } else { '' }
	end := if split_right { right - 4 } else { right }
	return before + input.text[left..end] + after
}

fn (input &RxInput) offset(n int) int {
	if n > input.units.last() { return input.chars.len + 1 }
	mut lo, mut hi := 0, input.chars.len
	for lo < hi {
		mid := (lo + hi + 1) / 2
		if input.units[mid] <= n {
			lo = mid
		} else {
			hi = mid - 1
		}
	}
	return lo
}

fn rx_line(r rune) bool {
	return r in [`\n`, `\r`, 0x2028, 0x2029]
}

fn rx_word(c rune, unicode_fold bool) bool {
	return (c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`) || (c >= `0` && c <= `9`) || c == `_` || (unicode_fold && c in [
		0x17f,
		0x212a,
	])
}

fn rx_space(c rune) bool {
	return (c >= 9 && c <= 13) || (c >= 0x2000 && c <= 0x200a) || c in [32, 0xa0, 0x1680, 0x2028,
		0x2029, 0x202f, 0x205f, 0x3000, 0xfeff]
}

fn (re &RegexProgram) fold(c rune) rune {
	if !re.ignore_case || (c >= 0xd800 && c <= 0xdfff) { return c }
	if re.unicode {
		if c == 0x17f { return `s` }
		if c == 0x3c2 { return 0x3c3 }
		return c.to_lower()
	}
	upper := c.to_upper()
	return if c >= 128 && upper < 128 { c } else { upper }
}

fn (re &RegexProgram) includes_char(r RxRange, c rune) bool {
	match r.category {
		`p`, `P` { return r.property.accepts(c) != (r.category == `P`) }
		`d`, `D` { return (c >= `0` && c <= `9`) != (r.category == `D`) }
		`w`, `W` { return rx_word(c, re.unicode && re.ignore_case) != (r.category == `W`) }
		`s`, `S` { return rx_space(c) != (r.category == `S`) }
		else {}
	}
	if c >= r.lo && c <= r.hi { return true }
	if !re.ignore_case { return false }
	f := re.fold(c)
	if f >= r.lo && f <= r.hi { return true }
	other := if re.unicode { f.to_upper() } else { f.to_lower() }
	return other >= r.lo && other <= r.hi && f == re.fold(other)
}

fn (mut vm Machine) rx_step(mut input RxInput) ! {
	if input.budget <= 0 { return error('RangeError: regular expression work limit exceeded') }
	input.budget--
	vm.step()!
}

fn (mut vm Machine) rx_find(mut input RxInput, start int, sticky bool) !RxMatch {
	re := input.re
	n := 2 * (re.groups + re.repeats)
	vm.charge(n * 8)!
	initial := []int{len: n, init: -1}
	for i := start; i <= input.chars.len; i++ {
		hit := vm.rx_run(mut input, re.entry, i, false, initial)!
		if hit.start >= 0 || sticky { return hit }
	}
	return RxMatch{}
}

// Explicit snapshots retain the capture and quantifier registers at each
// alternative. Only nested lookarounds recurse, bounded by the parser depth.
// Every branch charges its storage and every instruction consumes VM fuel.
fn (mut vm Machine) rx_run(mut input RxInput, entry int, start int, reverse bool, initial []int) !RxMatch {
	re := input.re
	vm.charge(initial.len * 8)!
	mut slots := initial.clone()
	mut choices := []RxChoice{}
	mut pc, mut pos := entry, start
	n := input.chars.len
	for pc >= 0 && pc < re.code.len {
		vm.rx_step(mut input)!
		op := re.code[pc]
		mut next := op.next
		mut backup := -1
		mut failed := false
		offset := 2 * (re.groups + op.slot)
		match op.kind {
			.stop { return RxMatch{ start: start, end: pos, slots: slots } }
			.pass {}
			.choice { backup = op.other }
			.save { slots[op.slot] = pos }
			.start { failed = pos > 0 && !(re.multiline && rx_line(input.chars[pos - 1])) }
			.end { failed = pos < n && !(re.multiline && rx_line(input.chars[pos])) }
			.boundary {
				fold := re.ignore_case && re.unicode
				before := pos > 0 && rx_word(input.chars[pos - 1], fold)
				after := pos < n && rx_word(input.chars[pos], fold)
				failed = (before != after) == op.negative
			}
			.look {
				look := vm.rx_run(mut input, op.other, pos, op.behind, slots)!
				failed = (look.start >= 0) == op.negative
				if !failed && !op.negative {
					for j in 0 .. 2 * re.groups { slots[j] = look.slots[j] }
				}
			}
			.literal, .dot, .charset {
				index := if reverse { pos - 1 } else { pos }
				if index < 0 || index >= n {
					failed = true
				} else {
					c := input.chars[index]
					if op.kind == .literal {
						failed = re.fold(c) != re.fold(op.ch)
					} else if op.kind == .dot {
						failed = !re.dot_all && rx_line(c)
					} else {
						mut member := false
						for i, r in op.ranges {
							if i % 8 == 7 { vm.rx_step(mut input)! }
							if re.includes_char(r, c) {
								member = true
								break
							}
						}
						failed = member == op.negative
					}
					if !failed { pos += if reverse { -1 } else { 1 } }
				}
			}
			.backref {
				group := if op.name == '' { op.slot } else { re.names[op.name] }
				i := (group - 1) * 2
				lo, hi := slots[i], slots[i + 1]
				if lo >= 0 && hi >= lo {
					from := if reverse { pos - (hi - lo) } else { pos }
					failed = from < 0 || from + hi - lo > n
					if !failed {
						for j in 0 .. hi - lo {
							vm.rx_step(mut input)!
							if re.fold(input.chars[from + j]) != re.fold(input.chars[lo + j]) {
								failed = true
								break
							}
						}
						if !failed { pos = if reverse { from } else { from + hi - lo } }
					}
				}
			}
			.reset { slots[offset] = 0 }
			.check {
				if op.high >= 0 && slots[offset] >= op.high {
					next = op.other
				} else if slots[offset] >= op.low {
					if op.negative {
						next = op.other
						backup = op.next
					} else {
						backup = op.other
					}
				}
			}
			.take {
				slots[offset + 1] = pos
				for j in op.low .. op.high { slots[j] = -1 }
			}
			.repeat {
				// An optional empty iteration must backtrack, never loop.
				failed = pos == slots[offset + 1] && slots[offset] >= op.low
				slots[offset]++
			}
		}
		if failed {
			if choices.len == 0 { return RxMatch{} }
			frame := choices.pop()
			pc, pos = frame.pc, frame.pos
			for j, x in frame.slots { slots[j] = x }
			continue
		}
		if backup >= 0 {
			if choices.len >= 65_536 {
				return error('RangeError: regular expression backtracking limit exceeded')
			}
			vm.charge(48 + slots.len * 8)!
			choices << RxChoice{ pc: backup, pos: pos, slots: slots.clone() }
		}
		pc = next
	}
	return error('Invalid regular expression program')
}
