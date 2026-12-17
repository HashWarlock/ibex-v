module ibex

fn test_replay_capacity_charges_exact_bytes_and_preserves_fuel() ! {
	p := compile('const o={n:1};function read(){return o.n;} function change(){o.n++;return o.n;}', 'timed.js')!
	cfg := Config{ timeout_ms: 1000 }
	mut a := open_session(p, cfg, Host{})!
	mut b := open_session(p, cfg, Host{})!
	assert a.call('read', []).report == b.call('read', []).report
	assert a.replay_capacity('read') == 64
	assert a.replay_capacity('change') == 0
	a.settle_replays('read', 7)!
	for _ in 0 .. 7 { b.call('read', []) }
	assert a.vm.remaining == b.vm.remaining
	assert a.vm.spent == b.vm.spent
	assert a.call('change', []).report == b.call('change', []).report
	assert a.replay_capacity('read') == 0
	assert a.call('read', []).value.n == 2
	cost := a.vm.leaf.bytes
	a.vm.remaining = cost * 2 + 1
	assert a.replay_capacity('read') == 2
	a.settle_replays('read', 2)!
	assert a.vm.remaining == 1
	assert a.replay_capacity('read') == 0
	assert a.call('read', []).report.exit_code == 5
}

fn test_replay_capacity_rejects_hosts_alias_mutation_and_disabled_memo() ! {
	p := compile('function read(){return 42;}', 'host.js')!
	for cfg in [Config{}, Config{ timeout_ms: 1000, disable_memo: true }] {
		mut s := open_session(p, cfg, Host{})!
		s.call('read', [])
		assert s.replay_capacity('read') == 0
	}
	cfg := Config{ timeout_ms: 1000 }
	mut shared := open_session(p, cfg, Host{
		globals: {
			'x': num(2)
		}
	})!
	shared.call('read', [])
	assert shared.replay_capacity('read') == 0
	mut s := open_session(p, cfg, Host{})!
	s.call('read', [])
	mut alias := s
	alias.call('read', [])
	assert s.replay_capacity('read') == 0
	s.settle_replays('read', 1) or { return }
	assert false
}
