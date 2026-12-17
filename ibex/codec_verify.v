module ibex

import encoding.utf8

// verify applies the same contract to compiler output and loaded bytecode.
pub fn verify(program Program) ! {
	vib_verified_size(program)!
}

fn vib_add_string(size int, s string) !int {
	if s.len > vib_max_string || size + 4 + s.len > vib_max_bytes {
		return error('VIB: string or program exceeds size limit')
	}
	if s.len != 0 && !utf8.validate_str(s) {
		return error('VIB: expected UTF-8 string')
	}
	return size + 4 + s.len
}

fn vib_verified_size(program Program) !int {
	size, _ := vib_validate(program, false)!
	return size
}

fn vib_validate(program Program, plan bool) !(int, []ExecutionPlan) {
	n := program.functions.len
	if n < 1 || n > vib_max_functions {
		return error('VIB: expected 1..${vib_max_functions} functions')
	}
	mut plans := []ExecutionPlan{cap: if plan { n } else { 0 }}
	mut size := vib_add_string(12, program.source)!
	mut remaining := vib_max_instructions
	for index, f in program.functions {
		if f.params.len > vib_max_params || (index == 0 && f.params.len != 0) {
			return error('VIB: invalid parameter count in function ${index}')
		}
		if f.code.len < 1 || f.code.len > remaining || f.code.last().op != .ret {
			return error('VIB: function ${index} exceeds instruction limit or lacks a final ret')
		}
		remaining -= f.code.len
		size = vib_add_string(size + 8, f.name)!
		mut names := map[string]bool{}
		for i, param in f.params {
			size = vib_add_string(size, param)!
			// Avoid constructing a hash table for the usual short argument
			// lists. Keep hashing for larger and potentially untrusted ones.
			duplicate := if f.params.len <= local_limit {
				param in f.params[..i]
			} else {
				param in names
			}
			if param == '' || duplicate {
				return error('VIB: empty or duplicate parameter in function ${index}')
			}
			if f.params.len > local_limit { names[param] = true }
		}
		for pc, ins in f.code {
			if ins.op == .yield_value && (index == 0 || !(f.name.starts_with('<gen>:') || f.name.starts_with('<async>:') || f.name.starts_with('<async-gen>:'))) {
				return error('VIB: yield outside resumable function')
			}
			size = vib_add_string(size + 9, ins.s)!
			vib_operands(ins, f.code.len, n) or {
				return error('VIB: function ${index} instruction ${pc}: ${err}')
			}
		}
		states := vib_flow(f.code, index == 0) or { return error('VIB: function ${index}: ${err}') }
		if plan {
			plans << prepare_function(f, states, index == 0 && !block_captures(f, states, program.functions))
		}
	}
	return size, plans
}

// Numeric operands use unsigned source spelling. Signs outside exponents
// are separate unary instructions.
fn vib_decimal(s string) bool {
	mut i := 0
	for i < s.len && s[i].is_digit() {
		i++
	}
	mut digits := i
	if i < s.len && s[i] == `.` {
		i++
		for i < s.len && s[i].is_digit() {
			i++
			digits++
		}
	}
	if digits == 0 {
		return false
	}
	if i < s.len && s[i] in [`e`, `E`] {
		i++
		if i < s.len && s[i] in [`+`, `-`] {
			i++
		}
		if i == s.len {
			return false
		}
		for i < s.len && s[i].is_digit() {
			i++
		}
	}
	return i == s.len
}

fn vib_operands(ins Instruction, count int, functions int) ! {
	Op.from(int(ins.op)) or { return error('invalid opcode') }
	if ins.line < 1 || ins.line > max_i32 || ins.a < 0 {
		return error('invalid source line or negative operand')
	}
	match ins.op {
		.jump, .jump_false, .jump_true, .try_begin, .try_finally {
			if ins.a >= count {
				return error('jump out of bounds')
			}
		}
		.closure {
			if ins.a == 0 || ins.a >= functions {
				return error('invalid closure target')
			}
		}
		.call, .call_method, .array_new, .object_new {
			if ins.a > vib_max_slots || (ins.op == .object_new && ins.a > vib_max_slots / 2)
				|| (ins.op == .call && ins.a == vib_max_slots) || (ins.op == .call_method && ins.a > vib_max_slots - 2) {
				return error('too many stack operands')
			}
		}
		else {
			if ins.a != 0 {
				return error('unused integer operand')
			}
		}
	}
	match ins.op {
		.number {
			if !vib_decimal(ins.s) {
				return error('invalid numeric literal')
			}
		}
		.text {}
		.lookup, .store, .bind, .constant {
			if ins.s.len == 0 {
				return error('missing name')
			}
		}
		.unary {
			if ins.s !in ['!', '-', '+', 'typeof', '~', '#numeric', '#inc', '#dec'] {
				return error('invalid unary operator')
			}
		}
		.binary {
			if ins.s !in ['+', '-', '*', '/', '%', '**', '==', '===', '!=', '!==', '<', '>', '<=',
				'>=', '|', '^', '&', '<<', '>>', '>>>', '&&', '||', '??', 'in', 'instanceof'] {
				return error('invalid binary operator')
			}
		}
		else {
			if ins.s != '' {
				return error('unused string operand')
			}
		}
	}
}

