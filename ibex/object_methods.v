module ibex

import math

// Ordinary own properties have these defaults. Object.defineProperty supplies
// false for attributes omitted from a new descriptor.
struct PropertyFlags {
mut:
	accessor     bool
	getter       Value
	setter       Value
	writable     bool = true
	enumerable   bool = true
	configurable bool = true
}

// A new object used solely as the argument to intrinsic JSON.stringify
// need not escape the operand stack. Only cached scalar records with the
// same keys and values qualify. The object creation has already been
// charged. The two steps are the method call and the toJSON lookup on
// Object.prototype, both of which must complete without guest code.
fn (mut vm Machine) inline_json_record(stack []Value, start int, sp int) ?Value {
	callee := stack[start - 1]
	if callee.kind != .native || callee.label != 'JSON.stringify' || vm.native_depth >= 32
		|| vm.config.timeout_ms != 0 || vm.config.fuel - vm.spent < 2 {
		return none
	}
	proto := vm.root.values['#ObjectPrototype'] or { return none }
	if proto.kind != .object || isnil(proto.obj) || !proto.obj.null_proto || proto.is_proxy()
		|| 'toJSON' in proto.obj.fields || 'toJSON' in proto.obj.meta().descriptors {
		return none
	}
	result := vm.cached_json_pairs(stack[start..sp])?
	vm.forget_leaf()
	vm.spent += 2
	return result
}

// The only shared field map is an immutable JSON template containing
// scalars. Parsed records have distinct cells and metadata. All mutations
// of their named properties pass through set, delete or define below.
@[inline]
fn (mut cell Cell) detach_fields() {
	if cell.shared_fields {
		cell.fields = cell.fields.clone()
		cell.shared_fields = false
	}
}

// ECMAScript enumerates canonical array-index names first (0 .. 2^32-2)
// and the remaining string names in insertion order.
fn ordered_keys(fields map[string]Value) []string {
	mut indices := []u32{}
	mut names := []string{}
	for key, _ in fields {
		if key.len > 0 && key.len <= 10 && (key.len == 1 || key[0] != 48) && key[0].is_digit() {
			index := key.u64()
			if index < 4294967295 && index.str() == key {
				indices << u32(index)
				continue
			}
		}
		names << key
	}
	if indices.len == 0 { return names }
	indices.sort()
	mut keys := []string{cap: fields.len}
	for index in indices { keys << index.str() }
	keys << names
	return keys
}

const object_methods = ['getOwnPropertySymbols', 'keys', 'values', 'entries', 'fromEntries', 'assign',
	'groupBy', 'hasOwn', 'is', 'create', 'getPrototypeOf', 'setPrototypeOf', 'getOwnPropertyNames',
	'getOwnPropertyDescriptor', 'getOwnPropertyDescriptors', 'defineProperty', 'defineProperties',
	'preventExtensions', 'isExtensible', 'seal', 'isSealed', 'freeze', 'isFrozen']
const reflect_methods = ['construct', 'get', 'set', 'has', 'ownKeys', 'deleteProperty', 'getPrototypeOf',
	'setPrototypeOf', 'getOwnPropertyDescriptor', 'defineProperty', 'preventExtensions', 'isExtensible',
	'apply']

fn own_property(v Value, key string) bool {
	match v.kind {
		.object, .array, .function, .native {
			if isnil(v.obj) { return false }
			if key in v.obj.fields { return true }
			if v.is_typed() && v.obj.typed.name !in ['ArrayBuffer', 'DataView'] {
				i := index_of_key(key)
				return i >= 0 && i < v.obj.typed.live_length()
			}
			if v.kind == .array {
				if key == 'length' { return true }
				i := index_of_key(key)
				return i >= 0 && i < v.obj.items.len && !v.obj.is_hole(i)
			}
		}
		.string_value {
			if key == 'length' { return true }
			i := index_of_key(key)
			return i >= 0 && i < utf16_length(v.s)
		}
		else {}
	}
	return false
}

fn property_enumerable(v Value, key string) bool {
	if key == 'length' && v.kind in [.array, .string_value] { return false }
	if !isnil(v.obj) {
		if flags := v.obj.meta().descriptors[key] { return flags.enumerable }
	}
	return true
}

