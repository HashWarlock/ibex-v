module ibex

// The final lookup or get in a direct reference can be rewritten without
// evaluating its base and key again. Parentheses preserve a method receiver,
// even when the expression inside them contains a short-circuiting chain.
struct ExprRef {
	direct         bool
	optional_exits []int
	super_get      int = -1
}

// Commas in these contexts sequence expressions. Calls, literals and variable
// declarations instead consume each comma as a separator.
fn (mut c Compiler) sequence() !ExprRef {
	mut reference := c.expression(1)!
	for c.take(',') {
		c.op(.drop, c.line())
		c.expression(1)!
		reference = ExprRef{}
	}
	return reference
}

fn precedence(op string) int {
	return match op {
		'=', '&&=', '||=', '??=', '+=', '-=', '*=', '/=', '%=', '**=', '<<=', '>>=', '>>>=', '&=',
		'^=', '|=' {
			1
		}
		'?' { 2 }
		'||', '??' { 3 }
		'&&' { 4 }
		'|' { 5 }
		'^' { 6 }
		'&' { 7 }
		'==', '!=', '===', '!==' { 8 }
		'<', '>', '<=', '>=', 'as', 'satisfies', 'in', 'instanceof' { 9 }
		'<<', '>>', '>>>' { 10 }
		'+', '-' { 11 }
		'*', '/', '%' { 12 }
		'**' { 13 }
		else { 0 }
	}
}

// Return whether the result is a writable reference. The final lookup/get of
// such an expression can be replaced by a store/set without re-evaluating keys.
fn (mut c Compiler) expression(min_prec int) !ExprRef {
	c.nest()!
	defer { c.nesting-- }
	if c.peek() == 'yield' && c.in_generator() {
		line := c.line()
		if min_prec > 1 { return c.problem('parenthesize yield in an operand') }
		c.pos++
		if c.newline() || c.peek() in [';', ')', '}', ',', ']'] || c.current().kind == .eof {
			c.op(.undefined, line)
		} else {
			if c.peek() == '*' { return c.problem('yield delegation is unsupported') }
			c.expression(1)!
		}
		c.op(.yield_value, line)
		return ExprRef{}
	}
	mut reference := c.prefix()!
	for {
		operator := c.peek()
		level := precedence(operator)
		if level < min_prec { break }
		line := c.line()
		c.pos++
		if operator == '=' && reference.super_get >= 0 {
			c.functions[c.active].code[reference.super_get].s = '#superSet'
			// Remove the read and its receiver cleanup. Reuse the receiver,
			// base and computed key as arguments to the setter.
			c.functions[c.active].code.trim(c.pc() - 3)
			c.emitted -= 3
			c.expression(1)!
			c.emit(.call, 4, '', line)
			c.op(.swap, line)
			c.op(.drop, line)
		} else if level == 1 {
			if !reference.direct { return c.problem('invalid assignment target') }
			target := c.target(operator != '=', line)
			if operator in ['&&=', '||=', '??='] {
				skip := c.short_circuit(operator[..2], line)
				c.expression(1)!
				c.assign(target, line)
				if target.op == .get {
					end := c.emit(.jump, 0, '', line)
					c.patch(skip)
					// Discard the saved key and receiver, preserving the old result.
					c.op(.swap, line)
					c.op(.drop, line)
					c.op(.swap, line)
					c.op(.drop, line)
					c.patch(end)
				} else {
					c.patch(skip)
				}
			} else {
				c.expression(1)!
				if operator != '=' {
					c.emit(.binary, 0, operator[..operator.len - 1], line)
				}
				c.assign(target, line)
			}
		} else if operator == '?' {
			other := c.emit(.jump_false, 0, '', line)
			c.expression(1)!
			c.expect(':')!
			end := c.emit(.jump, 0, '', line)
			c.patch(other)
			c.expression(1)!
			c.patch(end)
		} else if operator in ['&&', '||', '??'] {
			end := c.short_circuit(operator, line)
			c.expression(level + 1)!
			c.patch(end)
		} else if operator in ['as', 'satisfies'] {
			c.type_expr()!
		} else {
			c.expression(if operator == '**' { level } else { level + 1 })!
			c.emit(.binary, 0, operator, line)
		}
		reference = ExprRef{}
	}
	return reference
}

