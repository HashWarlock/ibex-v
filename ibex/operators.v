module ibex

import math
import strconv
import strings

fn (v Value) truthy() bool {
	return match v.kind {
		.undefined, .null_value { false }
		.bigint { v.s != '0' }
		.boolean, .number { v.n != 0 && !math.is_nan(v.n) }
		.string_value { v.s.len != 0 }
		else { true }
	}
}

fn number_text(n f64) string {
	if n == 0 { return '0' }
	if n >= -2147483648.0 && n <= 2147483647.0 && f64(int(n)) == n { return int(n).str() }
	if math.is_nan(n) { return 'NaN' }
	if math.is_inf(n, 0) { return if n < 0 { '-Infinity' } else { 'Infinity' } }
	if math.abs(n) < 1e-6 || math.abs(n) >= 1e21 {
		return strconv.f64_to_str(n, 18).replace('e-0', 'e-')
	}
	return strconv.f64_to_str_l(n).trim_string_right('.0')
}

pub fn (v Value) str() string {
	return match v.kind {
		.undefined { 'undefined' }
		.null_value { 'null' }
		.boolean { v.truthy().str() }
		.number { number_text(v.n) }
		.symbol { 'Symbol(' + v.label + ')' }
		.bigint { v.s }
		.string_value { v.s }
		.array {
			mut state := ArrayText{}
			state.append_array(v)
			state.out.str()
		}
		.object {
			if !isnil(v.obj) && v.obj.boxed != .undefined && v.obj.items.len > 0 {
				return v.obj.items[0].str()
			}
			if v.is_date() { return v.date_string() }
			if !isnil(v.obj) && v.obj.error_kind != '' {
				msg := v.obj.fields['message'] or { Value{} }
				return if msg.kind == .string_value && msg.s != '' {
					v.obj.error_kind + ': ' + msg.s
				} else {
					v.obj.error_kind
				}
			}
			if v.is_regex() {
				'/' + v.obj.regex.source + '/' + v.obj.regex.flags
			} else {
				'[object Object]'
			}
		}
		.function, .native { 'function ${v.label}() { [native code] }' }
	}
}

// Walking a DAG of repeated arrays can require exponential work even with no cycles.
// Cap visits and output separately. Self-references join as empty fields.
struct ArrayText {
mut:
	path   []voidptr
	visits int
	out    strings.Builder = strings.new_builder(64)
}

fn (mut state ArrayText) append_array(v Value) {
	if isnil(v.obj) || state.path.len >= 64 || voidptr(v.obj) in state.path { return }
	state.path << voidptr(v.obj)
	for i, item in v.obj.items {
		if state.visits >= 65_536 || state.out.len >= 1_048_576 { break }
		state.visits++
		if i > 0 { state.out.write_u8(`,`) }
		if item.kind == .array {
			state.append_array(item)
		} else if item.kind !in [.undefined, .null_value] {
			part := item.str()
			if part.len > 1_048_576 - state.out.len {
				state.visits = 65_536
				break
			}
			state.out.write_string(part)
		}
	}
	state.path.pop()
}

fn parse_number_string(input string) f64 {
	s := input.trim_space()
	match s {
		'' { return 0 }
		'Infinity', '+Infinity' { return math.inf(1) }
		'-Infinity' { return math.inf(-1) }
		else {}
	}
	if s.len > 2 && s[0] == `0` && s[1] in [`x`, `X`, `o`, `O`, `b`, `B`] {
		base := match s[1] {
			`x`, `X` { 16 }
			`o`, `O` { 8 }
			else { 2 }
		}
		mut n := f64(0)
		for c in s[2..] {
			digit := match c {
				`0`...`9` { int(c) - 48 }
				`a`...`f` { int(c) - 87 }
				`A`...`F` { int(c) - 55 }
				else { return math.nan() }
			}
			if digit >= base { return math.nan() }
			n = n * base + digit
		}
		return n
	}
	// V accepts "inf" and underscores in numbers. JS only accepts those in other contexts.
	if s.contains_any('iI_') { return math.nan() }
	return strconv.atof64(s, allow_overflow: true) or { math.nan() }
}

fn (v Value) to_number() f64 {
	if v.is_date() { return v.obj.date.ms }
	return match v.kind {
		.null_value { 0.0 }
		.number, .boolean { v.n }
		.string_value { parse_number_string(v.s) }
		.array { parse_number_string(v.str()) }
		else { math.nan() }
	}
}

fn (v Value) js_type() string {
	return match v.kind {
		.undefined { 'undefined' }
		.boolean { 'boolean' }
		.number { 'number' }
		.symbol { 'symbol' }
		.bigint { 'bigint' }
		.string_value { 'string' }
		.function, .native { 'function' }
		else { 'object' }
	}
}

fn (v Value) primitive() Value {
	return if v.kind in [.array, .object, .function, .native] { text(v.str()) } else { v }
}

fn strict_equal(a Value, b Value) bool {
	if a.kind != b.kind { return false }
	return match a.kind {
		.boolean, .number, .symbol { a.n == b.n }
		.string_value, .bigint { a.s == b.s }
		.undefined, .null_value { true }
		.native { a.label == b.label && voidptr(a.obj) == voidptr(b.obj) && a.s == b.s }
		else { voidptr(a.obj) == voidptr(b.obj) }
	}
}

