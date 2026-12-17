module ibex

fn check_frontend(cases map[string]string) ! {
	for source, expected in cases {
		program := compile(source, 'language.ts')!
		report := execute(decode(encode(program)!)!, Config{})
		assert report.ok, '${source}: ${report.error}'
		assert report.result == expected, '${source}: got ${report.result}, expected ${expected}'
	}
}

fn test_constructor_receiver_and_argument_order() ! {
	check_frontend({
		'const o={x:3, read(){return ()=>this.x}}; o.read()();':                                                     '3'
		'let hits=0;const o={x:6,run(v){return this.x+v}};o[(++hits?"run":"")](hits);':                              '7'
		'let hits=0; const o={}; o.m?.(++hits);hits;':                                                               '0'
		'const o={x:5,f(){return this.x}};o.f?.() + o?.f();':                                                        '10'
		'function f(x){return ()=>arguments[0]+x};f(3)(100);':                                                       '6'
		'function Point(x,y){this.x=x;this.y=y} const p=new Point(...[2,4]);p instanceof Point && "x" in p && p.y;': '4'
		'const ns={Item:function(v){this.v=v}};new ns.Item(11).v;':                                                  '11'
		'const o={base:1,f(...values){return this.base+values.join("-")}};o.f(2,...[3],4);':                         '12-3-4'
	})!
}

fn test_spread_rest_and_assignment_patterns() ! {
	check_frontend({
		'let a=1,b=2; const rhs=[2,1];const same=([a,b]=rhs)===rhs; same && a*10+b;':       '21'
		'let value=0, other; ({k:value=3,...other}={p:4});value+other.p;':                  '7'
		'let n=0;const {[++n]:v,...rest}={1:2,x:3};[n,v,Object.keys(rest).join()].join();': '1,2,x'
		'function sum({x=1,...r},...xs:number[]){return x+r.y+xs.length} sum({y:4},1,2);':  '7'
		'const f=(x,...rest)=>rest.join(":"); f(0,...[1,2],3,...[4]);':                     '1:2:3:4'
		'const a=[1,2];const b=[...a];a[0]=4;b[0];':                                        '1'
		'const t={a:1}; const v={b:0,...t,a:2,...{b:3}}; v.a+v.b+t.a;':                     '6'
		'const xs=[1,,3];[0 in xs,1 in xs,xs.length].join();':                              'true,false,3'
		'let s=""; for (const key in {x:1,y:2}) { s+=key } s;':                             'xy'
		'const a=[1,2];let s=0;for (const x of a) { if(x===1)a.push(3);s+=x } s;':          '6'
	})!
}

fn test_classes_and_typescript() ! {
	check_frontend({
		'class Pair {x=3; y=this.x+1;constructor(private z:number){} total(){return this.x+this.y+this.z}} new Pair(2).total();':                                         '9'
		'class A {constructor(x){this.x=x} f(){return this.x}} class B extends A {f(){return super.f()+1}} const b=new B(8); b instanceof A && b instanceof B && b.f();': '9'
		'class A {static tag="X"; static label(){return this.tag}} class B extends A { static tag="Y"; } A.label()+B.label();':                                           'XY'
		'const C=class D{static n=1;static{this.n+=2} value(){return D.n}};new C().value();':                                                                             '3'
		'class F {get doubled(){return this.x*2} set doubled(v){this.x=v/2}} const o=new F();o.doubled=6;o.x+o.doubled;':                                                 '9'
		'const o={x:2,get y(){return this.x+1},set y(v){this.x=v-1}};o.y=6;o.x+o.y;':                                                                                     '11'
		'enum E {A, B=3,C} enum Str {Y="yes"} E[4]+Str.Y;':                                                                                                               'Cyes'
		'namespace N { const n=4; export function twice(x:number){return n+x} } N.twice(1);':                                                                             '5'
		'function f(x:string):string; function f(x:number):number; function f(x:any) {return x+x} f(3);':                                                                 '6'
		'function f(){const before=a;var a=3; if(true){var b=4}return before===undefined&&a+b} f();':                                                                     '7'
	})!
}

fn test_invalid_rest_and_constructor_syntax() {
	for source in ['function f(...xs,y){}', 'function f(...x=[]){}', 'function f(x,...x){}',
		'const {...{x}}={};', 'new ;', 'class C { constructor(){} constructor(){} }', 'obj.#x;'] {
		compile(source, 'bad.ts') or { continue }
		assert false, 'unexpectedly accepted ${source}'
	}
}

fn test_frontend_control_flow_and_private_fields() ! {
	check_frontend({
		'let x=0; for(let i=0;i<5;i++){switch(i){case 0:case 1:continue;case 2:x+=4;break;case 3:x+=8;default:x+=2;}}x;':                 '16'
		'let n=0;switch(2){case ++n:n=99;break;default:n*=2;case ++n:n+=5;case ++n:n+=1;}n;':                                             '8'
		'let count=0;const x={v:1};delete x[(count++, "v")];[count,"v" in x,delete null?.x].join();':                                     '1,false,true'
		'class Box { #v=2; i(){ return ++this.#v; } } const b=new Box();b.i()+Object.keys(b).length;':                                    '3'
		'class A {} class B extends A {constructor(){this.x=4;super()}} let n=0;try {new B()}catch(e){n=e instanceof ReferenceError} n;': 'true'
		'class A {constructor(x){this.x=x}}class B extends A {y=2;constructor(n){(()=>super(n))()}}const b=new B(3);b.x+b.y;':            '5'
		'let n=0;try{throw {x:5}}catch({x}){n=x}finally{n+=2} n;':                                                                        '7'
		'let s=0;try{try{throw 9}finally{s++}}catch(e){s+=e}s;':                                                                          '10'
		'function f(){try{return 4}finally{return 7}}f();':                                                                               '7'
		'let log="";function f(){try{try{return 3}finally{log+="a"}}finally{log+="b"}}f()+log;':                                          '3ab'
		'let n=0;for(let i=0;i<4;i++){try{if(i===1)continue;if(i===2)break;}finally{n+=3}}n;':                                            '9'
		'let n=0;for(const x of [2,3]) { try { if(x===2)continue;break; } finally { n+=x; } }n;':                                         '5'
		'const box={f(){return 42}}; box.f((box.f=()=>0,1));':                                                                            '42'
	})!
}

