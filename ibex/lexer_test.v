module ibex

fn test_lexer_tracks_lines_comments_and_numerics() {
	tokens := lex('\xef\xbb\xbf// x\r\nconst \$id_2 = 3.4e+22 /*\r\n two\n*/ + .25;', 'one.ts')!
	assert tokens.map(it.s) == ['const', '\$id_2', '=', '3.4e+22', '+', '.25', ';', '']
	assert tokens.map(it.line) == [2, 2, 2, 2, 4, 4, 4, 4]
	assert tokens[1].kind == .word
	assert tokens[3].kind == .number
	assert tokens[7].kind == .eof
}

fn test_lexer_prefers_longest_symbol() {
	ops := '>>>= >>> >>= >> >= > <<= << <= < => == === != !== += -= *= /= %= **= ** ++ -- && || ?? &= ^= |= &&= ||= ??= ?. ...'
	tokens := lex(ops, 'symbols.ts')!
	assert tokens[..tokens.len - 1].map(it.s) == ops.split(' ')
}

fn test_lexer_decodes_escaped_strings() {
	values := lex(r'"λ\n\t\x41\u03bb\uD83D\uDE00\u{1f600}\\\""', 'strings.ts')!
	assert values[0].kind == .text
	assert values[0].s == 'λ\n\tAλ😀😀\\"'
}

fn test_lexer_template_interpolation_and_braces() {
	tokens := lex(r'`x=${{x: "}"}.x + 1} y=${`${2}`}`', 'template.ts')!
	assert tokens.filter(it.kind == .raw).map(it.s) == ['x=', ' y=', '', '', '']
	assert tokens.filter(it.kind == .text).map(it.s) == ['x=', '}', ' y=', '', '', '']
	assert tokens.filter(it.kind == .symbol).map(it.s) == ['`', '(', '{', ':', '}', '.', '+', ')',
		'(', '`', '(', ')', '`', ')', '`']
}

fn test_lexer_reports_incomplete_and_unsupported_input() {
	for source in ['/*', '1e+', '12x', '"', r'"\uabc"', r'"\u{}"', r'"\u{110000}"', r'`foo ${1',
		r'"abc\', '@'] {
		lex('\n' + source, 'bad.ts') or {
			assert err.msg().starts_with('bad.ts:2: ')
			continue
		}
		assert false, 'accepted ' + source
	}
}

fn test_lexer_numeric_separators_and_bases() {
	tokens := lex('1_700.1_2e1_0 0xA_f 0o17 0b101_001', 'numbers.ts')!
	assert tokens.map(it.s) == ['1700.12e10', '175', '15', '41', '']
	for source in ['0x', '0b2', '0o8', '0_1', '1_.5', '2__2', '0x_ff', '0b1_', '42e_2', '03'] {
		lex(source, 'invalid.ts') or { continue }
		assert false, 'accepted ' + source
	}
}

fn test_lexer_bounds_expansion() {
	mut scanner := Lexer{ filename: 'limit.ts', tokens: []Token{len: 500_000} }
	scanner.emit(.eof, '', 2) or {
		assert err.msg() == 'limit.ts:2: token limit exceeded'
		return
	}
	assert false, 'token limit was not enforced'
}

fn test_lexer_regex_literal_keeps_pattern_escapes() ! {
	tokens := lex(r'const r=/[a/]+\/\d+/gi; const x=6/3; x/=2;', 'regex.ts')!
	assert tokens[3].kind == .regex && tokens[3].s == r'/[a/]+\/\d+/gi'
	assert tokens.filter(it.s in ['/', '/=']).len == 2
	for invalid in ['/unterminated', '/[bad/', '/ok/gg', '/ok/z'] {
		lex(invalid, 'bad.ts') or { continue }
		assert false, 'unexpectedly accepted ${invalid}'
	}
}

fn test_lexer_surrogate_units_and_bigint_literals() ! {
	tokens := lex(r'"\uD800\u0041\u{DFFF}" 0xff_ffn 0b1_01n 2_000n', 'strings.ts')!
	assert tokens[0].s == wtf8_scalar(0xd800) + 'A' + wtf8_scalar(0xdfff)
	assert tokens.filter(it.kind == .bigint).map(it.s) == ['0xffff', '0b101', '2000']
	for bad in ['0x_n', '0o8n', '0b2n', '2.3n', '3en', '01n'] {
		lex(bad, 'bad.ts') or { continue }
		assert false, 'unexpectedly accepted ${bad}'
	}
}