// Short-circuit expressions and logical assignments both preserve the first
// operand when they skip the right side. Only its duplicate is tested.
fn (mut c Compiler) short_circuit(operator string, line int) int {
	c.op(.dup, line)
	if operator == '??' {
		c.op(.nil_value, line)
		c.emit(.binary, 0, '==', line)
	}
	end := c.emit(if operator == '||' { Op.jump_true } else { Op.jump_false }, 0, '', line)
	c.op(.drop, line)
	return end
}

fn (mut c Compiler) target(read bool, line int) Instruction {
	last := c.functions[c.active].code.pop()
	if !read { c.emitted-- }
	if read {
		if last.op == .get { c.op(.dup2, line) }
		c.functions[c.active].code << last
	}
	return last
}

fn (mut c Compiler) assign(target Instruction, line int) {
	if target.op == .lookup {
		c.emit(.store, 0, target.s, line)
	} else {
		c.op(.set, line)
	}
}

fn (mut c Compiler) increment(operator string, line int, postfix bool) {
	target := c.target(true, line)
	c.emit(.unary, 0, '#numeric', line)
	if postfix {
		if target.op == .get { c.enter(line) }
		c.op(.dup, line)
		if target.op == .get { c.emit(.constant, 0, '#post', line) }
	}
	c.emit(.unary, 0, if operator == '++' { '#inc' } else { '#dec' }, line)
	c.assign(target, line)
	if postfix {
		c.op(.drop, line)
		if target.op == .get {
			c.emit(.lookup, 0, '#post', line)
			c.leave(line)
		}
	}
}

fn (mut c Compiler) prefix() !ExprRef {
	line := c.line()
	op := c.peek()
	if op == 'await' && c.in_async() {
		c.pos++
		c.expression(14)!
		c.await_top(line)
		return ExprRef{}
	}
	if op in ['!', '+', '-', '~', 'typeof', 'void', '++', '--'] {
		c.pos++
		reference := c.expression(14)!
		if op in ['++', '--'] {
			if !reference.direct { return c.problem('invalid update target') }
			c.increment(op, line, false)
		} else if op == 'void' {
			c.op(.drop, line)
			c.op(.undefined, line)
		} else {
			c.emit(.unary, 0, op, line)
		}
		return ExprRef{}
	}
	deleting := c.take('delete')
	mut reference := c.primary()!
	mut optional_exits := []int{}
	for {
		next_line := c.line()
		optional := c.take('?.')
		if c.peek() == '<' && c.type_arguments_ahead() {
			c.group('<', '>')!
		}
		// Evaluate both the receiver and key just once, before the arguments.
		is_property := (reference.direct || reference.optional_exits.len > 0) && c.functions[c.active].code.last().op == .get
		method := c.peek() in ['(', '`'] && (reference.super_get >= 0 || is_property)
		if method {
			if reference.super_get >= 0 {
				c.functions[c.active].code.trim(c.pc() - 2)
				c.emitted -= 2
			} else {
				c.functions[c.active].code[c.pc() - 1].op = .get_method
				if reference.optional_exits.len > 0 {
					// The nullish branch also needs a receiver slot.
					normal := c.emit(.jump, 0, '', next_line)
					for exit_jump in reference.optional_exits { c.patch(exit_jump) }
					c.op(.undefined, next_line)
					c.patch(normal)
				}
			}
		}
		if optional {
			c.op(.dup, next_line)
			c.op(.nil_value, next_line)
			c.emit(.binary, 0, '==', next_line)
			normal := c.emit(.jump_false, 0, '', next_line)
			c.op(.drop, next_line)
			if method { c.op(.drop, next_line) }
			c.op(if deleting { Op.yes } else { Op.undefined }, next_line)
			optional_exits << c.emit(.jump, 0, '', next_line)
			c.patch(normal)
		}
		if c.take('(') {
			c.call_args(method, 0, next_line)!
			reference = ExprRef{}
		} else if c.take('`') {
			if optional || optional_exits.len > 0 {
				return c.problem('optional chain cannot be a template tag')
			}
			c.template_literal(true, method, next_line)!
			reference = ExprRef{}
		} else if c.take('[') {
			c.sequence()!
			c.expect(']')!
			c.op(.get, next_line)
			reference = ExprRef{ direct: true }
		} else if optional || c.take('.') {
			c.member_access(next_line)!
			c.op(.get, next_line)
			reference = ExprRef{ direct: true }
		} else if c.peek() in ['++', '--'] && !c.newline() {
			if !reference.direct || optional_exits.len > 0 {
				return c.problem('invalid update target')
			}
			post := c.peek()
			c.pos++
			c.increment(post, next_line, true)
			reference = ExprRef{}
			break
		} else if !c.newline() && c.take('!') {
			// TypeScript non-null assertion is erased.
			continue
		} else {
			break
		}
	}
	if deleting {
		if reference.direct {
			if c.target(false, line).op != .get || (c.pos >= 2 && c.at(c.pos - 2) == '#') {
				return c.problem('expected a public property after delete')
			}
			c.enter(line)
			c.emit(.constant, 0, '#key', line)
			c.emit(.lookup, 0, '#delete', line)
			c.op(.swap, line)
			c.emit(.lookup, 0, '#key', line)
			c.emit(.call, 2, '', line)
			c.leave(line)
		} else {
			c.op(.drop, line)
			c.op(.yes, line)
		}
		reference = ExprRef{}
	}
	for exit_jump in optional_exits { c.patch(exit_jump) }
	if optional_exits.len > 0 {
		if reference.direct { return ExprRef{ optional_exits: optional_exits } }
		return ExprRef{}
	}
	return reference
}

