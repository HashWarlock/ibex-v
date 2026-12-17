module ibex

import math

const collection_names = ['Map', 'Set', 'WeakMap', 'WeakSet']

// Keep strong references in Cell.items so checkpoint traversal reaches
// each Map/Set key, value and iterator source. Collection.index points to key slots
// in the alternating [key, value, ...] array. Deleted slots stay as holes
// because an outstanding JS iterator may still hold an offset into the array.
@[heap]
struct Collection {
	name string
	mode string
mut:
	index  map[string]int
	cursor int
}

fn copy_collection(c &Collection) &Collection {
	if isnil(c) { return unsafe { nil } }
	return &Collection{ name: c.name, mode: c.mode, index: c.index.clone(), cursor: c.cursor }
}

fn (v Value) is_collection() bool {
	return v.kind == .object && !isnil(v.obj) && !isnil(v.obj.collection)
}

fn (v Value) is_weak_collection() bool {
	return v.is_collection() && v.obj.collection.name in ['WeakMap', 'WeakSet']
}

// SameValueZero compares numbers by bits except for signed zero and NaN.
// Reference keys stay live in Cell.items, keeping their identity stable.
fn (mut vm Machine) collection_key(key Value) !string {
	return match key.kind {
		.string_value {
			vm.charge(1 + key.s.len)!
			's' + key.s
		}
		.bigint {
			vm.charge(1 + key.s.len)!
			'i' + key.s
		}
		.symbol { 'y' + u64(key.n).str() }
		.number {
			if math.is_nan(key.n) {
				'nan'
			} else if key.n == 0 {
				'n0'
			} else {
				'n' + math.f64_bits(key.n).str()
			}
		}
		.undefined { 'undefined' }
		.null_value { 'null' }
		.boolean {
			if key.n == 0 { 'false' } else { 'true' }
		}
		.native {
			vm.charge(key.label.len + key.s.len + 48)!
			'f${u64(voidptr(key.obj))}:${key.label.len}:' + key.label + key.s
		}
		else { 'r${int(key.kind)}:${u64(voidptr(key.obj))}' }
	}
}

fn (mut vm Machine) collection_put(dst Value, key Value, value Value) ! {
	if dst.is_weak_collection() {
		vm.weak_access(dst, key, 'set', value)!
		return
	}
	mut cell := dst.obj
	mut data := cell.collection
	id := vm.collection_key(key)!
	if offset := data.index[id] {
		if data.name == 'Map' { cell.items[offset + 1] = value }
		return
	}
	vm.charge(224 + id.len)!
	canonical := if key.kind == .number && key.n == 0 { num(0) } else { key }
	data.index[id] = cell.items.len
	cell.items << canonical
	cell.items << if data.name == 'Set' { canonical } else { value }
}

fn (mut vm Machine) collection_construct(name string, args []Value) !Value {
	if name !in collection_names { return error('TypeError: invalid collection constructor') }
	vm.charge(256)!
	mut cell := &Cell{ collection: &Collection{ name: name } }
	dst := Value{ kind: .object, obj: cell }
	if dst.is_weak_collection() {
		vm.charge(256)!
		cell.items << object({})
	}
	source := args[0] or { Value{} }
	if source.kind in [.undefined, .null_value] { return dst }
	vm.collection_load(dst, source, Value{})!
	return dst
}

// Consume one item at a time. Both getters on an entry and a groupBy
// callback can affect subsequent yields or terminate the iterator early.
fn (mut vm Machine) collection_load(dst Value, source Value, callback Value) ! {
	if source.kind == .array && !isnil(source.obj) && !source.has_custom_iterator() {
		for i := 0; i < source.obj.items.len; i++ {
			vm.step()!
			vm.collection_include(dst, source.obj.items[i], callback, i)!
		}
		return
	}
	record := vm.iterator_open(source)!
	for i := 0; ; i++ {
		next := vm.iterator_next(record)!
		if vm.get_property(next, 'done')!.truthy() { break }
		item := vm.get_property(next, 'value')!
		vm.collection_include(dst, item, callback, i) or {
			if vm.exit_code == 1 { vm.iterator_close_pending(record)! }
			return err
		}
	}
}

fn (mut vm Machine) collection_include(dst Value, item Value, callback Value, index int) ! {
	if callback.kind != .undefined {
		key := vm.apply(callback, [item, num(index)])!
		id := vm.collection_key(key)!
		if slot := dst.obj.collection.index[id] {
			mut group := dst.obj.items[slot + 1].obj
			if group.items.len >= array_length_limit { return error('RangeError: group too large') }
			vm.charge(64)!
			group.items << item
		} else {
			vm.charge(192)!
			vm.collection_put(dst, key, array_value([item]))!
		}
		return
	}
	if dst.obj.collection.name in ['Set', 'WeakSet'] {
		return vm.collection_put(dst, item, item)
	}
	if item.kind !in [.object, .array, .function, .native] {
		return error('TypeError: expected a key and value pair')
	}
	key := vm.get_property(item, '0')!
	value := vm.get_property(item, '1')!
	vm.collection_put(dst, key, value)!
}

