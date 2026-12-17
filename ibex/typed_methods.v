module ibex

import math
import strings

fn (mut vm Machine) typed_source_length(src Value, limit int) !int {
	if src.kind in [.null_value, .undefined] {
		return error('TypeError: expected an array-like source')
	}
	// Never trust a user-defined length when reading directly from bytes.
	if src.is_typed_array() {
		if src.obj.typed.invalid() { return error('TypeError: invalid source view') }
		if src.obj.typed.live_length() > limit {
			return error('RangeError: source exceeds destination')
		}
		return src.obj.typed.live_length()
	}
	value := vm.big_primitive(vm.get_property(src, 'length')!)!
	if value.kind in [.bigint, .symbol] { return error('TypeError: invalid source length') }
	n := value.to_number()
	if n <= 0 || math.is_nan(n) { return 0 }
	return vm.typed_index(num(n), limit)
}

fn (mut vm Machine) typed_copy(dst &TypedView, src Value, start int, count int) ! {
	if src.is_typed_array() && bigint_view(dst.name) != bigint_view(src.obj.typed.name) {
		return error('TypeError: cannot mix Number and BigInt views')
	}
	if count == 0 { return }
	if src.is_typed_array() {
		t := src.obj.typed
		end := t.offset + count * t.width
		mut buffer := dst.buffer.obj.typed
		if dst.name == t.name {
			// V's copy uses memmove, preserving overlaps and floating-point bit patterns.
			for _ in 0 .. (count * t.width / 4096) { vm.step()! }
			base := dst.offset + start * dst.width
			copy(mut buffer.bytes[base..], t.buffer.obj.typed.bytes[t.offset..end])
			return
		}
		if strict_equal(dst.buffer, t.buffer) {
			// Reinterpreting overlapping views can overwrite later source elements.
			vm.charge(count * t.width)!
			saved := buffer.bytes[t.offset..end].clone()
			for i in 0 .. count {
				vm.step()!
				dst.put(start + i, vm.typed_bits(dst.name, typed_read(saved, i * t.width, t.name, t.width, true))!)
			}
			return
		}
		for i in 0 .. count {
			vm.step()!
			dst.put(start + i, vm.typed_bits(dst.name, t.at(i))!)
		}
		return
	}
	for i in 0 .. count {
		vm.step()!
		item := if src.kind == .array && i < src.obj.items.len {
			src.at(i)
		} else {
			vm.get_property(src, i.str())!
		}
		dst.put(start + i, vm.typed_bits(dst.name, item)!)
	}
}

fn (mut vm Machine) typed_method(t &TypedView, method string, receiver Value, args []Value) !Value {
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	length := t.live_length()
	match method {
		'resize', 'transfer', 'transferToFixedLength' {
			return vm.buffer_change(receiver, method, first)
		}
		'every', 'some', 'find', 'findIndex', 'forEach' {
			if first.kind !in [.native, .function] {
				return error('TypeError: expected a callback')
			}
			for i in 0 .. length {
				vm.step()!
				item := t.at(i)
				test := vm.call_with_this(first, second, [item, num(i), receiver])!.truthy()
				if method == 'every' && !test { return boolean(false) }
				if method == 'some' && test { return boolean(true) }
				if method == 'find' && test { return item }
				if method == 'findIndex' && test { return num(i) }
			}
			if method in ['every', 'some'] { return boolean(method == 'every') }
			if method == 'findIndex' { return num(-1) }
			return Value{}
		}
		'sort', 'toSorted' { return vm.typed_sort(receiver, first, method == 'toSorted') }
		'at' { return t.at(relative_index(first, length)) }
		'set' {
			start := vm.typed_index(second, typed_byte_limit)!
			if t.invalid() { return error('TypeError: invalid typed array') }
			size := t.live_length()
			if start > size { return error('RangeError: invalid target offset') }
			count := vm.typed_source_length(first, size - start)!
			vm.typed_copy(t, first, start, count)!
			return Value{}
		}
		'fill' {
			n := vm.typed_bits(t.name, first)!
			if t.invalid() { return error('TypeError: invalid typed array') }
			start := slice_index(second, 0, length)
			end := slice_index(args[2] or { Value{} }, length, length)
			for i := start; i < end; i++ {
				vm.step()!
				t.put(i, n)
			}
			return receiver
		}
		'slice', 'subarray' {
			start := slice_index(first, 0, length)
			end := slice_index(second, length, length)
			count := math.max(0, end - start)
			base := t.offset + start * t.width
			if method == 'subarray' {
				tracking := t.tracking && second.kind == .undefined
				if ctor := receiver.obj.fields['constructor'] {
					if ctor.kind !in [.object, .function, .native, .undefined] {
						return error('TypeError: invalid constructor')
					}
					if ctor.kind != .undefined {
						species := vm.symbol_lookup(ctor, well_known_symbol('species'))!
						if species.kind !in [.undefined, .null_value] {
							mut argv := [species, t.buffer, num(base)]
							if !tracking { argv << num(count) }
							result := vm.construct(argv)!
							if !result.is_typed_array() || bigint_view(t.name) != bigint_view(result.obj.typed.name) {
								return error('TypeError: constructor must return a compatible typed array')
							}
							return result
						}
					}
				}
				return vm.make_view(t.name, t.buffer, base, count, tracking)
			}
			size := count * t.width
			buffer := vm.typed_buffer(size)!
			mut storage := buffer.obj.typed
			if t.name == 'ArrayBuffer' {
				copy(mut storage.bytes, t.bytes[base..base + size])
				return buffer
			}
			copy(mut storage.bytes, t.buffer.obj.typed.bytes[base..base + size])
			return vm.typed_view(t.name, buffer, 0, count)
		}
		'join', 'toString' {
			sep := if first.kind == .undefined || method == 'toString' { ',' } else { first.str() }
			mut out := strings.new_builder(64)
			for i in 0 .. length {
				vm.step()!
				if i > 0 {
					vm.charge(sep.len)!
					out.write_string(sep)
				}
				part := t.at(i).str()
				vm.charge(part.len)!
				out.write_string(part)
			}
			return text(out.str())
		}
		else { return error('TypeError: invalid typed array operation') }
	}
}
