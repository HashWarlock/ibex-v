module ibex

import math

// Assemble individual bytes to support unaligned DataView operations on any
// host. Typed arrays use little endian and DataView defaults to big endian.
fn typed_read(bytes []u8, pos int, name string, width int, little bool) Value {
	return typed_value(typed_raw(bytes, pos, width, little), name)
}

fn typed_raw(bytes []u8, pos int, width int, little bool) u64 {
	mut raw := u64(0)
	for i in 0 .. width {
		at := if little { pos + width - 1 - i } else { pos + i }
		raw = (raw << 8) | u64(bytes[at])
	}
	return raw
}

fn typed_value(raw u64, name string) Value {
	return match name {
		'Int8Array' { num(i8(raw)) }
		'Int16Array' { num(i16(raw)) }
		'Int32Array' { num(i32(raw)) }
		'Float32Array' { num(f64(math.f32_from_bits(u32(raw)))) }
		'Float64Array' { num(math.f64_from_bits(raw)) }
		'BigInt64Array' { Value{ kind: .bigint, s: i64(raw).str() } }
		'BigUint64Array' { Value{ kind: .bigint, s: raw.str() } }
		else { num(f64(raw)) }
	}
}

fn bigint_view(name string) bool {
	return name in ['BigInt64Array', 'BigUint64Array']
}

fn (mut vm Machine) typed_bits(name string, value Value) !u64 {
	if bigint_view(name) {
		// Reduce the integer modulo 2^64 without losing bits in an f64.
		return vm.bigint_call(native_fn('BigInt.asUintN'), [num(64), value])!.s.u64()
	}
	primitive := vm.big_primitive(value)!
	if primitive.kind in [.bigint, .symbol] { return error('TypeError: expected a Number') }
	n := primitive.to_number()
	return match name {
		'Float32Array' { u64(math.f32_bits(f32(n))) }
		'Float64Array' { math.f64_bits(n) }
		'Uint8ClampedArray' {
			if math.is_nan(n) || n <= 0 {
				u64(0)
			} else if n >= 255 {
				u64(255)
			} else {
				u64(math.round_to_even(n))
			}
		}
		else { u64(uint32_bits(n)) }
	}
}

fn typed_write(mut bytes []u8, pos int, width int, little bool, bits u64) {
	mut raw := bits
	for i in 0 .. width {
		at := if little { pos + i } else { pos + width - 1 - i }
		bytes[at] = u8(raw)
		raw >>= 8
	}
}

fn (t &TypedView) at(i int) Value {
	if i < 0 || i >= t.live_length() { return Value{} }
	return typed_read(t.buffer.obj.typed.bytes, t.offset + i * t.width, t.name, t.width, true)
}

fn (t &TypedView) put(i int, bits u64) {
	// A conversion hook may have resized or detached the underlying buffer.
	if i < 0 || i >= t.live_length() { return }
	mut buffer := t.buffer.obj.typed
	typed_write(mut buffer.bytes, t.offset + i * t.width, t.width, true, bits)
}

fn data_view_method(name string) bool {
	return name.len >= 7 && name.len <= 12 && name[..3] in ['get', 'set']
		&& name[3..] in ['Int8', 'Uint8', 'Int16', 'Uint16', 'Int32', 'Uint32', 'Float32', 'Float64',
			'BigInt64', 'BigUint64']
}

fn (mut vm Machine) data_view_call(t &TypedView, method string, args []Value) !Value {
	if !data_view_method(method) { return error('TypeError: invalid DataView operation') }
	write := method.starts_with('set')
	name := method[3..] + 'Array'
	width := typed_width(name)
	offset := vm.typed_index(args[0] or { Value{} }, typed_byte_limit)!
	bits := if write { vm.typed_bits(name, args[1] or { Value{} })! } else { u64(0) }
	if t.invalid() { return error('TypeError: invalid DataView') }
	if width > t.live_length() - offset {
		return error('RangeError: DataView access out of bounds')
	}
	flag := if write { 2 } else { 1 }
	little := (args[flag] or { Value{} }).truthy()
	mut buffer := t.buffer.obj.typed
	if write {
		typed_write(mut buffer.bytes, t.offset + offset, width, little, bits)
		return Value{}
	}
	return typed_read(buffer.bytes, t.offset + offset, name, width, little)
}
