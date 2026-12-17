module ibex

import math
import math.big

// A finite binary64 number is significand * 2^exp. For negative exp, move
// the decimal point left and multiply the significand by 5^(-exp). This keeps
// ties exact (e.g. 1.005 and 1.125) through all 100 allowed fraction places.
fn exact_decimal(n f64) (string, int) {
	if n == 0 { return '0', 0 }
	raw := math.f64_bits(n)
	exponent := int(raw >> 52)
	significand := (raw & 0x000fffffffffffff) | if exponent == 0 { u64(0) } else { u64(1) << 52 }
	power := math.max(1, exponent) - 1075
	mantissa := big.integer_from_u64(significand)
	digits := if power < 0 {
		(mantissa * big.integer_from_int(5).pow(u32(-power))).str()
	} else {
		mantissa.left_shift(u32(power)).str()
	}
	return digits, digits.len - 1 + math.min(power, 0)
}

fn round_decimal(digits string, count int) string {
	if count < 0 { return '0' }
	if count == 0 { return if digits[0] >= 53 { '1' } else { '0' } }
	if count >= digits.len { return digits + '0'.repeat(count - digits.len) }
	if digits[count] < 53 { return digits[..count] }
	mut out := digits[..count].bytes()
	for i := count - 1; i >= 0; i-- {
		if out[i] != 57 {
			out[i]++
			return out.bytestr()
		}
		out[i] = 48
	}
	return '1' + out.bytestr()
}

fn decimal_point(digits string, position int) string {
	if position <= 0 { return '0.' + '0'.repeat(-position) + digits }
	if position >= digits.len { return digits + '0'.repeat(position - digits.len) }
	return digits[..position] + '.' + digits[position..]
}

fn scientific(digits string, exponent int) string {
	sign := if exponent < 0 { '' } else { '+' }
	return decimal_point(digits, 1) + 'e' + sign + exponent.str()
}

fn shortest_exponential(n f64) string {
	if n == 0 { return '0e+0' }
	s := number_text(n)
	if s.contains('e') { return s }
	raw := s.replace('.', '')
	digits := raw.trim_left('0')
	point := s.index('.') or { s.len }
	return scientific(digits.trim_right('0'), point - 1 - (raw.len - digits.len))
}

fn (mut vm Machine) format_number(method string, n f64, arg Value) !Value {
	fixed := method == 'number.toFixed'
	precision := method == 'number.toPrecision'
	omitted := arg.kind == .undefined
	nonfinite := math.is_nan(n) || math.is_inf(n, 0)
	if (!fixed && nonfinite) || (precision && omitted) { return text(number_text(n)) }
	input := math.trunc(arg.to_number())
	width := if math.is_nan(input) { 0.0 } else { input }
	if width < 0 || width > 100 || (precision && width == 0) {
		return error('RangeError: invalid digit count')
	}
	if nonfinite || (fixed && math.abs(n) >= 1e21) { return text(number_text(n)) }
	sign := if n < 0 { '-' } else { '' }
	if !fixed && omitted { return text(sign + shortest_exponential(math.abs(n))) }
	vm.charge(1024)!
	digits, exponent := exact_decimal(math.abs(n))
	if fixed {
		rounded := round_decimal(digits, exponent + 1 + int(width))
		return text(sign + decimal_point(rounded, rounded.len - int(width)))
	}
	count := if precision { int(width) } else { 1 + int(width) }
	rounded := round_decimal(digits, count)
	adjusted := exponent + rounded.len - count
	mantissa := rounded[..count]
	if precision && adjusted >= -6 && adjusted < count {
		return text(sign + decimal_point(mantissa, adjusted + 1))
	}
	return text(sign + scientific(mantissa, adjusted))
}
