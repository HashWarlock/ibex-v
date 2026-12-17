module ibex

enum PromiseState {
	pending
	fulfilled
	rejected
}

enum JobKind {
	microtask
	assimilate
	resume
	generator_dequeue
	generator_await
	generator_return
	generator_result
	iterator_sync
	iterator_async
	reaction
	finalizer
	forward
	all
	settled
	race
	any
}

// A pending promise keeps its reactions until settlement. Standalone
// microtasks and thenable calls go directly onto the runnable queue.
struct Job {
	kind    JobKind
	source  Value
	target  Value
	success Value
	failure Value
	index   int
}

@[heap]
struct Promise {
mut:
	state     PromiseState
	result    Value
	handled   bool
	reactions []Job
	buffer    Value
	remaining int
}

fn copy_promise(p &Promise) &Promise {
	if isnil(p) { return unsafe { nil } }
	return &Promise{ ...p, reactions: p.reactions.clone() }
}

fn promise_references(p &Promise) []Value {
	if isnil(p) { return []Value{} }
	mut values := [p.result, p.buffer]
	for job in p.reactions {
		values << [job.source, job.target, job.success, job.failure]
	}
	return values
}

fn (v Value) is_promise() bool {
	return v.kind == .object && !isnil(v.obj) && !isnil(v.obj.promise)
}

// Each entry into the realm is one turn. Jobs enqueued by other jobs run at
// the tail of the same FIFO, under the original fuel, heap and time limits.
fn (mut vm Machine) invoke(initialize bool, name string, args []Value) !Value {
	defer {
		vm.jobs = []
		vm.rejections = []
	}
	value := vm.invoke_sync(initialize, name, args)!
	for i := 0; i < vm.jobs.len; i++ {
		vm.step()!
		job := vm.jobs[i]
		vm.run_job(job)!
	}
	for rejected in vm.rejections {
		vm.step()!
		if !rejected.obj.promise.handled {
			return error('Unhandled promise rejection: ' + rejected.obj.promise.result.str())
		}
	}
	return value
}

fn (mut vm Machine) new_promise() !Value {
	vm.charge(512)!
	return Value{ kind: .object, obj: &Cell{ promise: &Promise{} } }
}

fn (mut vm Machine) promise_exception(depth int, failure IError) !Value {
	// Budget and capability failures must abort the current turn.
	if vm.exit_code != 1 { return failure }
	reason := vm.take_exception(failure.msg())!
	vm.frames.trim(depth)
	return reason
}

fn (mut vm Machine) settle(target Value, state PromiseState, result Value) ! {
	mut p := target.obj.promise
	if p.state != .pending { return }
	p.state = state
	p.result = result
	p.buffer = Value{}
	if state == .rejected && !p.handled { vm.rejections << target }
	for job in p.reactions {
		vm.step()!
		vm.jobs << job
	}
	p.reactions = []
}

fn (mut vm Machine) subscribe(job Job) ! {
	vm.charge(512)!
	mut p := job.source.obj.promise
	p.handled = true
	if p.state == .pending {
		p.reactions << job
	} else {
		vm.jobs << job
	}
}

fn (mut vm Machine) fulfill_or_adopt(target Value, result Value) ! {
	if target.obj.promise.state != .pending { return }
	if voidptr(target.obj) == voidptr(result.obj) && result.kind == .object {
		err := vm.guest_error('TypeError', 'Promise cannot resolve to itself')!
		return vm.settle(target, .rejected, err)
	}
	// Read a thenable's method synchronously, but invoke it in a fresh job.
	if result.kind in [.object, .function, .array, .native] {
		depth := vm.frames.len
		then_fn := vm.get_property(result, 'then') or {
			reason := vm.promise_exception(depth, err)!
			return vm.settle(target, .rejected, reason)
		}
		if then_fn.kind in [.function, .native] {
			vm.charge(512)!
			vm.jobs << Job{ kind: .assimilate, source: result, target: target, success: then_fn }
			return
		}
	}
	vm.settle(target, .fulfilled, result)!
}

fn (mut vm Machine) as_promise(value Value) !Value {
	if value.is_promise() { return value }
	p := vm.new_promise()!
	vm.fulfill_or_adopt(p, value)!
	return p
}

// Async functions run synchronously up to the first await. Each subsequent
// suspension is resumed by the same queue used for ordinary .then handlers.
fn (mut vm Machine) start_async(generator Value) !Value {
	target := vm.new_promise()!
	vm.resume_async(target, generator, Value{}, false)!
	return target
}

