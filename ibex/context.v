module ibex

// These private bindings are emitted by the compiler. '#' is deliberately
// outside the identifier alphabet accepted from source.
const internal_names = ['#keys', '#destructure', '#spread', '#iterable', '#assign', '#objectRest',
	'#apply', '#hole', '#class', '#defineGetter', '#defineSetter', '#defineProperty', '#privateKey',
	'#delete', '#requireSuper', '#isReturning', '#utf16', '#asyncIterator', '#asyncNext', '#asyncClose',
	'#awaitValue', '#superGet', '#superSet', '#superApply', '#methodName', '#definePrivate']

fn (mut vm Machine) construct(args []Value) !Value {
	ctor := args[0] or { return error('TypeError: missing constructor') }
	return vm.construct_target(ctor, args[1..], ctor)
}

fn (mut vm Machine) reflect_construct(args []Value) !Value {
	ctor := args[0] or { return error('TypeError: missing constructor') }
	list := args[1] or { return error('TypeError: missing argument list') }
	if list.kind !in [.array, .object] { return error('TypeError: invalid argument list') }
	array := vm.array_from([list])!
	return vm.construct_target(ctor, array.obj.items, args[2] or { ctor })
}

fn (mut vm Machine) construct_target(ctor Value, params []Value, new_target Value) !Value {
	if new_target.kind !in [.function, .native] || new_target.label == '<arrow>' {
		return error('TypeError: invalid new target')
	}
	if ctor.kind == .native && ctor.label == '#function:bound' && !isnil(ctor.obj) && ctor.obj.items.len >= 2 {
		if vm.native_depth >= 32 { return error('Maximum native call depth exceeded') }
		vm.native_depth++
		defer { vm.native_depth-- }
		saved := ctor.obj.items
		vm.charge((saved.len + params.len) * 64)!
		mut combined := saved[2..].clone()
		combined << params
		return vm.construct_target(saved[0], combined, if strict_equal(ctor, new_target) {
			saved[0]
		} else {
			new_target
		})
	}
	if ctor.is_proxy() { return vm.proxy_new(ctor, params) }
	if ctor.kind == .native && ctor.label == 'Proxy' { return vm.proxy_construct(params) }
	if ctor.kind == .native {
		if ctor.label in ['Boolean', 'Number', 'String'] {
			return vm.boxed_constructor(ctor.label, params)
		}
		if ctor.label == 'Date' { return vm.date_constructor(params) }
		if ctor.label == 'RegExp' { return vm.regex_constructor(params) }
		if ctor.label in error_types { return vm.apply(ctor, params) }
		if ctor.label == 'Promise' { return vm.promise_construct(params) }
		if ctor.label.starts_with('collection:') {
			return vm.collection_construct(ctor.label[11..], params)
		}
		if ctor.label.starts_with('typed:') {
			return vm.typed_construct(ctor.label[6..], params)
		}
		if ctor.label in ['Array', 'Object'] { return vm.apply(ctor, params) }
	}
	if ctor.kind != .function || ctor.label == '<arrow>' || isnil(ctor.obj) {
		return error('TypeError: value is not a constructor')
	}
	vm.charge(128)!
	if isnil(new_target.obj) { return error('TypeError: invalid new target') }
	proto := new_target.obj.fields['prototype'] or { Value{} }
	receiver := Value{
		kind: if ctor.obj.array_subclass { Kind.array } else { Kind.object }
		obj:  &Cell{
			constructor_id: new_target.obj
			prototype:      if proto.kind in [.array, .object] {
				proto.obj
			} else {
				unsafe { nil }
			}
		}
	}
	saved := vm.pending_target
	vm.pending_target = new_target
	defer { vm.pending_target = saved }
	result := vm.call_with_this(ctor, receiver, params)!
	return if result.kind in [.array, .function, .object, .native] { result } else { receiver }
}

