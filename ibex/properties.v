module ibex

import math

fn index_of_key(key string) int {
	if key.len == 0 || key.len > 10 || (key.len > 1 && key[0] == `0`) {
		return -1
	}
	mut i := u64(0)
	for c in key {
		if !c.is_digit() { return -1 }
		i = i * 10 + u64(c - `0`)
	}
	return if i >= 4294967295 { -1 } else { int(i) }
}

// Bound methods carry their receiver separately. Their static labels can
// be reused without allocating a new string for every method lookup.
fn array_native_label(key string) string {
	return match key {
		'push' { 'array.push' }
		'pop' { 'array.pop' }
		'join' { 'array.join' }
		'includes' { 'array.includes' }
		'indexOf' { 'array.indexOf' }
		'map' { 'array.map' }
		'filter' { 'array.filter' }
		'reduce' { 'array.reduce' }
		'forEach' { 'array.forEach' }
		'slice' { 'array.slice' }
		'at' { 'array.at' }
		'concat' { 'array.concat' }
		'every' { 'array.every' }
		'some' { 'array.some' }
		'find' { 'array.find' }
		'findIndex' { 'array.findIndex' }
		'findLast' { 'array.findLast' }
		'findLastIndex' { 'array.findLastIndex' }
		'reduceRight' { 'array.reduceRight' }
		'lastIndexOf' { 'array.lastIndexOf' }
		'reverse' { 'array.reverse' }
		'fill' { 'array.fill' }
		'shift' { 'array.shift' }
		'unshift' { 'array.unshift' }
		'toString' { 'array.toString' }
		'sort' { 'array.sort' }
		'flat' { 'array.flat' }
		'flatMap' { 'array.flatMap' }
		'copyWithin' { 'array.copyWithin' }
		'splice' { 'array.splice' }
		'toSorted' { 'array.toSorted' }
		'toSpliced' { 'array.toSpliced' }
		'toReversed' { 'array.toReversed' }
		'with' { 'array.with' }
		'valueOf' { 'array.valueOf' }
		else { '' }
	}
}

// Static method lookup can skip property dispatch for an unmodified
// array or an object's own data property. Accessors, exotic objects and
// all misses continue through get_property for full receiver semantics.
fn (v Value) own_method(key string) ?Value {
	if isnil(v.obj) || v.obj.is_arguments { return none }
	if v.kind == .array {
		if !isnil(v.obj.prototype) || v.obj.fields.len != 0 { return none }
		label := array_native_label(key)
		if label == '' { return none }
		return Value{ kind: .native, label: label, obj: v.obj }
	}
	if v.kind != .object || !isnil(v.obj.proxy) || !isnil(v.obj.typed) || !isnil(v.obj.promise)
		|| !isnil(v.obj.collection) || !isnil(v.obj.regex) || !isnil(v.obj.date)
		|| !isnil(v.obj.generator) || !isnil(v.obj.constructor_id) || v.obj.error_kind != ''
		|| v.obj.boxed != .undefined {
		return none
	}
	if !isnil(v.obj.extra) {
		if flags := v.obj.extra.descriptors[key] {
			if flags.accessor { return none }
		}
	}
	return v.obj.fields[key] or { return none }
}

