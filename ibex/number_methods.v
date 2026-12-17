module ibex

import math

fn number_property(key string) Value {
	return match key {
		'isNaN', 'isFinite', 'isInteger', 'isSafeInteger' { native_fn('Number.' + key) }
		'parseInt', 'parseFloat' { native_fn(key) }
		'EPSILON' { num(2.220446049250313e-16) }
		'MAX_SAFE_INTEGER' { num(9007199254740991.0) }
		'MIN_SAFE_INTEGER' { num(-9007199254740991.0) }
		'MAX_VALUE' { num(1.7976931348623157e308) }
		'MIN_VALUE' { num(math.f64_from_bits(1)) }
		'NaN' { num(math.nan()) }
		'POSITIVE_INFINITY' { num(math.inf(1)) }
		'NEGATIVE_INFINITY' { num(math.inf(-1)) }
		else { Value{} }
	}
}

fn js_parse_int(s string, base i32) f64 {
	mut radix := base
	if radix != 0 && (radix < 2 || radix > 36) { return math.nan() }
	mut i := if s.starts_with('+') || s.starts_with('-') { 1 } else { 0 }
	if (radix == 0 || radix == 16) && i + 2 <= s.len && s[i] == `0` && s[i + 1] in [
		`x`,
		`X`,
	] {
		radix = 16
		i += 2
	}
	if radix == 0 { radix = 10 }
	start := i
	mut n := f64(0)
	for i < s.len {
		c := s[i]
		digit := match c {
			`0`...`9` { int(c) - 48 }
			`a`...`z` { int(c) - 87 }
			`A`...`Z` { int(c) - 55 }
			else { break }
		}
		if digit >= radix { break }
		n = n * radix + digit
		i++
	}
	if i == start { return math.nan() }
	return if s.starts_with('-') { -n } else { n }
}

fn js_parse_float(s string) f64 {
	mut i := if s.starts_with('+') || s.starts_with('-') { 1 } else { 0 }
	if s[i..].starts_with('Infinity') { return math.inf(if s.starts_with('-') { -1 } else { 1 }) }
	for i < s.len && s[i].is_digit() { i++ }
	if i < s.len && s[i] == `.` {
		i++
		for i < s.len && s[i].is_digit() { i++ }
	}
	if i < s.len && s[i] in [`e`, `E`] {
		mut end := i + 1
		if end < s.len && s[end] in [`-`, `+`] { end++ }
		if end < s.len && s[end].is_digit() {
			for end < s.len && s[end].is_digit() { end++ }
			i = end
		}
	}
	return if i == 0 { math.nan() } else { parse_number_string(s[..i]) }
}

fn number_to_string(n f64, radix Value) !Value {
	base := if radix.kind == .undefined { 10.0 } else { math.trunc(radix.to_number()) }
	if math.is_nan(base) || base < 2 || base > 36 { return error('RangeError: invalid radix') }
	if base == 10 || math.is_nan(n) || math.is_inf(n, 0) { return text(number_text(n)) }
	if math.abs(n) > 9007199254740991.0 || n != math.trunc(n) {
		return error('Nondecimal conversion requires a safe integer')
	}
	if n == 0 { return text('0') }
	mut digits := []u8{}
	mut value := i64(math.abs(n))
	for value > 0 {
		digits << '0123456789abcdefghijklmnopqrstuvwxyz'[value % i64(base)]
		value /= i64(base)
	}
	if n < 0 { digits << `-` }
	digits.reverse_in_place()
	return text(digits.bytestr())
}