fn (mut vm Machine) is_instance(v Value, ctor Value) !bool {
	if ctor.kind == .native && ctor.label == '#function:bound' && !isnil(ctor.obj) && ctor.obj.items.len >= 2 {
		if vm.native_depth >= 32 { return error('Maximum native call depth exceeded') }
		vm.native_depth++
		defer { vm.native_depth-- }
		return vm.is_instance(v, ctor.obj.items[0])
	}
	if v.is_proxy() || ctor.is_proxy() { return vm.proxy_instance(v, ctor) }
	if ctor.kind == .native {
		if ctor.label in ['String', 'Number', 'Boolean'] {
			return !isnil(v.obj) && v.obj.boxed == (match ctor.label {
				'String' { Kind.string_value }
				'Number' { Kind.number }
				else { Kind.boolean }
			})
		}
		if ctor.label == 'Date' { return v.is_date() }
		if ctor.label == 'RegExp' { return v.is_regex() }
		if ctor.label in error_types {
			return !isnil(v.obj) && v.obj.error_kind != '' && (ctor.label == 'Error' || v.obj.error_kind == ctor.label)
		}
		if ctor.label == 'Promise' { return v.is_promise() }
		if ctor.label.starts_with('collection:') {
			return v.is_collection() && v.obj.collection.name == ctor.label[11..]
		}
		if ctor.label == 'Array' { return v.kind == .array }
		if ctor.label == 'Object' {
			return v.kind in [.object, .array, .function, .native] && (isnil(v.obj) || !v.obj.null_proto)
		}
		if ctor.label.starts_with('typed:') {
			return v.kind == .object && !isnil(v.obj) && !isnil(v.obj.typed) && ctor.label[6..] == v.obj.typed.name
		}
	}
	if ctor.kind != .function || isnil(ctor.obj) {
		return error('TypeError: right side of instanceof is not a constructor')
	}
	if isnil(v.obj) { return false }
	if proto := ctor.obj.fields['prototype'] {
		if proto.kind != .object || isnil(proto.obj) {
			return error('TypeError: expected prototype object')
		}
		mut item := v.obj.prototype
		for !isnil(item) {
			vm.step()!
			if voidptr(item) == voidptr(proto.obj) { return true }
			item = item.prototype
		}
		return false
	}
	return voidptr(v.obj.constructor_id) == voidptr(ctor.obj)
}

fn (mut vm Machine) has_member(v Value, key string) !bool {
	if v.is_proxy() { return vm.proxy_has(v, key) }
	if v.kind !in [.object, .array, .function, .native] {
		return error('TypeError: expected an object on right side of in')
	}
	if v.kind == .array && !isnil(v.obj) {
		i := index_of_key(key)
		if i >= 0 && own_property(v, key) { return true }
	}
	mut cursor := v.obj
	for !isnil(cursor) {
		if !isnil(cursor.proxy) { return vm.proxy_has(Value{ kind: .object, obj: cursor }, key) }
		if key in cursor.fields || key in cursor.meta().descriptors { return true }
		cursor = cursor.prototype
		if !isnil(cursor) { vm.step()! }
	}
	return vm.get_property(v, key)!.kind != .undefined
}

fn (mut vm Machine) iterable(value Value, copy bool) !Value {
	if value.has_custom_iterator() { return vm.symbol_iterable(value) }
	if value.is_collection() { return vm.collection_iterable(value) }
	if value.kind == .array && !isnil(value.obj) {
		vm.materialize_array(value)!
		if !copy { return value }
		vm.charge(128 + 64 * value.obj.items.len)!
		return array_value(value.obj.items)
	}
	if value.kind == .string_value {
		if value.s.len_utf8() > array_length_limit { return error('RangeError: too many elements') }
		vm.charge(128 + 64 * value.s.len_utf8())!
		mut parts := []Value{}
		for r in value.s.runes() { parts << text(r.str()) }
		return array_value(parts)
	}
	if value.kind == .object && !isnil(value.obj) && !isnil(value.obj.typed)
		&& value.obj.typed.name !in ['ArrayBuffer', 'DataView'] {
		if value.obj.typed.live_length() > array_length_limit {
			return error('RangeError: too many elements')
		}
		vm.charge(128 + 64 * value.obj.typed.live_length())!
		mut parts := []Value{}
		for i in 0 .. value.obj.typed.live_length() {
			vm.step()!
			parts << value.obj.typed.at(i)
		}
		return array_value(parts)
	}
	return vm.symbol_iterable(value)
}

