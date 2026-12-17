module ibex

// Defer compilation of a pattern until the initializer is on the operand stack.
// Retaining token offsets lets computed keys and defaults use the expression
// compiler, preserving their source locations and left-to-right evaluation.
struct Binding {
	start       int
	name        string // Empty for an object or array pattern.
	object_rest bool
}

fn (mut c Compiler) binding() !Binding {
	start := c.pos
	if c.peek() == '{' {
		c.group('{', '}')!
	} else if c.peek() == '[' {
		c.group('[', ']')!
	} else {
		return Binding{start, c.identifier()!, false}
	}
	return Binding{start, '', c.at(start) == '{' && c.pos - start >= 4 && c.at(c.pos - 3) == '...'}
}

fn (mut c Compiler) default_value() ! {
	if !c.take('=') { return }
	line := c.line()
	c.op(.dup, line)
	c.op(.undefined, line)
	c.emit(.binary, 0, '===', line)
	skip := c.emit(.jump_false, 0, '', line)
	c.op(.drop, line)
	c.expression(1)!
	c.patch(skip)
}

// Pattern checks occur inside expressions too. The helper consumes just its
// argument, leaving any enclosing operands intact on the stack.
fn (mut c Compiler) transform_top(name string, line int) {
	c.emit(.lookup, 0, name, line)
	c.op(.swap, line)
	c.emit(.call, 1, '', line)
}

fn (mut c Compiler) bind_value(pattern Binding, op Op, mut names map[string]bool) ! {
	c.check_size()!
	line := c.tokens[pattern.start].line
	if pattern.name != '' {
		if op == .store {
			c.emit(.store, 0, pattern.name, line)
			c.op(.drop, line)
			return
		}
		if pattern.name in names {
			return error('${c.filename}:${line}: duplicate binding "${pattern.name}"')
		}
		names[pattern.name] = true
		c.emit(op, 0, pattern.name, line)
		return
	}
	c.nest()!
	defer { c.nesting-- }
	resume := c.pos
	c.pos = pattern.start
	indexed := c.take('[')
	if !indexed { c.expect('{')! }
	c.transform_top(if indexed { '#iterable' } else { '#destructure' }, line)
	end := if indexed { ']' } else { '}' }
	mut excluded := []string{}
	mut i := 0
	for c.peek() != end {
		if indexed && c.take(',') {
			i++
			continue
		}
		item_line := c.line()
		c.op(.dup, item_line)
		if c.take('...') {
			rest := c.binding()!
			if indexed {
				c.array_rest(i, item_line)
			} else {
				if rest.name == '' { return c.problem('expected an identifier for object rest') }
				c.emit(.lookup, 0, '#objectRest', item_line)
				c.op(.swap, item_line)
				for key in excluded { c.emit(.lookup, 0, key, item_line) }
				c.emit(.array_new, excluded.len, '', item_line)
				c.emit(.call, 2, '', item_line)
			}
			c.bind_value(rest, op, mut names)!
			break
		}
		pos := c.pos
		item := if indexed { c.index_binding(i)! } else { c.property_binding()! }
		if pattern.object_rest {
			// Computed keys must run once, after the initializer and before defaults.
			key := '#key${pos}'
			c.op(.dup, item_line)
			c.emit(.constant, 0, key, item_line)
			excluded << key
		}
		c.op(.get, item_line)
		c.default_value()!
		c.bind_value(item, op, mut names)!
		if !c.take(',') { break }
		i++
	}
	c.expect(end)!
	c.op(.drop, line)
	c.pos = resume
}

fn (mut c Compiler) index_binding(i int) !Binding {
	c.emit(.number, 0, i.str(), c.line())
	return c.binding()!
}

fn (mut c Compiler) property_binding() !Binding {
	key := c.current()
	if c.take('[') {
		c.expression(1)!
		c.expect(']')!
	} else if key.kind in [.word, .text, .number] {
		c.emit_literal(key)
		if key.kind == .word && c.at(c.pos + 1) != ':' {
			return c.binding()!
		}
		c.pos++
	} else {
		return c.problem('expected property in object binding')
	}
	c.expect(':')!
	return c.binding()!
}

// Both #args and #iterable return arrays, including for string sources.
fn (mut c Compiler) array_rest(start int, line int) {
	c.emit(.text, 0, 'slice', line)
	c.op(.get, line)
	c.emit(.number, 0, start.str(), line)
	c.emit(.call, 1, '', line)
}
