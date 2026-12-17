module ibex

import math
import strings

const js_spaces = '\t\n\v\f\r \u00a0\u1680\u2000\u2001\u2002\u2003\u2004\u2005\u2006\u2007\u2008\u2009\u200a\u2028\u2029\u202f\u205f\u3000\ufeff'

// JavaScript offsets count UTF-16 units, including isolated surrogates.
// A four-byte UTF-8 scalar occupies two code units.
fn utf16_length(s string) int {
	mut count := 0
	for c in s {
		if c < 0x80 || c >= 0xc0 { count++ }
		if c >= 0xf0 { count++ }
	}
	return count
}

fn (mut vm Machine) string_from_codes(args []Value, points bool) !Value {
	vm.charge(4 * args.len)!
	mut out := strings.new_builder(args.len)
	mut lead := -1
	for arg in args {
		n := arg.to_number()
		if points && (math.is_nan(n) || n < 0 || n > 0x10ffff || math.trunc(n) != n) {
			return error('RangeError: invalid Unicode code point')
		}
		code := if points { int(n) } else { int(uint32_bits(n) & 0xffff) }
		if lead != -1 {
			if code >= 0xdc00 && code <= 0xdfff {
				out.write_rune(rune(0x10000 + ((lead - 0xd800) << 10) + (code - 0xdc00)))
				lead = -1
				continue
			}
			out.write_string(wtf8_scalar(lead))
			lead = -1
		}
		if code >= 0xd800 && code <= 0xdbff {
			lead = code
		} else if code >= 0xdc00 && code <= 0xdfff {
			out.write_string(wtf8_scalar(code))
		} else {
			out.write_rune(rune(code))
		}
	}
	if lead != -1 { out.write_string(wtf8_scalar(lead)) }
	return text(out.str())
}

fn (mut vm Machine) pad_string(s string, length int, target Value, padding Value, left bool) !Value {
	n := math.trunc(target.to_number())
	if math.is_nan(n) || n <= length { return text(s) }
	pad := if padding.kind == .undefined { ' ' } else { padding.str() }
	if pad.len == 0 { return text(s) }
	if n > f64(vm.remaining) { vm.charge(int(vm.remaining) + 1)! }
	width := utf16_length(pad)
	if width == 0 { return text(s) }
	count := int(n) - length
	full := count / width
	rest := vm.utf16_slice(pad, 0, count % width)!
	if full > vm.remaining / pad.len { vm.charge(int(vm.remaining) + 1)! }
	vm.charge(s.len + full * pad.len + rest.len)!
	extra := pad.repeat(full) + rest
	return text(if left { extra + s } else { s + extra })
}

fn (mut vm Machine) replace_literal(s string, search string, replacement Value, all bool) !Value {
	callable := replacement.kind in [.native, .function]
	template := if callable { '' } else { replacement.str() }
	mut out := strings.new_builder(32)
	mut cursor := 0
	mut start := 0
	mut offset := 0
	for start <= s.len {
		index := if search.len == 0 { start } else { s.index_after(search, start) or { break } }
		vm.step()!
		end := index + search.len
		vm.charge(index - cursor)!
		out.write_string(s[cursor..index])
		if callable {
			offset += utf16_length(s[cursor..index])
			result := vm.apply(replacement, [text(search), num(offset), text(s)])!.str()
			vm.charge(result.len)!
			out.write_string(result)
			offset += utf16_length(search)
		} else {
			vm.literal_substitution(template, s, index, end, mut out)!
		}
		cursor = end
		if !all || (search.len == 0 && end == s.len) { break }
		start = if search.len == 0 {
			math.min(s.len, end + math.max(1, utf8_char_len(s[end])))
		} else {
			end
		}
	}
	vm.charge(s.len - cursor)!
	out.write_string(s[cursor..])
	return text(out.str())
}

// Without captures the only substitutions are $$, $&, dollar-backtick and
// dollar-apostrophe. Charge each insertion before writing repeated prefixes.
fn (mut vm Machine) literal_substitution(template string, s string, start int, end int, mut out strings.Builder) ! {
	mut i := 0
	mut cursor := 0
	for i + 1 < template.len {
		if template[i] != 36 || template[i + 1] !in [u8(36), 38, 96, 39] {
			i++
			continue
		}
		vm.charge(i - cursor)!
		out.write_string(template[cursor..i])
		left, right := match template[i + 1] {
			36 { 0, 0 }
			38 { start, end }
			96 { 0, start }
			else { end, s.len }
		}
		if template[i + 1] == 36 {
			vm.charge(1)!
			out.write_u8(36)
		} else {
			vm.charge(right - left)!
			out.write_string(s[left..right])
		}
		i += 2
		cursor = i
	}
	vm.charge(template.len - cursor)!
	out.write_string(template[cursor..])
}

fn (mut vm Machine) string_raw(args []Value) !Value {
	template := args[0] or { Value{} }
	raw := vm.get_property(template, 'raw')!
	length := math.trunc(vm.get_property(raw, 'length')!.to_number())
	if math.is_nan(length) || length <= 0 { return text('') }
	n := vm.array_length(length)!
	mut out := strings.new_builder(64)
	for i in 0 .. n {
		vm.step()!
		if i > 0 && i < args.len {
			sub := args[i].str()
			vm.charge(sub.len)!
			out.write_string(sub)
		}
		part := vm.get_property(raw, i.str())!.str()
		vm.charge(part.len)!
		out.write_string(part)
	}
	return text(out.str())
}
