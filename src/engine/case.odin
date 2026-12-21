package engine

import "core:fmt"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:text/regex"

next_document_name :: proc(record: Record) -> string {
	used := make(map[string]bool)
	for capture in record.captures {used[capture.documentId] = true}
	for event in record.history {
		name := value_string(object(event)["documentId"])
		if name != "" {used[name] = true}
	}
	for n := 1; ; n += 1 {
		name := fmt.aprintf("Shared document %d", n)
		if !used[name] && !used[strings.concatenate({"[Letter] ",name})] && !used[strings.concatenate({"[Ward] ",name})] && !used[strings.concatenate({"[Other] ",name})] {return name}
	}
}

dictionary_fields :: proc(dictionary: Dictionary) -> []Field {
	result: []Field
	for row in dictionary.rows {
		found := -1
		for f, i in result {
			if f.field == row.field {
				found = i
				break
			}
		}
		if found >= 0 {
			result[found].name = row.field_name
		} else {
			result = add(result, Field{field = row.field, name = row.field_name, status = "unreviewed"})
		}
	}
	return result
}

new_case :: proc(dictionary: Dictionary, reference, procedure_date: string, env: ^Environment) -> (Record, string) {
	if !valid_text(reference, 120) || trim(reference) == "" {
		return {}, "Enter a case reference."
	}
	if !valid_date(procedure_date) {
		return {}, "Use a valid document date."
	}
	return Record{schema = SCHEMA, dictionaryHash = dictionary.sha256, id = fresh_id(env), reference = strings.clone(trim(reference)), procedureDate = procedure_date, created = env.stamp, fields = dictionary_fields(dictionary)}, ""
}

// Compare exact normalised passages only within the same document and
// episode. Preserve the first candidate's ID and every contributing view.
merge_candidates :: proc(previous, incoming: []Candidate, capture: Capture) -> []Candidate {
	if len(incoming) == 0 {return previous}

	Key :: struct {field, text: string}
	indices := make(map[Key]int)
	defer delete(indices)
	merged := make([dynamic]Candidate, 0, len(previous) + len(incoming))
	append(&merged, ..previous)
	for c, i in previous {
		if !candidate_source(c, capture) {continue}
		key := Key{c.field, normalize(c.snippet)}
		if key not_in indices {indices[key] = i}
	}
	for c in incoming {
		key := Key{c.field, normalize(c.snippet)}
		if i, found := indices[key]; found {
			existing := &merged[i]
			existing.captureIds = add_unique(existing.captureIds, capture.id)
			existing.flags = unique(concat(existing.flags, c.flags))
		} else {
			indices[key] = len(merged)
			append(&merged, c)
		}
	}
	return merged[:]
}

Add_Result :: struct {record: Record, duplicate: bool, captureId: string}

add_capture :: proc(current: Record, input: Capture, dictionary: Dictionary, env: ^Environment) -> (Add_Result, string) {
	if err := validate_capture(input, input.samePatient); err != "" {
		return {}, err
	}
	for c in current.captures {
		if same_source(c, input) && c.text == input.text && c.image == input.image {
			return {current, true, c.id}, ""
		}
	}
	if len(current.captures) >= (MAX_ARCHIVE_CAPTURES if current.fileBacked else MAX_CAPTURES) {
		return {}, "Capture limit reached. Download your work before continuing."
	}
	record := current
	record.fields = slice.clone(current.fields)
	capture := input
	capture.id = fresh_id(env)
	capture.created = env.stamp if input.capturedAt == "" else input.capturedAt
	capture.words = slice.clone(input.words)
	capture.metadataBytes = capture_metadata_size(capture)
	record.captures = add(record.captures, capture)
	incoming := extract_candidates(capture, dictionary, env)
	record.candidates = merge_candidates(current.candidates, incoming, capture)
	record.drafts = reopen_conflicting_drafts(record, incoming)
	reopened: []string
	for &field in record.fields {
		// Any new source can affect a model's cross-document interpretation even
		// when no dictionary term matches this field in the new view.
		if field.status != "unreviewed" && strings.contains(field.note, MODEL_NOTE) {
			field.status = "unreviewed"
			reopened = add(reopened, field.field)
		}
		for c in incoming {
			if c.field == field.field && field.status != "unreviewed" {
				field.status = "unreviewed"
				reopened = add(reopened, field.field)
				break
			}
		}
	}
	record.history = add(record.history, as_value(struct {at, action, captureId: string, reopenedFields: []string}{env.stamp, "capture_added", capture.id, reopened}))
	return {record, false, capture.id}, check_case(record)
}