fn (mut vm Machine) internal_call(callee Value, args []Value) !Value {
	name := callee.label.all_after(':')
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	match name {
		'#methodName' {
			prefix := args[2] or { text('') }
			if second.kind != .function { return error('Invalid method') }
			label := if first.kind == .symbol { '[' + first.label + ']' } else { first.str() }
			return Value{
				...second
				label: if prefix.s == '' {
					label
				} else {
					prefix.s + ' ' + label
				}
			}
		}
		'#definePrivate' {
			if isnil(first.obj) || second.kind != .native || second.label != '#privateKeyValue' {
				return error('TypeError: invalid private receiver')
			}
			id := u64(second.n)
			if id in first.obj.meta().private_slots {
				return error('TypeError: duplicate private field')
			}
			vm.charge(192)!
			mut target := first.obj
			mut extra1 := target.ensure_meta()
			extra1.private_slots[id] = args[2] or { Value{} }
			if args.len > 3 && !args[3].truthy() {
				mut extra2 := target.ensure_meta()
				extra2.private_slots[id | (u64(1) << 62)] = boolean(true)
			}
			return first
		}
		'#superApply' {
			list := args[2] or { Value{} }
			new_target := args[3] or { Value{} }
			if list.kind != .array || isnil(list.obj) {
				return error('TypeError: invalid argument list')
			}
			if first.kind == .native && first.label in ['Boolean', 'Number', 'String'] && !isnil(second.obj) {
				box := vm.boxed_constructor(first.label, list.obj.items)!
				mut cell := second.obj
				cell.boxed = box.obj.boxed
				cell.items = box.obj.items.clone()
				cell.fields = box.obj.fields.clone()
				mut extra3 := cell.ensure_meta()
				extra3.descriptors = box.obj.meta().descriptors.clone()
				return second
			}
			if first.kind == .native && first.label == 'Array' && second.kind == .array && !isnil(second.obj) {
				src := vm.array_constructor(list.obj.items)!
				mut cell := second.obj
				cell.items = src.obj.items.clone()
				cell.holes = copy_holes(src.obj.holes)
				return second
			}
			saved := vm.pending_target
			vm.pending_target = new_target
			defer { vm.pending_target = saved }
			return vm.call_with_this(first, second, list.obj.items)
		}
		'#superGet', '#superSet' {
			base := if second.kind == .undefined {
				vm.root.values['#ObjectPrototype'] or { Value{} }
			} else {
				second
			}
			key := args[2] or { Value{} }
			if name == '#superGet' { return vm.object_method('Reflect.get', [base, key, first]) }
			value := args[3] or { Value{} }
			if !vm.object_method('Reflect.set', [base, key, value, first])!.truthy() {
				return error('TypeError: cannot set property')
			}
			return value
		}
		'#delete' {
			if second.kind == .symbol { return boolean(vm.symbol_delete(first, second)!) }
			if !vm.delete_property(first, second.str())! {
				return error('TypeError: cannot delete property')
			}
			return boolean(true)
		}
		'#isReturning' {
			mut gen := vm.current_generator
			if isnil(gen) || gen.depth + 1 != vm.frames.len { return boolean(false) }
			was := gen.returning
			gen.returning = false
			return boolean(was)
		}
		'#requireSuper' {
			if !first.truthy() {
				return error('ReferenceError: call super() before accessing this')
			}
			return Value{}
		}
		'#privateKey' {
			vm.charge(128)!
			vm.next_key++
			return Value{ kind: .native, label: '#privateKeyValue', n: f64(vm.next_key) }
		}
		'#class' {
			if first.kind != .function || isnil(first.obj) {
				return error('TypeError: invalid class constructor')
			}
			extends_array := second.kind == .native && second.label == 'Array'
			if second.kind !in [.undefined, .null_value, .function] && !extends_array && !(second.kind == .native && second.label in [
				'Boolean',
				'Number',
				'String',
			]) {
				return error('TypeError: invalid class parent')
			}
			mut ctor := first.obj
			mut proto := &Cell{ null_proto: second.kind == .null_value }
			ctor.array_subclass = extends_array || (!isnil(second.obj) && second.obj.array_subclass)
			if second.kind == .function {
				if isnil(second.obj) || voidptr(second.obj) == voidptr(ctor) {
					return error('TypeError: invalid inheritance')
				}
				mut parent_ctor := second.obj
				if 'prototype' !in parent_ctor.fields {
					vm.charge(256)!
					parent_ctor.fields['prototype'] = object({
						'constructor': second
					})
					mut extra4 := parent_ctor.ensure_meta()
					extra4.descriptors['prototype'] = PropertyFlags{ enumerable: false }
				}
				parent := parent_ctor.fields['prototype'] or { return error('TypeError: missing parent prototype') }
				if parent.kind != .object { return error('TypeError: invalid parent prototype') }
				if !vm.set_prototype(Value{ kind: .object, obj: ctor }, Value{ kind: .object, obj: second.obj })! {
					return error('TypeError: invalid parent')
				}
				proto.prototype = parent.obj
			}
			vm.charge(512)!
			proto.fields['constructor'] = first
			mut extra5 := proto.ensure_meta()
			extra5.descriptors['constructor'] = PropertyFlags{ enumerable: false }
			ctor.fields['prototype'] = Value{ kind: .object, obj: proto }
			mut extra6 := ctor.ensure_meta()
			extra6.descriptors['prototype'] = PropertyFlags{ enumerable: false, configurable: false, writable: false }
			return first
		}
		'#defineProperty', '#defineGetter', '#defineSetter' {
			third := args[2] or { Value{} }
			mut desc := third
			if name != '#defineProperty' {
				key := if name == '#defineGetter' { 'get' } else { 'set' }
				desc = object({
					key:            third
					'configurable': boolean(true)
					'enumerable':   boolean(true)
				})
			}
			if second.kind == .symbol {
				vm.symbol_store(first, second, desc.field('value'))!
				return first
			}
			if !vm.define_property(first, second.str(), desc)! {
				return error('TypeError: cannot redefine property')
			}
			return first
		}
		'#destructure' {
			if first.kind in [.undefined, .null_value] {
				return error('TypeError: Cannot destructure null or undefined')
			}
			return first
		}
		'#hole' { return native_fn('#holeValue') }
		'#asyncIterator', '#asyncNext', '#asyncClose', '#awaitValue' {
			return vm.async_helper(name, args)
		}
		'#utf16' { return vm.string_from_codes(args, false) }
		'#keys' { return vm.enumerate_keys(first) }
		'#iterable', '#spread' { return vm.iterable(first, name == '#spread') }
		'#apply' {
			list := args[2] or { Value{} }
			if list.kind != .array || isnil(list.obj) {
				return error('TypeError: expected argument list')
			}
			return vm.call_with_this(first, second, list.obj.items)
		}
		'#assign', '#objectRest' {
			rest := name == '#objectRest'
			mut exclude := map[string]bool{}
			if rest && second.kind == .array && !isnil(second.obj) {
				for key in second.obj.items { exclude[key.str()] = true }
			}
			if rest { vm.charge(128)! }
			target := if rest { object({}) } else { first }
			src := if rest { first } else { second }
			if src.kind in [.null_value, .undefined] {
				if rest { return error('TypeError: Cannot destructure null or undefined') }
				return target
			}
			if src.kind !in [.object, .array, .string_value, .function] { return target }
			if src.kind == .string_value {
				for i, r in src.s.runes() {
					key := i.str()
					if key !in exclude { vm.set_property(target, key, text(r.str()))! }
				}
				return target
			}
			keys := vm.apply(native_fn('Object.keys'), [src])!
			for name_value in keys.obj.items {
				key := name_value.str()
				if key in exclude { continue }
				vm.step()!
				field := vm.get_property(src, key)!
				vm.set_property(target, key, field)!
			}
			return target
		}
		else { return error('Unknown internal operation') }
	}
}

