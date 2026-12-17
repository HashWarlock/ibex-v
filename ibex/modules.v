module ibex

// Module parsing and linking are filesystem-free. Only a host that explicitly
// supplies dependency edges can link a program. compile() remains single-source.
pub struct ModuleFile {
	tokens  []Token
	imports map[string]ModuleRef
	exports map[string]ModuleRef
	stars   []string
pub:
	filename    string
	requests    []string
	token_count int
	link        bool
}

struct ModuleRef {
	spec string
	name string
	line int
}

struct ModuleSyntax {
mut:
	requests []string
	imports  map[string]ModuleRef
	exports  map[string]ModuleRef
	stars    []string
	link     bool
}

struct ModuleName {
	name  string
	alias string
	line  int
}

fn (mut c Compiler) module_path() !string {
	if c.current().kind != .text { return c.problem('expected a quoted module path') }
	path := c.current().s
	if (!path.starts_with('./') && !path.starts_with('../')) || path.contains_u8(0)
		|| path.len > 4096 || path.contains('\\') {
		return c.problem('expected a relative module path')
	}
	c.pos++
	c.terminate()!
	return path
}

fn (mut c Compiler) module_names() ![]ModuleName {
	c.expect('{')!
	mut names := []ModuleName{}
	for c.peek() != '}' {
		line := c.line()
		type_only := c.peek() == 'type' && c.at(c.pos + 1) !in ['as', ',', '}']
		if type_only { c.pos++ }
		name := c.word()!
		alias := if c.take('as') { c.word()! } else { name }
		if !type_only { names << ModuleName{name, alias, line} }
		if !c.take(',') { break }
	}
	c.expect('}')!
	return names
}

fn (mut c Compiler) module_import(mut syntax ModuleSyntax) ! {
	syntax.link = true
	if c.current().kind == .text {
		syntax.requests << c.module_path()!
		return
	}
	type_only := c.peek() == 'type' && c.at(c.pos + 1) != 'from'
	if type_only { c.pos++ }
	mut names := []ModuleName{}
	mut more := true
	if c.current().kind == .word {
		line := c.line()
		names << ModuleName{'default', c.identifier()!, line}
		more = c.take(',')
	}
	if more {
		if c.take('*') {
			c.expect('as')!
			names << ModuleName{'*', c.identifier()!, c.line()}
		} else {
			names << c.module_names()!
		}
	}
	c.expect('from')!
	path := c.module_path()!
	if type_only { return }
	syntax.requests << path
	for name in names {
		if name.alias in syntax.imports || name.alias == 'default' {
			return c.problem('duplicate or invalid import "${name.alias}"')
		}
		syntax.imports[name.alias] = ModuleRef{path, name.name, name.line}
	}
}

fn (mut c Compiler) module_export(mut syntax ModuleSyntax, mut out []Token) ! {
	line := c.line()
	type_only := c.peek() == 'type' && c.at(c.pos + 1) in ['{', '*']
	if type_only { c.pos++ }
	if c.take('*') {
		syntax.link = true
		alias := if c.take('as') { c.word()! } else { '' }
		c.expect('from')!
		path := c.module_path()!
		if !type_only {
			syntax.requests << path
			if alias == '' {
				syntax.stars << path
			} else {
				if alias in syntax.exports { return c.problem('duplicate export "${alias}"') }
				syntax.exports[alias] = ModuleRef{path, '*', line}
			}
		}
		return
	}
	if c.peek() == '{' {
		syntax.link = true
		names := c.module_names()!
		mut path := ''
		if c.take('from') {
			path = c.module_path()!
			if !type_only { syntax.requests << path }
		} else {
			c.terminate()!
		}
		if !type_only {
			for item in names {
				if item.alias in syntax.exports {
					return c.problem('duplicate export "${item.alias}"')
				}
				syntax.exports[item.alias] = ModuleRef{path, item.name, item.line}
			}
		}
		return
	}
	default_ := c.take('default')
	if c.peek() in ['interface', 'type'] { return }
	mut pos := c.pos
	if c.at(pos) in ['async', 'abstract'] || (c.at(pos) == 'const' && c.at(pos + 1) == 'enum') {
		pos++
	}
	mut names := []string{}
	if c.at(pos) in ['function', 'class', 'enum', 'namespace'] {
		function_ := c.at(pos) == 'function'
		pos++
		if c.at(pos) == '*' { pos++ }
		if pos < c.tokens.len && c.tokens[pos].kind == .word && c.at(pos) != 'extends' {
			if function_ {
				// TypeScript overload signatures create no runtime binding.
				save := c.pos
				c.pos = pos + 1
				if c.overload_signature()! { return }
				c.pos = save
			}
			names << c.at(pos)
		}
	} else if !default_ && c.peek() in ['const', 'let', 'var'] {
		// Reuse the compiler's binding grammar, including destructuring.
		begin := c.pos
		hoisted := c.hoisted.len
		names = c.declarations()!
		// An uninitialized var is present only in the hoisted declarations.
		if hoisted < c.hoisted.len {
			mut unique := map[string]bool{}
			for name in names { unique[name] = true }
			for name in c.hoisted[hoisted..] { unique[name] = true }
			names = unique.keys()
		}
		out << c.tokens[begin..c.pos]
	}
	if names.len == 0 {
		if !default_ { return c.problem('unsupported export') }
		out << Token{.word, 'const', line}
		out << Token{.word, '#default', line}
		out << Token{.symbol, '=', line}
		names << '#default'
	}
	for name in names {
		key := if default_ { 'default' } else { name }
		if key in syntax.exports { return c.problem('duplicate export "${key}"') }
		syntax.exports[key] = ModuleRef{'', name, line}
	}
}

// parse_module recognizes declarations at top level only. String literals,
// comments, template substitutions and regular expressions follow lex().
pub fn parse_module(source string, filename string) !ModuleFile {
	tokens := lex(source, filename)!
	mut c := Compiler{ filename: filename, tokens: tokens, functions: [Function{ name: '<main>' }] }
	mut syntax := ModuleSyntax{}
	mut out := []Token{cap: tokens.len}
	mut depth := 0
	for c.current().kind != .eof {
		s := c.peek()
		if depth == 0 && s in ['import', 'export'] && (c.pos == 0 || c.at(c.pos - 1) !in [
			'.',
			'?.',
		]) {
			if c.pos > 0 && !c.newline() && c.at(c.pos - 1) !in [';', '}'] {
				return c.problem('expected a top-level module declaration')
			}
			// A removed declaration must still break a preceding expression,
			// even if the line following it begins with '(' or '['.
			out << Token{.symbol, ';', c.line()}
			c.pos++
			if s == 'import' {
				c.module_import(mut syntax)!
			} else {
				c.module_export(mut syntax, mut out)!
			}
			continue
		}
		if s in ['(', '[', '{'] { depth++ }
		if s in [')', ']', '}'] { depth-- }
		if depth < 0 { return c.problem('unmatched closing delimiter') }
		out << c.current()
		c.pos++
	}
	out << c.current()
	return ModuleFile{
		filename:    filename
		requests:    syntax.requests
		token_count: tokens.len
		link:        syntax.link
		tokens:      out
		imports:     syntax.imports
		exports:     syntax.exports
		stars:       syntax.stars
	}
}
