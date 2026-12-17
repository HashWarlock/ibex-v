module ibex

fn check_regex_script(script string, want string) ! {
	program := compile(script, 'regexp.js')!
	report := execute(program, Config{})
	assert report.ok, script + ' ' + report.error
	assert report.result == want, script
}

fn test_regex_literals_and_constructor_flags() ! {
	check_regex_script(r'/^\p{Letter}+\p{Number}+\P{ASCII}$/u.test("Éë2🐐")', 'true')!
	check_regex_script(r'/^\p{Extended_Pictographic}\p{Emoji_Modifier}$/u.test("👋🏽")', 'true')!
	check_regex_script(r'const r = new RegExp("a/b", "yig"); [r.flags, r.source, r.toString(), r.sticky].join("|")', r'giy|a\/b|/a\/b/giy|true')!
	check_regex_script(r'const r = /^a.b$/mis; r.test("not\nA\nb\nagain")', 'true')!
	check_regex_script(r'const x = "a🐐b"; [/^a.b$/.test(x), /^a.b$/u.test(x), x.match(/./gu).length, /b/u.exec(x).index].join()', 'false,true,3,3')!
	check_regex_script(r'/[\u{1f600}-\u{1f64f}]/u.test("😃")', 'true')!
	check_regex_script(r'/\x41[\d\w]+\s\bB/.test("A2f B")', 'true')!
	check_regex_script(r'const r = /\d+/y; r.lastIndex=1; [r.exec("x45-B")[0],r.lastIndex,r.test("x45-B"),r.lastIndex].join()', '45,3,false,0')!
	check_regex_script(r'const r = /b/g; r.lastIndex=Infinity; [r.test("b"),r.lastIndex].join()', 'false,0')!
}

fn test_regex_captures_and_ordered_backtracking() ! {
	check_regex_script(r'const x = /(?<id>[a-z]+)-(\d{2,4})/di.exec("xyz ABC-008"); [x.index,x.input,x.groups.id,x.indices.groups.id.join(":"),x[2]].join("|")', '4|xyz ABC-008|ABC|4:7|008')!
	check_regex_script(r'/(?<word>[a-z]+)=\k<word>/i.exec("Xy=xy")[0]', 'Xy=xy')!
	check_regex_script(r'/<(\w+)>.*?<\/\1>/.exec("<i>one</i><i>two</i>")[0]', '<i>one</i>')!
	check_regex_script(r'/(?<=([ab]+)([bc]+))$/.exec("abc").join(":")', ':a:bc')!
	check_regex_script(r'"12px 45mm 67px".match(/\d+(?=px)/g).join()', '12,67')!
	check_regex_script(r'/(?<!bad )idea/.test("bad idea") || /more(?!s)/.test("mores")', 'false')!
	check_regex_script(r'/(a*)*b/.test("aaab") && /^(?:ab|a)+b$/.test("aab")', 'true')!
	check_regex_script(r'JSON.stringify(/(a|(b))*/.exec("baa"))', '["baa","a",null]')!
}

fn test_regex_string_operations() ! {
	check_regex_script(r'const r = /(?<v>[a-z])(\d)/g; r.lastIndex=1; const it="x2 y3".matchAll(r); const first=it.next(); [first.value.groups.v,first.value.index,it.next().done,r.lastIndex].join()', 'y,3,true,1')!
	check_regex_script(r'const xs=[];for (const m of "first second".matchAll(/\w+/g)) xs.push(m.index);xs.join()', '0,6')!
	check_regex_script(r'const r=/a/g; r.lastIndex=8; const pos="ba".search(r); [pos,r.lastIndex].join()', '1,8')!
	check_regex_script(r'"a/b,c".split(/([/,])/,4).join("|")', 'a|/|b|,')!
	check_regex_script(r'"abc".split(/\s*/).join("-") + "".split(/(?:)/).length', 'a-b-c0')!
	check_regex_script(r'"cat-12 dog-03".replaceAll(/(?<animal>\w+)-(\d+)/g, "$2:$<animal>")', '12:cat 03:dog')!
	check_regex_script(r'"a1b2".replace(/([a-z])(\d)/g,(s,letter,n,i)=>letter+(Number(n)+i))', 'a1b4')!
	check_regex_script(r'"ab".replace(/(?:)/g,"-")', '-a-b-')!
	check_regex_script(r'"abc".replace(/(?<c>b)/,"$1$$$&$<missing>$<unfinished")', r'ab$b$<unfinishedc')!
}

fn test_regex_limits_and_invalid_patterns() ! {
	for pattern in ['[z-a]', '(', ')', '*a', '{3}', 'a{3,1}', '(?<same>x)(?<same>y)', r'\k<missing>',
		'('.repeat(33) + ')'.repeat(33), 'x'.repeat(4097)] {
		mut vm := Machine{ root: &Scope{}, remaining: 10_000_000 }
		vm.regex_constructor([text(pattern)]) or { continue }
		assert false, pattern
	}
	for source in ['new RegExp("a","gg")', 'new RegExp("a","q")', '"ab".matchAll(/a/)',
		'"ab".replaceAll(/a/,"b")'] {
		report := execute(compile(source, 'regexp.js')!, Config{})
		assert !report.ok, source
	}
	program := compile('const re = /^(a+)+b$/; re.test("a".repeat(24))', 'bounded.js')!
	assert execute(program, Config{ fuel: 1000 }).exit_code == 3
	assert execute(program, Config{ fuel: 1_000_000, max_heap_mb: 1 }).exit_code == 5
}

fn test_regex_utf16_units_and_grouped_assertions() ! {
	check_regex_script(r'JSON.stringify("🐐".match(/./g))', r'["\ud83d","\udc10"]')!
	check_regex_script(r'JSON.stringify("🐐".match(/./gu))', r'["🐐"]')!
	check_regex_script(r'/\uD800/u.test("a\uD800b")', 'true')!
	check_regex_script(r'/^(?:(?!x)[a-z])+$/.test("abc") && !/^(?:(?!x)[a-z])+$/.test("abx")', 'true')!
	check_regex_script(r'/^\p{Mn}\p{Me}\p{Mc}$/u.test("\u0301\u20dd\u0903")', 'true')!
	check_regex_script(r'const pattern=/x/; Object.defineProperty(pattern,Symbol.match,{value:(s)=>s.length}); "abc".match(pattern)', '3')!
}
