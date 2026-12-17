module ibex

import time

pub struct Outcome {
pub:
	report Report
	value  Value
}

struct Frame {
	name string
mut:
	line int
}

struct Machine {
	source string
	plans  []ExecutionPlan
	config Config
	host   Host
	root   &Scope
mut:
	json_cache        JsonCache
	scratch           &FrameScratch = unsafe { nil }
	leaf              LeafResult
	can_reuse         bool
	timed_session     bool
	effects           u64
	pending_target    Value
	handlers          []Handler
	jobs              []Job
	rejections        []Value
	thrown            Value
	has_thrown        bool
	next_key          u64
	symbol_registry   map[string]Value
	proxy_depth       int
	current_generator &Generator = unsafe { nil }
	started           u64
	spent             u64
	remaining         i64
	state             u64
	exit_code         int = 1
	native_depth      int
	frames            []Frame
	logs              []string
	log_levels        []string
}

// execute starts a fresh realm, with no host functions or shared data.
pub fn execute(program Program, config Config) Report {
	return execute_with_host(program, config, Host{}).report
}

// execute_with_host makes only the supplied application bindings visible.
// The host retains ownership of the V references in globals.
pub fn execute_with_host(program Program, config Config, host Host) Outcome {
	mut vm := new_machine(program, config, host) or {
		return Outcome{ report: Report{ exit_code: 2, error: err.msg() } }
	}
	return vm.run(true, config.call, [])
}

fn new_machine(program Program, config Config, host Host) !Machine {
	_, plans := vib_validate(program, true)!
	if config.max_heap_mb < 1 || config.max_heap_mb > 2047 || config.timeout_ms < 0 {
		return error('Invalid runtime limits')
	}
	mut root := &Scope{ values: builtins() }
	root.values['#this'] = Value{}
	root.values['#iterator'] = native_fn('Symbol.iteratorOpen')
	root.values['#next'] = native_fn('Symbol.iteratorNext')
	root.values['#close'] = native_fn('Symbol.iteratorClose')
	for name in error_types { root.values[name] = native_fn(name) }
	for name, value in host.globals {
		root.values[name] = value
	}
	for name, _ in host.functions {
		root.values[name] = Value{ kind: .native, label: 'host:' + name }
	}
	for name, _ in root.values {
		root.constants[name] = true
	}
	return Machine{
		source:    program.source
		plans:     plans
		config:    config
		host:      host
		root:      root
		can_reuse: !config.disable_memo && config.timeout_ms == 0 && host.globals.len == 0 && host.functions.len == 0
		remaining: i64(config.max_heap_mb) * 1024 * 1024
		state:     config.seed
	}
}

fn (mut vm Machine) run(initialize bool, name string, args []Value) Outcome {
	vm.logs = []
	vm.log_levels = []
	vm.frames.clear()
	vm.handlers.clear()
	vm.has_thrown = false
	vm.thrown = Value{}
	vm.spent = 0
	vm.exit_code = 1
	if vm.config.timeout_ms > 0 { vm.started = time.sys_mono_now() }
	value := vm.invoke(initialize, name, args) or {
		mut trace := []string{}
		for i := vm.frames.len - 1; i >= 0; i-- {
			f := vm.frames[i]
			trace << '${f.name} (${vm.source}:${f.line})'
		}
		return Outcome{
			report: Report{
				exit_code:  vm.exit_code
				logs:       vm.logs
				log_levels: vm.log_levels
				error:      err.msg()
				trace:      trace
				fuel_spent: vm.spent
			}
		}
	}
	return Outcome{
		value:  value
		report: Report{ ok: true, logs: vm.logs, log_levels: vm.log_levels, result: report_text(value), fuel_spent: vm.spent }
	}
}

fn (mut vm Machine) invoke_sync(initialize bool, name string, args []Value) !Value {
	mut root := vm.root
	if initialize {
		result := vm.interpret(0, mut root, [], Value{})!
		if name == '' { return result }
	}
	target := root.values[name] or { return error('Unknown function: ' + name) }
	return vm.apply(target, args)
}

