module ibex

import strings

// WTF-8 reserves otherwise invalid UTF-8 triples for isolated UTF-16 code
// units. Paired surrogates always use the ordinary four-byte scalar encoding.
fn wtf8_surrogate_at(s string, pos int) int {
	if pos < 0 || pos > s.len - 3 || s[pos] != 0xed || s[pos + 1] < 0xa0 || s[pos + 1] > 0xbf || s[pos + 2] & 0xc0 != 0x80 {
		return -1
	}
	return 0xd000 | ((int(s[pos + 1]) & 63) << 6) | (int(s[pos + 2]) & 63)
}

fn wtf8_scalar(code int) string {
	if code >= 0xd800 && code <= 0xdfff {
		return [u8(0xed), u8(0x80 | ((code >> 6) & 0x3f)), u8(0x80 | (code & 0x3f))].bytestr()
	}
	if code < 0 || code > 0x10ffff { return '�' }
	return rune(code).str()
}

fn well_formed_string(s string) string {
	mut out := strings.new_builder(s.len)
	mut start := 0
	for i := 0; i < s.len; i++ {
		if wtf8_surrogate_at(s, i) < 0 { continue }
		out.write_string(s[start..i])
		out.write_string('�')
		i += 2
		start = i + 1
	}
	out.write_string(s[start..])
	return out.str()
}

fn wtf8_join(a string, b string) string {
	lead := wtf8_surrogate_at(a, a.len - 3)
	if lead < 0xd800 || lead > 0xdbff { return a + b }
	trail := wtf8_surrogate_at(b, 0)
	if trail < 0xdc00 || trail > 0xdfff { return a + b }
	code := 0x10000 + ((lead - 0xd800) << 10) + (trail - 0xdc00)
	return a[..a.len - 3] + wtf8_scalar(code) + b[3..]
}

// Reports cross a UTF-8 boundary. Leave the original JS code units in the
// typed Value, replacing each isolated surrogate once in human-readable text.
fn report_text(value Value) string {
	s := value.str()
	if s.index_u8(0xed) < 0 { return s }
	return well_formed_string(s)
}
