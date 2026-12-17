module ibex

import encoding.utf8
import json2
import math
import strconv
import strings

const json_size_limit = 1_048_576
const json_depth_limit = 64

fn (mut vm Machine) json_method(name string, args []Value) !Value {
	value := args[0] or { Value{} }
	option := args[1] or { Value{} }
	match name {
		'JSON.parse' {
			primitive := if value.kind == .string_value {
				value
			} else {
				vm.to_primitive(value, 'string')!
			}
			if primitive.kind == .symbol {
				return error('TypeError: cannot convert a Symbol to a string')
			}
			input := if primitive.kind == .string_value { primitive.s } else { primitive.str() }
			result := vm.json_parse(input)!
			if option.kind !in [.function, .native] { return result }
			return vm.json_revive(vm.json_holder(result, option)!, '', option, 0)
		}
		'JSON.stringify' {
			space := json_unbox(args[2] or { Value{} })
			list_length := if option.kind == .undefined {
				-1
			} else {
				vm.json_array_length(option)!
			}
			keys := if list_length < 0 {
				[]string{}
			} else {
				vm.json_property_list(option, list_length)!
			}
			root := vm.json_transform(vm.json_holder(value, option)!, '', value, option)!
			if root.kind in [.undefined, .native, .function, .symbol] { return Value{} }
			if args.len == 1 && json_data_object(root) {
				if vm.can_replay_json_record(root) {
					vm.remaining -= vm.json_cache.record.bytes
					return text(vm.json_cache.record.rendered)
				}
				if json_scalar_fields(root) { return vm.json_stringify_record(root) }
			}
			mut writer := JsonWriter{
				replacer: option
				filtered: list_length >= 0
				keys:     keys
				gap:      json_gap(space).bytes()
			}
			vm.json_write(root, mut writer)!
			return text(writer.out.bytestr())
		}
		else { return error('Unknown JSON method') }
	}
}

// The guest stores isolated UTF-16 units in WTF-8, including object keys.
// A strict JSON reader keeps them across the parse/revive/stringify boundary.
struct JsonReader {
	raw string
mut:
	pos int
}

fn invalid_json() IError {
	return error('SyntaxError: invalid JSON')
}

@[inline]
fn (mut p JsonReader) space() {
	for p.pos < p.raw.len && p.raw[p.pos] in [` `, `\t`, `\r`, `\n`] { p.pos++ }
}

@[inline]
fn (mut p JsonReader) take(c u8) bool {
	if p.pos >= p.raw.len || p.raw[p.pos] != c { return false }
	p.pos++
	return true
}

fn (mut p JsonReader) escape() !int {
	c := p.raw[p.pos] or { return invalid_json() }
	p.pos++
	match c {
		`"`, `/`, `\\` { return c }
		`n` { return `\n` }
		`t` { return `\t` }
		`b` { return `\b` }
		`f` { return `\f` }
		`r` { return `\r` }
		`u` {
			mut code := 0
			for _ in 0 .. 4 {
				x := p.raw[p.pos] or { return invalid_json() }
				p.pos++
				digit := match x {
					`0`...`9` { int(x) - 48 }
					`a`...`f` { int(x) - 87 }
					`A`...`F` { int(x) - 55 }
					else { return invalid_json() }
				}
				code = 16 * code + digit
			}
			return code
		}
		else { return invalid_json() }
	}
}

fn (mut p JsonReader) quoted() !string {
	if !p.take(`"`) { return invalid_json() }
	// Unescaped keys and strings need a single copy, without a builder.
	start := p.pos
	for p.pos < p.raw.len {
		c := p.raw[p.pos]
		if c == `"` {
			p.pos++
			return p.raw[start..p.pos - 1]
		}
		if c < 32 { return invalid_json() }
		if c == `\\` || (c == 0xed && wtf8_surrogate_at(p.raw, p.pos) >= 0) { break }
		p.pos++
	}
	mut out := strings.new_builder(p.pos - start + 16)
	if p.pos > start { out.write_string(p.raw[start..p.pos]) }
	mut high := -1
	for p.pos < p.raw.len {
		c := p.raw[p.pos]
		if c < 32 { return invalid_json() }
		lone := if c == 0xed { wtf8_surrogate_at(p.raw, p.pos) } else { -1 }
		p.pos++
		if c != `\\` && lone < 0 {
			if high >= 0 {
				out.write_string(wtf8_scalar(high))
				high = -1
			}
			if c == `"` { return out.str() }
			out.write_u8(c)
			continue
		}
		mut code := if lone >= 0 {
			p.pos += 2
			lone
		} else {
			p.escape()!
		}
		if high >= 0 {
			if code >= 0xdc00 && code <= 0xdfff {
				code = 0x10000 + (high - 0xd800) * 1024 + (code - 0xdc00)
			} else {
				out.write_string(wtf8_scalar(high))
			}
			high = -1
		}
		if code >= 0xd800 && code <= 0xdbff {
			high = code
		} else {
			out.write_string(wtf8_scalar(code))
		}
	}
	return invalid_json()
}

