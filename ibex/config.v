module ibex

pub struct Config {
pub mut:
	fuel          u64 = 1_000_000
	now_ms        i64
	seed          u64  = 1
	allow_console bool = true
	disable_memo  bool
	call          string
	timeout_ms    i64
	max_heap_mb   int = 32
}

pub struct Report {
pub:
	ok         bool
	exit_code  int
	logs       []string
	log_levels []string
	result     string
	error      string
	trace      []string
	fuel_spent u64
}

pub type Native = fn ([]Value) !Value

pub struct Host {
pub:
	globals   map[string]Value
	functions map[string]Native
}

@[heap]
struct Scope {
mut:
	epoch     u64
	escaped   bool
	parent    &Scope = unsafe { nil }
	values    map[string]Value
	constants map[string]bool
}
