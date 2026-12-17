module ibex

fn check_builtin_result(script string, expected string) ! {
	report := execute(compile(script, 'builtin.js')!, Config{})
	assert report.ok, script + ' ' + report.error
	assert report.result == expected, script
}

fn test_array_from_and_sparse_slots() ! {
	check_builtin_result('Array.from({length:3,1:4}, (x,i)=>(x??0)+i).join(":")', '0:5:2')!
	check_builtin_result('Array.from("A🐐B", (x,i)=>x+i).join("/")', 'A0/🐐1/B2')!
	check_builtin_result('const a=Array(4); a[2]=3; a[3]=4; a.reduce((x,y)=>x+y)', '7')!
	check_builtin_result('const a=Array(3); a[1]=undefined; Object.keys(a.map(x=>1)).join(",")', '1')!
	check_builtin_result('const a=Array(4); a[0]=8; a[3]=9; a.copyWithin(2,0,2); Object.keys(a).join(",")', '0,2')!
	check_builtin_result('const a=Array(4);a[2]=1; a.reverse(); a.unshift(2); Object.keys(a).join(",")', '0,2')!
	check_builtin_result('const a=[1,2,3]; a.length=1; a.length=3; Object.keys(a).join(",")', '0')!
	check_builtin_result('Array(2).includes(undefined) && Array(2).indexOf(undefined)===-1', 'true')!
}

fn test_array_copying_and_flattening() ! {
	check_builtin_result('const a=[3,1,2]; const b=a.toSorted((x,y)=>x-y).with(-2,8); [a.join(),b.join()].join("|")', '3,1,2|1,8,3')!
	check_builtin_result('const a=[3,2,1]; a.toSpliced(1,1,4,5).toReversed().join() + ":" + a.join()', '1,5,4,3:3,2,1')!
	check_builtin_result('const a=[1,2,3];const b=a.splice(-2,1,9,10);a.join()+"|"+b.join()', '1,9,10,3|2')!
	check_builtin_result('const a=[1,2,3]; a.splice(); a.join()', '1,2,3')!
	check_builtin_result('const a=[1,2,3]; a.splice(1); a.join()', '1')!
	check_builtin_result('JSON.stringify([0,[1,[2]],Array(2)].flat(1))', '[0,1,[2]]')!
	check_builtin_result('JSON.stringify([1,2].flatMap(x=>[x,[x+1]]))', '[1,[2],2,[3]]')!
	check_builtin_result('const a=[1,2,3,4]; a.copyWithin(1,0,-1).join(",")', '1,1,2,3')!
}

fn test_object_properties_descriptors_and_prototypes() ! {
	check_builtin_result('const p={x:3}; const c=Object.create(p); c.y=2; Object.keys(c).join()+":"+c.x+":"+Object.hasOwn(c,"x")', 'y:3:false')!
	check_builtin_result('const d=Object.create(null); d.__proto__=3; Object.hasOwn(d,"__proto__") && Object.getPrototypeOf(d)===null', 'true')!
	check_builtin_result('const d=Object.defineProperty({},"secret",{value:2}); Object.keys(d).length+":"+Object.getOwnPropertyDescriptor(d,"secret").writable', '0:false')!
	check_builtin_result('const d={}; Object.defineProperty(d,"a",{get(){return this.b+1},set(x){this.b=x*2}}); const c=Object.create(d); c.a=5; c.a', '11')!
	check_builtin_result('const d={};Object.defineProperties(d,{z:{value:42,enumerable:true}}); Object.getOwnPropertyDescriptors(d).z.value', '42')!
	check_builtin_result('const d=Object.seal({x:4}); d.x=5; [Object.isSealed(d),Object.isFrozen(d),Reflect.deleteProperty(d,"x"),d.x].join()', 'true,false,false,5')!
	check_builtin_result('const d=Object.freeze({x:4}); [Object.isSealed(d),Object.isFrozen(d),Reflect.set(d,"x",1),d.x].join()', 'true,true,false,4')!
	check_builtin_result('const a={};const b=Object.create(a); Reflect.setPrototypeOf(a,b)', 'false')!
	check_builtin_result('Object.is(NaN,NaN)&&!Object.is(-0,0)&&Object.is(undefined,undefined)', 'true')!
}

