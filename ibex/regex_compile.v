module ibex

import strings

// Parsing recurses only at nested groups. Quantifiers become loops in the
// program, never repetitions of source text or copies of a subprogram.
const rx_pattern_limit = 4096
const rx_depth_limit = 32
const rx_group_limit = 64
const rx_repeat_limit = 256

enum RxKind {
	stop
	pass
	literal
	charset
	dot
	start
	end
	boundary
	save
	backref
	look
	choice
	reset
	check
	take
	repeat
}

struct RxRange {
	lo       rune
	hi       rune
	category rune
	property RxProperty
}

struct RxOp {
	kind     RxKind
	ch       rune
	ranges   []RxRange
	negative bool
	behind   bool
	slot     int
	name     string
	low      int
	high     int
mut:
	next  int = -1
	other int = -1
}

struct RxPart {
	first int
	last  int
}

struct RxParser {
	chars []rune
mut:
	pos int
	re  &RegexProgram
}

fn rx_error() IError {
	return error('SyntaxError: invalid regular expression')
}

fn rx_source(raw string) string {
	if raw == '' { return '(?:)' }
	mut out := strings.new_builder(raw.len)
	mut escaped := false
	mut in_class := false
	for c in raw {
		if !escaped {
			if c == `[` { in_class = true }
			if c == `]` { in_class = false }
			if c == `/` && !in_class { out.write_u8(`\\`) }
		}
		if c in [`\r`, `\n`] {
			if !escaped { out.write_u8(`\\`) }
			out.write_u8(if c == `\r` { u8(`r`) } else { u8(`n`) })
		} else {
			out.write_u8(c)
		}
		escaped = c == `\\` && !escaped
	}
	return out.str().replace('\u2028', r'\u2028').replace('\u2029', r'\u2029')
}

fn (mut vm Machine) compile_regex(raw string, flags string) !&RegexProgram {
	if raw.len > rx_pattern_limit {
		return error('RangeError: regular expression exceeds 4096 bytes')
	}
	if flags.len > 7 { return error('SyntaxError: invalid regular expression flags') }
	mut ordered := ''
	for c in 'dgimsuy' {
		if flags.contains_u8(c) { ordered += c.ascii_str() }
	}
	if ordered.len != flags.len { return error('SyntaxError: invalid regular expression flags') }
	vm.charge(128 + raw.len * 256)!
	mut re := &RegexProgram{
		source:      rx_source(raw)
		flags:       ordered
		global:      ordered.contains('g')
		sticky:      ordered.contains('y')
		unicode:     ordered.contains('u')
		ignore_case: ordered.contains('i')
		dot_all:     ordered.contains('s')
		multiline:   ordered.contains('m')
		indices:     ordered.contains('d')
	}
	mut p := RxParser{ chars: rx_characters(raw, re.unicode), re: re }
	entry := p.expression(false, 0)!
	if p.pos != p.chars.len { return rx_error() }
	stop := p.emit(RxOp{ kind: .stop })
	re.code[entry.last].next = stop
	re.entry = entry.first
	for op in re.code {
		if op.kind == .backref && (op.slot > re.groups || (op.name != '' && op.name !in re.names)) {
			return rx_error()
		}
	}
	return re
}

fn (p &RxParser) peek() rune {
	return p.chars[p.pos] or { rune(-1) }
}

fn (mut p RxParser) take(ch rune) bool {
	if p.peek() != ch { return false }
	p.pos++
	return true
}

fn (mut p RxParser) emit(op RxOp) int {
	p.re.code << op
	return p.re.code.len - 1
}

fn (mut p RxParser) single(op RxOp) RxPart {
	idx := p.emit(op)
	return RxPart{idx, idx}
}

fn (mut p RxParser) expression(reverse bool, depth int) !RxPart {
	if depth > rx_depth_limit { return error('RangeError: regular expression nesting exceeds 32') }
	mut choices := []RxPart{}
	for {
		mut seq := []RxPart{}
		for p.pos < p.chars.len && p.peek() !in [`|`, `)`] {
			groups_before := p.re.groups
			part := p.atom(reverse, depth)!
			seq << p.quantify(part, groups_before)!
		}
		if seq.len == 0 { seq << p.single(RxOp{ kind: .pass }) }
		if reverse { seq.reverse_in_place() }
		for i in 1 .. seq.len { p.re.code[seq[i - 1].last].next = seq[i].first }
		choices << RxPart{seq[0].first, seq.last().last}
		if !p.take(`|`) { break }
	}
	if choices.len == 1 { return choices[0] }
	end := p.emit(RxOp{ kind: .pass })
	mut first := choices.last().first
	for i := choices.len - 1; i >= 0; i-- {
		p.re.code[choices[i].last].next = end
		if i + 1 < choices.len {
			first = p.emit(RxOp{ kind: .choice, next: choices[i].first, other: first })
		}
	}
	return RxPart{first, end}
}

