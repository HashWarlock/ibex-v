module ibex

import math
import math.bits

fn native_fn(name string) Value {
	return Value{ kind: .native, label: name }
}

const math_methods = ['abs', 'floor', 'ceil', 'round', 'trunc', 'sqrt', 'pow', 'min', 'max', 'sin',
	'cos', 'tan', 'log', 'exp', 'random', 'sign', 'hypot', 'imul', 'clz32', 'cbrt', 'log10', 'log2',
	'atan2', 'asin', 'acos', 'atan', 'fround', 'acosh', 'asinh', 'atanh', 'cosh', 'sinh', 'tanh',
	'log1p', 'expm1']

fn namespace(name string, methods []string) Value {
	mut cell := &Cell{}
	for method in methods {
		cell.fields[method] = native_fn(name + '.' + method)
	}
	if name == 'Math' {
		cell.fields['PI'] = num(math.pi)
		cell.fields['E'] = num(math.e)
		cell.fields['SQRT2'] = num(math.sqrt(2))
		cell.fields['SQRT1_2'] = num(math.sqrt(0.5))
		cell.fields['LN2'] = num(math.log(2))
		cell.fields['LN10'] = num(math.log(10))
		cell.fields['LOG2E'] = num(math.log2(math.e))
		cell.fields['LOG10E'] = num(math.log10(math.e))
	}
	if name == 'console' { return Value{ kind: .object, obj: cell } }
	mut meta := cell.ensure_meta()
	for key, item in cell.fields {
		method := item.kind == .native
		meta.descriptors[key] = PropertyFlags{ enumerable: false, writable: method, configurable: method }
	}
	if name in ['Math', 'Reflect', 'JSON'] {
		tag := well_known_symbol('toStringTag')
		meta.symbol_slots[u64(tag.n)] = text(name)
		meta.symbol_keys[u64(tag.n)] = tag
	}
	return Value{ kind: .object, obj: cell }
}

// This sentinel never crosses a realm boundary. A lookup replaces it with
// the realm's own object. A checkpoint forces the remaining slots so that
// restoring it also preserves identities acquired by the host afterwards.
const deferred_intrinsic = &Cell{}

fn error_prototype(name string) Value {
	mut cell := &Cell{ non_extensible: true, sealed: true, frozen: true }
	cell.fields['name'] = text(name)
	cell.fields['message'] = text('')
	cell.fields['toString'] = Value{ kind: .native, label: '#errorText', obj: cell }
	cell.fields['constructor'] = native_fn(name)
	mut meta := cell.ensure_meta()
	for key, _ in cell.fields { meta.descriptors[key] = PropertyFlags{ enumerable: false } }
	return Value{ kind: .object, obj: cell }
}

fn (vm &Machine) load_intrinsic(key string) Value {
	mut root := vm.root
	current := root.values[key] or { return Value{} }
	if voidptr(current.obj) != voidptr(deferred_intrinsic) { return current }
	value := match key {
		'console' { namespace('console', ['log', 'info', 'warn', 'error']) }
		'JSON' { namespace('JSON', ['parse', 'stringify']) }
		'Math' {
			namespace('Math', math_methods)
		}
		'Reflect' { namespace('Reflect', reflect_methods) }
		'#ArrayPrototype' { intrinsic_prototype(.array, false) }
		'#ArrayBufferPrototype' { array_buffer_prototype() }
		'#FunctionPrototype' { function_prototype() }
		'#AsyncGeneratorPrototype', '#AsyncGeneratorFunctionPrototype' {
			// Create both cells together so the function's prototype field and
			// the generator chain share one object in either lookup order. Leave
			// an explicit host override of the other binding untouched.
			proto := async_generator_prototype()
			for name in ['#AsyncGeneratorPrototype', '#AsyncGeneratorFunctionPrototype'] {
				other := root.values[name] or { continue }
				if voidptr(other.obj) != voidptr(deferred_intrinsic) { continue }
				root.values[name] = if name == '#AsyncGeneratorPrototype' {
					proto
				} else {
					object({ 'prototype': proto })
				}
			}
			return root.values[key] or { Value{} }
		}
		'#RegExpPrototype' { builtin_prototype('RegExp', ['exec', 'test', 'toString'], 'regex.') }
		'#PromisePrototype' {
			builtin_prototype('Promise', ['then', 'catch', 'finally'], 'promise:')
		}
		'#collection:MapPrototype' {
			builtin_prototype('collection:Map', ['get', 'set', 'entries', 'keys', 'values', 'has',
				'clear', 'delete', 'forEach'], 'coll:')
		}
		'#collection:SetPrototype' {
			builtin_prototype('collection:Set', ['add', 'entries', 'keys', 'values', 'has', 'clear',
				'delete', 'forEach'], 'coll:')
		}
		else {
			if !key.starts_with('#') || !key.ends_with('Prototype') { return Value{} }
			error_prototype(key[1..key.len - 'Prototype'.len])
		}
	}
	root.values[key] = value
	return value
}

