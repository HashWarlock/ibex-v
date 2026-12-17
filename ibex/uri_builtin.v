module ibex

import encoding.utf8
import strings

fn uri_reserved(c u8) bool {
	return c in [u8(59), 47, 63, 58, 64, 38, 61, 43, 36, 44, 35]
}

fn uri_safe(c u8, component bool) bool {
	return c.is_alnum() || c in [u8(45), 95, 46, 33, 126, 42, 39, 40, 41] || (!component && uri_reserved(c))
}

fn uri_nibble(c u8) !u8 {
	if c >= 48 && c <= 57 { return c - 48 }
	if c >= 65 && c <= 70 { return c - 55 }
	if c >= 97 && c <= 102 { return c - 87 }
	return error('URIError: malformed URI sequence')
}

fn (mut vm Machine) uri_operation(method string, value Value) !Value {
	if value.kind == .symbol { return error('TypeError: cannot convert a Symbol to a string') }
	input := value.str()
	component := method.ends_with('Component')
	if !utf8.validate_str(input) { return error('URIError: malformed URI sequence') }
	if method.starts_with('encode') {
		mut encoded := input.len
		for i, c in input {
			if i % 4096 == 0 { vm.step()! }
			if !uri_safe(c, component) { encoded += 2 }
		}
		vm.charge(encoded)!
		mut out := strings.new_builder(encoded)
		for c in input {
			if uri_safe(c, component) {
				out.write_u8(c)
			} else {
				out.write_u8(37)
				out.write_u8('0123456789ABCDEF'[c >> 4])
				out.write_u8('0123456789ABCDEF'[c & 15])
			}
		}
		return text(out.str())
	}
	vm.charge(input.len)!
	mut out := strings.new_builder(input.len)
	mut i := 0
	for i < input.len {
		if i % 4096 == 0 { vm.step()! }
		if input[i] != 37 {
			out.write_u8(input[i])
			i++
			continue
		}
		if i + 2 >= input.len { return error('URIError: malformed URI sequence') }
		c := (uri_nibble(input[i + 1])! << 4) | uri_nibble(input[i + 2])!
		// decodeURI keeps reserved escapes byte-for-byte, including hex case.
		if !component && uri_reserved(c) {
			out.write_string(input[i..i + 3])
		} else {
			out.write_u8(c)
		}
		i += 3
	}
	decoded := out.str()
	if !utf8.validate_str(decoded) { return error('URIError: malformed URI sequence') }
	return text(decoded)
}