// Keep the reviewer's text and links, but withdraw the selection when new
// evidence competes with it. Older saved drafts have no evidence revision.
reopen_conflicting_drafts :: proc(record: Record, incoming: []Candidate) -> []Draft {
	drafts := record.drafts
	copied := false
	for d, i in record.drafts {
		if d.status != "accepted" {continue}
		for c in incoming {
			if c.field != d.field {continue}
			if _, conflict := field_assessment(record, d.field); conflict {
				if !copied {
					drafts = slice.clone(record.drafts)
					copied = true
				}
				drafts[i].status = "unreviewed"
			}
			break
		}
	}
	return drafts
}

// Draft edits never mutate the prior case. Keep the saved order of other fields.
update_drafts :: proc(drafts: []Draft, field: string, replacement: Maybe(Decision) = nil) -> []Draft {
	result := make([dynamic]Draft, 0, len(drafts) + 1)
	for draft in drafts {
		if draft.field != field {append(&result, draft)}
	}
	if d, ok := replacement.?; ok {
		append(&result, Draft{field, d.status, d.value, d.code, d.reviewer, d.note, slice.clone(d.evidence)})
	}
	return result[:]
}

save_draft :: proc(current: Record, field: string, d: Decision) -> (Record, string) {
	if err := validate_decision(current, field, d, false); err != "" {
		return {}, err
	}
	record := current
	record.drafts = update_drafts(current.drafts, field, d)
	return record, check_case(record)
}

SOURCE_WORDING_NOTE :: "Source wording (free text; not structured coding)."
// A reason for a non-value outcome cannot describe a newly chosen value.
value_note :: proc(d: Decision) -> string {
	if d.status == "unknown" || d.status == "not_applicable" {return ""}
	return d.note
}

Source_Selection :: struct {start, end: int}

source_wording_eligible :: proc(field: string, candidate: Candidate) -> bool {
	return field != "" && candidate.id != "" && trim(candidate.snippet) != "" && candidate.field == field && !contains([]string{"2.03", "2.03b", "5.04", "7.01"}, field)
}

source_wording_allowed :: proc(field: string, candidate: Candidate) -> bool {
	return source_wording_eligible(field, candidate) && len(suggestions(field, candidate)) == 0
}

