module ibex

struct ModuleLinker {
mut:
	functions  []Function = [Function{ name: '<main>' }]
	exports    []map[string]string
	namespaces map[int]bool
	count      int
}

fn (mut m ModuleLinker) imported(file ModuleFile, edges map[string]int, ref ModuleRef) !string {
	index := edges[ref.spec] or { return error('${file.filename}:${ref.line}: missing dependency "${ref.spec}"') }
	if ref.name == '*' {
		binding := '#namespace:${index}'
		if !m.namespaces[index] {
			m.namespace_binding(binding, index, ref.line)!
			m.namespaces[index] = true
		}
		return binding
	}
	name := m.exports[index][ref.name] or { '' }
	if name == '' {
		return error('${file.filename}:${ref.line}: missing or ambiguous export "${ref.name}" in ${ref.spec}')
	}
	return name
}

// Namespace properties read the same binding as a named import on each Get.
// No guest-controlled path is consulted at runtime.
fn (mut m ModuleLinker) namespace_binding(name string, index int, line int) ! {
	exports := m.exports[index]
	if m.functions.len + exports.len > vib_max_functions {
		return error('module function limit exceeded')
	}
	mut code := [
		Instruction{.lookup, 0, 'Object', line},
		Instruction{.text, 0, 'create', line},
		Instruction{.get, 0, '', line},
		Instruction{.nil_value, 0, '', line},
		Instruction{.call, 1, '', line},
		Instruction{.constant, 0, name, line},
	]
	mut keys := exports.keys()
	keys.sort()
	for key in keys {
		target := exports[key]
		if target == '' { continue }
		id := m.functions.len
		m.functions << Function{
			name: '<module getter>'
			code: [
				Instruction{.lookup, 0, target, line},
				Instruction{.ret, 0, '', line},
			]
		}
		code << [
			Instruction{.lookup, 0, '#defineGetter', line},
			Instruction{.lookup, 0, name, line},
			Instruction{.text, 0, key, line},
			Instruction{.closure, id, '', line},
			Instruction{.call, 3, '', line},
			Instruction{.drop, 0, '', line},
		]
		m.count += 2
	}
	code << [
		Instruction{.lookup, 0, 'Object', line},
		Instruction{.text, 0, 'freeze', line},
		Instruction{.get, 0, '', line},
		Instruction{.lookup, 0, name, line},
		Instruction{.call, 1, '', line},
		Instruction{.drop, 0, '', line},
	]
	m.count += code.len
	if m.count > vib_max_instructions { return error('module instruction limit exceeded') }
	m.functions[0].code << code
}

struct ModuleCode {
	locals map[string]bool
	count  int
mut:
	functions []Function
}

fn compile_module(file ModuleFile) !ModuleCode {
	if file.tokens.len == 0 { return error('expected a parsed module') }
	mut c := Compiler{ filename: file.filename, tokens: file.tokens, functions: [Function{ name: '<main>' }] }
	c.body(true)!
	c.check_size()!
	verify(Program{ source: file.filename, functions: c.functions })!
	states := vib_flow(c.functions[0].code, true)!
	mut locals := map[string]bool{}
	for pc, ins in c.functions[0].code {
		if states[pc].stack < 0 || states[pc].scopes != 0 || ins.op !in [.bind, .constant] {
			continue
		}
		if ins.s in file.imports {
			return error('${file.filename}:${ins.line}: duplicate binding "${ins.s}"')
		}
		locals[ins.s] = true
	}
	return ModuleCode{ locals: locals, functions: c.functions, count: c.emitted }
}

fn (mut m ModuleLinker) add(file ModuleFile, edges map[string]int, mut code ModuleCode, entry_names map[string]bool, entry bool) ! {
	index := m.exports.len
	for path in file.requests {
		if path !in edges || edges[path] < 0 || edges[path] >= index {
			return error('${file.filename}: unresolved or cyclic module "${path}"')
		}
	}
	m.count += code.count
	if m.count > vib_max_instructions { return error('module instruction limit exceeded') }
	mut bindings := map[string]string{}
	for local, ref in file.imports {
		bindings[local] = m.imported(file, edges, ref)!
	}
	// Isolate dependency locals in a compiler-reserved namespace, keeping entry
	// names available to the host's --call and session APIs.
	for local, _ in code.locals {
		bindings[local] = if entry { local } else { '#module:${index}:${local}' }
	}
	mut exports := map[string]string{}
	for spec in file.stars {
		for key, target in m.exports[edges[spec]] {
			if key == 'default' { continue }
			exports[key] = if key in exports && exports[key] != target { '' } else { target }
		}
	}
	for key, ref in file.exports {
		if ref.spec != '' {
			exports[key] = m.imported(file, edges, ref)!
		} else {
			exports[key] = bindings[ref.name] or { return error('${file.filename}:${ref.line}: unknown export "${ref.name}"') }
		}
	}
	if exports.len > 4096 { return error('module export limit exceeded') }
	m.exports << exports
	if m.functions.len + code.functions.len - 1 > vib_max_functions {
		return error('module function limit exceeded')
	}
	bind_module_names(mut code.functions, file, bindings, entry_names)!
	function_base := m.functions.len - 1
	code_base := m.functions[0].code.len
	for i, mut f in code.functions {
		for mut ins in f.code {
			if ins.op == .closure { ins.a += function_base }
			if i != 0 { continue }
			if ins.op in [.jump, .jump_true, .jump_false, .try_begin, .try_finally] {
				ins.a += code_base
			}
			if !entry && ins.op in [.ret, .result] { ins.op = .drop }
		}
		if i == 0 { m.functions[0].code << f.code } else { m.functions << f }
	}
}

// link_modules takes each dependency once in postorder, ending with the
// entry. edges[i] maps specifiers in files[i] to earlier indexes.
pub fn link_modules(files []ModuleFile, edges []map[string]int, filename string) !Program {
	if files.len == 0 || files.len > 64 || files.len != edges.len {
		return error('invalid module graph')
	}
	mut m := ModuleLinker{}
	last := files.len - 1
	mut entry := compile_module(files[last])!
	for i in 0 .. last {
		mut code := compile_module(files[i])!
		m.add(files[i], edges[i], mut code, entry.locals, false)!
	}
	m.add(files[last], edges[last], mut entry, map[string]bool{}, true)!
	program := Program{ source: filename, functions: m.functions }
	verify(program)!
	return program
}