fn (mut p RxParser) decimal() !int {
	mut n := 0
	for p.peek() >= `0` && p.peek() <= `9` {
		n = n * 10 + int(p.peek()) - 48
		if n > 1_000_000 { return error('RangeError: regular expression count exceeds limit') }
		p.pos++
	}
	return n
}

fn (mut p RxParser) quantify(atom RxPart, groups_before int) !RxPart {
	mut lo, mut hi := 0, -1
	if p.take(`*`) {
		lo = 0
	} else if p.take(`+`) {
		lo = 1
	} else if p.take(`?`) {
		hi = 1
	} else if p.take(`{`) {
		start := p.pos
		lo = p.decimal()!
		if start == p.pos {
			p.pos--
			return atom
		}
		if p.take(`,`) {
			if p.peek() != `}` { hi = p.decimal()! }
		} else {
			hi = lo
		}
		if !p.take(`}`) {
			if p.re.unicode { return rx_error() }
			p.pos = start - 1
			return atom
		}
		if hi >= 0 && hi < lo { return rx_error() }
	} else {
		return atom
	}
	if p.re.code[atom.first].kind in [.start, .end, .boundary, .look] { return rx_error() }
	if p.re.repeats >= rx_repeat_limit {
		return error('RangeError: too many regular expression quantifiers')
	}
	slot := p.re.repeats
	p.re.repeats++
	lazy := p.take(`?`)
	done := p.emit(RxOp{ kind: .pass })
	take := p.emit(RxOp{ kind: .take, slot: slot, low: groups_before * 2, high: p.re.groups * 2, next: atom.first })
	check := p.emit(RxOp{ kind: .check, slot: slot, low: lo, high: hi, next: take, other: done, negative: lazy })
	start := p.emit(RxOp{ kind: .reset, slot: slot, next: check })
	end := p.emit(RxOp{ kind: .repeat, slot: slot, low: lo, next: check })
	p.re.code[atom.last].next = end
	return RxPart{start, done}
}

fn (mut p RxParser) group_name() !string {
	start := p.pos
	for p.pos < p.chars.len && p.peek() != `>` {
		c := p.peek()
		if !(c >= `a` && c <= `z`) && !(c >= `A` && c <= `Z`) && c !in [`_`, `$`] && !(c >= `0` && c <= `9` && p.pos > start) {
			return rx_error()
		}
		p.pos++
	}
	if p.pos == start || !p.take(`>`) { return rx_error() }
	return p.chars[start..p.pos - 1].string()
}

fn (mut p RxParser) group(reverse bool, depth int) !RxPart {
	mut name := ''
	mut capture := true
	mut look, mut behind, mut negative := false, false, false
	if p.take(`?`) {
		capture = false
		behind = p.take(`<`)
		if p.take(`=`) {
			look = true
		} else if p.take(`!`) {
			look = true
			negative = true
		} else if behind {
			name = p.group_name()!
			if name in p.re.names { return rx_error() }
			capture = true
		} else if !p.take(`:`) {
			return rx_error()
		}
	}
	id := p.re.groups
	if capture {
		if id >= rx_group_limit { return error('RangeError: too many regular expression captures') }
		p.re.groups++
		if name != '' { p.re.names[name] = id + 1 }
	}
	body := p.expression(if look { behind } else { reverse }, depth + 1)!
	if look {
		stop := p.emit(RxOp{ kind: .stop })
		p.re.code[body.last].next = stop
		return p.single(RxOp{ kind: .look, other: body.first, negative: negative, behind: behind })
	}
	if !capture {
		// A non-capturing group can be quantified even if its first
		// instruction is a lookaround or another zero-width assertion.
		start := p.emit(RxOp{ kind: .pass, next: body.first })
		return RxPart{start, body.last}
	}
	start := p.emit(RxOp{ kind: .save, slot: 2 * id + if reverse { 1 } else { 0 }, next: body.first })
	end := p.emit(RxOp{ kind: .save, slot: 2 * id + if reverse { 0 } else { 1 } })
	p.re.code[body.last].next = end
	return RxPart{start, end}
}

fn (mut p RxParser) hex_code(width int) !rune {
	mut code := 0
	for _ in 0 .. width {
		c := p.peek()
		digit := match c {
			`0`...`9` { int(c) - 48 }
			`a`...`f` { int(c) - 87 }
			`A`...`F` { int(c) - 55 }
			else { return rx_error() }
		}
		p.pos++
		code = 16 * code + digit
	}
	return rune(code)
}

