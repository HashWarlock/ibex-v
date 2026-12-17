module ibex

// The compiler emits stack instructions directly. A function slot is reserved
// before its body is parsed, so nested functions keep stable closure indices.
struct Compiler {
	filename string
	tokens   []Token
mut:
	pos              int
	functions        []Function
	active           int
	scopes           int
	loop_scope       int = -1
	break_scope      int = -1
	needs_super      bool
	super_mode       SuperMode
	nesting          int
	emitted          int
	hoisted          []string
	template_sites   []string
	derived_ctor     int = -1
	parameter_fields []string
	class_depth      int
	regions          []TryRegion
}

pub fn compile(source string, filename string) !Program {
	mut c := Compiler{
		filename:  filename
		tokens:    lex(source, filename)!
		functions: [Function{ name: '<main>' }]
	}
	c.body(true)!
	c.check_size()!
	return Program{ source: filename, functions: c.functions }
}

fn (c &Compiler) current() Token {
	return c.tokens[c.pos]
}

fn (c &Compiler) line() int {
	return c.current().line
}

// Punctuation inside string literals must not affect the grammar.
fn (c &Compiler) at(i int) string {
	if i >= c.tokens.len || c.tokens[i].kind !in [.symbol, .word] {
		return ''
	}
	return c.tokens[i].s
}

fn (c &Compiler) peek() string {
	return c.at(c.pos)
}

fn (mut c Compiler) take(s string) bool {
	if c.peek() == s {
		c.pos++
		return true
	}
	return false
}

fn (c &Compiler) problem(message string) IError {
	return error('${c.filename}:${c.line()}: ${message}')
}

fn (mut c Compiler) expect(s string) ! {
	if !c.take(s) {
		return c.problem('expected "${s}"')
	}
}

fn (mut c Compiler) word() !string {
	if c.current().kind != .word {
		return c.problem('expected identifier')
	}
	s := c.peek()
	c.pos++
	return s
}

fn (mut c Compiler) identifier() !string {
	if c.peek() in ['if', 'else', 'function', 'const', 'let', 'var', 'return', 'for', 'while',
		'do', 'throw', 'break', 'continue', 'new', 'typeof', 'this', 'class', 'extends', 'import',
		'export', 'default', 'case', 'switch', 'true', 'false', 'null', 'delete', 'in', 'instanceof',
		'try', 'catch', 'finally', 'with', 'debugger', 'void', 'yield', 'await', 'super'] {
		return c.problem('unexpected or unsupported keyword "${c.peek()}"')
	}
	return c.word()!
}

fn (c &Compiler) newline() bool {
	return c.pos > 0 && c.tokens[c.pos - 1].line < c.line()
}

fn (mut c Compiler) terminate() ! {
	if !c.take(';') && c.current().kind != .eof && c.peek() != '}' && !c.newline() {
		return c.problem('expected ";" or a line break')
	}
}

fn (c &Compiler) check_size() ! {
	if c.emitted > vib_max_instructions {
		return c.problem('instruction limit exceeded')
	}
}

fn (mut c Compiler) nest() ! {
	c.check_size()!
	if c.nesting >= 192 {
		return c.problem('syntax nesting limit exceeded')
	}
	c.nesting++
}

fn (c &Compiler) pc() int {
	return c.functions[c.active].code.len
}

fn (mut c Compiler) emit(op Op, a int, s string, line int) int {
	i := c.pc()
	c.emitted++
	c.functions[c.active].code << Instruction{op, a, s, line}
	return i
}

fn (mut c Compiler) op(op Op, line int) {
	c.emit(op, 0, '', line)
}

fn (mut c Compiler) patch(i int) {
	target := c.pc()
	c.functions[c.active].code[i].a = target
}

fn (mut c Compiler) enter(line int) {
	c.op(.enter, line)
	c.scopes++
}

fn (mut c Compiler) leave(line int) {
	c.op(.leave, line)
	c.scopes--
}