fn (mut vm Machine) function_member(v Value, key string) !Value {
	vm.charge(192)!
	return Value{ kind: .native, label: '#function:' + key, obj: &Cell{ items: [v] } }
}

fn (mut vm Machine) invoke_function_method(callee Value, args []Value) !Value {
	if isnil(callee.obj) || callee.obj.items.len == 0 { return error('Invalid function receiver') }
	saved := callee.obj.items
	f := saved[0]
	receiver := args[0] or { Value{} }
	rest := if args.len > 1 { args[1..] } else { []Value{} }
	match callee.label {
		'#function:call' { return vm.call_with_this(f, receiver, rest) }
		'#function:apply' {
			list := args[1] or { Value{} }
			if list.kind in [.null_value, .undefined] { return vm.call_with_this(f, receiver, []) }
			if list.kind == .array && !isnil(list.obj) {
				return vm.call_with_this(f, receiver, list.obj.items)
			}
			if list.kind != .object { return error('TypeError: expected an array-like object') }
			length := vm.get_property(list, 'length')!.to_number()
			if length > 65534 { return error('RangeError: too many arguments') }
			mut params := []Value{}
			if length > 0 {
				vm.charge(int(length) * 64)!
				for i in 0 .. int(length) {
					vm.step()!
					params << vm.get_property(list, i.str())!
				}
			}
			return vm.call_with_this(f, receiver, params)
		}
		'#function:bind' {
			vm.charge(256 + 64 * rest.len)!
			mut bound := [f, receiver]
			bound << rest
			return Value{ kind: .native, label: '#function:bound', obj: &Cell{ items: bound } }
		}
		'#function:bound' {
			if saved.len < 2 { return error('Invalid bound function') }
			vm.charge(64 * (saved.len - 2 + args.len))!
			mut params := saved[2..].clone()
			params << args
			return vm.call_with_this(f, saved[1], params)
		}
		else { return error('Unknown function operation') }
	}
}

fn private_get(receiver Value, key Value) !Value {
	if isnil(receiver.obj) { return error('TypeError: invalid private field receiver') }
	return receiver.obj.meta().private_slots[u64(key.n)] or { return error('TypeError: missing private field') }
}

// for-in walks prototypes in order. Even non-enumerable own properties shadow
// enumerable properties of the same name further along the chain.
fn (mut vm Machine) enumerate_keys(value Value) !Value {
	mut seen := map[string]bool{}
	mut result := []Value{}
	mut cur := value
	for cur.kind !in [.null_value, .undefined] {
		vm.step()!
		for key in vm.own_keys(cur, false)! {
			if key in seen { continue }
			seen[key] = true
			if vm.own_key(cur, text(key), true)! {
				vm.charge(64)!
				result << text(key)
			}
		}
		if isnil(cur.obj) || isnil(cur.obj.prototype) { break }
		cur = Value{ kind: .object, obj: cur.obj.prototype }
	}
	vm.charge(128)!
	return array_value(result)
}
