module ibex

fn (mut vm Machine) proxy_prototype(v Value) !Value {
	if !v.is_proxy() { return vm.prototype_of(v) }
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'getPrototypeOf')!
	if trap.kind == .undefined { return vm.proxy_prototype(p.target) }
	proto := vm.call_with_this(trap, p.handler, [p.target])!
	if proto.kind !in [.array, .object, .function, .native, .null_value] {
		return error('TypeError: invalid Proxy prototype')
	}
	if !vm.proxy_extensible(p.target)! && !strict_equal(proto, vm.proxy_prototype(p.target)!) {
		return error('TypeError: Proxy cannot hide a fixed prototype')
	}
	return proto
}

fn (mut vm Machine) proxy_set_proto(v Value, proto Value) !bool {
	if proto.kind !in [.array, .object, .function, .native, .null_value] {
		return error('TypeError: invalid prototype')
	}
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'setPrototypeOf')!
	if trap.kind == .undefined { return vm.set_prototype(p.target, proto) }
	ok := vm.call_with_this(trap, p.handler, [p.target, proto])!.truthy()
	if ok && !vm.proxy_extensible(p.target)! && !strict_equal(proto, vm.proxy_prototype(p.target)!) {
		return error('TypeError: Proxy cannot change a fixed prototype')
	}
	return ok
}

fn (mut vm Machine) proxy_prevent(v Value) !bool {
	if !v.is_proxy() {
		return vm.object_method('Reflect.preventExtensions', [v])!.truthy()
	}
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'preventExtensions')!
	if trap.kind == .undefined { return vm.proxy_prevent(p.target) }
	ok := vm.call_with_this(trap, p.handler, [p.target])!.truthy()
	if ok && vm.proxy_extensible(p.target)! {
		return error('TypeError: Proxy target remains extensible')
	}
	return ok
}

fn (mut vm Machine) proxy_integrity(v Value, method string, reflect bool) !Value {
	if method == 'isExtensible' { return boolean(vm.proxy_extensible(v)!) }
	check := method in ['isFrozen', 'isSealed']
	if check {
		if vm.proxy_extensible(v)! { return boolean(false) }
	} else {
		ok := vm.proxy_prevent(v)!
		if reflect { return boolean(ok) }
		if !ok { return error('TypeError: Proxy prevented integrity change') }
		if method == 'preventExtensions' { return v }
	}
	for key in vm.proxy_all_keys(v)! {
		vm.step()!
		if key.kind == .symbol {
			return error('TypeError: symbol integrity descriptors are unsupported')
		}
		desc := vm.proxy_descriptor(v, key.s)!
		if desc.kind == .undefined { continue }
		if check {
			if desc.field('configurable').truthy() || (method == 'isFrozen' && desc.field('writable').truthy()) {
				return boolean(false)
			}
		} else {
			vm.charge(320)!
			mut fields := {
				'configurable': boolean(false)
			}
			if method == 'freeze' && own_property(desc, 'value') {
				fields['writable'] = boolean(false)
			}
			if !vm.proxy_define(v, key.s, object(fields))! {
				return error('TypeError: Proxy prevented integrity change')
			}
		}
	}
	return if check { boolean(true) } else { v }
}
