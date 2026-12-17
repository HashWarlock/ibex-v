module ibex

import math

struct DateParser {
	s string
mut:
	pos int
}

fn (mut p DateParser) take(ch u8) bool {
	if p.pos >= p.s.len || p.s[p.pos] != ch { return false }
	p.pos++
	return true
}

fn (mut p DateParser) digits(width int) ?int {
	if p.pos + width > p.s.len { return none }
	mut result := 0
	for _ in 0 .. width {
		c := p.s[p.pos]
		if !c.is_digit() { return none }
		result = result * 10 + int(c) - 48
		p.pos++
	}
	return result
}

// In addition to ISO, parse the two UTC formats emitted by this runtime.
fn date_parse(raw string) f64 {
	if raw.len > 1024 { return math.nan() }
	mut s := raw.trim_space()
	if s.len >= 4 && s[..3] in date_weekdays {
		fields := s.split(' ')
		utc := s[3] == `,`
		if fields.len < 4 || fields[3].len == 0 { return math.nan() }
		month := date_months.index(fields[if utc { 2 } else { 1 }])
		if month < 0 { return math.nan() }
		date := fields[if utc { 1 } else { 2 }]
		mut year := fields[3]
		if year.starts_with('-') {
			year = '-' + date_padded(year[1..].int(), 6)
		} else if year.len > 4 {
			year = '+' + date_padded(year.int(), 6)
		}
		s = year + '-' + date_padded(month + 1, 2) + '-' + date
		if fields.len > 4 {
			if fields.len < 6 || !fields[5].starts_with('GMT') { return math.nan() }
			s += 'T' + fields[4] + fields[5][3..]
		}
	}
	mut p := DateParser{ s: s }
	return p.iso() or { math.nan() }
}

fn (mut p DateParser) iso() ?f64 {
	negative := p.take(`-`)
	extended := negative || p.take(`+`)
	mut year := p.digits(if extended { 6 } else { 4 })?
	if negative {
		if year == 0 { return none }
		year = -year
	}
	mut month, mut day := 1, 1
	if p.take(`-`) {
		month = p.digits(2)?
		if p.take(`-`) { day = p.digits(2)? }
	}
	if month < 1 || month > 12 || day < 1 || day > 31 { return none }
	mut hour, mut minute, mut second, mut ms := 0, 0, 0, 0
	mut zone := 0
	if p.take(`T`) || p.take(`t`) || p.take(` `) {
		hour = p.digits(2)?
		if !p.take(`:`) { return none }
		minute = p.digits(2)?
		if p.take(`:`) {
			second = p.digits(2)?
			if p.take(`.`) {
				start := p.pos
				mut scale := 100
				for p.pos < p.s.len && p.s[p.pos].is_digit() {
					ms += (int(p.s[p.pos]) - 48) * scale
					scale /= 10
					p.pos++
				}
				if start == p.pos { return none }
			}
		}
		if hour > 24 || minute > 59 || second > 59 || (hour == 24 && minute + second + ms != 0) {
			return none
		}
		minus := p.take(`-`)
		if minus || p.take(`+`) {
			h := p.digits(2)?
			p.take(`:`)
			m := p.digits(2)?
			if h > 23 || m > 59 { return none }
			zone = (60 * h + m) * if minus { -1 } else { 1 }
			if p.pos != p.s.len { return none }
		}
	}
	if !p.take(`Z`) { p.take(`z`) }
	if p.pos != p.s.len { return none }
	return date_make([f64(year), month - 1, day, hour, minute - zone, second, ms], false)
}