// Only treat angle brackets as type arguments when followed by a call.
// Bound lookahead so a chain of less-than operators has linear scan cost.
fn (c &Compiler) type_arguments_ahead() bool {
	mut depth := 0
	for i := c.pos; i < c.tokens.len && i - c.pos < 256; i++ {
		s := c.at(i)
		if s == '<' { depth++ }
		if s in ['>', '>>', '>>>'] {
			depth -= s.len
			if depth <= 0 { return depth == 0 && c.at(i + 1) == '(' }
		}
		if s in [';', '=', '&&', '||', '?', ':', '+', '-', '*', '/'] { return false }
	}
	return false
}

// Recognize "(x: T): R => ..." without consuming a parenthesized expression.
fn (c &Compiler) arrow_ahead() bool {
	mut depth := 0
	for i in c.pos .. c.tokens.len {
		s := c.at(i)
		if s == '(' { depth++ }
		if s == ')' {
			depth--
			if depth == 0 {
				if c.at(i + 1) == '=>' { return true }
				if c.at(i + 1) != ':' { return false }
				for j in i + 2 .. c.tokens.len {
					if c.at(j) == '=>' { return true }
					if c.at(j) in [';', '=', ',', '?', ':', ')', '}', '+', '-', '*', '/'] {
						return false
					}
				}
				return false
			}
		}
	}
	return false
}

