module ibex

import math

fn test_operator_coercion() ! {
	assert binary('+', text('x'), num(2))!.s == 'x2'
	assert binary('+', array_value([num(1), num(2)]), num(3))!.s == '1,23'
	assert unary('+', text('  1e2  '))!.n == 100
	assert unary('+', text('0Xfe'))!.n == 254
	assert math.is_nan(text('0b2').to_number())
	assert math.is_nan(text('1_000').to_number())
	assert math.is_nan(text('inf').to_number())
	assert math.is_inf(text('1e400').to_number(), 1)
	assert null_value().to_number() == 0
	assert !num(math.nan()).truthy()
	assert unary('typeof', null_value())!.s == 'object'
	assert binary('||', num(0), text('fallback'))!.s == 'fallback'
	assert binary('??', num(0), text('fallback'))!.n == 0
}

fn test_operator_number_rendering_and_special_values() ! {
	assert num(0).str() == '0'
	assert num(1e-7).str() == '1e-7'
	assert num(1e-6).str() == '0.000001'
	assert num(1e20).str() == '100000000000000000000'
	assert num(1e21).str() == '1e+21'
	assert num(0.1 + 0.2).str() == '0.30000000000000004'
	assert binary('/', num(1), num(0))!.str() == 'Infinity'
	assert binary('/', num(1), unary('-', num(0))!)!.str() == '-Infinity'
	assert binary('/', num(0), num(0))!.str() == 'NaN'
	assert binary('%', num(1), num(0))!.str() == 'NaN'
	assert binary('%', num(-7), num(3))!.n == -1
	assert binary('**', num(2), num(5))!.n == 32
	assert math.is_nan(binary('**', num(1), num(math.inf(1)))!.n)
}

fn test_operator_identity_and_ordering() ! {
	obj := object({
		'v': num(1)
	})
	assert binary('===', obj, obj)!.truthy()
	assert !binary('===', obj, object({
		'v': num(1)
	}))!.truthy()
	assert binary('==', num(0), text(''))!.truthy()
	assert !binary('===', num(0), text(''))!.truthy()
	assert !binary('==', null_value(), num(0))!.truthy()
	assert binary('==', null_value(), Value{})!.truthy()
	assert binary('==', array_value([]Value{}), boolean(false))!.truthy()
	assert !binary('===', num(math.nan()), num(math.nan()))!.truthy()
	assert !binary('<=', Value{}, num(4))!.truthy()
	assert binary('<', text('10'), text('2'))!.truthy()
	assert binary('<', text('🐐'), text('\ue000'))!.truthy()
}

fn test_operator_bitwise() ! {
	assert binary('<<', num(1), num(31))!.n == -2147483648.0
	assert binary('<<', num(1), num(33))!.n == 2
	assert binary('>>', num(-1), num(1))!.n == -1
	assert binary('>>>', num(-1), num(0))!.n == 4294967295.0
	assert binary('|', num(4294967297.9), num(2))!.n == 3
	assert binary('&', num(1e300), num(123))!.n == 0
	assert unary('~', num(math.inf(1)))!.n == -1
}

fn test_operator_stringifies_recursive_and_shared_arrays() {
	root := array_value([num(1), null_value(), Value{}])
	mut ref := root.obj
	ref.items << root
	assert root.str() == '1,,,'
	mut tree := array_value([num(0)])
	for _ in 0 .. 40 {
		tree = array_value([tree, tree])
	}
	assert tree.str().len < 131072
}

fn test_numeric_dispatch_edge_cases() ! {
	negative_zero := math.copysign(0.0, -1.0)
	nan := math.nan()
	for op in ['==', '===', '<=', '>='] {
		result := numeric_op(op, negative_zero, 0)!
		assert result.kind == .boolean && result.truthy()
		assert !numeric_op(op, nan, nan)!.truthy()
	}
	for op in ['!=', '!=='] {
		assert numeric_op(op, nan, nan)!.truthy()
		assert !numeric_op(op, negative_zero, 0)!.truthy()
	}
	assert math.is_inf(numeric_op('/', 1, negative_zero)!.n, -1)
	assert math.is_nan(numeric_op('/', nan, 0)!.n)
	assert math.is_nan(numeric_op('&&', nan, 1)!.n)
	assert math.is_nan(numeric_op('??', nan, 1)!.n)
	assert numeric_op('||', nan, 1)!.n == 1
	assert math.signbit(numeric_op('&&', negative_zero, 1)!.n)
	assert numeric_op('>>>', -4294967297.75, 1)!.n == 2147483647.0
	assert numeric_op('^', 9007199254740991.0, 1)!.n == -2
	assert numeric_op('|', nan, math.inf(-1))!.n == 0
}

fn test_numeric_remainder_preserves_signed_zero() ! {
	for dividend in [math.copysign(0.0, -1.0), -4.0, -2147483648.0, -4294967296.0] {
		result := numeric_op('%', dividend, -1)!
		assert result.n == 0 && math.signbit(result.n)
	}
	assert !math.signbit(numeric_op('%', 4, -2)!.n)
	assert numeric_op('%', -7, -3)!.n == -1
	assert numeric_op('%', 5.5, 2)!.n == 1.5
	assert numeric_op('%', 5, 0.75)!.n == 0.5
	assert math.is_nan(numeric_op('%', 1, 0)!.n)
	assert math.is_nan(numeric_op('%', math.inf(-1), -1)!.n)
}
