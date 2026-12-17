module ibex

// The operand stack usually consists of aliases to local variables and
// literals. Resolve these once, before dispatch. A stack position that owns
// an intermediate keeps its own number so no two live results overlap.
struct NumericRegisters {
mut:
	stack    [numeric_limit]int
	output   int
	steps    []MathStep
	literals []f64
}

// Preserve earlier operands of expressions such as x + (x = x + 1), and
// the previous expression result if the loop update overwrites its source.
fn (mut regs NumericRegisters) preserve(id int, top int) {
	for i in num_slots .. top {
		if regs.stack[i] == id {
			regs.steps << MathStep{ op: .move, dst: i, a: id }
			regs.stack[i] = i
		}
	}
	if regs.output == id {
		regs.steps << MathStep{ op: .move, dst: numeric_result, a: id }
		regs.output = numeric_result
	}
}

// A store leaves the same value on the stack. If the preceding arithmetic
// operation produced that value, have it write the destination directly.
fn (mut regs NumericRegisters) assign(dst int, slot int) {
	src := regs.stack[slot]
	if src == dst { return }
	if dst != numeric_result { regs.preserve(dst, slot) }
	last := regs.steps.len - 1
	if src == slot && last >= 0 && regs.steps[last].dst == slot {
		regs.steps[last] = MathStep{ ...regs.steps[last], dst: dst }
	} else {
		regs.steps << MathStep{ op: .move, dst: dst, a: src }
	}
	regs.stack[slot] = dst
}

// For a positive integral literal denominator only the dividend needs to
// be checked at runtime. All other cases use the regular Number remainder.
@[inline]
fn literal_remainder(a f64, b f64) f64 {
	if a > 0 && a <= 4294967295.0 {
		x := u32(a)
		if f64(x) == a { return f64(x % u32(b)) }
	}
	return number_remainder(a, b)
}