// The caller supplies positions, never replacement text. Preparing a source quote
// saves an ordinary unapproved draft; only review_field can confirm a decision.
prepare_source_wording :: proc(current: Record, field, candidate_id: string, selection: Maybe(Source_Selection) = nil, reviewer := "") -> (Record, string) {
	field_i := field_index(current, field)
	candidate_i := candidate_index(current, candidate_id)
	if field_i < 0 {return {}, "Unknown field."}
	if candidate_i < 0 || current.candidates[candidate_i].field != field {
		return {}, "Select evidence belonging to this field and case."
	}
	candidate := current.candidates[candidate_i]
	if !source_wording_allowed(field, candidate) {
		return {}, "Use the prepared value or Change to enter the required structured value and units."
	}
	if len(candidate.captureIds) == 0 {return {}, "Evidence does not belong to its source."}
	for id in candidate.captureIds {
		index := capture_index(current, id)
		if index < 0 {return {}, "Evidence does not belong to its source."}
		cap := current.captures[index]
		if !candidate_source(candidate, cap) || !strings.contains(cap.text, candidate.snippet) {
			return {}, "The source wording must match an intact passage in this case."
		}
		if err := validate_capture(cap, true); err != "" {return {}, err}
	}
	length := utf16_length(candidate.snippet)
	range := Source_Selection{0, length}
	if selected, ok := selection.?; ok {range = selected}
	if range.start < 0 || range.end <= range.start || range.end > length {
		return {}, "Select a nonempty range within this source passage."
	}
	start, start_ok := byte_offset(candidate.snippet, range.start)
	end, end_ok := byte_offset(candidate.snippet, range.end)
	if !start_ok || !end_ok {
		return {}, "Select complete characters within this source passage."
	}
	if (range.start != 0 || range.end != length) && !proposal_context_safe(candidate) {
		return {}, "This passage has qualifiers or uncertain context. Use the full passage to preserve its meaning."
	}
	value := candidate.snippet[start:end]
	if trim(value) == "" || !valid_text(value) {
		return {}, "Choose a nonempty source passage of at most 2,000 characters."
	}
	previous := as_decision(current.fields[field_i])
	for draft in current.drafts {
		if draft.field == field {previous = as_decision(draft); break}
	}
	note := value_note(previous)
	if !contains(strings.split(note, "\n"), SOURCE_WORDING_NOTE) {
		note = SOURCE_WORDING_NOTE if trim(note) == "" else strings.concatenate({note, "\n", SOURCE_WORDING_NOTE})
	}
	if !valid_text(note) {return {}, "The existing note needs room for the source-wording label before preparing this draft."}
	d := Decision{status = "accepted", value = value, code = "", reviewer = previous.reviewer if reviewer == "" else reviewer, note = note, evidence = []string{candidate.id}}
	return save_draft(current, field, d)
}

// Derive the passage from the selected screenshot, never from the typed value.
// Keep the sentence and heading around a partial selection, including negation.
selected_passage :: proc(record: Record, capture_id: string, selection: Source_Selection) -> (string, string) {
	index := capture_index(record, capture_id)
	if index < 0 {return "", "Choose a screenshot from this case."}
	text := record.captures[index].text
	start, start_ok := byte_offset(text, selection.start, true)
	end, end_ok := byte_offset(text, selection.end, true)
	if !start_ok || !end_ok || start >= end || trim(text[start:end]) == "" {
		return "", "Highlight the sentence that supports your value, then choose Link selected text."
	}
	excerpt, err := passage_context(text, start, end)
	return trim(excerpt.scope), err
}

// Both manual and model selections must fit in one retained section.
// The caller supplies nonempty UTF-8 byte bounds within text.
passage_context :: proc(text: string, first, last: int) -> (Excerpt, string) {
	chosen := trim(text[first:last])
	if chosen == "" {return {}, "Choose a nonempty passage."}
	start := first + strings.index(text[first:last], chosen)
	end := start + len(chosen)
	if !valid_text(chosen) {return {}, "Highlight a shorter passage of up to 2,000 characters."}
	// context_at searches for the next terminator starting at match.end.
	right := end
	if contains([]u8{'.', '!', '?'}, text[end-1]) {right -= 1}
	excerpt := context_at(text, {start, right}, section_headings(text))
	if excerpt.end < end || !strings.contains(excerpt.scope, chosen) {
		return {}, "Highlight a passage within one section of the screenshot."
	}
	if !valid_text(trim(excerpt.scope)) {
		return {}, "This section is too long to link with its context. Capture a smaller view including the heading and supporting sentence."
	}
	return excerpt, ""
}

