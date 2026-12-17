module ibex

// An ordinary target may still have a Proxy prototype. Preserve the receiver
// through forwarding so getters and setters see the original object.
fn (mut vm Machine) proxy_get(v Value, key string, receiver Value) !Value {
	if !v.is_proxy() {
		if strict_equal(v, receiver) { return vm.get_property(v, key) }
		mut cursor := v
		for !isnil(cursor.obj) {
			if cursor.is_proxy() { return vm.proxy_get(cursor, key, receiver) }
			if flags := cursor.obj.meta().descriptors[key] {
				if flags.accessor {
					if flags.getter.kind == .undefined { return Value{} }
					return vm.call_with_this(flags.getter, receiver, [])
				}
			}
			if own_property(cursor, key) { break }
			if isnil(cursor.obj.prototype) { break }
			vm.step()!
			cursor = vm.prototype_of(cursor)
		}
		if v.kind in [.function, .native] && receiver.is_proxy() && key in ['call', 'bind', 'apply'] {
			return vm.function_member(receiver, key)
		}
		return vm.get_property(v, key)
	}
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'get')!
	if trap.kind == .undefined { return vm.proxy_get(p.target, key, receiver) }
	result := vm.call_with_this(trap, p.handler, [p.target, text(key), receiver])!
	vm.proxy_check_access(p.target, key, result, false)!
	return result
}

fn (mut vm Machine) proxy_check_access(target Value, key string, value Value, write bool) ! {
	// Only nonconfigurable own properties constrain these traps. Avoid
	// allocating or invoking a getter for ordinary properties.
	if !target.is_proxy() {
		if !own_property(target, key) || property_flags(target, key).configurable { return }
	}
	desc := vm.get_descriptor(target, key)!
	if desc.kind == .undefined || desc.field('configurable').truthy() { return }
	if own_property(desc, 'value') {
		if !desc.field('writable').truthy() && !same_value(value, desc.field('value')) {
			return error('TypeError: Proxy trap contradicts a read-only property')
		}
	} else if write && desc.field('set').kind == .undefined {
		return error('TypeError: Proxy trap contradicts a missing setter')
	} else if !write && desc.field('get').kind == .undefined && value.kind != .undefined {
		return error('TypeError: Proxy trap contradicts a missing getter')
	}
}

fn (mut vm Machine) proxy_set(v Value, key string, value Value, receiver Value) !bool {
	if v.is_proxy() {
		p := vm.proxy_enter(v)!
		defer { vm.proxy_depth-- }
		trap := vm.proxy_trap(p, 'set')!
		if trap.kind == .undefined { return vm.proxy_set(p.target, key, value, receiver) }
		ok := vm.call_with_this(trap, p.handler, [p.target, text(key), value, receiver])!.truthy()
		if ok { vm.proxy_check_access(p.target, key, value, true)! }
		return ok
	}
	mut cursor := v
	for !isnil(cursor.obj) {
		if cursor.is_proxy() { return vm.proxy_set(cursor, key, value, receiver) }
		if own_property(cursor, key) {
			flags := property_flags(cursor, key)
			if flags.accessor {
				if flags.setter.kind == .undefined { return false }
				vm.call_with_this(flags.setter, receiver, [value])!
				return true
			}
			if !flags.writable { return false }
			break
		}
		if isnil(cursor.obj.prototype) { break }
		vm.step()!
		cursor = vm.prototype_of(cursor)
	}
	if receiver.kind !in [.array, .function, .object] || isnil(receiver.obj) { return false }
	if strict_equal(receiver, v) {
		if receiver.obj.non_extensible && !own_property(receiver, key) { return false }
		vm.set_property(receiver, key, value)!
		return true
	}
	// OrdinarySetWithOwnDescriptor writes through the receiver's own
	// [[DefineOwnProperty]], never its [[Set]] a second time.
	own := vm.get_descriptor(receiver, key)!
	vm.charge(512)!
	mut fields := {
		'value': value
	}
	if own.kind == .undefined {
		fields['writable'] = boolean(true)
		fields['enumerable'] = boolean(true)
		fields['configurable'] = boolean(true)
	} else if !own.field('writable').truthy() {
		return false
	}
	return vm.define_property(receiver, key, object(fields))
}

fn (mut vm Machine) proxy_has(v Value, key string) !bool {
	if v.kind !in [.array, .function, .native, .object] {
		return error('TypeError: expected an object on right side of in')
	}
	mut cursor := v
	for !isnil(cursor.obj) {
		if cursor.is_proxy() {
			p := vm.proxy_enter(cursor)!
			defer { vm.proxy_depth-- }
			trap := vm.proxy_trap(p, 'has')!
			if trap.kind == .undefined { return vm.proxy_has(p.target, key) }
			if vm.call_with_this(trap, p.handler, [p.target, text(key)])!.truthy() { return true }
			vm.proxy_check_absent(p.target, key)!
			return false
		}
		if own_property(cursor, key) { return true }
		if isnil(cursor.obj.prototype) { break }
		vm.step()!
		cursor = vm.prototype_of(cursor)
	}
	return vm.get_property(v, key)!.kind != .undefined
}

fn (mut vm Machine) proxy_check_absent(target Value, key string) ! {
	if !target.is_proxy() && !own_property(target, key) { return }
	desc := vm.get_descriptor(target, key)!
	if desc.kind != .undefined && (!desc.field('configurable').truthy() || !vm.proxy_extensible(target)!) {
		return error('TypeError: Proxy trap cannot hide this property')
	}
}

fn (mut vm Machine) proxy_delete(v Value, key string) !bool {
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'deleteProperty')!
	if trap.kind == .undefined { return vm.delete_property(p.target, key) }
	if !vm.call_with_this(trap, p.handler, [p.target, text(key)])!.truthy() { return false }
	vm.proxy_check_absent(p.target, key)!
	return true
}

fn (mut vm Machine) proxy_extensible(v Value) !bool {
	if !v.is_proxy() { return isnil(v.obj) || !v.obj.non_extensible }
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'isExtensible')!
	if trap.kind == .undefined { return vm.proxy_extensible(p.target) }
	ok := vm.call_with_this(trap, p.handler, [p.target])!.truthy()
	if ok != vm.proxy_extensible(p.target)! {
		return error('TypeError: Proxy isExtensible trap contradicts target')
	}
	return ok
}
