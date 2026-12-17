module ibex

import math

fn test_json_nested_and_escaped() ! {
	mut vm := Machine{ root: &Scope{}, remaining: 1_000_000 }
	raw := r'{"z":true,"a":["λ\n\t\"\\",null,-1.23e2,{},[]],"key\u0020name":"\uD83D\uDE00"}'
	v := vm.json_method('JSON.parse', [text(raw)])!
	assert v.field('z').truthy()
	assert vm.json_method('JSON.parse', [text('{"_type":"Time"}')])!.field('_type').s == 'Time'
	assert vm.json_method('JSON.parse', [text('['.repeat(64) + ']'.repeat(64))])!.kind == .array
	assert v.field('a').at(1).kind == .null_value
	assert v.field('a').at(2).n == -123
	assert v.field('key name').s == '😀'
	assert vm.json_method('JSON.stringify', [v])!.s == r'{"z":true,"a":["λ\n\t\"\\",null,-123,{},[]],"key name":"😀"}'
	assert vm.json_method('JSON.parse', [null_value()])!.kind == .null_value
	assert vm.json_method('JSON.parse', [text('{"a":1,"a":2}')])!.field('a').n == 2
}

fn test_json_omissions_shared_objects_and_cycles() ! {
	mut vm := Machine{ root: &Scope{}, remaining: 1_000_000 }
	child := object({
		'x':       num(1)
		'skipped': Value{}
		'f':       native_fn('test')
	})
	arr := array_value([child, child, num(math.nan()), num(math.inf(1)), Value{}, native_fn('test')])
	assert vm.json_method('JSON.stringify', [arr])!.s == '[{"x":1},{"x":1},null,null,null,null]'
	assert vm.json_method('JSON.stringify', [])!.kind == .undefined
	vm.set_property(child, 'cycle', arr)!
	vm.json_method('JSON.stringify', [arr]) or {
		assert err.msg().contains('circular')
		return
	}
	assert false
}

fn test_json_invalid_inputs_and_depth() ! {
	mut vm := Machine{ root: &Scope{}, remaining: 1_000_000 }
	for raw in ['', ' ', 'NaN', '[1,]', '[1', '{}[]', 'true, false', '{}:1', 'null]', '01', r'"\z"',
		'"a\nb"', '{bad:1}', '['.repeat(65) + ']'.repeat(65)] {
		vm.json_method('JSON.parse', [text(raw)]) or { continue }
		assert false, raw
	}
	mut value := num(1)
	for _ in 0 .. 65 { value = array_value([value]) }
	vm.json_method('JSON.stringify', [value]) or {
		assert err.msg().contains('nesting')
		return
	}
	assert false
}

fn test_json_budget() {
	for method in ['JSON.parse', 'JSON.stringify'] {
		mut vm := Machine{ root: &Scope{}, remaining: 256 }
		vm.json_method(method, [text('[0,1,2,3,4,5,6,7,8,9]'.repeat(3))]) or {
			assert vm.exit_code == 5
			continue
		}
		assert false
	}
}

fn test_json_methods_from_guest_code() ! {
	source := 'const x = JSON.parse(\'{"data":[1,2],"active":false}\'); x.data.push(3); JSON.stringify(x);'
	report := execute(compile(source, 'json.js')!, Config{})
	assert report.ok, report.error
	assert report.result == '{"data":[1,2,3],"active":false}'
}
