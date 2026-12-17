module ibex

import math
import strings
import encoding.utf8

// Resolve a UTF-16 boundary without allocating an intermediate array.
// A low surrogate starts inside the four-byte scalar beginning at pos.
fn string_boundary(s string, index int) (int, bool) {
	mut pos := 0
	mut count := 0
	for count < index && pos < s.len {
		width := math.max(1, utf8_char_len(s[pos]))
		if width == 4 && count + 1 == index && pos + 4 <= s.len { return pos, true }
		count += if width == 4 { 2 } else { 1 }
		pos += width
	}
	return math.min(pos, s.len), false
}

fn byte_at(s string, index int) int {
	pos, low := string_boundary(s, index)
	return if low { pos + 4 } else { pos }
}

fn surrogate_unit(code int, low bool) int {
	return if low { 0xdc00 + ((code - 65536) & 1023) } else { 0xd800 + ((code - 65536) >> 10) }
}

fn (mut vm Machine) utf16_slice(s string, start int, end int) !string {
	if start >= end { return '' }
	left, split_left := string_boundary(s, start)
	right, split_right := string_boundary(s, end)
	if !split_left && !split_right {
		vm.charge(right - left)!
		return s[left..right]
	}
	prefix := if split_left {
		wtf8_scalar(surrogate_unit(s[left..left + 4].utf32_code(), true))
	} else {
		''
	}
	suffix := if split_right {
		wtf8_scalar(surrogate_unit(s[right..right + 4].utf32_code(), false))
	} else {
		''
	}
	offset := if split_left { left + 4 } else { left }
	vm.charge(prefix.len + right - offset + suffix.len)!
	return prefix + s[offset..right] + suffix
}

fn char_value(s string, index int, method string) Value {
	pos, low := string_boundary(s, index)
	if index < 0 || pos >= s.len {
		return match method {
			'string.charAt' { text('') }
			'string.charCodeAt' { num(math.nan()) }
			else { Value{} }
		}
	}
	part := s[pos..math.min(s.len, pos + utf8_char_len(s[pos]))]
	if method in ['string.charCodeAt', 'string.codePointAt', 'string.charAt', 'string.index'] {
		surrogate := wtf8_surrogate_at(part, 0)
		code := if surrogate >= 0 { surrogate } else { int(part.utf32_code()) }
		if method == 'string.codePointAt' && !low { return num(code) }
		unit := if code > 65535 { surrogate_unit(code, low) } else { code }
		if method in ['string.charCodeAt', 'string.codePointAt'] { return num(unit) }
		if code > 65535 { return text(wtf8_scalar(unit)) }
	}
	return text(part)
}

fn position(value Value, length int, fallback int) int {
	if value.kind == .undefined { return fallback }
	n := math.trunc(value.to_number())
	if math.is_nan(n) || n <= 0 { return 0 }
	if n >= length { return length }
	return int(n)
}

