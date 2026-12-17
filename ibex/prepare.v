module ibex

// Record verified input heights and pre-parse numbers once per VM. The
// private instruction copy also isolates a session from later Program edits.
struct ExecutionPlan {
	name         string
	params       []string
	operands     []Operand
	peak         int
	local        bool
	context      bool
	handles      bool
	derived      bool
	read_only    bool
	root_globals bool
	math_op      LeafMath
}

struct Operand {
	ins     Instruction
	top     int
	number  f64
	name_id int
	fast    Shortcut
	method  string
mut:
	loop      &NumericLoop = unsafe { nil }
	reduction &Reduction   = unsafe { nil }
}

enum Shortcut {
	none
	postfix
	update
	rebind
	local_literal
	binary_literal
	member
}

const local_limit = 16

// Shortcuts never replace instructions. A jump into the middle of a
// recognized sequence therefore still executes the original bytecode.
fn shortcut(code []Instruction, pc int) Shortcut {
	ins := code[pc]
	if pc + 1 >= code.len { return .none }
	next := code[pc + 1]
	if ins.op == .number && next.op == .binary && next.s !in ['in', 'instanceof'] {
		return .binary_literal
	}
	if ins.op != .lookup || pc + 2 >= code.len { return .none }
	if next.op == .number && code[pc + 2].op == .binary && code[pc + 2].s !in ['in', 'instanceof'] {
		return .local_literal
	}
	if next.op == .text && code[pc + 2].op == .get { return .member }
	// A for-loop creates a new lexical binding on each iteration.
	if pc + 3 < code.len && next.op == .leave && code[pc + 2].op == .enter
		&& code[pc + 3].op == .bind && code[pc + 3].s == ins.s {
		return .rebind
	}
	// The result of this numeric increment/decrement is discarded.
	if pc + 6 < code.len && next.op == .unary && next.s == '#numeric'
		&& code[pc + 2].op == .dup && code[pc + 3].op == .unary && code[pc + 3].s in [
		'#inc',
		'#dec',
	]
		&& code[pc + 4].op == .store && code[pc + 4].s == ins.s && code[pc + 5].op == .drop && code[pc + 6].op == .drop {
		return .update
	}
	if pc + 7 < code.len && next.op == .unary && next.s == '+'
		&& code[pc + 2].op == .dup && code[pc + 3].op == .number
		&& code[pc + 4].op == .binary && code[pc + 4].s in ['+', '-']
		&& code[pc + 5].op == .store && code[pc + 5].s == ins.s
		&& code[pc + 6].op == .drop && code[pc + 7].op == .drop {
		return .postfix
	}
	return .none
}

// Slot zero means this binding must be resolved in an enclosing scope.
// Local functions have at most 16 parameters and declarations combined,
// so one small list serves for both name resolution and loop metadata.
@[inline]
fn prepared_name_id(names []string, key string) int {
	for i := 1; i < names.len; i++ {
		if names[i] == key { return i }
	}
	return 0
}

// Verified literals have no leading sign. All 15-digit decimal integers
// fit exactly in a double. Retain the general parser for other spellings.
@[inline]
fn prepared_number(s string) f64 {
	if s.len <= 15 {
		mut n := u64(0)
		for b in s {
			if !b.is_digit() { return s.f64() }
			n = n * 10 + u64(b - `0`)
		}
		return f64(n)
	}
	return s.f64()
}

