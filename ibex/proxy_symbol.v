module ibex

// Symbol slots use identity rather than stringified descriptions.
fn (mut vm Machine) proxy_base(v Value) !Value {
	mut target := v
	for target.is_proxy() {
		vm.step()!
		if target.obj.proxy.handler.kind == .undefined {
			return error('TypeError: operation on a revoked Proxy')
		}
		target = target.obj.proxy.target
	}
	return target
}

fn (mut vm Machine) proxy_symbol_get(v Value, key Value, receiver Value) !Value {
	if !v.is_proxy() { return vm.symbol_lookup(v, key) }
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'get')!
	if trap.kind == .undefined { return vm.proxy_symbol_get(p.target, key, receiver) }
	result := vm.call_with_this(trap, p.handler, [p.target, key, receiver])!
	vm.proxy_check_symbol(p.target, key, result, false)!
	return result
}

fn (mut vm Machine) proxy_symbol_set(v Value, key Value, value Value, receiver Value) !bool {
	if v.is_proxy() {
		p := vm.proxy_enter(v)!
		defer { vm.proxy_depth-- }
		trap := vm.proxy_trap(p, 'set')!
		if trap.kind == .undefined { return vm.proxy_symbol_set(p.target, key, value, receiver) }
		ok := vm.call_with_this(trap, p.handler, [p.target, key, value, receiver])!.truthy()
		if ok { vm.proxy_check_symbol(p.target, key, value, false)! }
		return ok
	}
	if !isnil(v.obj) && v.obj.frozen && u64(key.n) in v.obj.meta().symbol_slots { return false }
	base := vm.proxy_base(receiver)!
	if isnil(base.obj) || base.obj.frozen || (base.obj.non_extensible && u64(key.n) !in base.obj.meta().symbol_slots) {
		return false
	}
	vm.symbol_store(base, key, value)!
	return true
}

fn (mut vm Machine) proxy_check_symbol(v Value, key Value, value Value, absent bool) ! {
	base := vm.proxy_base(v)!
	if isnil(base.obj) { return }
	if own := base.obj.meta().symbol_slots[u64(key.n)] {
		if absent {
			if base.obj.sealed || base.obj.non_extensible {
				return error('TypeError: cannot hide symbol property')
			}
		} else if base.obj.frozen && !same_value(value, own) {
			return error('TypeError: Proxy trap contradicts a frozen symbol property')
		}
	}
}

fn (mut vm Machine) proxy_symbol_has(v Value, key Value) !bool {
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'has')!
	if trap.kind == .undefined { return vm.symbol_has(p.target, key) }
	ok := vm.call_with_this(trap, p.handler, [p.target, key])!.truthy()
	if !ok { vm.proxy_check_symbol(p.target, key, Value{}, true)! }
	return ok
}

fn (mut vm Machine) proxy_symbol_delete(v Value, key Value) !bool {
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'deleteProperty')!
	if trap.kind == .undefined { return vm.symbol_delete(p.target, key) }
	ok := vm.call_with_this(trap, p.handler, [p.target, key])!.truthy()
	if ok { vm.proxy_check_symbol(p.target, key, Value{}, true)! }
	return ok
}
