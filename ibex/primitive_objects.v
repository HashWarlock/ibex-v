module ibex

fn (mut vm Machine) boxed_constructor(name string, args []Value) !Value {
	primitive := vm.builtin(native_fn(name), args)!
	vm.charge(192)!
	proto := vm.root.values['#' + name + 'Prototype'] or { Value{} }
	mut cell := &Cell{ items: [primitive], prototype: proto.obj, boxed: primitive.kind }
	if primitive.kind == .string_value {
		length := utf16_length(primitive.s)
		vm.charge(256 + 256 * length)!
		cell.fields['length'] = num(length)
		mut extra1 := cell.ensure_meta()
		extra1.descriptors['length'] = PropertyFlags{ writable: false, enumerable: false, configurable: false }
		mut i := 0
		for r in primitive.s.runes() {
			if int(r) > 65535 {
				cell.fields[i.str()] = text(wtf8_scalar(0xd800 + ((int(r) - 65536) >> 10)))
				mut extra2 := cell.ensure_meta()
				extra2.descriptors[i.str()] = PropertyFlags{ writable: false, configurable: false }
				i++
				cell.fields[i.str()] = text(wtf8_scalar(0xdc00 + ((int(r) - 65536) & 1023)))
			} else {
				cell.fields[i.str()] = text(r.str())
			}
			mut extra3 := cell.ensure_meta()
			extra3.descriptors[i.str()] = PropertyFlags{ writable: false, configurable: false }
			i++
		}
	}
	return Value{ kind: .object, obj: cell }
}

fn async_generator_prototype() Value {
	mut cell := &Cell{ non_extensible: true, sealed: true, frozen: true }
	for method in ['next', 'return', 'throw'] {
		cell.fields[method] = native_fn('#asyncGen:' + method)
		mut extra4 := cell.ensure_meta()
		extra4.descriptors[method] = PropertyFlags{ enumerable: false }
	}
	mut extra5 := cell.ensure_meta()
	extra5.symbol_slots[u64(well_known_symbol('toStringTag').n)] = text('AsyncGenerator')
	return Value{ kind: .object, obj: cell }
}

fn function_prototype() Value {
	mut cell := &Cell{ non_extensible: true, sealed: true, frozen: true }
	for key in ['caller', 'arguments'] {
		cell.fields[key] = Value{}
		mut extra6 := cell.ensure_meta()
		extra6.descriptors[key] = PropertyFlags{ enumerable: false, accessor: true, getter: native_fn('#throwTypeError'), setter: native_fn('#throwTypeError') }
	}
	mut extra7 := cell.ensure_meta()
	extra7.symbol_slots[u64(well_known_symbol('hasInstance').n)] = native_fn('#hasInstance')
	return Value{ kind: .native, label: '#FunctionPrototype', obj: cell }
}

fn builtin_prototype(label string, methods []string, prefix string) Value {
	mut cell := &Cell{ non_extensible: true, sealed: true, frozen: true }
	cell.fields['constructor'] = native_fn(label)
	mut extra8 := cell.ensure_meta()
	extra8.descriptors['constructor'] = PropertyFlags{ enumerable: false }
	for method in methods {
		cell.fields[method] = native_fn(prefix + method)
		mut extra9 := cell.ensure_meta()
		extra9.descriptors[method] = PropertyFlags{ enumerable: false }
	}
	if label == 'RegExp' {
		cell.fields['source'] = text('(?:)')
		mut extra10 := cell.ensure_meta()
		extra10.descriptors['source'] = PropertyFlags{ enumerable: false }
	}
	if label.starts_with('collection:') {
		key := if label == 'collection:Map' { 'entries' } else { 'values' }
		mut extra11 := cell.ensure_meta()
		extra11.symbol_slots[u64(well_known_symbol('iterator').n)] = native_fn('coll:' + key)
		if label == 'collection:Set' { cell.fields['keys'] = native_fn('coll:values') }
	}
	return Value{ kind: .object, obj: cell }
}