fn (mut c Compiler) primary() !ExprRef {
	mut token := c.current()
	line := token.line
	mut async_ := false
	if c.peek() == 'async' && c.tokens[c.pos + 1].line == line {
		c.pos++
		async_ = c.peek() == 'function' || (c.peek() == '(' && c.arrow_ahead())
			|| (c.current().kind == .word && c.at(c.pos + 1) == '=>')
		if async_ {
			token = c.current()
		} else {
			c.pos--
		}
	}
	if c.peek() in ['[', '{'] {
		// Reuse binding-pattern lowering. The assignment yields its original RHS.
		pattern := c.binding()!
		if c.take('=') {
			c.expression(1)!
			c.op(.dup, line)
			c.enter(line)
			mut names := map[string]bool{}
			c.bind_value(pattern, .store, mut names)!
			c.leave(line)
			return ExprRef{}
		}
		c.pos = pattern.start
	}
	match token.kind {
		.bigint {
			c.pos++
			c.emit(.lookup, 0, 'BigInt', line)
			c.emit(.text, 0, token.s, line)
			c.emit(.call, 1, '', line)
		}
		.regex {
			c.pos++
			c.emit(.lookup, 0, '#RegExp', line)
			c.emit(.text, 0, token.s.all_before_last('/')[1..], line)
			c.emit(.text, 0, token.s.all_after_last('/'), line)
			c.emit(.call, 2, '', line)
		}
		.number, .text {
			c.pos++
			c.emit_literal(token)
		}
		.raw, .uncooked { return c.problem('unexpected template part') }
		.eof { return c.problem('expected expression at end of input') }
		.word, .symbol {
			if token.s == '<' || (token.s == '(' && c.arrow_ahead()) || (token.kind == .word && c.at(c.pos + 1) == '=>') {
				index := c.function_body(mark_function('<arrow>', async_, false), true, token.kind == .word)!
				c.emit(.closure, index, '', line)
			} else if c.take('`') {
				c.template_literal(false, false, line)!
			} else if c.take('(') {
				reference := c.sequence()!
				c.expect(')')!
				return reference
			} else if c.take('[') {
				count := c.list(']', 0, line)!
				if count >= 0 { c.emit(.array_new, count, '', line) }
			} else if c.take('{') {
				c.object_literal(line)!
			} else if c.take('new') {
				if c.take('.') {
					if c.active == 0 { return c.problem('new.target outside function') }
					c.expect('target')!
					c.emit(.lookup, 0, '#newTarget', line)
				} else {
					c.construct(line)!
				}
			} else if c.take('super') {
				return c.call_super(line)!
			} else if c.take('class') {
				c.class_value(false, line)!
			} else if c.take('this') {
				if c.needs_super {
					c.emit(.lookup, 0, '#requireSuper', line)
					c.emit(.lookup, 0, '#ready', line)
					c.emit(.call, 1, '', line)
					c.op(.drop, line)
				}
				c.emit(.lookup, 0, '#this', line)
			} else if c.take('arguments') {
				c.emit(.lookup, 0, '#arguments', line)
			} else if c.take('function') {
				generator := c.take('*')
				name := if c.current().kind == .word { c.identifier()! } else { '<anonymous>' }
				index := c.function_body(mark_function(name, async_, generator), false, false)!
				// Named expressions capture their own private recursion binding.
				if name != '<anonymous>' { c.enter(line) }
				c.emit(.closure, index, '', line)
				if name != '<anonymous>' {
					c.op(.dup, line)
					c.emit(.constant, 0, name, line)
					c.leave(line)
				}
			} else if c.take('true') {
				c.op(.yes, line)
			} else if c.take('false') {
				c.op(.no, line)
			} else if c.take('null') {
				c.op(.nil_value, line)
			} else if c.take('undefined') {
				c.op(.undefined, line)
			} else if token.kind == .word {
				name := c.identifier()!
				c.emit(.lookup, 0, name, line)
				return ExprRef{ direct: true }
			} else {
				return c.problem('unexpected token "${token.s}"')
			}
		}
	}
	return ExprRef{}
}

fn (mut c Compiler) construct(line int) ! {
	c.nest()!
	defer { c.nesting-- }
	c.emit(.lookup, 0, '#construct', line)
	c.primary()!
	for {
		if c.take('.') {
			c.member_access(line)!
		} else if c.take('[') {
			c.expression(1)!
			c.expect(']')!
		} else {
			break
		}
		c.op(.get, line)
	}
	if c.peek() == '<' && c.type_arguments_ahead() {
		c.group('<', '>')!
	}
	if c.take('(') {
		c.call_args(false, 1, line)!
	} else {
		c.emit(.call, 1, '', line)
	}
}

fn (mut c Compiler) call_args(method bool, initial int, line int) ! {
	count := c.list(')', initial, line)!
	if count >= 0 {
		c.emit(if method { Op.call_method } else { Op.call }, count, '', line)
		return
	}
	// Dynamic arity uses the same receiver and callee as the fixed call path.
	c.enter(line)
	c.emit(.constant, 0, '#values', line)
	c.emit(.constant, 0, '#fn', line)
	if method { c.emit(.constant, 0, '#receiver', line) }
	c.emit(.lookup, 0, '#apply', line)
	c.emit(.lookup, 0, '#fn', line)
	if method {
		c.emit(.lookup, 0, '#receiver', line)
	} else {
		c.op(.undefined, line)
	}
	c.emit(.lookup, 0, '#values', line)
	c.emit(.call, 3, '', line)
	c.leave(line)
}

