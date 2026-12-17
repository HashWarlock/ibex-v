module ibex

import math

fn check_date_script(source string, expected string) ! {
	result := execute(compile(source, 'dates.js')!, Config{ now_ms: 1234 })
	assert result.ok, result.error
	assert result.result == expected, source
}

fn test_date_utc_clock_and_rendering() ! {
	check_date_script('const d=new Date(); [Date.now(),d.valueOf(),d.toISOString(),d.getTimezoneOffset()].join("|")', '1234|1234|1970-01-01T00:00:01.234Z|0')!
	check_date_script('Date(42)', 'Thu Jan 01 1970 00:00:01 GMT+0000 (Coordinated Universal Time)')!
	check_date_script('const d=new Date(-1000); [d.toUTCString(), Date.parse(d.toUTCString()), Date.parse(d.toString())].join("|")', 'Wed, 31 Dec 1969 23:59:59 GMT|-1000|-1000')!
	check_date_script('const d=new Date("2024-02-29T15:34:30.56789+05:30"); [d.getUTCFullYear(),d.getMonth(),d.getDate(),d.getDay(),d.getUTCHours(),d.getMinutes(),d.getSeconds(),d.getMilliseconds()].join()', '2024,1,29,4,10,4,30,567')!
	check_date_script('new Date("2024-12-31T24:00Z").toISOString()', '2025-01-01T00:00:00.000Z')!
	check_date_script('new Date(Date.UTC(99, 11, 32)).toISOString()', '2000-01-01T00:00:00.000Z')!
	check_date_script('JSON.stringify([new Date(0),new Date(NaN)])', '["1970-01-01T00:00:00.000Z",null]')!
}

fn test_date_setters_aliases_and_clone() ! {
	check_date_script('new Date({valueOf(){return 42}}).getTime()', '42')!
	check_date_script('const a=new Date(0); const b=structuredClone(a); a.setTime(-1); [a.getUTCDate(),a.getUTCMilliseconds(),b.getTime(),b instanceof Date].join()', '31,999,0,true')!
	check_date_script('const d=new Date(2024,1,29); d.setUTCFullYear(2023); d.setUTCHours(-1,30); d.toISOString()', '2023-02-28T23:30:00.000Z')!
	check_date_script('const d=new Date(NaN); d.setFullYear(2000,1,29); d.setSeconds(61,1001); d.toISOString()', '2000-02-29T00:01:02.001Z')!
	check_date_script('const d=new Date(42); d[Symbol.toPrimitive]("number")', '42')!
}

fn test_date_limits_and_invalid_values() ! {
	for ms in [-date_ms_limit, -62167219200000.0, -86400001.0, -1.0, 0.0, 951782400000.0,
		date_ms_limit] {
		assert date_parse(date_fields(ms).iso_text()) == ms
	}
	assert date_fields(date_ms_limit).iso_text() == '+275760-09-13T00:00:00.000Z'
	assert date_fields(-date_ms_limit).iso_text() == '-271821-04-20T00:00:00.000Z'
	for input in ['', 'not a date', '2021-13-05', '2021-02-00', '1999-01-01T25:00Z',
		'1999-01-01T24:00:01Z', '1999-01-01T22:00+30:00', '-000000-01-01', '+275760-09-13T00:00:00.001Z'] {
		assert math.is_nan(date_parse(input)), input
	}
	check_date_script('new Date(Infinity).toString()', 'Invalid Date')!
	check_date_script('Number.isNaN(Date.UTC(1e300,1e300))', 'true')!
	result := execute(compile('new Date(NaN).toISOString()', 'invalid.js')!, Config{})
	assert !result.ok && result.error.contains('RangeError')
}
