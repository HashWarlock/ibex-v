module ibex

import os

fn test_numeric_paths_change_inputs_without_reusing_results() ! {
	source := os.read_file(os.join_path(@VMODROOT, 'bench', 'varying', 'policy.js'))!
	program := compile(source, 'policy.js')!
	mut fast := open_session(program, Config{ disable_memo: true }, Host{})!
	mut slow := open_session(program, Config{ timeout_ms: 5000, disable_memo: true }, Host{})!
	for i in 0 .. 320 {
		args := [num(i % 3), num(i % 9 + 1), num((i / 3) % 2)]
		actual := fast.call('quote', args)
		expected := slow.call('quote', args)
		assert actual.report == expected.report
		assert fast.vm.remaining == slow.vm.remaining
		assert actual.value.n == expected.value.n
		assert isnil(fast.vm.leaf.callee)
		if i == 3 {
			assert !isnil(fast.bank)
		}
	}
	assert fast.bank.paths.len > 1
	assert fast.vm.root.epoch < 50
	assert fast.call('basketState', []).value.n == 231
	assert isnil(slow.bank)
}

fn test_numeric_paths_limits_epoch_and_escaping_objects() ! {
	prog := compile('const a=[{x:2}];function f(){return a[0].x*5}function write(x){a[0].x=x}function leak(){return a}', 'epoch.js')!
	mut s := open_session(prog, Config{ disable_memo: true }, Host{})!
	for _ in 0 .. 12 {
		assert s.call('f', []).value.n == 10
	}
	assert !isnil(s.bank)
	assert s.vm.root.epoch == 4
	before := s.checkpoint()
	mut alias := s
	alias.call('write', [num(100)])
	assert s.call('f', []).value.n == 500
	s.restore(before)!
	assert s.call('f', []).value.n == 10
	assert s.vm.remaining == before.remaining - 192
	s.vm.remaining = 192
	assert s.call('f', []).value.n == 10
	assert s.vm.remaining == 0
	assert !s.call('f', []).report.ok
	s.restore(before)!
	for _ in 0 .. 24 {
		assert s.call('f', []).value.n == 10
	}
	assert !isnil(s.bank)
	alias.call('leak', [])
	assert s.call('f', []).value.n == 10
	assert isnil(s.bank)
}

fn test_numeric_paths_reject_observable_writes_getters_and_host_data() ! {
	for source in [
		'let k=0; function f(x){k+=x;return k*2}',
		'let k=0;const a={get x(){return ++k}};function f(x){return a.x*2}',
		'const a={x:0};function f(x){a.x=a.x+x;return a.x*2}',
		'let k=0;const a=new Proxy({},{get(){return ++k}}); function f(x){return a.x*2}',
		'let k=0;const a={x:1};function f(x){let y=a.x;a.x=x;let z=++k;a.x=y;return z*2}',
	] {
		mut s := open_session(compile(source, 'effects.js')!, Config{}, Host{})!
		for i in 1 .. 51 {
			assert s.call('f', [num(1)]).value.n == i * 2, source
			assert isnil(s.bank)
		}
	}
	mut s := open_session(compile('function f(x){return x*2}', 'host.js')!, Config{}, Host{ globals: {
		'hosted': num(1)
	} })!
	for i in 0 .. 8 {
		assert s.call('f', [num(i)]).value.n == i * 2
	}
	assert isnil(s.bank)
}
