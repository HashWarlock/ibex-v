module ibex

struct ModuleScope {
	parent int
mut:
	locals map[string]bool
}

struct ModuleClosure {
	index  int
	parent int
}

// Use the verifier's lexical depths to track nested bindings, including
// branches through catch/finally and loop exits. Only unshadowed references
// become live imports. Member names and object literal keys are untouched.
fn bind_module_names(mut functions []Function, file ModuleFile, bindings map[string]string, entry_names map[string]bool) ! {
	mut scopes := [ModuleScope{ parent: -1 }]
	mut queue := [ModuleClosure{0, -1}]
	mut visited := map[int]bool{}
	for at := 0; at < queue.len; at++ {
		job := queue[at]
		if visited[job.index] { continue }
		visited[job.index] = true
		f := functions[job.index]
		mut scope := 0
		if job.index != 0 {
			scope = scopes.len
			scopes << ModuleScope{ parent: job.parent }
			for param in f.params { scopes[scope].locals[param] = true }
		}
		states := vib_flow(f.code, job.index == 0)!
		mut by_depth := [scope]
		mut ids := []int{len: f.code.len}
		for pc, ins in f.code {
			if states[pc].stack < 0 { continue }
			depth := states[pc].scopes
			if depth >= by_depth.len {
				return error('${file.filename}:${ins.line}: invalid module scope')
			}
			id := by_depth[depth]
			ids[pc] = id
			if ins.op == .enter {
				by_depth.trim(depth + 1)
				by_depth << scopes.len
				scopes << ModuleScope{ parent: id }
			} else if ins.op == .closure {
				queue << ModuleClosure{ins.a, id}
			} else if id != 0 && ins.op in [.bind, .constant] && (ins.s in bindings || ins.s in entry_names) {
				scopes[id].locals[ins.s] = true
			}
		}
		for pc, ins in f.code {
			if ins.op !in [.lookup, .store, .bind, .constant] || states[pc].stack < 0 { continue }
			// An unresolved name in a dependency must never capture an entry
			// declaration when its exported function is called after initialization.
			target := bindings[ins.s] or {
				if ins.s !in entry_names { continue }
				'#unresolved:${ins.s}'
			}
			mut id := ids[pc]
			for id > 0 && ins.s !in scopes[id].locals { id = scopes[id].parent }
			if id != 0 { continue }
			if ins.op == .store && ins.s in file.imports {
				return error('${file.filename}:${ins.line}: cannot assign to import "${ins.s}"')
			}
			functions[job.index].code[pc].s = target
		}
	}
}