fn test_generator_finally_and_async_resume() ! {
	check_frontend({
		'function* g(){ const v=yield 2; return v+1 } const it=g(); it.next().value+it.next(3).value;': '6'
		'function* g(){try {yield 1}catch(e){yield e+1}}const it=g();it.next();it.throw(2).value;':     '3'
		'let t=0;function* g(){try{yield 1}finally{t++}}const it=g();it.next();it.return(4).value+t;':  '5'
		'let n=0;function* g(){try{yield 1;yield 2}finally{n++}}for(const x of g()){break}n;':          '1'
	})!
	source := 'const inc=async x=>(await Promise.resolve(x))+1; async function run(){try{const n=await inc(2); console.log(n)}finally{console.log("end")}} run();'
	program := decode(encode(compile(source, 'async.ts')!)!)!
	report := execute(program, Config{})
	assert report.ok, report.error
	assert report.logs == ['3', 'end']
}

fn test_template_identity_raw_strings_and_code_units() ! {
	check_frontend({
		r'function site(v){return (s=>s)`a${v}b`} const s=site(1);[s===site(2),s.join(":"),Object.isFrozen(s),Object.isFrozen(s.raw)].join();': 'true,a:b,true,true'
		r'((s)=>(t)=>s[0]+t[0])`x``y`;':                                                                                                        'xy'
		r'let n=0;const obj={x:3,f(s,a,b){return this.x+a+b+s.raw[0]}};obj.f`\n${++n}:${++n}`;':                                                r'6\n'
		r'((s)=>s[0]===undefined)`\u{}`;':                                                                                                      'true'
		r'const s="X\uD800\u0041\u{DFFF}";[s.length,s.charCodeAt(1),s.charCodeAt(3),s[2]].join();':                                             '4,55296,57343,A'
		r'const {"\uD800":x}={"\uD800":5};x;':                                                                                                  '5'
	})!
	for bad in [r'`\u{}`', r'obj?.tag`x`', r'(obj?.x)=3;', 'for await(const x of items){}'] {
		compile(bad, 'bad.ts') or { continue }
		assert false, 'unexpectedly accepted ${bad}'
	}
}

fn test_generic_classes_optional_calls_and_numeric_updates() ! {
	check_frontend({
		'interface Task {id:string} class Repo<T>{rows:T[]=[];add(t:T){this.rows.push(t)}}const repo=new Repo<Task>();repo.add({id:"X"});repo.rows[0].id;': 'X'
		'const o={x:3,f(){return this.x}};[(o?.f)?.(),(null?.f)?.()].join();':                                                                              '3,'
		'class A{f(){return this.x}}class B extends A{x=7;f(){return super.f?.()}}new B().f();':                                                            '7'
		'class A{static f(){return this.x}}class B extends A{static x=4;static f(){return super.f()}}B.f();':                                               '4'
		'class A {m(){Object.freeze(A.prototype);try {super.y=1}catch(e){return e instanceof TypeError}}}A.prototype.m();':                                 'true'
		'let x=1n;const y=x++;const z=++x;[typeof y,y,x,z].join();':                                                                                        'bigint,1,3,3'
		'const a={v:"4"};const b=a.v--;[typeof b,b,a.v].join();':                                                                                           'number,4,3'
	})!
}

fn test_async_generator_and_for_await() ! {
	source := 'async function* numbers(){yield await Promise.resolve(2);yield 3}async function run(){let total=0;for await(const n of numbers())total+=n;console.log(total)}run()'
	report := execute(decode(encode(compile(source, 'async.ts')!)!)!, Config{})
	assert report.ok, report.error
	assert report.logs == ['5']
}

fn test_method_names_field_initialization_and_rest_identity() ! {
	check_frontend({
		'function f(a,...xs){xs[0]=9;return [Array.isArray(arguments),Array.isArray(xs),arguments[1],xs[0]].join()}f(1,2);':                'false,true,2,9'
		'const sym=Symbol("read");const obj={[sym](){}};obj[sym].name;':                                                                    '[read]'
		'let n=0;const obj={[(++n,"k")](){}};obj.k.name+n;':                                                                                'k1'
		'let hit=0;class A{set f(v){hit++}}class B extends A{f=3}const b=new B();[b.f,hit,Object.keys(b)].join();':                         '3,0,f'
		'class A{get x(){return 2}}Object.keys(A.prototype).length;':                                                                       '0'
		'class C{x=this.#m(3);#m(n){return n+1}ref(){return this.#m}}const c=new C();[c.x,c.ref()===new C().ref(),Object.keys(c)].join();': '4,true,x'
		'class C{static #x=1;static #f(){return this.#x}static read(){return this.#f()}}C.read();':                                         '1'
	})!
}
