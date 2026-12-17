module ibex

fn (mut c Compiler) statement() ! {
	c.nest()!
	defer { c.nesting-- }
	line := c.line()
	match c.peek() {
		';' { c.pos++ }
		'{' {
			c.pos++
			c.enter(line)
			c.body(false)!
			c.leave(line)
		}
		'const', 'let', 'var' {
			if c.peek() == 'const' && c.at(c.pos + 1) == 'enum' {
				c.pos++
				c.enum_declaration()!
				return
			}
			c.declarations()!
			c.terminate()!
		}
		'enum' { c.enum_declaration()! }
		'namespace' { c.namespace_declaration()! }
		'class', 'abstract' {
			c.take('abstract')
			c.expect('class')!
			c.class_value(true, line)!
		}
		'if' {
			c.pos++
			c.condition()!
			other := c.emit(.jump_false, 0, '', line)
			c.statement()!
			if c.take('else') {
				end := c.emit(.jump, 0, '', line)
				c.patch(other)
				c.statement()!
				c.patch(end)
			} else {
				c.patch(other)
			}
		}
		'while' {
			c.pos++
			start := c.pc()
			c.condition()!
			end := c.emit(.jump_false, 0, '', line)
			c.loop_body()!
			c.emit(.jump, start, '', line)
			c.patch(end)
			c.fix_loop(start, start)
		}
		'do' {
			c.pos++
			start := c.pc()
			c.loop_body()!
			c.expect('while')!
			cond := c.pc()
			c.condition()!
			c.emit(.jump_true, start, '', line)
			c.fix_loop(start, cond)
			c.take(';')
		}
		'for' {
			c.pos++
			c.for_loop(line)!
		}
		'try' {
			c.pos++
			c.try_statement(line)!
		}
		'switch' {
			c.pos++
			c.switch_statement(line)!
		}
		'continue', 'break' {
			if c.break_scope < 0 || (c.peek() == 'continue' && c.loop_scope < 0) {
				return c.problem('${c.peek()} outside loop')
			}
			target := c.peek()
			c.pos++
			c.terminate()!
			c.abrupt(target, line)
		}
		'return' {
			if c.active == 0 { return c.problem('return outside function') }
			c.pos++
			if c.newline() || c.current().kind == .eof || c.peek() in [';', '}'] {
				c.op(.undefined, line)
			} else {
				c.sequence()!
			}
			c.abrupt('return', line)
			c.terminate()!
		}
		'throw' {
			c.pos++
			if c.newline() { return c.problem('line break after throw') }
			c.sequence()!
			c.op(.raise, line)
			c.terminate()!
		}
		'interface', 'type' {
			alias := c.peek() == 'type'
			c.pos++
			c.identifier()!
			if c.peek() == '<' { c.group('<', '>')! }
			if alias {
				c.expect('=')!
				c.type_expr()!
				c.terminate()!
			} else {
				if c.take('extends') {
					c.type_expr()!
					for c.take(',') { c.type_expr()! }
				}
				c.group('{', '}')!
				c.take(';')
			}
		}
		else {
			c.sequence()!
			if c.active == 0 { c.op(.result, line) } else { c.op(.drop, line) }
			c.terminate()!
		}
	}
}

fn (mut c Compiler) declarations() ![]string {
	immutable := c.peek() == 'const'
	function_var := c.peek() == 'var'
	c.pos++
	mut names := map[string]bool{}
	for {
		line := c.line()
		pattern := c.binding()!
		c.annotation()!
		hoist := function_var && pattern.name != ''
		if hoist { c.hoisted << pattern.name }
		if c.take('=') {
			c.expression(1)!
		} else if hoist {
			if !c.take(',') { break }
			continue
		} else if pattern.name == '' {
			return c.problem('destructuring requires an initializer')
		} else if immutable {
			return c.problem('const requires an initializer')
		} else {
			c.op(.undefined, line)
		}
		if hoist {
			c.emit(.store, 0, pattern.name, line)
			c.op(.drop, line)
			names[pattern.name] = true
		} else {
			c.bind_value(pattern, if immutable { Op.constant } else { Op.bind }, mut names)!
		}
		if !c.take(',') { break }
	}
	return names.keys()
}

fn (mut c Compiler) condition() ! {
	c.expect('(')!
	c.sequence()!
	c.expect(')')!
}

fn (mut c Compiler) loop_body() ! {
	enclosing := c.loop_scope
	enclosing_break := c.break_scope
	c.loop_scope = c.scopes
	c.break_scope = c.scopes
	c.statement()!
	c.loop_scope = enclosing
	c.break_scope = enclosing_break
}

// A failed comparison continues the search. Fallthrough jumps over the next
// comparison and into its body. Default only wins after every check fails.
fn (mut c Compiler) switch_statement(line int) ! {
	c.condition()!
	c.expect('{')!
	c.enter(line)
	c.emit(.constant, 0, '#switch', line)
	enclosing := c.break_scope
	c.break_scope = c.scopes
	start := c.pc()
	mut miss := -1
	mut fall := -1
	mut fallback := -1
	for c.peek() != '}' {
		if miss >= 0 { c.patch(miss) }
		if c.take('default') {
			if fallback >= 0 { return c.problem('duplicate default') }
			miss = c.emit(.jump, 0, '', line)
			fallback = c.pc()
		} else {
			c.expect('case')!
			c.emit(.lookup, 0, '#switch', c.line())
			c.expression(1)!
			c.emit(.binary, 0, '===', line)
			miss = c.emit(.jump_false, 0, '', line)
		}
		c.expect(':')!
		if fall >= 0 { c.patch(fall) }
		for c.peek() !in ['}', 'case', 'default'] { c.statement()! }
		fall = c.emit(.jump, 0, '', line)
	}
	c.expect('}')!
	if miss >= 0 { c.patch(miss) }
	if fallback >= 0 { c.emit(.jump, fallback, '', line) }
	if fall >= 0 { c.patch(fall) }
	c.break_scope = enclosing
	c.fix_loop(start, -2)
	c.leave(line)
}