// Hoist declarations to the start of their own lexical block. Branches emitted
// inside the block move with its instructions; incoming branches run the prologue.
fn (mut c Compiler) body(main bool) ! {
	begin := c.pc()
	var_start := c.hoisted.len
	mut prologue := []Instruction{}
	for c.current().kind != .eof && (main || c.peek() != '}') {
		line := c.line()
		if main && c.take('export') {
			if c.take('default') {
				if c.peek() != 'function' || c.at(c.pos + 1) == '(' {
					c.expression(1)!
					c.op(.result, line)
					c.terminate()!
					continue
				}
			} else if c.peek() !in ['function', 'async', 'const', 'let', 'var', 'interface', 'type',
				'enum', 'namespace', 'class', 'abstract'] {
				return c.problem('unsupported export')
			}
		}
		async_ := c.peek() == 'async' && c.at(c.pos + 1) == 'function' && c.tokens[c.pos + 1].line == line
		if async_ { c.pos++ }
		if c.take('function') {
			generator := c.take('*')
			name := c.identifier()!
			if c.overload_signature()! { continue }
			index := c.function_body(mark_function(name, async_, generator), false, false)!
			prologue << Instruction{.closure, index, '', line}
			prologue << Instruction{.bind, 0, name, line}
			c.emitted += 2
		} else {
			c.statement()!
		}
	}
	line := c.line()
	if !main {
		c.expect('}')!
	}
	if main || c.scopes == 0 {
		mut declared := map[string]bool{}
		for param in c.functions[c.active].params { declared[param] = true }
		for ins in prologue { if ins.op == .bind { declared[ins.s] = true } }
		for name in c.hoisted[var_start..] {
			if name in declared { continue }
			declared[name] = true
			prologue << Instruction{.undefined, 0, '', line}
			prologue << Instruction{.bind, 0, name, line}
			c.emitted += 2
		}
		c.hoisted.trim(var_start)
	}
	if main {
		for site in c.template_sites {
			prologue << Instruction{.undefined, 0, '', line}
			prologue << Instruction{.bind, 0, site, line}
			c.emitted += 2
		}
	}
	c.prepend(c.active, begin, prologue)
	if main || c.scopes == 0 {
		c.op(.undefined, line)
		c.op(.ret, line)
	}
}

fn (mut c Compiler) prepend(index int, begin int, prologue []Instruction) {
	if prologue.len > 0 {
		for i in begin .. c.functions[index].code.len {
			ins := c.functions[index].code[i]
			if ins.op in [.jump, .jump_true, .jump_false, .try_begin, .try_finally] && ins.a >= begin {
				c.functions[index].code[i].a += prologue.len
			}
		}
		c.functions[index].code.insert(begin, prologue)
	}
}

fn mark_function(name string, async_ bool, generator bool) string {
	if generator && async_ { return '<async-gen>:' + name }
	if generator { return '<gen>:' + name }
	if async_ { return '<async>:' + name }
	return name
}

fn (c &Compiler) in_generator() bool {
	name := c.functions[c.active].name
	return name.starts_with('<gen>:') || name.starts_with('<async-gen>:')
}

fn (c &Compiler) in_async() bool {
	name := c.functions[c.active].name
	return name.starts_with('<async>:') || name.starts_with('<async-gen>:')
}

// Async generators have two suspension modes. Only await is an internal
// suspension. A regular yield publishes a new value to the consumer.
fn (mut c Compiler) await_top(line int) {
	if c.in_generator() { c.transform_top('#awaitValue', line) }
	c.op(.yield_value, line)
}

@[params]
struct ConstructorOptions {
	super_mode  SuperMode
	constructor bool
	derived     bool
}

