module ibex

// A class captures its base and computed keys in a private lexical scope.
// Instance and static fields each compile to one initializer, run in source order.
struct ClassMethod {
	key          string
	index        int
	static_      bool
	accessor     string
	dynamic_name bool
	line         int
}

fn (mut c Compiler) member_key(line int) !string {
	if c.take('[') {
		c.expression(1)!
		c.expect(']')!
		return '<computed>'
	}
	key := c.current()
	if key.kind !in [.word, .number, .text] {
		return c.problem('expected member name')
	}
	c.pos++
	c.literal_text(key.s, line)
	return if key.kind == .word { key.s } else { '<method>' }
}

fn (mut c Compiler) member_access(line int) ! {
	if c.take('#') {
		if c.class_depth == 0 { return c.problem('private name outside class') }
		name := c.word()!
		c.emit(.lookup, 0, '#private:${name}', line)
	} else {
		c.emit(.text, 0, c.word()!, line)
	}
}

fn (mut c Compiler) initialize_fields(properties []string, line int) {
	c.emit(.lookup, 0, '#this', line)
	c.emit(.lookup, 0, '#fields', line)
	c.emit(.call_method, 0, '', line)
	c.op(.drop, line)
	for name in properties {
		c.emit(.lookup, 0, '#this', line)
		c.emit(.text, 0, name, line)
		c.emit(.lookup, 0, name, line)
		c.op(.set, line)
		c.op(.drop, line)
	}
}

enum SuperMode {
	absent
	base
	derived
	static_
}

fn (mut c Compiler) call_super(line int) !ExprRef {
	if c.super_mode == .absent { return c.problem('super outside class method') }
	if c.take('(') {
		if c.active != c.derived_ctor && !c.needs_super {
			return c.problem('super() outside a derived constructor')
		}
		c.emit(.lookup, 0, '#superApply', line)
		c.emit(.lookup, 0, '#super', line)
		c.emit(.lookup, 0, '#this', line)
		count := c.list(')', 0, line)!
		if count >= 0 { c.emit(.array_new, count, '', line) }
		c.emit(.lookup, 0, '#newTarget', line)
		c.emit(.call, 4, '', line)
		c.op(.drop, line)
		c.op(.yes, line)
		c.emit(.store, 0, '#ready', line)
		c.op(.drop, line)
		c.initialize_fields(c.parameter_fields, line)
		c.emit(.lookup, 0, '#this', line)
		return ExprRef{}
	}
	if c.needs_super {
		c.emit(.lookup, 0, '#requireSuper', line)
		c.emit(.lookup, 0, '#ready', line)
		c.emit(.call, 1, '', line)
		c.op(.drop, line)
	}
	c.emit(.lookup, 0, '#this', line)
	getter := c.emit(.lookup, 0, '#superGet', line)
	c.emit(.lookup, 0, '#this', line)
	c.emit(.lookup, 0, '#super', line)
	if c.super_mode == .derived {
		c.emit(.text, 0, 'prototype', line)
		c.op(.get, line)
	}
	if c.take('.') {
		c.emit(.text, 0, c.word()!, line)
	} else {
		c.expect('[')!
		c.sequence()!
		c.expect(']')!
	}
	c.emit(.call, 3, '', line)
	c.op(.swap, line)
	c.op(.drop, line)
	return ExprRef{ super_get: getter }
}

fn (mut c Compiler) default_constructor(name string, derived bool, line int) !int {
	if c.functions.len >= vib_max_functions { return c.problem('function limit exceeded') }
	previous := c.active
	index := c.functions.len
	c.active = index
	c.functions << Function{ name: name }
	if derived {
		c.emit(.lookup, 0, '#superApply', line)
		c.emit(.lookup, 0, '#super', line)
		c.emit(.lookup, 0, '#this', line)
		c.emit(.lookup, 0, '#args', line)
		c.emit(.lookup, 0, '#newTarget', line)
		c.emit(.call, 4, '', line)
		c.op(.drop, line)
	}
	c.initialize_fields([], line)
	c.op(.undefined, line)
	c.op(.ret, line)
	c.active = previous
	return index
}

