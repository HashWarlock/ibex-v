module ibex

import encoding.utf8

// A single small template per realm. Wait until the same document is parsed
// twice so unique inputs incur no extra object copies. The source limit bounds
// retained strings and the allocation limit bounds the number of containers.
const json_cache_source_limit = 4096
const json_cache_allocation_limit = 32768

struct JsonCache {
mut:
	source string
	tree   JsonTemplate
	bytes  i64
	record JsonRecordCache
}

// A parsed JSON tree contains scalars and acyclic containers only. Record
// the scalar slots and child positions in order. The template holds no
// guest cells, so even a reviver can only observe freshly allocated data.
struct JsonTemplate {
	kind     Kind
	fields   map[string]Value
	keys     []string
	values   []Value
	children []JsonTemplate
}

fn json_template(v Value) JsonTemplate {
	array := v.kind == .array
	n := if array { v.obj.items.len } else { v.obj.fields.len }
	// A scalar leaf has no child identity to reconstruct. Store its own
	// private field map, isolated from both the parser result and revivers.
	if !array && n > 0 {
		mut scalar := true
		for _, item in v.obj.fields {
			if !isnil(item.obj) {
				scalar = false
				break
			}
		}
		if scalar {
			return JsonTemplate{ kind: .object, fields: v.obj.fields.clone() }
		}
	}
	mut keys := []string{cap: if array { 0 } else { n }}
	mut values := []Value{cap: n}
	mut children := []JsonTemplate{}
	if array {
		values << v.obj.items
	} else {
		for key, item in v.obj.fields {
			keys << key
			values << item
		}
	}
	for i, child in values {
		if !isnil(child.obj) {
			children << json_template(child)
			// Undefined cannot occur in JSON. It marks the next child slot.
			values[i] = Value{}
		}
	}
	return JsonTemplate{ kind: v.kind, keys: keys, values: values, children: children }
}

fn (tree &JsonTemplate) instantiate() Value {
	// Each leaf still has fresh identity, metadata, and prototype state.
	// Field mutations detach the map before writing.
	if tree.fields.len > 0 {
		return Value{ kind: .object, obj: &Cell{ fields: tree.fields, shared_fields: true } }
	}
	mut cell := &Cell{}
	mut j := 0
	if tree.kind == .array {
		cell.items = tree.values.clone()
		if tree.children.len > 0 {
			for i, val in tree.values {
				if val.kind == .undefined {
					cell.items[i] = tree.children[j].instantiate()
					j++
				}
			}
		}
	} else {
		for i, key in tree.keys {
			item := tree.values[i]
			if item.kind == .undefined {
				cell.fields[key] = tree.children[j].instantiate()
				j++
			} else {
				cell.fields[key] = item
			}
		}
	}
	return Value{ kind: tree.kind, obj: cell }
}

fn (mut vm Machine) json_parse(input string) !Value {
	if input.len > json_size_limit { return error('RangeError: JSON exceeds 1 MiB') }
	vm.charge(128 + input.len)!
	cacheable := !vm.config.disable_memo && input.len <= json_cache_source_limit
	repeated := cacheable && vm.json_cache.source == input
	// With insufficient space, parse normally so exhaustion happens at the
	// same allocation with exactly the same remaining budget.
	if repeated && vm.json_cache.bytes > 0 && vm.remaining >= vm.json_cache.bytes {
		vm.remaining -= vm.json_cache.bytes
		return vm.json_cache.tree.instantiate()
	}
	if !utf8.validate_str(input) && !utf8.validate_str(well_formed_string(input)) {
		return invalid_json()
	}
	before := vm.remaining
	mut p := JsonReader{ raw: input }
	result := vm.json_read(mut p, 0)!
	p.space()
	if p.pos != input.len { return invalid_json() }
	bytes := before - vm.remaining
	if !cacheable || bytes == 0 || bytes > json_cache_allocation_limit { return result }
	if !repeated {
		vm.json_cache.source = input
		vm.json_cache.bytes = 0
		vm.json_cache.tree = JsonTemplate{}
		return result
	}
	vm.json_cache.tree = json_template(result)
	vm.json_cache.bytes = bytes
	return result
}

// A snapshot of a small, data-only record after the toJSON hook. Comparing
// all keys in order and their primitive values also detects in-place changes.
// Never retain a guest object, or reuse output for a replacer or indentation.
struct JsonRecordEntry {
	key   string
	value Value
}

struct JsonRecordCache {
mut:
	fields   []JsonRecordEntry
	rendered string
	bytes    i64
}

fn (vm &Machine) can_replay_json_record(root Value) bool {
	record := &vm.json_cache.record
	if vm.config.disable_memo || record.bytes == 0 || vm.remaining < record.bytes
		|| record.fields.len != root.obj.fields.len {
		return false
	}
	mut i := 0
	for key, item in root.obj.fields {
		if !isnil(item.obj) || record.fields[i].key != key || !strict_equal(record.fields[i].value, item) {
			return false
		}
		i++
	}
	return true
}

fn (mut vm Machine) json_stringify_record(root Value) !Value {
	mut record := &vm.json_cache.record
	cacheable := !vm.config.disable_memo && root.obj.fields.len <= 16
	before := vm.remaining
	vm.charge(32)!
	mut writer := JsonWriter{ path: []voidptr{} }
	vm.json_record(root, mut writer)!
	if writer.out.len > json_size_limit { return error('RangeError: JSON exceeds 1 MiB') }
	rendered := writer.out.bytestr()
	// Charge includes every key and string value, even omitted properties.
	bytes := before - vm.remaining
	if cacheable && bytes <= json_cache_source_limit {
		record.fields.clear()
		for key, item in root.obj.fields {
			record.fields << JsonRecordEntry{ key: key, value: item }
		}
		record.rendered = rendered
		record.bytes = bytes
	}
	return text(rendered)
}

// For an immediately stringified literal whose call and prototype checks
// have already succeeded. Matching the cached map's unique keys in order
// rules out duplicate keys. A miss never consumes budget or mutates the VM.
fn (mut vm Machine) cached_json_pairs(pairs []Value) ?Value {
	record := &vm.json_cache.record
	if vm.config.disable_memo || record.bytes == 0 || vm.remaining < record.bytes
		|| pairs.len != 2 * record.fields.len {
		return none
	}
	for i, entry in record.fields {
		key := pairs[2 * i]
		item := pairs[2 * i + 1]
		if key.kind != .string_value || key.s == 'toJSON' || key.s != entry.key
			|| !isnil(item.obj) || !strict_equal(entry.value, item) {
			return none
		}
	}
	vm.remaining -= record.bytes
	return text(record.rendered)
}
