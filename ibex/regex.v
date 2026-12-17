module ibex

// A regexp owns an immutable compiled program. The mutable lastIndex lives
// in ordinary guest storage, so assignment and Object.freeze still apply.
@[heap]
struct RegexProgram {
	source      string
	flags       string
	global      bool
	sticky      bool
	unicode     bool
	ignore_case bool
	dot_all     bool
	multiline   bool
	indices     bool
mut:
	code    []RxOp
	names   map[string]int
	groups  int
	repeats int
	entry   int
}

fn (v Value) is_regex() bool {
	return v.kind == .object && !isnil(v.obj) && !isnil(v.obj.regex)
}

fn (mut vm Machine) regex_constructor(args []Value) !Value {
	first := args[0] or { Value{} }
	second := args[1] or { Value{} }
	pattern := if first.is_regex() {
		first.obj.regex.source
	} else if first.kind == .undefined {
		''
	} else {
		first.str()
	}
	flags := if second.kind != .undefined {
		second.str()
	} else if first.is_regex() {
		first.obj.regex.flags
	} else {
		''
	}
	re := vm.compile_regex(pattern, flags)!
	vm.charge(4096)!
	mut cell := &Cell{ regex: re }
	cell.fields['lastIndex'] = num(0)
	cell.fields['source'] = text(re.source)
	cell.fields['flags'] = text(re.flags)
	cell.fields['global'] = boolean(re.global)
	cell.fields['sticky'] = boolean(re.sticky)
	cell.fields['ignoreCase'] = boolean(re.ignore_case)
	cell.fields['dotAll'] = boolean(re.dot_all)
	cell.fields['multiline'] = boolean(re.multiline)
	cell.fields['unicode'] = boolean(re.unicode)
	cell.fields['hasIndices'] = boolean(re.indices)
	cell.fields['constructor'] = native_fn('RegExp')
	for method in ['exec', 'test', 'toString'] {
		cell.fields[method] = Value{ kind: .native, label: 'regex.' + method, obj: cell }
	}
	for key, _ in cell.fields {
		mut extra1 := cell.ensure_meta()
		extra1.descriptors[key] = PropertyFlags{
			enumerable:   false
			writable:     key in [
				'lastIndex',
				'exec',
				'test',
				'toString',
				'constructor',
			]
			configurable: key != 'lastIndex'
		}
	}
	return Value{ kind: .object, obj: cell }
}

fn (mut vm Machine) regex_call(callee Value, args []Value) !Value {
	receiver := Value{ kind: .object, obj: callee.obj }
	if !receiver.is_regex() { return error('TypeError: invalid RegExp receiver') }
	re := receiver.obj.regex
	if callee.label == 'regex.toString' { return text('/' + re.source + '/' + re.flags) }
	s := (args[0] or { Value{} }).str()
	return vm.run_regex(receiver, callee.label, s, Value{})
}

fn (mut vm Machine) regex_string(method string, s string, args []Value) !Value {
	first := args[0] or { Value{} }
	if first.kind in [.object, .array, .function, .native] {
		key := if method == 'string.replaceAll' { 'replace' } else { method.all_after('.') }
		hook := vm.symbol_lookup(first, well_known_symbol(key))!
		if hook.kind !in [.undefined, .null_value] {
			if key in ['split', 'replace'] {
				return vm.call_with_this(hook, first, [text(s), args[1] or { Value{} }])
			}
			return vm.call_with_this(hook, first, [text(s)])
		}
	}
	receiver := if first.is_regex() {
		first
	} else {
		vm.regex_constructor([first, text(if method == 'string.matchAll' { 'g' } else { '' })])!
	}
	return vm.run_regex(receiver, method, s, args[1] or { Value{} })
}
