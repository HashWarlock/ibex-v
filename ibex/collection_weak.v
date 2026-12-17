module ibex

// Associations live on the key, so a reachable WeakMap cannot keep a dead
// key alive, even if its value points back at the key. A distinct token in
// Cell.items identifies this collection across sessions sharing a host key.
// The token does not reference the collection. The key keeps an associated
// value until delete() or key collection, even if the map dies first.
fn (mut vm Machine) weak_access(collection Value, key Value, method string, value Value) !Value {
	write := method in ['set', 'add']
	if key.kind !in [.object, .array, .function, .native] && !(key.kind == .symbol && key.s != 'global') {
		if write { return error('TypeError: invalid weak collection key') }
		return if method == 'get' { Value{} } else { boolean(false) }
	}

	// Native methods can share a receiver Cell with each other. Intrinsics
	// and well-known symbols have permanent identity but no associated Cell.
	mut owner := key.obj
	if isnil(owner) { owner = collection.obj }
	slot := if key.kind in [.native, .symbol] { vm.collection_key(key)! } else { 'key' }
	token := collection.obj.items[0]
	id := u64(voidptr(token.obj)) | (u64(1) << 63)
	mut entry := owner.meta().private_slots[id] or {
		if !write { return if method == 'get' { Value{} } else { boolean(false) } }
		vm.charge(384)!
		binding := Value{ kind: .object, obj: &Cell{ items: [token] } }
		mut extra1 := owner.ensure_meta()
		extra1.private_slots[id] = binding
		binding
	}
	mut binding := entry.obj
	match method {
		'set', 'add' {
			if slot !in binding.fields { vm.charge(96 + slot.len)! }
			binding.fields[slot] = if collection.obj.collection.name == 'WeakSet' {
				boolean(true)
			} else {
				value
			}
			return collection
		}
		'get' { return binding.fields[slot] or { Value{} } }
		'has' { return boolean(slot in binding.fields) }
		'delete' {
			if slot !in binding.fields { return boolean(false) }
			binding.fields.delete(slot)
			if binding.fields.len == 0 {
				mut extra2 := owner.ensure_meta()
				extra2.private_slots.delete(id)
			}
			return boolean(true)
		}
		else { return error('TypeError: invalid weak collection method') }
	}
}