fn property_flags(v Value, key string) PropertyFlags {
	if v.kind == .string_value {
		return PropertyFlags{ enumerable: key != 'length', writable: false, configurable: false }
	}
	if isnil(v.obj) { return PropertyFlags{} }
	mut flags := v.obj.meta().descriptors[key] or { PropertyFlags{} }
	if v.obj.sealed { flags.configurable = false }
	if v.obj.frozen { flags.writable = false }
	if key == 'length' && v.kind == .array {
		flags.enumerable = false
		flags.configurable = false
	}
	return flags
}

fn (mut vm Machine) delete_property(v Value, key string) !bool {
	if v.is_proxy() { return vm.proxy_delete(v, key) }
	if !own_property(v, key) { return true }
	if !property_flags(v, key).configurable || isnil(v.obj) { return false }
	mut cell := v.obj
	i := index_of_key(key)
	if v.kind == .array && i >= 0 && i < cell.items.len {
		cell.items[i] = Value{}
		cell.mark_hole(i)
	} else {
		cell.detach_fields()
		cell.fields.delete(key)
	}
	if !isnil(cell.extra) { cell.extra.descriptors.delete(key) }
	return true
}

fn (mut vm Machine) own_keys(v Value, enumerable bool) ![]string {
	if v.is_proxy() { return vm.proxy_keys(v, enumerable) }
	if v.kind in [.undefined, .null_value] { return error('TypeError: expected an object') }
	mut keys := []string{}
	if v.is_typed() && v.obj.typed.name !in ['ArrayBuffer', 'DataView'] {
		n := vm.array_length(v.obj.typed.live_length())!
		vm.charge(24 * n)!
		for i in 0 .. n { keys << i.str() }
	}
	if v.kind == .string_value || (v.kind == .array && !isnil(v.obj)) {
		length := if v.kind == .array { v.obj.items.len } else { utf16_length(v.s) }
		vm.charge(24 * length)!
		for i in 0 .. length {
			if v.kind == .array && v.obj.is_hole(i) { continue }
			if !enumerable || property_enumerable(v, i.str()) { keys << i.str() }
		}
		if !enumerable && v.kind == .string_value { keys << 'length' }
	}
	if !isnil(v.obj) {
		vm.charge(24 * v.obj.fields.len)!
		mut length_pending := v.kind == .array && !enumerable
		for key in ordered_keys(v.obj.fields) {
			if v.kind == .array && key == 'length' { continue }
			if length_pending && index_of_key(key) < 0 {
				keys << 'length'
				length_pending = false
			}
			if !enumerable || property_enumerable(v, key) { keys << key }
		}
		if length_pending { keys << 'length' }
	}
	return keys
}

fn (mut vm Machine) prototype_of(v Value) Value {
	if !isnil(v.obj) {
		if v.obj.null_proto { return null_value() }
		if !isnil(v.obj.prototype) {
			parent := v.obj.prototype
			if parent.function > 0 && parent.function < vm.plans.len {
				return Value{ kind: .function, obj: parent, label: vm.plans[parent.function].name }
			}
			return Value{ kind: .object, obj: parent }
		}
	}
	if v.kind == .function && !isnil(v.obj) && v.obj.function > 0 && v.obj.function < vm.plans.len && vm.plans[v.obj.function].name.starts_with('<async-gen>:') {
		return vm.load_intrinsic('#AsyncGeneratorFunctionPrototype')
	}
	if !isnil(v.obj) && v.obj.error_kind != '' {
		key := '#' + v.obj.error_kind + 'Prototype'
		if key in vm.root.values { return vm.load_intrinsic(key) }
	}
	if v.kind in [.function, .native] && v.label != '#FunctionPrototype' {
		return vm.load_intrinsic('#FunctionPrototype')
	}
	if v.is_collection() || v.is_promise() || v.is_regex() {
		key := if v.is_collection() {
			'collection:' + v.obj.collection.name
		} else {
			builtin_tag(v)
		}
		name := '#' + key + 'Prototype'
		if name in vm.root.values { return vm.load_intrinsic(name) }
	}
	if v.kind in [.array, .string_value, .number, .boolean] {
		parent := vm.load_intrinsic('#' + builtin_tag(v) + 'Prototype')
		if parent.kind != .undefined && !strict_equal(v, parent) { return parent }
	}
	return vm.root.values['#ObjectPrototype'] or { null_value() }
}

