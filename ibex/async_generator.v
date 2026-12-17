module ibex

// At most one request drives the suspended frame. Each invocation owns a
// distinct result promise, including those waiting behind an earlier await.
struct AsyncRequest {
	method string
	input  Value
	target Value
}

fn (v Value) is_async_generator() bool {
	return !isnil(v.obj) && !isnil(v.obj.generator) && v.obj.generator.asynchronous
}

fn (mut vm Machine) async_generator_call(method string, receiver Value, args []Value) !Value {
	target := vm.new_promise()!
	if !receiver.is_async_generator() {
		reason := vm.guest_error('TypeError', 'Invalid async generator receiver')!
		vm.settle(target, .rejected, reason)!
		return target
	}
	vm.charge(192)!
	mut g := receiver.obj.generator
	g.requests << AsyncRequest{ method: method, input: args[0] or { Value{} }, target: target }
	if g.requests.len == 1 { vm.async_generator_start(receiver)! }
	return target
}

fn (mut vm Machine) async_generator_start(generator Value) ! {
	g := generator.obj.generator
	request := g.requests[g.head]
	if request.method == 'return' {
		source := vm.as_promise(request.input)!
		return vm.subscribe(Job{ kind: .generator_return, source: source, target: generator })
	}
	vm.async_generator_resume(generator, request.input, request.method)!
}

fn (mut vm Machine) async_generator_resume(generator Value, input Value, method string) ! {
	depth := vm.frames.len
	result, done := vm.resume_generator(generator, input, method) or {
		reason := vm.promise_exception(depth, err)!
		return vm.async_generator_finish(generator, .rejected, reason)
	}
	if !done && result.kind == .native && result.label == '#awaitSuspension' {
		source := vm.as_promise(result.obj.items[0])!
		return vm.subscribe(Job{ kind: .generator_await, source: source, target: generator })
	}
	// Both yielded and returned values are unwrapped before exposing them.
	source := vm.as_promise(result)!
	vm.subscribe(Job{ kind: .generator_result, source: source, target: generator, index: int(done) })!
}

fn (mut vm Machine) async_generator_finish(generator Value, state PromiseState, result Value) ! {
	mut g := generator.obj.generator
	target := g.requests[g.head].target
	g.requests[g.head] = AsyncRequest{}
	g.head++
	vm.settle(target, state, result)!
	if g.head == g.requests.len {
		g.requests = []
		g.head = 0
	} else if state == .rejected {
		// Avoid host recursion on a long queue of throws into a closed frame.
		vm.charge(512)!
		vm.jobs << Job{ kind: .generator_dequeue, target: generator }
	} else {
		vm.async_generator_start(generator)!
	}
}

fn (mut vm Machine) async_generator_job(job Job) ! {
	if job.kind == .generator_dequeue { return vm.async_generator_start(job.target) }
	source := job.source.obj.promise
	if source.state == .rejected {
		if job.kind == .generator_result && job.index != 0 {
			return vm.async_generator_finish(job.target, .rejected, source.result)
		}
		return vm.async_generator_resume(job.target, source.result, 'throw')
	}
	if job.kind == .generator_result {
		vm.charge(320)!
		result := object({
			'value': source.result
			'done':  boolean(job.index != 0)
		})
		return vm.async_generator_finish(job.target, .fulfilled, result)
	}
	vm.async_generator_resume(job.target, source.result, if job.kind == .generator_return {
		'return'
	} else {
		'next'
	})!
}
