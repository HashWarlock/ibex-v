module ibex

import encoding.binary

// This is Ibex V's private VIB format. See docs/format.md for the byte layout.
const vib_magic = [u8(0x56), 0x49, 0x42, 0]
pub const vib_version = 2
pub const vib_max_bytes = 16 * 1024 * 1024
const vib_max_string = 1024 * 1024
const vib_max_functions = 4096
const vib_max_params = 1024
const vib_max_instructions = 500000
const vib_max_slots = 65536
const vib_max_scopes = 1024

struct VibReader {
	data []u8
mut:
	at int
}

fn (mut r VibReader) uint(limit int) !int {
	if r.data.len - r.at < 4 {
		return error('VIB: truncated integer at byte ${r.at}')
	}
	n := binary.little_endian_u32_at(r.data, r.at)
	if n > u32(limit) {
		return error('VIB: integer ${n} exceeds ${limit} at byte ${r.at}')
	}
	r.at += 4
	return int(n)
}

fn (mut r VibReader) str_field() !string {
	n := r.uint(vib_max_string)!
	if n == 0 { return '' }
	if n > r.data.len - r.at {
		return error('VIB: truncated string at byte ${r.at}')
	}
	r.at += n
	return r.data[r.at - n..r.at].bytestr()
}

// Verify sufficient remaining space for at least the fixed part of each
// record before allocating an array of the requested size.
fn (mut r VibReader) count(limit int, minimum int) !int {
	n := r.uint(limit)!
	if n > (r.data.len - r.at) / minimum {
		return error('VIB: truncated table at byte ${r.at}')
	}
	return n
}

// decode accepts exactly one complete VIB v1 or v2 program and validates it before use.
pub fn decode(bytes []u8) !Program {
	program := read_vib(bytes)!
	verify(program)!
	return program
}

// For a single launch the only use of the decoded program is to build
// execution plans. new_machine performs full verification while preparing
// them. No unverified program is ever exposed to the host or the VM.
pub fn execute_bytecode(bytes []u8, config Config) !Report {
	program := read_vib(bytes)!
	mut vm := new_machine(program, config, Host{})!
	return vm.run(true, config.call, []).report
}

// The private reader validates the wire format. Callers are responsible
// for vib_validate before returning or executing any decoded instruction.
fn read_vib(bytes []u8) !Program {
	if bytes.len > vib_max_bytes {
		return error('VIB: file exceeds ${vib_max_bytes} bytes')
	}
	if bytes.len < 4 || bytes[..4] != vib_magic {
		return error('VIB: invalid magic')
	}
	mut r := VibReader{ data: bytes, at: 4 }
	version := r.uint(int(max_i32))!
	if version !in [1, vib_version] {
		return error('VIB: unsupported version')
	}
	source := r.str_field()!
	count := r.count(vib_max_functions, 12)!
	mut functions := []Function{cap: count}
	mut remaining := vib_max_instructions
	for _ in 0 .. count {
		name := r.str_field()!
		argc := r.count(vib_max_params, 4)!
		mut params := []string{cap: argc}
		for _ in 0 .. argc {
			params << r.str_field()!
		}
		n := r.count(remaining, 13)!
		remaining -= n
		mut code := []Instruction{cap: n}
		for _ in 0 .. n {
			if r.at >= bytes.len {
				return error('VIB: truncated opcode')
			}
			op := Op.from(int(bytes[r.at])) or { return error('VIB: invalid opcode at byte ${r.at}') }
			r.at++
			line := r.uint(int(max_i32))!
			a := r.uint(int(max_i32))!
			s := r.str_field()!
			if version == 1 && (int(op) > int(Op.raise) || (op == .unary && s.starts_with('#')) || (op == .binary && s in [
				'in',
				'instanceof',
			])) {
				return error('VIB: instruction requires version 2')
			}
			code << Instruction{ op: op, line: line, a: a, s: s }
		}
		functions << Function{ name: name, params: params, code: code }
	}
	if r.at != bytes.len {
		return error('VIB: trailing bytes')
	}
	return Program{ source: source, functions: functions }
}

struct VibWriter {
mut:
	data []u8
	at   int
}

fn (mut w VibWriter) uint(n int) {
	binary.little_endian_put_u32_at(mut w.data, u32(n), w.at)
	w.at += 4
}

fn (mut w VibWriter) str_field(s string) {
	w.uint(s.len)
	for c in s {
		w.data[w.at] = c
		w.at++
	}
}

// encode verifies its input before allocating the exact output buffer.
pub fn encode(program Program) ![]u8 {
	size := vib_verified_size(program)!
	mut w := VibWriter{ data: []u8{len: size}, at: 4 }
	copy(mut w.data, vib_magic)
	w.uint(vib_version)
	w.str_field(program.source)
	w.uint(program.functions.len)
	for f in program.functions {
		w.str_field(f.name)
		w.uint(f.params.len)
		for param in f.params {
			w.str_field(param)
		}
		w.uint(f.code.len)
		for ins in f.code {
			w.data[w.at] = u8(ins.op)
			w.at++
			w.uint(ins.line)
			w.uint(ins.a)
			w.str_field(ins.s)
		}
	}
	return w.data
}
