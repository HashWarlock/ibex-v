module main

import encoding.utf8
import ibex
import os

$if ibex_linked ? {
	import linked
}

// Private protocol used by mcp/engines.mjs. A worker can execute exactly
// one artifact. No message can select a path, engine, compiler or limits.
fn validate_replay(opts Options) ! {
	c := opts.config
	if !opts.json || opts.command != 'run' || opts.inline || opts.describe || opts.print_fuel
		|| opts.print_result || opts.cache_dir != '' || opts.output != '' || c.call != ''
		|| !c.allow_console || (opts.engine == 'v' && opts.input !in ['input.js', 'program.vib'])
		|| (opts.engine == 'linked' && opts.input != 'program.ibc') || opts.engine == 'expo' {
		return error('invalid MCP worker options')
	}
	if c.timeout_ms < 1 || c.timeout_ms > 3000 || c.fuel < 1 || c.fuel > 10_000_000
		|| c.max_heap_mb < 4 || c.max_heap_mb > 64 || c.seed > u64(9_007_199_254_740_991)
		|| c.now_ms < -8_640_000_000_000_000 || c.now_ms > 8_640_000_000_000_000 {
		return error('invalid MCP worker limits')
	}
}

struct ReplayWorker {
	config  ibex.Config
	program ibex.Program
	ibc     []u8
}

fn (worker ReplayWorker) reply(command SessionCommand) !string {
	if command.op == 'close' { return render_json(success('closed'), Options{}) }
	// A reset executes the module alone. A call executes initialization and
	// the function in a single turn, with one fuel/time/allocation budget.
	call := if command.op == 'call' { command.call } else { '' }
	$if ibex_linked ? {
		if worker.ibc.len > 0 {
			c := worker.config
			mut fresh := linked.open(worker.ibc, linked.Config{
				call:        call
				fuel:        c.fuel
				timeout_ms:  c.timeout_ms
				max_heap_mb: c.max_heap_mb
				seed:        c.seed
				now_ms:      c.now_ms
			})!
			defer { fresh.close() }
			return fresh.run_json()
		}
	}
	report := ibex.execute(worker.program, ibex.Config{ ...worker.config, call: call })
	return render_json(report, Options{})
}

fn serve_replay(opts Options) !int {
	validate_replay(opts)!
	mut bytes := read_input(opts.input)!
	if opts.input == 'input.js' {
		// Compile exactly as for stdin. In particular never use the local
		// module loader, even for a source string containing an import.
		source := bytes.bytestr()
		if source.len > 65536 || source.trim_space() == '' || source.contains_u8(0)
			|| !utf8.validate_str(source) {
			return error('invalid MCP source')
		}
		program := ibex.compile(source, '<stdin>')!
		bytes = ibex.encode(program)!
	}
	if bytes.len == 0 || bytes.len > 512 * 1024 {
		return error('Bytecode must be 1 to 524288 bytes')
	}
	if opts.engine == 'linked' {
		mut worker := ReplayWorker{ config: opts.config, ibc: bytes }
		emit(success('ready'), opts)
		return serve_commands(mut worker, opts)
	}
	mut worker := ReplayWorker{ config: opts.config, program: ibex.decode(bytes)! }
	if opts.input == 'input.js' {
		// mkdir is exclusive. Never open an existing path for writing.
		os.mkdir('compiled', mode: 0o700)!
		os.write_file_array(os.join_path('compiled', 'program.vib'), bytes)!
	}
	emit(success('ready'), opts)
	return serve_commands(mut worker, opts)
}