fn (mut vm Machine) get_property(v Value, key string) !Value {
	if v.kind == .string_value && key == 'length' { return num(utf16_length(v.s)) }
	if v.is_proxy() { return vm.proxy_get(v, key, v) }
	if v.kind in [.object, .array] && !isnil(v.obj) && v.obj.is_arguments && key == 'callee' {
		return error('TypeError: restricted arguments property')
	}
	if (v.kind == .array || v.is_typed_array()) && key in ['keys', 'values', 'entries'] && !isnil(v.obj) && key !in v.obj.fields {
		return Value{ kind: .native, label: 'Symbol.' + key, obj: v.obj }
	}
	if v.kind == .symbol || (v.kind == .native && v.label == 'Symbol') {
		return vm.symbol_get(v, key)
	}
	if v.kind in [.native, .function] && key in ['call', 'apply', 'bind'] {
		if v.label == '#FunctionPrototype' { return native_fn('#generic:' + key) }
		return vm.function_member(v, key)!
	}
	match v.kind {
		.undefined, .null_value {
			return error('TypeError: cannot read property ${key} of ${v.str()}')
		}
		.object {
			if !isnil(v.obj) && !isnil(v.obj.constructor_id) && key !in v.obj.fields {
				if proto := v.obj.constructor_id.fields['prototype'] {
					if proto.kind == .array { return vm.get_property(proto, key) }
				}
			}
			if v.is_promise() { return vm.promise_get(v, key) }
			if v.is_collection() { return vm.collection_get(v, key) }
			if v.is_typed() { return vm.typed_get(v, key) }
			if !isnil(v.obj) && (v.obj.frozen || v.obj.boxed != .undefined) && key !in v.obj.fields {
				scalar := vm.scalar_prototype(v)
				if scalar.kind != .undefined {
					property := vm.get_property(scalar, key)!
					if property.kind != .undefined { return property }
				}
			}
			return vm.lookup_object(v, key)
		}
		.array {
			if isnil(v.obj) { return error('Invalid array reference') }
			if key == 'length' { return num(array_length_of(v.obj)) }
			// An explicit undefined is still an own element. Only a hole or
			// a missing index may be supplied by the prototype.
			if key.len > 0 && key[0].is_digit() {
				index := index_of_key(key)
				if index >= 0 && index < v.obj.items.len && !v.obj.is_hole(index) {
					return v.obj.items[index]
				}
			}
			if !isnil(v.obj.prototype) && key !in v.obj.fields {
				inherited := vm.lookup_from(Value{ kind: .object, obj: v.obj.prototype }, key, v)!
				if inherited.kind != .undefined { return inherited }
			}
			if key == 'constructor' { return native_fn('Array') }
			if key in ['hasOwnProperty', 'propertyIsEnumerable', 'isPrototypeOf'] {
				return native_fn('object.' + key)
			}
			if field := v.obj.fields[key] { return field }
			label := array_native_label(key)
			if label != '' { return Value{ kind: .native, label: label, obj: v.obj } }
			return Value{}
		}
		.string_value {
			if key in ['toUpperCase', 'toLowerCase', 'includes', 'startsWith', 'endsWith', 'trim',
				'slice', 'split', 'indexOf', 'lastIndexOf', 'at', 'charAt', 'charCodeAt', 'codePointAt',
				'substring', 'trimStart', 'trimEnd', 'repeat', 'toString', 'valueOf', 'padStart',
				'padEnd', 'replace', 'replaceAll', 'isWellFormed', 'toWellFormed', 'concat', 'substr',
				'match', 'matchAll', 'search'] {
				return Value{ kind: .native, label: 'string.' + key, s: v.s }
			}
			i := index_of_key(key)
			if i >= 0 && i < v.s.len {
				return char_value(v.s, i, 'string.index')
			}
		}
		.function {
			if !isnil(v.obj) && key !in v.obj.fields {
				if key == 'name' { return text(v.label) }
				if key == 'length' && v.obj.function > 0 && v.obj.function < vm.plans.len {
					return num(vm.plans[v.obj.function].params.len)
				}
			}
			return vm.lookup_object(v, key)
		}
		.bigint {
			if key in ['toString', 'valueOf'] {
				return Value{ kind: .native, label: 'bigint.' + key, s: v.s }
			}
		}
		.native {
			if v.label in ['promise:accept', 'promise:refuse', '#throwTypeError'] {
				if key == 'name' { return text('') }
				if key == 'length' { return num(if v.label == '#throwTypeError' { 0 } else { 1 }) }
			}
			if key == 'prototype' && v.label in error_types {
				return vm.load_intrinsic('#' + v.label + 'Prototype')
			}
			if key == 'prototype' && v.label in ['Function', 'RegExp', 'Promise', 'collection:Map',
				'collection:Set'] {
				return vm.load_intrinsic('#' + v.label + 'Prototype')
			}
			if v.label == '#FunctionPrototype' && key in ['arguments', 'caller'] {
				return error('TypeError: restricted function property')
			}
			if v.label == 'typed:ArrayBuffer' && key == 'prototype' {
				return vm.load_intrinsic('#ArrayBufferPrototype')
			}
			if v.label.starts_with('#asyncGen:') && key == 'length' { return num(1) }
			if v.label == 'get [Symbol.species]' && key == 'name' { return text(v.label) }
			if v.label == 'Date' && key in ['now', 'UTC', 'parse'] {
				return native_fn('Date.' + key)
			}
			if v.label == 'BigInt' && key in ['asIntN', 'asUintN'] {
				return native_fn('BigInt.' + key)
			}
			if v.label == 'Proxy' && key == 'revocable' { return native_fn('Proxy.revocable') }
			if v.label == '#proxyRevoke' {
				if key == 'name' { return text('') }
				if key == 'length' { return num(0) }
			}
			if v.label == 'Error' && key == 'captureStackTrace' {
				return native_fn('#captureStackTrace')
			}
			if v.label == 'Promise' { return vm.promise_get(v, key) }
			if v.label.starts_with('collection:') { return vm.collection_get(v, key) }
			if v.label.starts_with('typed:') { return vm.typed_get(v, key) }
			if key == 'prototype' && v.label in ['Array', 'String', 'Number', 'Boolean'] {
				return vm.load_intrinsic('#' + v.label + 'Prototype')
			}
			if v.label == 'Object' {
				if key == 'prototype' { return vm.root.values['#ObjectPrototype'] or { Value{} } }
				if key in object_methods { return native_fn('Object.' + key) }
			}
			if v.label == 'Array' && key in ['isArray', 'from', 'of'] {
				return native_fn('Array.' + key)
			}
			if v.label == 'String' && key in ['fromCharCode', 'fromCodePoint', 'raw'] {
				return native_fn('String.' + key)
			}
			if v.label == 'Number' { return number_property(key) }
		}
		.number {
			if key in ['toString', 'toFixed', 'toExponential', 'toPrecision', 'valueOf'] {
				return Value{ kind: .native, label: 'number.' + key, n: v.n }
			}
		}
		.boolean {
			if key in ['toString', 'valueOf'] {
				return Value{ kind: .native, label: 'boolean.' + key, n: v.n }
			}
		}
		else {}
	}
	return Value{}
}

