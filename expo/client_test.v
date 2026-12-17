module expo

import os

fn installed_client() ?Client {
	dir := os.join_path(@VMODROOT, 'bin')
	for name in ['ibex-v', 'ibex3c', 'ibex3'] {
		if !os.is_file(os.join_path(dir, name)) { return none }
	}
	return client(os.join_path(dir, 'ibex-v')) or { panic(err) }
}

fn test_explicit_path_required() {
	client('') or {
		assert err.msg().contains('path')
		return
	}
	assert false
}

fn test_run_typescript_and_reuse_bytecode() ! {
	vm := installed_client() or { return }
	source := 'function clock(): number { console.info("clock"); return Date.now(); }'
	first := vm.run(source, Config{ call: 'clock', now_ms: 42 })!
	assert first.ok && first.exit_code == 0
	assert first.result? == '42'
	assert first.logs == [LogEntry{'info', 'clock'}]
	assert first.heap?.max_heap_bytes == 32 * 1024 * 1024
	bytes := vm.compile(source)!
	assert bytes.len > 0
	for stamp in [1, 2] {
		report := vm.execute(bytes, Config{ call: 'clock', now_ms: stamp })!
		assert report.ok
		assert report.result? == stamp.str()
	}
}

fn test_structured_failures_survive_nonzero_process_status() ! {
	vm := installed_client() or { return }
	thrown := vm.run('console.log("before"); throw "problem";', Config{})!
	assert !thrown.ok && thrown.exit_code == 1
	assert thrown.error?.kind == 'thrown'
	assert thrown.logs[0].message == 'before'
	assert thrown.error?.frames[0].line == 1
	assert thrown.diagnostic().contains('problem')
	fuel := vm.run('while(true) {}', Config{ fuel: 10 })!
	assert fuel.exit_code == 3
	assert fuel.error?.reason == 'out_of_fuel'
	assert fuel.fuel_spent == 10
	bad := vm.execute('bad ibc'.bytes(), Config{})!
	assert bad.exit_code == 2 && bad.error?.kind == 'verify'
	parse := vm.run('const x = ;', Config{})!
	assert parse.exit_code == 2 && parse.error?.kind == 'cli'
	vm.compile('const x = ;') or {
		assert err.msg().contains('ibex3c')
		return
	}
	assert false
}
