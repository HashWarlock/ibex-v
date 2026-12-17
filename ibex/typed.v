module ibex

import math

// Keep all byte lengths within the guest heap address range on every host.
const typed_byte_limit = int(max_i32)

const typed_names = ['ArrayBuffer', 'DataView', 'Int8Array', 'Uint8Array', 'Uint8ClampedArray',
	'Int16Array', 'Uint16Array', 'Int32Array', 'Uint32Array', 'Float32Array', 'Float64Array',
	'BigInt64Array', 'BigUint64Array']

// Only an ArrayBuffer owns bytes. All other views keep the actual buffer
// object alive, including when the only remaining reference is a subarray.
@[heap]
struct TypedView {
	name      string
	buffer    Value
	offset    int
	length    int
	width     int = 1
	tracking  bool
	max_bytes int = -1
mut:
	bytes    []u8
	detached bool
}

fn (t &TypedView) invalid() bool {
	if t.name == 'ArrayBuffer' { return t.detached }
	b := t.buffer.obj.typed
	return b.detached || t.offset > b.bytes.len || (!t.tracking && t.length * t.width > b.bytes.len - t.offset)
}

fn (t &TypedView) live_length() int {
	if t.invalid() { return 0 }
	if t.name == 'ArrayBuffer' { return t.bytes.len }
	if t.tracking { return (t.buffer.obj.typed.bytes.len - t.offset) / t.width }
	return t.length
}

fn typed_width(name string) int {
	return match name {
		'Int16Array', 'Uint16Array' { 2 }
		'Int32Array', 'Uint32Array', 'Float32Array' { 4 }
		'Float64Array', 'BigInt64Array', 'BigUint64Array' { 8 }
		else { 1 }
	}
}

// Validate before converting to int or multiplying by an element width.
fn (mut vm Machine) typed_index(input Value, limit int) !int {
	value := vm.big_primitive(input)!
	if value.kind in [.bigint, .symbol] { return error('TypeError: expected a numeric index') }
	n := math.trunc(value.to_number())
	if math.is_nan(n) { return 0 }
	if n < 0 || n > limit { return error('RangeError: invalid byte offset or length') }
	return int(n)
}

fn typed_object(view &TypedView) Value {
	return Value{ kind: .object, obj: &Cell{ typed: view } }
}

fn (mut vm Machine) typed_buffer(size int) !Value {
	return vm.make_buffer(size, -1)
}

fn (mut vm Machine) make_buffer(size int, maximum int) !Value {
	if maximum >= 0 && maximum < size { return error('RangeError: buffer exceeds maxByteLength') }
	vm.charge(256)!
	vm.charge(size)!
	return typed_object(&TypedView{ name: 'ArrayBuffer', length: size, max_bytes: maximum, bytes: []u8{len: size} })
}

fn (mut vm Machine) typed_view(name string, buffer Value, offset int, length int) !Value {
	return vm.make_view(name, buffer, offset, length, false)
}

fn (mut vm Machine) make_view(name string, buffer Value, offset int, length int, tracking bool) !Value {
	vm.charge(256)!
	return typed_object(&TypedView{
		name:     name
		buffer:   buffer
		offset:   offset
		length:   length
		width:    typed_width(name)
		tracking: tracking
	})
}

fn (v Value) is_typed() bool {
	return v.kind == .object && !isnil(v.obj) && !isnil(v.obj.typed)
}

fn (v Value) is_typed_array() bool {
	return v.is_typed() && v.obj.typed.name !in ['ArrayBuffer', 'DataView']
}

// Large byte arrays may have a ten-digit index. Avoid narrowing arbitrary
// numeric strings (or accepting leading zeroes as a canonical index).
fn typed_array_index(key string) int {
	if key.len != 10 { return index_of_key(key) }
	if key[0] !in [`1`, `2`] || (key[0] == `2` && key > '2147483647') { return -1 }
	for c in key {
		if !c.is_digit() { return -1 }
	}
	return key.int()
}

