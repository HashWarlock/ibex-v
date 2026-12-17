module ibex

import math

// The ordinary Array fast paths read Cell.items directly. Calls on a proxy
// need per-index Get/Has/Set/Delete, including during callback mutation.
fn (mut vm Machine) proxy_array_method(v Value, name string, args []Value) !Value {
	if name == 'array.valueOf' { return v }
	if name == 'array.toString' {
		join := vm.get_property(v, 'join')!
		if join.kind !in [.native, .function] { return text('[object Array]') }
		return vm.call_with_this(join, v, [])
	}
	n := vm.get_property(v, 'length')!.to_number()
	if n > array_length_limit { return error('RangeError: invalid Proxy array length') }
	length := if n > 0 { int(n) } else { 0 }
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	match name {
		'array.at' {
			i := relative_index(first, length)
			if i < 0 || i >= length { return Value{} }
			return vm.get_property(v, i.str())
		}
		'array.push' {
			if args.len > array_length_limit - length {
				return error('RangeError: array too large')
			}
			for offset, item in args {
				vm.step()!
				vm.set_property(v, (length + offset).str(), item)!
			}
			vm.set_property(v, 'length', num(length + args.len))!
			return num(length + args.len)
		}
		'array.pop' {
			if length == 0 {
				vm.set_property(v, 'length', num(0))!
				return Value{}
			}
			key := (length - 1).str()
			item := vm.get_property(v, key)!
			if !vm.delete_property(v, key)! {
				return error('TypeError: cannot delete array element')
			}
			vm.set_property(v, 'length', num(length - 1))!
			return item
		}
		'array.join' {
			sep := if first.kind == .undefined { ',' } else { first.str() }
			vm.charge(24 * length)!
			mut parts := []string{cap: length}
			for i in 0 .. length {
				vm.step()!
				item := vm.get_property(v, i.str())!
				part := if item.kind in [.null_value, .undefined] || strict_equal(v, item) {
					''
				} else {
					item.str()
				}
				vm.charge(part.len + if i == 0 { 0 } else { sep.len })!
				parts << part
			}
			return text(parts.join(sep))
		}
		'array.slice' {
			start := slice_index(first, 0, length)
			end := slice_index(second, length, length)
			count := math.max(0, end - start)
			vm.charge(128 + count * 96)!
			mut cell := &Cell{ items: []Value{len: count} }
			for i in 0 .. count {
				vm.step()!
				key := (start + i).str()
				if vm.proxy_has(v, key)! {
					cell.items[i] = vm.get_property(v, key)!
				} else {
					cell.mark_hole(i)
				}
			}
			return Value{ kind: .array, obj: cell }
		}
		'array.includes', 'array.indexOf', 'array.lastIndexOf' {
			reverse := name == 'array.lastIndexOf'
			offset := relative_index(second, length)
			start := if reverse {
				if args.len > 1 { math.min(offset, length - 1) } else { length - 1 }
			} else {
				math.max(0, offset)
			}
			for i := start; i >= 0 && i < length; i += if reverse { -1 } else { 1 } {
				vm.step()!
				key := i.str()
				if name != 'array.includes' && !vm.proxy_has(v, key)! { continue }
				item := vm.get_property(v, key)!
				if strict_equal(item, first) || (name == 'array.includes' && same_value(item, first)) {
					return if name == 'array.includes' { boolean(true) } else { num(i) }
				}
			}
			return if name == 'array.includes' { boolean(false) } else { num(-1) }
		}
		'array.map', 'array.filter', 'array.forEach', 'array.some', 'array.every', 'array.find',
		'array.findIndex',
		'array.findLast', 'array.findLastIndex', 'array.reduce', 'array.reduceRight' {
		}
		else { return error('TypeError: unsupported Proxy array method ' + name) }
	}
	if first.kind !in [.function, .native] { return error('TypeError: expected an array callback') }
	reverse := name in ['array.findLast', 'array.findLastIndex', 'array.reduceRight']
	reducing := name in ['array.reduce', 'array.reduceRight']
	finding := name in ['array.find', 'array.findIndex', 'array.findLast', 'array.findLastIndex']
	mut have := args.len > 1
	mut accumulator := second
	vm.charge(128 + if name == 'array.map' { 96 * length } else { 0 })!
	mut output := &Cell{}
	if name == 'array.map' { output.items = []Value{len: length} }
	for j in 0 .. length {
		vm.step()!
		i := if reverse { length - 1 - j } else { j }
		key := i.str()
		if !finding && !vm.proxy_has(v, key)! {
			if name == 'array.map' { output.mark_hole(i) }
			continue
		}
		item := vm.get_property(v, key)!
		if reducing {
			accumulator = if have { vm.apply(first, [accumulator, item, num(i), v])! } else { item }
			have = true
			continue
		}
		result := vm.call_with_this(first, second, [item, num(i), v])!
		match name {
			'array.map' { output.items[i] = result }
			'array.filter' {
				if result.truthy() {
					vm.charge(64)!
					output.items << item
				}
			}
			'array.some', 'array.every' {
				if result.truthy() == (name == 'array.some') { return boolean(result.truthy()) }
			}
			'array.find', 'array.findLast' {
				if result.truthy() { return item }
			}
			'array.findIndex', 'array.findLastIndex' {
				if result.truthy() { return num(i) }
			}
			else {}
		}
	}
	if reducing {
		if !have { return error('TypeError: empty reduce without initial value') }
		return accumulator
	}
	return match name {
		'array.map', 'array.filter' { Value{ kind: .array, obj: output } }
		'array.some', 'array.every' { boolean(name == 'array.every') }
		'array.findIndex', 'array.findLastIndex' { num(-1) }
		else { Value{} }
	}
}
