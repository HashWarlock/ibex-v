module main

import os

fn test_read_input_at_buffer_and_file_boundaries() ! {
	path := os.join_path(os.temp_dir(), 'ibex-file-size-${os.getpid()}.tmp')
	defer { os.rm(path) or {} }
	for n in [0, 1, 4095, 4096, 4097, 65535, 65536, 65537, 1024 * 1024] {
		data := []u8{len: n, init: u8(index % 193)}
		os.write_file_array(path, data)!
		assert read_input(path)! == data
	}
	os.write_file_array(path, []u8{len: max_input + 1})!
	read_input(path) or {
		assert err.msg() == 'input exceeds 16 MiB'
		return
	}
	assert false
}