fn (mut c Compiler) class_value(declaration bool, line int) ! {
	c.nest()!
	defer { c.nesting-- }
	name := if !declaration && c.peek() in ['{', 'extends'] { '<class>' } else { c.identifier()! }
	if c.peek() == '<' { c.group('<', '>')! }
	derived := c.take('extends')
	instance_mode := if derived { SuperMode.derived } else { SuperMode.base }
	c.enter(line)
	if derived {
		c.expression(10)!
		if c.peek() == '<' { c.group('<', '>')! }
	} else {
		c.op(.undefined, line)
	}
	c.emit(.constant, 0, '#super', line)
	if c.take('implements') {
		c.type_expr()!
		for c.take(',') { c.type_expr()! }
	}
	c.expect('{')!
	c.class_depth++
	defer { c.class_depth-- }
	if c.functions.len + 2 > vib_max_functions { return c.problem('function limit exceeded') }
	fields := c.functions.len
	c.functions << Function{ name: '<fields>' }
	c.functions << Function{ name: '<static>' }
	mut ctor := -1
	mut methods := []ClassMethod{}
	mut private_names := map[string]bool{}
	mut private_methods := []ClassMethod{}
	for c.peek() != '}' {
		if c.take(';') { continue }
		member_line := c.line()
		mut static_ := false
		mut abstract_ := false
		for c.peek() in ['public', 'private', 'protected', 'readonly', 'override', 'static', 'abstract']
			&& c.at(c.pos + 1) !in ['(', ':', '=', ';', '}'] {
			if c.peek() == 'static' { static_ = true }
			if c.peek() == 'abstract' { abstract_ = true }
			c.pos++
		}
		mode := if static_ { SuperMode.static_ } else { instance_mode }
		if static_ && c.peek() == '{' {
			c.class_initializer(fields + 1, '', member_line, mode, false)!
			continue
		}
		if !static_ && c.peek() == 'constructor' && c.at(c.pos + 1) == '(' {
			if ctor >= 0 { return c.problem('duplicate constructor') }
			c.pos++
			ctor = c.function_body(name, false, false,
				constructor: true
				derived:     derived
				super_mode:  mode
			)!
			continue
		}
		mut accessor := ''
		async_ := c.peek() == 'async' && c.at(c.pos + 1) !in ['(', ':', '=', ';', '}']
		if async_ { c.pos++ }
		generator := c.take('*')
		if c.peek() in ['get', 'set'] && c.at(c.pos + 1) !in ['(', ':', '=', ';', '}'] {
			accessor = c.peek()
			c.pos++
		}
		key := '#key${c.pos}'
		mut member := ''
		private_ := c.take('#')
		dynamic_name := !private_ && c.current().kind != .word
		if private_ {
			if accessor != '' { return c.problem('private accessors are unsupported') }
			member = c.word()!
			if member in private_names { return c.problem('duplicate private name') }
			private_names[member] = true
			c.emit(.lookup, 0, '#privateKey', member_line)
			c.emit(.text, 0, member, member_line)
			c.emit(.call, 1, '', member_line)
			c.op(.dup, member_line)
			c.emit(.constant, 0, '#private:${member}', member_line)
		} else {
			member = c.member_key(member_line)!
		}
		c.emit(.constant, 0, key, member_line)
		c.take('?')
		c.take('!')
		if abstract_ {
			if c.peek() == '(' { c.group('(', ')')! }
			c.annotation()!
			c.terminate()!
		} else if c.peek() in ['(', '<'] {
			method_name := if private_ { '#' + member } else { member }
			index := c.function_body(mark_function(method_name, async_, generator), false, false,
				super_mode: mode
			)!
			method := ClassMethod{key, index, static_, accessor, dynamic_name, member_line}
			if private_ { private_methods << method } else { methods << method }
		} else {
			c.annotation()!
			c.class_initializer(if static_ { fields + 1 } else { fields }, key, member_line, mode, private_)!
			c.terminate()!
		}
	}
	c.expect('}')!
	for i in fields .. fields + 2 {
		c.install_private_methods(i, i == fields + 1, private_methods)
		c.functions[i].code << Instruction{.undefined, 0, '', line}
		c.functions[i].code << Instruction{.ret, 0, '', line}
		c.emitted += 2
	}
	if ctor < 0 { ctor = c.default_constructor(name, derived, line)! }
	c.emit(.closure, fields, '', line)
	c.emit(.constant, 0, '#fields', line)
	c.emit(.lookup, 0, '#class', line)
	c.emit(.closure, ctor, '', line)
	c.emit(.lookup, 0, '#super', line)
	c.emit(.call, 2, '', line)
	c.emit(.constant, 0, name, line)
	for method in methods { c.install_method(name, method) }
	c.emit(.lookup, 0, name, line)
	c.op(.dup, line)
	c.emit(.closure, fields + 1, '', line)
	c.emit(.call_method, 0, '', line)
	c.op(.drop, line)
	c.leave(line)
	if declaration { c.emit(.constant, 0, name, line) }
}