fn (mut vm Machine) set_prototype(v Value, proto Value) !bool {
	if v.is_proxy() { return vm.proxy_set_proto(v, proto) }
	if proto.kind !in [.object, .function, .null_value] {
		return error('TypeError: invalid prototype')
	}
	if strict_equal(vm.prototype_of(v), proto) { return true }
	if isnil(v.obj) || v.obj.non_extensible { return false }
	mut cursor := proto
	for cursor.kind in [.object, .function] && !isnil(cursor.obj) {
		vm.step()!
		if voidptr(cursor.obj) == voidptr(v.obj) { return false }
		cursor = vm.prototype_of(cursor)
	}
	mut cell := v.obj
	cell.null_proto = proto.kind == .null_value
	cell.prototype = proto.obj
	return true
}

fn (mut vm Machine) lookup_object(v Value, key string) !Value {
	return vm.lookup_from(v, key, v)
}

fn (mut vm Machine) lookup_from(v Value, key string, receiver Value) !Value {
	mut cursor := v
	for cursor.kind in [.object, .function] && !isnil(cursor.obj) {
		if cursor.is_proxy() { return vm.proxy_get(cursor, key, receiver) }
		if !isnil(cursor.obj.extra) {
			if flags := cursor.obj.extra.descriptors[key] {
				if flags.accessor {
					if flags.getter.kind == .undefined { return Value{} }
					return vm.call_with_this(flags.getter, receiver, [])
				}
			}
		}
		if item := cursor.obj.fields[key] { return item }
		if cursor.obj.null_proto {
			base := vm.root.values['#ObjectPrototype'] or { Value{} }
			if !strict_equal(base, cursor) { return Value{} }
			match key {
				'constructor' { return native_fn('Object') }
				'toString', 'toLocaleString', 'valueOf', 'hasOwnProperty', 'propertyIsEnumerable',
				'isPrototypeOf' {
					return Value{ kind: .native, label: 'object.' + key, obj: receiver.obj }
				}
				else { return Value{} }
			}
		}
		vm.step()!
		cursor = vm.prototype_of(cursor)
	}
	return Value{}
}

fn (mut vm Machine) object_instance(receiver Value, name string, args []Value) !Value {
	first := args[0] or { Value{} }
	match name {
		'object.toString' {
			if receiver.kind in [.undefined, .null_value] {
				return text('[object ' + builtin_tag(receiver) + ']')
			}
			tag := vm.symbol_lookup(receiver, well_known_symbol('toStringTag'))!
			return text('[object ' + (if tag.kind == .string_value {
				tag.s
			} else {
				builtin_tag(receiver)
			}) + ']')
		}
		'object.toLocaleString' {
			return vm.call_with_this(vm.get_property(receiver, 'toString')!, receiver, [])
		}
		'object.valueOf' { return receiver }
		'object.hasOwnProperty' { return boolean(vm.own_key(receiver, first, false)!) }
		'object.propertyIsEnumerable' {
			return boolean(vm.own_key(receiver, first, true)!)
		}
		'object.isPrototypeOf' {
			mut cursor := first
			for cursor.kind in [.array, .object, .function] {
				vm.step()!
				cursor = vm.proxy_prototype(cursor)!
				if strict_equal(receiver, cursor) { return boolean(true) }
			}
			return boolean(false)
		}
		else { return error('Unknown Object method') }
	}
}

fn (mut vm Machine) object_entries(v Value, method string) !Value {
	if method == 'ownKeys' && v.is_proxy() { return array_value(vm.proxy_all_keys(v)!) }
	keys := vm.own_keys(v, method !in ['getOwnPropertyNames', 'ownKeys'] && !(v.is_proxy() && method in [
		'values',
		'entries',
	]))!
	vm.charge(128 + keys.len * if method == 'entries' { 320 } else { 64 })!
	mut out := []Value{cap: keys.len}
	for key in keys {
		if method in ['keys', 'getOwnPropertyNames', 'ownKeys'] {
			out << text(key)
		} else {
			if !vm.own_key(v, text(key), true)! { continue }
			item := vm.get_property(v, key)!
			out << if method == 'values' { item } else { array_value([text(key), item]) }
		}
	}
	if method == 'ownKeys' && !isnil(v.obj) {
		vm.charge(v.obj.meta().symbol_keys.len * 64)!
		out << v.obj.meta().symbol_keys.values()
	}
	return array_value(out)
}

fn (mut vm Machine) own_key(v Value, key Value, enumerable bool) !bool {
	if key.kind == .symbol { return !isnil(v.obj) && u64(key.n) in v.obj.meta().symbol_slots }
	if v.is_proxy() {
		desc := vm.get_descriptor(v, key.str())!
		return desc.kind == .object && (!enumerable || desc.field('enumerable').truthy())
	}
	return own_property(v, key.str()) && (!enumerable || property_enumerable(v, key.str()))
}