fn (mut vm Machine) set_property(v Value, key string, value Value) ! {
	if v.is_proxy() {
		if !vm.proxy_set(v, key, value, v)! { return error('TypeError: cannot set property') }
		return
	}
	if v.kind !in [.object, .array, .function] || isnil(v.obj) {
		return error('TypeError: cannot set property ${key}')
	}
	if v.is_typed() { return vm.typed_set(v, key, value) }
	mut cell := v.obj
	if v.kind in [.object, .function] {
		if !cell.frozen && isnil(cell.extra) && key in cell.fields {
			cell.detach_fields()
			cell.fields[key] = value
			return
		}
		if vm.object_write_blocked(v, key, value)! { return }
		if key !in cell.fields { vm.charge(96 + key.len)! }
		cell.detach_fields()
		cell.fields[key] = value
		return
	}
	if cell.meta().descriptors.len > 0 {
		if !property_flags(v, key).writable || (index_of_key(key) >= array_length_of(cell) && !property_flags(v, 'length').writable) {
			return error('TypeError: read-only array property')
		}
	}
	if cell.frozen || (cell.non_extensible && !own_property(v, key)) {
		return error('TypeError: array is not writable')
	}
	if key == 'length' {
		n := checked_length(value.to_number())!
		if n - cell.items.len > 1024 || 'length' in cell.fields {
			vm.sparse_resize(v, n)!
			if n > cell.items.len { return }
		}
		if n < cell.items.len {
			if cell.sealed { return error('TypeError: sealed array cannot shrink') }
			cell.items.trim(n)
			if !isnil(cell.holes) {
				for i in cell.holes.slots.keys() {
					if i >= n { cell.fill_hole(i) }
				}
			}
		} else if n > cell.items.len {
			vm.charge((n - cell.items.len) * 96)!
			for cell.items.len < n {
				cell.mark_hole(cell.items.len)
				cell.items << Value{}
			}
		}
		return
	}
	i := index_of_key(key)
	if i < 0 {
		if key !in cell.fields { vm.charge(96 + key.len)! }
		cell.fields[key] = value
		return
	}
	if i - cell.items.len > 1024 || ('length' in cell.fields && i >= cell.items.len) {
		if key !in cell.fields { vm.charge(96 + key.len)! }
		if i >= array_length_of(cell) { vm.sparse_resize(v, i + 1)! }
		cell.fields[key] = value
		return
	}
	if i >= cell.items.len {
		vm.charge((i + 1 - cell.items.len) * 96)!
		for cell.items.len < i {
			cell.mark_hole(cell.items.len)
			cell.items << Value{}
		}
		cell.items << value
	} else {
		cell.items[i] = value
		cell.fill_hole(i)
	}
}

