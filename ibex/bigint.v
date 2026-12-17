module ibex

import math
import math.big

// Bound the representation, parser and intermediate shifts before allocating
// any arbitrary-precision data. Values are stored as canonical decimal text.
const bigint_bits = 4096
const bigint_limit = big.one_int.left_shift(bigint_bits)

fn bigint_value(n big.Integer) !Value {
	if n.abs() >= bigint_limit { return error('RangeError: BigInt exceeds 4096 bits') }
	return Value{ kind: .bigint, s: n.str() }
}

fn parse_bigint(raw string) !big.Integer {
	if raw.len > bigint_bits + 2 { return error('RangeError: BigInt input exceeds limit') }
	s := raw.trim(js_spaces)
	if s == '' { return big.zero_int }
	base := if s.len > 1 && s[0] == 48 {
		match s[1] {
			98, 66 { 2 }
			111, 79 { 8 }
			120, 88 { 16 }
			else { 10 }
		}
	} else {
		10
	}
	digits := if base == 10 { s } else { s[2..] }
	if base != 10 && (digits.starts_with('-') || digits.starts_with('+')) {
		return error('SyntaxError: invalid BigInt')
	}
	if digits.len > 1235 && base == 10 { return error('RangeError: BigInt input exceeds limit') }
	n := big.integer_from_radix(digits, u32(base)) or { return error('SyntaxError: invalid BigInt') }
	if n.abs() >= bigint_limit { return error('RangeError: BigInt exceeds 4096 bits') }
	return n
}

fn number_as_bigint(n f64) !big.Integer {
	if math.is_nan(n) || math.is_inf(n, 0) || n != math.trunc(n) {
		return error('RangeError: expected a finite integer')
	}
	if math.abs(n) < 9007199254740992.0 { return big.integer_from_i64(i64(n)) }
	digits, exp := exact_decimal(math.abs(n))
	magnitude := big.integer_from_string(decimal_point(digits, exp + 1).all_before('.'))!
	return if n < 0 { magnitude.neg() } else { magnitude }
}

fn (mut vm Machine) big_unary(op string, v Value) !Value {
	vm.charge(32 + v.s.len)!
	n := parse_bigint(v.s)!
	match op {
		'-' { return bigint_value(n.neg()) }
		'~' { return bigint_value(n.bitwise_com()) }
		else { return error('TypeError: cannot convert BigInt to Number') }
	}
}

fn (mut vm Machine) big_binary(op string, a Value, b Value) !Value {
	if op in ['===', '!=='] { return boolean(strict_equal(a, b) == (op == '===')) }
	if op in ['&&', '||', '??'] { return binary(op, a, b) }
	vm.charge(64 + a.s.len + b.s.len)!
	if a.kind != .bigint || b.kind != .bigint {
		return vm.mixed_bigint(op, a, b)
	}
	x, y := parse_bigint(a.s)!, parse_bigint(b.s)!
	if op in ['==', '!=', '<', '<=', '>', '>='] {
		cmp := if x == y {
			0
		} else if x < y {
			-1
		} else {
			1
		}
		return numeric_op(op, cmp, 0)
	}
	match op {
		'+' { return bigint_value(x + y) }
		'-' { return bigint_value(x - y) }
		'*' { return bigint_value(x * y) }
		'/', '%' {
			if y.signum == 0 { return error('RangeError: BigInt division by zero') }
			return bigint_value(if op == '/' { x / y } else { x % y })
		}
		'**' {
			if y.signum < 0 { return error('RangeError: negative BigInt exponent') }
			if y.signum == 0 { return bigint_value(big.one_int) }
			if x.signum == 0 || x == big.one_int { return a }
			if x == big.one_int.neg() {
				return if y.get_bit(0) { a } else { bigint_value(big.one_int)! }
			}
			if y >= big.integer_from_int(bigint_bits) {
				return error('RangeError: BigInt exponent exceeds limit')
			}
			// Validate the result size at each step of exponentiation by squaring.
			mut factor := x
			mut result := big.one_int
			mut power := y.int()
			for power > 0 {
				vm.step()!
				if power & 1 != 0 { result *= factor }
				power >>= 1
				if power > 0 { factor *= factor }
				if result.abs() >= bigint_limit || factor.abs() >= bigint_limit {
					return error('RangeError: BigInt exceeds 4096 bits')
				}
			}
			return bigint_value(result)
		}
		'&', '|', '^' {
			// V operates on magnitudes. Add a sign bit above both inputs,
			// operate on two's-complement residues, then restore the sign.
			modulus := bigint_limit.left_shift(1)
			left := if x.signum < 0 { modulus + x } else { x }
			right := if y.signum < 0 { modulus + y } else { y }
			bits := match op {
				'&' { left.bitwise_and(right) }
				'|' { left.bitwise_or(right) }
				else { left.bitwise_xor(right) }
			}
			return bigint_value(if bits >= bigint_limit { bits - modulus } else { bits })
		}
		'<<', '>>' {
			if x.signum == 0 || y.signum == 0 { return a }
			left := (op == '<<') == (y.signum > 0)
			if y.abs() >= big.integer_from_int(bigint_bits) {
				if left { return error('RangeError: BigInt shift exceeds limit') }
				return bigint_value(if x.signum < 0 { big.one_int.neg() } else { big.zero_int })
			}
			amount := u32(y.abs().int())
			if left { return bigint_value(x.left_shift(amount)) }
			if x.signum < 0 {
				return bigint_value(x.bitwise_com().right_shift(amount).bitwise_com())
			}
			return bigint_value(x.right_shift(amount))
		}
		else { return error('TypeError: invalid BigInt operator') }
	}
}

