module ibex

import math

fn (mut vm Machine) typed_less(name string, a u64, b u64, compare Value) !bool {
	if compare.kind != .undefined {
		result := vm.apply(compare, [typed_value(a, name), typed_value(b, name)])!
		value := vm.big_primitive(result)!
		if value.kind in [.bigint, .symbol] {
			return error('TypeError: comparator must return a Number')
		}
		return value.to_number() < 0
	}
	if name == 'BigInt64Array' { return i64(a) < i64(b) }
	if name == 'BigUint64Array' { return a < b }
	x, y := typed_value(a, name).n, typed_value(b, name).n
	if math.is_nan(y) { return !math.is_nan(x) }
	if x == 0 && y == 0 { return math.signbit(x) && !math.signbit(y) }
	return x < y
}

// A comparator may mutate the view or transfer its buffer. Snapshot the raw
// elements before calling guest code and defer all writes until sorting succeeds.
fn (mut vm Machine) typed_sort(receiver Value, compare Value, fresh bool) !Value {
	if compare.kind !in [.undefined, .native, .function] {
		return error('TypeError: expected a comparator')
	}
	t := receiver.obj.typed
	n := t.live_length()
	target := if fresh { vm.typed_construct(t.name, [num(n)])! } else { receiver }
	if n > max_int / 16 { return error('RangeError: typed array too large to sort') }
	vm.charge(n * 16)!
	mut a := []u64{len: n}
	mut b := []u64{len: n}
	for i in 0 .. n {
		vm.step()!
		a[i] = typed_raw(t.buffer.obj.typed.bytes, t.offset + i * t.width, t.width, true)
	}
	for width := 1; width < n; width *= 2 {
		for base := 0; base < n; base += 2 * width {
			mid := math.min(base + width, n)
			end := math.min(mid + width, n)
			mut i, mut j := base, mid
			for k in base .. end {
				vm.step()!
				if i == mid || (j < end && vm.typed_less(t.name, a[j], a[i], compare)!) {
					b[k] = a[j]
					j++
				} else {
					b[k] = a[i]
					i++
				}
			}
		}
		copy(mut a, b)
	}
	for i, bits in a {
		target.obj.typed.put(i, bits)
	}
	return target
}