fn (mut vm Machine) resume_async(target Value, generator Value, input Value, rejected bool) ! {
	depth := vm.frames.len
	value, done := vm.step_generator(generator, input, rejected) or {
		reason := vm.promise_exception(depth, err)!
		return vm.settle(target, .rejected, reason)
	}
	if done { return vm.fulfill_or_adopt(target, value) }
	source := vm.as_promise(value)!
	vm.subscribe(Job{ kind: .resume, source: source, target: target, success: generator })!
}

// Both resolvers share one cell. Emptying it before adopting a thenable
// locks in the first outcome even if adoption is still pending.
fn (mut vm Machine) resolvers(target Value) ![]Value {
	vm.charge(512)!
	pair := &Cell{ items: [target] }
	return [
		Value{ kind: .native, label: 'promise:accept', obj: pair },
		Value{ kind: .native, label: 'promise:refuse', obj: pair },
	]
}

fn (mut vm Machine) invoke_executor(target Value, executor Value, receiver Value) ! {
	pair := vm.resolvers(target)!
	depth := vm.frames.len
	vm.call_with_this(executor, receiver, pair) or {
		reason := vm.promise_exception(depth, err)!
		mut shared_cell := pair[0].obj
		if shared_cell.items.len != 0 {
			shared_cell.items = []
			vm.settle(target, .rejected, reason)!
		}
	}
}

fn (mut vm Machine) promise_construct(args []Value) !Value {
	executor := args[0] or { Value{} }
	if executor.kind !in [.native, .function] {
		return error('TypeError: Promise executor must be callable')
	}
	target := vm.new_promise()!
	vm.invoke_executor(target, executor, Value{})!
	return target
}

fn (mut vm Machine) promise_get(v Value, key string) !Value {
	if v.kind == .native {
		if key in ['resolve', 'reject', 'all', 'allSettled', 'race', 'any', 'withResolvers'] {
			return native_fn('promise:' + key)
		}
		return Value{}
	}
	if key in v.obj.fields || key in v.obj.meta().descriptors { return vm.lookup_object(v, key) }
	if key == 'constructor' { return native_fn('Promise') }
	if key in ['then', 'catch', 'finally'] {
		return Value{ kind: .native, label: 'promise:' + key, obj: v.obj }
	}
	return vm.lookup_object(v, key)
}

fn (mut vm Machine) promise_call(callee Value, args []Value) !Value {
	name := callee.label.all_after(':')
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	match name {
		'queueMicrotask' {
			if first.kind !in [.function, .native] {
				return error('TypeError: queueMicrotask expects a function')
			}
			vm.charge(512)!
			vm.jobs << Job{ kind: .microtask, success: first }
			return Value{}
		}
		'accept', 'refuse' {
			mut pair := callee.obj
			if isnil(pair) || pair.items.len == 0 { return Value{} }
			target := pair.items[0]
			pair.items = []
			if name == 'accept' {
				vm.fulfill_or_adopt(target, first)!
			} else {
				vm.settle(target, .rejected, first)!
			}
			return Value{}
		}
		'resolve' { return vm.as_promise(first) }
		'reject' {
			p := vm.new_promise()!
			vm.settle(p, .rejected, first)!
			return p
		}
		'withResolvers' {
			p := vm.new_promise()!
			pair := vm.resolvers(p)!
			vm.charge(416)!
			return object({
				'promise': p
				'resolve': pair[0]
				'reject':  pair[1]
			})
		}
		'all' { return vm.combine_promises(.all, first) }
		'allSettled' { return vm.combine_promises(.settled, first) }
		'race' { return vm.combine_promises(.race, first) }
		'any' { return vm.combine_promises(.any, first) }
		'then', 'catch', 'finally' {
			source := Value{ kind: .object, obj: callee.obj }
			if !source.is_promise() { return error('TypeError: invalid promise') }
			target := vm.new_promise()!
			vm.subscribe(Job{
				kind:    if name == 'finally' { JobKind.finalizer } else { JobKind.reaction }
				source:  source
				target:  target
				success: if name == 'catch' { Value{} } else { first }
				failure: if name == 'then' { second } else { first }
			})!
			return target
		}
		else { return error('TypeError: invalid promise method') }
	}
}

