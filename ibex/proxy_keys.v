module ibex

// Keep symbol keys distinct from strings through ownKeys validation. Reflect
// preserves mixed order, while Object.keys takes enumerable string keys only.
fn (mut vm Machine) proxy_all_keys(v Value) ![]Value {
	if !v.is_proxy() {
		strings := vm.own_keys(v, false)!
		symbols := if isnil(v.obj) { 0 } else { v.obj.meta().symbol_keys.len }
		vm.charge(64 * (strings.len + symbols))!
		mut keys := []Value{cap: strings.len + symbols}
		for key in strings { keys << text(key) }
		if symbols > 0 { keys << v.obj.meta().symbol_keys.values() }
		return keys
	}
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'ownKeys')!
	if trap.kind == .undefined { return vm.proxy_all_keys(p.target) }
	list := vm.call_with_this(trap, p.handler, [p.target])!
	if list.kind !in [.object, .array, .native, .function] {
		return error('TypeError: ownKeys trap must return an array-like object')
	}
	n := vm.get_property(list, 'length')!.to_number()
	if n > array_length_limit { return error('RangeError: too many Proxy keys') }
	count := if n > 0 { int(n) } else { 0 }
	vm.charge(160 * count)!
	mut keys := []Value{cap: count}
	mut seen := map[string]bool{}
	mut symbols := map[u64]bool{}
	for i in 0 .. count {
		vm.step()!
		key := vm.get_property(list, i.str())!
		match key.kind {
			.symbol {
				if u64(key.n) in symbols { return error('TypeError: duplicate Proxy key') }
				symbols[u64(key.n)] = true
			}
			.string_value {
				if key.s in seen { return error('TypeError: duplicate Proxy key') }
				seen[key.s] = true
			}
			else { return error('TypeError: ownKeys result must contain property keys') }
		}
		keys << key
	}
	extensible := vm.proxy_extensible(p.target)!
	actual := vm.proxy_all_keys(p.target)!
	if !extensible && keys.len != actual.len {
		return error('TypeError: ownKeys must match a non-extensible target')
	}
	for key in actual {
		vm.step()!
		if key.kind == .symbol {
			if u64(key.n) in symbols { continue }
			base := vm.proxy_base(p.target)!
			if extensible && !isnil(base.obj) && !base.obj.sealed { continue }
		} else {
			if key.s in seen { continue }
			if extensible {
				d := vm.get_descriptor(p.target, key.s)!
				if d.kind == .undefined || d.field('configurable').truthy() { continue }
			}
		}
		return error('TypeError: ownKeys cannot omit this key')
	}
	return keys
}

fn (mut vm Machine) proxy_keys(v Value, enumerable bool) ![]string {
	all := vm.proxy_all_keys(v)!
	vm.charge(24 * all.len)!
	mut keys := []string{cap: all.len}
	for key in all {
		if key.kind != .string_value { continue }
		if enumerable {
			vm.step()!
			if !vm.proxy_descriptor(v, key.s)!.field('enumerable').truthy() { continue }
		}
		keys << key.s
	}
	return keys
}
