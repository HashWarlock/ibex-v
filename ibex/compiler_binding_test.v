module ibex

fn test_nested_destructuring_bindings() ! {
	cases := {
		'function f(Array, [x]) { return x; } f(null,[8]);':                                                                                                       '8'
		'const {x, y: other, missing: z=5} = {x:1,y:2}; x+other+z;':                                                                                               '8'
		'const {default: name, "a-b": n} = {default:"A","a-b":3}; name+n;':                                                                                        'A3'
		'let [a,,b=4] = [2,7]; b += a; b;':                                                                                                                        '6'
		'const [a, ...tail]: number[] = [2,3,4]; tail.push(a); tail.join(",");':                                                                                   '3,4,2'
		'const [a, ...tail] = "ab💫"; tail.join(":");':                                                                                                            'b:💫'
		'const [,,...rest] = [1]; rest.length;':                                                                                                                   '0'
		'const {a:{b = 3}={}, c:[d=2]=[]} = {}; b+d;':                                                                                                             '5'
		'const {n: [x,{y}]}: {n:[number,{y:number}]} = {n:[1,{y:4}]}; x+y;':                                                                                       '5'
		'let hits=0;const [x=++hits,y=++hits,z=++hits]=[null,undefined,0]; x===null && y===1 && z===0 && hits===1;':                                               'true'
		'const a = [1,2], [first, ...rest] = a; rest[0]=4; a[1];':                                                                                                 '2'
		'let n=0; const source=()=>({x:++n});const {x, y=x+1}=source();n+x+y;':                                                                                    '4'
		'const log=[];function get(){log.push("rhs");return {x:41}} function key(){log.push("key");return "x"} const {[key()]:a,b=a+1} = get(); log.join(":")+b;': 'rhs:key42'
		'const f=({x: n=5, y=n+1}: {x?:number,y?:number} = {}, [z] = [y])=>n+z; f();':                                                                             '11'
		'function point([x, y]: [number,number], k=x) {return k*y} point([6,7]);':                                                                                 '42'
		'const f=([{x}]: {x:number}[])=>()=>++x; const g=f([{x:4}]);g()+g();':                                                                                     '11'
		'const rows = [{id:1},{id:2}]; rows.map(({id})=>id*2).join(",");':                                                                                         '2,4'
		'const fs=[]; for(const [a, b=2] of [[1],[3,4]]) {fs.push(()=>a+b)} fs[0]() + fs[1]();':                                                                   '10'
		'let n=0;for (let {x} of [{x:1},{x:2},{x:3}]) {if(x===1)continue;n+=x}n;':                                                                                 '5'
		'let out=[]; for(let [i,n]=[0,3];i<n;i++) out.push(()=>i); out[0]()+out[2]();':                                                                            '2'
	}
	for source, expected in cases {
		program := compile(source, 'pattern.ts')!
		report := execute(decode(encode(program)!)!, Config{})
		assert report.ok, '${source}: ${report.error}'
		assert report.result == expected, '${source}: ${report.result}'
	}
}

fn test_binding_errors() ! {
	for source in [
		'const [a] = {};',
		'const [a] = {0: 1, length: 1};',
		'const {} = null;',
		'const [[n]] = [4];',
		'function f({x}){return x} f();',
		'const {x} = {x:1}; x++;',
		'for(const value of 123) { value; }',
	] {
		p := compile(source, 'pattern.ts')!
		verify(p)!
		report := execute(p, Config{})
		assert !report.ok, source
		assert report.error.contains('TypeError'), report.error
	}
	for source in [
		'let [a];',
		'const {a, b:a} = {};',
		'let {x:,y} = {};',
		'let [a,...b,c] = [];',
		'let [a,...b=1] = [];',
		'let {a,...rest,b} = {};',
		'const {[x]} = {};',
		'const [{foo}] =;',
		'function f([x],x){}',
		'let x; [x] += [1];',
		'let {a = } = {};',
	] {
		compile(source, 'bad.ts') or {
			assert err.msg().starts_with('bad.ts:')
			continue
		}
		assert false, 'unexpectedly compiled: ${source}'
	}
}
