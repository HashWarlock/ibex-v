module ibex

fn check_library(cases map[string]string) ! {
	for script, want in cases {
		report := execute(compile(script, 'library.ts')!, Config{})
		assert report.ok, script + ': ' + report.error
		assert report.result == want, script
	}
}

fn test_std_array_static_mutation_and_sort() ! {
	check_library({
		'const a = Array.of(1,2); a.unshift(3,4); a.shift(); a.reverse().join("/")': '2/1/4'
		'const a = [1,2]; const b = a.concat([4],5); a[0] = 9; b.at(-2)':            '4'
		'const a = [9,2,3,4]; a.fill(0,1,-1).toString()':                            '9,0,0,4'
		'[3, undefined, 22, 1].sort().join(":")':                                    '1:22:3:'
		'const a = [8,2,10]; a.sort((a,b)=>a-b); a.join(",")':                       '2,8,10'
		'[3,1,4,2].sort((a,b)=>a%2-b%2).join(",")':                                  '4,2,3,1'
		'const a = [3,2,1]; a.sort((x,y)=>{a.pop();return x-y});a.join(",")':        '1,2,3'
		'[1,2,3].indexOf(1,1)':                                                      '-1'
		'[1,2,3].includes(1,-10)':                                                   'true'
		'[2,1,2,3].lastIndexOf(2,-3)':                                               '0'
		'[2,1,2,3].lastIndexOf(2,-10)':                                              '-1'
		'[1,2].at(-3)':                                                              'undefined'
	})!
}

fn test_std_array_short_circuit_and_reduction() ! {
	check_library({
		'[1,2,3].every(x => x > 0)':                                       'true'
		'let n=0; const s = [1,2,3].some(x => { n++; return x===2; }); n': '2'
		'[1,2,3].find(x => x > 1)':                                        '2'
		'[].findIndex(x => true)':                                         '-1'
		'[1,2,3].findLast(x=>x<3)':                                        '2'
		'[1,2,3].findLastIndex(x=>x<3)':                                   '1'
		'[1,2,3].reduceRight((a,b) => a-b)':                               '0'
		'[1,2,3].reduceRight((a,b) => a+b,"")':                            '321'
	})!
}

fn test_std_string_positions_and_limits() ! {
	check_library({
		'"café😃".at(-1)':                '😃'
		'"café".charAt(3)':               'é'
		'"é".charCodeAt(0)':              '233'
		'"🐐".codePointAt(0)':            '128016'
		'"xyz".charCodeAt(-1)':           'NaN'
		'"xyz".at(1e50)':                 'undefined'
		'"abc".repeat(2.9)':              'abcabc'
		'"abcd".substring(3,1)':          'bc'
		'"abcd".slice(3,1)':              ''
		'"aßbc".startsWith("b",2)':       'true'
		'"abab".includes("ab",3)':        'false'
		'"caféxyz".endsWith("é",4)':      'true'
		'"ababa".indexOf("a",1)':         '2'
		'"ababa".lastIndexOf("a",3)':     '2'
		'"a,b,c".split(",",2).join("-")': 'a-b'
		'"a,".split(",").length':         '2'
		'"".split("").length':            '0'
		'"éé".split("").length':          '2'
		'"abc".split("",0).length':       '0'
	})!
}

fn test_std_number_coercion_and_math() ! {
	check_library({
		'Number.isNaN(NaN) && !Number.isNaN("x") && isNaN("x")': 'true'
		'Number.isSafeInteger(Number.MAX_SAFE_INTEGER + 1)':     'false'
		'Number.isInteger(Infinity) || Number.isFinite("1")':    'false'
		'Number.parseInt(" -0xf",16)':                           '-15'
		'parseInt("101z",2)':                                    '5'
		'Number.parseFloat("1.2e+2px")':                         '120'
		'parseFloat("1.2e+oops")':                               '1.2'
		'parseFloat("bad")':                                     'NaN'
		'(-37).toString(36)':                                    '-11'
		'Math.imul(4294967295,5)':                               '-5'
		'Math.clz32(1)':                                         '31'
		'Math.hypot(3,4)':                                       '5'
		'Math.sign(-Infinity)':                                  '-1'
		'1/Math.round(-0.5)':                                    '-Infinity'
		'1/Math.min(-0,0)':                                      '-Infinity'
		'1/Math.max(-0,0)':                                      'Infinity'
		'Math.round(0.49999999999999994)':                       '0'
	})!
}

fn test_std_limits_and_errors() ! {
	for expr in ['[].reduceRight(Math.max)', '[].some(0)', '[].sort(null)', '"x".repeat(-1)',
		'(2).toString(1)'] {
		report := execute(compile(expr, 'bad.ts')!, Config{})
		assert report.exit_code == 1, expr
	}
	report := execute(compile('"ab".repeat(1e300)', 'budget.js')!, Config{ max_heap_mb: 1 })
	assert report.exit_code == 5
}

fn test_std_random_matches_expo_ibex_seed_7() ! {
	program := compile('console.log(Math.random(),Math.random());', 'random.js')!
	report := execute(program, Config{ seed: 7 })
	assert report.logs == ['4.1068970446644926e-10 0.4375271243370712']
}