fn (mut c Compiler) function_body(name string, arrow bool, single bool, opts ConstructorOptions) !int {
	c.nest()!
	defer { c.nesting-- }
	if c.functions.len >= vib_max_functions {
		return c.problem('function limit exceeded')
	}
	previous := c.active
	depth := c.scopes
	enclosing := c.loop_scope
	old_break := c.break_scope
	old_super := c.needs_super
	old_mode := c.super_mode
	c.active = c.functions.len
	c.functions << Function{ name: name }
	c.scopes = 0
	c.loop_scope = -1
	c.break_scope = -1
	if !arrow {
		c.needs_super = opts.constructor && opts.derived
		c.super_mode = opts.super_mode
	}
	if opts.constructor && opts.derived {
		c.op(.no, c.line())
		c.emit(.bind, 0, '#ready', c.line())
	}
	mut params := []string{}
	mut fields := []string{}
	if single {
		params << c.identifier()!
	} else {
		if c.peek() == '<' {
			c.group('<', '>')!
		}
		c.expect('(')!
		mut names := map[string]bool{}
		for c.peek() != ')' {
			if params.len >= vib_max_params {
				return c.problem('parameter limit exceeded')
			}
			line := c.line()
			if !arrow && params.len == 0 && c.peek() == 'this' && c.at(c.pos + 1) == ':' {
				c.pos++
				c.annotation()!
				if !c.take(',') { break }
				continue
			}
			if c.take('...') {
				rest := c.binding()!
				c.annotation()!
				c.emit(.lookup, 0, '#args', line)
				c.array_rest(params.len, line)
				c.bind_value(rest, .bind, mut names)!
				break
			}
			mut property := false
			if opts.constructor {
				for c.peek() in ['public', 'private', 'protected', 'readonly', 'override']
					&& c.tokens[c.pos + 1].kind == .word {
					property = true
					c.pos++
				}
			}
			pattern := c.binding()!
			destructured := pattern.name == ''
			param := if destructured { '#param${params.len}' } else { pattern.name }
			if !destructured {
				if param in names { return c.problem('duplicate parameter "${param}"') }
				names[param] = true
			}
			params << param
			if property { fields << param }
			c.take('?')
			c.annotation()!
			if destructured || c.peek() == '=' {
				c.emit(.lookup, 0, param, line)
				c.default_value()!
				if destructured {
					c.bind_value(pattern, .bind, mut names)!
				} else {
					c.emit(.store, 0, param, line)
					c.op(.drop, line)
				}
			}
			if !c.take(',') { break }
		}
		c.expect(')')!
		c.annotation()!
	}
	if arrow {
		c.expect('=>')!
	}
	c.functions[c.active].params = params
	old_ctor := c.derived_ctor
	old_fields := c.parameter_fields.clone()
	if opts.constructor {
		if opts.derived {
			c.derived_ctor = c.active
			c.parameter_fields = fields
		} else {
			c.initialize_fields(fields, c.line())
		}
	}
	if arrow && c.peek() != '{' {
		line := c.line()
		c.expression(1)!
		c.op(.ret, line)
	} else {
		c.expect('{')!
		c.body(false)!
	}
	index := c.active
	c.active = previous
	c.scopes = depth
	c.loop_scope = enclosing
	c.break_scope = old_break
	c.needs_super = old_super
	c.super_mode = old_mode
	c.derived_ctor = old_ctor
	c.parameter_fields = old_fields
	return index
}

// Type-only syntax is erased. This does not type-check the input.
fn (mut c Compiler) group(open string, close string) ! {
	c.expect(open)!
	mut depth := 1
	for depth > 0 {
		if c.current().kind == .eof {
			return c.problem('expected "${close}"')
		}
		s := c.peek()
		if s == open { depth++ }
		if s == close { depth-- }
		if close == '>' && s in ['>>', '>>>'] { depth -= s.len }
		c.pos++
	}
	if depth != 0 { return c.problem('unmatched generic type delimiter') }
}

fn (mut c Compiler) annotation() ! {
	if c.take(':') { c.type_expr()! }
}

fn (mut c Compiler) type_expr() ! {
	c.nest()!
	defer { c.nesting-- }
	for {
		c.take('readonly')
		if c.peek() in ['keyof', 'typeof', 'unique'] { c.pos++ }
		if c.peek() == '{' {
			c.group('{', '}')!
		} else if c.peek() == '(' {
			c.group('(', ')')!
			if c.take('=>') { c.type_expr()! }
		} else if c.peek() == '[' {
			c.group('[', ']')!
		} else if c.current().kind in [.number, .text] {
			c.pos++
		} else {
			c.word()!
			for c.take('.') { c.word()! }
			if c.peek() == '<' { c.group('<', '>')! }
		}
		for c.peek() == '[' && !c.newline() { c.group('[', ']')! }
		if !c.take('|') && !c.take('&') { break }
	}
}