fn (vm &Machine) materialize_builtins() {
	for key, value in vm.root.values {
		if voidptr(value.obj) == voidptr(deferred_intrinsic) {
			vm.load_intrinsic(key)
		}
	}
}

fn builtins() map[string]Value {
	lazy := Value{ kind: .object, obj: deferred_intrinsic }
	mut globals := {
		'Function':                         native_fn('Function')
		'#FunctionPrototype':               Value{ kind: .native, label: '#FunctionPrototype', obj: deferred_intrinsic }
		'#RegExpPrototype':                 lazy
		'#PromisePrototype':                lazy
		'#collection:MapPrototype':         lazy
		'#collection:SetPrototype':         lazy
		'#ArrayBufferPrototype':            lazy
		'#AsyncGeneratorPrototype':         lazy
		'#AsyncGeneratorFunctionPrototype': lazy
		'structuredClone':                  native_fn('structuredClone')
		'encodeURI':                        native_fn('encodeURI')
		'encodeURIComponent':               native_fn('encodeURIComponent')
		'decodeURI':                        native_fn('decodeURI')
		'decodeURIComponent':               native_fn('decodeURIComponent')
		'Proxy':                            native_fn('Proxy')
		'BigInt':                           native_fn('BigInt')
		'Symbol':                           native_fn('Symbol')
		'Promise':                          native_fn('Promise')
		'queueMicrotask':                   native_fn('promise:queueMicrotask')
		'RegExp':                           native_fn('RegExp')
		'#RegExp':                          native_fn('#RegExp')
		'#construct':                       native_fn('#construct')
		'#ObjectPrototype':                 intrinsic_prototype(.object, true)
		'#ArrayPrototype':                  lazy
		'#StringPrototype':                 intrinsic_prototype(.object, false)
		'#NumberPrototype':                 intrinsic_prototype(.object, false)
		'#BooleanPrototype':                intrinsic_prototype(.object, false)
		'#isArray':                         native_fn('Array.isArray')
		'undefined':                        Value{}
		'NaN':                              num(math.nan())
		'Infinity':                         num(math.inf(1))
		'console':                          lazy
		'JSON':                             lazy
		'Date':                             native_fn('Date')
		'Math':                             lazy
		'Object':                           native_fn('Object')
		'Reflect':                          lazy
		'Array':                            native_fn('Array')
		'Number':                           native_fn('Number')
		'Boolean':                          native_fn('Boolean')
		'String':                           native_fn('String')
		'isNaN':                            native_fn('isNaN')
		'isFinite':                         native_fn('isFinite')
		'parseInt':                         native_fn('parseInt')
		'parseFloat':                       native_fn('parseFloat')
	}
	for name in error_types { globals['#' + name + 'Prototype'] = lazy }
	for name in collection_names { globals[name] = native_fn('collection:' + name) }
	for name in typed_names { globals[name] = native_fn('typed:' + name) }
	for name in internal_names { globals[name] = native_fn('#internal:' + name) }
	return globals
}

