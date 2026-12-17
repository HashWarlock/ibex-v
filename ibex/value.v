module ibex

pub enum Kind {
	undefined
	null_value
	boolean
	number
	string_value
	array
	object
	function
	native
	symbol
	bigint
}

// Objects and arrays have reference identity. Scalar values copy by value.
pub struct Value {
pub:
	kind  Kind
	n     f64
	s     string
	label string
	obj   &Cell = unsafe { nil }
}

@[heap]
pub struct Cell {
mut:
	fields         map[string]Value
	shared_fields  bool
	items          []Value
	scope          &Scope = unsafe { nil }
	function       int
	realm          &Scope = unsafe { nil }
	prototype      &Cell  = unsafe { nil }
	null_proto     bool
	extra          &CellMeta = unsafe { nil }
	sealed         bool
	frozen         bool
	non_extensible bool
	holes          &CellHoles = unsafe { nil }
	constructor_id &Cell      = unsafe { nil }
	typed          &TypedView = unsafe { nil }
	boxed          Kind
	array_subclass bool
	is_arguments   bool
	date           &DateValue    = unsafe { nil }
	regex          &RegexProgram = unsafe { nil }
	error_kind     string
	collection     &Collection = unsafe { nil }
	proxy          &Proxy      = unsafe { nil }
	generator      &Generator  = unsafe { nil }
	promise        &Promise    = unsafe { nil }
}

pub fn num(n f64) Value {
	return Value{ kind: .number, n: n }
}

pub fn text(s string) Value {
	return Value{ kind: .string_value, s: s }
}

pub fn boolean(value bool) Value {
	return Value{ kind: .boolean, n: if value { 1.0 } else { 0.0 } }
}

pub fn null_value() Value {
	return Value{ kind: .null_value }
}

pub fn object(fields map[string]Value) Value {
	return Value{ kind: .object, obj: &Cell{ fields: fields.clone() } }
}

pub fn array_value(items []Value) Value {
	return Value{ kind: .array, obj: &Cell{ items: items.clone() } }
}

pub fn (v Value) field(key string) Value {
	if v.kind == .object && !isnil(v.obj) {
		return v.obj.fields[key] or { Value{} }
	}
	return Value{}
}

pub fn (v Value) at(index int) Value {
	if v.kind == .array && !isnil(v.obj) && index >= 0 && index < v.obj.items.len {
		return v.obj.items[index]
	}
	return Value{}
}