Attach_Result :: struct {record: Record, candidateId: string}
attach_evidence :: proc(current: Record, field, capture_id, quote: string, env: ^Environment) -> (Attach_Result, string) {
	if field_index(current, field) < 0 {
		return {}, "Unknown field."
	}
	index := capture_index(current, capture_id)
	if index < 0 {
		return {}, "Choose a captured image."
	}
	capture := current.captures[index]
	if !valid_text(quote) || trim(quote) == "" || !strings.contains(normalize(capture.text), normalize(quote)) {
		return {}, "Copy a supporting passage from the text shown below."
	}
	for c in current.candidates {
		if c.field == field && contains(c.captureIds, capture_id) && normalize(c.snippet) == normalize(quote) {
			return {current, c.id}, ""
		}
	}
	record := current
	record.fields = slice.clone(current.fields)
	flags := context_flags(Excerpt{scope = quote, boundary = strings.has_prefix(capture.text, quote) || strings.has_suffix(capture.text, quote)}, capture)
	flags = add(flags, "Source attached manually")
	c := Candidate{id = fresh_id(env), field = field, documentId = capture.documentId, documentDate = capture.documentDate, relation = capture.relation, snippet = trim(quote), captureIds = slice.clone([]string{capture_id}), flags = flags, kind = "manual"}
	record.candidates = add(record.candidates, c)
	record.drafts = reopen_conflicting_drafts(record, record.candidates[len(current.candidates):])
	record.fields[field_index(record, field)].status = "unreviewed"
	record.history = add(record.history, as_value(struct {at, action, field, candidateId: string}{env.stamp, "source_attached", field, c.id}))
	return {record, c.id}, check_case(record)
}

// Live approval checks the active selection. Restore and export recheck the
// stored field independently of any unfinished edits to that same field.
approval_problem :: proc(record: Record, field: string, d: Decision, checked: bool, saved_model: ^Model_Review = nil) -> Decision_Problem {
	if d.status == "unreviewed" {return {"Choose a value to approve, Unknown or Not applicable.", "decision"}}
	if (d.status == "unknown" || d.status == "not_applicable") &&
	   (strings.contains(d.note, SOURCE_WORDING_NOTE) || strings.contains(d.note, MODEL_NOTE)) {
		return {"Replace the earlier value note with your reason for this choice.", "review-note"}
	}
	if problem := decision_problem(record, field, d, true); problem.message != "" {return problem}
	if d.status == "accepted" && strings.contains(d.note, MODEL_NOTE) {
		model := saved_model^ if saved_model != nil else current_model(record)
		if problem := model_decision_problem(record, field, d, model); problem.message != "" {return problem}
	}
	if d.status == "accepted" && saved_model == nil {
		if _, conflict := field_assessment(record, field); conflict {
			selected := as_decision(record.fields[field_index(record, field)])
			if draft, ok := workflow_draft(record, field); ok {selected = as_decision(draft)}
			if selected.status != "accepted" || selected.value != d.value || len(selected.evidence) != len(d.evidence) {
				return {"Check the conflicting passages and choose a value or enter a correction.", "decision"}
			}
			for id in d.evidence {
				if !contains(selected.evidence, id) {return {"Check the conflicting passages and choose the supporting evidence again.", "candidates"}}
			}
		}
	}
	return source_check_problem(record, field, d, checked)
}

stored_approval_problem :: proc(record: Record, f: Field, model: ^Model_Review) -> Decision_Problem {
	problem := approval_problem(record, f.field, as_decision(f), false, model)
	if problem.control == "source-checked" && checked_correction(record, f) {return {}}
	return problem
}

review_field :: proc(current: Record, field: string, d: Decision, env: ^Environment, source_checked := false) -> (Record, string) {
	if problem := approval_problem(current, field, d, source_checked); problem.message != "" {return {}, problem.message}
	return record_approval(current, field, d, env, source_checked)
}

@(private="package")
record_approval :: proc(current: Record, field: string, d: Decision, env: ^Environment, source_checked: bool) -> (Record, string) {
	record := current
	record.fields = slice.clone(current.fields)
	f := &record.fields[field_index(record, field)]
	before := f^
	f.status = d.status
	f.value = trim(d.value)
	f.code = trim(d.code)
	f.reviewer = trim(d.reviewer)
	f.note = trim(d.note)
	f.evidence = slice.clone(d.evidence)
	f.reviewedAt = env.stamp
	record.history = add(record.history, as_value(struct {
		at, action, field: string,
		before, after: Field,
		checkedAgainstOriginal: bool,
	}{env.stamp, "field_reviewed", field, before, f^, source_checked}))
	record.drafts = update_drafts(current.drafts, field)
	return record, check_case(record)
}

