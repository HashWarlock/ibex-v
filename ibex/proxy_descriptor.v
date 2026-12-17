module ibex

// Read descriptors through the guest property protocol. Keep absent flags
// absent in defineProperty requests and complete them on descriptor reads.
fn (mut vm Machine) proxy_description(raw Value, complete bool) !Value {
	if raw.kind !in [.object, .array, .function, .native] {
		return error('TypeError: expected a property descriptor')
	}
	vm.charge(768)!
	mut fields := map[string]Value{}
	for attr in ['enumerable', 'configurable', 'value', 'writable', 'get', 'set'] {
		if !vm.proxy_has(raw, attr)! { continue }
		value := vm.get_property(raw, attr)!
		if attr in ['get', 'set'] && value.kind !in [.native, .function, .undefined] {
			return error('TypeError: invalid property accessor')
		}
		fields[attr] = if attr in ['configurable', 'enumerable', 'writable'] {
			boolean(value.truthy())
		} else {
			value
		}
	}
	accessor := 'get' in fields || 'set' in fields
	if accessor && ('value' in fields || 'writable' in fields) {
		return error('TypeError: mixed accessor and data property')
	}
	if complete {
		if 'enumerable' !in fields { fields['enumerable'] = boolean(false) }
		if 'configurable' !in fields { fields['configurable'] = boolean(false) }
		if accessor {
			if 'get' !in fields { fields['get'] = Value{} }
			if 'set' !in fields { fields['set'] = Value{} }
		} else {
			if 'value' !in fields { fields['value'] = Value{} }
			if 'writable' !in fields { fields['writable'] = boolean(false) }
		}
	}
	return object(fields)
}

fn proxy_compatible(orig Value, desc Value, extensible bool) bool {
	fields := desc.obj.fields
	fixed := 'configurable' in fields && !desc.field('configurable').truthy()
	if orig.kind == .undefined { return extensible && !fixed }
	if orig.field('configurable').truthy() { return !fixed }
	if desc.field('configurable').truthy() { return false }
	if attr := fields['enumerable'] {
		if attr.truthy() != orig.field('enumerable').truthy() { return false }
	}
	if own_property(orig, 'get') {
		if 'value' in fields || 'writable' in fields { return false }
		for attr in ['get', 'set'] {
			if val := fields[attr] {
				if !same_value(orig.field(attr), val) { return false }
			}
		}
	} else {
		if 'get' in fields || 'set' in fields { return false }
		if writable := fields['writable'] {
			if writable.truthy() != orig.field('writable').truthy() { return false }
		}
		if new_value := fields['value'] {
			if !orig.field('writable').truthy() && !same_value(orig.field('value'), new_value) {
				return false
			}
		}
	}
	return true
}

fn (mut vm Machine) proxy_descriptor(v Value, key string) !Value {
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'getOwnPropertyDescriptor')!
	if trap.kind == .undefined { return vm.get_descriptor(p.target, key) }
	raw := vm.call_with_this(trap, p.handler, [p.target, text(key)])!
	if raw.kind == .undefined {
		vm.proxy_check_absent(p.target, key)!
		return Value{}
	}
	orig := vm.get_descriptor(p.target, key)!
	extensible := vm.proxy_extensible(p.target)!
	desc := vm.proxy_description(raw, true)!
	if !proxy_compatible(orig, desc, extensible) {
		return error('TypeError: incompatible Proxy property descriptor')
	}
	return desc
}

fn (mut vm Machine) proxy_define(v Value, key string, descriptor Value) !bool {
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	desc := vm.proxy_description(descriptor, false)!
	trap := vm.proxy_trap(p, 'defineProperty')!
	if trap.kind == .undefined { return vm.define_property(p.target, key, desc) }
	vm.charge(768)!
	request := object(desc.obj.fields)
	if !vm.call_with_this(trap, p.handler, [p.target, text(key), request])!.truthy() {
		return false
	}
	orig := vm.get_descriptor(p.target, key)!
	if !proxy_compatible(orig, desc, vm.proxy_extensible(p.target)!) {
		return error('TypeError: incompatible Proxy property definition')
	}
	return true
}