fn test_object_enumeration_and_grouping() ! {
	check_builtin_result('const d={a:1,"4294967295":2,"4294967294":3,"02":4,"2":5}; Object.keys(d).join()', '2,4294967294,a,4294967295,02')!
	check_builtin_result('const d=Object.assign({a:2},null,{a:4,b:3}); Object.fromEntries(Object.entries(d)).a', '4')!
	check_builtin_result('Object.values("aé").join("|")', 'a|é')!
	check_builtin_result('const g=Object.groupBy([1,2,3],(x,i)=>i%2);g[0].join()+":"+Object.getPrototypeOf(g)', '1,3:null')!
	check_builtin_result('const d={a:1}; Reflect.set(d,"b",2); Reflect.deleteProperty(d,"a");Reflect.ownKeys(d).join()+":"+Reflect.get(d,"b")', 'b:2')!
}

fn test_unicode_padding_and_replacement() ! {
	check_builtin_result('const s="😀"; [s.charAt(0),s[1],s.slice(0,1),s.substring(1),s.split("")[0]].map(x=>x.charCodeAt(0)).join()', '55357,56832,55357,56832,55357')!
	check_builtin_result('const s="😀";s[0]+s[1]===s && s.split("").length===2 && Object.keys(s).length===2', 'true')!
	check_builtin_result('"a".padStart(2,"😀").charCodeAt(0)', '55357')!
	check_builtin_result('const s=String.fromCodePoint(0x1F600); [s.length,s.charCodeAt(0),s.charCodeAt(1),s.codePointAt(0),s.codePointAt(1)].join()', '2,55357,56832,128512,56832')!
	check_builtin_result('String.fromCharCode(65,0xd83d,0xde00,66)', 'A😀B')!
	check_builtin_result('"x".padStart(4,"ab").padEnd(6,"🐐")', 'abax🐐')!
	check_builtin_result('"café".toUpperCase().concat(" ","ß".toUpperCase())', 'CAFÉ SS')!
	check_builtin_result('"\u00a0abc\ufeff".trim()', 'abc')!
	check_builtin_result('"ab".replaceAll("","-")', '-a-b-')!
	check_builtin_result('"a:a".replaceAll("a",(match,i)=>match+i)', 'a0:a2')!
	check_builtin_result(r'"abc".replace("b","$$-$&-$1")', r'a$-b-$1c')!
}

fn test_precision_and_math() ! {
	check_builtin_result('[(1.005).toFixed(2),(1.125).toFixed(2),(-2.5).toFixed(0),(-0.1).toFixed()].join()', '1.00,1.13,-3,-0')!
	check_builtin_result('[(9.99).toPrecision(2),(1e-7).toPrecision(3),(0.01).toExponential()].join()', '10,1.00e-7,1e-2')!
	check_builtin_result('Number.MIN_VALUE.toExponential(4)', '4.9407e-324')!
	check_builtin_result('Number.MAX_VALUE.toPrecision(4)', '1.798e+308')!
	check_builtin_result('[Math.acosh(1),Math.asinh(0),Math.atanh(1),Math.log1p(-1),Math.expm1(-Infinity)].join()', '0,0,Infinity,-Infinity,-1')!
	check_builtin_result('[Math.sinh(0),Math.cosh(0),Math.tanh(Infinity),1/Math.tanh(-0)].join()', '0,1,1,-Infinity')!
}

fn test_extended_builtin_errors_and_budgets() ! {
	for expr in ['Array(-1)', 'Array(0.5)', 'Array.from(null)', 'Array.from([1],false)', '[1].with(1,3)',
		'Object.fromEntries([1])', 'Object.create(3)', 'Object.defineProperty({},"x",{get:3})',
		'const a={};Object.setPrototypeOf(a,a)', 'const a=[];a.push(a);a.flat(Infinity)',
		'String.fromCodePoint(1e10)', '(1).toFixed(101)', '(0).toPrecision(0)'] {
		report := execute(compile(expr, 'invalid.js')!, Config{})
		assert report.exit_code == 1, expr
	}
	for expr in ['Array(50000)', 'Array.from({length:50000})', '"A".padStart(1e300)',
		'"a".repeat(2000).replaceAll("a","b".repeat(1000))'] {
		report := execute(compile(expr, 'budget.js')!, Config{ max_heap_mb: 1 })
		assert report.exit_code == 5, expr
	}
}

fn test_uri_encoding_decoding_and_malformed_sequences() ! {
	check_builtin_result('encodeURIComponent("a b🐐/+#")', 'a%20b%F0%9F%90%90%2F%2B%23')!
	check_builtin_result('decodeURIComponent("a%20b%F0%9F%90%90%2F%2B%23")', 'a b🐐/+#')!
	check_builtin_result('encodeURI("https://x/a b?q=1#h")', 'https://x/a%20b?q=1#h')!
	check_builtin_result('decodeURI("%2f%3F%23%20x")', '%2f%3F%23 x')!
	for raw in ['%', '%Q0', '%C0%AF', '%ED%A0%80', '%E0%A4%A'] {
		check_builtin_result('let ok=false;try {decodeURIComponent("' + raw + '")} catch(e){ok=e instanceof URIError}ok', 'true')!
	}
}

