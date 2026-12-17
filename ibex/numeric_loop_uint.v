module ibex

import math

// Restrict the counted integer path to exact, nonnegative JS Numbers.
// Negative zero is observable in a later divide even when a loop is short.
@[inline]
fn unsigned_operand(value f64) bool {
	return value >= 0 && value <= 4294967295.0 && !math.signbit(value)
		&& f64(u32(value)) == value
}

// Prove that all operations of a counted loop fit u32. The final write of
// each carried local either bounds it by a positive literal modulus or gets
// the full u32 range. At the next loop head those bounds hold by induction.
// A failed proof simply retains the ordinary floating-point trace.
fn unsigned_iterations(loop &NumericLoop, mut r [numeric_regs]f64, limit int, budget u64) ?u64 {
	if budget < 16 || loop.compare != '<' || loop.steps.len < 2
		|| (loop.limit > 0 && loop.writes & (u32(1) << loop.limit) != 0) {
		return none
	}
	last := loop.steps.last()
	if last.op != .inc || last.dst != loop.counter || last.literal != 1 { return none }
	if !unsigned_operand(r[limit]) || !unsigned_operand(r[loop.counter]) { return none }
	start := u32(r[loop.counter])
	stop := u32(r[limit])
	if stop <= start { return 0 }
	count := u32(if budget < u64(stop - start) { budget } else { u64(stop - start) })
	body := loop.steps[..loop.steps.len - 1]
	mut v := [numeric_regs]u32{}
	for i in 1 .. num_slots {
		if !unsigned_operand(r[i]) { return none }
		v[i] = u32(r[i])
	}
	for i, k in loop.literals {
		if !unsigned_operand(k) { return none }
		v[numeric_literals + i] = u32(k)
	}
	mut upper := v
	upper[loop.counter] = start + count - 1
	for op in body {
		if op.dst == loop.counter { return none }
		if op.dst >= num_slots { continue }
		upper[op.dst] = if op.op == .rem_lit && v[op.dst] < v[op.b] {
			v[op.b] - 1
		} else {
			max_u32
		}
	}
	for op in body {
		a, b := u64(upper[op.a]), u64(upper[op.b])
		high := match op.op {
			.move { a }
			.add { a + b }
			.mul { a * b }
			.rem_lit { b - 1 }
			else { return none }
		}
		if high > max_u32 { return none }
		upper[op.dst] = u32(high)
	}
	// No partial side exits are needed here. The caller has already clamped
	// the count by both the original bytecode fuel and heap charge.
	end := start + count
	if !unsigned_body(body, mut v, loop.counter, start, end) { return none }
	v[loop.counter] = end
	for i in 1 .. num_slots { r[i] = f64(v[i]) }
	r[loop.output] = f64(v[loop.output])
	return u64(count)
}

// numeric_loop bounds every operand before publishing a private trace.
// The proof above checks the arithmetic independently of the register IDs.
@[direct_array_access]
fn unsigned_body(body []MathStep, mut v [numeric_regs]u32, counter int, start u32, end u32) bool {
	for i := start; i < end; i++ {
		v[counter] = i
		for op in body {
			v[op.dst] = match op.op {
				.move { v[op.a] }
				.add { v[op.a] + v[op.b] }
				.mul { v[op.a] * v[op.b] }
				.rem_lit { v[op.a] % v[op.b] }
				else { return false }
			}
		}
	}
	return true
}
