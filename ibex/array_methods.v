module ibex

import math

const array_length_limit = 1_000_001

fn (mut vm Machine) array_length(n f64) !int {
	if n < 0 || n > array_length_limit || math.is_nan(n) || math.trunc(n) != n {
		return error('RangeError: invalid or oversized array length')
	}
	return int(n)
}

fn (mut vm Machine) array_constructor(args []Value) !Value {
	if args.len != 1 || args[0].kind != .number {
		vm.charge(128 + 64 * args.len)!
		return array_value(args)
	}
	n := checked_length(args[0].n)!
	if n > array_length_limit {
		vm.charge(224)!
		return Value{
			kind: .array
			obj:  &Cell{
				fields: {
					'length': num(n)
				}
			}
		}
	}
	vm.charge(128 + 96 * n)!
	mut cell := &Cell{ items: []Value{len: n} }
	for i in 0 .. n { cell.mark_hole(i) }
	return Value{ kind: .array, obj: cell }
}

// Convert strings by code point. For array-likes, snapshot length but read
// each item just before invoking the mapper, as it may mutate the source.
fn (mut vm Machine) array_from(args []Value) !Value {
	input := args[0] or { Value{} }
	mapper := args[1] or { Value{} }
	if input.kind in [.null_value, .undefined] {
		return error('TypeError: expected an array-like value')
	}
	if mapper.kind !in [.undefined, .native, .function] {
		return error('TypeError: expected a mapping function')
	}
	if input.has_custom_iterator() {
		return vm.symbol_array_from(input, mapper, args[2] or { Value{} })
	}
	source := if input.is_collection() { vm.iterable(input, false)! } else { input }
	is_string := source.kind == .string_value
	raw := if is_string {
		f64(source.s.len_utf8())
	} else {
		math.trunc(vm.get_property(source, 'length')!.to_number())
	}
	n := if math.is_nan(raw) || raw <= 0 { 0 } else { vm.array_length(raw)! }
	vm.charge(128 + n * 64)!
	mut cell := &Cell{ items: []Value{cap: n} }
	mut pos := 0
	for i in 0 .. n {
		item := if is_string {
			start := pos
			pos = math.min(source.s.len, pos + utf8_char_len(source.s[pos]))
			text(source.s[start..pos])
		} else {
			vm.get_property(source, i.str())!
		}
		if mapper.kind == .undefined {
			cell.items << item
		} else {
			vm.step()!
			cell.items << vm.call_with_this(mapper, args[2] or { Value{} }, [item, num(i)])!
		}
	}
	return Value{ kind: .array, obj: cell }
}

fn (mut vm Machine) array_splice(mut cell Cell, args []Value, copy bool) !Value {
	length := cell.items.len
	start := slice_index(args[0] or { Value{} }, 0, length)
	count := if args.len == 0 {
		0
	} else if args.len == 1 {
		length - start
	} else {
		position(args[1], length - start, 0)
	}
	inserted := math.max(0, args.len - 2)
	new_len := length - count + inserted
	if new_len > array_length_limit {
		return error('RangeError: invalid or oversized array length')
	}
	vm.charge(128 + 64 * (new_len + if copy { 0 } else { count }))!
	mut result := &Cell{ items: []Value{cap: new_len} }
	result.items << cell.items[..start]
	if inserted > 0 { result.items << args[2..] }
	result.items << cell.items[start + count..]
	// toSpliced reads holes as undefined, while splice preserves them.
	if copy { return Value{ kind: .array, obj: result } }
	mut deleted := &Cell{ items: cell.items[start..start + count].clone() }
	if !isnil(cell.holes) {
		for i, _ in cell.holes.slots {
			if i < start {
				result.mark_hole(i)
			} else if i < start + count {
				deleted.mark_hole(i - start)
			} else {
				result.mark_hole(i + inserted - count)
			}
		}
	}
	cell.items = result.items.clone()
	cell.holes = result.holes
	return Value{ kind: .array, obj: deleted }
}

fn copy_within(mut cell Cell, args []Value) {
	length := cell.items.len
	to := slice_index(args[0] or { Value{} }, 0, length)
	from := slice_index(args[1] or { Value{} }, 0, length)
	end := slice_index(args[2] or { Value{} }, length, length)
	count := math.min(end - from, length - to)
	if count <= 0 || to == from { return }
	for i in 0 .. count {
		offset := if to > from { count - 1 - i } else { i }
		cell.items[to + offset] = cell.items[from + offset]
		if cell.is_hole(from + offset) {
			cell.mark_hole(to + offset)
		} else {
			cell.fill_hole(to + offset)
		}
	}
}

// Walk a bounded recursion depth, charging for traversed edges as well as
// output. Even an empty or self-referential array graph can otherwise explode.
fn (mut vm Machine) flatten_into(source Value, depth f64, level int, mut items []Value) ! {
	if level >= 128 { return error('RangeError: flatten nesting exceeds limit') }
	// Flatten skips holes, so a sparse source can walk just the stored
	// indexes (in numeric order) without allocating a dense intermediate.
	if 'length' in source.obj.fields {
		for key in vm.own_keys(source, false)! {
			if index_of_key(key) < 0 { continue }
			vm.step()!
			item := vm.get_property(source, key)!
			if depth > 0 && item.kind == .array && !isnil(item.obj) {
				vm.flatten_into(item, depth - 1, level + 1, mut items)!
			} else {
				vm.charge(64)!
				items << item
			}
		}
		return
	}
	for i, item in source.obj.items {
		if source.obj.is_hole(i) { continue }
		vm.step()!
		if depth > 0 && item.kind == .array && !isnil(item.obj) {
			vm.flatten_into(item, depth - 1, level + 1, mut items)!
		} else {
			vm.charge(64)!
			items << item
		}
	}
}

fn (mut vm Machine) array_copy(receiver Value, method string, args []Value) !Value {
	first := args[0] or { Value{} }
	length := receiver.obj.items.len
	vm.charge(128 + 64 * length)!
	result := array_value(receiver.obj.items)
	mut cell := result.obj
	match method {
		'array.toReversed' { cell.items.reverse_in_place() }
		'array.toSorted' { vm.sort_items(mut cell, first)! }
		'array.with' {
			i := relative_index(first, length)
			if i < 0 || i >= length { return error('RangeError: invalid array index') }
			cell.items[i] = args[1] or { Value{} }
		}
		else { return error('Unknown array copy method') }
	}
	return result
}

fn shift_holes(mut cell Cell, by int) {
	if isnil(cell.holes) { return }
	previous := cell.holes
	cell.holes = unsafe { nil }
	for i, _ in previous.slots {
		if i + by >= 0 { cell.mark_hole(i + by) }
	}
}