// Join the two array chunks on the stack using the VM's bound array method.
fn (mut c Compiler) concat_chunks(line int) {
	c.op(.swap, line)
	c.emit(.text, 0, 'concat', line)
	c.op(.get, line)
	c.op(.swap, line)
	c.emit(.call, 1, '', line)
}

// Keep the compact fixed-arity path until a spread appears. A negative return
// means that all values have already been packed as a single fresh array.
fn (mut c Compiler) list(end string, initial int, line int) !int {
	mut count := initial
	mut expanded := false
	for c.peek() != end {
		if end == ']' && c.take(',') {
			c.emit(.lookup, 0, '#hole', line)
			c.emit(.call, 0, '', line)
			count++
			continue
		}
		if c.take('...') {
			if count > 0 {
				c.emit(.array_new, count, '', line)
				if expanded { c.concat_chunks(line) }
				count = 0
				expanded = true
			}
			c.emit(.lookup, 0, '#spread', line)
			c.expression(1)!
			c.emit(.call, 1, '', line)
			if expanded { c.concat_chunks(line) }
			expanded = true
		} else {
			c.expression(1)!
			count++
		}
		if !c.take(',') { break }
	}
	c.expect(end)!
	if expanded {
		if count > 0 {
			c.emit(.array_new, count, '', line)
			c.concat_chunks(line)
		}
		return -1
	}
	return count
}

fn (mut c Compiler) object_literal(line int) ! {
	mut count := 0
	mut expanded := false
	for c.peek() != '}' {
		async_ := c.peek() == 'async' && c.at(c.pos + 1) !in ['(', ':', ',', '}', '<']
		if async_ { c.pos++ }
		generator := c.take('*')
		key := c.current()
		if c.peek() in ['get', 'set'] && c.at(c.pos + 1) !in ['(', ':', ',', '}', '<'] {
			getter := c.take('get')
			if !getter { c.expect('set')! }
			if !expanded {
				c.emit(.object_new, count, '', line)
				expanded = true
			}
			c.emit(.lookup, 0, if getter { '#defineGetter' } else { '#defineSetter' }, key.line)
			c.op(.swap, key.line)
			name := c.member_key(key.line)!
			index := c.function_body(name, false, false)!
			c.named_method(index, '', key.s, key.line)
			c.emit(.call, 3, '', key.line)
			if !c.take(',') { break }
			continue
		}
		if c.take('...') {
			if !expanded {
				c.emit(.object_new, count, '', line)
				expanded = true
			}
			c.emit(.lookup, 0, '#assign', key.line)
			c.op(.swap, key.line)
			c.expression(1)!
			c.emit(.call, 2, '', key.line)
			if !c.take(',') { break }
			continue
		}
		if expanded { c.op(.dup, key.line) }
		if c.take('[') {
			c.expression(1)!
			c.expect(']')!
		} else if key.kind in [.word, .number, .text] {
			c.pos++
			c.emit_literal(key)
		} else {
			return c.problem('expected property key')
		}
		if (async_ || generator) && c.peek() !in ['(', '<'] {
			return c.problem('expected method body')
		}
		if c.take(':') {
			c.expression(1)!
		} else if c.peek() in ['(', '<'] {
			name := if key.kind == .word { key.s } else { '<method>' }
			index := c.function_body(mark_function(name, async_, generator), false, false)!
			if key.kind == .word {
				c.emit(.closure, index, '', key.line)
			} else {
				c.named_method(index, '', '', key.line)
			}
		} else if key.kind == .word {
			c.emit(.lookup, 0, key.s, key.line)
		} else {
			return c.problem('expected property value')
		}
		if expanded {
			c.op(.set, key.line)
			c.op(.drop, key.line)
		} else {
			count++
		}
		if !c.take(',') { break }
	}
	c.expect('}')!
	if !expanded { c.emit(.object_new, count, '', line) }
}
