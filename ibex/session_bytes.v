module ibex

// open_bytecode_session opens a fresh session from a VIB buffer. The private
// reader checks the wire format. open_session verifies every function while
// preparing the execution plans, before running any guest instructions.
pub fn open_bytecode_session(bytes []u8, config Config, host Host) !Session {
	return open_session(read_vib(bytes)!, config, host)
}
