module main

import ibex
import os

fn test_local_modules_live_reexports_cache_and_compilation() ! {
	dir := expo_temp()!
	defer { os.rmdir_all(dir) or {} }
	cache := os.join_path(dir, 'cache')
	entry := os.join_path(dir, 'entry.ts')
	dep := os.join_path(dir, 'store.ts')
	barrel := os.join_path(dir, 'index.js')
	vib := os.join_path(dir, 'program.vib')
	os.write_file(dep, 'console.log("init"); export let value: number = 2; export function next(){value++}')!
	os.write_file(barrel, 'export { value as current } from "./store"; export * from "./store.ts";')!
	os.write_file(entry, 'import "./store"; import { current, next } from "./index";
		export function probe() { const prev=current; next(); return prev+current }')!
	opts := parse_args(['--cache-dir', cache, '--call', 'probe', entry])!
	for _ in 0 .. 2 {
		report := dispatch(opts)!
		assert report.ok, report.error
		assert report.logs == ['init']
		assert report.result == '5'
	}
	assert os.ls(cache)!.len == 1
	os.write_file(dep, 'export let value = 10; export function next() { value++ }')!
	assert dispatch(opts)!.result == '21'
	assert dispatch(parse_args(['compile', entry, '-o', vib])!)!.ok
	os.rm(dep)!
	assert dispatch(parse_args(['--call', 'probe', vib])!)!.result == '21'
	if _ := dispatch(opts) {
		assert false, 'cached module with missing dependency'
	}
}

fn test_file_resolver_restrictions() ! {
	dir := expo_temp()!
	defer { os.rmdir_all(dir) or {} }
	app := os.join_path(dir, 'app')
	os.mkdir(app)!
	entry := os.join_path(app, 'entry.ts')
	outside := os.join_path(dir, 'outside.js')
	os.write_file(outside, 'export const x = 42;')!
	os.write_file(os.join_path(app, 'dep.ts'), 'import "./entry";')!
	for spec, problem in {
		'../outside.js': 'outside entry directory'
		'./dep':         'cyclic'
		'./missing.js':  'not found'
		'./data.json':   '.ts or .js'
		'/tmp/foo.ts':   'relative'
	} {
		os.write_file(entry, 'import "${spec}";')!
		load_program(Options{ input: entry }) or {
			assert err.msg().contains(problem), err.msg()
			continue
		}
		assert false, spec
	}
	$if !windows {
		os.symlink(outside, os.join_path(app, 'link.ts'))!
		os.write_file(entry, 'import "./link.ts";')!
		if _ := load_program(Options{ input: entry }) {
			assert false, 'symlink escape'
		}
	}
	os.write_file(entry, 'import "./0.ts";')!
	for n in 0 .. 17 {
		os.write_file(os.join_path(app, '${n}.ts'), 'import "./${n + 1}.ts";')!
	}
	load_program(Options{ input: entry }) or {
		assert err.msg().contains('depth or file limit'), err.msg()
		return
	}
	assert false
}

fn test_inline_never_uses_the_file_resolver() ! {
	if _ := load_program(Options{ inline: true, input: 'import "./dummy";' }) {
		assert false
	}
	if _ := ibex.compile('export * from "./dummy";', 'app.ts') {
		assert false
	}
}
