module ibex

fn (mut c Compiler) emit_literal(token Token) {
	if token.kind == .number {
		c.emit(.number, 0, token.s, token.line)
	} else {
		c.literal_text(token.s, token.line)
	}
}

// VIB text constants must be UTF-8. Materialize only isolated UTF-16 code
// units at runtime. Ordinary strings and valid pairs remain one constant.
fn (mut c Compiler) literal_text(s string, line int) {
	mut start := 0
	for i := 0; i < s.len; i++ {
		if s[i] != 0xed { continue }
		unit := wtf8_surrogate_at(s, i)
		if unit < 0 { continue }
		if i > start {
			c.emit(.text, 0, s[start..i], line)
			if start > 0 { c.emit(.binary, 0, '+', line) }
		}
		c.emit(.lookup, 0, '#utf16', line)
		c.emit(.number, 0, unit.str(), line)
		c.emit(.call, 1, '', line)
		if i > 0 { c.emit(.binary, 0, '+', line) }
		i += 2
		start = i + 1
	}
	if start == 0 || start < s.len {
		c.emit(.text, 0, s[start..], line)
		if start > 0 { c.emit(.binary, 0, '+', line) }
	}
}

fn (mut c Compiler) template_literal(tagged bool, method bool, line int) ! {
	start := c.pos
	mut parts := []int{}
	for {
		if c.current().kind != .raw { return c.problem('expected template segment') }
		parts << c.pos
		c.pos += 2
		if c.take('`') { break }
		c.group('(', ')')!
	}
	if tagged { c.template_object(parts, line) }
	c.pos = start
	for i in 0 .. parts.len {
		if i > 0 {
			c.expect('(')!
			c.sequence()!
			c.expect(')')!
			if !tagged { c.emit(.binary, 0, '+', line) }
		}
		if c.pos != parts[i] { return c.problem('unexpected template delimiter') }
		if !tagged {
			segment := c.tokens[c.pos + 1]
			if segment.kind == .uncooked { return c.problem('invalid template escape') }
			c.literal_text(segment.s, segment.line)
			if i > 0 { c.emit(.binary, 0, '+', line) }
		}
		c.pos += 2
	}
	c.expect('`')!
	if tagged { c.emit(if method { Op.call_method } else { Op.call }, parts.len, '', line) }
}

// A tagged template has one immutable object per lexical site. Cache it in
// the outer scope so a function returning its template can observe identity.
fn (mut c Compiler) template_object(parts []int, line int) {
	site := '#template${parts[0]}'
	c.template_sites << site
	c.emit(.lookup, 0, site, line)
	cached := c.short_circuit('||', line)
	c.freeze_function(line)
	c.emit(.lookup, 0, '#defineProperty', line)
	for pos in parts {
		cooked := c.tokens[pos + 1]
		if cooked.kind == .uncooked {
			c.op(.undefined, cooked.line)
		} else {
			c.literal_text(cooked.s, cooked.line)
		}
	}
	c.emit(.array_new, parts.len, '', line)
	c.emit(.text, 0, 'raw', line)
	c.emit(.text, 0, 'value', line)
	c.freeze_function(line)
	for pos in parts { c.literal_text(c.tokens[pos].s, c.tokens[pos].line) }
	c.emit(.array_new, parts.len, '', line)
	c.emit(.call, 1, '', line)
	c.emit(.object_new, 1, '', line)
	c.emit(.call, 3, '', line)
	c.emit(.call, 1, '', line)
	c.emit(.store, 0, site, line)
	c.patch(cached)
}

fn (mut c Compiler) freeze_function(line int) {
	c.emit(.lookup, 0, 'Object', line)
	c.emit(.text, 0, 'freeze', line)
	c.op(.get, line)
}
