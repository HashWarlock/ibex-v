module ibex

fn (mut vm Machine) structured_clone(args []Value) !Value {
	if args.len == 0 { return error('TypeError: structuredClone requires a value') }
	options := args[1] or { Value{} }
	if options.kind == .object {
		transfer := vm.get_property(options, 'transfer')!
		if transfer.kind != .undefined && (transfer.kind != .array || isnil(transfer.obj) || transfer.obj.items.len != 0) {
			return error('DataCloneError: transfer lists are unsupported')
		}
	}
	mut seen := map[u64]Value{}
	return vm.clone_node(args[0], 0, mut seen)
}

// Register destinations before following references. Repeated entries, cycles
// and views onto the same ArrayBuffer must all retain their aliasing.
fn (mut vm Machine) clone_node(v Value, depth int, mut seen map[u64]Value) !Value {
	vm.step()!
	if v.kind in [.native, .function, .symbol] { return error('DataCloneError: uncloneable value') }
	if v.kind !in [.array, .object] { return v }
	if isnil(v.obj) || v.is_proxy() || v.is_promise() || !isnil(v.obj.generator) || v.obj.is_arguments {
		return error('DataCloneError: uncloneable object')
	}
	id := u64(voidptr(v.obj))
	if previous := seen[id] { return previous }
	if depth >= 64 { return error('RangeError: structuredClone nesting exceeds 64') }
	vm.charge(160)!
	if v.obj.boxed != .undefined && v.obj.items.len > 0 {
		result := vm.boxed_constructor(builtin_tag(v), [v.obj.items[0]])!
		seen[id] = result
		return result
	}
	if v.is_typed() {
		view := v.obj.typed
		if view.invalid() { return error('DataCloneError: invalid view') }
		if view.name == 'ArrayBuffer' {
			vm.charge(256 + view.bytes.len)!
			dest := typed_object(&TypedView{ name: 'ArrayBuffer', length: view.bytes.len, max_bytes: view.max_bytes, bytes: view.bytes.clone() })
			seen[id] = dest
			return dest
		}
		buffer := vm.clone_node(view.buffer, depth + 1, mut seen)!
		dest := vm.make_view(view.name, buffer, view.offset, view.length, view.tracking)!
		seen[id] = dest
		return dest
	}
	if v.is_collection() {
		name := v.obj.collection.name
		if name !in ['Map', 'Set'] { return error('DataCloneError: uncloneable collection') }
		result := vm.collection_construct(name, [])!
		seen[id] = result
		length := v.obj.items.len
		for i := 0; i + 1 < length; i += 2 {
			if v.obj.is_hole(i) || i + 1 >= v.obj.items.len { continue }
			key := vm.clone_node(v.obj.items[i], depth + 1, mut seen)!
			item := v.obj.items[i + 1] or { Value{} }
			value := if name == 'Set' { key } else { vm.clone_node(item, depth + 1, mut seen)! }
			vm.collection_put(result, key, value)!
		}
		return result
	}
	if v.is_date() || v.is_regex() {
		result := if v.is_date() { vm.clone_date(v)! } else { vm.regex_constructor([v])! }
		seen[id] = result
		return result
	}
	if v.obj.error_kind != '' {
		result := vm.guest_error(v.obj.error_kind, v.field('message').str())!
		seen[id] = result
		mut cell := result.obj
		for field in ['stack', 'cause'] {
			if item := v.obj.fields[field] {
				cell.fields[field] = vm.clone_node(item, depth + 1, mut seen)!
			}
		}
		return result
	}
	result := if v.kind == .array && 'length' in v.obj.fields {
		vm.charge(96)!
		Value{
			kind: .array
			obj:  &Cell{
				fields: {
					'length': num(array_length_of(v.obj))
				}
			}
		}
	} else if v.kind == .array {
		vm.array_constructor([num(v.obj.items.len)])!
	} else {
		object({})
	}
	seen[id] = result
	for key in vm.own_keys(v, true)! {
		if !own_property(v, key) { continue }
		value := vm.get_property(v, key)!
		child := vm.clone_node(value, depth + 1, mut seen)!
		vm.set_property(result, key, child)!
	}
	return result
}
