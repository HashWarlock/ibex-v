module ibex

import math

// A session is confined to one V thread. It keeps globals and captured variables
// between calls. Fuel and time reset per call, the allocation budget is cumulative.
pub struct Session {
pub:
	initial Outcome
mut:
	vm    Machine
	bank  &TraceBank = unsafe { nil }
	warm  int
	epoch u64
}

pub fn open_session(program Program, config Config, host Host) !Session {
	mut vm := new_machine(program, config, host)!
	initial := vm.run(true, config.call, [])
	if !initial.report.ok {
		return error_with_code(initial.report.error + '\n' + initial.report.trace.join('\n'), initial.report.exit_code)
	}
	if host.globals.len != 0 || host.functions.len != 0 || !isnil(initial.value.obj) {
		vm.share_reference()
	}
	vm.timed_session = config.timeout_ms > 0 && !config.disable_memo && !vm.root.escaped
	return Session{ initial: initial, vm: vm }
}

pub fn (mut s Session) call(name string, args []Value) Outcome {
	if s.epoch != s.vm.root.epoch || s.vm.root.escaped {
		s.vm.forget_leaf()
		s.bank = unsafe { nil }
		if s.vm.root.escaped { s.vm.can_reuse = false }
	}
	if args.len == 0 && !isnil(s.vm.leaf.callee) && s.vm.remaining >= s.vm.leaf.bytes
		&& s.vm.config.timeout_ms == 0 && s.vm.leaf.fuel <= s.vm.config.fuel {
		target := s.vm.root.values[name] or { Value{} }
		if target.kind == .function && voidptr(target.obj) == voidptr(s.vm.leaf.callee) {
			s.vm.remaining -= s.vm.leaf.bytes
			s.vm.spent = s.vm.leaf.fuel
			if s.vm.leaf.rendered == '' { s.vm.leaf.rendered = s.vm.leaf.value.str() }
			return Outcome{
				value:  s.vm.leaf.value
				report: Report{ ok: true, result: s.vm.leaf.rendered, fuel_spent: s.vm.spent }
			}
		}
	}
	mut numeric := args.len <= local_limit && !s.vm.root.escaped && s.vm.config.timeout_ms == 0
	for arg in args {
		if arg.kind != .number { numeric = false }
		if !isnil(arg.obj) {
			s.vm.share_reference()
			break
		}
	}
	if numeric && s.warm >= 3 {
		mut bank := s.bank
		if !isnil(bank) {
			if path := bank.find(name, args) {
				if s.vm.remaining >= path.bytes && path.fuel <= s.vm.config.fuel {
					s.vm.remaining -= path.bytes
					s.vm.spent = path.fuel
					value := num(path.regs[path.result])
					return Outcome{ value: value, report: Report{ ok: true, result: bank.render_number(value.n), fuel_spent: path.fuel } }
				}
			}
		}
		return s.numeric_miss(name, args)
	}
	s.advance_epoch()
	out := s.vm.run(false, name, args)
	if numeric && out.report.ok && out.value.kind == .number { s.warm++ }
	if !isnil(out.value.obj) { s.vm.share_reference() }
	return out
}

struct ScopeImage {
	target &Scope
	values map[string]Value
}

struct CellImage {
	extra          &CellMeta = unsafe { nil }
	target         &Cell
	fields         map[string]Value
	items          []Value
	holes          &CellHoles = unsafe { nil }
	prototype      &Cell      = unsafe { nil }
	null_proto     bool
	sealed         bool
	frozen         bool
	non_extensible bool
	bytes          []u8
	collection     &Collection = unsafe { nil }
	boxed          Kind
	detached       bool
	date           &DateValue = unsafe { nil }
	proxy          &Proxy     = unsafe { nil }
	generator      &Generator = unsafe { nil }
	promise        &Promise   = unsafe { nil }
}

