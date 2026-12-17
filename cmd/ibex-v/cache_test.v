module main

import crypto.sha256
import ibex
import os

fn cache_fixture(name string) !string {
	dir := os.join_path(os.temp_dir(), 'ibex-v-cache-${name}-${os.getpid()}')
	os.mkdir(dir, mode: 0o700)!
	return dir
}

fn test_cache_cli_arguments() ! {
	assert parse_args(['run', '-e', '1'])!.cache_dir == ''
	assert parse_args(['--cache-dir=local', '-'])!.cache_dir == 'local'
	for args in [
		['--cache-dir', ''],
		['--cache-dir=a', '--cache-dir=b', 'x.ts'],
		['--cache-dir=a', '--engine', 'expo', 'x.ts'],
		['--cache-dir=a', 'x.vib'],
		['--cache-dir=a', 'check', 'x.js'],
		['--cache-dir=a', 'disassemble', 'x.js'],
		['--cache-dir=a', 'compile', 'x.js', '-o', 'x.vib'],
	] {
		parse_args(args) or { continue }
		assert false, args.str()
	}
}

fn test_cache_hits_bind_filename_and_bytes_without_reusing_vm_state() ! {
	root := cache_fixture('hits')!
	defer { os.rmdir_all(root) or {} }
	dir := os.join_path(root, 'private')
	source := 'let count = 0; count += 1; count;'
	args := ['run', '--cache-dir', dir, '-e', source]
	assert dispatch(parse_args(args)!)!.result == '1'
	key := cache_key(source, '<eval>')!
	assert key != cache_key(source + ' ', '<eval>')!
	assert key != cache_key(source, 'script.ts')!
	assert cache_key('ab', 'c')! != cache_key('b', 'ca')!
	path := cache_slot(dir, key)
	st := os.stat(path)!
	$if !windows {
		assert st.mode & 0o777 == 0o600
		assert os.stat(dir)!.mode & 0o777 == 0o700
	}
	assert dispatch(parse_args(args)!)!.result == '1'
	assert dispatch(parse_args(['--fuel=0', '--cache-dir', dir, '-e', source])!)!.exit_code == 3
	assert os.stat(path)!.inode == st.inode
	assert os.ls(dir)!.len == 1
}

fn test_cache_repairs_corruption_and_decodes_each_hit() ! {
	dir := cache_fixture('repair')!
	defer { os.rmdir_all(dir) or {} }
	source := '42;'
	name := 'example.ts'
	key := cache_key(source, name)!
	path := cache_slot(dir, key)
	good := ibex.encode(cached_program(dir, source, name)!)!
	mut wrong := ibex.encode(ibex.compile('99;', name)!)!
	assert wrong.len == good.len
	// A well-formed replacement with an outdated checksum must be rejected.
	mut stale := key.clone()
	stale << sha256.sum(good)
	stale << wrong
	os.write_file_array(path, stale)!
	assert ibex.encode(cached_program(dir, source, name)!)! == good
	// Correct checksum, invalid VIB. A digest cannot replace verification.
	wrong[0] = 0
	cache_write(path, key, wrong)!
	assert ibex.encode(cached_program(dir, source, name)!)! == good
	// Correct checksum and valid VIB but the wrong embedded filename.
	cache_write(path, key, ibex.encode(ibex.compile('99;', 'other.ts')!)!)!
	assert ibex.encode(cached_program(dir, source, name)!)! == good
	os.truncate(path, 1)!
	assert ibex.encode(cached_program(dir, source, name)!)! == good
	os.truncate(path, cache_entry_limit + 1)!
	assert ibex.encode(cached_program(dir, source, name)!)! == good
	assert os.ls(dir)!.len == 1
}

fn test_cache_bounds_storage_and_handles_slot_replacement() ! {
	dir := cache_fixture('bounds')!
	defer { os.rmdir_all(dir) or {} }
	key := cache_key('0;', 'x')!
	path := cache_slot(dir, key)
	cache_write(path, key, []u8{len: cache_entry_limit})!
	assert !os.exists(path)
	for n in 0 .. cache_slots + 1 {
		program := cached_program(dir, '${n};', 'x')!
		assert ibex.execute(program, ibex.Config{}).result == n.str()
	}
	assert os.ls(dir)!.len <= cache_slots
}

fn test_cache_rejects_unsafe_directory_and_slot() ! {
	$if !windows {
		root := cache_fixture('links')!
		defer { os.rmdir_all(root) or {} }
		dir := os.join_path(root, 'dir')
		os.mkdir(dir, mode: 0o700)!
		os.chmod(dir, 0o777)!
		if _ := cache_dir(dir) {
			assert false
		}
		os.chmod(dir, 0o700)!
		link := os.join_path(root, 'link')
		os.symlink(dir, link)!
		if _ := cache_dir(link + '/') {
			assert false
		}
		victim := os.join_path(root, 'keep')
		os.write_file(victim, 'preserve')!
		slot := cache_slot(dir, cache_key('1', 'x')!)
		os.symlink(victim, slot)!
		if _ := cached_program(dir, '1', 'x') {
			assert false
		}
		assert os.read_file(victim)! == 'preserve'
	}
}