fn test_clone_graph_aliases_holes_and_typed_arrays() ! {
	check_builtin_result('const c={n:1};const a=[c,c];a.push(a);const b=structuredClone(a);b[0].n=2;b[0]===b[1]&&b[2]===b&&c.n===1', 'true')!
	check_builtin_result('const a=Array(4);a[1]=undefined;a[3]=3;const b=structuredClone(a);b.length+":"+Object.keys(b).join()', '4:1,3')!
	check_builtin_result('const k={};const c=structuredClone({k,map:new Map([[k,k]]),set:new Set([k])});c.map.get(c.k)===c.k&&c.set.has(c.k)&&!c.set.has(k)', 'true')!
	check_builtin_result('const a=new ArrayBuffer(4,{maxByteLength:8});const c=structuredClone({a,view:new Uint8Array(a)}); c.a.resize(8); c.view[0]=9; [a.byteLength,c.a.maxByteLength,c.view.length,c.a===c.view.buffer,new Uint8Array(a)[0]].join()', '4,8,8,true,0')!
	check_builtin_result('const r=/a/g; r.lastIndex=3;const c=structuredClone(r); c!==r && c.lastIndex===0 && c.test("a")', 'true')!
	for expr in ['structuredClone({bad:()=>1})', 'structuredClone(Symbol("x"))',
		'structuredClone(new WeakMap())', 'structuredClone(new Proxy({},{}))',
		'let a=[];for (let i=0;i<65;i++)a=[a];structuredClone(a)'] {
		report := execute(compile(expr, 'clone.js')!, Config{})
		assert report.exit_code == 1, expr
	}
}

fn test_prototype_intrinsics_and_primitive_boxes() ! {
	check_builtin_result('const s=new String("hi"); [s.toUpperCase(),Object.keys(s).join(),s.valueOf()].join("|")', 'HI|0,1|hi')!
	check_builtin_result('new Number(42)+5', '47')!
	check_builtin_result('Object(false).valueOf()', 'false')!
	check_builtin_result('const a=[1];Array.prototype.push.apply(a,[2,3]);a.join()', '1,2,3')!
	check_builtin_result('String.prototype.substr.call(12345,1,3)', '234')!
	check_builtin_result('Object.prototype.toString.call(undefined)+Object.prototype.toString.call(null)', '[object Undefined][object Null]')!
	check_builtin_result('const k=Symbol();const c=Object.assign({},{[k]:4});c[k]', '4')!
	check_builtin_result('const d=Object.create({value:77,enumerable:true});const t=Object.defineProperty({},"a",d);Object.values(t).join()', '77')!
	check_builtin_result('const a={get a(){delete this.b;return 1},b:2,c:3};Object.values(a).join()', '1,3')!
	check_builtin_result('let ok=false;try {Object.prototype.foo=1} catch(e){ok=e instanceof TypeError}ok', 'true')!
	check_builtin_result('let ok=false;try {[].reduce((x,y)=>x+y)} catch(e){ok=e instanceof TypeError}ok', 'true')!
	check_builtin_result('const a=[{toString(){return "a"}},{toString(){return "b"}}];a.join("-")', 'a-b')!
}

fn test_sparse_high_keys_and_array_subclasses() ! {
	check_builtin_result('const a=[]; a[4096]=6; [a].flat().length+":"+[].concat(a).length', '1:4097')!
	check_builtin_result('const a=[];a[4294967294]=3;const b=structuredClone(a); b.flat().join()+":"+b.length', '3:4294967295')!
	check_builtin_result('let a=[];a[4294967294]=8;a[2]=3;[a.length,a.at(-1),Object.keys(a).join(),4294967294 in a].join("|")', '4294967295|8|2,4294967294|true')!
	check_builtin_result('let a=[];a[65536]=7;a[1]=9;a.length=3;[a.length,a[1],a[65536],Object.keys(a)].join("|")', '3|9||1')!
	check_builtin_result('class Sub extends Array{first(){return this[0]}}const a=new Sub(2,3);const b=a.map(x=>x*2).filter(x=>x>2);b instanceof Sub && b.first()===4', 'true')!
}
