module ibex

import strconv
import strings

enum TokenKind {
	word
	number
	bigint
	text
	raw
	uncooked
	regex
	symbol
	eof
}

struct Token {
	kind TokenKind
	s    string
	line int
}

struct Lexer {
	source   string
	filename string
mut:
	pos    int
	line   int = 1
	tokens []Token
}

fn lex(source string, filename string) ![]Token {
	mut scanner := Lexer{ source: source, filename: filename }
	if source.starts_with('\xef\xbb\xbf') {
		scanner.pos = 3
	}
	scanner.scan(0)!
	scanner.emit(.eof, '', scanner.line)!
	return scanner.tokens
}

fn (mut l Lexer) emit(kind TokenKind, s string, line int) ! {
	if l.tokens.len >= 500_000 {
		return l.fail(line, 'token limit exceeded')
	}
	l.tokens << Token{kind, s, line}
}

fn (l &Lexer) fail(line int, message string) IError {
	return error('${l.filename}:${line}: ${message}')
}

fn (l &Lexer) peek(distance int) u8 {
	i := l.pos + distance
	return if i < l.source.len { l.source[i] } else { u8(0) }
}

fn (mut l Lexer) newline() {
	if l.peek(0) == `\r` && l.peek(1) == `\n` {
		l.pos++
	}
	l.pos++
	l.line++
}

fn ident_start(c u8) bool {
	return c.is_letter() || c == `_` || c == `$`
}

// A nonzero depth scans one template interpolation, stopping at its matching brace.
// Object literals, nested templates, and quoted braces all have their normal meaning.
fn (mut l Lexer) scan(depth int) ! {
	if depth > 64 {
		return l.fail(l.line, 'template nesting limit exceeded')
	}
	mut braces := 0
	for l.pos < l.source.len {
		c := l.peek(0)
		next := l.peek(1)
		start := l.pos
		line := l.line
		if c in [`\r`, `\n`] {
			l.newline()
		} else if c.is_space() {
			l.pos++
		} else if (c == `/` && next == `/`) || (start == 0 && c == `#` && next == `!`) {
			l.pos += 2
			for l.pos < l.source.len && l.peek(0) !in [`\r`, `\n`] {
				l.pos++
			}
		} else if c == `/` && next == `*` {
			l.pos += 2
			for l.peek(0) != `*` || l.peek(1) != `/` {
				if l.pos == l.source.len {
					return l.fail(line, 'unterminated comment')
				}
				if l.peek(0) in [`\r`, `\n`] {
					l.newline()
				} else {
					l.pos++
				}
			}
			l.pos += 2
		} else if c == `/` && l.regex_allowed() {
			l.regex_literal()!
		} else if ident_start(c) {
			l.pos++
			for ident_start(l.peek(0)) || l.peek(0).is_digit() {
				l.pos++
			}
			l.emit(.word, l.source[start..l.pos], line)!
		} else if c.is_digit() || (c == `.` && next.is_digit()) {
			l.number_literal()!
		} else if c in [`'`, `"`, u8(96)] {
			l.quoted(c, depth)!
		} else if '(){}[];:.,?=+-*/%!~&|^<>#'.contains_u8(c) {
			if c == `}` && depth > 0 && braces == 0 {
				l.pos++
				return
			}
			if c == `{` {
				braces++
			} else if c == `}` {
				braces--
			}
			l.symbol()!
		} else {
			return l.fail(line, 'unexpected source byte 0x' + c.hex())
		}
	}
	if depth > 0 {
		return l.fail(l.line, 'unterminated template expression')
	}
}

// A slash after a value is division. At an expression boundary it opens a
// regexp. Consume the complete literal so braces never end a template early.
fn (l &Lexer) regex_allowed() bool {
	if l.tokens.len == 0 { return true }
	prev := l.tokens.last()
	if prev.kind == .word {
		return prev.s in ['return', 'throw', 'typeof', 'void', 'delete', 'case', 'in', 'instanceof',
			'await', 'yield']
	}
	if prev.kind != .symbol || prev.s in [')', ']', '}', '`', '++', '--', '.', '?.'] {
		return false
	}
	return l.peek(1) != `=` || prev.s in ['=', '(', '[', ',', ':', '=>']
}