fn (mut p JsonReader) digits() ! {
	start := p.pos
	for p.pos < p.raw.len && p.raw[p.pos].is_digit() { p.pos++ }
	if start == p.pos { return invalid_json() }
}

fn (mut p JsonReader) number() !Value {
	start := p.pos
	negative := p.take(`-`)
	// Up to 15 decimal digits are exact in binary64. Keep the sign separate
	// so that the integer fast path also handles negative zero.
	first := p.pos
	mut n := i64(0)
	if !p.take(`0`) {
		for p.pos < p.raw.len && p.raw[p.pos].is_digit() && p.pos - first < 15 {
			n = n * 10 + i64(p.raw[p.pos] - `0`)
			p.pos++
		}
		if first == p.pos { return invalid_json() }
	}
	if p.pos == p.raw.len || (p.raw[p.pos] !in [`.`, `e`, `E`] && !p.raw[p.pos].is_digit()) {
		return num(if negative { -f64(n) } else { f64(n) })
	}
	if p.raw[p.pos].is_digit() {
		if p.raw[first] == `0` { return invalid_json() }
		p.digits()!
	}
	if p.take(`.`) { p.digits()! }
	if p.take(`e`) || p.take(`E`) {
		if !p.take(`+`) { p.take(`-`) }
		p.digits()!
	}
	// Syntactically valid numeric literals outside binary64's finite range
	// produce +/-Infinity, as they do in JavaScript expressions.
	x := strconv.atof64(p.raw[start..p.pos], allow_overflow: true, allow_extra_chars: false) or { return invalid_json() }
	return num(x)
}

fn (mut vm Machine) json_read(mut p JsonReader, depth int) !Value {
	p.space()
	c := p.raw[p.pos] or { return invalid_json() }
	match c {
		`"` { return text(p.quoted()!) }
		`n`, `t`, `f` {
			word := match c {
				`n` { 'null' }
				`t` { 'true' }
				else { 'false' }
			}
			if p.pos + word.len > p.raw.len || p.raw[p.pos..p.pos + word.len] != word {
				return invalid_json()
			}
			p.pos += word.len
			return if c == `n` { null_value() } else { boolean(c == `t`) }
		}
		`[`, `{` {
			if depth >= json_depth_limit { return error('RangeError: JSON nesting exceeds 64') }
			vm.charge(192)!
			p.pos++
			p.space()
			mut cell := &Cell{}
			array := c == `[`
			end := if array { u8(`]`) } else { u8(`}`) }
			if !p.take(end) {
				for {
					vm.charge(96)!
					if array {
						cell.items << vm.json_read(mut p, depth + 1)!
					} else {
						key := p.quoted()!
						p.space()
						if !p.take(`:`) { return invalid_json() }
						cell.fields[key] = vm.json_read(mut p, depth + 1)!
					}
					p.space()
					if p.take(end) { break }
					if !p.take(`,`) { return invalid_json() }
					p.space()
				}
			}
			return Value{ kind: if array { Kind.array } else { Kind.object }, obj: cell }
		}
		`-`, `0`...`9` { return p.number() }
		else { return invalid_json() }
	}
}

fn (mut vm Machine) json_string(s string, mut out []u8) ! {
	if s.len > json_size_limit - out.len {
		return error('RangeError: invalid or oversized JSON string')
	}
	vm.charge(2 + 6 * s.len)!
	if utf8.validate_str(s) {
		json2.encode_append(s, mut out)
		return
	}
	if !utf8.validate_str(well_formed_string(s)) { return error('RangeError: invalid JSON string') }
	// Split only at lone units. Ordinary spans retain the same control
	// escapes as the UTF-8 fast path, without introducing extra quotes.
	out << `"`
	mut start := 0
	for i := 0; i < s.len; i++ {
		if s[i] != 0xed { continue }
		code := wtf8_surrogate_at(s, i)
		if code < 0 { continue }
		if i > start { json_span(s[start..i], mut out) }
		out << r'\u'.bytes()
		out << code.hex().bytes()
		i += 2
		start = i + 1
	}
	if start < s.len { json_span(s[start..], mut out) }
	out << `"`
}

fn json_span(s string, mut out []u8) {
	mut quoted := []u8{}
	json2.encode_append(s, mut quoted)
	out << quoted[1..quoted.len - 1]
}

// Both hooks see the root under the empty string key of a fresh holder.
fn (mut vm Machine) json_holder(root Value, hook Value) !Value {
	if hook.kind !in [.native, .function] { return Value{} }
	vm.charge(224)!
	return object({
		'': root
	})
}

