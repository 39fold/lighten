package engine

import "core:strings"
import "core:unicode"
import "core:unicode/utf8"
import "core:text/regex"
import "core:slice"

is_space :: proc(r: rune) -> bool {
	// Match ECMAScript whitespace at the existing lighten/2 boundary.
	return r != '\u0085' && (unicode.is_space(r) || r == '\ufeff')
}

word_rune :: proc(r: rune) -> bool {
	return unicode.is_letter(r) || unicode.is_number(r) || r == '_'
}

trim :: proc(s: string) -> string {
	a, b := 0, len(s)
	for a < b {
		r, n := utf8.decode_rune_in_string(s[a:b])
		if !is_space(r) {break}
		a += n
	}
	for a < b {
		r, n := utf8.decode_last_rune_in_string(s[a:b])
		if !is_space(r) {break}
		b -= n
	}
	return s[a:b]
}

utf16_length :: proc(s: string, textarea := false) -> int {
	n := 0
	for r, i in s {
		if textarea && r == '\r' && i+1 < len(s) && s[i+1] == '\n' {continue}
		n += 2 if r > 0xffff else 1
	}
	return n
}
// Stored lighten/2 word offsets are UTF-16 code units, matching browser strings.
// All internal matching uses UTF-8 byte offsets. Reject offsets inside a surrogate pair.
byte_offset :: proc(s: string, units: int, textarea := false) -> (int, bool) {
	n := 0
	for r, i in s {
		if n == units {
			return i, true
		}
		// A browser textarea exposes CRLF as one LF. Retain the original bytes.
		if textarea && r == '\r' && i+1 < len(s) && s[i+1] == '\n' {continue}
		n += 2 if r > 0xffff else 1
		if n > units {
			return 0, false
		}
	}
	return len(s), n == units
}

normalize :: proc(s: string) -> string {
	b: strings.Builder
	pending := false
	for r in s {
		if is_space(r) {
			pending = len(b.buf) > 0
			continue
		}
		if pending {
			strings.write_byte(&b, ' ')
			pending = false
		}
		strings.write_rune(&b, r)
	}
	return strings.to_string(b)
}

Span :: struct {start, end: int}
Normalized :: struct {text: string, offsets: []int}
normalized_offsets :: proc(s: string) -> Normalized {
	b: strings.Builder
	offsets: [dynamic]int
	for r, i in s {
		if is_space(r) {
			if len(b.buf) == 0 || strings.to_string(b)[len(b.buf)-1] == ' ' {
				continue
			}
			strings.write_byte(&b, ' ')
			append(&offsets, i)
		} else {
			before := len(b.buf)
			strings.write_rune(&b, r)
			for j in 0..<len(b.buf)-before {
				append(&offsets, i+j)
			}
		}
	}
	return {strings.to_string(b), offsets[:]}
}

literal_spans :: proc(content, term: string, boundary: bool, ignore_case := true, first_only := false) -> []Span {
	result: [dynamic]Span
	if len(term) == 0 {
		return nil
	}
	for _, start in content {
		a, b := start, 0
		for a < len(content) && b < len(term) {
			x, nx := utf8.decode_rune_in_string(content[a:])
			y, ny := utf8.decode_rune_in_string(term[b:])
			if is_space(y) {
				if !is_space(x) {
					break
				}
				for a < len(content) {
					r, n := utf8.decode_rune_in_string(content[a:])
					if !is_space(r) {
						break
					}
					a += n
				}
				for b < len(term) {
					r, n := utf8.decode_rune_in_string(term[b:])
					if !is_space(r) {
						break
					}
					b += n
				}
				continue
			}
			if ignore_case {
				x, y = unicode.to_lower(x), unicode.to_lower(y)
			}
			if x != y {
				break
			}
			a += nx
			b += ny
		}
		if b != len(term) {
			continue
		}
		if boundary {
			if start > 0 {
				r, _ := utf8.decode_last_rune_in_string(content[:start])
				if word_rune(r) {
					continue
				}
			}
			if a < len(content) {
				r, _ := utf8.decode_rune_in_string(content[a:])
				if word_rune(r) {
					continue
				}
			}
		}
		append(&result, Span{start, a})
		if first_only {break}
	}
	return result[:]
}

has_terms :: proc(s: string, terms: []string) -> bool {
	for term in terms {
		if len(literal_spans(s, term, true)) > 0 {
			return true
		}
	}
	return false
}

regex_matches :: proc(s, pattern: string) -> []regex.Capture {
	it, err := regex.create_iterator(s, pattern, {.Case_Insensitive, .Unicode}, temporary_allocator = context.allocator)
	assert(err == nil, "Invalid internal regular expression")
	defer regex.destroy_iterator(it)
	result: [dynamic]regex.Capture
	for {
		match, _, ok := regex.match(&it)
		if !ok {
			break
		}
		// Iterator capture buffers are reused.
		append(&result, regex.Capture{slice.clone(match.pos), slice.clone(match.groups)})
	}
	return result[:]
}

