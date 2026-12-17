module ibex

const well_known_symbols = ['iterator', 'asyncIterator', 'hasInstance', 'isConcatSpreadable', 'match',
	'matchAll', 'replace', 'search', 'species', 'split', 'toPrimitive', 'toStringTag', 'unscopables',
	'dispose', 'asyncDispose']

// Reserve the low IDs for language intrinsics. The text is descriptive only,
// so even an identical string or a fresh Symbol("Symbol.iterator") is distinct.
fn well_known_symbol(name string) Value {
	index := well_known_symbols.index(name)
	if index < 0 { return Value{} }
	return Value{ kind: .symbol, n: f64(index + 1), s: 'well-known', label: 'Symbol.' + name }
}

// Array.prototype stores the realm's single unscopables table. It has a null
// prototype so inherited Object properties cannot hide names in a scope.
fn array_unscopables(mut cell Cell) {
	mut table := &Cell{ null_proto: true, non_extensible: true, frozen: true, sealed: true }
	for key in ['at', 'copyWithin', 'entries', 'fill', 'find', 'findIndex', 'findLast', 'findLastIndex',
		'flat', 'flatMap', 'includes', 'keys', 'toReversed', 'toSorted', 'toSpliced', 'values'] {
		table.fields[key] = boolean(true)
	}
	key := well_known_symbol('unscopables')
	mut extra1 := cell.ensure_meta()
	extra1.symbol_keys[u64(key.n)] = key
	mut extra2 := cell.ensure_meta()
	extra2.symbol_slots[u64(key.n)] = Value{ kind: .object, obj: table }
}

fn (mut vm Machine) symbol_get(v Value, key string) !Value {
	if v.kind == .native {
		if key in ['for', 'keyFor'] { return native_fn('Symbol.' + key) }
		if key == 'name' { return text('Symbol') }
		return well_known_symbol(key)
	}
	if key == 'description' && v.s != 'anonymous' { return text(v.label) }
	if key in ['toString', 'valueOf'] {
		vm.charge(192)!
		return Value{ kind: .native, label: 'Symbol.' + key, obj: &Cell{ items: [v] } }
	}
	return Value{}
}

fn (mut vm Machine) symbol_call(callee Value, args []Value) !Value {
	first := args[0] or { Value{} }
	match callee.label {
		'Symbol', 'Symbol.for' {
			if first.kind == .symbol {
				return error('TypeError: Cannot convert a Symbol value to a string')
			}
			registered := callee.label == 'Symbol.for'
			anonymous := !registered && first.kind == .undefined
			label := if anonymous { '' } else { first.str() }
			if registered {
				if found := vm.symbol_registry[label] { return found }
			}
			vm.charge(256 + label.len)!
			vm.next_key++
			sym := Value{
				kind:  .symbol
				n:     f64(1024 + vm.next_key)
				s:     if registered {
					'global'
				} else if anonymous {
					'anonymous'
				} else {
					'local'
				}
				label: label
				obj:   &Cell{}
			}
			if registered { vm.symbol_registry[label] = sym }
			return sym
		}
		'Symbol.keyFor' {
			if first.kind != .symbol { return error('TypeError: Symbol.keyFor requires a symbol') }
			return if first.s == 'global' { text(first.label) } else { Value{} }
		}
		'Symbol.valueOf', 'Symbol.toString' {
			if isnil(callee.obj) || callee.obj.items.len == 0 {
				return error('TypeError: invalid Symbol receiver')
			}
			sym := callee.obj.items[0]
			if callee.label == 'Symbol.valueOf' { return sym }
			vm.charge(sym.label.len + 8)!
			return text(sym.str())
		}
		'Object.getOwnPropertySymbols' {
			if first.kind in [.undefined, .null_value] {
				return error('TypeError: expected an object')
			}
			vm.charge(128)!
			if first.is_proxy() {
				mut symbols := []Value{}
				for key in vm.proxy_all_keys(first)! {
					if key.kind == .symbol {
						vm.charge(64)!
						symbols << key
					}
				}
				return array_value(symbols)
			}
			if isnil(first.obj) { return array_value([]) }
			vm.charge(64 * first.obj.meta().symbol_keys.len)!
			return array_value(first.obj.meta().symbol_keys.values())
		}
		'Symbol.iteratorOpen' { return vm.iterator_open(first) }
		'Symbol.iteratorNext' { return vm.iterator_next(first) }
		'Symbol.iteratorClose' {
			if (args[1] or { Value{} }).truthy() {
				vm.iterator_close_pending(first)!
			} else {
				vm.iterator_close(first)!
			}
			return Value{}
		}
		'Symbol.self' { return Value{ kind: .object, obj: callee.obj } }
		'Symbol.values', 'Symbol.keys', 'Symbol.entries' { return vm.sequence_iterator(callee) }
		'Symbol.next' { return vm.sequence_next(callee) }
		else { return error('TypeError: invalid Symbol operation') }
	}
}