// Charge logical guest allocations, including all output. This is a cumulative
// per-run budget. It is deliberately independent of the host GC's timing.
@[inline]
fn (mut vm Machine) charge(bytes int) ! {
	if bytes < 0 || vm.remaining < bytes {
		vm.exit_code = 5
		return error('Guest allocation budget exceeded')
	}
	vm.remaining -= bytes
}

@[inline]
fn (mut vm Machine) step() ! {
	if vm.spent >= vm.config.fuel {
		vm.exit_code = 3
		return error('Fuel exhausted')
	}
	if vm.config.timeout_ms > 0 && (time.sys_mono_now() - vm.started) / 1_000_000 >= u64(vm.config.timeout_ms) {
		vm.exit_code = 4
		return error('Execution timed out')
	}
	vm.spent++
}

fn resolve(mut from Scope, name string) !&Scope {
	mut cursor := &from
	for !isnil(cursor) {
		if name in cursor.values {
			return cursor
		}
		cursor = cursor.parent
	}
	return error('ReferenceError: ${name} is not defined')
}

fn (mut vm Machine) apply(callee Value, args []Value) !Value {
	return vm.call_with_this(callee, Value{}, args)
}

fn (mut vm Machine) call_with_this(callee Value, receiver Value, args []Value) !Value {
	if callee.is_proxy() {
		vm.forget_leaf()
		return vm.proxy_apply(callee, receiver, args)
	}
	if callee.kind == .native {
		vm.forget_leaf()
		// Array callbacks can themselves be native. Bound these even when
		// no additional bytecode frame is pushed.
		if vm.native_depth >= 32 { return error('Maximum native call depth exceeded') }
		vm.native_depth++
		defer { vm.native_depth-- }
		if callee.label.starts_with('#asyncGen:') {
			return vm.async_generator_call(callee.label[10..], receiver, args)
		}
		if callee.label.starts_with('#generator:') {
			return vm.generator_call(callee.label[11..], receiver, args)
		}
		if callee.label in error_types {
			return vm.error_constructor(callee.label, args)
		}
		if callee.label == '#errorText' && !isnil(callee.obj) {
			n := callee.obj.fields['name'] or { text('Error') }
			msg := callee.obj.fields['message'] or { text('') }
			return text(if msg.str() == '' { n.str() } else { n.str() + ': ' + msg.str() })
		}
		if callee.label == '#captureStackTrace' {
			o := args[0] or { return error('TypeError: expected object') }
			desc := o.field('name').str() + ': ' + o.field('message').str()
			trace := vm.error_stack(desc)
			vm.charge(trace.len)!
			vm.set_property(o, 'stack', text(trace))!
			return Value{}
		}
		if callee.label.starts_with('#function:') { return vm.invoke_function_method(callee, args) }
		return vm.builtin_receiver(callee, receiver, args)
	}
	if callee.kind != .function || isnil(callee.obj) {
		return error('TypeError: value is not callable')
	}
	if vm.frames.len >= 128 {
		return error('Maximum call depth exceeded')
	}
	idx := callee.obj.function
	if voidptr(callee.obj.realm) != voidptr(vm.root) || idx < 1 || idx >= vm.plans.len {
		return error('Invalid function reference')
	}
	vm.effects++
	if !isnil(vm.leaf.callee) && voidptr(callee.obj) == voidptr(vm.leaf.callee)
		&& args.len == 0 && receiver.kind == .undefined && vm.native_depth == 0
		&& vm.leaf.bytes <= vm.remaining && vm.leaf.fuel <= vm.config.fuel - vm.spent
		&& (vm.config.timeout_ms == 0 || vm.frames.len == 0) {
		// Timed sessions still enter run(), start the clock and check it
		// before committing this single guarded operation.
		if vm.config.timeout_ms > 0 {
			vm.step()!
			vm.spent += vm.leaf.fuel - 1
		} else {
			vm.spent += vm.leaf.fuel
		}
		vm.remaining -= vm.leaf.bytes
		return vm.leaf.value
	}
	func := vm.plans[idx]
	save := func.read_only && (vm.can_reuse || (vm.timed_session && !vm.root.escaped
		&& vm.frames.len == 0)) && receiver.kind == .undefined && args.len == 0
		&& vm.native_depth == 0 && voidptr(callee.obj.scope) == voidptr(vm.root)
	before, available, effects := vm.spent, vm.remaining, vm.effects
	vm.charge(192 + func.params.len * 96)!
	if func.math_op.cost != 0 && vm.config.timeout_ms == 0 && vm.pending_target.kind == .undefined
		&& func.math_op.cost <= vm.config.fuel - vm.spent {
		if a := func.math_op.left.read_number(args) {
			if b := func.math_op.right.read_number(args) {
				vm.spent += func.math_op.cost
				return numeric_op(func.math_op.op, a, b)
			}
		}
	}
	if func.name.starts_with('<async-gen>:') || func.name.starts_with('<gen>:') || func.name.starts_with('<async>:') {
		generator := vm.make_generator(callee, receiver, args)!
		if func.name.starts_with('<async>:') { return vm.start_async(generator) }
		return generator
	}
	mut parent := callee.obj.scope
	res := vm.interpret(idx, mut parent, args, receiver)!
	if save && effects == vm.effects && res.kind == .number {
		vm.leaf = LeafResult{ callee: callee.obj, value: res, fuel: vm.spent - before, bytes: available - vm.remaining }
	}
	if func.derived && res.kind == .native && res.label == '#missingSuper' {
		return error('ReferenceError: missing super()')
	}
	if func.derived && res.kind !in [.object, .function, .array, .native, .undefined] {
		return error('TypeError: invalid return value from derived constructor')
	}
	return res
}