fn (mut vm Machine) run_job(job Job) ! {
	match job.kind {
		.microtask {
			vm.apply(job.success, [])!
		}
		.assimilate {
			vm.invoke_executor(job.target, job.success, job.source)!
		}
		.resume {
			source := job.source.obj.promise
			vm.resume_async(job.target, job.success, source.result, source.state == .rejected)!
		}
		.generator_dequeue, .generator_await, .generator_return, .generator_result {
			vm.async_generator_job(job)!
		}
		.iterator_sync, .iterator_async {
			vm.async_iterator_job(job)!
		}
		.reaction, .finalizer {
			source := job.source.obj.promise
			handler := if source.state == .fulfilled { job.success } else { job.failure }
			if handler.kind !in [.function, .native] {
				return vm.forward_outcome(job.target, source)
			}
			depth := vm.frames.len
			args := if job.kind == .finalizer { []Value{} } else { [source.result] }
			value := vm.apply(handler, args) or {
				reason := vm.promise_exception(depth, err)!
				return vm.settle(job.target, .rejected, reason)
			}
			if job.kind == .finalizer {
				// finally waits for its result and restores the prior completion
				// only when that result was fulfilled.
				after := vm.as_promise(value)!
				inner := vm.new_promise()!
				vm.subscribe(Job{ kind: .forward, source: after, target: inner, success: job.source })!
				vm.fulfill_or_adopt(job.target, inner)!
			} else {
				vm.fulfill_or_adopt(job.target, value)!
			}
		}
		.forward {
			original := job.success.obj.promise
			after := job.source.obj.promise
			if after.state == .rejected {
				vm.settle(job.target, .rejected, after.result)!
			} else {
				vm.forward_outcome(job.target, original)!
			}
		}
		.all, .settled, .any, .race {
			vm.combine_outcome(job)!
		}
	}
}

fn (mut vm Machine) forward_outcome(target Value, source &Promise) ! {
	if source.state == .fulfilled { return vm.fulfill_or_adopt(target, source.result) }
	vm.settle(target, .rejected, source.result)!
}

fn (mut vm Machine) combine_promises(kind JobKind, input Value) !Value {
	target := vm.new_promise()!
	depth := vm.frames.len
	vm.collect_promises(kind, target, input) or {
		reason := vm.promise_exception(depth, err)!
		vm.settle(target, .rejected, reason)!
	}
	return target
}

// Attach each reaction before asking the iterator for its next value.
// Earlier inputs stay handled if the iterator subsequently throws.
fn (mut vm Machine) collect_promises(kind JobKind, target Value, input Value) ! {
	record := vm.iterator_open(input)!
	mut p := target.obj.promise
	if kind != .race {
		vm.charge(128)!
		p.buffer = array_value([])
	}
	for {
		next := vm.iterator_next(record)!
		if vm.get_property(next, 'done')!.truthy() { break }
		item := vm.get_property(next, 'value')!
		source := vm.as_promise(item)!
		if kind != .race {
			if p.remaining >= array_length_limit {
				vm.iterator_close(record)!
				return error('RangeError: too many promises')
			}
			vm.charge(64)!
			mut buffer := p.buffer.obj
			buffer.items << Value{}
		}
		vm.subscribe(Job{ kind: kind, source: source, target: target, index: p.remaining })!
		p.remaining++
	}
	if p.remaining == 0 && kind != .race { vm.combine_finish(kind, target)! }
}

fn (mut vm Machine) combine_outcome(job Job) ! {
	mut p := job.target.obj.promise
	if p.state != .pending { return }
	source := job.source.obj.promise
	if job.kind == .race || (job.kind == .all && source.state == .rejected)
		|| (job.kind == .any && source.state == .fulfilled) {
		return vm.forward_outcome(job.target, source)
	}
	mut buffer := p.buffer.obj
	if job.kind == .settled {
		vm.charge(320)!
		buffer.items[job.index] = if source.state == .fulfilled {
			object({
				'status': text('fulfilled')
				'value':  source.result
			})
		} else {
			object({
				'status': text('rejected')
				'reason': source.result
			})
		}
	} else {
		buffer.items[job.index] = source.result
	}
	p.remaining--
	if p.remaining == 0 { vm.combine_finish(job.kind, job.target)! }
}

fn (mut vm Machine) combine_finish(kind JobKind, target Value) ! {
	result := target.obj.promise.buffer
	if kind == .any {
		reason := vm.guest_error('AggregateError', 'All promises were rejected')!
		vm.set_property(reason, 'errors', result)!
		vm.settle(target, .rejected, reason)!
	} else {
		vm.settle(target, .fulfilled, result)!
	}
}
