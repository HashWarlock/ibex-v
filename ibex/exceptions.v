module ibex

struct Handler {
	target     int
	scope      &Scope = unsafe { nil }
	completion Value
	cleanup    bool
	saved      []Value
}

const error_types = ['Error', 'TypeError', 'RangeError', 'ReferenceError', 'SyntaxError', 'EvalError',
	'URIError', 'AggregateError']

fn (vm &Machine) error_stack(message string) string {
	mut parts := [message]
	for i := vm.frames.len - 1; i >= 0; i-- {
		f := vm.frames[i]
		parts << '    at ${f.name} (${vm.source}:${f.line})'
	}
	return parts.join('\n')
}

fn (mut vm Machine) guest_error(kind string, message string) !Value {
	summary := if message == '' { kind } else { kind + ': ' + message }
	trace := vm.error_stack(summary)
	vm.charge(512 + trace.len)!
	mut cell := &Cell{ error_kind: kind }
	cell.fields['name'] = text(kind)
	cell.fields['message'] = text(message)
	cell.fields['stack'] = text(trace)
	cell.fields['toString'] = Value{ kind: .native, label: '#errorText', obj: cell }
	return Value{ kind: .object, obj: cell }
}

fn (mut vm Machine) take_exception(message string) !Value {
	if vm.has_thrown {
		vm.has_thrown = false
		val := vm.thrown
		vm.thrown = Value{}
		return val
	}
	kind := message.before(':')
	if kind in error_types { return vm.guest_error(kind, message.all_after(':').trim_space()) }
	if message.contains('call depth') { return vm.guest_error('RangeError', message) }
	if message.contains('JSON') { return vm.guest_error('SyntaxError', message) }
	return vm.guest_error('Error', message)
}

// Handler targets have an empty incoming operand stack except for the
// exception. The verifier forbids jumps across handler boundaries. Bindings
// live in the captured scope chain when a function has exception handlers.
fn (mut vm Machine) interpret(idx int, mut initial Scope, args []Value, this_arg Value) !Value {
	if !vm.plans[idx].handles {
		return vm.dispatch_frame(idx, mut initial, args, this_arg, Handler{}, Value{})
	}
	return vm.protected_frame(idx, mut initial, args, this_arg, vm.handlers.len, Handler{}, Value{})
}

fn (mut vm Machine) protected_frame(idx int, mut initial Scope, args []Value, this_arg Value, floor int, resume Handler, input Value) !Value {
	depth := vm.frames.len
	defer { vm.handlers.trim(floor) }
	mut restart := resume
	mut reason := input
	for {
		result := vm.dispatch_frame(idx, mut initial, args, this_arg, restart, reason) or {
			// Fuel, timeout, allocation and capability failures always escape.
			if vm.exit_code != 1 || vm.handlers.len <= floor { return err }
			reason = vm.take_exception(err.msg())!
			restart = vm.handlers.pop()
			vm.frames.trim(depth)
			continue
		}
		return result
	}
	return error('Unreachable handler state')
}

fn (mut vm Machine) error_constructor(kind string, args []Value) !Value {
	index := if kind == 'AggregateError' { 1 } else { 0 }
	msg := args[index] or { Value{} }
	options := args[index + 1] or { Value{} }
	out := vm.guest_error(kind, if msg.kind == .undefined { '' } else { msg.str() })!
	mut cell := out.obj
	if msg.kind == .undefined {
		cell.fields.delete('message')
		cell.prototype = &Cell{
			fields: {
				'message': text('')
			}
		}
	}
	if options.kind in [.object, .array, .function] && vm.has_member(options, 'cause')! {
		cell.fields['cause'] = vm.get_property(options, 'cause')!
	}
	if kind == 'AggregateError' {
		cell.fields['errors'] = vm.iterable(args[0] or { Value{} }, true)!
	}
	for key, _ in cell.fields {
		mut extra1 := cell.ensure_meta()
		extra1.descriptors[key] = PropertyFlags{ enumerable: false }
	}
	return out
}