// Prepared values are literal source proposals, never inferred coding decisions.
// Check source text as well as advisory flags: imported flags are not authority.
proposal_context_safe :: proc(candidate: Candidate) -> bool {
	if candidate.relation == "historical" || !valid_text(candidate.snippet, MAX_TEXT) {
		return false
	}
	for flag in candidate.flags {
		if contains([]string{"Check negation", "Check uncertainty", "Check planned event or risk discussion", "Check historical context", "Context truncated: read full capture", "Check OCR against image"}, flag) {
			return false
		}
	}
	return !has_terms(candidate.snippet, []string{
		"no", "not", "without", "denies", "ruled out", "absent", "negative", "cannot", "unable",
		"possible", "possibly", "probable", "probably", "suspected", "query", "consider", "considered", "considering", "limited", "artefact", "uncertain", "unconfirmed", "may", "might", "could", "would", "should", "or",
		"plan", "planned", "scheduled", "will", "consent", "risk", "intended", "anticipated", "target", "estimated", "approximately", "proposed", "recommended", "awaiting",
		"history", "historical", "historic", "previous", "previously", "prior", "formerly", "infancy",
		"unknown", "unavailable", "pending", "unsure", "none", "nil", "n/a", "tbc", "missing", "undocumented", "reference", "example", "training", "sample",
		"laptop", "computer", "workstation", "browser", "software",
	})
}

labelled_device_values :: proc(field, snippet: string) -> []string {
	// A manufacturer/model keyword alone does not establish a patient implant.
	// Require explicit device context and a separately labelled line. Candidate
	// sentence slicing can stop at an abbreviation or terminal full stop, so
	// punctuation/prose and unlabelled continuations stay manual rather than
	// turning a truncated source fragment into an identifier.
	if !has_terms(snippet, []string{"device", "implant", "pacemaker", "occluder", "stent", "valve"}) {
		return nil
	}
	label := ""
	switch field {
	case "5.01": label = "manufacturer"
	case "5.02": label = "model"
	case "5.03": label = `serial\s+number`
	case: return nil
	}
	pattern := strings.concatenate({`^(?:(?:device|implant|pacemaker|occluder|stent|valve)\s+)?`, label, `\s*[:=]\s*(.+)$`})
	result: []string
	remaining := snippet
	for line in strings.split_lines_iterator(&remaining) {
		for match in regex_matches(trim(line), pattern) {
			value := trim(match.groups[1])
			if !valid_text(value, 80) || value == "" || strings.contains(value, ".") || has_terms(value, []string{
				"was", "were", "is", "are", "has", "have", "had", "removed", "removal", "replaced", "replacement", "explanted", "implanted", "inserted", "used", "reported", "recorded", "documented", "stated", "states", "unclear",
			}) {
				continue
			}
			// A wrapped value or following prose is not another independent field.
			// Only another explicit label may follow a prepared identifier line.
			following := remaining
			continuation := false
			for next_line in strings.split_lines_iterator(&following) {
				if trim(next_line) == "" {continue}
				continuation = len(regex_matches(trim(next_line), `^(?:(?:(?:device|implant|pacemaker|occluder|stent|valve)\s+)?(?:manufacturer|model|serial\s+number)\s*[:=]|NYHA(?:\s+class)?\s*[:=]?\s*(?:IV|III|II|I|[1-4])\b)`)) == 0
				break
			}
			if continuation {continue}
			identifier := true
			for r, index in value {
				if field == "5.03" && is_space(r) {
					identifier = false
					break
				}
				if !word_rune(r) && (index == 0 || !contains([]rune{' ', '&', '\'', '(', ')', '/', '+', '-'}, r)) {
					identifier = false
					break
				}
			}
			if identifier {result = add(result, value)}
		}
	}
	return unique(result)
}