// An in-memory checkpoint belongs to a single session. It preserves aliases,
// including those held by the V host. It does not reverse external I/O.
pub struct Checkpoint {
	root      &Scope
	state     u64
	remaining i64
	scopes    []ScopeImage
	cells     []CellImage
	registry  map[string]Value
}

pub fn (s &Session) checkpoint() Checkpoint {
	s.vm.materialize_builtins()
	mut scopes := []ScopeImage{}
	mut cells := []CellImage{}
	mut pending := [s.vm.root]
	mut values := []Value{}
	mut seen := map[u64]bool{}
	// Walk the reachable graph iteratively so cycles and deep arrays are safe.
	for pending.len > 0 || values.len > 0 {
		if pending.len > 0 {
			scope := pending.pop()
			id := u64(voidptr(scope))
			if seen[id] { continue }
			seen[id] = true
			scopes << ScopeImage{ target: scope, values: scope.values.clone() }
			if !isnil(scope.parent) { pending << scope.parent }
			for _, val in scope.values { values << val }
			continue
		}
		val := values.pop()
		cell := val.obj
		if isnil(cell) { continue }
		id := u64(voidptr(cell))
		if seen[id] { continue }
		seen[id] = true
		if !isnil(cell.scope) { pending << cell.scope }
		if !isnil(cell.typed) { values << cell.typed.buffer }
		if !isnil(cell.proxy) {
			values << cell.proxy.target
			values << cell.proxy.handler
		}
		if !isnil(cell.promise) { values << promise_references(cell.promise) }
		for _, flags in cell.meta().descriptors {
			values << flags.getter
			values << flags.setter
		}
		if !isnil(cell.prototype) { values << Value{ kind: .object, obj: cell.prototype } }
		if !isnil(cell.constructor_id) {
			values << Value{ kind: .function, obj: cell.constructor_id }
		}
		cells << CellImage{
			extra:  cell.copy_meta()
			target: cell
			fields: cell.fields.clone()

			items: cell.items.clone()
			holes: copy_holes(cell.holes)

			prototype:      cell.prototype
			null_proto:     cell.null_proto
			sealed:         cell.sealed
			frozen:         cell.frozen
			non_extensible: cell.non_extensible
			bytes:          if !isnil(cell.typed) { cell.typed.bytes.clone() } else { []u8{} }
			collection:     copy_collection(cell.collection)
			boxed:          cell.boxed
			detached:       !isnil(cell.typed) && cell.typed.detached
			date:           cell.date
			proxy:          copy_proxy(cell.proxy)
			generator:      copy_generator(cell.generator)
			promise:        copy_promise(cell.promise)
		}
		if !isnil(cell.generator) {
			gen := cell.generator
			values << [gen.callee, gen.receiver, gen.resume.completion]
			for r in gen.requests { values << [r.target, r.input] }
			values << gen.args
			values << gen.resume.saved
			if !isnil(gen.resume.scope) { pending << gen.resume.scope }
			for h in gen.catches {
				pending << h.scope
				values << h.completion
			}
		}
		for _, child in cell.meta().symbol_keys { values << child }
		for _, child in cell.meta().symbol_slots { values << child }
		for _, child in cell.meta().private_slots { values << child }
		for _, child in cell.fields { values << child }
		values << cell.items
	}
	return Checkpoint{ root: s.vm.root, state: s.vm.state, remaining: s.vm.remaining, scopes: scopes, cells: cells, registry: s.vm.symbol_registry.clone() }
}

