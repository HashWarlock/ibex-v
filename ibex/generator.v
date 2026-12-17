module ibex

// A suspended function owns its operand stack, lexical environment, and
// pending handlers. Only one activation may resume a generator at a time.
@[heap]
struct Generator {
	callee       Value
	receiver     Value
	args         []Value
	asynchronous bool
mut:
	running   bool
	done      bool
	returning bool
	floor     int
	depth     int
	resume    Handler
	catches   []Handler
	requests  []AsyncRequest
	head      int
}

fn copy_generator(g &Generator) &Generator {
	if isnil(g) { return unsafe { nil } }
	// Suspended operand arrays and saved handlers are immutable. Restoring
	// a checkpoint restores the referenced Cells and Scopes in place.
	return &Generator{ ...g, requests: g.requests.clone() }
}

fn (mut vm Machine) make_generator(callee Value, receiver Value, args []Value) !Value {
	vm.charge(512 + 64 * args.len)!
	is_async := vm.plans[callee.obj.function].name.starts_with('<async-gen>:')
	mut cell := &Cell{ generator: &Generator{ callee: callee, receiver: receiver, args: args.clone(), asynchronous: is_async } }
	if is_async {
		if '#AsyncGeneratorPrototype' in vm.root.values {
			proto := vm.load_intrinsic('#AsyncGeneratorPrototype')
			vm.charge(256)!
			cell.prototype = &Cell{ prototype: proto.obj }
			return Value{ kind: .object, obj: cell }
		}
	}
	for method in ['next', 'throw', 'return'] {
		cell.fields[method] = native_fn(if is_async {
			'#asyncGen:' + method
		} else {
			'#generator:' + method
		})
		mut extra1 := cell.ensure_meta()
		extra1.descriptors[method] = PropertyFlags{ enumerable: false }
	}
	return Value{ kind: .object, obj: cell }
}

fn (mut vm Machine) generator_call(method string, receiver Value, args []Value) !Value {
	if receiver.is_async_generator() { return error('TypeError: expected synchronous generator') }
	input := args[0] or { Value{} }
	res, done := vm.resume_generator(receiver, input, method)!
	vm.charge(320)!
	return object({
		'value': res
		'done':  boolean(done)
	})
}

fn (mut vm Machine) step_generator(generator Value, value Value, rejected bool) !(Value, bool) {
	return vm.resume_generator(generator, value, if rejected { 'throw' } else { 'next' })
}

fn (mut vm Machine) resume_generator(generator Value, input Value, method string) !(Value, bool) {
	if isnil(generator.obj) || isnil(generator.obj.generator) {
		return error('TypeError: expected generator')
	}
	mut g := generator.obj.generator
	if voidptr(g.callee.obj.realm) != voidptr(vm.root) { return error('Invalid generator realm') }
	if g.running { return error('TypeError: generator is already running') }
	if vm.frames.len >= 128 { return error('Maximum call depth exceeded') }
	if g.done || (method != 'next' && isnil(g.resume.scope)) {
		g.done = true
		if method == 'throw' {
			vm.thrown = input
			vm.has_thrown = true
			return error('Uncaught: ' + input.str())
		}
		return if method == 'return' { input } else { Value{} }, true
	}
	previous := vm.current_generator
	vm.current_generator = g
	g.running = true
	g.floor = vm.handlers.len
	g.depth = vm.frames.len
	defer {
		g.running = false
		vm.current_generator = previous
		vm.handlers.trim(g.floor)
	}
	mut restart := g.resume
	g.resume = Handler{}
	vm.handlers << g.catches
	g.catches = []
	g.returning = false
	if method != 'next' {
		if method == 'return' {
			for vm.handlers.len > g.floor && !vm.handlers.last().cleanup {
				vm.handlers.delete_last()
			}
		}
		if vm.handlers.len == g.floor {
			g.done = true
			if method == 'return' { return input, true }
			vm.has_thrown = true
			vm.thrown = input
			return error('Uncaught: ' + input.str())
		}
		restart = vm.handlers.pop()
		g.returning = method == 'return'
	}
	mut scope := g.callee.obj.scope
	result := vm.protected_frame(g.callee.obj.function, mut scope, g.args, g.receiver, g.floor, restart, input) or {
		g.done = true
		return err
	}
	g.done = isnil(g.resume.scope)
	return result, g.done
}
