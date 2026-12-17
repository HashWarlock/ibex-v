module ibex

@[heap]
struct Proxy {
mut:
	target  Value
	handler Value
}

fn copy_proxy(p &Proxy) &Proxy {
	if isnil(p) { return unsafe { nil } }
	return &Proxy{ target: p.target, handler: p.handler }
}

@[inline]
fn (v Value) is_proxy() bool {
	return v.kind in [.object, .function] && !isnil(v.obj) && !isnil(v.obj.proxy)
}

fn (mut vm Machine) proxy_construct(args []Value) !Value {
	target := args[0] or { Value{} }
	handler := args[1] or { Value{} }
	if target.kind !in [.object, .function, .native, .array] || handler.kind !in [
		.object,
		.function,
		.native,
		.array,
	] {
		return error('TypeError: expected an object as Proxy target and handler')
	}
	vm.charge(384)!
	kind := if target.kind in [.function, .native] { Kind.function } else { Kind.object }
	return Value{ kind: kind, obj: &Cell{ proxy: &Proxy{ target: target, handler: handler } } }
}

fn (mut vm Machine) proxy_revocable(args []Value) !Value {
	proxy := vm.proxy_construct(args)!
	vm.charge(512)!
	return object({
		'proxy':  proxy
		'revoke': Value{ kind: .native, label: '#proxyRevoke', obj: &Cell{ items: [proxy] } }
	})
}

fn (mut vm Machine) proxy_revoke(callee Value) !Value {
	if isnil(callee.obj) || callee.obj.items.len == 0 { return Value{} }
	mut revoke := callee.obj
	v := revoke.items[0]
	revoke.items.clear()
	if v.is_proxy() {
		mut p := v.obj.proxy
		p.handler = Value{}
		p.target = Value{}
	}
	return Value{}
}

// Resolve each trap at the time of use. Keep a snapshot of the target and
// handler because a getter for the trap can itself revoke this proxy.
fn (mut vm Machine) proxy_enter(v Value) !Proxy {
	if !v.is_proxy() || v.obj.proxy.handler.kind == .undefined {
		return error('TypeError: operation on a revoked Proxy')
	}
	if vm.proxy_depth >= 32 { return error('RangeError: maximum Proxy depth exceeded') }
	vm.step()!
	vm.proxy_depth++
	return Proxy{ target: v.obj.proxy.target, handler: v.obj.proxy.handler }
}

fn (mut vm Machine) proxy_trap(p Proxy, name string) !Value {
	trap := vm.get_property(p.handler, name)!
	if trap.kind in [.undefined, .null_value] { return Value{} }
	if trap.kind !in [.function, .native] {
		return error('TypeError: Proxy ${name} trap is not callable')
	}
	return trap
}

fn (mut vm Machine) proxy_apply(v Value, receiver Value, args []Value) !Value {
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	trap := vm.proxy_trap(p, 'apply')!
	if trap.kind == .undefined { return vm.call_with_this(p.target, receiver, args) }
	vm.charge(128 + 64 * args.len)!
	return vm.call_with_this(trap, p.handler, [p.target, receiver, array_value(args)])
}

fn (mut vm Machine) proxy_new(v Value, params []Value) !Value {
	p := vm.proxy_enter(v)!
	defer { vm.proxy_depth-- }
	if p.target.kind !in [.function, .native] || p.target.label == '<arrow>' {
		return error('TypeError: Proxy target is not a constructor')
	}
	trap := vm.proxy_trap(p, 'construct')!
	vm.charge(128 + 64 * params.len)!
	if trap.kind == .undefined {
		mut args := [p.target]
		args << params
		return vm.construct(args)
	}
	result := vm.call_with_this(trap, p.handler, [p.target, array_value(params), v])!
	if result.kind !in [.object, .array, .function, .native] {
		return error('TypeError: construct trap must return an object')
	}
	return result
}

fn (mut vm Machine) proxy_is_array(v Value) !bool {
	return vm.proxy_base(v)!.kind == .array
}

fn (mut vm Machine) proxy_instance(v Value, ctor Value) !bool {
	if ctor.kind !in [.native, .function] { return error('TypeError: invalid instanceof target') }
	if v.kind !in [.object, .function, .native, .array] { return false }
	proto := vm.get_property(ctor, 'prototype')!
	if proto.kind !in [.object, .function, .array] {
		// Plain functions in this VM may have only a constructor identity.
		// Reuse that representation when no explicit prototype exists.
		base := vm.proxy_base(ctor)!
		if base.kind == .native || (proto.kind == .undefined && base.label != '<arrow>'
			&& !isnil(base.obj) && 'prototype' !in base.obj.fields) {
			return vm.is_instance(vm.proxy_base(v)!, base)
		}
		return error('TypeError: expected prototype object')
	}
	mut cursor := v
	for cursor.kind in [.object, .function, .native, .array] {
		vm.step()!
		cursor = vm.proxy_prototype(cursor)!
		if strict_equal(cursor, proto) { return true }
	}
	return false
}
