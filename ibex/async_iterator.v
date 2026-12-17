module ibex

fn (mut vm Machine) async_helper(name string, args []Value) !Value {
	first := args[0] or { Value{} }
	match name {
		'#awaitValue' {
			// Private marker distinguishes an internal await from an outward yield.
			vm.charge(256)!
			return Value{ kind: .native, label: '#awaitSuspension', obj: &Cell{ items: [first] } }
		}
		'#asyncIterator' {
			method := vm.symbol_lookup(first, well_known_symbol('asyncIterator'))!
			if method.kind in [.null_value, .undefined] {
				return vm.iterator_open(first)
			}
			iterator := vm.call_with_this(method, first, [])!
			if iterator.kind !in [.object, .function, .native, .array] {
				return error('TypeError: expected an async iterator')
			}
			next := vm.get_property(iterator, 'next')!
			vm.charge(256)!
			return Value{ kind: .object, label: '#asyncIteration', obj: &Cell{ items: [
				iterator,
				next,
			] } }
		}
		'#asyncNext', '#asyncClose' {
			if isnil(first.obj) || first.obj.items.len != 2 {
				return error('TypeError: invalid async iterator record')
			}
			target := vm.new_promise()!
			pending := name == '#asyncClose' && (args[1] or { Value{} }).truthy()
			depth := vm.frames.len
			vm.async_iterator_step(first, target, name == '#asyncClose', pending) or {
				reason := vm.promise_exception(depth, err)!
				if pending {
					vm.settle(target, .fulfilled, Value{})!
				} else {
					vm.settle(target, .rejected, reason)!
				}
			}
			return target
		}
		else { return error('TypeError: invalid async iterator operation') }
	}
}

// Synchronous iterators need an adapter: await the value inside each result.
// An asynchronous iterator returns a promise for the whole result instead.
fn (mut vm Machine) async_iterator_step(record Value, target Value, closing bool, pending bool) ! {
	iterator := record.obj.items[0]
	method := if closing { vm.get_property(iterator, 'return')! } else { record.obj.items[1] }
	if closing && method.kind in [.undefined, .null_value] {
		return vm.settle(target, .fulfilled, Value{})
	}
	vm.step()!
	result := vm.call_with_this(method, iterator, [])!
	if record.label == '#asyncIteration' {
		source := vm.as_promise(result)!
		return vm.subscribe(Job{ kind: .iterator_async, source: source, target: target, failure: boolean(pending) })
	}
	if result.kind !in [.object, .function, .native, .array] {
		return error('TypeError: expected iterator result')
	}
	done := vm.get_property(result, 'done')!.truthy()
	value := vm.get_property(result, 'value')!
	source := vm.as_promise(value)!
	vm.subscribe(Job{ kind: .iterator_sync, source: source, target: target, success: if closing {
		Value{}
	} else {
		record
	}, failure: boolean(pending), index: int(done) })!
}

fn (mut vm Machine) async_iterator_job(job Job) ! {
	source := job.source.obj.promise
	// Abrupt completion of the loop body takes precedence over a close error.
	if job.failure.truthy() { return vm.settle(job.target, .fulfilled, Value{}) }
	if source.state == .rejected {
		if job.kind == .iterator_sync && job.index == 0 && job.success.kind != .undefined {
			vm.iterator_close_pending(job.success)!
		}
		return vm.settle(job.target, .rejected, source.result)
	}
	if job.kind == .iterator_async {
		if source.result.kind !in [.object, .function, .native, .array] {
			reason := vm.guest_error('TypeError', 'Expected async iterator result')!
			return vm.settle(job.target, .rejected, reason)
		}
		return vm.settle(job.target, .fulfilled, source.result)
	}
	vm.charge(320)!
	result := object({
		'value': source.result
		'done':  boolean(job.index != 0)
	})
	vm.settle(job.target, .fulfilled, result)!
}