fn loose_equal(a Value, b Value) bool {
	if a.kind == b.kind { return strict_equal(a, b) }
	empty_a := a.kind in [.undefined, .null_value]
	empty_b := b.kind in [.undefined, .null_value]
	if empty_a || empty_b { return empty_a && empty_b }
	if a.kind in [.object, .array, .native, .function] && b.kind in [.object, .array, .native,
		.function] {
		return false
	}
	x, y := a.primitive(), b.primitive()
	if x.kind == y.kind { return strict_equal(x, y) }
	return x.to_number() == y.to_number()
}

// UTF-8 and UTF-16 have the same order except that UTF-16 places supplementary
// characters (F0..F4 lead bytes) before U+E000..FFFF (EE..EF lead bytes).
fn js_less(a string, b string) bool {
	for i, c in a {
		if i == b.len { return false }
		if c == b[i] { continue }
		if c >= 0xf0 && b[i] in [0xee, 0xef] { return true }
		if b[i] >= 0xf0 && c in [0xee, 0xef] { return false }
		return c < b[i]
	}
	return a.len < b.len
}

// Narrow ordinary numbers directly. Reduce very large values before casting to i64.
fn uint32_bits(n f64) u32 {
	if n >= -9007199254740991.0 && n <= 9007199254740991.0 { return u32(i64(n)) }
	if math.is_nan(n) || math.is_inf(n, 0) { return 0 }
	return u32(i64(math.fmod(n, 4294967296.0)))
}

fn unary(op string, v Value) !Value {
	return match op {
		'!' { boolean(!v.truthy()) }
		'-' { num(-v.to_number()) }
		'+' { num(v.to_number()) }
		'~' { num(i32(~uint32_bits(v.to_number()))) }
		'typeof' { text(v.js_type()) }
		else { return error('unknown unary operator ${op}') }
	}
}

fn binary(op string, a Value, b Value) !Value {
	match op {
		'&&' { return if a.truthy() { b } else { a } }
		'||' { return if a.truthy() { a } else { b } }
		'??' { return if a.kind in [.undefined, .null_value] { b } else { a } }
		'===' { return boolean(strict_equal(a, b)) }
		'!==' { return boolean(!strict_equal(a, b)) }
		'==' { return boolean(loose_equal(a, b)) }
		'!=' { return boolean(!loose_equal(a, b)) }
		else {}
	}
	left, right := a.primitive(), b.primitive()
	if op == '+' && (left.kind == .string_value || right.kind == .string_value) {
		return text(wtf8_join(left.str(), right.str()))
	}
	if left.kind == .string_value && right.kind == .string_value {
		match op {
			'<' { return boolean(js_less(left.s, right.s)) }
			'>' { return boolean(js_less(right.s, left.s)) }
			'<=' { return boolean(!js_less(right.s, left.s)) }
			'>=' { return boolean(!js_less(left.s, right.s)) }
			else {}
		}
	}

	return numeric_op(op, left.to_number(), right.to_number())
}

// Both operands are already numbers. Dispatch common arithmetic directly on
// the operator byte, keeping object and string coercions out of the VM hot path.
@[inline]
fn numeric_op(op string, a f64, b f64) !Value {
	if op.len == 1 {
		match op[0] {
			`+` { return num(a + b) }
			`-` { return num(a - b) }
			`*` { return num(a * b) }
			`/` {
				if b == 0 {
					if a == 0 || math.is_nan(a) { return num(math.nan()) }
					return num(math.inf(if math.signbit(a) == math.signbit(b) { 1 } else { -1 }))
				}
				return num(a / b)
			}
			`%` { return num(number_remainder(a, b)) }
			`<` { return boolean(a < b) }
			`>` { return boolean(a > b) }
			else {}
		}
	} else {
		match op {
			'<=' { return boolean(a <= b) }
			'>=' { return boolean(a >= b) }
			'==', '===' { return boolean(a == b) }
			'!=', '!==' { return boolean(a != b) }
			else {}
		}
	}
	return numeric_other(op, a, b)
}

fn number_remainder(a f64, b f64) f64 {
	// Integer division is safe in this range, including INT32_MIN % -1.
	// A zero remainder must preserve the dividend's sign, even for -0.
	if a >= -2147483648.0 && a <= 2147483647.0 && b >= -2147483648.0 && b <= 2147483647.0 {
		x, y := i64(a), i64(b)
		if y != 0 && f64(x) == a && f64(y) == b {
			r := x % y
			return if r == 0 { math.copysign(0.0, a) } else { f64(r) }
		}
	}
	return math.fmod(a, b)
}

fn numeric_other(op string, a f64, b f64) !Value {
	match op {
		'**' {
			if math.is_nan(b) || (math.abs(a) == 1 && math.is_inf(b, 0)) { return num(math.nan()) }
			return num(math.pow(a, b))
		}
		'&&' { return num(if a != 0 && !math.is_nan(a) { b } else { a }) }
		'||' { return num(if a != 0 && !math.is_nan(a) { a } else { b }) }
		'??' { return num(a) }
		else {}
	}
	l, r := uint32_bits(a), uint32_bits(b)
	shift := r & 31
	return match op {
		'|' { num(i32(l | r)) }
		'^' { num(i32(l ^ r)) }
		'&' { num(i32(l & r)) }
		'<<' { num(i32(l << shift)) }
		'>>' { num(i32(l) >> shift) }
		'>>>' { num(l >> shift) }
		else { return error('unknown binary operator ${op}') }
	}
}