fn (mut vm Machine) typed_construct(name string, args []Value) !Value {
	if name !in typed_names { return error('TypeError: invalid typed constructor') }
	first := args[0] or { Value{} }
	if name == 'ArrayBuffer' {
		size := vm.typed_index(first, typed_byte_limit)!
		opts := args[1] or { Value{} }
		if opts.kind == .object {
			maximum := vm.get_property(opts, 'maxByteLength')!
			if maximum.kind != .undefined {
				return vm.make_buffer(size, vm.typed_index(maximum, typed_byte_limit)!)
			}
		}
		return vm.typed_buffer(size)
	}
	width := typed_width(name)
	if first.is_typed() && first.obj.typed.name == 'ArrayBuffer' {
		b := first.obj.typed
		offset := vm.typed_index(args[1] or { Value{} }, typed_byte_limit)!
		if offset % width != 0 { return error('RangeError: misaligned typed array') }
		count := args[2] or { Value{} }
		explicit := if count.kind == .undefined {
			-1
		} else {
			vm.typed_index(count, typed_byte_limit / width)!
		}
		// Either conversion can run user code that transfers or resizes the buffer.
		if b.detached { return error('TypeError: detached ArrayBuffer') }
		size := b.bytes.len
		if offset > size { return error('RangeError: invalid byte offset') }
		tracking := explicit < 0 && b.max_bytes >= 0
		if !tracking && explicit < 0 && (size - offset) % width != 0 {
			return error('RangeError: misaligned typed array')
		}
		available := (size - offset) / width
		if explicit > available { return error('RangeError: invalid view length') }
		length := if explicit < 0 { available } else { explicit }
		return vm.make_view(name, first, offset, length, tracking)
	}
	if name == 'DataView' { return error('TypeError: DataView requires an ArrayBuffer') }
	if !first.is_typed_array() && (first.has_custom_iterator() || first.is_collection()) {
		return vm.typed_construct(name, [vm.iterable(first, false)!])
	}
	from_object := first.kind in [.array, .object, .function, .native]
	length := if from_object {
		vm.typed_source_length(first, typed_byte_limit / width)!
	} else {
		vm.typed_index(first, typed_byte_limit / width)!
	}
	buffer := vm.typed_buffer(length * width)!
	dst := vm.typed_view(name, buffer, 0, length)!
	if from_object { vm.typed_copy(dst.obj.typed, first, 0, length)! }
	return dst
}

fn (mut vm Machine) typed_get(v Value, key string) !Value {
	if v.kind == .native {
		name := v.label['typed:'.len..]
		if name == 'ArrayBuffer' && key == 'prototype' {
			return vm.load_intrinsic('#ArrayBufferPrototype')
		}
		if name == 'ArrayBuffer' && key == 'isView' { return native_fn('view:isView') }
		if key == 'BYTES_PER_ELEMENT' && name.ends_with('Array') { return num(typed_width(name)) }
		if key == 'name' { return text(name) }
		return Value{}
	}
	t := v.obj.typed
	if t.name == 'DataView' && t.invalid() && key in ['byteLength', 'byteOffset'] {
		return error('TypeError: invalid DataView')
	}
	if key == 'byteLength' { return num(t.live_length() * t.width) }
	if t.name == 'ArrayBuffer' {
		if key == 'detached' { return boolean(t.detached) }
		if key == 'resizable' { return boolean(t.max_bytes >= 0) }
		if key == 'maxByteLength' {
			return num(if t.detached {
				0
			} else if t.max_bytes >= 0 {
				t.max_bytes
			} else {
				t.bytes.len
			})
		}
	}
	if t.name != 'ArrayBuffer' {
		if key == 'byteOffset' { return num(if t.invalid() { 0 } else { t.offset }) }
		if key == 'buffer' { return t.buffer }
	}
	if key in v.obj.fields { return v.field(key) }
	if key == 'constructor' { return native_fn('typed:' + t.name) }
	method := match t.name {
		'ArrayBuffer' { key in ['slice', 'resize', 'transfer', 'transferToFixedLength'] }
		'DataView' { data_view_method(key) }
		else {
			if key == 'length' { return num(t.live_length()) }
			if key == 'BYTES_PER_ELEMENT' { return num(t.width) }
			if key in ['at', 'set', 'subarray', 'slice', 'join', 'toString', 'fill', 'every', 'some',
				'find', 'findIndex', 'forEach', 'sort', 'toSorted'] {
				true
			} else {
				return t.at(typed_array_index(key))
			}
		}
	}
	if method { return Value{ kind: .native, label: 'view:' + key, obj: v.obj } }
	return Value{}
}

fn (mut vm Machine) typed_set(v Value, key string, val Value) ! {
	mut cell := v.obj
	t := cell.typed
	if key == 'byteLength' || (t.name != 'ArrayBuffer' && key in ['byteOffset', 'buffer']) {
		return
	}
	if t.name !in ['ArrayBuffer', 'DataView'] {
		i := typed_array_index(key)
		if i >= 0 {
			bits := vm.typed_bits(t.name, val)!
			t.put(i, bits)
			return
		}
		// Numeric property keys outside the view never create ordinary fields.
		if key in ['length', 'BYTES_PER_ELEMENT', '-0'] || (key.len <= 25 && key == number_text(parse_number_string(key))) {
			return
		}
	}
	if key !in cell.fields { vm.charge(96 + key.len)! }
	cell.fields[key] = val
}

fn (mut vm Machine) typed_call(callee Value, args []Value) !Value {
	method := callee.label['view:'.len..]
	first := args[0] or { Value{} }
	if method == 'isView' {
		return boolean(first.is_typed() && first.obj.typed.name != 'ArrayBuffer')
	}
	if isnil(callee.obj) || isnil(callee.obj.typed) {
		return error('TypeError: invalid view receiver')
	}
	t := callee.obj.typed
	if t.invalid() { return error('TypeError: detached buffer or invalid view') }
	if t.name == 'DataView' { return vm.data_view_call(t, method, args) }
	return vm.typed_method(t, method, Value{ kind: .object, obj: callee.obj }, args)
}