fn (mut vm Machine) object_from(v Value, mapper Value, group bool) !Value {
	if group && mapper.kind !in [.function, .native] {
		return error('TypeError: expected a grouping function')
	}
	source := vm.iterable(v, false)!
	if source.kind != .array || isnil(source.obj) {
		return error('TypeError: expected an iterable')
	}
	vm.charge(128)!
	mut cell := &Cell{ null_proto: group }
	for i := 0; i < source.obj.items.len; i++ {
		item := source.obj.items[i]
		vm.step()!
		if group {
			key := vm.apply(mapper, [item, num(i)])!.str()
			if key !in cell.fields {
				vm.charge(224 + key.len)!
				cell.fields[key] = array_value([])
			}
			vm.charge(64)!
			mut bucket := (cell.fields[key] or { return error('Invalid group') }).obj
			bucket.items << item
		} else {
			if item.kind !in [.array, .object] {
				return error('TypeError: expected a key-value pair')
			}
			key := vm.get_property(item, '0')!.str()
			if key !in cell.fields { vm.charge(96 + key.len)! }
			cell.fields[key] = vm.get_property(item, '1')!
		}
	}
	return Value{ kind: .object, obj: cell }
}

// An inherited accessor runs with the actual receiver. A writable inherited
// data property instead permits creating an own property on that receiver.
fn (mut vm Machine) object_write_blocked(v Value, key string, value Value) !bool {
	mut cursor := v
	for cursor.kind in [.object, .function] && !isnil(cursor.obj) {
		if cursor.is_proxy() {
			if !vm.proxy_set(cursor, key, value, v)! {
				return error('TypeError: cannot set property')
			}
			return true
		}
		if key in cursor.obj.fields {
			flags := property_flags(cursor, key)
			if flags.accessor {
				if flags.setter.kind == .undefined { return error('TypeError: missing setter') }
				vm.call_with_this(flags.setter, v, [value])!
				return true
			}
			if !flags.writable {
				// Intrinsics are locked, but may be shadowed on ordinary instances.
				if !strict_equal(cursor, v) && (v.is_promise() || v.is_regex() || v.is_collection() || v.obj.error_kind != '') && strict_equal(cursor, vm.prototype_of(v)) {
					break
				}
				return error('TypeError: read-only property')
			}
			break
		}
		if cursor.obj.null_proto { break }
		cursor = vm.prototype_of(cursor)
		if !isnil(cursor.obj) && cursor.obj.meta().descriptors.len == 0 && cursor.obj.null_proto {
			break
		}
		vm.step()!
	}
	if v.obj.non_extensible && key !in v.obj.fields {
		return error('TypeError: object is not extensible')
	}
	return false
}

fn same_value(a Value, b Value) bool {
	if a.kind == .number && b.kind == .number {
		if math.is_nan(a.n) { return math.is_nan(b.n) }
		if a.n == 0 && b.n == 0 { return math.signbit(a.n) == math.signbit(b.n) }
	}
	return strict_equal(a, b)
}

fn (mut vm Machine) get_descriptor(v Value, key string) !Value {
	if v.is_proxy() { return vm.proxy_descriptor(v, key) }
	if !own_property(v, key) { return Value{} }
	flags := property_flags(v, key)
	vm.charge(512)!
	mut fields := map[string]Value{}
	if flags.accessor {
		fields['get'] = flags.getter
		fields['set'] = flags.setter
	} else {
		fields['value'] = vm.get_property(v, key)!
		fields['writable'] = boolean(flags.writable)
	}
	fields['enumerable'] = boolean(flags.enumerable)
	fields['configurable'] = boolean(flags.configurable)
	return object(fields)
}