fn (mut vm Machine) string_method(callee Value, args []Value) !Value {
	s := callee.s
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	if first.kind == .object && !first.is_regex() && callee.label in ['string.split', 'string.replace',
		'string.replaceAll'] {
		sym := well_known_symbol(if callee.label == 'string.split' { 'split' } else { 'replace' })
		handler := vm.symbol_lookup(first, sym)!
		if handler.kind !in [.null_value, .undefined] {
			return vm.call_with_this(handler, first, [text(s), second])
		}
	}
	if callee.label in ['string.match', 'string.matchAll', 'string.search'] || (first.is_regex() && callee.label in [
		'string.split',
		'string.replace',
		'string.replaceAll',
	]) {
		return vm.regex_string(callee.label, s, args)
	}
	if first.is_regex() && callee.label in ['string.includes', 'string.startsWith', 'string.endsWith'] {
		return error('TypeError: cannot search for a regular expression')
	}
	length := utf16_length(s)
	match callee.label {
		'string.toString', 'string.valueOf' { return text(s) }
		'string.toWellFormed' {
			vm.charge(s.len)!
			return text(well_formed_string(s))
		}
		'string.isWellFormed' { return boolean(utf8.validate_str(s)) }
		'string.concat' {
			vm.charge(s.len)!
			mut out := strings.new_builder(s.len)
			out.write_string(s)
			for arg in args {
				part := arg.str()
				vm.charge(part.len)!
				out.write_string(part)
			}
			return text(out.str())
		}
		'string.padStart', 'string.padEnd' {
			return vm.pad_string(s, length, first, second, callee.label == 'string.padStart')
		}
		'string.replace', 'string.replaceAll' {
			return vm.replace_literal(s, first.str(), second, callee.label == 'string.replaceAll')
		}
		'string.repeat' {
			count := math.trunc(first.to_number())
			if count < 0 || math.is_inf(count, 0) {
				return error('RangeError: invalid repeat count')
			}
			if math.is_nan(count) || count == 0 || s.len == 0 { return text('') }
			if count > f64(vm.remaining / s.len) { vm.charge(int(vm.remaining) + 1)! }
			vm.charge(s.len * int(count))!
			return text(s.repeat(int(count)))
		}
		'string.at' { return char_value(s, relative_index(first, length), callee.label) }
		'string.charAt', 'string.charCodeAt', 'string.codePointAt' {
			i := if math.trunc(first.to_number()) < 0 { -1 } else { position(first, length, 0) }
			return char_value(s, i, callee.label)
		}
		'string.endsWith' {
			end := byte_at(s, position(second, length, length))
			return boolean(s[..end].ends_with(first.str()))
		}
		'string.startsWith', 'string.includes', 'string.indexOf' {
			start := position(second, length, 0)
			tail := s[byte_at(s, start)..]
			term := first.str()
			if callee.label == 'string.startsWith' { return boolean(tail.starts_with(term)) }
			if callee.label == 'string.includes' { return boolean(tail.contains(term)) }
			if term == '' { return num(start) }
			found := tail.index(term) or { return num(-1) }
			return num(start + utf16_length(tail[..found]))
		}
		'string.lastIndexOf' {
			end := if math.is_nan(second.to_number()) {
				length
			} else {
				position(second, length, length)
			}
			term := first.str()
			if term == '' { return num(end) }
			limit := math.min(s.len, byte_at(s, end) + term.len)
			found := s[..limit].last_index(term) or { return num(-1) }
			return num(utf16_length(s[..found]))
		}
		'string.split' {
			vm.charge(128)!
			limit := if second.kind == .undefined {
				s.len + 1
			} else {
				int(uint32_bits(second.to_number()))
			}
			if limit == 0 { return array_value([]) }
			if first.kind == .undefined {
				vm.charge(64)!
				return array_value([text(s)])
			}
			sep := first.str()
			mut parts := []Value{}
			mut start := 0
			for parts.len < limit {
				if sep == '' && start == s.len { break }
				end := if sep == '' {
					math.min(s.len, start + utf8_char_len(s[start]))
				} else {
					s.index_after(sep, start) or { s.len }
				}
				vm.charge(64 + end - start)!
				if sep == '' && end - start == 4 {
					code := s[start..end].utf32_code()
					parts << text(wtf8_scalar(surrogate_unit(code, false)))
					if parts.len < limit {
						vm.charge(66)!
						parts << text(wtf8_scalar(surrogate_unit(code, true)))
					}
				} else {
					parts << text(s[start..end])
				}
				if end == s.len { break }
				start = end + sep.len
			}
			return array_value(parts)
		}
		'string.substr' {
			start := slice_index(first, 0, length)
			count := position(second, length - start, length - start)
			return text(vm.utf16_slice(s, start, start + count)!)
		}
		'string.substring', 'string.slice' {
			sub := callee.label == 'string.substring'
			mut start := if sub {
				position(first, length, 0)
			} else {
				slice_index(first, 0, length)
			}
			mut end := if sub {
				position(second, length, length)
			} else {
				slice_index(second, length, length)
			}
			if start > end && sub { start, end = end, start }
			if end <= start { return text('') }
			return text(vm.utf16_slice(s, start, end)!)
		}
		else {}
	}
	vm.charge(s.len)!
	return match callee.label {
		'string.toUpperCase' { text(utf8.to_upper(s.replace('ß', 'SS'))) }
		'string.toLowerCase' { text(utf8.to_lower(s)) }
		'string.trim' { text(s.trim(js_spaces)) }
		'string.trimStart' { text(s.trim_left(js_spaces)) }
		'string.trimEnd' { text(s.trim_right(js_spaces)) }
		else { return error('Unknown string method') }
	}
}