fn (mut vm Machine) builtin(callee Value, args []Value) !Value {
	if args.len == 1 && args[0].kind == .number {
		n := args[0].n
		match callee.label {
			'Math.round' { return num(js_round(n)) }
			'Math.abs' { return num(math.abs(n)) }
			'Math.ceil' { return num(math.ceil(n)) }
			'Math.floor' { return num(math.floor(n)) }
			'Math.sqrt' { return num(math.sqrt(n)) }
			'Math.trunc' { return num(math.trunc(n)) }
			else {}
		}
	}
	name := callee.label
	if name == 'Function' { return error('TypeError: dynamic Function constructor is unavailable') }
	if name == '#FunctionPrototype' { return Value{} }
	if name == '#throwTypeError' { return error('TypeError: restricted function property') }
	if name == 'structuredClone' { return vm.structured_clone(args) }
	if name in ['encodeURI', 'encodeURIComponent', 'decodeURI', 'decodeURIComponent'] {
		return vm.uri_operation(name, args[0] or { Value{} })
	}
	if name in ['Date', 'Date.UTC', 'Date.parse'] || name.starts_with('date.') {
		return vm.date_call(callee, args)
	}
	if name == 'Proxy' { return error('TypeError: Proxy requires new') }
	if name == 'Proxy.revocable' { return vm.proxy_revocable(args) }
	if name == '#proxyRevoke' { return vm.proxy_revoke(callee) }
	if name == 'Symbol' || name == 'Object.getOwnPropertySymbols' || name.starts_with('Symbol.') {
		return vm.symbol_call(callee, args)
	}
	if name == 'BigInt' || name.starts_with('BigInt.') || name.starts_with('bigint.') {
		return vm.bigint_call(callee, args)
	}
	if name == 'Promise' { return error('TypeError: Promise requires new') }
	if name.starts_with('promise:') { return vm.promise_call(callee, args) }
	if name in ['RegExp', '#RegExp'] { return vm.regex_constructor(args) }
	if name.starts_with('regex.') { return vm.regex_call(callee, args) }
	if name == '#construct' { return vm.construct(args) }
	if name.starts_with('#internal:') { return vm.internal_call(callee, args) }
	if name.starts_with('coll:') { return vm.collection_call(callee, args) }
	if name.starts_with('collection:') {
		return error('TypeError: collection constructor requires new')
	}
	if name.starts_with('view:') { return vm.typed_call(callee, args) }
	if name.starts_with('typed:') {
		return error('TypeError: typed array constructor requires new')
	}
	if name.starts_with('object.') {
		return vm.object_instance(Value{ kind: .object, obj: callee.obj }, name, args)
	}
	if name.starts_with('Object.') || name.starts_with('Reflect.') {
		return vm.object_method(name, args)
	}
	if name.starts_with('JSON.') { return vm.json_method(name, args) }
	if name.starts_with('host:') {
		handler := vm.host.functions[name[5..]] or {
			vm.exit_code = 6
			return error('Host capability unavailable: ' + name[5..])
		}
		return handler(args)
	}
	if name.starts_with('console.') {
		if !vm.config.allow_console {
			vm.exit_code = 6
			return error('Console capability denied')
		}
		vm.charge(32)!
		mut parts := []string{}
		for arg in args {
			s := arg.str()
			vm.charge(s.len + 1)!
			parts << well_formed_string(s)
		}
		vm.logs << parts.join(' ')
		vm.log_levels << name[8..]
		return Value{}
	}
	if name.starts_with('array.') { return vm.array_method(callee, args) }
	if name.starts_with('string.') { return vm.string_method(callee, args) }
	first := args[0] or { Value{} }
	match name {
		'Date.now' { return num(f64(vm.config.now_ms)) }
		'Math.random' {
			// Match the seeded xorshift64 stream in Expo Ibex.
			mut x := if vm.state == 0 { u64(0x9e3779b97f4a7c15) } else { vm.state }
			x ^= x << 13
			x ^= x >> 7
			x ^= x << 17
			vm.state = x
			return num(f64(x >> 11) / 9007199254740992.0)
		}
		'Array' { return vm.array_constructor(args) }
		'Array.from' { return vm.array_from(args) }
		'Array.of' {
			vm.charge(128 + 64 * args.len)!
			return array_value(args)
		}
		'parseInt' {
			return num(js_parse_int(first.str().trim_left(js_spaces), i32(uint32_bits((args[1] or { Value{} }).to_number()))))
		}
		'parseFloat' { return num(js_parse_float(first.str().trim_left(js_spaces))) }
		'Number.isNaN' { return boolean(first.kind == .number && math.is_nan(first.n)) }
		'Number.isInteger', 'Number.isSafeInteger', 'Number.isFinite' {
			if first.kind != .number || math.is_nan(first.n) || math.is_inf(first.n, 0) {
				return boolean(false)
			}
			if name == 'Number.isFinite' { return boolean(true) }
			return boolean(math.trunc(first.n) == first.n && (name != 'Number.isSafeInteger' || math.abs(first.n) <= 9007199254740991.0))
		}
		'boolean.toString' { return text((callee.n != 0).str()) }
		'boolean.valueOf' { return boolean(callee.n != 0) }
		'number.valueOf' { return num(callee.n) }
		'number.toFixed', 'number.toPrecision', 'number.toExponential' {
			return vm.format_number(name, callee.n, first)
		}
		'number.toString' { return number_to_string(callee.n, first) }
		'Array.isArray' {
			if first.is_proxy() { return boolean(vm.proxy_is_array(first)!) }
			return boolean(first.kind == .array && !isnil(first.obj) && !first.obj.is_arguments)
		}
		'Object' {
			if first.kind in [.array, .object, .function, .native] { return first }
			if first.kind in [.string_value, .number, .boolean] {
				return vm.boxed_constructor(builtin_tag(first), [first])
			}
			vm.charge(128)!
			return object({})
		}
		'Number' {
			if first.kind == .bigint { return num(parse_number_string(first.s)) }
			return if args.len == 0 { num(0) } else { num(first.to_number()) }
		}
		'String.raw' { return vm.string_raw(args) }
		'String.fromCharCode', 'String.fromCodePoint' {
			return vm.string_from_codes(args, name == 'String.fromCodePoint')
		}
		'String' { return if args.len == 0 { text('') } else { text(first.str()) } }
		'Boolean' { return boolean(first.truthy()) }
		else {}
	}
	x := first.to_number()
	match name {
		'isNaN' { return boolean(math.is_nan(x)) }
		'isFinite' { return boolean(!math.is_nan(x) && !math.is_inf(x, 0)) }
		'Math.abs' { return num(math.abs(x)) }
		'Math.floor' { return num(math.floor(x)) }
		'Math.ceil' { return num(math.ceil(x)) }
		'Math.round' { return num(js_round(x)) }
		'Math.trunc' { return num(math.trunc(x)) }
		'Math.sqrt' { return num(math.sqrt(x)) }
		'Math.pow' { return binary('**', num(x), args[1] or { Value{} }) }
		'Math.sign' { return num(if x == 0 || math.is_nan(x) { x } else { math.copysign(1, x) }) }
		'Math.fround' { return num(f64(f32(x))) }
		'Math.acosh' { return num(math.acosh(x)) }
		'Math.asinh' { return num(math.asinh(x)) }
		'Math.atanh' { return num(math.atanh(x)) }
		'Math.cosh' { return num(math.cosh(x)) }
		'Math.sinh' { return num(math.sinh(x)) }
		'Math.tanh' { return num(math.tanh(x)) }
		'Math.log1p' { return num(math.log1p(x)) }
		'Math.expm1' { return num(math.expm1(x)) }
		'Math.asin' { return num(math.asin(x)) }
		'Math.acos' { return num(math.acos(x)) }
		'Math.atan' { return num(math.atan(x)) }
		'Math.cbrt' { return num(math.cbrt(x)) }
		'Math.log10' { return num(math.log10(x)) }
		'Math.log2' { return num(math.log2(x)) }
		'Math.atan2' { return num(math.atan2(x, (args[1] or { Value{} }).to_number())) }
		'Math.hypot' {
			mut result := f64(0)
			for arg in args { result = math.hypot(result, arg.to_number()) }
			return num(result)
		}
		'Math.imul' {
			return num(i32(uint32_bits(x) * uint32_bits((args[1] or { Value{} }).to_number())))
		}
		'Math.clz32' { return num(bits.leading_zeros_32(uint32_bits(x))) }
		'Math.sin' { return num(math.sin(x)) }
		'Math.cos' { return num(math.cos(x)) }
		'Math.tan' { return num(math.tan(x)) }
		'Math.exp' { return num(math.exp(x)) }
		'Math.log' { return num(math.log(x)) }
		'Math.min', 'Math.max' {
			minimizing := name == 'Math.min'
			mut result := math.inf(if minimizing { 1 } else { -1 })
			for arg in args {
				n := arg.to_number()
				if math.is_nan(n) { return num(n) }
				if (minimizing && n < result) || (!minimizing && n > result) || (n == 0 && result == 0 && math.signbit(n) == minimizing) {
					result = n
				}
			}
			return num(result)
		}
		else { return error('Unknown native function: ' + name) }
	}
}
