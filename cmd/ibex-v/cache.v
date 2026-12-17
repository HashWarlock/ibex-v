module main

import crypto.sha256
import ibex
import os

// Direct mapping bounds disk use and avoids scanning or deleting unrelated files.
const cache_slots = 64
const cache_header = 2 * sha256.size
const cache_entry_limit = 2 * 1024 * 1024

fn cache_key(source string, filename string) ![]u8 {
	mut digest := sha256.new()
	digest.write('ibex-v:${version}\nVIB:${ibex.vib_version}\n${filename.len}:'.bytes())!
	digest.write(filename.bytes())!
	digest.write(source.bytes())!
	return digest.sum([])
}

fn cache_slot(dir string, key []u8) string {
	return os.join_path(dir, 'ibex-v-${int(key[0]) % cache_slots:02}.cache')
}

fn cache_dir(path string) !string {
	dir := path.trim_right(os.path_separator)
	if dir.len == 0 {
		return error('expected a dedicated --cache-dir')
	}
	os.mkdir_all(dir, mode: 0o700)!
	st := os.lstat(dir)!
	if st.get_filetype() != .directory {
		return error('--cache-dir must be a directory, not a symlink')
	}
	$if !windows {
		if st.uid != u32(os.getuid()) || st.mode & 0o022 != 0 {
			return error('--cache-dir must be owned by you and writable only by you')
		}
	}
	return dir
}

fn cache_read(path string, key []u8, filename string) ?ibex.Program {
	st := os.lstat(path) or { return none }
	if st.get_filetype() != .regular || st.size <= cache_header || st.size > cache_entry_limit {
		return none
	}
	$if !windows {
		if st.uid != u32(os.getuid()) || st.mode & 0o077 != 0 {
			return none
		}
	}
	mut file := os.open(path) or { return none }
	defer { file.close() }
	data := file.read_bytes(int(st.size))
	if data.len != int(st.size) || data[..sha256.size] != key {
		return none
	}
	payload := data[cache_header..]
	if sha256.sum(payload) != data[sha256.size..cache_header] {
		return none
	}
	program := ibex.decode(payload) or { return none }
	if program.source != filename {
		return none
	}
	return program
}

fn cache_write(path string, key []u8, payload []u8) ! {
	if payload.len > cache_entry_limit - cache_header || payload.len > ibex.vib_max_bytes {
		return
	}
	if st := os.lstat(path) {
		if st.get_filetype() != .regular {
			return error('expected a regular cache file at ${path}')
		}
	}
	// Create an exclusive staging directory on the same filesystem as the slot.
	stage := '${path}.${os.getpid()}.tmp'
	os.mkdir(stage, mode: 0o700)!
	tmp := os.join_path(stage, 'entry')
	defer {
		os.rm(tmp) or {}
		os.rmdir(stage) or {}
	}
	mut file := os.open_file(tmp, 'wb', 0o600)!
	defer { file.close() }
	for part in [key, sha256.sum(payload), payload] {
		if file.write(part)! != part.len {
			return error('short cache write')
		}
	}
	file.close()
	if os.file_size(tmp) != u64(cache_header + payload.len) {
		return error('incomplete cache write')
	}
	os.rename(tmp, path)!
}

fn cached_program(directory string, source string, filename string) !ibex.Program {
	if directory == '' {
		return ibex.compile(source, filename)
	}
	dir := cache_dir(directory)!
	key := cache_key(source, filename)!
	path := cache_slot(dir, key)
	if hit := cache_read(path, key, filename) {
		return hit
	}
	program := ibex.compile(source, filename)!
	cache_write(path, key, ibex.encode(program)!)!
	return program
}
