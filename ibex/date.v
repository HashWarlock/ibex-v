module ibex

import math

// Setters replace this immutable value. Session checkpoints retain the
// original pointer, including when several guest references share a Date.
@[heap]
struct DateValue {
	ms f64
}

const date_components = ['FullYear', 'Month', 'Date', 'Hours', 'Minutes', 'Seconds', 'Milliseconds']
const date_extra_methods = ['toDateString', 'toTimeString', 'toUTCString', 'toGMTString', 'toString',
	'toISOString', 'toJSON', 'toLocaleString', 'toLocaleDateString', 'toLocaleTimeString', 'valueOf',
	'getTimezoneOffset', 'getTime', 'setTime', 'getDay', 'getUTCDay', 'getYear', 'setYear']

fn (v Value) is_date() bool {
	return v.kind == .object && !isnil(v.obj) && !isnil(v.obj.date)
}

fn (v Value) date_string() string {
	if !v.is_date() || math.is_nan(v.obj.date.ms) { return 'Invalid Date' }
	return date_fields(v.obj.date.ms).format_date('toString')
}

fn (mut vm Machine) date_number(arg Value) !f64 {
	value := vm.to_primitive(arg, 'number')!
	if value.kind in [.symbol, .bigint] {
		return error('TypeError: expected a numeric date component')
	}
	return value.to_number()
}

fn (mut vm Machine) date_from_args(args []Value) !f64 {
	mut parts := []f64{}
	for i, arg in args {
		if i >= 7 { break }
		parts << vm.date_number(arg)!
	}
	return date_make(parts, true)
}

fn (mut vm Machine) date_constructor(args []Value) !Value {
	mut ms := date_clip(f64(vm.config.now_ms))
	if args.len == 1 {
		arg := if args[0].is_date() {
			num(args[0].obj.date.ms)
		} else {
			vm.to_primitive(args[0], 'default')!
		}
		ms = if arg.kind == .string_value {
			date_parse(arg.str())
		} else {
			date_clip(vm.date_number(arg)!)
		}
	} else if args.len > 1 {
		ms = vm.date_from_args(args)!
	}
	vm.charge(16384)!
	mut cell := &Cell{ date: &DateValue{ ms: ms } }
	cell.fields['constructor'] = native_fn('Date')
	for method in date_extra_methods {
		cell.fields[method] = Value{ kind: .native, label: 'date.' + method, obj: cell }
	}
	for prefix in ['get', 'set', 'getUTC', 'setUTC'] {
		for name in date_components {
			key := prefix + name
			cell.fields[key] = Value{ kind: .native, label: 'date.' + key, obj: cell }
		}
	}
	for key, _ in cell.fields {
		mut extra1 := cell.ensure_meta()
		extra1.descriptors[key] = PropertyFlags{ enumerable: false }
	}
	primitive := well_known_symbol('toPrimitive')
	mut extra2 := cell.ensure_meta()
	extra2.symbol_slots[u64(primitive.n)] = Value{ kind: .native, label: 'date.toPrimitive', obj: cell }
	return Value{ kind: .object, obj: cell }
}

fn (mut vm Machine) clone_date(input Value) !Value {
	return vm.date_constructor([input])
}

fn (mut vm Machine) date_adjust(ms f64, method string, args []Value) !f64 {
	first := args[0] or { Value{} }
	if method == 'setTime' { return date_clip(vm.date_number(first)!) }
	key := method[3..].trim_string_left('UTC')
	start := if key == 'Year' { 0 } else { date_components.index(key) }
	if start < 0 { return error('TypeError: invalid date setter') }
	if math.is_nan(ms) && start != 0 { return math.nan() }
	d := date_fields(if math.is_nan(ms) { 0.0 } else { ms })
	mut values := [f64(d.year), d.month, d.day, d.hour, d.minute, d.second, d.ms]
	end := if key == 'Year' {
		1
	} else if start < 3 {
		3
	} else {
		7
	}
	values[start] = vm.date_number(first)!
	for i := 1; i < args.len && start + i < end; i++ {
		values[start + i] = vm.date_number(args[i])!
	}
	return date_make(values, key == 'Year')
}

fn (mut vm Machine) date_call(callee Value, args []Value) !Value {
	first := args[0] or { Value{} }
	match callee.label {
		'Date' {
			ms := date_clip(f64(vm.config.now_ms))
			vm.charge(96)!
			return text(if math.is_nan(ms) {
				'Invalid Date'
			} else {
				date_fields(ms).format_date('toString')
			})
		}
		'Date.parse' {
			primitive := vm.to_primitive(first, 'string')!
			if primitive.kind == .symbol {
				return error('TypeError: cannot parse a Symbol as a date')
			}
			return num(date_parse(primitive.str()))
		}
		'Date.UTC' { return num(vm.date_from_args(args)!) }
		else {}
	}
	mut cell := callee.obj
	if isnil(cell) || isnil(cell.date) { return error('TypeError: invalid Date receiver') }
	ms := cell.date.ms
	method := callee.label[5..]
	if method in ['getTime', 'valueOf'] { return num(ms) }
	if method.starts_with('set') {
		next := vm.date_adjust(ms, method, args)!
		vm.charge(8)!
		cell.date = &DateValue{ ms: next }
		return num(next)
	}
	if method == 'toPrimitive' {
		if first.kind != .string_value || first.s !in ['default', 'string', 'number'] {
			return error('TypeError: invalid Date conversion hint')
		}
		if first.s == 'number' { return num(ms) }
	}
	if math.is_nan(ms) {
		if method == 'toISOString' { return error('RangeError: invalid time value') }
		if method == 'toJSON' { return null_value() }
		if method.starts_with('get') { return num(ms) }
		return text('Invalid Date')
	}
	fields := date_fields(ms)
	if method.starts_with('get') {
		key := method[3..].trim_string_left('UTC')
		return num(match key {
			'FullYear' { fields.year }
			'Year' { fields.year - 1900 }
			'Month' { fields.month }
			'Date' { fields.day }
			'Day' { fields.weekday }
			'Hours' { fields.hour }
			'Minutes' { fields.minute }
			'Seconds' { fields.second }
			'Milliseconds' { fields.ms }
			'TimezoneOffset' { 0 }
			else { return error('TypeError: invalid date getter') }
		})
	}
	vm.charge(96)!
	return text(if method in ['toISOString', 'toJSON'] {
		fields.iso_text()
	} else {
		fields.format_date(method)
	})
}