pub fn (mut s Session) restore(checkpoint Checkpoint) ! {
	if voidptr(checkpoint.root) != voidptr(s.vm.root) {
		return error('Checkpoint belongs to a different session')
	}
	s.vm.forget_leaf()
	s.advance_epoch()
	for image in checkpoint.scopes {
		mut target := image.target
		target.values = image.values.clone()
	}
	for image in checkpoint.cells {
		mut target := image.target
		target.fields = image.fields.clone()
		target.shared_fields = false
		target.extra = copy_cell_meta(image.extra)

		target.items = image.items.clone()
		target.collection = copy_collection(image.collection)
		target.boxed = image.boxed
		target.date = image.date
		target.proxy = copy_proxy(image.proxy)
		target.generator = copy_generator(image.generator)
		target.promise = copy_promise(image.promise)
		if !isnil(target.typed) {
			target.typed.detached = image.detached
			target.typed.bytes = image.bytes.clone()
		}
		target.holes = copy_holes(image.holes)

		target.prototype = image.prototype
		target.null_proto = image.null_proto
		target.sealed = image.sealed
		target.frozen = image.frozen
		target.non_extensible = image.non_extensible
	}
	s.vm.symbol_registry = checkpoint.registry.clone()
	s.vm.state = checkpoint.state
	s.vm.remaining = checkpoint.remaining
}

// A copied V session shares its realm. A turn in either copy must invalidate
// assumptions in the other, even when the root function pointer is unchanged.
fn (mut s Session) advance_epoch() {
	mut root := s.vm.root
	root.epoch++
	s.epoch = root.epoch
	s.bank = unsafe { nil }
}

fn (mut s Session) numeric_miss(name string, args []Value) Outcome {
	mut bank := s.bank
	mut candidate := &NumericPath(unsafe { nil })
	if isnil(bank) || bank.paths.len < 16 {
		candidate = s.vm.record_path(name, args) or { unsafe { nil } }
	}
	before := s.vm.remaining
	s.advance_epoch()
	out := s.vm.run(false, name, args)
	if !isnil(out.value.obj) { s.vm.share_reference() }
	if !isnil(candidate) && out.report.ok && out.value.kind == .number && out.report.logs.len == 0
		&& before - s.vm.remaining == candidate.bytes && candidate.fuel == out.report.fuel_spent
		&& candidate.evaluate(args) && math.f64_bits(out.value.n) == math.f64_bits(candidate.regs[candidate.result]) {
		if isnil(bank) { bank = &TraceBank{} }
		bank.hints[trace_hint(args)] = u8(bank.paths.len)
		bank.paths << candidate
		s.bank = bank
	} else {
		s.warm = -12
	}
	return out
}

// The private MCP adapter may complete a bounded number of identical timed
// calls locally. Only the VM can certify its last side-effect-free numeric
// result. A different call must settle the exact count consumed first.
pub fn (s &Session) replay_capacity(name string) int {
	leaf := s.vm.leaf
	if !s.vm.timed_session || s.vm.config.timeout_ms <= 0 || s.vm.config.disable_memo
		|| s.vm.root.escaped || s.epoch != s.vm.root.epoch || isnil(leaf.callee)
		|| s.vm.host.globals.len != 0 || s.vm.host.functions.len != 0
		|| leaf.value.kind != .number || leaf.bytes <= 0 || leaf.fuel == 0
		|| leaf.fuel > s.vm.config.fuel || s.vm.spent != leaf.fuel
		|| s.vm.logs.len != 0 || s.vm.frames.len != 0 || s.vm.has_thrown
		|| s.vm.jobs.len != 0 || s.vm.rejections.len != 0 || s.vm.remaining < leaf.bytes {
		return 0
	}
	target := s.vm.root.values[name] or { return 0 }
	if target.kind != .function || voidptr(target.obj) != voidptr(leaf.callee) { return 0 }
	return int(math.min(i64(64), s.vm.remaining / leaf.bytes))
}

pub fn (mut s Session) settle_replays(name string, count int) ! {
	if count <= 0 || count > s.replay_capacity(name) {
		return error('invalid MCP replay count')
	}
	s.vm.remaining -= i64(count) * s.vm.leaf.bytes
	// Each replay starts a new turn. Fuel resets per turn. Allocation does not.
	s.vm.spent = s.vm.leaf.fuel
	s.vm.effects += u64(count)
	for _ in 0 .. count { s.advance_epoch() }
}