// Nested loops patch their own exits first. Negative targets survive block hoisting.
fn (mut c Compiler) fix_loop(start int, next int) {
	end := c.pc()
	for i in start .. end {
		ins := c.functions[c.active].code[i]
		if ins.op == .jump && ins.a in [-1, -2] {
			c.functions[c.active].code[i].a = if ins.a == -1 { end } else { next }
		}
	}
}

fn (mut c Compiler) discarded_list() ! {
	for {
		line := c.line()
		c.expression(1)!
		c.op(.drop, line)
		if !c.take(',') { break }
	}
}

fn (mut c Compiler) for_loop(line int) ! {
	async_ := c.take('await')
	if async_ && !c.in_async() { return c.problem('for await outside async function') }
	c.expect('(')!
	c.enter(line)
	mut fresh := []string{}
	if c.peek() in ['let', 'const', 'var'] {
		start := c.pos
		immutable := c.peek() == 'const'
		c.pos++
		pattern := c.binding()!
		if c.peek() in ['of', 'in'] {
			keys := c.peek() == 'in'
			if async_ && keys { return c.problem('for await requires of') }
			c.pos++
			c.for_of(line, pattern, immutable, keys, async_)!
			c.leave(line)
			return
		}
		c.pos = start
		if c.peek() == 'let' {
			fresh = c.declarations()!
		} else {
			c.declarations()!
		}
	} else if c.peek() != ';' {
		c.discarded_list()!
	}
	if async_ { return c.problem('for await requires of') }
	c.expect(';')!
	condition := c.pc()
	mut exit_jump := -1
	if c.peek() != ';' {
		c.expression(1)!
		exit_jump = c.emit(.jump_false, 0, '', line)
	}
	c.expect(';')!
	body := c.emit(.jump, 0, '', line)
	update := c.pc()
	// Closures capture a distinct lexical binding per iteration of a let loop.
	if fresh.len > 0 {
		for name in fresh { c.emit(.lookup, 0, name, line) }
		c.leave(line)
		c.enter(line)
		for name in fresh.reverse() { c.emit(.bind, 0, name, line) }
	}
	if c.peek() != ')' { c.discarded_list()! }
	c.expect(')')!
	c.emit(.jump, condition, '', line)
	c.patch(body)
	c.loop_body()!
	c.emit(.jump, update, '', line)
	if exit_jump >= 0 { c.patch(exit_jump) }
	c.fix_loop(condition, update)
	c.leave(line)
}

// Fetch each element lazily. A failed next() and normal exhaustion both
// bypass close(). The protected region starts after extracting the value.
fn (mut c Compiler) for_of(line int, pattern Binding, immutable bool, keys bool, async_ bool) ! {
	c.expression(1)!
	c.expect(')')!
	if keys { c.transform_top('#keys', line) }
	c.transform_top(if async_ { '#asyncIterator' } else { '#iterator' }, line)
	c.emit(.constant, 0, '#iter', line)
	start := c.pc()
	c.emit(.lookup, 0, if async_ { '#asyncNext' } else { '#next' }, line)
	c.emit(.lookup, 0, '#iter', line)
	c.emit(.call, 1, '', line)
	if async_ { c.await_top(line) }
	c.op(.dup, line)
	c.emit(.text, 0, 'done', line)
	c.op(.get, line)
	done := c.emit(.jump_true, 0, '', line)
	c.emit(.text, 0, 'value', line)
	c.op(.get, line)
	enclosing := c.loop_scope
	enclosing_break := c.break_scope
	c.loop_scope = c.scopes
	c.break_scope = c.scopes
	c.enter(line)
	c.emit(.constant, 0, '#element', line)
	generator := c.in_generator()
	handler := c.emit(if generator { Op.try_finally } else { Op.try_begin }, 0, '', line)
	c.regions << TryRegion{ function: c.active, depth: c.scopes, iterator: true, async_: async_ }
	c.emit(.lookup, 0, '#element', line)
	mut names := map[string]bool{}
	c.bind_value(pattern, if immutable { Op.constant } else { Op.bind }, mut names)!
	c.statement()!
	c.regions.pop()
	c.op(.try_end, line)
	c.op(.leave, line)
	c.emit(.jump, start, '', line)
	c.patch(handler)
	if generator {
		c.emit(.lookup, 0, '#isReturning', line)
		c.emit(.call, 0, '', line)
		thrown := c.emit(.jump_false, 0, '', line)
		c.close_iterator(line, false, async_)
		c.abrupt('return', line)
		c.patch(thrown)
	}
	c.close_iterator(line, true, async_)
	c.op(.raise, line)
	c.scopes--
	c.patch(done)
	c.op(.drop, line)
	c.loop_scope = enclosing
	c.break_scope = enclosing_break
	c.fix_loop(start, start)
}

fn (mut c Compiler) close_iterator(line int, throwing bool, async_ bool) {
	c.emit(.lookup, 0, if async_ { '#asyncClose' } else { '#close' }, line)
	c.emit(.lookup, 0, '#iter', line)
	if throwing { c.op(.yes, line) }
	c.emit(.call, if throwing { 2 } else { 1 }, '', line)
	if async_ { c.await_top(line) }
	c.op(.drop, line)
}