fn slice_index(value Value, fallback int, length int) int {
	if value.kind == .undefined { return fallback }
	n := value.to_number()
	if n >= length { return length }
	if n <= -length || math.is_nan(n) { return 0 }
	i := int(n)
	return if i < 0 { length + i } else { i }
}

// Keep relative indexes outside the valid range distinct from the clamped
// slice bounds. Convert only after ruling out infinite or enormous numbers.
fn relative_index(value Value, length int) int {
	n := math.trunc(value.to_number())
	if math.is_nan(n) { return 0 }
	if n < -length { return -1 }
	if n >= length { return length }
	return if n < 0 { length + int(n) } else { int(n) }
}

fn (mut vm Machine) array_method(callee Value, args []Value) !Value {
	mut cell := callee.obj
	if isnil(cell) { return error('Invalid array method') }
	receiver := Value{ kind: .array, obj: cell }
	if 'length' in cell.fields {
		if callee.label == 'array.at' {
			n := array_length_of(cell)
			index := relative_index(args[0] or { Value{} }, n)
			return if index < 0 || index >= n {
				Value{}
			} else {
				vm.get_property(receiver, index.str())!
			}
		}
		if callee.label == 'array.valueOf' { return receiver }
		if callee.label != 'array.flat' { vm.materialize_array(receiver)! }
	}
	if callee.label in ['array.map', 'array.reduce', 'array.reduceRight'] {
		return vm.array_callbacks(callee.label, receiver, args)
	}
	length := cell.items.len
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	if cell.meta().descriptors.len > 0 && callee.label in ['array.push', 'array.pop', 'array.shift',
		'array.unshift', 'array.splice'] && !property_flags(receiver, 'length').writable {
		return error('TypeError: read-only array length')
	}
	if cell.frozen && callee.label in ['array.push', 'array.pop', 'array.shift', 'array.unshift',
		'array.splice', 'array.sort', 'array.reverse', 'array.fill', 'array.copyWithin'] {
		return error('TypeError: array is frozen')
	}
	if cell.non_extensible && ((callee.label in ['array.push', 'array.unshift'] && args.len > 0) || callee.label == 'array.splice' || (cell.sealed && callee.label in [
		'array.shift',
		'array.pop',
	] && length > 0)) {
		return error('TypeError: array is not extensible')
	}
	match callee.label {
		'array.valueOf' { return receiver }
		'array.copyWithin' {
			copy_within(mut cell, args)
			return receiver
		}
		'array.splice', 'array.toSpliced' {
			return vm.array_splice(mut cell, args, callee.label == 'array.toSpliced')
		}
		'array.toSorted', 'array.toReversed', 'array.with' {
			return vm.array_copy(receiver, callee.label, args)
		}
		'array.flat' {
			depth := if first.kind == .undefined { 1.0 } else { math.trunc(first.to_number()) }
			vm.charge(128)!
			mut items := []Value{}
			vm.flatten_into(receiver, depth, 0, mut items)!
			return array_value(items)
		}
		'array.at' { return receiver.at(relative_index(first, length)) }
		'array.push', 'array.unshift' {
			vm.charge(args.len * 64)!
			if args.len > 0 {
				if callee.label == 'array.push' {
					cell.items << args
				} else {
					cell.items.insert(0, args)
					shift_holes(mut cell, args.len)
				}
			}
			return num(cell.items.len)
		}
		'array.pop' {
			cell.fill_hole(length - 1)
			return if length > 0 { cell.items.pop() } else { Value{} }
		}
		'array.shift' {
			if length == 0 { return Value{} }
			head := cell.items[0]
			cell.items.delete(0)
			shift_holes(mut cell, -1)
			return head
		}
		'array.reverse' {
			cell.items.reverse_in_place()
			if !isnil(cell.holes) {
				keys := cell.holes.slots.keys()
				cell.holes = unsafe { nil }
				for index in keys { cell.mark_hole(length - 1 - index) }
			}
			return receiver
		}
		'array.fill' {
			start := slice_index(second, 0, length)
			end := slice_index(args[2] or { Value{} }, length, length)
			for i := start; i < end; i++ {
				cell.items[i] = first
				cell.fill_hole(i)
			}
			return receiver
		}
		'array.concat' {
			vm.charge(128 + length * 64)!
			mut output := &Cell{ items: cell.items.clone(), holes: copy_holes(cell.holes) }
			for arg in args {
				if arg.kind == .array && !isnil(arg.obj) {
					vm.materialize_array(arg)!
					vm.charge(arg.obj.items.len * 64)!
					if !isnil(arg.obj.holes) {
						for index, _ in arg.obj.holes.slots {
							output.mark_hole(output.items.len + index)
						}
					}
					output.items << arg.obj.items
				} else {
					vm.charge(64)!
					output.items << arg
				}
			}
			return Value{ kind: .array, obj: output }
		}
		'array.join', 'array.toString' {
			sep := if first.kind == .undefined || callee.label == 'array.toString' {
				','
			} else {
				first.str()
			}
			mut parts := []string{}
			for i in 0 .. length {
				item := cell.items[i] or { Value{} }
				part := if item.kind in [.undefined, .null_value] || strict_equal(item, receiver) {
					''
				} else if item.kind in [.object, .array] {
					vm.to_primitive(item, 'string')!.str()
				} else if item.kind == .symbol {
					return error('TypeError: cannot convert Symbol to string')
				} else {
					item.str()
				}
				vm.charge(part.len + if i > 0 { sep.len } else { 0 })!
				parts << part
			}
			return text(parts.join(sep))
		}
		'array.slice' {
			start := slice_index(first, 0, length)
			end := slice_index(second, length, length)
			vm.charge(128 + math.max(0, end - start) * 64)!
			if end <= start { return array_value([]) }
			result := array_value(cell.items[start..end])
			mut output := result.obj
			if !isnil(cell.holes) {
				for index, _ in cell.holes.slots {
					if index >= start && index < end { output.mark_hole(index - start) }
				}
			}
			return result
		}
		'array.includes', 'array.indexOf', 'array.lastIndexOf' {
			reverse := callee.label == 'array.lastIndexOf'
			offset := relative_index(second, length)
			start := if reverse {
				if args.len > 1 && offset < length { offset } else { length - 1 }
			} else {
				math.max(0, offset)
			}
			mut found := -1
			for i := start; i >= 0 && i < length; i += if reverse { -1 } else { 1 } {
				if callee.label != 'array.includes' && cell.is_hole(i) { continue }
				item := cell.items[i]
				same_nan := callee.label == 'array.includes' && item.kind == .number && first.kind == .number
					&& math.is_nan(item.n) && math.is_nan(first.n)
				if same_nan || strict_equal(item, first) {
					found = i
					break
				}
			}
			return if callee.label == 'array.includes' { boolean(found >= 0) } else { num(found) }
		}
		'array.sort' {
			holes := if isnil(cell.holes) { 0 } else { cell.holes.slots.len }
			vm.sort_items(mut cell, first)!
			if holes > 0 {
				cell.holes = unsafe { nil }
				for i in length - holes .. length { cell.mark_hole(i) }
			}
			return receiver
		}
		else {}
	}
	return vm.array_callbacks(callee.label, receiver, args)
}

