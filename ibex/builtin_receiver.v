module ibex

// Each realm owns its intrinsic prototypes. Locking only those objects
// prevents prototype pollution without restricting ordinary guest objects.
fn intrinsic_prototype(kind Kind, root bool) Value {
	mut cell := &Cell{ null_proto: root, non_extensible: true, sealed: true, frozen: true }
	if kind == .array { array_unscopables(mut cell) }
	return Value{ kind: kind, obj: cell }
}

fn (vm &Machine) scalar_prototype(v Value) Value {
	if v.kind != .object || isnil(v.obj) { return Value{} }
	if v.obj.boxed != .undefined { return v.obj.items[0] or { Value{} } }
	if !v.obj.frozen { return Value{} }
	if strict_equal(v, vm.root.values['#StringPrototype'] or { Value{} }) { return text('') }
	if strict_equal(v, vm.root.values['#NumberPrototype'] or { Value{} }) { return num(0) }
	if strict_equal(v, vm.root.values['#BooleanPrototype'] or { Value{} }) { return boolean(false) }
	return Value{}
}

// .call(), .apply() and .bind() can supply a different this value than the
// receiver from which a property was originally loaded.
fn (mut vm Machine) builtin_receiver(callee Value, receiver Value, args []Value) !Value {
	name := callee.label
	// Proxies use object or function values, never a direct array cell.
	if receiver.kind == .array && name.starts_with('array.') {
		return vm.array_method(Value{ kind: .native, label: name, obj: receiver.obj }, args)
	}
	if name.starts_with('JSON.') { return vm.json_method(name, args) }
	if name == '#hasInstance' { return boolean(vm.is_instance(args[0] or { Value{} }, receiver)!) }
	if name.starts_with('#generic:') {
		if receiver.kind !in [.native, .function] { return error('TypeError: expected a function') }
		return vm.invoke_function_method(vm.function_member(receiver, name.all_after(':'))!, args)
	}
	if isnil(callee.obj) && ((name.starts_with('coll:') && name != 'coll:groupBy') || name.starts_with('regex.') || name in [
		'promise:then',
		'promise:catch',
		'promise:finally',
	]) {
		if (name.starts_with('coll:') && !receiver.is_collection()) || (name.starts_with('regex.') && !receiver.is_regex()) || (name.starts_with('promise:') && !receiver.is_promise()) {
			return error('TypeError: incompatible receiver')
		}
		return vm.builtin(Value{ kind: .native, label: name, obj: receiver.obj }, args)
	}
	if name.starts_with('regex.') && receiver.is_regex() {
		return vm.regex_call(Value{ kind: .native, label: name, obj: receiver.obj }, args)
	}
	if name.starts_with('date.') && receiver.is_date() {
		return vm.date_call(Value{ kind: .native, label: name, obj: receiver.obj }, args)
	}
	if name == 'view:getByteLength' { return vm.array_buffer_length(receiver) }
	if name == 'get [Symbol.species]' { return receiver }
	if receiver.is_proxy() {
		if name.starts_with('array.') { return vm.proxy_array_method(receiver, name, args) }
		if name.starts_with('view:') || name.starts_with('coll:') {
			return error('TypeError: incompatible receiver')
		}
	}
	if name.starts_with('object.') { return vm.object_instance(receiver, name, args) }
	if name.starts_with('string.') {
		if receiver.kind in [.undefined, .null_value] {
			return error('TypeError: invalid string receiver')
		}
		scalar := vm.scalar_prototype(receiver)
		s := if scalar.kind == .string_value { scalar.s } else { receiver.str() }
		return vm.string_method(Value{ kind: .native, label: name, s: s }, args)
	}
	if name.starts_with('number.') || name.starts_with('boolean.') {
		primitive := if receiver.kind == .object { vm.scalar_prototype(receiver) } else { receiver }
		if (name.starts_with('number.') && primitive.kind != .number) || (name.starts_with('boolean.') && primitive.kind != .boolean) {
			return error('TypeError: incompatible primitive receiver')
		}
		return vm.builtin(Value{ kind: .native, label: name, n: primitive.n }, args)
	}
	return vm.builtin(callee, args)
}

fn builtin_tag(v Value) string {
	if v.kind in [.object, .array] && !isnil(v.obj) && v.obj.is_arguments { return 'Arguments' }
	return match v.kind {
		.bigint { 'BigInt' }
		.symbol { 'Symbol' }
		.undefined { 'Undefined' }
		.null_value { 'Null' }
		.array { 'Array' }
		.number { 'Number' }
		.string_value { 'String' }
		.boolean { 'Boolean' }
		.function, .native { 'Function' }
		.object {
			if !isnil(v.obj) && v.obj.boxed != .undefined && v.obj.items.len > 0 {
				return builtin_tag(v.obj.items[0])
			}
			if v.is_collection() { return v.obj.collection.name }
			if v.is_typed() { return v.obj.typed.name }
			if v.is_date() { return 'Date' }
			if v.is_regex() { return 'RegExp' }
			if v.is_promise() { return 'Promise' }
			if !isnil(v.obj) && v.obj.error_kind != '' { return 'Error' }
			'Object'
		}
	}
}
