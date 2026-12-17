module ibex

fn linked_pair(dependency string, entry string) !Program {
	files := [parse_module(dependency, 'dep.ts')!, parse_module(entry, 'entry.ts')!]
	return link_modules(files, [map[string]int{}, {
		'./dep': 0
	}], 'entry.ts')
}

fn test_modules_preserve_bindings_and_shadowing() ! {
	program := linked_pair('export let value = 1; export default function bump() { value++ }',
		'import bump, {value as x} from "./dep"; import * as ns from "./dep";
		const before = ns.value;
		bump();
		function shadow(x) { x++; return () => x }
		function block() { { let x = 8; x++; return () => x } }
		const read = () => () => x;
		ns.default();
		[before, x, ns.value, shadow(3)(), block()(), read()()].join(",");')!
	report := execute(program, Config{})
	assert report.ok, report.error
	assert report.result == '1,3,3,4,9,3'
}

fn test_module_private_bindings_and_unused_results() ! {
	program := linked_pair('const n=7; export default n * 2; 91;',
		'import total from "./dep"; const n=2; total+n;')!
	assert execute(program, Config{}).result == '16'
	empty := linked_pair('42;', 'import "./dep";')!
	assert execute(empty, Config{}).result == 'undefined'
	leak := linked_pair('export function read() { return secret }',
		'import { read } from "./dep"; const secret=123; read();')!
	assert execute(leak, Config{}).error.contains('ReferenceError')
}

fn test_module_declarations_follow_token_boundaries() ! {
	file := parse_module('/*import "./comment";*/ const s = "import";
		const o = { import: 3 }; o.import;
		// export * from "./comment";
		const re = /import/; const template = `import "text"`;', 'x.ts')!
	assert !file.link
	assert file.requests.len == 0
	no_runtime := parse_module('import type { T } from "./types"; export type { T };', 'x.ts')!
	assert no_runtime.requests.len == 0
	asi := linked_pair('export const n=7;', 'const x = 2\nimport { n } from "./dep"\n(n + x)')!
	assert execute(asi, Config{}).result == '9'
}

fn test_module_static_errors() ! {
	for source, problem in {
		'import { x } from "./dep"; x++;':          'cannot assign'
		'import { x } from "./dep"; let x=3;':      'duplicate binding'
		'import { x, x } from "./dep";':            'duplicate'
		'import { unknown } from "./dep";':         'missing or ambiguous'
		'export { noSuchName };':                   'unknown export'
		'export { x } from "./dep"; export { x };': 'duplicate export'
		'import "./dep"; import("./dep");':         'expected'
		'import { x } from "third-party";':         'relative module path'
	} {
		linked_pair('export let x=1;', source) or {
			assert err.msg().contains(problem), err.msg()
			continue
		}
		assert false, source
	}
	if _ := compile('import "./must-not-load";', '<stdin>') {
		assert false
	}
}

fn test_module_star_ambiguity_and_explicit_override() ! {
	mut files := [parse_module('export const x=1;', 'a.ts')!,
		parse_module('export const x=2;', 'b.ts')!,
		parse_module('export * from "./a"; export * from "./b";', 'both.ts')!,
		parse_module('import {x} from "./both"; x;', 'entry.ts')!]
	edges := [map[string]int{}, map[string]int{}, {
		'./a': 0
		'./b': 1
	}, {
		'./both': 2
	}]
	if _ := link_modules(files, edges, 'entry.ts') {
		assert false
	}
	files[2] = parse_module('export * from "./a"; export * from "./b"; export {x} from "./b";', 'both.ts')!
	assert execute(link_modules(files, edges, 'entry.ts')!, Config{}).result == '2'
}

fn test_module_namespace_reexports_and_typescript_overloads() ! {
	files := [
		parse_module('export var value: number; export function set(n:number):void;
			export function set(n:number){ value=n; }', 'a.ts')!,
		parse_module('export * as api from "./a";', 'barrel.ts')!,
		parse_module('import {api} from "./barrel"; import * as ns from "./a";
			ns.set(23); [api === ns, api.value].join(",");', 'app.ts')!,
	]
	edges := [map[string]int{}, {
		'./a': 0
	}, {
		'./a':      0
		'./barrel': 1
	}]
	report := execute(link_modules(files, edges, 'app.ts')!, Config{})
	assert report.ok, report.error
	assert report.result == 'true,23'
}