suggestions :: proc(field: string, candidate: Candidate) -> []string {
	if candidate.field != field || !proposal_context_safe(candidate) {
		return nil
	}
	switch field {
	case "2.03", "2.03b":
		// Centimetres and equipment dimensions do not establish patient height.
		// Mixed body/equipment passages stay manual rather than guessing the referent.
		if field == "2.03b" && has_terms(candidate.snippet, []string{"catheter", "device", "vessel", "duct", "stent", "balloon", "coil", "valve", "conduit", "annulus", "aorta", "ventricle"}) {
			return nil
		}
		return measurement_values(field, candidate.snippet)
	case "5.01", "5.02", "5.03":
		return labelled_device_values(field, candidate.snippet)
	case "6.01":
		// Do not infer a class from symptoms or translate it into a dictionary code.
		// A whole labelled line avoids accepting ranges, suffixes and partial values.
		result: []string
		remaining := candidate.snippet
		for source_line in strings.split_lines_iterator(&remaining) {
			line := trim(source_line)
			if len(regex_matches(line, `^(?:NYHA(?:\s+class)?|New York Heart Association(?:\s+class)?)\s*[:=]?\s*(?:IV|III|II|I|[1-4])\.?$`)) == 1 {
				result = add(result, line)
			}
		}
		return unique(result)
	}
	// A number in mm does not identify a device/structure. Other dictionary
	// matches and provisional code hints still require a reviewer-entered value.
	return nil
}

measurement_values :: proc(field, snippet: string) -> []string {
	pattern := ""
	switch field {
	case "2.03":
		pattern = `\b(?:weight|weighs|weighed|body mass)\s*(?::|=|is|of)?\s*([0-9]+(?:\.[0-9]+)?)\s*(kg|kilograms?)\b`
	case "2.03b":
		pattern = `\b(?:height|body height|patient height)\s*(?::|=|is|of)?\s*([0-9]+(?:\.[0-9]+)?)\s*(cm|centimetres?|centimeters?|m|metres?|meters?)\b`
	case "5.04", "7.01":
		pattern = `\b([0-9]+(?:\.[0-9]+)?)\s*(mm|millimetres?|millimeters?)\b`
	case:
		return nil
	}
	it, err := regex.create_iterator(snippet, pattern, {.Case_Insensitive, .Unicode}, temporary_allocator = context.allocator)
	assert(err == nil, "Invalid measurement pattern")
	defer regex.destroy_iterator(it)
	// Group strings borrow the immutable snippet. The iterator reuses its
	// group array, so keep only the text and unit as the deduplication key.
	Key :: struct {number, unit: string}
	seen := make(map[Key]bool)
	defer delete(seen)
	result := make([dynamic]string, 0, 4)
	for {
		match, _, ok := regex.match(&it)
		if !ok {break}
		if size_field(field) && !size_boundary(snippet[:match.pos[0][0]]) {continue}
		unit := "mm"
		switch field {
		case "2.03": unit = "kg"
		case "2.03b": unit = "cm" if match.groups[2][0] == 'c' || match.groups[2][0] == 'C' else "m"
		}
		key := Key{match.groups[1], unit}
		if key in seen {continue}
		seen[key] = true
		n, valid := strconv.parse_f64(key.number)
		if valid && n > 0 {append(&result, fmt.aprintf("%s %s", key.number, unit))}
	}
	return result[:]
}

field_warnings :: proc(record: Record, field: string) -> []string {
	warnings, _ := field_assessment(record, field)
	return warnings
}