// Private methods share one closure per class and are visible to all field
// initializers, even those declared earlier in the class.
fn (mut c Compiler) install_private_methods(fields int, static_ bool, methods []ClassMethod) {
	mut prologue := []Instruction{}
	for method in methods {
		if method.static_ != static_ { continue }
		line := method.line
		name := '#method${method.index}'
		c.emit(.closure, method.index, '', line)
		c.emit(.constant, 0, name, line)
		prologue << Instruction{.lookup, 0, '#definePrivate', line}
		prologue << Instruction{.lookup, 0, '#this', line}
		prologue << Instruction{.lookup, 0, method.key, line}
		prologue << Instruction{.lookup, 0, name, line}
		prologue << Instruction{.no, 0, '', line}
		prologue << Instruction{.call, 4, '', line}
		prologue << Instruction{.drop, 0, '', line}
	}
	c.emitted += prologue.len
	c.prepend(fields, 0, prologue)
}

fn (mut c Compiler) class_initializer(index int, key string, line int, mode SuperMode, private_ bool) ! {
	previous := c.active
	depth := c.scopes
	loop := c.loop_scope
	old_break := c.break_scope
	old_super := c.needs_super
	old_mode := c.super_mode
	c.super_mode = mode
	c.active = index
	c.scopes = 0
	c.loop_scope = -1
	c.break_scope = -1
	c.needs_super = false
	if key == '' {
		c.statement()!
	} else {
		// A public field defines an own property even when an inherited
		// accessor has a setter. Private fields use the VM's hidden slots.
		c.emit(.lookup, 0, if private_ { '#definePrivate' } else { '#defineProperty' }, line)
		c.emit(.lookup, 0, '#this', line)
		c.emit(.lookup, 0, key, line)
		if !private_ { c.emit(.text, 0, 'value', line) }
		if c.take('=') { c.expression(1)! } else { c.op(.undefined, line) }
		if private_ {
			c.op(.yes, line)
			c.emit(.call, 4, '', line)
		} else {
			for flag in ['writable', 'configurable', 'enumerable'] {
				c.emit(.text, 0, flag, line)
				c.op(.yes, line)
			}
			c.emit(.object_new, 4, '', line)
			c.emit(.call, 3, '', line)
		}
		c.op(.drop, line)
	}
	c.active = previous
	c.scopes = depth
	c.loop_scope = loop
	c.break_scope = old_break
	c.needs_super = old_super
	c.super_mode = old_mode
}

// Computed names may be Symbols. Set the display name from the already
// evaluated property key, without calling the key expression a second time.
fn (mut c Compiler) named_method(index int, key string, accessor string, line int) {
	if key == '' { c.op(.dup, line) } else { c.emit(.lookup, 0, key, line) }
	c.emit(.lookup, 0, '#methodName', line)
	c.op(.swap, line)
	c.emit(.closure, index, '', line)
	c.emit(.text, 0, accessor, line)
	c.emit(.call, 3, '', line)
}

fn (mut c Compiler) install_method(class_name string, method ClassMethod) {
	line := method.line
	c.emit(.lookup, 0, '#defineProperty', line)
	c.emit(.lookup, 0, class_name, line)
	if !method.static_ {
		c.emit(.text, 0, 'prototype', line)
		c.op(.get, line)
	}
	c.emit(.lookup, 0, method.key, line)
	if method.accessor == '' {
		c.emit(.text, 0, 'value', line)
		if method.dynamic_name {
			c.named_method(method.index, method.key, '', line)
		} else {
			c.emit(.closure, method.index, '', line)
		}
		c.emit(.text, 0, 'writable', line)
		c.op(.yes, line)
		c.emit(.text, 0, 'configurable', line)
		c.op(.yes, line)
		c.emit(.object_new, 3, '', line)
	} else {
		c.emit(.text, 0, method.accessor, line)
		c.named_method(method.index, method.key, method.accessor, line)
		c.emit(.text, 0, 'configurable', line)
		c.op(.yes, line)
		c.emit(.object_new, 2, '', line)
	}
	c.emit(.call, 3, '', line)
	c.op(.drop, line)
}
