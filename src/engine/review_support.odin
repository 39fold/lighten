package engine

import "core:fmt"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"

// Compare decimal measurements without rounding. Height is compared in cm.
// Input grammar and positive units are still checked by decision_problem.
measurement_key :: proc(value: string) -> string {
	parts := regex_matches(trim(value), `^([0-9]+(?:\.[0-9]+)?)\s*(kg|cm|m|mm)$`)
	if len(parts) != 1 || len(parts[0].groups) != 3 {return ""}
	g := parts[0].groups
	digits := g[1]
	unit := strings.to_lower(g[2])
	exponent := 0
	if dot := strings.index_byte(digits, '.'); dot >= 0 {
		exponent = dot+1-len(digits)
		digits = strings.concatenate({digits[:dot], digits[dot+1:]})
	}
	if unit == "m" {
		exponent += 2
		unit = "cm"
	}
	for len(digits) > 0 && digits[0] == '0' {digits = digits[1:]}
	for len(digits) > 0 && digits[len(digits)-1] == '0' {
		digits = digits[:len(digits)-1]
		exponent += 1
	}
	if digits == "" {return ""}
	return fmt.aprintf("%s@%d%s", digits, exponent, unit)
}

proposal_key :: proc(field, value: string) -> string {
	if field == "2.03" || field == "2.03b" {return measurement_key(value)}
	return value
}

size_field :: proc(field: string) -> bool {
	return field == "5.04" || field == "7.01"
}

// Inspect only the token just before the number. A word boundary alone can
// start in the middle of a decimal comma, a range or a signed measurement.
size_boundary :: proc(prefix: string) -> bool {
	end := len(prefix)
	for end > 0 {
		r, n := utf8.decode_last_rune_in_string(prefix[:end])
		if !is_space(r) {break}
		end -= n
	}
	if end == 0 {return true}
	last, _ := utf8.decode_last_rune_in_string(prefix[:end])
	if contains([]rune{':', '=', '('}, last) {return true}
	if end == len(prefix) {return false}
	start := end
	for start > 0 {
		r, n := utf8.decode_last_rune_in_string(prefix[:start])
		if !word_rune(r) {break}
		start -= n
	}
	token := prefix[start:end]
	if token == "" || strings.equal_fold(token, "to") || strings.equal_fold(token, "x") {return false}
	first, _ := utf8.decode_rune_in_string(token)
	return unicode.is_letter(first)
}

Size_Entry :: struct {name, amount: string}

// Accept a descriptive label, including identifiers like S3. A unit,
// dimension qualifier or additional standalone number is not a name.
valid_size_name :: proc(name: string) -> bool {
	meaningful := false
	for word in strings.fields(name) {
		token := strings.trim(word, "():,.;")
		if token == "" {continue}
		first, _ := utf8.decode_rune_in_string(token)
		if !unicode.is_letter(first) {return false}
		for r in token {
			if !word_rune(r) && !contains([]rune{'-', '/', '\''}, r) {return false}
		}
		lower := strings.to_lower(token)
		if contains([]string{"mm", "cm", "m", "to", "x", "by"}, lower) {return false}
		if !contains([]string{"size", "diameter", "length", "long", "width", "wide", "height", "high", "measured", "measuring", "is", "of", "the", "in"}, lower) {
			meaningful = true
		}
	}
	return meaningful
}

// Keep the existing single value in saved decisions and CSV. A line break
// separates the two unfinished inputs in drafts so neither can be mistaken
// for part of the other when the reviewer reopens an incomplete case.
size_value :: proc(entry: Size_Entry) -> string {
	name, amount := trim(entry.name), trim(entry.amount)
	if name == "" && amount == "" {return ""}
	if !valid_size_name(name) || len(regex_matches(amount, `^[0-9]+(?:\.[0-9]+)?$`)) != 1 {
		return strings.concatenate({entry.name, "\n", entry.amount})
	}
	return strings.concatenate({name, " ", amount, " mm"})
}

size_entry :: proc(value: string) -> Size_Entry {
	if i := strings.index_byte(value, '\n'); i >= 0 {return {value[:i], value[i+1:]}}
	text := strings.trim_suffix(trim(value), ".")
	matches := regex_matches(text, `\b([0-9]+(?:\.[0-9]+)?)\s*mm\b`)
	if len(matches) != 1 {return {name = value}}
	span := matches[0].pos[0]
	before, after := text[:span[0]], text[span[1]:]
	if before == "" {return {trim(after), matches[0].groups[1]}}
	if after == "" && size_boundary(before) {return {trim(before), matches[0].groups[1]}}
	return {name = value}
}

valid_size_value :: proc(value: string) -> bool {
	if strings.contains_any(value, "\r\n") {return false}
	entry := size_entry(value)
	return valid_size_name(entry.name) && measurement_key(strings.concatenate({entry.amount, " mm"})) != ""
}

