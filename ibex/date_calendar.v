module ibex

import math

const date_ms_limit = 8640000000000000.0
const date_days = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
const date_months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov',
	'Dec']
const date_weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']

// The guest time zone is UTC. All arithmetic uses the proleptic Gregorian
// calendar, even before year 1. No platform clock or local timezone is read.
fn date_clip(ms f64) f64 {
	if math.is_nan(ms) || math.abs(ms) > date_ms_limit { return math.nan() }
	return if math.abs(ms) < 1 { 0.0 } else { math.trunc(ms) }
}

fn date_year_start(year int) int {
	// Number of days preceding January 1, relative to 1970-01-01.
	y := year - 1
	return y * 365 + int(math.floor(f64(y) / 4)) - int(math.floor(f64(y) / 100)) + int(math.floor(f64(y) / 400)) - 719162
}

fn date_month_length(year int, month int) int {
	if month == 1 && year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) { return 29 }
	return date_days[month]
}

fn date_make(values []f64, short_year bool) f64 {
	if values.len == 0 { return math.nan() }
	mut parts := [7]f64{}
	parts[2] = 1
	for i, v in values {
		if i >= 7 { break }
		if math.is_nan(v) || math.is_inf(v, 0) { return math.nan() }
		parts[i] = math.trunc(v)
	}
	if short_year && parts[0] >= 0 && parts[0] <= 99 { parts[0] += 1900 }
	delta := math.floor(parts[1] / 12)
	y := parts[0] + delta
	m := parts[1] - delta * 12
	if math.abs(y) > 1_000_000 || m < 0 || m >= 12 || math.is_nan(m) { return math.nan() }
	year, month := int(y), int(m)
	mut days := date_year_start(year)
	for i in 0 .. month { days += date_month_length(year, i) }
	clock := ((parts[3] * 60 + parts[4]) * 60 + parts[5]) * 1000 + parts[6]
	return date_clip((days + parts[2] - 1) * 86400000 + clock)
}

struct DateFields {
	year    int
	month   int
	day     int
	weekday int
	hour    int
	minute  int
	second  int
	ms      int
}

// Caller guarantees a clipped finite date. Estimate the year using the
// 400-year Gregorian cycle, then check its boundary around leap years.
fn date_fields(ms f64) DateFields {
	day := int(math.floor(ms / 86400000.0))
	clock := int(ms - f64(day) * 86400000.0)
	mut year := 1970 + int(math.floor(f64(day) * 400 / 146097))
	if date_year_start(year) > day { year-- }
	if date_year_start(year + 1) <= day { year++ }
	mut rest := day - date_year_start(year)
	mut month := 0
	for month < 11 && rest >= date_month_length(year, month) {
		rest -= date_month_length(year, month)
		month++
	}
	return DateFields{
		year:    year
		month:   month
		day:     rest + 1
		weekday: ((day + 4) % 7 + 7) % 7
		hour:    clock / 3600000
		minute:  (clock / 60000) % 60
		second:  (clock / 1000) % 60
		ms:      clock % 1000
	}
}

fn date_padded(value int, width int) string {
	s := value.str()
	return '0'.repeat(math.max(0, width - s.len)) + s
}

fn (fields DateFields) year_text(iso bool) string {
	year := fields.year
	if iso && (year < 0 || year > 9999) {
		return (if year < 0 { '-' } else { '+' }) + date_padded(math.abs(year), 6)
	}
	return (if year < 0 { '-' } else { '' }) + date_padded(math.abs(year), 4)
}

fn (fields DateFields) clock_text() string {
	return date_padded(fields.hour, 2) + ':' + date_padded(fields.minute, 2) + ':' + date_padded(fields.second, 2)
}

fn (fields DateFields) iso_text() string {
	return fields.year_text(true) + '-' + date_padded(fields.month + 1, 2) + '-' + date_padded(fields.day, 2) + 'T' + fields.clock_text() + '.' + date_padded(fields.ms, 3) + 'Z'
}

fn (fields DateFields) format_date(method string) string {
	day := date_weekdays[fields.weekday]
	month := date_months[fields.month]
	year := fields.year_text(false)
	date := date_padded(fields.day, 2)
	clock := fields.clock_text()
	if method in ['toUTCString', 'toGMTString'] {
		return day + ', ' + date + ' ' + month + ' ' + year + ' ' + clock + ' GMT'
	}
	local_day := day + ' ' + month + ' ' + date + ' ' + year
	local_time := clock + ' GMT+0000 (Coordinated Universal Time)'
	if method == 'toDateString' { return local_day }
	if method == 'toTimeString' { return local_time }
	if method.starts_with('toLocale') {
		short_day := (fields.month + 1).str() + '/' + fields.day.str() + '/' + fields.year.str()
		short_time := ((fields.hour + 11) % 12 + 1).str() + clock[2..] + if fields.hour < 12 {
			' AM'
		} else {
			' PM'
		}
		if method == 'toLocaleDateString' { return short_day }
		if method == 'toLocaleTimeString' { return short_time }
		return short_day + ', ' + short_time
	}
	return local_day + ' ' + local_time
}
