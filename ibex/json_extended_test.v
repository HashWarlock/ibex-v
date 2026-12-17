module ibex

fn check_json_script(source string, expected string) ! {
	report := execute(compile(source, 'hooks.js')!, Config{})
	assert report.ok, report.error
	assert report.result == expected, source
}

fn test_json_stringify_property_lists_and_indentation() ! {
	check_json_script('JSON.stringify({a:1, b:[{a:2, b:3, c:4}], "1":5}, ["b",1,"a","1",true,null])',
		'{"b":[{"b":3,"a":2}],"1":5,"a":1}')!
	check_json_script('JSON.stringify({z:1,"10":10,"3":3,"01":0})', '{"3":3,"10":10,"z":1,"01":0}')!
	check_json_script('JSON.stringify([{x:2}, 3], [])', '[{},3]')!
	check_json_script('JSON.stringify({a:[1,{}], b:[]}, null, 2.9)', '{\n  "a": [\n    1,\n    {}\n  ],\n  "b": []\n}')!
	check_json_script('JSON.stringify([1], undefined, Infinity)', '[\n          1\n]')!
	check_json_script('JSON.stringify([2], null, "123456789012")', '[\n12345678902\n]')!
}

fn test_json_replacer_and_to_json_order() ! {
	check_json_script('JSON.stringify(undefined, (key,v) => key === "" ? 5 : v)', '5')!
	check_json_script('JSON.stringify({x:1,y:[2,3]}, (k,v) => k === "x" || k === "0" ? undefined : v)', '{"y":[null,3]}')!
	check_json_script('const a = {n:4, toJSON:function(key){return this.n + key}}; JSON.stringify({x:a}, (k,v)=>k==="x"?v+"!":v)', '{"x":"4x!"}')!
	check_json_script('const a = {n:1}; a.self = a; JSON.stringify(a, (k,v) => k==="self" ? undefined : v)', '{"n":1}')!
	check_json_script('JSON.stringify({a:1,b:2},function(k,v){if(k==="a"){this.b=4; this.c=5;} return v;})', '{"a":1,"b":4}')!
	check_json_script('const xs = [1,2]; JSON.stringify(xs, (k,v) => { if(k==="0") xs.pop(); return v; })', '[1,null]')!
}

fn test_json_parse_reviver_postorder_and_deletion() ! {
	check_json_script(r'let order=[]; const a=JSON.parse("{\"x\":[1,2],\"y\":3}",function(k,v){ order.push(k); if(k==="0")this[1]=4; return k==="y"?undefined:v; }); JSON.stringify([a,order])',
		'[{"x":[1,4]},["0","1","x","y",""]]')!
	check_json_script('JSON.parse("4", function(k,v){return this[k]+v})', '8')!
	check_json_script('JSON.parse("null", (k,v)=>undefined)', 'undefined')!
	check_json_script('JSON.stringify(JSON.parse("[3,4]", (k,v)=>k==="0"?undefined:v))', '[null,4]')!
	check_json_script('JSON.parse("true", 23)', 'true')!
}

fn test_json_hooks_propagate_errors_and_budgets() ! {
	for src in ['JSON.parse("1", (k,v)=>{throw "bad"})', 'JSON.stringify([1],(k,v)=>{throw "bad"})',
		'JSON.stringify({toJSON:()=>{throw "bad"}})'] {
		result := execute(compile(src, 'hooks.js')!, Config{})
		assert !result.ok && result.error.contains('bad'), result.error
	}
	loop := compile('JSON.stringify([1], (k,v)=>{while(true){} })', 'loop.js')!
	assert execute(loop, Config{ fuel: 100 }).exit_code == 3
	mut vm := Machine{ root: &Scope{}, remaining: 4096 }
	mut value := num(0)
	for _ in 0 .. 32 { value = array_value([value]) }
	vm.json_method('JSON.stringify', [value, null_value(), num(10)]) or {
		assert vm.exit_code == 5
		return
	}
	assert false
}

fn test_json_number_syntax_and_binary64_range() ! {
	check_json_script('JSON.parse("1e400")', 'Infinity')!
	check_json_script('JSON.parse("-1e400")', '-Infinity')!
	check_json_script('1 / JSON.parse("-0")', '-Infinity')!
	check_json_script('JSON.stringify(JSON.parse("[null, true, false, 1e400]"))', '[null,true,false,null]')!
	check_json_script('const a = JSON.parse("[1,2]", (k,v)=>k==="0"?undefined:v); 0 in a', 'false')!
}

fn test_json_property_descriptors_and_inherited_names() ! {
	check_json_script('JSON.stringify([new Number(3), new String("hi"), new Boolean(false)])', '[3,"hi",false]')!
	check_json_script('JSON.stringify(new Proxy([1,2],{}))', '[1,2]')!
	check_json_script('const a=Object.create({z:2}); a.x=1; Object.defineProperty(a,"y",{value:3}); JSON.stringify(a)', '{"x":1}')!
	check_json_script('const a=Object.create({z:2}); Object.defineProperty(a,"y",{value:3}); JSON.stringify(a, ["z","y"])', '{"z":2,"y":3}')!
}

fn test_json_lone_surrogates_and_invalid_utf8() ! {
	mut vm := Machine{ root: &Scope{}, remaining: 1_000_000 }
	raw := r'{"\ud834":"a\n\udc00","x":"\ud83d\ude80","y":"\ud800\u0041"}'
	value := vm.json_method('JSON.parse', [text(raw)])!
	assert value.field(wtf8_scalar(0xd834)).s == 'a\n' + wtf8_scalar(0xdc00)
	assert vm.json_method('JSON.stringify', [value])!.s == r'{"\ud834":"a\n\udc00","x":"🚀","y":"\ud800A"}'
	for method in ['JSON.parse', 'JSON.stringify'] {
		vm.json_method(method, [text('"' + [u8(255)].bytestr() + '"')]) or { continue }
		assert false, method
	}
}

fn test_json_rejects_nonstandard_syntax() ! {
	mut vm := Machine{ root: &Scope{}, remaining: 1_000_000 }
	for invalid in ['.1', '+1', '-', '1.', '00', '-03', '2e-', '2e', 'Infinity', 'trueX', '[1,]',
		'{"x":01}', r'"\u000g"', r'"\x20"', 'null\v', '\ufeff[]', '["x" "y"]'] {
		vm.json_method('JSON.parse', [text(invalid)]) or { continue }
		assert false, invalid
	}
}