size_check_required :: proc(field: string, d: Decision) -> bool {
	return size_field(field) && d.status == "accepted" && trim(d.value) != "" && len(d.evidence) > 0
}

// A linked passage establishes provenance only. Check each selected source,
// never a convenient match elsewhere in the case. Free text remains human judged.
source_discrepancy :: proc(record: Record, field: string, d: Decision) -> (string, string) {
	if d.status != "accepted" || trim(d.value) == "" || len(d.evidence) == 0 {return "", ""}
	body := field == "2.03" || field == "2.03b"
	size := size_field(field)
	if !body && !size && !contains([]string{"5.01", "5.02", "5.03", "6.01"}, field) {return "", ""}
	key := measurement_key(d.value) if body else ""
	variant := trim(d.value)
	for id in d.evidence {
		i := candidate_index(record, id)
		if i < 0 {continue} // ownership is a separate, non-overridable gate
		c := record.candidates[i]
		if size {
			// Only literal, complete wording can skip a written explanation.
			// The reviewer must still verify the referent against the image.
			source := strings.trim_suffix(normalize(c.snippet), ".")
			if valid_size_value(variant) && source == strings.trim_suffix(normalize(variant), ".") && proposal_context_safe(c) {continue}
			return fmt.aprintf("Check the named device or structure and its size in %s. Explain which measurement supports your entry.", c.documentId), c.id
		}
		values := suggestions(field, c)
		if len(values) == 1 {
			if body && key != "" && measurement_key(values[0]) == key {continue}
			if !body && values[0] == variant {continue}
			return fmt.aprintf("You entered “%s”. The linked passage in %s shows “%s”. Check the value and its context.", variant, c.documentId, values[0]), c.id
		}
		return fmt.aprintf("Lighten cannot verify “%s” against a single unambiguous value in %s. Check the original image.", variant, c.documentId), c.id
	}
	return "", ""
}

source_check_problem :: proc(record: Record, field: string, d: Decision, checked: bool) -> Decision_Problem {
	if mismatch, _ := source_discrepancy(record, field, d); mismatch == "" {
		if size_check_required(field, d) && !checked {
			return {"Verify the device or structure and its size against the original image.", "source-checked"}
		}
		return {}
	}
	// Generated text is provenance, never the reviewer's explanation.
	reason := d.note
	if i := strings.index(reason, MODEL_NOTE); i >= 0 {reason = reason[:i]}
	reason, _ = strings.replace_all(reason, SOURCE_WORDING_NOTE, "")
	if trim(reason) == "" {
		return {"Explain the correction above any generated note, or choose another passage.", "review-note"}
	}
	if !checked {return {"Check the original image and confirm the correction before approving.", "source-checked"}}
	return {}
}

// An earlier approval may predate discrepancy checks. Only the last recorded
// review of this exact decision can document a correction. History is not a
// signature or a way of authenticating imported files.
checked_correction :: proc(record: Record, field: Field) -> bool {
	for i := len(record.history)-1; i >= 0; i -= 1 {
		entry := object(record.history[i])
		if value_string(entry["action"]) != "field_reviewed" || value_string(entry["field"]) != field.field {continue}
		checked, ok := entry["checkedAgainstOriginal"].(bool)
		return ok && checked && value_string(entry["at"]) == field.reviewedAt &&
		       encode(entry["after"]) == encode(as_value(field))
	}
	return false
}

// Search on explicit request only. Send just the first literal match per view,
// in the UTF-16 coordinates exposed by a browser textarea. No automatic linking.
Source_Hit :: struct {captureId: string, start, end: int}

find_sources :: proc(record: Record, value: string) -> []Source_Hit {
	query := trim(value)
	if query == "" || !valid_text(query) {return nil}
	hits: [dynamic]Source_Hit
	for cap in record.captures {
		text := cap.text
		for offset := 0; offset < len(text); {
			index := strings.index(text[offset:], query)
			if index < 0 {break}
			first := offset + index
			last := first + len(query)
			offset = last
			// Avoid misleading partial matches, e.g. 4 kg in 64 kg or 6.4 kg.
			if first > 0 {
				r, _ := utf8.decode_last_rune_in_string(text[:first])
				if word_rune(r) || (r == '.' || r == ',') && first > 1 && text[first-2] >= '0' && text[first-2] <= '9' {continue}
			}
			if last < len(text) {
				r, _ := utf8.decode_rune_in_string(text[last:])
				if word_rune(r) || (r == '.' || r == ',') && last+1 < len(text) && text[last+1] >= '0' && text[last+1] <= '9' {continue}
			}
			start := utf16_length(text[:first], textarea = true)
			append(&hits, Source_Hit{cap.id, start, start + utf16_length(query, textarea = true)})
			break
		}
	}
	return hits[:]
}