fn (mut vm Machine) collection_get(v Value, key string) !Value {
	if v.kind == .native {
		if v.label == 'collection:Map' && key == 'groupBy' { return native_fn('coll:groupBy') }
		return Value{}
	}
	if !v.is_collection() { return error('TypeError: invalid collection') }
	if key in v.obj.fields || key in v.obj.meta().descriptors { return vm.lookup_object(v, key) }
	c := v.obj.collection
	if c.name == 'Iterator' {
		if key == 'next' { return Value{ kind: .native, label: 'coll:next', obj: v.obj } }
		return vm.lookup_object(v, key)
	}
	if key == 'constructor' { return native_fn('collection:' + c.name) }
	if v.is_weak_collection() {
		if key in ['has', 'delete', 'toString'] || (c.name == 'WeakSet' && key == 'add')
			|| (c.name == 'WeakMap' && key in ['get', 'set']) {
			return Value{ kind: .native, label: 'coll:' + key, obj: v.obj }
		}
		return vm.lookup_object(v, key)
	}
	if key == 'size' { return num(c.index.len) }
	if key in ['keys', 'values', 'entries', 'has', 'delete', 'clear', 'forEach', 'toString']
		|| (c.name == 'Map' && key in ['get', 'set'])
		|| (c.name == 'Set' && key == 'add') {
		method := if c.name == 'Set' && key == 'keys' { 'values' } else { key }
		return Value{ kind: .native, label: 'coll:' + method, obj: v.obj }
	}
	return vm.lookup_object(v, key)
}

fn (mut vm Machine) collection_group(args []Value) !Value {
	callback := args[1] or { Value{} }
	if callback.kind !in [.native, .function] {
		return error('TypeError: expected a grouping function')
	}
	dst := vm.collection_construct('Map', [])!
	vm.collection_load(dst, args[0] or { Value{} }, callback)!
	return dst
}

fn (mut vm Machine) collection_call(callee Value, args []Value) !Value {
	if callee.label == 'coll:groupBy' { return vm.collection_group(args) }
	mut cell := callee.obj
	if isnil(cell) || isnil(cell.collection) {
		return error('TypeError: invalid collection method')
	}
	mut data := cell.collection
	receiver := Value{ kind: .object, obj: cell }
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	if receiver.is_weak_collection() && callee.label != 'coll:toString' {
		return vm.weak_access(receiver, first, callee.label[5..], second)
	}
	match callee.label {
		'coll:set', 'coll:add' {
			vm.collection_put(receiver, first, second)!
			return receiver
		}
		'coll:get', 'coll:has', 'coll:delete' {
			id := vm.collection_key(first)!
			offset := data.index[id] or {
				return if callee.label == 'coll:get' { Value{} } else { boolean(false) }
			}
			if callee.label == 'coll:get' { return cell.items[offset + 1] }
			if callee.label == 'coll:delete' {
				cell.mark_hole(offset)
				cell.items[offset] = Value{}
				cell.items[offset + 1] = Value{}
				data.index.delete(id)
			}
			return boolean(true)
		}
		'coll:clear' {
			// Complete all budget checks before mutating the backing store.
			for _ in 0 .. data.index.len { vm.step()! }
			for _, offset in data.index {
				cell.mark_hole(offset)
				cell.items[offset] = Value{}
				cell.items[offset + 1] = Value{}
			}
			data.index.clear()
			return Value{}
		}
		'coll:forEach' {
			if first.kind !in [.function, .native] {
				return error('TypeError: expected a callback')
			}
			// Re-read length because a callback may add or delete entries.
			for i := 0; i < cell.items.len; i += 2 {
				vm.step()!
				if cell.is_hole(i) { continue }
				vm.call_with_this(first, second, [cell.items[i + 1], cell.items[i], receiver])!
			}
			return Value{}
		}
		'coll:keys', 'coll:values', 'coll:entries' {
			return vm.collection_iterator(receiver, callee.label[5..])
		}
		'coll:next' {
			vm.charge(320)!
			value, done := vm.collection_next(receiver)!
			return object({
				'value': value
				'done':  boolean(done)
			})
		}
		'coll:toString' { return text('[object ${data.name}]') }
		else { return error('TypeError: unknown collection method') }
	}
}

fn (mut vm Machine) collection_iterator(source Value, mode string) !Value {
	vm.charge(256)!
	return Value{ kind: .object, obj: &Cell{ items: [source], collection: &Collection{ name: 'Iterator', mode: mode } } }
}

fn (mut vm Machine) collection_next(iterator Value) !(Value, bool) {
	mut it := iterator.obj.collection
	if it.cursor < 0 { return Value{}, true }
	source := iterator.obj.items[0]
	cell := source.obj
	if source.kind == .array && it.cursor < cell.items.len {
		vm.step()!
		index := it.cursor
		it.cursor++
		if it.mode == 'keys' { return num(index), false }
		if it.mode == 'values' { return cell.items[index], false }
		vm.charge(256)!
		return array_value([num(index), cell.items[index]]), false
	}
	for it.cursor < cell.items.len {
		vm.step()!
		i := it.cursor
		it.cursor += 2
		if cell.is_hole(i) { continue }
		if it.mode == 'keys' { return cell.items[i], false }
		if it.mode == 'values' { return cell.items[i + 1], false }
		vm.charge(256)!
		return array_value([cell.items[i], cell.items[i + 1]]), false
	}
	it.cursor = -1
	return Value{}, true
}

fn (mut vm Machine) collection_iterable(v Value) !Value {
	if !v.is_collection() { return error('TypeError: expected a collection') }
	if v.is_weak_collection() { return error('TypeError: Weak collections are not iterable') }
	iterator := match v.obj.collection.name {
		'Map' { vm.collection_iterator(v, 'entries')! }
		'Set' { vm.collection_iterator(v, 'values')! }
		else { v }
	}
	vm.charge(128)!
	mut out := &Cell{}
	for {
		item, done := vm.collection_next(iterator)!
		if done { break }
		if out.items.len >= array_length_limit { return error('RangeError: oversized iterable') }
		vm.charge(64)!
		out.items << item
	}
	return Value{ kind: .array, obj: out }
}
