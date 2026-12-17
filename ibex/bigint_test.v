module ibex

fn check_bigint_result(script string, expected string) ! {
	report := execute(compile(script, 'bigint.js')!, Config{})
	assert report.ok, script + ' ' + report.error
	assert report.result == expected, script
}

fn test_bigint_integer_arithmetic() ! {
	check_bigint_result('((2n ** 100n)+1n).toString()', '1267650600228229401496703205377')!
	check_bigint_result('BigInt("0x10000000000000000")-BigInt("0b101")', '18446744073709551611')!
	check_bigint_result('BigInt(1e23).toString()', '99999999999999991611392')!
	check_bigint_result('(-255n).toString(16)', '-ff')!
	check_bigint_result('[(-20n)/6n,(-20n)%6n,~0n,~(-1n)].join()', '-3,-2,-1,0')!
	check_bigint_result('[(-2n)|13n,(-2n)^13n,7n&(-2n),(-9n)>>1n,8n<<(-2n)].join()', '-1,-13,6,-5,2')!
	check_bigint_result('[BigInt.asIntN(4,15n),BigInt.asUintN(8,-5n),BigInt.asIntN(0,4n)].join()', '-1,251,0')!
}

fn test_bigint_equality_and_coercion() ! {
	check_bigint_result('typeof 0n==="bigint" && !0n && !!1n', 'true')!
	check_bigint_result('1n == 1 && 1n !== 1 && 2n == "2" && 1n == true && 0n != null', 'true')!
	check_bigint_result('1n < 1.1 && -1.1 < -1n && !(1n < NaN) && !(1n >= "1.3")', 'true')!
	check_bigint_result('9007199254740993n > 9007199254740992 && Number(42n)===42', 'true')!
	check_bigint_result('const x={valueOf(){return 3n}}; "a"+(x * 5n)', 'a15')!
	check_bigint_result('const x={[Symbol.toPrimitive](){return 2n}}; x ^ 5n', '7')!
}

fn test_bigint_errors_and_limits() ! {
	for script in ['1n/0n', '1n%0n', '1n+1', '1n>>>2n', '+1n', '1n**(-1n)', '1n<<4096n', '2n**4096n',
		'BigInt("0g1")', 'BigInt("1.2")', 'BigInt(1.5)', 'BigInt.asUintN(-1,3n)', 'BigInt.asUintN(10,3)',
		'(7n).toString(37)', 'BigInt("1".repeat(5000))'] {
		report := execute(compile(script, 'bad-bigint.js')!, Config{})
		assert report.exit_code == 1, script
	}
}