fn prepare_function(f Function, states []VibState, block_slots bool) ExecutionPlan {
	mut count := f.params.len
	mut captures := false
	mut handles := false
	mut needs_context := false
	mut derived := false
	for ins in f.code {
		if ins.op in [.bind, .constant] { count++ }
		if ins.op == .closure { captures = true }
		if ins.op == .bind && ins.s == '#ready' {
			derived = true
			needs_context = true
		}
		if ins.op in [.try_begin, .try_finally, .yield_value] { handles = true }
		if ins.op == .lookup && ins.s in ['#args', '#this', '#arguments', '#newTarget'] {
			needs_context = true
		}
	}
	local := !f.name.starts_with('<async-gen>:') && !f.name.starts_with('<gen>:') && !f.name.starts_with('<async>:') && !handles && (!captures || block_slots) && !needs_context && count <= local_limit
	mut ids := []string{}
	if local {
		ids = []string{cap: count + 1}
		ids << ''
		ids << f.params
		for ins in f.code {
			if ins.op in [.bind, .constant] && prepared_name_id(ids, ins.s) == 0 {
				ids << ins.s
			}
		}
	}
	mut operands := []Operand{len: f.code.len}
	mut peak := 0
	for pc, ins in f.code {
		height := states[pc].stack
		if height > peak { peak = height }
		operands[pc] = Operand{
			ins:     ins
			top:     height
			number:  if ins.op == .number { prepared_number(ins.s) } else { 0.0 }
			name_id: if local && ins.op in [.bind, .constant, .lookup, .store] {
				prepared_name_id(ids, ins.s)
			} else {
				0
			}
			method:  if ins.op == .lookup && ins.s == 'Math' && !handles {
				direct_math_method(f.code, states, pc)
			} else {
				''
			}
			fast:    shortcut(f.code, pc)
		}
	}
	if local {
		root_names := if captures && block_slots { ids } else { []string{} }
		for pc in 0 .. operands.len {
			// Both loop recognizers require an empty stack, a lookup and
			// a jump_false at the end of the four-instruction condition.
			if operands[pc].top != 0 || operands[pc].ins.op != .lookup
				|| pc + 4 >= operands.len || operands[pc + 3].ins.op != .jump_false {
				continue
			}
			if lp := numeric_loop(operands, pc, root_names) {
				operands[pc].loop = lp
			} else if reduction := reduction_plan(operands, pc) {
				operands[pc].reduction = reduction
			}
		}
	}
	return ExecutionPlan{
		name:         f.name
		params:       f.params.clone()
		operands:     operands
		peak:         peak
		local:        local
		root_globals: captures && block_slots
		math_op:      if local {
			leaf_math(f)
		} else {
			LeafMath{}
		}
		read_only:    local && read_only_leaf(f)
		derived:      derived
		context:      needs_context || captures
		handles:      handles
	}
}

// Functions creating closures retain heap scopes. Leaf functions can still
// access captured bindings in their parent. Slots and names are one-based,
// with zero indicating that lookup must continue in the enclosing scope.
struct LocalBinding {
	name     string
	name_id  int
	previous int
	depth    int
	constant bool
mut:
	value Value
}

const num_slots = local_limit + 1

struct Locals {
mut:
	items [num_slots]LocalBinding
	heads [num_slots]int
	len   int
	depth int
}

@[inline]
fn (mut l Locals) bind(id int, name string, constant bool, value Value) {
	l.len++
	l.items[l.len] = LocalBinding{
		name:     name
		name_id:  id
		previous: l.heads[id]
		depth:    l.depth
		constant: constant
		value:    value
	}
	l.heads[id] = l.len
}

@[inline]
fn (mut l Locals) leave() {
	for l.len > 0 && l.items[l.len].depth == l.depth {
		l.heads[l.items[l.len].name_id] = l.items[l.len].previous
		l.len--
	}
	l.depth--
}

// A known Math method ignores its receiver. On a yet-unobserved namespace,
// avoid creating the whole object when the pair is consumed only by a direct
// call. Stop at branches or any instruction that might access either slot.
fn direct_math_method(code []Instruction, states []VibState, pc int) string {
	if pc + 3 >= code.len || code[pc + 1].op != .text || code[pc + 2].op != .get_method
		|| code[pc + 1].s !in math_methods {
		return ''
	}
	base := states[pc].stack
	for i := pc + 3; i < code.len && i < pc + 32; i++ {
		ins := code[i]
		if ins.op == .call_method && states[i].stack == base + 2 + ins.a {
			return 'Math.' + code[pc + 1].s
		}
		if ins.op !in [.number, .lookup, .text, .binary, .unary, .get, .yes, .no, .nil_value,
			.undefined] {
			return ''
		}
		take, _ := vib_effect(ins)
		if states[i].stack - take < base + 2 { return '' }
	}
	return ''
}
