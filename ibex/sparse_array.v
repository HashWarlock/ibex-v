module ibex

import math

// Dense elements live in items. A write far beyond the end stores only
// the extra indexed properties plus the array's logical length in fields.
fn array_length_of(cell &Cell) int {
	if length := cell.fields['length'] { return int(length.n) }
	return cell.items.len
}

fn checked_length(n f64) !int {
	if n < 0 || n > 4294967295.0 || math.is_nan(n) || n != math.trunc(n) {
		return error('RangeError: invalid array length')
	}
	return int(n)
}

fn (mut vm Machine) sparse_resize(v Value, length int) ! {
	mut cell := v.obj
	if length < array_length_of(cell) {
		for key in cell.fields.keys() {
			if index_of_key(key) >= length {
				if cell.sealed || !property_flags(v, key).configurable {
					return error('TypeError: read-only array element')
				}
				cell.fields.delete(key)
				mut extra1 := cell.ensure_meta()
				extra1.descriptors.delete(key)
			}
		}
	}
	if length > cell.items.len {
		if 'length' !in cell.fields { vm.charge(96)! }
		cell.fields['length'] = num(length)
	} else {
		cell.fields.delete('length')
	}
}

// Callers needing a dense snapshot debit the entire conversion first. A
// sparse 4-billion-slot array must never allocate gigabytes on iteration.
fn (mut vm Machine) materialize_array(v Value) ! {
	if v.kind != .array || isnil(v.obj) || 'length' !in v.obj.fields { return }
	mut cell := v.obj
	n := array_length_of(cell)
	if n > array_length_limit { return error('RangeError: array exceeds iteration limit') }
	vm.charge(96 * (n - cell.items.len))!
	for cell.items.len < n {
		i := cell.items.len
		key := i.str()
		if value := cell.fields[key] {
			cell.items << value
			cell.fields.delete(key)
		} else {
			cell.mark_hole(i)
			cell.items << Value{}
		}
	}
	cell.fields.delete('length')
}