fn (mut l Lexer) regex_literal() ! {
	start := l.pos
	l.pos++
	mut bracket := false
	for l.pos < l.source.len {
		ch := l.peek(0)
		if ch in [`\r`, `\n`] { break }
		l.pos++
		if ch == `\\` {
			if l.pos == l.source.len || l.peek(0) in [`\r`, `\n`] { break }
			l.pos++
		} else if ch == `[` {
			bracket = true
		} else if ch == `]` {
			bracket = false
		} else if ch == `/` && !bracket {
			flags := l.pos
			for ident_start(l.peek(0)) || l.peek(0).is_digit() {
				flag := l.peek(0)
				if !'dgimsuvy'.contains_u8(flag) || l.source[flags..l.pos].contains_u8(flag) {
					return l.fail(l.line, 'invalid regular expression flags')
				}
				l.pos++
			}
			l.emit(.regex, l.source[start..l.pos], l.line)!
			return
		}
	}
	return l.fail(l.line, 'unterminated regular expression')
}

fn (mut l Lexer) number_literal() ! {
	start := l.pos
	if l.peek(0) == `0` {
		base := match l.peek(1) {
			`x`, `X` { 16 }
			`b`, `B` { 2 }
			`o`, `O` { 8 }
			else { 10 }
		}
		if base != 10 {
			l.pos += 2
			for ident_start(l.peek(0)) || l.peek(0).is_digit() {
				l.pos++
			}
			if l.source[l.pos - 1] == `n` {
				digits := l.source[start + 2..l.pos - 1]
				if digits == '' || digits.starts_with('_') || digits.ends_with('_')
					|| digits.contains('__') {
					return l.fail(l.line, 'invalid bigint literal')
				}
				for ch in digits {
					if ch != `_` && (!ch.is_hex_digit() || (base < 10 && ch >= `0` + base)) {
						return l.fail(l.line, 'invalid bigint digit')
					}
				}
				l.emit(.bigint, l.source[start..l.pos - 1].replace('_', ''), l.line)!
				return
			}
			// The bytecode and VM consume decimal text regardless of source radix.
			n := strconv.common_parse_uint(l.source[start + 2..l.pos], base, 64, true, true) or {
				return l.fail(l.line, 'invalid or oversized base-' + base.str() + ' literal')
			}
			l.emit(.number, n.str(), l.line)!
			return
		}
		if l.peek(1).is_digit() || l.peek(1) == `_` {
			return l.fail(l.line, 'unexpected leading zero in decimal literal')
		}
	}
	l.digits()
	if l.peek(0) == `n` && !ident_start(l.peek(1)) && !l.peek(1).is_digit() {
		l.emit(.bigint, l.source[start..l.pos].replace('_', ''), l.line)!
		l.pos++
		return
	}
	if l.peek(0) == `.` {
		l.pos++
		l.digits()
	}
	if l.peek(0) in [`e`, `E`] {
		l.pos++
		if l.peek(0) in [`+`, `-`] {
			l.pos++
		}
		if !l.peek(0).is_digit() {
			return l.fail(l.line, 'expected digits after exponent')
		}
		l.digits()
	}
	if ident_start(l.peek(0)) {
		return l.fail(l.line, 'invalid decimal literal')
	}
	l.emit(.number, l.source[start..l.pos].replace('_', ''), l.line)!
}

fn (mut l Lexer) digits() {
	for l.peek(0).is_digit() {
		l.pos++
		if l.peek(0) == `_` && l.peek(1).is_digit() {
			l.pos++
		}
	}
}

fn (mut l Lexer) symbol() ! {
	start := l.pos
	if start + 4 <= l.source.len && l.source[start..start + 4] == '>>>=' {
		l.pos += 4
	} else if start + 3 <= l.source.len && l.source[start..start + 3] in ['===', '!==', '**=',
		'>>>', '>>=', '<<=', '&&=', '||=', '??=', '...'] {
		l.pos += 3
	} else if start + 2 <= l.source.len && l.source[start..start + 2] in ['=>', '++', '--', '==',
		'!=', '+=', '-=', '*=', '/=', '%=', '&&', '||', '**', '>=', '<=', '??', '?.', '<<', '>>',
		'&=', '|=', '^='] {
		l.pos += 2
	} else {
		l.pos++
	}
	l.emit(.symbol, l.source[start..l.pos], l.line)!
}

