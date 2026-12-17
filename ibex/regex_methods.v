module ibex

import strings

fn (m RxMatch) span(id int) (int, int) {
	if id == 0 { return m.start, m.end }
	return m.slots[2 * id - 2], m.slots[2 * id - 1]
}

fn (mut vm Machine) rx_capture(input &RxInput, m RxMatch, id int) !Value {
	lo, hi := m.span(id)
	if lo < 0 || hi < lo { return Value{} }
	return text(vm.rx_slice(input, lo, hi)!)
}

fn (mut vm Machine) rx_groups(re &RegexProgram, items []Value) !Value {
	if re.names.len == 0 { return Value{} }
	vm.charge(128 + re.names.len * 96)!
	mut cell := &Cell{ null_proto: true }
	for name, id in re.names { cell.fields[name] = items[id] }
	return Value{ kind: .object, obj: cell }
}

fn (mut vm Machine) rx_match_value(input &RxInput, m RxMatch) !Value {
	re := input.re
	vm.charge(448 + 64 * (re.groups + 1))!
	mut cell := &Cell{}
	for id in 0 .. re.groups + 1 { cell.items << vm.rx_capture(input, m, id)! }
	cell.fields['index'] = num(input.units[m.start])
	cell.fields['input'] = text(input.text)
	cell.fields['groups'] = vm.rx_groups(re, cell.items)!
	if re.indices {
		vm.charge(224 + (re.groups + 1) * 320)!
		mut pairs := &Cell{}
		for id in 0 .. re.groups + 1 {
			lo, hi := m.span(id)
			pairs.items << if lo < 0 || hi < lo {
				Value{}
			} else {
				array_value([num(input.units[lo]), num(input.units[hi])])
			}
		}
		pairs.fields['groups'] = vm.rx_groups(re, pairs.items)!
		cell.fields['indices'] = Value{ kind: .array, obj: pairs }
	}
	return Value{ kind: .array, obj: cell }
}

fn (mut vm Machine) run_regex(receiver Value, method string, s string, arg Value) !Value {
	re := receiver.obj.regex
	if method in ['string.matchAll', 'string.replaceAll'] && !re.global {
		return error('TypeError: a global regular expression is required')
	}
	mut input := vm.rx_input(re, s)!
	if method == 'string.split' { return vm.rx_split(mut input, arg) }
	if method == 'string.search' {
		m := vm.rx_find(mut input, 0, re.sticky)!
		return num(if m.start < 0 { -1 } else { input.units[m.start] })
	}
	multiple := re.global && method !in ['regex.exec', 'regex.test']
	cloned := method == 'string.matchAll'
	stateful := re.global || re.sticky
	mut cursor := 0
	if stateful {
		if multiple && !cloned {
			vm.set_property(receiver, 'lastIndex', num(0))!
		} else {
			index := receiver.field('lastIndex').to_number()
			if index > 0 {
				cursor = if index >= input.units.last() + 1 {
					input.chars.len + 1
				} else {
					input.offset(int(index))
				}
			}
		}
	}
	mut matches := []RxMatch{}
	for {
		m := vm.rx_find(mut input, cursor, re.sticky)!
		if stateful && !multiple {
			vm.set_property(receiver, 'lastIndex', num(if m.start < 0 {
				0
			} else {
				input.units[m.end]
			}))!
		}
		if method == 'regex.test' { return boolean(m.start >= 0) }
		if m.start < 0 { break }
		if method == 'regex.exec' || (method == 'string.match' && !multiple) {
			return vm.rx_match_value(input, m)
		}
		vm.charge(64)!
		matches << m
		if !multiple { break }
		cursor = m.end + if m.start == m.end { 1 } else { 0 }
	}
	if method in ['string.replace', 'string.replaceAll'] {
		return vm.rx_replace(input, matches, arg)
	}
	if !cloned && matches.len == 0 { return null_value() }
	vm.charge(128 + 64 * matches.len)!
	mut items := []Value{cap: matches.len}
	for m in matches {
		items << if cloned { vm.rx_match_value(input, m)! } else { vm.rx_capture(input, m, 0)! }
	}
	result := array_value(items)
	if cloned { return vm.collection_iterator(result, 'values') }
	return result
}