fn mapped_array(source &Cell, n int) Value {
	return Value{
		kind: .array
		obj:  &Cell{
			items:          []Value{len: n}
			prototype:      source.prototype
			constructor_id: source.constructor_id
		}
	}
}

fn (mut vm Machine) array_callbacks(label string, receiver Value, args []Value) !Value {
	cell := receiver.obj
	length := cell.items.len
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	if first.kind !in [.native, .function] {
		return error('TypeError: expected an array callback')
	}
	reverse := label in ['array.reduceRight', 'array.findLast', 'array.findLastIndex']
	reducing := label in ['array.reduce', 'array.reduceRight']
	finding := label in ['array.find', 'array.findLast', 'array.findIndex', 'array.findLastIndex']
	mut seeded := args.len >= 2
	if (label == 'array.map' || reducing) && first.kind == .function && !isnil(first.obj)
		&& !first.is_proxy() && voidptr(first.obj.realm) == voidptr(vm.root) {
		if result := vm.dense_math(label, first.obj.function, receiver, second, seeded, 0) {
			return result
		}
	}
	mut mapped := Value{}
	if label in ['array.map', 'array.filter', 'array.flatMap'] {
		vm.charge(128)!
		n := if label == 'array.map' { length } else { 0 }
		if n > 0 { vm.charge(n * 64)! }
		mapped = mapped_array(cell, n)
	}
	mut output := mapped.obj
	mut acc := second
	// Take the initial length once. A callback may append, remove or mutate elements.
	for offset in 0 .. length {
		i := if reverse { length - 1 - offset } else { offset }
		if !finding && (i >= cell.items.len || cell.is_hole(i)) {
			if label == 'array.map' { output.mark_hole(i) }
			continue
		}
		elem := cell.items[i] or {
			if !finding { continue }
			Value{}
		}
		if reducing && !seeded {
			seeded = true
			acc = elem
			continue
		}
		if first.kind == .native { vm.step()! }
		if reducing {
			acc = vm.apply(first, [acc, elem, num(i), receiver])!
			continue
		}
		val := vm.call_with_this(first, second, [elem, num(i), receiver])!
		match label {
			'array.some' {
				if val.truthy() { return boolean(true) }
			}
			'array.every' {
				if !val.truthy() { return boolean(false) }
			}
			'array.find', 'array.findLast' {
				if val.truthy() { return elem }
			}
			'array.findIndex', 'array.findLastIndex' {
				if val.truthy() { return num(i) }
			}
			'array.map' { output.items[i] = val }
			'array.flatMap' {
				if val.kind == .array && !isnil(val.obj) {
					vm.flatten_into(val, 0, 0, mut output.items)!
				} else {
					vm.charge(64)!
					output.items << val
				}
			}
			'array.filter' {
				if val.truthy() {
					vm.charge(64)!
					output.items << elem
				}
			}
			else {}
		}
	}
	if reducing && !seeded {
		return error('TypeError: reduce of empty array with no initial value')
	}
	return match label {
		'array.reduce', 'array.reduceRight' { acc }
		'array.some', 'array.every' { boolean(label == 'array.every') }
		'array.findIndex', 'array.findLastIndex' { num(-1) }
		'array.map', 'array.filter', 'array.flatMap' {
			output.prototype = cell.prototype
			output.constructor_id = cell.constructor_id
			mapped
		}
		else { Value{} }
	}
}