fn (mut vm Machine) define_property(v Value, key string, descriptor Value) !bool {
	if v.is_proxy() { return vm.proxy_define(v, key, descriptor) }
	if v.kind !in [.object, .function, .array] || isnil(v.obj) || descriptor.kind != .object || isnil(descriptor.obj) {
		return error('TypeError: expected object and property descriptor')
	}
	mut cell := v.obj
	present := own_property(v, key)
	if !present && cell.non_extensible { return false }
	orig := if present {
		property_flags(v, key)
	} else {
		PropertyFlags{ enumerable: false, writable: false, configurable: false }
	}
	mut flags := orig
	mut fields := map[string]Value{}
	for attr in ['enumerable', 'configurable', 'value', 'writable', 'get', 'set'] {
		if vm.has_member(descriptor, attr)! { fields[attr] = vm.get_property(descriptor, attr)! }
	}
	accessor := 'get' in fields || 'set' in fields
	data := 'value' in fields || 'writable' in fields
	if accessor && data { return error('TypeError: mixed accessor and data property') }
	if accessor || data { flags.accessor = accessor }
	if attr := fields['enumerable'] { flags.enumerable = attr.truthy() }
	if attr := fields['configurable'] { flags.configurable = attr.truthy() }
	if attr := fields['writable'] { flags.writable = attr.truthy() }
	if getter := fields['get'] { flags.getter = getter }
	if setter := fields['set'] { flags.setter = setter }
	if flags.getter.kind !in [.native, .function, .undefined] || flags.setter.kind !in [
		.native,
		.function,
		.undefined,
	] {
		return error('TypeError: invalid property accessor')
	}
	if present && !orig.configurable {
		if flags.configurable || flags.enumerable != orig.enumerable || flags.accessor != orig.accessor {
			return false
		}
		if orig.accessor {
			if !same_value(orig.getter, flags.getter) || !same_value(orig.setter, flags.setter) {
				return false
			}
		} else if !orig.writable {
			if flags.writable { return false }
			if new_value := fields['value'] {
				if !same_value(vm.get_property(v, key)!, new_value) { return false }
			}
		}
	}
	if key !in cell.meta().descriptors { vm.charge(256 + key.len)! }
	if v.kind == .array {
		if flags.accessor { return error('TypeError: array accessor properties unsupported') }
		if key != 'length' && index_of_key(key) >= cell.items.len && !property_flags(v, 'length').writable {
			return false
		}
		if !present || ('value' in fields && orig.writable) {
			vm.set_property(v, key, fields['value'] or { Value{} })!
		}
		mut meta := cell.ensure_meta()
		meta.descriptors[key] = flags
		return true
	}
	if !present { vm.charge(96 + key.len)! }
	cell.detach_fields()
	if flags.accessor {
		cell.fields[key] = Value{}
		flags.writable = false
	} else {
		flags.getter = Value{}
		flags.setter = Value{}
		cell.fields[key] = fields['value'] or { cell.fields[key] or { Value{} } }
	}
	mut meta := cell.ensure_meta()
	meta.descriptors[key] = flags
	return true
}

fn (mut vm Machine) define_properties(target Value, properties Value) ! {
	for key in vm.own_keys(properties, true)! {
		descriptor := vm.get_property(properties, key)!
		if !vm.define_property(target, key, descriptor)! {
			return error('TypeError: cannot redefine property')
		}
	}
}

