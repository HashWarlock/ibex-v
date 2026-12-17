module ibex

// Iterator records hold the next method captured at acquisition. Resolve
// return only on abrupt completion, since the iterator may change it.
fn (mut vm Machine) iterator_open(source Value) !Value {
	method := vm.symbol_lookup(source, well_known_symbol('iterator'))!
	if method.kind !in [.function, .native] { return error('TypeError: Value is not iterable') }
	iterator := vm.call_with_this(method, source, [])!
	if iterator.kind !in [.object, .array, .function, .native] {
		return error('TypeError: iterator must be an object')
	}
	next := vm.get_property(iterator, 'next')!
	vm.charge(256)!
	return Value{ kind: .object, obj: &Cell{ items: [iterator, next] } }
}

fn (mut vm Machine) iterator_next(record Value) !Value {
	vm.step()!
	if isnil(record.obj) || record.obj.items.len != 2 {
		return error('TypeError: invalid iterator record')
	}
	result := vm.call_with_this(record.obj.items[1], record.obj.items[0], [])!
	if result.kind !in [.object, .array, .function, .native] {
		return error('TypeError: iterator.next() must return an object')
	}
	return result
}

fn (mut vm Machine) iterator_close(record Value) ! {
	if isnil(record.obj) || record.obj.items.len != 2 {
		return error('TypeError: invalid iterator record')
	}
	iterator := record.obj.items[0]
	method := vm.get_property(iterator, 'return')!
	if method.kind in [.undefined, .null_value] { return }
	result := vm.call_with_this(method, iterator, [])!
	if result.kind !in [.object, .array, .function, .native] {
		return error('TypeError: iterator.return() must return an object')
	}
}

// IteratorClose preserves a pending guest throw even if return() throws.
// Resource or capability errors still escape, as in the bytecode unwinder.
fn (mut vm Machine) iterator_close_pending(record Value) ! {
	depth := vm.frames.len
	thrown, pending := vm.thrown, vm.has_thrown
	vm.has_thrown = false
	vm.iterator_close(record) or {
		if vm.exit_code != 1 { return err }
		vm.frames.trim(depth)
	}
	vm.thrown, vm.has_thrown = thrown, pending
}

fn (mut vm Machine) symbol_iterable(v Value) !Value {
	return vm.symbol_array_from(v, Value{}, Value{})
}

fn (mut vm Machine) symbol_array_from(source Value, mapper Value, receiver Value) !Value {
	record := vm.iterator_open(source)!
	vm.charge(128)!
	mut out := &Cell{}
	for {
		result := vm.iterator_next(record)!
		if vm.get_property(result, 'done')!.truthy() { break }
		item := vm.get_property(result, 'value')!
		if out.items.len >= array_length_limit {
			vm.iterator_close(record)!
			return error('RangeError: too many elements')
		}
		vm.charge(64)!
		if mapper.kind == .undefined {
			out.items << item
		} else {
			mapped := vm.call_with_this(mapper, receiver, [item, num(out.items.len)]) or {
				if vm.exit_code != 1 { return err }
				vm.iterator_close_pending(record)!
				return err
			}
			out.items << mapped
		}
	}
	return Value{ kind: .array, obj: out }
}

// Cursor state lives in Cell.items so checkpoints capture it with its source.
// A negative offset permanently marks exhaustion even if the array grows.
fn (mut vm Machine) sequence_iterator(callee Value) !Value {
	source := if isnil(callee.obj) {
		text(callee.s)
	} else {
		Value{ kind: if isnil(callee.obj.typed) { Kind.array } else { Kind.object }, obj: callee.obj }
	}
	if source.is_typed_array() && source.obj.typed.invalid() {
		return error('TypeError: invalid typed array iterator')
	}
	vm.charge(768)!
	mut cell := &Cell{ items: [source, num(0), text(callee.label)] }
	cell.fields['next'] = Value{ kind: .native, label: 'Symbol.next', obj: cell }
	mut extra1 := cell.ensure_meta()
	extra1.descriptors['next'] = PropertyFlags{ enumerable: false }
	mut proto := &Cell{}
	mut extra2 := proto.ensure_meta()
	extra2.symbol_slots[u64(well_known_symbol('iterator').n)] = Value{ kind: .native, label: 'Symbol.self', obj: cell }
	mut extra3 := proto.ensure_meta()
	extra3.symbol_slots[u64(well_known_symbol('toStringTag').n)] = text(if source.kind == .string_value {
		'String Iterator'
	} else {
		'Array Iterator'
	})
	cell.prototype = proto
	return Value{ kind: .object, obj: cell }
}

fn (mut vm Machine) sequence_next(callee Value) !Value {
	mut cell := callee.obj
	if isnil(cell) || cell.items.len != 3 { return error('TypeError: invalid sequence iterator') }
	vm.charge(320)!
	source := cell.items[0]
	mode := cell.items[2].s
	pos := int(cell.items[1].n)
	mut next := -1
	mut value := Value{}
	if pos >= 0 {
		if source.is_typed_array() && source.obj.typed.invalid() {
			return error('TypeError: invalid typed array iterator')
		}
		if source.kind == .string_value && pos < source.s.len {
			next = pos + utf8_char_len(source.s[pos])
			if next > source.s.len { next = source.s.len }
			value = text(source.s[pos..next])
		} else if source.kind == .array && pos < array_length_of(source.obj) {
			next = pos + 1
			value = if pos < source.obj.items.len {
				source.at(pos)
			} else {
				vm.get_property(source, pos.str())!
			}
		} else if source.is_typed_array() && pos < source.obj.typed.live_length() {
			next = pos + 1
			value = source.obj.typed.at(pos)
		}
	}
	if next >= 0 {
		if mode == 'Symbol.keys' { value = num(pos) }
		if mode == 'Symbol.entries' {
			vm.charge(256)!
			value = array_value([num(pos), value])
		}
	}
	cell.items[1] = num(next)
	return object({
		'value': value
		'done':  boolean(next < 0)
	})
}