// Splitting ignores lastIndex, includes capturing parentheses and skips empty
// delimiters at the beginning and end without losing ordinary empty fields.
fn (mut vm Machine) rx_split(mut input RxInput, limit_arg Value) !Value {
	limit := if limit_arg.kind == .undefined {
		max_int
	} else {
		int(uint32_bits(limit_arg.to_number()))
	}
	vm.charge(128)!
	mut parts := []Value{}
	if limit == 0 { return array_value(parts) }
	n := input.chars.len
	if n == 0 && vm.rx_find(mut input, 0, true)!.start >= 0 { return array_value(parts) }
	mut cursor, mut last := 0, 0
	for cursor < n {
		m := vm.rx_find(mut input, cursor, false)!
		if m.start < 0 || m.start == n { break }
		if m.end == last {
			cursor++
			continue
		}
		vm.charge(64)!
		parts << text(vm.rx_slice(input, last, m.start)!)
		if parts.len == limit { return array_value(parts) }
		for j in 1 .. input.re.groups + 1 {
			vm.charge(64)!
			parts << vm.rx_capture(input, m, j)!
			if parts.len == limit { return array_value(parts) }
		}
		last = m.end
		cursor = last
	}
	vm.charge(64)!
	parts << text(vm.rx_slice(input, last, n)!)
	return array_value(parts)
}

fn (mut vm Machine) rx_replace(input &RxInput, matches []RxMatch, replacement Value) !Value {
	if matches.len == 0 { return text(input.text) }
	callable := replacement.kind in [.native, .function]
	template := if callable { '' } else { replacement.str() }
	mut out := strings.new_builder(32)
	mut cursor := 0
	for m in matches {
		out.write_string(vm.rx_slice(input, cursor, m.start)!)
		if callable {
			vm.charge(64 * (4 + input.re.groups))!
			mut args := []Value{}
			for id in 0 .. input.re.groups + 1 { args << vm.rx_capture(input, m, id)! }
			groups := vm.rx_groups(input.re, args)!
			args << num(input.units[m.start])
			args << text(input.text)
			if groups.kind != .undefined { args << groups }
			vm.step()!
			result := vm.apply(replacement, args)!
			if result.kind == .symbol {
				return error('TypeError: cannot convert a Symbol value to a string')
			}
			value := result.str()
			vm.charge(value.len)!
			out.write_string(value)
		} else {
			vm.rx_substitute(input, m, template, mut out)!
		}
		cursor = m.end
	}
	out.write_string(vm.rx_slice(input, cursor, input.chars.len)!)
	return text(out.str())
}

fn (mut vm Machine) rx_substitute(input &RxInput, m RxMatch, template string, mut out strings.Builder) ! {
	vm.charge(template.len)!
	mut named := input.re.names.len > 0
	mut i := 0
	for i < template.len {
		if i % 1024 == 0 { vm.step()! }
		if template[i] != 36 || i + 1 == template.len {
			out.write_u8(template[i])
			i++
			continue
		}
		c := template[i + 1]
		mut id, mut length := -1, 2
		match c {
			36 { out.write_u8(36) }
			38 { id = 0 }
			96, 39 {
				l := if c == 96 { 0 } else { m.end }
				r := if c == 96 { m.start } else { input.chars.len }
				out.write_string(vm.rx_slice(input, l, r)!)
			}
			48...57 {
				n := int(c) - 48
				if i + 2 < template.len && template[i + 2].is_digit() {
					two := n * 10 + int(template[i + 2]) - 48
					if two > 0 && two <= input.re.groups {
						id = two
						length++
					}
				}
				if id < 0 && n > 0 && n <= input.re.groups { id = n }
				if id < 0 {
					out.write_u8(36)
					i++
					continue
				}
			}
			60 {
				if !named {
					out.write_u8(36)
					i++
					continue
				}
				mut end := i + 2
				for end < template.len && template[end] != 62 {
					if end % 1024 == 0 { vm.step()! }
					end++
				}
				if end == template.len {
					// No closing '>' exists. Avoid rescanning this suffix for
					// each following '$<' in an unterminated template.
					named = false
					out.write_u8(36)
					i++
					continue
				}
				id = input.re.names[template[i + 2..end]] or { -1 }
				length = end - i + 1
			}
			else {
				out.write_u8(36)
				i++
				continue
			}
		}
		if id >= 0 {
			item := vm.rx_capture(input, m, id)!
			if item.kind == .string_value { out.write_string(item.s) }
		}
		i += length
	}
}
