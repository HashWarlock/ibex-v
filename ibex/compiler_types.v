module ibex

// Only erase a declaration signature when the return type and semicolon
// distinguish it from an implementation. Real function bodies are parsed once.
fn (mut c Compiler) overload_signature() !bool {
	start := c.pos
	if c.peek() == '<' { c.group('<', '>')! }
	c.group('(', ')')!
	if c.take(':') {
		c.type_expr()!
		if c.take(';') { return true }
	}
	c.pos = start
	return false
}

// Numeric enum values have a reverse mapping. Bind earlier members in a
// private scope so later initializers may refer to them without qualification.
fn (mut c Compiler) enum_declaration() ! {
	line := c.line()
	c.expect('enum')!
	name := c.identifier()!
	c.expect('{')!
	c.emit(.object_new, 0, '', line)
	c.emit(.constant, 0, name, line)
	c.enter(line)
	mut prev := ''
	for c.peek() != '}' {
		member := c.current()
		if member.kind !in [.word, .text] { return c.problem('expected enum member') }
		c.pos++
		if c.take('=') {
			c.expression(1)!
		} else if prev == '' {
			c.emit(.number, 0, '0', member.line)
		} else {
			c.emit(.lookup, 0, prev, member.line)
			c.emit(.number, 0, '1', member.line)
			c.emit(.binary, 0, '+', member.line)
		}
		prev = member.s
		c.emit(.constant, 0, prev, member.line)
		c.emit(.lookup, 0, name, member.line)
		c.emit(.text, 0, prev, member.line)
		c.emit(.lookup, 0, prev, member.line)
		c.op(.set, member.line)
		c.emit(.unary, 0, 'typeof', member.line)
		c.emit(.text, 0, 'number', member.line)
		c.emit(.binary, 0, '===', member.line)
		skip := c.emit(.jump_false, 0, '', member.line)
		c.emit(.lookup, 0, name, member.line)
		c.emit(.lookup, 0, prev, member.line)
		c.emit(.text, 0, prev, member.line)
		c.op(.set, member.line)
		c.op(.drop, member.line)
		c.patch(skip)
		if !c.take(',') { break }
	}
	c.expect('}')!
	c.leave(line)
	c.take(';')
}

// A namespace keeps private declarations in a lexical scope and exposes its
// exported bindings as properties. Declaration merging is not supported.
fn (mut c Compiler) namespace_declaration() ! {
	line := c.line()
	c.expect('namespace')!
	name := c.identifier()!
	c.expect('{')!
	c.enter(line)
	mut exports := []string{}
	for c.peek() != '}' {
		expose := c.take('export')
		if c.take('function') {
			key := c.identifier()!
			if c.overload_signature()! { continue }
			index := c.function_body(key, false, false)!
			c.emit(.closure, index, '', line)
			c.emit(.bind, 0, key, line)
			if expose { exports << key }
		} else if c.peek() in ['let', 'const'] {
			names := c.declarations()!
			c.terminate()!
			if expose { exports << names }
		} else if c.peek() in ['interface', 'type', 'namespace', 'enum', 'class'] {
			if expose && c.peek() !in ['type', 'interface'] { exports << c.at(c.pos + 1) }
			c.statement()!
		} else {
			return c.problem('expected a declaration inside namespace')
		}
	}
	c.expect('}')!
	for key in exports {
		c.emit(.text, 0, key, line)
		c.emit(.lookup, 0, key, line)
	}
	c.emit(.object_new, exports.len, '', line)
	c.leave(line)
	c.emit(.constant, 0, name, line)
	c.take(';')
}