fn (mut p RxParser) escaped() !RxRange {
	c := p.chars[p.pos] or { return rx_error() }
	p.pos++
	if p.re.unicode && c in [`p`, `P`] {
		return RxRange{ category: c, property: p.unicode_property()! }
	}
	if c in [`d`, `D`, `w`, `W`, `s`, `S`] { return RxRange{ category: c } }
	mut ch := match c {
		`n` { `\n` }
		`r` { `\r` }
		`t` { `\t` }
		`v` { `\v` }
		`f` { `\f` }
		`b` { `\b` }
		`0` { rune(0) }
		`x` { p.hex_code(2)! }
		`u` {
			if p.re.unicode && p.take(`{`) {
				mut value, mut n := 0, 0
				for p.peek() != `}` {
					value = value * 16 + int(p.hex_code(1)!)
					n++
					if value > 0x10ffff { return rx_error() }
				}
				if n == 0 { return rx_error() }
				p.pos++
				rune(value)
			} else {
				p.hex_code(4)!
			}
		}
		`c` {
			ctrl := p.peek()
			if !((ctrl >= `a` && ctrl <= `z`) || (ctrl >= `A` && ctrl <= `Z`)) { return rx_error() }
			p.pos++
			rune(int(ctrl) & 31)
		}
		else {
			if p.re.unicode && c !in [`^`, `$`, `\\`, `.`, `*`, `+`, `?`, `(`, `)`, `[`, `]`, `{`,
				`}`, `|`, `/`, `-`] {
				return rx_error()
			}
			c
		}
	}
	if p.re.unicode && ch >= 0xd800 && ch <= 0xdbff && p.pos + 6 <= p.chars.len && p.peek() == `\\` && p.chars[p.pos + 1] == `u` && p.chars[p.pos + 2] != `{` {
		p.pos += 2
		low := p.hex_code(4)!
		if low >= 0xdc00 && low <= 0xdfff {
			ch = rune(0x10000 + (int(ch) - 0xd800) * 1024 + int(low) - 0xdc00)
		} else {
			p.pos -= 6
		}
	}
	return RxRange{ lo: ch, hi: ch }
}

fn (mut p RxParser) class_character() !RxRange {
	if p.take(`\\`) { return p.escaped() }
	c := p.chars[p.pos] or { return rx_error() }
	p.pos++
	return RxRange{ lo: c, hi: c }
}

fn (mut p RxParser) atom(reverse bool, depth int) !RxPart {
	ch := p.chars[p.pos]
	p.pos++
	match ch {
		`(` {
			part := p.group(reverse, depth)!
			if !p.take(`)`) { return rx_error() }
			return part
		}
		`[` {
			negative := p.take(`^`)
			mut ranges := []RxRange{}
			for !p.take(`]`) {
				start := p.class_character()!
				if p.pos + 1 < p.chars.len && p.chars[p.pos + 1] != `]` && p.take(`-`) {
					end := p.class_character()!
					if start.category != 0 || end.category != 0 || end.lo < start.lo {
						return rx_error()
					}
					ranges << RxRange{ lo: start.lo, hi: end.lo }
				} else {
					ranges << start
				}
			}
			return p.single(RxOp{ kind: .charset, ranges: ranges, negative: negative })
		}
		`\\` {
			if p.peek() in [`b`, `B`] {
				negative := p.peek() == `B`
				p.pos++
				return p.single(RxOp{ kind: .boundary, negative: negative })
			}
			if p.peek() >= `1` && p.peek() <= `9` {
				return p.single(RxOp{ kind: .backref, slot: p.decimal()! })
			}
			if p.take(`k`) {
				if !p.take(`<`) { return rx_error() }
				name := p.group_name()!
				return p.single(RxOp{ kind: .backref, name: name })
			}
			c := p.escaped()!
			if c.category != 0 { return p.single(RxOp{ kind: .charset, ranges: [c] }) }
			return p.single(RxOp{ kind: .literal, ch: c.lo })
		}
		`^` { return p.single(RxOp{ kind: .start }) }
		`$` { return p.single(RxOp{ kind: .end }) }
		`.` { return p.single(RxOp{ kind: .dot }) }
		`?`, `*`, `+` { return rx_error() }
		`{`, `}`, `]` {
			if p.re.unicode { return rx_error() }
			// A complete quantifier needs an atom, even in legacy mode.
			if ch == `{` && p.peek() >= `0` && p.peek() <= `9` {
				start := p.pos
				p.decimal()!
				if p.take(`,`) { p.decimal()! }
				if p.peek() == `}` { return rx_error() }
				p.pos = start
			}
		}
		else {}
	}
	return p.single(RxOp{ kind: .literal, ch: ch })
}
