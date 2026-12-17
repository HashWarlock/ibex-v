module ibex

fn typed_result(source string) !string {
	program := compile(source, 'typed.js')!
	report := execute(program, Config{})
	assert report.ok, source + ': ' + report.error
	return report.result
}

fn test_typed_array_numeric_conversion() ! {
	assert typed_result('new Int8Array([128, 255, -129, 7.9, -3.9, Infinity]).join()')! == '-128,-1,127,7,-3,0'
	assert typed_result('new Uint8ClampedArray([NaN,-1,2.5,3.5,255,1000]).join()')! == '0,0,2,4,255,255'
	assert typed_result('new Int16Array([32768, -32769]).join()')! == '-32768,32767'
	assert typed_result('new Uint16Array([-1, 65537]).join()')! == '65535,1'
	assert typed_result('new Int32Array([2147483648,4294967295]).join()')! == '-2147483648,-1'
	assert typed_result('new Uint32Array([-1,4294967297]).join()')! == '4294967295,1'
	assert typed_result('
		const a = new Float32Array([1.25, -0.5, 16777217, NaN, -0]);
		const b = new Float64Array(a.length);
		b.set(a);
		b.join() + ":" + (1 / b.at(-1))
	')! == '1.25,-0.5,16777216,NaN,0:-Infinity'
}

fn test_typed_shared_views_and_bounds() ! {
	assert typed_result('
		const buf = new ArrayBuffer(12);
		const a = new Uint8Array(buf);
		const b = new Uint32Array(buf, 4, 2);
		b[0] = 0x1234ABCD;
		b[2] = 7;
		const bytes = a.subarray(4, 8);
		[bytes.buffer === buf, b.byteOffset, b.byteLength, b.length, b[2] === undefined,
		  a[8], bytes.join("-"), b.BYTES_PER_ELEMENT, Uint32Array.BYTES_PER_ELEMENT].join(":")
	')! == 'true:4:8:2:true:0:205-171-52-18:4:4'
	assert typed_result('
		const buf = new ArrayBuffer(4);
		[ArrayBuffer.isView(buf), ArrayBuffer.isView(new DataView(buf)),
		 ArrayBuffer.isView(new Int8Array(0)), ArrayBuffer.isView([])].join()
	')! == 'false,true,true,false'
}

fn test_typed_set_overlapping_and_slices() ! {
	assert typed_result('
		const a = new Uint16Array([10,20,30,40,50]);
		const part = a.subarray(1,-1);
		a.set(part, 2);
		const copy = a.slice(1);
		const cloned = new Uint16Array(a.buffer.slice(2));
		part.set([99], 1);
		[a.join(), copy.join(), cloned.join(), part.byteOffset].join(":")
	')! == '10,20,99,30,40:20,20,30,40:20,20,30,40:2'
	assert typed_result('
		const a = new Uint8Array([10,20,30,40,0,0,0,0]);
		const b = new Uint16Array(a.buffer);
		b.set(a.subarray(0,4));
		b.fill(7,-1).join()
	')! == '10,20,30,7'
	assert typed_result('const a = new Int16Array([65535,2]); const b = new Uint8Array(a); a[0] = 0; b.join()')! == '255,2'
}

fn test_data_view_unaligned_and_both_byte_orders() ! {
	assert typed_result('
		const d = new DataView(new ArrayBuffer(24), 1, 21);
		d.setInt8(0,-1);
		d.setUint16(1, 0x1234);
		d.setInt16(3,-300,true);
		d.setUint32(5, 0x89abcdef,true);
		d.setFloat32(9,1.5);
		d.setFloat64(13,-2.25,true);
		[d.byteOffset, d.byteLength, d.getInt8(0), d.getUint8(0),
		 d.getUint16(1,true), d.getInt16(3,true), d.getUint32(5,true),
		 d.getInt32(5,true), d.getFloat32(9), d.getFloat64(13,true)].join()
	')! == '1,21,-1,255,13330,-300,2309737967,-1985229329,1.5,-2.25'
}

fn test_typed_invalid_offsets_and_limits() ! {
	for source in ['new ArrayBuffer(-2)', 'new Uint16Array(new ArrayBuffer(5))',
		'new Float32Array(new ArrayBuffer(12), 1)', 'new Uint32Array(new ArrayBuffer(4), 0, 2)',
		'new Float64Array(1e30)', 'new Int8Array({length: Infinity})', 'new Uint8Array(2).set([1,2],1)',
		'new DataView(new ArrayBuffer(4),1,4)', 'new DataView(new ArrayBuffer(8),1).getFloat64(0)',
		'new DataView(new ArrayBuffer(4)).setUint8(-1,1)', 'new DataView([])', 'Uint8Array(1)'] {
		report := execute(compile(source, 'bounds.js')!, Config{})
		assert !report.ok, source
		assert report.error.contains('RangeError') || report.error.contains('TypeError'), report.error
	}
	large := execute(compile('new Float64Array(200000)', 'bounds.js')!, Config{ max_heap_mb: 1 })
	assert large.exit_code == 5
	fill := execute(compile('new Uint8Array(2000).fill(1)', 'bounds.js')!, Config{ fuel: 100 })
	assert fill.exit_code == 3
}

fn test_typed_session_checkpoint_keeps_buffer_aliases() ! {
	program := compile('
		const view = new Uint8Array([1,2,3]).subarray(1);
		const second = new DataView(view.buffer);
		function advance() { view[0] += 1; return second.getUint8(1); }
	', 'checkpoint.js')!
	mut session := open_session(program, Config{}, Host{})!
	checkpoint := session.checkpoint()
	assert session.call('advance', []).report.result == '3'
	assert session.call('advance', []).report.result == '4'
	session.restore(checkpoint)!
	assert session.call('advance', []).report.result == '3'
}

fn test_typed_callback_arguments_and_short_circuit() ! {
	assert typed_result('
		const a = new Int32Array([2, 5, 3]);
		let count = 0;
		const ok = a.every(function(value, index, source) {
			count++;
			return arguments.length === 3 && source === a && value === a[index] && value < this.max;
		}, {max: 4});
		[ok, count, a.some(v => v === 3), a.findIndex(v => v > 3), a.find(v => v === 2)].join()
	')! == 'false,2,true,1,2'
}

fn test_typed_bigint_width_endianness_and_conversion() ! {
	assert typed_result('
		const a = new BigUint64Array([-1n, 1n << 63n, (1n << 64n) + 7n]);
		const b = new BigInt64Array(a.buffer);
		const d = new DataView(a.buffer);
		const before = b.join();
		d.setBigInt64(0, {valueOf(){return -2n;}}, true);
		d.setBigUint64(16, 0x0123456789abcdefn);
		[before, a[0], b[0], d.getBigUint64(16).toString(16), d.getBigInt64(0, true),
		[...b.entries()].map(([i,v]) => i + ":" + v).join("|")].join(";")
	')! == '-1,-9223372036854775808,7;18446744073709551614;-2;123456789abcdef;-2;0:-2|1:-9223372036854775808|2:-1167088121787636991'
	for source in ['new BigInt64Array(1).fill(0)', 'new Int32Array([1n])',
		'new BigInt64Array(new Uint8Array(0))', 'new DataView(new ArrayBuffer(8)).setBigUint64(0, 3)',
		'new BigInt64Array([1n, 2n]).sort((x, y) => x - y)'] {
		report := execute(compile(source, 'bigint.js')!, Config{})
		assert !report.ok && report.error.contains('TypeError'), source + ' ' + report.error
	}
}

fn test_typed_sort_numeric_stable_and_copy() ! {
	assert typed_result('
		const a = new BigInt64Array([4n,-10n,2n,-3n]);
		const b = a.toSorted((x, y) => x < y ? 1 : x > y ? -1 : 0);
		const c = new BigUint64Array([-1n,0n,9007199254740993n,9007199254740992n]);
		const d = new Float64Array([NaN, 11, -3, 2, 0, -0, NaN]).sort();
		const stable = new Int32Array([31, 20, 11, 40]).sort((x,y) => x % 10 - y % 10);
		[a.join(),b.join(),a.sort() === a,a.join(),c.sort().join(),d.join(),1/d[1],stable.join()].join(";")
	')! == '4,-10,2,-3;4,2,-3,-10;true;-10,-3,2,4;0,9007199254740992,9007199254740993,18446744073709551615;-3,0,0,2,11,NaN,NaN;-Infinity;20,40,31,11'
}

fn test_typed_resizable_buffer_species_and_transfer() ! {
	assert typed_result('
		const ab = new ArrayBuffer(8, {maxByteLength:16});
		const a = new Uint16Array(ab,2);
		const fixed = new Uint16Array(ab,2,2);
		const d = new DataView(ab,2);
		a.set([5,6,7]);
		let arity = "";
		a.constructor = {[Symbol.species]:function(){
			arity += arguments.length;
			return new Uint16Array(...arguments);
		}};
		const moving = a.subarray(1);
		const bounded = a.subarray(1,3);
		ab.resize(4);
		const small = [a.join(), fixed.length, fixed.byteOffset, d.byteLength, moving.length, bounded.length];
		ab.resize(12);
		const grown = [fixed.join(),a.length,moving.length,bounded.length,d.byteLength];
		const copy = ab.transfer(8);
		let invalid = false;
		try { d.getUint8(0); } catch (e) { invalid = e instanceof TypeError; }
		[arity, small.join(), grown.join(), ab.detached, ab.byteLength, a.length, invalid,
		new Uint16Array(copy).join(), copy.maxByteLength, copy.transferToFixedLength().resizable].join(";")
	')! == '23;5,0,0,2,0,0;5,0,5,4,2,10;true;0;0;true;0,5,0,0;16;false'
	assert typed_result('
		let out = "";
		try { new Uint8Array({length:2 ** 53}); } catch (e) { out += e instanceof RangeError; }
		try { new ArrayBuffer(2, {maxByteLength:1}); } catch (e) { out += e instanceof RangeError; }
		out
	')! == 'truetrue'
}

fn test_typed_restoring_detached_checkpoint() ! {
	program := compile('
		const a = new Uint8Array([4,5,6]);
		function move() {return new Uint8Array(a.buffer.transfer()).join();}
		function size() {return a.length;}
	', 'transfer.js')!
	mut session := open_session(program, Config{}, Host{})!
	checkpoint := session.checkpoint()
	assert session.call('move', []).report.result == '4,5,6'
	assert session.call('size', []).report.result == '0'
	session.restore(checkpoint)!
	assert session.call('size', []).report.result == '3'
	assert session.call('move', []).report.result == '4,5,6'
}

fn test_typed_revalidates_after_conversions() ! {
	assert typed_result('
		const view = new DataView(new ArrayBuffer(8));
		view.setInt16({ valueOf() { return 3; } }, 55);
		const length = { valueOf(){return 6;} };
		const ab = new ArrayBuffer(length, {maxByteLength: 8});
		const offset = {valueOf() {ab.resize(8); return 6;}};
		[view.getInt16(3), new Uint16Array(ab,offset).length].join()
	')! == '55,1'
	for source in [
		'const a=new Uint8Array(4); a.fill({valueOf(){a.buffer.transfer();return 0;}})',
		'const a=new Uint8Array(4); a.set(a,{valueOf(){a.buffer.transfer();return 0;}})',
		'const b=new ArrayBuffer(4); new Uint16Array(b,{valueOf(){b.transfer();return 0;}})',
		'const b=new ArrayBuffer(4); new DataView(b).setInt8(0,{valueOf(){b.transfer();return 1;}})',
		'const b=new ArrayBuffer(4); b.transfer({valueOf(){b.transfer();return 0;}})',
	] {
		report := execute(compile(source, 'typed-coercion.js')!, Config{})
		assert !report.ok && report.error.contains('TypeError'), source + ' ' + report.error
	}
}