// The reviver visits children before their parent. Snapshot the keys or length,
// then fetch each value just before visiting it, since hooks may mutate siblings.
fn (mut vm Machine) json_revive(holder Value, key string, reviver Value, depth int) !Value {
	value := vm.get_property(holder, key)!
	if value.kind in [.array, .object] && !isnil(value.obj) {
		if depth >= json_depth_limit { return error('RangeError: JSON nesting exceeds 64') }
		if value.kind == .array {
			vm.materialize_array(value)!
			length := value.obj.items.len
			for i in 0 .. length {
				vm.json_revive_child(value, i.str(), reviver, depth + 1)!
			}
		} else {
			for k in vm.own_keys(value, true)! {
				vm.json_revive_child(value, k, reviver, depth + 1)!
			}
		}
	}
	if reviver.kind == .native { vm.step()! }
	return vm.call_with_this(reviver, holder, [text(key), value])
}

fn (mut vm Machine) json_revive_child(holder Value, key string, reviver Value, depth int) ! {
	next := vm.json_revive(holder, key, reviver, depth)!
	if next.kind == .undefined {
		vm.delete_property(holder, key)!
		return
	}
	// A hook can freeze its holder. CreateDataProperty then silently fails.
	if !property_flags(holder, key).configurable { return }
	if holder.obj.non_extensible && !own_property(holder, key) { return }
	if key in holder.obj.meta().descriptors {
		mut cell := holder.obj
		mut meta := cell.ensure_meta()
		meta.descriptors.delete(key)
	}
	vm.set_property(holder, key, next)!
}

fn json_unbox(v Value) Value {
	if v.kind == .object && !isnil(v.obj) && v.obj.boxed in [.string_value, .number, .boolean,
		.bigint] && v.obj.items.len > 0 {
		return v.obj.items[0]
	}
	return v
}

// Use -1 for non-arrays, keeping an empty property list distinct from no
// list. Array proxies expose a length through ordinary property access.
fn (mut vm Machine) json_array_length(v Value) !int {
	if v.kind == .array && !isnil(v.obj) {
		vm.materialize_array(v)!
		return v.obj.items.len
	}
	if v.is_proxy() && vm.proxy_is_array(v)! {
		n := vm.get_property(v, 'length')!.to_number()
		if math.is_nan(n) || n <= 0 { return 0 }
		return vm.array_length(math.trunc(n))
	}
	return -1
}

struct JsonWriter {
	filtered bool
	replacer Value
	keys     []string
	gap      []u8
mut:
	out  []u8      = []u8{cap: 64}
	path []voidptr = []voidptr{cap: 4}
}

// Replacer arrays are ordered property lists, even for nested objects. Keep
// the first occurrence of each string or numeric name. Arrays ignore the list.
fn (mut vm Machine) json_property_list(option Value, length int) ![]string {
	mut keys := []string{}
	if length <= 0 { return keys }
	mut seen := map[string]bool{}
	for i in 0 .. length {
		field := json_unbox(vm.get_property(option, i.str())!)
		if field.kind !in [.number, .string_value] { continue }
		k := field.str()
		vm.charge(32 + k.len)!
		if k !in seen {
			seen[k] = true
			keys << k
		}
	}
	return keys
}

fn json_gap(value Value) string {
	if value.kind == .number && value.n >= 1 {
		return ' '.repeat(if value.n >= 10 { 10 } else { int(value.n) })
	}
	if value.kind != .string_value { return '' }
	// Limit indentation to ten UTF-16 code units without splitting a UTF-8 scalar.
	mut end, mut units := 0, 0
	for end < value.s.len && units < 10 {
		width := math.max(1, utf8_char_len(value.s[end]))
		units += if width == 4 { 2 } else { 1 }
		if units > 10 || end + width > value.s.len { break }
		end += width
	}
	return value.s[..end]
}

// Apply toJSON, then the replacer. Only the resulting value is considered
// for omission or circularity, so either hook can safely remove a cycle.
fn (mut vm Machine) json_transform(holder Value, key string, value Value, replacer Value) !Value {
	mut item := value
	if value.kind in [.object, .array, .function] && !isnil(value.obj) {
		to_json := vm.get_property(value, 'toJSON')!
		if to_json.kind in [.function, .native] {
			if to_json.kind == .native { vm.step()! }
			item = vm.call_with_this(to_json, value, [text(key)])!
		}
	}
	if replacer.kind in [.function, .native] {
		if replacer.kind == .native { vm.step()! }
		item = vm.call_with_this(replacer, holder, [text(key), item])!
	}
	return json_unbox(item)
}