struct FrameScratch {
mut:
	locals Locals
	probe  ReductionProbe
	busy   bool
}

fn (mut vm Machine) dispatch_frame(idx int, mut initial Scope, args []Value, this_arg Value, restart Handler, reason Value) !Value {
	// Reuse one frame's nonescaping local slots across turns. Nested
	// invocations (including calls through copied handles) need private
	// slots while the shared scratch frame is in use.
	if isnil(vm.scratch) { vm.scratch = &FrameScratch{} }
	if vm.scratch.busy {
		mut scratch := FrameScratch{}
		return vm.dispatch_ops(idx, mut initial, args, this_arg, restart, reason, mut scratch.probe, mut scratch.locals)
	}
	mut scratch := vm.scratch
	scratch.busy = true
	defer {
		// Release references on both normal returns and guest exceptions.
		scratch.locals = Locals{}
		scratch.probe = ReductionProbe{}
		scratch.busy = false
	}
	return vm.dispatch_ops(idx, mut initial, args, this_arg, restart, reason, mut scratch.probe, mut scratch.locals)
}

fn (mut vm Machine) dispatch_ops(idx int, mut initial Scope, args []Value, this_arg Value, restart Handler, reason Value, mut probe ReductionProbe, mut locals Locals) !Value {
	incoming_ctor := vm.pending_target
	vm.pending_target = Value{}
	plan := vm.plans[idx]
	ops := plan.operands
	depth := vm.frames.len
	vm.frames << Frame{ name: plan.name }
	mut last_line := 0
	defer {
		// Keep the live frame's line in a local. Only exceptional exits
		// leave a frame behind for run() to turn into a stack trace.
		if vm.frames.len > depth { vm.frames[depth].line = last_line }
	}
	mut scope := &initial
	if !isnil(restart.scope) {
		scope = restart.scope
	} else if idx != 0 {
		if plan.local {
			for i, name in plan.params {
				locals.bind(i + 1, name, false, args[i] or { Value{} })
			}
		} else {
			scope = &Scope{ parent: &initial }
			if plan.context {
				vm.charge(128 + 64 * args.len)!
				argv := array_value(args)
				scope.values['#args'] = argv
				if plan.name !in ['<arrow>', '<async>:<arrow>'] {
					scope.values['#newTarget'] = incoming_ctor
					scope.values['#this'] = this_arg
					mut args_cell := argv.obj
					args_cell.is_arguments = true
					scope.values['#arguments'] = argv
				}
			}
			for i, name in plan.params {
				scope.values[name] = args[i] or { Value{} }
			}
		}
	}
	// Avoid reserving a large array in every recursive frame merely
	// because one cold branch contains a large array literal.
	mut stack := []Value{len: if plan.peak > 32 { 32 } else { plan.peak }}
	mut completion := restart.completion
	mut pc := restart.target
	if !isnil(restart.scope) {
		if restart.saved.len >= stack.len { stack = []Value{len: restart.saved.len + 1} }
		for i, item in restart.saved { stack[i] = item }
		stack[restart.saved.len] = reason
	}
	// verify() has checked branch targets and stack heights on every reachable path.
	for pc < ops.len {
		operand := ops[pc]
		ins := operand.ins
		last_line = ins.line
		if !isnil(operand.loop) && vm.config.timeout_ms == 0 {
			vm.run_numeric_loop(operand.loop, mut locals, mut completion)
		} else if !isnil(operand.reduction) && idx == 0 && vm.can_reuse {
			vm.reduce_trips(operand.reduction, mut probe, mut locals, mut completion)
		}
		if vm.config.timeout_ms != 0 || vm.spent >= vm.config.fuel {
			vm.step()!
		} else {
			vm.spent++
		}

		sp := operand.top
		if sp + 2 > stack.len && stack.len < plan.peak {
			// No operation writes more than two additional slots.
			grow := if stack.len * 2 > plan.peak { plan.peak - stack.len } else { stack.len }
			stack << []Value{len: grow}
		}
		pc++
		match ins.op {
			.number {
				if operand.fast == .binary_literal && vm.config.timeout_ms == 0 && vm.spent < vm.config.fuel && stack[sp - 1].kind == .number {
					stack[sp - 1] = numeric_op(ops[pc].ins.s, stack[sp - 1].n, operand.number)!
					vm.spent++
					pc++
					continue
				}
				stack[sp] = num(operand.number)
			}
			.text {
				if sp > 0 && pc < ops.len && ops[pc].ins.op == .get_method
					&& vm.config.timeout_ms == 0 && vm.spent < vm.config.fuel {
					if method := stack[sp - 1].own_method(ins.s) {
						stack[sp] = method
						vm.spent++
						pc++
						continue
					}
				}
				stack[sp] = text(ins.s)
			}
			.yes, .no { stack[sp] = boolean(ins.op == .yes) }
			.nil_value { stack[sp] = null_value() }
			.undefined { stack[sp] = Value{} }
			.lookup {
				slot := locals.heads[operand.name_id]
				if slot != 0 {
					val := locals.items[slot].value
					// Shortcuts require enough fuel for every original step
					// and no per-instruction clock checks. On any possible
					// throw, execute the unfused path for exact diagnostics.
					if operand.fast != .none && vm.config.timeout_ms == 0 {
						left := vm.config.fuel - vm.spent
						// Only the one uncaptured, mutable loop variable is
						// live at this depth. Reuse it, charging both allocations.
						if operand.fast == .rebind && left >= 3 && slot == locals.len
							&& locals.items[slot].depth == locals.depth && !locals.items[slot].constant
							&& (slot == 1 || locals.items[slot - 1].depth < locals.depth)
							&& vm.remaining >= 224 + ins.s.len {
							vm.remaining -= 224 + ins.s.len
							vm.spent += 3
							pc += 3
							continue
						}
						if operand.fast == .update && left >= 6 && val.kind == .number && !locals.items[slot].constant {
							locals.items[slot].value = num(if ops[pc + 2].ins.s == '#inc' {
								val.n + 1
							} else {
								val.n - 1
							})
							vm.spent += 6
							pc += 6
							continue
						}
						if operand.fast == .postfix && left >= 7 && val.kind == .number && !locals.items[slot].constant {
							delta := ops[pc + 2].number
							locals.items[slot].value = num(if ops[pc + 3].ins.s == '+' {
								val.n + delta
							} else {
								val.n - delta
							})
							vm.spent += 7
							pc += 7
							continue
						}
						if left >= 2 {
							if operand.fast == .local_literal && val.kind == .number {
								stack[sp] = numeric_op(ops[pc + 1].ins.s, val.n, ops[pc].number)!
								vm.spent += 2
								pc += 2
								continue
							}
							if operand.fast == .member && val.kind == .object && !isnil(val.obj) && val.obj.meta().descriptors.len == 0 && isnil(val.obj.typed) && isnil(val.obj.proxy) {
								key := ops[pc].ins.s

								stack[sp] = val.obj.fields[key] or {
									// Re-enter ordinary dispatch for accessors and prototypes.
									stack[sp] = val
									continue
								}
								vm.spent += 2
								pc += 2
								continue
							}
						}
					}
					stack[sp] = val
					continue
				}
				if voidptr(scope) == voidptr(vm.root) {
					if global := scope.values[ins.s] {
						if plan.read_only && !scope.constants[ins.s] { vm.effects++ }
						if global.kind == .array && !isnil(global.obj) && isnil(global.obj.proxy)
							&& vm.config.timeout_ms == 0 && vm.config.fuel - vm.spent >= 2 {
							if operand.fast == .member && ops[pc].ins.s == 'length' {
								length := array_length_of(global.obj)
								// Fuse the consuming numeric comparison and branch only
								// when no reduction is observing the binary instruction.
								if sp > 0 && stack[sp - 1].kind == .number && isnil(probe.plan)
									&& vm.config.fuel - vm.spent >= 4 && pc + 3 < ops.len
									&& ops[pc + 2].ins.op == .binary && ops[pc + 2].ins.s == '<'
									&& ops[pc + 3].ins.op == .jump_false {
									vm.spent += 4
									pc = if stack[sp - 1].n < length { pc + 4 } else { ops[pc + 3].ins.a }
									continue
								}
								stack[sp] = num(length)
								vm.spent += 2
								pc += 2
								continue
							}
							if pc + 1 < ops.len && ops[pc].ins.op == .lookup && ops[pc + 1].ins.op == .get
								&& isnil(global.obj.holes) && global.obj.meta().descriptors.len == 0 {
								id := locals.heads[ops[pc].name_id]
								if id != 0 {
									key := locals.items[id].value
									if key.kind == .number && key.n >= 0 && key.n < global.obj.items.len && f64(int(key.n)) == key.n {
										stack[sp] = global.obj.items[int(key.n)]
										vm.spent += 2
										pc += 2
										continue
									}
								}
							}
						}
						if voidptr(global.obj) == voidptr(deferred_intrinsic) {
							if operand.method != '' && vm.config.timeout_ms == 0 && vm.config.fuel - vm.spent >= 2 {
								stack[sp] = Value{}
								stack[sp + 1] = native_fn(operand.method)
								vm.spent += 2
								pc += 2
								continue
							}
							stack[sp] = vm.load_intrinsic(ins.s)
						} else {
							stack[sp] = global
						}
						continue
					}
				}
				owner := resolve(mut scope, ins.s) or {
					vm.effects++
					if pc < ops.len && ops[pc].ins.op == .unary && ops[pc].ins.s == 'typeof' {
						stack[sp] = Value{}
						continue
					}
					return err
				}
				if plan.read_only && (!owner.constants[ins.s] || voidptr(owner) != voidptr(vm.root)) {
					vm.effects++
				}
				stack[sp] = (owner.values[ins.s] or { Value{} })
				if voidptr(stack[sp].obj) == voidptr(deferred_intrinsic) {
					stack[sp] = vm.load_intrinsic(ins.s)
				}
			}
			.store {
				slot := locals.heads[operand.name_id]
				if slot != 0 {
					if locals.items[slot].constant {
						return error('TypeError: assignment to constant ${ins.s}')
					}
					locals.items[slot].value = stack[sp - 1]
					continue
				}
				mut owner := resolve(mut scope, ins.s)!
				if owner.constants[ins.s] {
					return error('TypeError: assignment to constant ${ins.s}')
				}
				vm.effects++
				owner.values[ins.s] = stack[sp - 1]
			}
			.bind, .constant {
				if plan.local && (!plan.root_globals || locals.depth > 0) {
					slot := locals.heads[operand.name_id]
					if (slot != 0 && locals.items[slot].depth == locals.depth)
						|| (idx == 0 && locals.depth == 0 && ins.s in scope.values) {
						return error('Duplicate binding: ${ins.s}')
					}
					vm.charge(96 + ins.s.len)!
					locals.bind(operand.name_id, ins.s, ins.op == .constant, stack[sp - 1])
					continue
				}
				if ins.s in scope.values {
					return error('Duplicate binding: ${ins.s}')
				}
				vm.charge(96 + ins.s.len)!
				scope.values[ins.s] = stack[sp - 1]
				if ins.op == .constant {
					scope.constants[ins.s] = true
				}
			}
			.enter {
				vm.charge(128)!
				if plan.local { locals.depth++ } else { scope = &Scope{ parent: scope } }
			}
			.leave {
				if plan.local {
					locals.leave()
					continue
				}
				if isnil(scope.parent) { return error('Unbalanced scope') }
				scope = scope.parent
			}
			.dup { stack[sp] = stack[sp - 1] }
			.dup2 {
				stack[sp] = stack[sp - 2]
				stack[sp + 1] = stack[sp - 1]
			}
			.drop {}
			.swap {
				tmp := stack[sp - 1]
				stack[sp - 1] = stack[sp - 2]
				stack[sp - 2] = tmp
			}
			.get_method {
				probe.plan = unsafe { nil }
				receiver_value := stack[sp - 2]
				key := stack[sp - 1]
				if key.kind == .native && key.label == '#privateKeyValue' {
					stack[sp - 1] = private_get(receiver_value, key)!
				} else if key.kind == .symbol {
					stack[sp - 1] = vm.symbol_lookup(receiver_value, key)!
				} else {
					stack[sp - 1] = vm.get_property(receiver_value, key.str())!
				}
			}
			.get {
				key := stack[sp - 1]
				receiver := stack[sp - 2]
				if !isnil(probe.plan) && !(receiver.kind == .string_value && key.kind == .string_value && key.s == 'length') {
					probe.plan = unsafe { nil }
				}
				if key.kind == .native && key.label == '#privateKeyValue' {
					stack[sp - 2] = private_get(receiver, key)!
				} else if key.kind == .symbol {
					stack[sp - 2] = vm.symbol_lookup(receiver, key)!
				} else if key.kind == .number && receiver.kind == .array && !isnil(receiver.obj)
					&& key.n >= 0 && key.n < receiver.obj.items.len && f64(int(key.n)) == key.n
					&& !receiver.obj.is_hole(int(key.n)) && receiver.obj.meta().descriptors.len == 0
					&& isnil(receiver.obj.proxy) {
					stack[sp - 2] = receiver.obj.items[int(key.n)]
				} else if key.kind == .string_value && receiver.kind == .object && !isnil(receiver.obj) && receiver.obj.meta().descriptors.len == 0 && isnil(receiver.obj.typed) && isnil(receiver.obj.proxy) {
					stack[sp - 2] = receiver.obj.fields[key.s] or { vm.get_property(receiver, key.s)! }
				} else {
					stack[sp - 2] = vm.get_property(receiver, key.str())!
				}
			}
			.set {
				vm.forget_leaf()
				val := stack[sp - 1]
				key := stack[sp - 2]
				receiver := stack[sp - 3]
				if key.kind == .native && key.label == '#privateKeyValue' {
					if isnil(receiver.obj) {
						return error('TypeError: invalid private field receiver')
					}
					mut target := receiver.obj
					if u64(key.n) !in target.meta().private_slots {
						return error('TypeError: missing private field')
					}
					if (u64(key.n) | (u64(1) << 62)) in target.meta().private_slots {
						return error('TypeError: read-only private method')
					}
					mut extra1 := target.ensure_meta()
					extra1.private_slots[u64(key.n)] = val
				} else if key.kind == .symbol {
					vm.symbol_store(receiver, key, val)!
				} else {
					vm.set_property(receiver, key.str(), val)!
				}
				stack[sp - 3] = val
			}
			.array_new {
				vm.charge(128 + ins.a * 64)!
				start := sp - ins.a
				val := array_value(stack[start..sp])
				mut arr := val.obj
				for k in 0 .. ins.a {
					if arr.items[k].kind == .native && arr.items[k].label == '#holeValue' {
						arr.mark_hole(k)
						arr.items[k] = Value{}
					}
				}
				stack[start] = val
			}
			.object_new {
				vm.charge(128 + ins.a * 96)!
				start := sp - ins.a * 2
				if start >= 2 && pc < ops.len && ops[pc].ins.op == .call_method && ops[pc].ins.a == 1 {
					if hit := vm.inline_json_record(stack, start, sp) {
						stack[start - 2] = hit
						pc++
						continue
					}
				}
				probe.plan = unsafe { nil }
				mut cell := &Cell{}
				for i := start; i < sp; i += 2 {
					if stack[i].kind == .symbol {
						vm.symbol_store(Value{ kind: .object, obj: cell }, stack[i], stack[i + 1])!
					} else {
						cell.fields[stack[i].str()] = stack[i + 1]
					}
				}
				stack[start] = Value{ kind: .object, obj: cell }
			}
			.closure {
				vm.charge(128)!
				if sp >= 2 && pc < ops.len {
					if hit := vm.inline_array_call(ops, pc, ins.a, stack, sp) {
						stack[sp - 2] = hit.value
						pc += hit.advance
						continue
					}
				}
				probe.plan = unsafe { nil }
				stack[sp] = Value{ kind: .function, label: vm.plans[ins.a].name, obj: &Cell{ scope: scope, function: ins.a, realm: vm.root } }
			}
			.call_method {
				start := sp - ins.a
				if ins.a == 1 && stack[start].kind == .number && vm.config.timeout_ms == 0
					&& vm.native_depth < 32
					&& stack[start - 1].kind == .native && isnil(stack[start - 1].obj)
					&& stack[start - 1].label == 'Math.round' {
					probe.plan = unsafe { nil }
					vm.forget_leaf()
					stack[start - 2] = num(js_round(stack[start].n))
					continue
				}
				if ins.a == 1 && stack[start].kind == .string_value
					&& stack[start - 1].kind == .native && stack[start - 1].label == 'JSON.parse'
					&& vm.native_depth < 32 {
					vm.forget_leaf()
					stack[start - 2] = vm.json_parse(stack[start].s)!
					continue
				}
				probe.plan = unsafe { nil }
				val := vm.call_with_this(stack[start - 1], stack[start - 2], stack[start..sp])!
				stack[start - 2] = val
			}
			.call {
				start := sp - ins.a
				val := vm.apply(stack[start - 1], stack[start..sp])!
				stack[start - 1] = val
			}
			.unary {
				mut v := stack[sp - 1]
				if ins.s !in ['typeof', '!'] && v.kind in [.array, .object, .function, .native] {
					v = vm.to_primitive(v, 'number')!
				}
				if ins.s in ['#numeric', '#inc', '#dec'] {
					if v.kind == .bigint {
						stack[sp - 1] = if ins.s == '#numeric' {
							v
						} else {
							vm.big_binary(if ins.s == '#inc' { '+' } else { '-' }, v, Value{ kind: .bigint, s: '1' })!
						}
					} else {
						if v.kind == .symbol {
							return error('TypeError: cannot convert Symbol to Number')
						}
						n := v.to_number()
						stack[sp - 1] = num(match ins.s {
							'#inc' { n + 1 }
							'#dec' { n - 1 }
							else { n }
						})
					}
					continue
				}
				if v.kind == .bigint && ins.s !in ['typeof', '!'] {
					stack[sp - 1] = vm.big_unary(ins.s, v)!
					continue
				}
				if v.kind == .number && ins.s == '+' {
					stack[sp - 1] = v
					continue
				}
				stack[sp - 1] = unary(ins.s, v)!
			}
			.binary {
				mut right := stack[sp - 1]
				mut left := stack[sp - 2]
				if !isnil(probe.plan) {
					if left.kind != .number || right.kind != .number {
						probe.plan = unsafe { nil }
					} else if pc - 1 == probe.plan.combine {
						probe.observed = true
						probe.term = right.n
					}
				}
				if left.kind == .number && right.kind == .number && ins.s !in ['in', 'instanceof'] {
					stack[sp - 2] = numeric_op(ins.s, left.n, right.n)!
					continue
				}
				if ins.s == 'in' {
					stack[sp - 2] = boolean(if left.kind == .symbol {
						vm.symbol_has(right, left)!
					} else {
						vm.has_member(right, left.str())!
					})
					continue
				}
				if ins.s == 'instanceof' {
					stack[sp - 2] = boolean(vm.is_instance(left, right)!)
					continue
				}
				if (left.kind in [.object, .array, .native, .function] || right.kind in [
					.object,
					.array,
					.native,
					.function,
				]) && ins.s !in ['===', '!==', '&&', '||', '??'] {
					equality := ins.s in ['==', '!=']
					left_ref := left.kind in [.object, .array, .native, .function]
					right_ref := right.kind in [.object, .array, .native, .function]
					if !equality || (left_ref != right_ref && left.kind !in [
						.undefined,
						.null_value,
					] && right.kind !in [.undefined, .null_value]) {
						hint := if equality || ins.s == '+' { 'default' } else { 'number' }
						if left_ref { left = vm.to_primitive(left, hint)! }
						if right_ref { right = vm.to_primitive(right, hint)! }
					}
				}
				if left.kind == .bigint || right.kind == .bigint {
					stack[sp - 2] = vm.big_binary(ins.s, left, right)!
					continue
				}
				if left.kind == .number && right.kind == .number {
					stack[sp - 2] = numeric_op(ins.s, left.n, right.n)!
					continue
				}
				val := binary(ins.s, left, right)!
				if val.kind == .string_value && ins.s == '+' {
					vm.charge(val.s.len)!
				}
				stack[sp - 2] = val
			}
			.jump { pc = ins.a }
			.jump_false, .jump_true {
				if stack[sp - 1].truthy() == (ins.op == .jump_true) {
					probe.plan = unsafe { nil }
					pc = ins.a
				}
			}
			.result { completion = stack[sp - 1] }
			.ret {
				// Publish module bindings for later calls (including aliases
				// of host functions). A leaf has no closures that could have
				// observed the temporary local slots before this point.
				if idx == 0 && plan.local {
					for i := 1; i <= locals.len; i++ {
						slot := locals.items[i]
						scope.values[slot.name] = slot.value
						if slot.constant { scope.constants[slot.name] = true }
					}
				}
				vm.frames.delete_last()
				if plan.derived && stack[sp - 1].kind == .undefined {
					owner := resolve(mut scope, '#ready')!
					ready := owner.values['#ready'] or { Value{} }
					if !ready.truthy() { return native_fn('#missingSuper') }
				}
				return if idx == 0 { completion } else { stack[sp - 1] }
			}
			.try_begin, .try_finally {
				vm.handlers << Handler{ target: ins.a, scope: scope, completion: completion, cleanup: ins.op == .try_finally }
			}
			.try_end { vm.handlers.delete_last() }
			.yield_value {
				mut gen := vm.current_generator
				if isnil(gen) || gen.depth != depth { return error('Unexpected yield') }
				vm.charge(128 + sp * 64 + (vm.handlers.len - gen.floor) * 96)!
				gen.resume = Handler{ scope: scope, target: pc, completion: completion, saved: stack[..sp - 1].clone() }
				gen.catches = vm.handlers[gen.floor..].clone()
				vm.frames.delete_last()
				return stack[sp - 1]
			}
			.raise {
				vm.thrown = stack[sp - 1]
				vm.has_thrown = true
				return error('Uncaught: ' + stack[sp - 1].str())
			}
		}
	}
	return error('Missing return')
}
