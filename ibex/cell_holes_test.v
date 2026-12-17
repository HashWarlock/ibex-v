module ibex

fn test_dense_cells_never_allocate_holes_on_reads_or_overwrites() ! {
	array := array_value([num(1), Value{}, num(3)])
	assert isnil(array.obj.holes)
	assert !array.obj.is_hole(1)
	assert isnil(array.obj.holes)
	source := 'a[0] = 2; a.copyWithin(1, 0, 1); a.reverse(); a.fill(0); a.pop();
		const b = a.slice().concat([2, 3]); b.splice(1, 1, 5); b.map(n => n + 1);'
	out := execute_with_host(compile(source, 'dense.js')!, Config{}, Host{
		globals: {
			'a': array
		}
	})
	assert out.report.ok, out.report.error
	assert out.value.kind == .array && out.report.result == '1,6,3,4'
	assert isnil(array.obj.holes) && isnil(out.value.obj.holes)
}

fn test_hole_lifetime_and_checkpoint_restore() ! {
	array := array_value([num(1), Value{}, num(3)])
	source := '
		function cut() { delete a[1]; return 1 in a; }
		function fill() { a[1] = undefined; return 1 in a; }
		function trim() { a.length = 10; a.length = 1; return a.length; }
		function keys() { return Object.keys(a).join(); }
	'
	mut s := open_session(compile(source, 'sparse.js')!, Config{}, Host{
		globals: {
			'a': array
		}
	})!
	dense := s.checkpoint()
	assert s.call('cut', []).report.result == 'false'
	assert array.obj.is_hole(1)
	sparse := s.checkpoint()
	for _ in 0 .. 2 {
		assert s.call('fill', []).report.result == 'true'
		assert isnil(array.obj.holes)
		s.restore(sparse)!
		assert array.obj.is_hole(1)
		assert s.call('keys', []).report.result == '0,2'
	}
	assert s.call('trim', []).report.result == '1'
	assert isnil(array.obj.holes)
	s.restore(sparse)!
	assert array.obj.is_hole(1)
	s.restore(dense)!
	assert isnil(array.obj.holes)
	assert s.call('keys', []).report.result == '0,1,2'
}

fn test_splice_and_concat_preserve_independent_slot_maps() ! {
	r := execute(compile('
		const a = [1,,3,4];
		a.copyWithin(2,0,2);
		a.shift(); a.unshift(0,1); a.reverse();
		const deleted = a.splice(1,2,"x");
		const b = a.concat(deleted);
		const sliced = b.slice(4);
		a.fill(9); deleted.fill(8); sliced.fill(7);
		[Object.keys(b).join(), b.join(), Object.keys(sliced).join()].join("|");
	', 'sparse-copy.js')!, Config{})
	assert r.ok, r.error
	assert r.result == '1,2,3,4|,x,1,0,1,|0,1'
}