fn (mut vm Machine) json_line(mut w JsonWriter, depth int) ! {
	if w.gap.len == 0 { return }
	size := 1 + w.gap.len * depth
	if size > json_size_limit - w.out.len { return error('RangeError: JSON exceeds 1 MiB') }
	vm.charge(size)!
	w.out << `\n`
	for _ in 0 .. depth { w.out << w.gap }
}

// A scalar record cannot mutate while being serialized. Walk its fields
// directly when enumeration order is insertion order and no hooks can run.
fn json_data_object(value Value) bool {
	return value.kind == .object && !isnil(value.obj) && value.obj.meta().descriptors.len == 0
		&& value.obj.boxed == .undefined && !value.obj.is_arguments && !value.is_proxy()
		&& !value.is_typed() && !value.is_collection() && !value.is_promise()
}

fn json_scalar_fields(value Value) bool {
	for key, item in value.obj.fields {
		if !isnil(item.obj) || (key.len > 0 && key[0].is_digit()) || item.kind !in [
			.number,
			.string_value,
			.boolean,
			.null_value,
			.undefined,
		] {
			return false
		}
	}
	return true
}

fn (mut vm Machine) json_record(value Value, mut w JsonWriter) ! {
	// Match own_keys and the generic serializer's guest allocation charges.
	vm.charge(24 * value.obj.fields.len)!
	w.out << `{`
	mut comma := false
	for key, item in value.obj.fields {
		vm.charge(8 + key.len)!
		if item.kind == .undefined { continue }
		if comma { w.out << `,` }
		comma = true
		vm.json_string(key, mut w.out)!
		w.out << `:`
		vm.json_write(item, mut w)!
	}
	w.out << `}`
}

fn json_integer(n i64, mut out []u8) {
	mut magnitude := n
	if magnitude < 0 {
		out << `-`
		magnitude = -magnitude
	}
	mut digits := [16]u8{}
	mut i := digits.len
	for {
		i--
		digits[i] = u8(magnitude % 10) + `0`
		magnitude /= 10
		if magnitude == 0 { break }
	}
	for i < digits.len {
		out << digits[i]
		i++
	}
}

// Track only the current path, so shared subtrees remain serializable.
fn (mut vm Machine) json_write(value Value, mut w JsonWriter) ! {
	vm.charge(32)!
	match value.kind {
		.bigint { return error('TypeError: cannot serialize BigInt') }
		.undefined, .null_value, .native, .function, .symbol { w.out << 'null'.bytes() }
		.number, .boolean {
			if value.kind == .number && value.n >= -9007199254740991.0 && value.n <= 9007199254740991.0
				&& f64(i64(value.n)) == value.n {
				json_integer(i64(value.n), mut w.out)
			} else if math.is_nan(value.n) || math.is_inf(value.n, 0) {
				w.out << 'null'.bytes()
			} else {
				w.out << value.str().bytes()
			}
		}
		.string_value { vm.json_string(value.s, mut w.out)! }
		.array, .object {
			if isnil(value.obj) || voidptr(value.obj) in w.path {
				return error('TypeError: circular JSON structure')
			}
			depth := w.path.len
			if depth >= json_depth_limit { return error('RangeError: JSON nesting exceeds 64') }
			w.path << voidptr(value.obj)
			length := vm.json_array_length(value)!
			if length >= 0 {
				w.out << `[`
				for i in 0 .. length {
					if i > 0 { w.out << `,` }
					vm.json_line(mut w, depth + 1)!
					key := i.str()
					item := vm.json_transform(value, key, vm.get_property(value, key)!, w.replacer)!
					vm.json_write(item, mut w)!
				}
				if length > 0 { vm.json_line(mut w, depth)! }
				w.out << `]`
			} else if !w.filtered && w.gap.len == 0 && w.replacer.kind !in [.native, .function] && json_data_object(value) && json_scalar_fields(value) {
				vm.json_record(value, mut w)!
			} else {
				w.out << `{`
				mut comma := false
				keys := if w.filtered { w.keys } else { vm.own_keys(value, true)! }
				for k in keys {
					vm.charge(8 + k.len)!
					item := vm.json_transform(value, k, vm.get_property(value, k)!, w.replacer)!
					if item.kind in [.undefined, .function, .native, .symbol] { continue }
					if comma { w.out << `,` }
					comma = true
					vm.json_line(mut w, depth + 1)!
					vm.json_string(k, mut w.out)!
					w.out << `:`
					if w.gap.len > 0 { w.out << ` ` }
					vm.json_write(item, mut w)!
				}
				if comma { vm.json_line(mut w, depth)! }
				w.out << `}`
			}
			w.path.pop()
		}
	}
	if w.out.len > json_size_limit { return error('RangeError: JSON exceeds 1 MiB') }
}