// Return the minimum required inputs and number of outputs for one opcode.
fn vib_effect(ins Instruction) (int, int) {
	match ins.op {
		.number, .text, .yes, .no, .nil_value, .undefined, .lookup, .closure { return 0, 1 }
		.store, .unary, .yield_value { return 1, 1 }
		.bind, .constant, .drop, .result, .jump_false, .jump_true, .ret, .raise { return 1, 0 }
		.enter, .leave, .jump, .try_begin, .try_finally, .try_end { return 0, 0 }
		.dup { return 1, 2 }
		.dup2 { return 2, 4 }
		.swap, .get_method { return 2, 2 }
		.get, .binary { return 2, 1 }
		.set { return 3, 1 }
		.array_new { return ins.a, 1 }
		.object_new { return ins.a * 2, 1 }
		.call { return ins.a + 1, 1 }
		.call_method { return ins.a + 2, 1 }
	}
}

struct VibState {
	stack   int
	scopes  int
	handler int
}

// Each reachable PC enters the worklist once. A path back to it must
// have the same stack height and lexical depth, including on loop edges.
fn vib_flow(code []Instruction, is_main bool) ![]VibState {
	mut states := []VibState{len: code.len, init: VibState{ stack: -1 }}
	states[0] = VibState{}
	mut queue := []int{cap: code.len}
	queue << 0
	for cursor := 0; cursor < queue.len; cursor++ {
		pc := queue[cursor]
		ins := code[pc]
		before := states[pc]
		take, give := vib_effect(ins)
		if before.stack < take {
			return error('stack underflow at instruction ${pc}')
		}
		height := before.stack - take + give
		if height > vib_max_slots {
			return error('stack limit exceeded at instruction ${pc}')
		}
		if ins.op in [.ret, .raise] {
			if is_main && ins.op == .ret && before.scopes != 0 {
				return error('entry point returns with open scopes at instruction ${pc}')
			}
			if height != 0 {
				return error('extra values at instruction ${pc}')
			}
			continue
		}
		depth := before.scopes + if ins.op == .enter {
			1
		} else if ins.op == .leave {
			-1
		} else {
			0
		}
		if depth < 0 || depth > vib_max_scopes {
			return error('invalid lexical depth at instruction ${pc}')
		}
		mut handler := before.handler
		if ins.op in [.try_begin, .try_finally] {
			if before.stack != 0 {
				return error('try must start with empty stack at instruction ${pc}')
			}
			handler = pc + 1
		} else if ins.op == .try_end {
			if handler == 0 { return error('unbalanced exception handler at instruction ${pc}') }
			handler = states[handler - 1].handler
		}
		if handler > 0 && depth < states[handler - 1].scopes {
			return error('scope leaves active handler at instruction ${pc}')
		}
		// A final ret is required, so non-terminators always have a valid fallthrough.
		mut targets := [pc + 1, ins.a]!
		if ins.op == .jump {
			targets[0] = ins.a
		}
		n := if ins.op in [.jump_true, .jump_false, .try_begin, .try_finally] { 2 } else { 1 }
		for i in 0 .. n {
			next := targets[i]
			after := if ins.op in [.try_begin, .try_finally] && i == 1 {
				VibState{ stack: 1, scopes: before.scopes, handler: before.handler }
			} else {
				VibState{ stack: height, scopes: depth, handler: handler }
			}
			if states[next].stack == -1 {
				states[next] = after
				queue << next
			} else if states[next] != after {
				return error('inconsistent stack or lexical depth at instruction ${next}')
			}
		}
	}
	return states
}
