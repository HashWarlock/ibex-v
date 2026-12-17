module ibex

fn test_compiler_erases_types_and_hoists_functions() ! {
	source := 'interface Row { amount: number; }
	type Price = number | null;
	export const n: Price = sum([{ amount: 12 }, { amount: 30 }]);
	export function sum(rows: Row[]): number {
		let total = 0;
		for (const row of rows) { total += row.amount }
		return total;
	}
	n;'
	p := compile(source, 'price.ts')!
	verify(p)!
	assert p.functions.len == 2
	assert p.functions[0].code[0].op == .closure
	assert p.functions[0].code[1].s == 'sum'
	assert p.functions[1].params == ['rows']
	assert p.functions[1].code.any(it.op == .ret && it.line == 7)
	assert decode(encode(p)!)! == p
}

fn test_compiler_produces_balanced_control_flow() ! {
	for source in [
		'for (;;) { if (true) { break; } }',
		'let n=0; do {n++; if(n<3) continue; break} while(true); n;',
		'while (true) {function f(){return 1} if(f())break}',
		'for(let i=0,j=1;i<4;i++,j++){for(let x of [i,j]){if(x)continue;else break}}',
		'const f: (x: number) => number = (x:number): number => x*x; f(4);',
		'const make = (x: number) => (y: number) => x + y; make(2)(3);',
		'const v = {count:1}; v.count++; ++v.count; v["count"] *= 3;',
		'const x = [1, 2, 3], y = {x, ["z"]:4}; y.x[1] += 1;',
		'let k=0; false && ++k; true || ++k; k ? 1 : 2;',
		'let item: any = null; item?.value?.[0] ?? "fallback";',
		'const x = (2 ** 3 ** 2) - (1 << 2); x >>> 1;',
		'function choose(x: boolean): string { if(x) return "}"; throw "missing" }',
		'export default function f<T>(v: T): T { return v; }',
	] {
		p := compile(source, 'control.ts')!
		verify(p)!
	}
}

fn test_compiler_reports_unsupported_or_invalid_code() {
	for source in [
		'let = 2;',
		'const missing;',
		'let x = ;',
		'while (true) {',
		'break;',
		'continue;',
		'if (true) return 1;',
		'function f(a,a) {}',
		'let x: = 1;',
		'5 = 1;',
		'(1 + 2)++;',
		'for (;;) { function f() { break; } }',
		'import { foo } from "m";',
		'throw\n42;',
		'let x = new ;',
		'('.repeat(250) + '1' + ')'.repeat(250),
	] {
		compile('// test\n' + source, 'sample.ts') or {
			assert err.msg().starts_with('sample.ts:'), err.msg()
			continue
		}
		assert false, 'unexpectedly compiled: ${source}'
	}
}

fn test_compiler_runtime_semantics() ! {
	cases := {
		'const id = <T>(x:T):T => x; id<number>(42);':                                          '42'
		'const f = function fac(n:number){ return n<2 ? 1 : n*fac(n-1) }; f(6);':               '720'
		'function sum(a:number=2,b:number=a+1) {return a+b} sum() + sum(1,0);':                 '6'
		'const x = fib(10); function fib(n:number):number{return n<2?n:fib(n-1)+fib(n-2)} x;':  '55'
		'const fs=[]; for(let i=0;i<4;i++) fs.push(() => i); fs[0]()+fs[3]();':                 '3'
		'let n=0; for (const i of [1,2,3,4,5]) { if (i===2) continue; if(i>3)break; n+=i } n;': '4'
		'let n=0; do {n++; if(n<3) continue; break} while(true); n;':                           '3'
		'let x=0; let a=[2]; a[x++]++ + a[0] + x;':                                             '6'
		'let k=0; false && ++k; true || ++k; k ? 1 : 2;':                                       '2'
		'const f: (x:number)=>number = (x:number):number => x**2; f(5);':                       '25'
		'const make=(n:number)=>()=>++n; const f=make(3); f()+f();':                            '9'
		'const x: any = null; x?.rows?.[0] ?? 8;':                                              '8'
		'const x = {id:0}; x?.id ?? -1;':                                                       '0'
		'let i=0; while(true) { function f(){return i} if (f() > 2) break; i++ } i;':           '3'
	}
	for source, expected in cases {
		report := execute(compile(source, 'semantics.ts')!, Config{})
		assert report.ok, '${source}: ${report.error}'
		assert report.result == expected, source
	}
}

fn test_compiler_logical_assignment_and_method_literals() ! {
	cases := {
		'const yes=true; yes ||= 0; yes && 42;':                                            '42'
		'let x; let n = 0; x ??= 1; x ??= ++n; x + n;':                                     '1'
		'let x=0; x ??= 1; x;':                                                             '0'
		'const x={n:2}; x.n ||= 5; x.n &&= 8; x.n;':                                        '8'
		'const x=[0,null,3]; let i=0; (x[i++]&&=10) + (x[i++]??=1) + (x[i++]||=5) + i;':    '7'
		'const x={n:1}; let i=0; const get=()=>{i++;return x}; (get().n ||= 5)+i;':         '2'
		'const key="f"; const x={[key](n:number){return n+1}, g(){return 7}}; x.f(x.g());': '8'
	}
	for source, expected in cases {
		report := execute(compile(source, 'expressions.ts')!, Config{})
		assert report.ok, '${source}: ${report.error}'
		assert report.result == expected, '${source}: ${report.result}'
	}
}