fn (v Value) has_custom_iterator() bool {
	if isnil(v.obj) { return false }
	id := u64(well_known_symbol('iterator').n)
	return (!isnil(v.obj.generator) && !v.is_async_generator()) || id in v.obj.meta().symbol_slots
		|| (!isnil(v.obj.prototype) && id in v.obj.prototype.meta().symbol_slots)
}

fn (mut vm Machine) symbol_find(v Value, key Value) !(Value, bool) {
	mut cursor := v.obj
	for !isnil(cursor) {
		if item := cursor.meta().symbol_slots[u64(key.n)] { return item, true }
		cursor = cursor.prototype
		if !isnil(cursor) { vm.step()! }
	}
	if key.s == 'well-known' {
		if key.label == 'Symbol.unscopables' && v.kind == .array {
			proto := vm.load_intrinsic('#ArrayPrototype')
			if isnil(proto.obj) { return Value{}, false }
			if table := proto.obj.meta().symbol_slots[u64(key.n)] { return table, true }
		}
		if key.label == 'Symbol.species' && v.kind == .native && (v.label in ['Array', 'RegExp',
			'Promise', 'collection:Map', 'collection:Set'] || (v.label.starts_with('typed:') && v.label != 'typed:DataView')) {
			return v, true
		}
		if key.label == 'Symbol.asyncIterator' && v.is_async_generator() {
			return Value{ kind: .native, label: 'Symbol.self', obj: v.obj }, true
		}
		if key.label == 'Symbol.iterator' {
			if !isnil(v.obj) && !isnil(v.obj.generator) && !v.is_async_generator() {
				return Value{ kind: .native, label: 'Symbol.self', obj: v.obj }, true
			}
			if v.is_collection() {
				name := v.obj.collection.name
				if name == 'Iterator' {
					return Value{ kind: .native, label: 'Symbol.self', obj: v.obj }, true
				}
				if name in ['Map', 'Set'] {
					method := if name == 'Map' { 'entries' } else { 'values' }
					return vm.collection_get(v, method)!, true
				}
			}
			if v.kind in [.array, .string_value] || v.is_typed_array() {
				return Value{ kind: .native, label: 'Symbol.values', obj: v.obj, s: v.s }, true
			}
		}
		if key.label == 'Symbol.toStringTag' {
			if v.is_async_generator() { return text('AsyncGenerator'), true }
			if !isnil(v.obj) && !isnil(v.obj.generator) { return text('Generator'), true }
			if v.is_collection() {
				if v.obj.collection.name == 'Iterator' && v.obj.items.len > 0 {
					source := v.obj.items[0]
					tag := if source.is_collection() { source.obj.collection.name } else { 'Array' }
					return text(tag + ' Iterator'), true
				}
				return text(v.obj.collection.name), true
			}
			if v.is_typed() { return text(v.obj.typed.name), true }
			if v.is_promise() { return text('Promise'), true }
			if v.kind == .symbol { return text('Symbol'), true }
		}
	}
	return Value{}, false
}

fn (mut vm Machine) symbol_lookup(v Value, key Value) !Value {
	if v.is_proxy() { return vm.proxy_symbol_get(v, key, v) }
	if v.kind in [.undefined, .null_value] {
		return error('TypeError: cannot read symbol property')
	}
	item, _ := vm.symbol_find(v, key)!
	return item
}

fn (mut vm Machine) symbol_has(v Value, key Value) !bool {
	if v.is_proxy() { return vm.proxy_symbol_has(v, key) }
	if v.kind !in [.array, .function, .object, .native] {
		return error('TypeError: expected an object')
	}
	_, found := vm.symbol_find(v, key)!
	return found
}

fn (mut vm Machine) symbol_store(v Value, key Value, val Value) ! {
	if v.is_proxy() {
		if !vm.proxy_symbol_set(v, key, val, v)! {
			return error('TypeError: Proxy rejected symbol write')
		}
		return
	}
	if isnil(v.obj) || v.kind !in [.array, .object, .function, .native] {
		return error('TypeError: invalid symbol property receiver')
	}
	mut cell := v.obj
	id := u64(key.n)
	if cell.frozen || (cell.non_extensible && id !in cell.meta().symbol_slots) { return }
	if id !in cell.meta().symbol_slots {
		vm.charge(192)!
		mut extra3 := cell.ensure_meta()
		extra3.symbol_keys[id] = key
	}
	if val.kind == .function && val.label == '<method>' {
		vm.charge(key.label.len + 2)!
		mut extra4 := cell.ensure_meta()
		extra4.symbol_slots[id] = Value{ ...val, label: '[' + key.label + ']' }
	} else {
		mut extra5 := cell.ensure_meta()
		extra5.symbol_slots[id] = val
	}
}

fn (mut vm Machine) symbol_delete(v Value, key Value) !bool {
	if v.is_proxy() { return vm.proxy_symbol_delete(v, key) }
	if isnil(v.obj) { return true }
	mut cell := v.obj
	id := u64(key.n)
	if id !in cell.meta().symbol_slots { return true }
	if cell.sealed || cell.frozen { return false }
	mut extra6 := cell.ensure_meta()
	extra6.symbol_keys.delete(id)
	mut extra7 := cell.ensure_meta()
	extra7.symbol_slots.delete(id)
	return true
}
