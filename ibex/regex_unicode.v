module ibex

import encoding.utf8

// Extended_Pictographic ranges from V 0.5.3's vlib/builtin/grapheme.v
// (Unicode 13 emoji-data.txt, MIT notice in THIRD-PARTY.txt), merging
// consecutive inclusive ranges. V's standalone table lookup is private.
const pictographic_ranges = [0xa9, 0xa9, 0xae, 0xae, 0x203c, 0x203c, 0x2049, 0x2049, 0x2122, 0x2122,
	0x2139, 0x2139, 0x2194, 0x2199, 0x21a9, 0x21aa, 0x231a, 0x231b, 0x2328, 0x2328, 0x2388, 0x2388,
	0x23cf, 0x23cf, 0x23e9, 0x23f3, 0x23f8, 0x23fa, 0x24c2, 0x24c2, 0x25aa, 0x25ab, 0x25b6, 0x25b6,
	0x25c0, 0x25c0, 0x25fb, 0x25fe, 0x2600, 0x2605, 0x2607, 0x2612, 0x2614, 0x2685, 0x2690, 0x2705,
	0x2708, 0x2712, 0x2714, 0x2714, 0x2716, 0x2716, 0x271d, 0x271d, 0x2721, 0x2721, 0x2728, 0x2728,
	0x2733, 0x2734, 0x2744, 0x2744, 0x2747, 0x2747, 0x274c, 0x274c, 0x274e, 0x274e, 0x2753, 0x2755,
	0x2757, 0x2757, 0x2763, 0x2767, 0x2795, 0x2797, 0x27a1, 0x27a1, 0x27b0, 0x27b0, 0x27bf, 0x27bf,
	0x2934, 0x2935, 0x2b05, 0x2b07, 0x2b1b, 0x2b1c, 0x2b50, 0x2b50, 0x2b55, 0x2b55, 0x3030, 0x3030,
	0x303d, 0x303d, 0x3297, 0x3297, 0x3299, 0x3299, 0x1f000, 0x1f0ff, 0x1f10d, 0x1f10f, 0x1f12f,
	0x1f12f, 0x1f16c, 0x1f171, 0x1f17e, 0x1f17f, 0x1f18e, 0x1f18e, 0x1f191, 0x1f19a, 0x1f1ad, 0x1f1e5,
	0x1f201, 0x1f20f, 0x1f21a, 0x1f21a, 0x1f22f, 0x1f22f, 0x1f232, 0x1f23a, 0x1f23c, 0x1f23f, 0x1f249,
	0x1f3fa, 0x1f400, 0x1f53d, 0x1f546, 0x1f64f, 0x1f680, 0x1f6ff, 0x1f774, 0x1f77f, 0x1f7d5, 0x1f7ff,
	0x1f80c, 0x1f80f, 0x1f848, 0x1f84f, 0x1f85a, 0x1f85f, 0x1f888, 0x1f88f, 0x1f8ae, 0x1f8ff, 0x1f90c,
	0x1f93a, 0x1f93c, 0x1f945, 0x1f947, 0x1faff, 0x1fc00, 0x1fffd]

fn rx_in_ranges(c rune, ranges []int) bool {
	mut lo, mut hi := 0, ranges.len / 2
	for lo < hi {
		mid := (lo + hi) / 2
		if c < ranges[2 * mid] {
			hi = mid
		} else if c > ranges[2 * mid + 1] {
			lo = mid + 1
		} else {
			return true
		}
	}
	return false
}

enum RxProperty {
	mark
	nonspacing
	spacing
	enclosing
	any
	ascii
	letter
	number
	punctuation
	space
	pictographic
	regional_indicator
	emoji_modifier
}

fn (mut p RxParser) unicode_property() !RxProperty {
	if !p.take(`{`) { return rx_error() }
	start := p.pos
	for p.pos < p.chars.len && p.peek() != `}` { p.pos++ }
	if !p.take(`}`) { return rx_error() }
	name := p.chars[start..p.pos - 1].string()
	return match name {
		'Any' { RxProperty.any }
		'ASCII' { RxProperty.ascii }
		'White_Space', 'WSpace' { RxProperty.space }
		'Extended_Pictographic', 'ExtPict' { RxProperty.pictographic }
		'Regional_Indicator', 'RI' { RxProperty.regional_indicator }
		'Emoji_Modifier', 'EMod' { RxProperty.emoji_modifier }
		else {
			category := if name.starts_with('General_Category=') || name.starts_with('gc=') {
				name.all_after('=')
			} else {
				name
			}
			match category {
				'L', 'Letter' { RxProperty.letter }
				'N', 'Number' { RxProperty.number }
				'P', 'Punctuation' { RxProperty.punctuation }
				'M', 'Mark', 'Combining_Mark' { RxProperty.mark }
				'Mn', 'Nonspacing_Mark' { RxProperty.nonspacing }
				'Mc', 'Spacing_Mark' { RxProperty.spacing }
				'Me', 'Enclosing_Mark' { RxProperty.enclosing }
				else { return error('SyntaxError: unsupported Unicode property') }
			}
		}
	}
}

fn (prop RxProperty) accepts(c rune) bool {
	return match prop {
		.any { true }
		.nonspacing { rx_in_ranges(c, rx_mn_ranges) }
		.spacing { rx_in_ranges(c, rx_mc_ranges) }
		.enclosing { rx_in_ranges(c, rx_me_ranges) }
		.mark {
			rx_in_ranges(c, rx_mn_ranges) || rx_in_ranges(c, rx_mc_ranges) || rx_in_ranges(c, rx_me_ranges)
		}
		.ascii { c < 128 }
		.letter { utf8.is_letter(c) }
		.number { utf8.is_number(c) }
		.punctuation { utf8.is_rune_punct(c) }
		.space { utf8.is_space(c) }
		.pictographic { rx_in_ranges(c, pictographic_ranges) }
		.regional_indicator { c >= 0x1f1e6 && c <= 0x1f1ff }
		.emoji_modifier { c >= 0x1f3fb && c <= 0x1f3ff }
	}
}
