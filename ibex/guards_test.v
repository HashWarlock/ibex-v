module ibex

import math

// The verifier proves equal operand heights and lexical depths at a merge.
// It does not require every predecessor to have created the same bindings.
fn guard_reduction_equivalence(program Program, expected string) ! {
	verified := decode(encode(program)!)!
	checked := execute(verified, Config{ disable_memo: true, timeout_ms: 5000 })
	if checked.ok {
		assert checked.result == expected
	} else {
		assert checked.error == expected
	}
	fast := execute(verified, Config{})
	assert fast == checked, 'optimized=${fast} checked=${checked}'
}

fn test_reduction_discards_observation_when_rebind_changes_visible_slots() ! {
	// An extra binding shares the first counter scope. The update copies
	// only i, so later iterations must resolve the unshadowed outer name.
	for shadow, source in {
		'y': 'let s=100, y=10; for(let i=0;i<4;i++){const x=y;s+=x;} s'
		's': 'const s=100; for(let i=0;i<4;i++){const x=2;s+=x;} s'
	} {
		mut p := compile(source, 'shadow.vib')!
		mut start := 0
		for pc, ins in p.functions[0].code {
			if ins.op == .enter {
				start = pc + 1
				break
			}
		}
		assert start > 0
		p.functions[0].code.insert(start, [
			Instruction{.number, 0, '3', 1},
			Instruction{.bind, 0, shadow, 1},
		])
		for mut ins in p.functions[0].code {
			if ins.op in [.jump, .jump_false, .jump_true] && ins.a >= start { ins.a += 2 }
		}
		guard_reduction_equivalence(p, if shadow == 's' {
			'TypeError: assignment to constant s'
		} else {
			'133'
		})!
	}
}

fn test_reduction_cannot_train_on_taken_exit_branch() ! {
	// The first loop condition is false. On that exit only, reset i and
	// enter the middle of the body with 3 instead of the ordinary term 2.
	// The four additions must produce 3 + 2 + 2 + 2, preserving fuel too.
	mut p := compile('let s=0;for(let i=5;i<4;i++){const x=2;s+=x;}s', 'branch.vib')!
	mut end := 0
	for ins in p.functions[0].code {
		if ins.op == .jump_false {
			end = ins.a
			break
		}
	}
	assert end > 5 && p.functions[0].code[end - 5].op == .binary
	p.functions[0].code.insert(end, [
		Instruction{.lookup, 0, 'i', 1},
		Instruction{.number, 0, '5', 1},
		Instruction{.binary, 0, '===', 1},
		Instruction{.jump_false, end + 11, '', 1},
		Instruction{.number, 0, '0', 1},
		Instruction{.store, 0, 'i', 1},
		Instruction{.drop, 0, '', 1},
		Instruction{.enter, 0, '', 1},
		Instruction{.lookup, 0, 's', 1},
		Instruction{.number, 0, '3', 1},
		Instruction{.jump, end - 5, '', 1},
	])
	guard_reduction_equivalence(p, '9')!
}

// A path hint is shared by many inputs. Switching the same call site between
// different dynamic branches must recheck the branch and division guards.
fn test_trace_matches_checked_dispatch_for_signed_zero_nan_and_division() ! {
	p := compile('
		function calculate(x) {
			if (x < 0) return Math.round(x);
			if (x) return 7 / x;
			return x * 2;
		}
	', 'paths.js')!
	mut fast := open_session(p, Config{ disable_memo: true }, Host{})!
	mut slow := open_session(p, Config{ disable_memo: true, timeout_ms: 5000 }, Host{})!
	for _ in 0 .. 8 {
		for x in [1.0, 2.0, 3.0, 4.0, -0.5, -0.25, -1.75, 0.0, math.copysign(0.0, -1.0), math.nan(),
			math.inf(1), math.inf(-1)] {
			a := fast.call('calculate', [num(x)])
			b := slow.call('calculate', [num(x)])
			assert a.report == b.report && b.report.ok
			assert fast.vm.remaining == slow.vm.remaining
			if !math.is_nan(b.value.n) {
				assert math.f64_bits(a.value.n) == math.f64_bits(b.value.n)
			}
		}
	}
	assert !isnil(fast.bank) && fast.bank.paths.len >= 3
	assert fast.vm.root.epoch < slow.vm.root.epoch
}
