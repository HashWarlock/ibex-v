module ibex

// At most one numeric result is retained per realm. Candidate functions have
// no calls or writes to objects. Further guards in dispatch_frame reject reads
// of mutable bindings, writes to captured variables, and implicit user code
// (e.g. a getter). Every call still pays the original allocation and fuel cost.
struct LeafResult {
mut:
	callee   &Cell = unsafe { nil }
	value    Value
	fuel     u64
	bytes    i64
	rendered string
}

fn read_only_leaf(f Function) bool {
	if f.params.len > 0 { return false }
	for ins in f.code {
		match ins.op {
			.set, .call, .call_method, .closure, .yield_value, .raise, .try_begin, .try_finally,
			.get_method, .array_new, .object_new {
				return false
			}
			.binary {
				if ins.s in ['in', 'instanceof'] { return false }
			}
			else {}
		}
	}
	return true
}

// Host references can be shared with other realms. Once one crosses this
// boundary we cannot prove that the object graph is still local.
fn (mut vm Machine) share_reference() {
	mut root := vm.root
	root.escaped = true
	vm.can_reuse = false
	vm.forget_leaf()
}

@[inline]
fn (mut vm Machine) forget_leaf() {
	vm.effects++
	vm.leaf.callee = unsafe { nil }
}