fn (mut vm Machine) object_method(name string, args []Value) !Value {
	v := args[0] or { Value{} }
	second := args[1] or { Value{} }
	third := args[2] or { Value{} }
	reflect := name.starts_with('Reflect.')
	method := name.all_after('.')
	if name == 'Reflect.construct' { return vm.reflect_construct(args) }
	if reflect && v.kind !in [.object, .array, .native, .function] {
		return error('TypeError: expected an object')
	}
	if v.is_proxy() && method in ['freeze', 'seal', 'preventExtensions', 'isExtensible', 'isFrozen',
		'isSealed'] {
		return vm.proxy_integrity(v, method, reflect)
	}
	if second.kind == .symbol {
		if method == 'getOwnPropertyDescriptor' && v.kind == .native && v.label in [
			'Array',
			'typed:ArrayBuffer',
			'collection:Map',
			'collection:Set',
			'Promise',
			'RegExp',
		] && strict_equal(second, well_known_symbol('species')) {
			vm.charge(512)!
			return object({
				'get':          native_fn('get [Symbol.species]')
				'set':          Value{}
				'enumerable':   boolean(false)
				'configurable': boolean(true)
			})
		}
		match method {
			'defineProperty' {
				if third.kind != .object || isnil(third.obj) || 'get' in third.obj.fields || 'set' in third.obj.fields {
					return error('TypeError: expected a symbol data descriptor')
				}
				vm.symbol_store(v, second, third.field('value'))!
				return if reflect { boolean(true) } else { v }
			}
			'get' { return vm.proxy_symbol_get(v, second, args[2] or { v }) }
			'set' { return boolean(vm.proxy_symbol_set(v, second, third, args[3] or { v })!) }
			'has' { return boolean(vm.symbol_has(v, second)!) }
			'deleteProperty' { return boolean(vm.symbol_delete(v, second)!) }
			else {}
		}
	}
	match method {
		'is' { return boolean(same_value(v, second)) }
		'create' {
			if v.kind !in [.object, .null_value] { return error('TypeError: invalid prototype') }
			vm.charge(128)!
			result := Value{ kind: .object, obj: &Cell{ prototype: v.obj, null_proto: v.kind == .null_value } }
			if second.kind != .undefined { vm.define_properties(result, second)! }
			return result
		}
		'fromEntries', 'groupBy' { return vm.object_from(v, second, method == 'groupBy') }
		'keys', 'values', 'entries', 'ownKeys', 'getOwnPropertyNames' {
			return vm.object_entries(v, method)
		}
		'assign' {
			if v.kind !in [.object, .array] { return error('TypeError: expected an object target') }
			for source in args[1..] {
				if source.kind in [.undefined, .null_value] { continue }
				for key in vm.own_keys(source, true)! {
					vm.step()!
					if !vm.own_key(source, text(key), true)! { continue }
					item := vm.get_property(source, key)!
					if key == '__proto__' && !own_property(v, key) && !v.obj.null_proto {
						if item.kind in [.object, .function, .null_value] && !vm.set_prototype(v, item)! {
							return error('TypeError: invalid prototype chain')
						}
					} else {
						vm.set_property(v, key, item)!
					}
				}
				if !isnil(source.obj) {
					for id, sym in source.obj.meta().symbol_keys {
						if item := source.obj.meta().symbol_slots[id] {
							vm.symbol_store(v, sym, item)!
						}
					}
				}
			}
			return v
		}
		'freeze', 'seal', 'preventExtensions' {
			if v.kind in [.object, .array, .function] && !isnil(v.obj) {
				mut cell := v.obj
				cell.non_extensible = true
				if method != 'preventExtensions' { cell.sealed = true }
				if method == 'freeze' { cell.frozen = true }
			}
			return if reflect { boolean(true) } else { v }
		}
		'isExtensible', 'isFrozen', 'isSealed' {
			if v.kind !in [.object, .array, .function] || isnil(v.obj) {
				return boolean(method != 'isExtensible')
			}
			if method == 'isExtensible' { return boolean(!v.obj.non_extensible) }
			if !v.obj.non_extensible { return boolean(false) }
			if v.obj.frozen || (method == 'isSealed' && v.obj.sealed) { return boolean(true) }
			for key in vm.own_keys(v, false)! {
				flags := property_flags(v, key)
				if flags.configurable || (method == 'isFrozen' && !flags.accessor && flags.writable) {
					return boolean(false)
				}
			}
			return boolean(true)
		}
		else {}
	}
	if v.kind in [.undefined, .null_value] { return error('TypeError: expected an object') }
	match method {
		'hasOwn' { return boolean(vm.own_key(v, second, false)!) }
		'get' { return vm.proxy_get(v, second.str(), args[2] or { v }) }
		'set' { return boolean(vm.proxy_set(v, second.str(), third, args[3] or { v })!) }
		'apply' {
			if third.kind !in [.object, .array] {
				return error('TypeError: expected argument list')
			}
			return vm.invoke_function_method(vm.function_member(v, 'apply')!, [second, third])
		}
		'has' { return boolean(vm.proxy_has(v, second.str())!) }
		'deleteProperty' { return boolean(vm.delete_property(v, second.str())!) }
		'getPrototypeOf' { return vm.proxy_prototype(v) }
		'setPrototypeOf' {
			ok := vm.set_prototype(v, second)!
			if reflect { return boolean(ok) }
			if !ok { return error('TypeError: invalid prototype chain') }
			return v
		}
		'getOwnPropertyDescriptor' { return vm.get_descriptor(v, second.str()) }
		'getOwnPropertyDescriptors' {
			vm.charge(128)!
			mut descriptors := map[string]Value{}
			for key in vm.own_keys(v, false)! {
				vm.charge(96 + key.len)!
				descriptors[key] = vm.get_descriptor(v, key)!
			}
			return object(descriptors)
		}
		'defineProperties' {
			vm.define_properties(v, second)!
			return v
		}
		'defineProperty' {
			ok := vm.define_property(v, second.str(), third)!
			if reflect { return boolean(ok) }
			if !ok { return error('TypeError: cannot redefine property') }
			return v
		}
		else { return error('Unknown object method') }
	}
}