// A stable merge sort uses a snapshot because a comparator can modify the
// receiver. Debit comparisons against guest fuel even for the default order.
fn (mut vm Machine) sort_items(mut cell Cell, compare Value) ! {
	if compare.kind !in [.undefined, .function, .native] {
		return error('TypeError: expected an array comparator')
	}
	n := cell.items.len
	if n < 2 { return }
	vm.charge(n * 128)!
	mut a := cell.items.clone()
	mut b := []Value{len: n}
	for width := 1; width < n; width *= 2 {
		for base := 0; base < n; base += 2 * width {
			mid := math.min(n, base + width)
			end := math.min(n, mid + width)
			mut i, mut j := base, mid
			for k in base .. end {
				mut right := i == mid
				if i < mid && j < end {
					vm.step()!
					if a[i].kind == .undefined || a[j].kind == .undefined {
						right = a[j].kind != .undefined
					} else if compare.kind == .undefined {
						right = js_less(a[j].str(), a[i].str())
					} else {
						right = vm.apply(compare, [a[j], a[i]])!.to_number() < 0
					}
				}
				if right {
					b[k] = a[j]
					j++
				} else {
					b[k] = a[i]
					i++
				}
			}
		}
		for i, item in b { a[i] = item }
	}
	if cell.items.len > n { a << cell.items[n..] }
	cell.items = a.clone()
}