fn (mut l Lexer) quoted(quote u8, depth int) ! {
	start := l.line
	mut line := start
	mut invalid := false
	mut raw_start := l.pos + 1
	if quote == 96 { l.emit(.symbol, '`', start)! }
	mut content := strings.new_builder(32)
	l.pos++
	for l.pos < l.source.len {
		c := l.peek(0)
		if c == quote {
			if quote == 96 {
				l.template_part(raw_start, content.str(), invalid, line)!
				l.emit(.symbol, '`', l.line)!
			} else {
				l.emit(.text, content.str(), line)!
			}
			l.pos++
			return
		}
		if c == `\\` {
			l.pos++
			if l.pos == l.source.len {
				break
			}
			if l.peek(0) in [`\r`, `\n`] {
				l.newline()
			} else {
				code := l.escape() or {
					// Malformed escapes are legal only in tagged templates. Keep
					// the raw segment until the compiler knows whether it is tagged.
					if quote != 96 { return err }
					invalid = true
					continue
				}
				if code >= 0xd800 && code <= 0xdfff {
					content.write_string(wtf8_scalar(int(code)))
				} else {
					content.write_rune(code)
				}
			}
		} else if c in [`\r`, `\n`] {
			if quote != 96 {
				break
			}
			l.newline()
			content.write_byte(`\n`)
		} else if quote == 96 && c == `$` && l.peek(1) == `{` {
			l.template_part(raw_start, content.str(), invalid, line)!
			l.emit(.symbol, '(', l.line)!
			l.pos += 2
			l.scan(depth + 1)!
			line = l.line
			raw_start = l.pos
			invalid = false
			l.emit(.symbol, ')', line)!
		} else {
			content.write_byte(c)
			l.pos++
		}
	}
	return l.fail(start, 'unterminated string literal')
}

fn (mut l Lexer) template_part(start int, cooked string, invalid bool, line int) ! {
	raw := l.source[start..l.pos].replace('\r\n', '\n').replace('\r', '\n')
	l.emit(.raw, raw, line)!
	l.emit(if invalid { TokenKind.uncooked } else { TokenKind.text }, cooked, line)!
}

fn (mut l Lexer) escape() !rune {
	c := l.peek(0)
	l.pos++
	match c {
		`n` { return `\n` }
		`t` { return `\t` }
		`r` { return `\r` }
		`v` { return rune(11) }
		`f` { return rune(12) }
		`b` { return rune(8) }
		`0` {
			if !l.peek(0).is_digit() { return rune(0) }
		}
		`x` { return rune(l.hex_escape(2)!) }
		`u` {
			if l.peek(0) == `{` {
				l.pos++
				mut n := 0
				for l.peek(0).is_hex_digit() {
					n++
					if n > 6 {
						return l.fail(l.line, 'invalid Unicode code point')
					}
					l.pos++
				}
				if n == 0 || l.peek(0) != `}` {
					return l.fail(l.line, 'invalid Unicode escape')
				}
				cp := strconv.parse_uint(l.source[l.pos - n..l.pos], 16, 32)!
				if cp > 0x10ffff {
					return l.fail(l.line, 'invalid Unicode code point')
				}
				l.pos++
				return rune(cp)
			}
			mut n := l.hex_escape(4)!
			if n >= 0xd800 && n <= 0xdbff && l.peek(0) == `\\` && l.peek(1) == `u` && l.peek(2) != `{` {
				l.pos += 2
				low := l.hex_escape(4)!
				if low >= 0xdc00 && low <= 0xdfff {
					n = 0x10000 + (n - 0xd800) * 1024 + (low - 0xdc00)
				} else {
					l.pos -= 6
				}
			}
			return rune(n)
		}
		else {
			if !c.is_digit() && c < 128 {
				return rune(c)
			}
		}
	}
	return l.fail(l.line, 'unsupported escape')
}

fn (mut l Lexer) hex_escape(count int) !int {
	start := l.pos
	for _ in 0 .. count {
		if !l.peek(0).is_hex_digit() {
			return l.fail(l.line, 'invalid hexadecimal escape')
		}
		l.pos++
	}
	return int(strconv.parse_uint(l.source[start..l.pos], 16, 32)!)
}