Heading :: struct {start: int, text: string}
SECTION_NAMES :: []string{"past medical history", "past surgical history", "medical history", "surgical history", "history", "planned procedures", "planned interventions", "plan", "assessment", "impression", "findings", "procedure", "procedure performed", "operation performed", "operative findings", "complications", "investigations", "examination", "indication", "diagnoses", "diagnosis", "treatment", "results"}
section_headings :: proc(content: string) -> []Heading {
	result: [dynamic]Heading
	start := 0
	remaining := content
	for line in strings.split_lines_iterator(&remaining) {
		colon := strings.index_byte(line, ':')
		label := trim(line if colon < 0 else line[:colon])
		standalone := colon > 0 && trim(line[colon+1:]) == ""
		if label != "" && utf16_length(label) <= 120 && (standalone || contains(SECTION_NAMES, strings.to_lower(normalize(label)))) {
			append(&result, Heading{start, trim(line if colon < 0 else line[:colon+1])})
		}
		// split_lines_iterator strips line endings. Locate the next actual line.
		start += len(line)
		for start < len(content) && (content[start] == '\r' || content[start] == '\n') {
			start += 1
		}
	}
	return result[:]
}

Excerpt :: struct {snippet, scope, heading: string, start, end: int, clipped, boundary: bool}
context_at :: proc(content: string, match: Span, headings: []Heading) -> Excerpt {
	sentence_start := 0
	for i in 0..<match.start {
		if contains([]u8{'.', '!', '?'}, content[i]) && i+1 < len(content) && contains([]u8{' ', '\t', '\r', '\n'}, content[i+1]) {
			j := i+1
			for j < match.start && contains([]u8{' ', '\t', '\r', '\n'}, content[j]) {
				j += 1
			}
			sentence_start = j
		}
	}
	right := len(content)
	for i in match.end..<len(content) {
		if contains([]u8{'.', '!', '?'}, content[i]) && (i+1 == len(content) || contains([]u8{' ', '\t', '\r', '\n'}, content[i+1])) {
			right = i+1
			break
		}
	}
	left := sentence_start
	heading := ""
	for item in headings {
		if item.start > match.start {
			right = min(right, item.start)
			break
		}
		left, heading = item.start, item.text
	}
	a, b := left, right
	clipped := utf16_length(content[left:right]) > 900
	if clipped {
		a = max(left, match.start-350)
		b = min(right, match.end+350)
		for a > left && content[a]&0xc0 == 0x80 {
			a -= 1
		}
		for b < right && content[b]&0xc0 == 0x80 {
			b += 1
		}
	}
	return {trim(content[a:b]), content[left:right], heading, a, b, clipped, trim(content[:sentence_start]) == "" || trim(content[right:]) == ""}
}

context_flags :: proc(excerpt: Excerpt, capture: Capture) -> []string {
	flags := slice.clone([]string{"Dictionary mappings require review"})
	rules := []struct {terms: []string, flag: string}{
		{[]string{"no", "not", "without", "denies", "ruled out", "absent", "negative"}, "Check negation"},
		{[]string{"possible", "probable", "suspected", "query", "consider", "limited", "artefact"}, "Check uncertainty"},
		{[]string{"plan", "planned", "scheduled", "will", "consent", "risk discussion"}, "Check planned event or risk discussion"},
		{[]string{"history", "historic", "previous", "prior", "infancy"}, "Check historical context"},
	}
	for rule in rules {
		if has_terms(excerpt.scope, rule.terms) {
			flags = add(flags, rule.flag)
		}
	}
	if capture.relation == "unknown" {
		flags = add(flags, "Episode relationship unspecified")
	}
	if capture.documentDate == "" {
		flags = add(flags, "Document date unspecified")
	}
	if confidence, ok := capture.confidence.?; ok && confidence < 85 {
		flags = add(flags, "Check OCR against image")
	}
	if excerpt.clipped {
		flags = add(flags, "Context truncated: read full capture")
		if excerpt.heading != "" {
			flags = add(flags, strings.concatenate({"Section heading: ", excerpt.heading}))
		}
	}
	if excerpt.boundary {
		flags = add(flags, "Capture boundary: check adjacent views for missing qualifiers")
	}
	return flags
}

extract_candidates :: proc(capture: Capture, dictionary: Dictionary, env: ^Environment) -> []Candidate {
	result: [dynamic]Candidate
	Group_Key :: struct {field: string, start, end: int}
	groups := make(map[Group_Key]int)
	headings := section_headings(capture.text)
	for row in dictionary.rows {
		term := trim(row.search_term)
		if term == "" {
			continue
		}
		for match in literal_spans(capture.text, term, row.match_type == "word_boundary" || utf16_length(term) <= 4) {
			excerpt := context_at(capture.text, match, headings)
			key := Group_Key{row.field, excerpt.start, excerpt.end}
			index, exists := groups[key]
			if !exists {
				index = len(result)
				groups[key] = index
				append(&result, Candidate{id = fresh_id(env), field = row.field, captureIds = slice.clone([]string{capture.id}), documentId = capture.documentId, documentDate = capture.documentDate, relation = capture.relation, snippet = excerpt.snippet, flags = context_flags(excerpt, capture)})
			}
			c := &result[index]
			c.matches = add_unique(c.matches, capture.text[match.start:match.end])
			if row.value_hint != "" {
				c.hints = add_unique(c.hints, row.value_hint)
			}
			if row.notes != "" {
				c.notes = add_unique(c.notes, row.notes)
			}
		}
	}
	for &c in result {
		if len(c.hints) > 1 {
			c.flags = add(c.flags, "Multiple dictionary hints: resolve explicitly")
		}
	}
	return result[:]
}