fn (mut vm Machine) big_primitive(v Value) !Value {
	return vm.to_primitive(v, 'number')
}

fn (mut vm Machine) to_primitive(v Value, hint string) !Value {
	if v.kind !in [.object, .array, .function, .native] { return v }
	custom := vm.proxy_symbol_get(v, well_known_symbol('toPrimitive'), v)!
	if custom.kind !in [.undefined, .null_value, .native, .function] {
		return error('TypeError: invalid Symbol.toPrimitive')
	}
	if custom.kind in [.native, .function] {
		primitive := vm.call_with_this(custom, v, [text(hint)])!
		if primitive.kind in [.object, .array, .function, .native] {
			return error('TypeError: expected a primitive')
		}
		return primitive
	}
	if v.kind == .object || (v.kind == .array && !isnil(v.obj) && ('valueOf' in v.obj.fields || 'toString' in v.obj.fields)) {
		methods := if hint == 'string' || (hint == 'default' && v.is_date()) {
			['toString', 'valueOf']
		} else {
			['valueOf', 'toString']
		}
		for name in methods {
			method := vm.get_property(v, name)!
			if method.kind in [.native, .function] {
				value := vm.call_with_this(method, v, [])!
				if value.kind !in [.object, .array, .function, .native] { return value }
			}
		}
		return error('TypeError: expected a primitive')
	}
	return v.primitive()
}

fn (mut vm Machine) mixed_bigint(op string, a Value, b Value) !Value {
	first := a.kind == .bigint
	v := if first { a } else { b }
	other := vm.big_primitive(if first { b } else { a })!
	if other.kind == .bigint {
		return if first { vm.big_binary(op, v, other)! } else { vm.big_binary(op, other, v)! }
	}
	if op == '+' && other.kind == .string_value {
		vm.charge(other.s.len + v.s.len)!
		return text(if first { v.s + other.s } else { other.s + v.s })
	}
	if op !in ['==', '!=', '<', '<=', '>', '>='] {
		return error('TypeError: cannot mix BigInt and other types')
	}
	if other.kind == .undefined || (other.kind in [.null_value, .symbol] && op in ['==', '!=']) {
		return boolean(op == '!=')
	}
	if other.kind == .symbol { return error('TypeError: cannot convert Symbol to number') }
	x := parse_bigint(v.s)!
	mut cmp := 0
	if other.kind == .string_value {
		y := parse_bigint(other.s) or { return boolean(op == '!=') }
		cmp = if x == y {
			0
		} else if x < y {
			-1
		} else {
			1
		}
	} else {
		n := other.to_number()
		if math.is_nan(n) { return boolean(op == '!=') }
		if math.is_inf(n, 0) {
			cmp = if n > 0 { -1 } else { 1 }
		} else {
			floor := math.floor(n)
			y := number_as_bigint(floor)!
			cmp = if x < y || (x == y && n != floor) {
				-1
			} else if x == y {
				0
			} else {
				1
			}
		}
	}
	return numeric_op(op, if first { cmp } else { -cmp }, 0)
}

fn (mut vm Machine) bigint_call(callee Value, args []Value) !Value {
	name := callee.label
	first := args[0] or { Value{} }
	if name == 'bigint.valueOf' { return Value{ kind: .bigint, s: callee.s } }
	if name == 'bigint.toString' {
		radix := if first.kind == .undefined { 10.0 } else { math.trunc(first.to_number()) }
		if math.is_nan(radix) || radix < 2 || radix > 36 {
			return error('RangeError: invalid radix')
		}
		if radix == 10 { return text(callee.s) }
		result := parse_bigint(callee.s)!.radix_str(u32(radix))
		vm.charge(result.len)!
		return text(result)
	}
	value := vm.big_primitive(if name == 'BigInt' { first } else { args[1] or { Value{} } })!
	vm.charge(32 + value.s.len)!
	n := match value.kind {
		.bigint, .string_value { parse_bigint(value.s)! }
		.boolean {
			if value.truthy() { big.one_int } else { big.zero_int }
		}
		.number {
			if name != 'BigInt' { return error('TypeError: expected a BigInt') }
			number_as_bigint(value.n)!
		}
		else { return error('TypeError: cannot convert value to BigInt') }
	}
	if name == 'BigInt' { return bigint_value(n) }
	if first.kind in [.bigint, .symbol] { return error('TypeError: invalid bit width') }
	width := math.trunc(first.to_number())
	if width < 0 || width > 9007199254740991.0 { return error('RangeError: invalid bit width') }
	if math.is_nan(width) || width == 0 { return bigint_value(big.zero_int) }
	signed := name == 'BigInt.asIntN'
	if width > bigint_bits {
		if signed || n.signum >= 0 { return bigint_value(n) }
		return error('RangeError: BigInt exceeds 4096 bits')
	}
	modulus := big.one_int.left_shift(u32(width))
	residue := n.mod_euclid(modulus)
	return bigint_value(if signed && residue >= modulus.right_shift(1) {
		residue - modulus
	} else {
		residue
	})
}
