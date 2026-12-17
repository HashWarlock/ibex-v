module ibex

fn array_buffer_prototype() Value {
	mut cell := &Cell{ frozen: true, sealed: true, non_extensible: true }
	cell.fields['byteLength'] = Value{}
	mut extra1 := cell.ensure_meta()
	extra1.descriptors['byteLength'] = PropertyFlags{ accessor: true, enumerable: false, getter: native_fn('view:getByteLength') }
	return Value{ kind: .object, obj: cell }
}

fn (mut vm Machine) array_buffer_length(receiver Value) !Value {
	if !receiver.is_typed() || receiver.obj.typed.name != 'ArrayBuffer' {
		return error('TypeError: expected an ArrayBuffer')
	}
	return num(receiver.obj.typed.live_length())
}

fn (mut vm Machine) buffer_change(receiver Value, method string, arg Value) !Value {
	mut t := receiver.obj.typed
	if t.name != 'ArrayBuffer' || t.detached { return error('TypeError: invalid ArrayBuffer') }
	if method == 'resize' {
		if t.max_bytes < 0 { return error('TypeError: buffer is not resizable') }
		size := vm.typed_index(arg, t.max_bytes)!
		if t.detached { return error('TypeError: detached ArrayBuffer') }
		if size == t.bytes.len { return Value{} }
		vm.charge(size)!
		mut bytes := []u8{len: size}
		copy(mut bytes, t.bytes)
		t.bytes = bytes
		return Value{}
	}
	size := if arg.kind == .undefined {
		t.bytes.len
	} else {
		vm.typed_index(arg, typed_byte_limit)!
	}
	if t.detached { return error('TypeError: detached ArrayBuffer') }
	dst := vm.make_buffer(size, if method == 'transfer' { t.max_bytes } else { -1 })!
	mut buffer := dst.obj.typed
	copy(mut buffer.bytes, t.bytes)
	t.bytes = []u8{}
	t.detached = true
	return dst
}
