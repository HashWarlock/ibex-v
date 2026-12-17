module ibex

// The VM unwinds thrown values. Returns and loop exits are explicit branches,
// so lower them through each enclosing finally without duplicating its body.
struct TryRegion {
	function int
	depth    int
	cleanup  bool
	iterator bool
	async_   bool
mut:
	exits []string
}

fn (mut c Compiler) abrupt(kind string, line int) {
	mut depth := c.scopes
	target := if kind == 'break' { c.break_scope } else { c.loop_scope }
	for i := c.regions.len - 1; i >= 0; i-- {
		region := c.regions[i]
		if region.function != c.active || (kind != 'return'
			&& (target > region.depth || (region.iterator && target == region.depth))) {
			break
		}
		for depth > region.depth {
			c.op(.leave, line)
			depth--
		}
		c.op(.try_end, line)
		if region.iterator && kind != 'continue' {
			c.close_iterator(line, false, region.async_)
		}
		if region.cleanup {
			if kind == 'return' {
				c.emit(.store, 0, '#payload', line)
				c.op(.drop, line)
			}
			c.emit(.text, 0, kind, line)
			c.emit(.store, 0, '#completion', line)
			c.op(.drop, line)
			if kind !in region.exits { c.regions[i].exits << kind }
			c.emit(.jump, -3, '', line)
			return
		}
	}
	if kind == 'return' {
		c.op(.ret, line)
	} else {
		for _ in target .. depth { c.op(.leave, line) }
		c.emit(.jump, if kind == 'break' { -1 } else { -2 }, '', line)
	}
}

fn (mut c Compiler) try_statement(line int) ! {
	start := c.pos
	c.group('{', '}')!
	has_catch := c.take('catch')
	if has_catch {
		if c.peek() == '(' { c.group('(', ')')! }
		c.group('{', '}')!
	}
	cleanup := c.peek() == 'finally'
	if !has_catch && !cleanup { return c.problem('expected catch or finally') }
	c.pos = start
	generator := c.in_generator()
	mut rethrow := -1
	if cleanup {
		c.enter(line)
		for key in ['#completion', '#payload'] {
			c.op(.undefined, line)
			c.emit(.bind, 0, key, line)
		}
		rethrow = c.emit(if generator { Op.try_finally } else { Op.try_begin }, 0, '', line)
		c.regions << TryRegion{ function: c.active, depth: c.scopes, cleanup: true }
	}
	mut handler := -1
	if has_catch {
		handler = c.emit(.try_begin, 0, '', line)
		c.regions << TryRegion{ function: c.active, depth: c.scopes }
	}
	c.statement()!
	if has_catch {
		c.regions.pop()
		c.op(.try_end, line)
		skip := c.emit(.jump, 0, '', line)
		c.patch(handler)
		c.expect('catch')!
		c.enter(line)
		if c.take('(') {
			pattern := c.binding()!
			c.annotation()!
			c.expect(')')!
			mut names := map[string]bool{}
			c.bind_value(pattern, .bind, mut names)!
		} else {
			c.op(.drop, line)
		}
		c.expect('{')!
		c.body(false)!
		c.leave(line)
		c.patch(skip)
	}
	if !cleanup { return }
	c.expect('finally')!
	if c.peek() != '{' { return c.problem('expected finally block') }
	region := c.regions.pop()
	c.op(.try_end, line)
	normal := c.emit(.jump, 0, '', line)
	c.patch(rethrow)
	c.emit(.store, 0, '#payload', line)
	c.op(.drop, line)
	if generator {
		c.emit(.lookup, 0, '#isReturning', line)
		c.emit(.call, 0, '', line)
		throwing := c.emit(.jump_false, 0, '', line)
		c.emit(.text, 0, 'return', line)
		completed := c.emit(.jump, 0, '', line)
		c.patch(throwing)
		c.emit(.text, 0, 'throw', line)
		c.patch(completed)
	} else {
		c.emit(.text, 0, 'throw', line)
	}
	c.emit(.store, 0, '#completion', line)
	c.op(.drop, line)
	c.patch(normal)
	for i in rethrow .. c.pc() {
		ins := c.functions[c.active].code[i]
		if ins.op == .jump && ins.a == -3 { c.patch(i) }
	}
	c.statement()!
	mut kinds := ['throw']
	kinds << region.exits
	if generator && 'return' !in kinds { kinds << 'return' }
	for kind in kinds {
		c.emit(.lookup, 0, '#completion', line)
		c.emit(.text, 0, kind, line)
		c.emit(.binary, 0, '===', line)
		next := c.emit(.jump_false, 0, '', line)
		if kind in ['throw', 'return'] { c.emit(.lookup, 0, '#payload', line) }
		if kind == 'throw' { c.op(.raise, line) } else { c.abrupt(kind, line) }
		c.patch(next)
	}
	c.leave(line)
}