field_assessment :: proc(record: Record, field: string) -> ([]string, bool) {
	Source :: struct {document, date, relation: string}
	values := make(map[string]bool)
	proposals := make(map[string]bool)
	scopes := make(map[Source]bool)
	defer delete(values)
	defer delete(proposals)
	defer delete(scopes)
	negated, other := false, false
	for c in record.candidates {
		if c.field != field {
			continue
		}
		for value in measurement_values(field, c.snippet) {values[measurement_key(value)] = true}
		for value in suggestions(field, c) {proposals[proposal_key(field, value)] = true}
		scopes[Source{c.documentId, c.documentDate, c.relation}] = true
		if contains(c.flags, "Check negation") {
			negated = true
		} else {
			other = true
		}
	}
	result: []string
	if field == "5.04" && len(scopes) > 0 {
		result = add(result, "Measurements may refer to vessels or catheters. Check the device identity and enter its size in mm from the source image.")
	}
	measurements := len(values) > 1
	alternatives := len(proposals) > 1
	if measurements {
		result = add(result, "Different measurements found. Check units, structure, dates and the target procedure before choosing a value.")
	}
	if alternatives && field != "2.03" && field != "2.03b" {
		result = add(result, "Different source values found. Check every passage, document date and procedure relationship; no value has been selected as current.")
	}
	if len(scopes) > 1 {
		result = add(result, "Evidence spans documents, dates or procedure relationships. Capture order does not establish which finding applies.")
	}
	if negated && other {
		result = add(result, "Negated and other passages are present. Check each finding; a keyword match is not a positive result.")
	}
	return result, measurements || alternatives || negated && other
}

collection_event :: proc(current: Record, kind, document_id, reason: string, env: ^Environment) -> (Record, string) {
	if !contains([]string{"started", "paused", "resumed", "stopped", "gap", "document_changed"}, kind) {
		return {}, "Invalid collection event."
	}
	if !valid_text(document_id, 160) || !valid_text(reason, 500) {
		return {}, "Invalid or oversized text."
	}
	record := current
	record.history = add(record.history, as_value(struct {at, action, documentId, reason: string}{env.stamp, fmt.aprintf("collection_%s", kind), document_id, reason}))
	return record, check_case(record)
}

csv_cell :: proc(s: string) -> string {
	v := s
	t := trim(s)
	if len(t) > 0 && contains([]u8{'=', '+', '-', '@'}, t[0]) || len(s) > 0 && (s[0] == '\t' || s[0] == '\r') {
		v = fmt.aprintf("'%s", s)
	}
	escaped, _ := strings.replace_all(v, "\"", "\"\"")
	return fmt.aprintf("\"%s\"", escaped)
}

export_csv :: proc(record: Record) -> string {
	rows: []string
	headers := []string{"case_reference", "procedure_date", "field", "field_name", "status", "value", "code", "evidence_ids", "documents", "reviewer", "reviewed_at", "note", "collection_gaps", "coverage_note"}
	for &s in headers {
		s = csv_cell(s)
	}
	rows = add(rows, strings.join(headers, ","))
	stats := case_stats(record)
	model := current_model(record)
	for f in record.fields {
		pending := false
		for d in record.drafts {
			if d.field == f.field {
				pending = true
			}
		}
		status := f.status
		if pending || (status != "unreviewed" && stored_approval_problem(record, f, &model).message != "") {
			status = "unreviewed"
		}
		accepted := status == "accepted"
		documents: []string
		for id in f.evidence {
			index := candidate_index(record, id)
			if index < 0 {
				continue
			}
			c := record.candidates[index]
			documents = add(documents, fmt.aprintf("%s (%s; %s)", c.documentId, "date unknown" if c.documentDate == "" else c.documentDate, c.relation))
		}
		note := f.note
		if pending {
			note = trim(fmt.aprintf("%s Unconfirmed edit retained in saved case; confirm before export.", note))
		}
		coverage := "Visible views only; whole-record completeness is not established."
		if stats.gaps > 0 {
			coverage = "Visible views only; whole-record completeness is not established. Collection gaps were recorded; revisit the affected views."
		}
		cells := []string{record.reference, record.procedureDate, f.field, f.name, status, f.value if accepted else "", f.code if accepted else "", strings.join(f.evidence, " | "), strings.join(documents, " | "), f.reviewer, f.reviewedAt, note, fmt.aprintf("%d", stats.gaps), coverage}
		for &s in cells {
			s = csv_cell(s)
		}
		rows = add(rows, strings.join(cells, ","))
	}
	return strings.join(rows, "\r\n")
}
