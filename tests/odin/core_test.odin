package lighten_tests

import E "../../src/engine"
import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:testing"

IMAGE :: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aV9kAAAAASUVORK5CYII="
CLINICAL :: "Operation note. Clinical history: repaired tetralogy of Fallot. Weight: 64.2 kg. No coronary compression."
MEMO :: "Quarterly project update. The team discussed delivery dates and assigned work for the next month. Please bring the budget notes and meeting agenda to the next session."
DERMATOLOGY :: "Dermatology clinic letter. Clinical history: persistent eczema. Examination: erythematous rash. Treatment: topical hydrocortisone."

dictionary :: proc() -> E.Dictionary {
	data, err := os.read_entire_file("src/data/dictionary.json", context.allocator)
	assert(err == nil)
	rows: []E.Dictionary_Row
	assert(json.unmarshal(data, &rows, .JSON) == nil)
	return {"fixture-dictionary", rows}
}

environment :: proc() -> E.Environment {
	return {stamp = "2025-04-29T12:00:00.000Z", seed = "synthetic-test"}
}

fresh :: proc(env: ^E.Environment) -> E.Record {
	r, err := E.new_case(dictionary(), "SYN-TEST", "2025-04-29", env)
	assert(err == "")
	return r
}

capture :: proc(text := "Weight: 64.2 kg. Height: 172 cm. No coronary compression.") -> E.Capture {
	return {documentId = "Fictional operation", documentDate = "2025-04-29", relation = "procedure", samePatient = true, text = text, image = IMAGE, confidence = f64(95), width = 100, height = 100}
}

add :: proc(r: E.Record, env: ^E.Environment, input: E.Capture = {}) -> E.Record {
	c := input
	if c.documentId == "" {
		c = capture()
	}
	result, err := E.add_capture(r, c, dictionary(), env)
	assert(err == "", err)
	return result.record
}

candidate :: proc(r: E.Record, field := "2.03") -> E.Candidate {
	for c in r.candidates {
		if c.field == field {
			return c
		}
	}
	panic("Missing candidate")
}

decision :: proc(id: string) -> E.Decision {
	return {status = "accepted", value = "64.2 kg", code = "010101", reviewer = "SR", note = "Checked fictional source", evidence = slice.clone([]string{id})}
}

review :: proc(r: E.Record, env: ^E.Environment) -> E.Record {
	out, err := E.review_field(r, "2.03", decision(candidate(r).id), env)
	assert(err == "", err)
	return out
}

findings :: proc(text, field: string, env: ^E.Environment) -> []E.Candidate {
	r := E.extract_candidates(capture(text), dictionary(), env)
	out: []E.Candidate
	for c in r {
		if c.field == field {
			out = E.add(out, c)
		}
	}
	return out
}

assessment :: proc(text: string, env: ^E.Environment, confidence: f64 = 95) -> string {
	c := capture(text)
	c.confidence = confidence
	r := add(fresh(env), env, c)
	out, err := E.assess_capture(r, r.captures[0].id)
	assert(err == "")
	return out.status
}

@(test) fields_and_dates :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := fresh(&env)
	testing.expect_value(t, len(r.fields), 32)
	for f in r.fields {
		testing.expect_value(t, f.status, "unreviewed")
		testing.expect_value(t, f.value, "")
	}
	for date in ([]string{"2025-02-29", "2025-04-31", "2025-13-01", "25-01-01", "2025-01-00"}) {
		testing.expect(t, !E.valid_date(date))
	}
	testing.expect(t, E.valid_date("2024-02-29"))
	testing.expect(t, E.valid_date(""))
	_, err := E.new_case(dictionary(), " ", "", &env)
	testing.expect(t, err != "")
}
@(test) literal_and_unicode_matching :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	dict := E.Dictionary{rows = []E.Dictionary_Row{{field = "x", search_term = "a+b", match_type = "substring"}, {field = "y", search_term = "ASD", match_type = "word_boundary"}}}
	c := capture("😀 a+b ASD. BASD. ÅASD. ASDå. ¹ASD. ASD¹. ASD\nclosure.")
	c.id = "source"
	cs := E.extract_candidates(c, dict, &env)
	testing.expect_value(t, len(cs), 3)
	testing.expect(t, E.contains(cs[0].matches, "a+b"))
	testing.expect_value(t, len(E.literal_spans(c.text, "ASD", true)), 2)
	for v in E.literal_spans("WEIGHT:\n64.2 kg.", "weight: 64.2", false) {
		testing.expect_value(t, v.start, 0)
		testing.expect_value(t, v.end, 12)
	}
}
@(test) exact_duplicates_and_overlap :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	initial := fresh(&env)
	r := add(initial, &env)
	duplicate, err := E.add_capture(r, capture(), dictionary(), &env)
	testing.expect_value(t, err, "")
	testing.expect(t, duplicate.duplicate)
	testing.expect_value(t, len(duplicate.record.captures), 1)
	r = add(r, &env, capture("Weight: 64.2 kg. Additional information."))
	c := candidate(r)
	testing.expect_value(t, len(c.captureIds), 2)
	testing.expect_value(t, len(initial.captures), 0)
}
@(test) repeated_sentences_save_and_repair :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env, capture("Weight: 64.2 kg. Weight: 64.2 kg."))
	testing.expect_value(t, len(r.candidates), 1)
	testing.expect_value(t, len(candidate(r).captureIds), 1)
	r = review(r, &env)
	d := decision(candidate(r).id)
	d.value = "65.2 kg"
	err: string
	r, err = E.save_draft(r, "2.03", d)
	assert(err == "")
	r.candidates = slice.clone(r.candidates)
	r.candidates[0].captureIds = make([]string, 100)
	for &id in r.candidates[0].captureIds {
		id = r.captures[0].id
	}
	restored, restore_err := E.restore_json(E.encode(r), dictionary(), &env)
	testing.expect_value(t, restore_err, "")
	testing.expect_value(t, len(restored.candidates[0].captureIds), 1)
	testing.expect_value(t, restored.fields[E.field_index(restored, "2.03")].value, "64.2 kg")
	testing.expect_value(t, restored.drafts[0].value, "65.2 kg")
	_, roundtrip_err := E.restore_json(E.encode(restored), dictionary(), &env)
	testing.expect_value(t, roundtrip_err, "")
	o := E.object(restored.history[len(restored.history)-1])
	n, _ := o["normalizedSourceReferences"].(f64)
	testing.expect_value(t, n, f64(99))
}
@(test) image_and_document_identity :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env)
	for change in 0..<4 {
		c := capture()
		switch change {
		case 0:
			image, err := os.read_entire_file("tests/fixtures/clinic-2018.png", context.allocator)
			assert(err == nil)
			c.image = strings.concatenate({"data:image/png;base64,", base64.encode(image)})
		case 1:
			c.documentId = "Another document"
		case 2:
			c.documentDate = "2025-05-01"
		case 3:
			c.relation = "historical"}
		out := add(r, &env, c)
		testing.expect_value(t, len(out.captures), 2)
		if change > 0 {
			testing.expect_value(t, len(candidate(out).captureIds), 1)
		} else {
			testing.expect_value(t, len(candidate(out).captureIds), 2)
		}
	}
	out := add(r, &env, capture("Weight: 65.2 kg."))
	testing.expect_value(t, len(out.candidates), len(r.candidates)+1)
}

@(test) device_measurements_require_manual_interpretation :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env, capture("Procedure:\nThe pulmonary annulus measured 30 mm. A 25 mm valve was implanted. A 6 mm catheter was used."))
	count := 0
	for c in r.candidates {
		if c.field == "5.04" {
			count += 1
			testing.expect_value(t, len(E.suggestions("5.04", c)), 0)
		}
	}
	testing.expect(t, count > 0, "Keep the measurements available as source evidence")
	warnings := strings.join(E.field_warnings(r, "5.04"), " ")
	testing.expect(t, strings.contains(warnings, "Different measurements"))
	testing.expect(t, strings.contains(warnings, "device identity"))
	weight_record := add(fresh(&env), &env)
	testing.expect_value(t, E.suggestions("2.03", candidate(weight_record))[0], "64.2 kg")
}

@(test) shared_document_labels_never_reuse_prior_sources :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := fresh(&env)
	testing.expect_value(t, E.next_document_name(r), "Shared document 1")
	c := capture()
	c.documentId = "Shared document 1"
	r = add(r, &env, c)
	testing.expect_value(t, E.next_document_name(r), "Shared document 2")
	event_err: string
	r, event_err = E.collection_event(r, "started", "Shared document 2", "", &env)
	assert(event_err == "")
	testing.expect_value(t, E.next_document_name(r), "Shared document 3")
	restored, err := E.restore_json(E.encode(r), dictionary(), &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, E.next_document_name(restored), "Shared document 3")
	testing.expect_value(t, E.next_document_name(fresh(&env)), "Shared document 1")
	// Neutral labels do not imply chronology when document dates are unknown.
	c.documentDate = ""; c.relation = "unknown"
	r = add(fresh(&env), &env, c)
	c.documentId = "Shared document 2"
	r = add(r, &env, c)
	testing.expect(t, strings.contains(strings.join(E.field_warnings(r, "2.03"), " "), "documents, dates"))
}

@(test) shared_views_fit_the_capture_budget_without_clipping :: proc(t: ^testing.T) {
	for size in ([][2]int{{1200, 720}, {1920, 1080}, {2560, 1600}, {3840, 2160}, {1203, 1700}, {1, 20_000_000}, {20_000_000, 1}}) {
		out, err := E.capture_dimensions(size[0], size[1])
		testing.expect_value(t, err, "")
		testing.expect(t, out.width > 0 && out.height > 0)
		testing.expect(t, out.width <= size[0] && out.height <= size[1])
		testing.expect(t, out.width*out.height <= E.MAX_CAPTURE_PIXELS)
		difference := out.width*size[1]-out.height*size[0]
		testing.expect(t, max(difference, -difference) <= max(size[0], size[1]), "Preserve the whole view's proportions within integer-pixel rounding")
		if size[0]*size[1] <= E.MAX_CAPTURE_PIXELS {
			testing.expect_value(t, out.width, size[0])
			testing.expect_value(t, out.height, size[1])
			testing.expect(t, !out.resized)
		} else {testing.expect(t, out.resized)}
	}
	for size in ([][2]int{{0, 720}, {1200, -1}, {20_000_001, 1}, {5000, 5000}}) {
		_, err := E.capture_dimensions(size[0], size[1])
		testing.expect(t, err != "")
	}
}

@(test) invalid_image_encoding_and_media_type_are_rejected :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	testing.expect(t, E.valid_image(IMAGE))
	for image in ([]string{
		"data:image/png;base64,AAAA",
		"data:image/png;base64,QQ==",
		strings.concatenate({IMAGE, "="}),
		strings.concatenate({IMAGE, "AAAA"}),
		strings.concatenate({"data:image/jpeg;base64,", IMAGE[len("data:image/png;base64,"):]}),
		"data:image/webp;base64,AAAA",
	}) {
		testing.expect(t, !E.valid_image(image), image)
		r := review(add(fresh(&env), &env), &env)
		r.captures[0].image = image
		_, err := E.restore_json(E.encode(r), dictionary(), &env)
		testing.expect(t, err != "", "Invalid source must not reopen with a confirmed value")
	}
}

@(test) reopening_preserves_history_capacity :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := review(add(fresh(&env), &env), &env)
	d := decision(candidate(r).id)
	d.value = "65.2 kg"
	draft_err: string
	r, draft_err = E.save_draft(r, "2.03", d)
	assert(draft_err == "")
	r.history = make([]json.Value, 19_999)
	event := E.as_value(struct {at, action: string}{env.stamp, "synthetic_history"})
	for &entry in r.history {entry = event}
	testing.expect_value(t, E.check_case(r), "")
	for _ in 0..<3 {
		restored, err := E.restore_json(E.encode(r), dictionary(), &env)
		testing.expect_value(t, err, "")
		if err != "" {return}
		testing.expect_value(t, E.encode(restored), E.encode(r))
		r = restored
	}
	// Reopening also must not consume the byte budget for history.
	r.history = []json.Value{E.as_value(struct {at, action, detail: string}{env.stamp, "synthetic_history", ""})}
	padding := 19_999_999-E.json_size(r.history)
	history_entry := E.object(r.history[0])
	history_entry["detail"] = strings.repeat("x", padding)
	testing.expect_value(t, E.json_size(r.history), 19_999_999)
	restored, err := E.restore_json(E.encode(r), dictionary(), &env)
	testing.expect_value(t, err, "")
	if err == "" {testing.expect_value(t, E.json_size(restored.history), 19_999_999)}
}
@(test) context_headings_and_negation :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	for heading in ([]string{"Planned procedures:", "Plan: ASD closure.", "Past medical history:", "Past medical history"}) {
		text := fmt.aprintf("%s\n\nASD closure.\n\nVSD closure.\nAdditional information.", heading)
		for c in findings(text, "3.07", &env) {
			testing.expect(t, strings.contains(c.snippet, heading))
			flag := "Check planned event or risk discussion" if strings.has_prefix(heading, "Plan") else "Check historical context"
			testing.expect(t, E.contains(c.flags, flag))
		}
	}
	for c in findings("No evidence of\n\nendocarditis. Follow-up arranged.", "2.07", &env) {
		testing.expect(t, E.contains(c.flags, "Check negation"))
		testing.expect(t, strings.contains(c.snippet, "No evidence of"))
	}
}
@(test) section_boundaries_without_punctuation :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	for c in findings("Past medical history:\nNo endocarditis\nOperation performed:\nVSD repair\nPlanned procedures:\nASD closure", "3.09", &env) {
		if !strings.contains(c.snippet, "VSD repair") {
			continue
		}
		testing.expect_value(t, c.snippet, "Operation performed:\nVSD repair")
		for flag in ([]string{"Check negation", "Check historical context", "Check planned event or risk discussion"}) {
			testing.expect(t, !E.contains(c.flags, flag))
		}
	}
}
@(test) clipped_context_and_edge_warnings :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	filler := strings.repeat("A complete observation. ", 100)
	cs := findings(fmt.aprintf("Planned procedures:\n\n%sASD closure. End of document.", filler), "3.07", &env)
	testing.expect(t, len(cs) > 0)
	for c in cs {
		testing.expect(t, len(c.snippet) <= 900)
		testing.expect(t, E.contains(c.flags, "Context truncated: read full capture"))
		testing.expect(t, E.contains(c.flags, "Check planned event or risk discussion"))
		testing.expect(t, E.contains(c.flags, "Section heading: Planned procedures:"))
	}
	text := "Weight: 64.2 kg. Height: 172 cm. No coronary compression."
	for c in findings(text, "2.03", &env) {
		testing.expect(t, E.contains(c.flags, "Capture boundary: check adjacent views for missing qualifiers"))
	}
	for c in findings(text, "2.03b", &env) {
		testing.expect(t, !E.contains(c.flags, "Capture boundary: check adjacent views for missing qualifiers"))
	}
	for c in findings(text, "7.05", &env) {
		testing.expect(t, E.contains(c.flags, "Capture boundary: check adjacent views for missing qualifiers"))
	}
}
@(test) scrolling_fragments_remain_separate :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env, capture("The investigation found no evidence of"))
	r = add(r, &env, capture("endocarditis. Follow-up is arranged."))
	c := candidate(r, "2.07")
	testing.expect_value(t, len(c.captureIds), 1)
	testing.expect(t, !E.contains(c.flags, "Check negation"))
	testing.expect(t, E.contains(c.flags, "Capture boundary: check adjacent views for missing qualifiers"))
	testing.expect_value(t, r.fields[E.field_index(r, "2.07")].status, "unreviewed")
}
@(test) immutable_updates_and_exact_byte_accounting :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env)
	before := E.encode(r)
	out := review(r, &env)
	testing.expect_value(t, E.encode(r), before)
	testing.expect(t, raw_data(out.captures[0].image) == raw_data(r.captures[0].image))
	testing.expect_value(t, E.case_stats(out).bytes, len(E.encode(out)))
	d := decision(candidate(out).id)
	d.note = "é 😀 \"quoted\"\ntext"
	err: string
	out, err = E.save_draft(out, "2.03", d)
	assert(err == "")
	testing.expect_value(t, E.case_stats(out).bytes, len(E.encode(out)))
}
@(test) review_validation_and_units :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env)
	for invalid in 0..<7 {
		d := decision(candidate(r).id)
		switch invalid {
		case 0:
			d.evidence = nil
		case 1:
			d.evidence = []string{"foreign"}
		case 2:
			d.reviewer = ""
		case 3:
			d.value = "64"
		case 4:
			d.value = "0 kg"
		case 5:
			d.value = "50 lb"
		case 6:
			d.evidence = []string{candidate(r, "2.03b").id}}
		_, err := E.review_field(r, "2.03", d, &env)
		testing.expect(t, err != "")
	}
	for value in ([]string{"172 cm", "1.72 m"}) {
		d := decision(candidate(r, "2.03b").id)
		d.value = value
		_, err := E.review_field(r, "2.03b", d, &env)
		testing.expect_value(t, err, "")
	}
	for status in ([]string{"unknown", "not_applicable"}) {
		d := E.Decision{status = status, reviewer = "SR"}
		_, err := E.review_field(r, "2.03", d, &env)
		testing.expect(t, err != "")
		d.note = "Not documented"
		_, err = E.review_field(r, "2.03", d, &env)
		testing.expect_value(t, err, "")
		d.value = "64 kg"
		_, err = E.review_field(r, "2.03", d, &env)
		testing.expect(t, err != "")
	}
}
@(test) drafts_and_stale_values_do_not_export :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := review(add(fresh(&env), &env), &env)
	testing.expect(t, strings.contains(E.export_csv(r), `"accepted","64.2 kg","010101"`))
	d := decision(candidate(r).id)
	d.value = "65.2 kg"
	drafted, err := E.save_draft(r, "2.03", d)
	assert(err == "")
	testing.expect(t, !strings.contains(E.export_csv(drafted), `"accepted","64.2 kg","010101"`))
	testing.expect(t, strings.contains(E.export_csv(drafted), "Unconfirmed edit"))
	reopened := add(r, &env, capture("Weight: 65.2 kg."))
	testing.expect_value(t, reopened.fields[E.field_index(reopened, "2.03")].status, "unreviewed")
	testing.expect(t, !strings.contains(E.export_csv(reopened), `"accepted","64.2 kg","010101"`))
}
@(test) csv_formula_protection :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for s in ([]string{"=SUM(A1:A2)", "@SUM(1)", "+1", "-1", " \t=1", "\ttext", "\rtext"}) {
		testing.expect(t, strings.has_prefix(E.csv_cell(s), "\"'"))
	}
	testing.expect_value(t, E.csv_cell("010101"), "\"010101\"")
	testing.expect_value(t, E.csv_cell("a\"b"), "\"a\"\"b\"")
}
@(test) manual_evidence_is_owned_and_reopens :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := review(add(fresh(&env), &env), &env)
	_, err := E.attach_evidence(r, "2.03", r.captures[0].id, "Invented passage", &env)
	testing.expect(t, err != "")
	attached, attach_err := E.attach_evidence(r, "2.03", r.captures[0].id, "Height: 172 cm.", &env)
	testing.expect_value(t, attach_err, "")
	testing.expect_value(t, attached.record.fields[E.field_index(r, "2.03")].status, "unreviewed")
	_, err = E.review_field(attached.record, "2.03b", decision(attached.candidateId), &env)
	testing.expect(t, err != "")
}

set :: proc(v: json.Value, key: string, value: json.Value) {
	o := E.object(v)
	o[key] = value
}
@(test) malformed_imports_fail_atomically :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := review(add(fresh(&env), &env), &env)
	before := E.encode(r)
	for mutation in 0..<14 {
		raw, err := json.parse(before, .JSON)
		assert(err == .None)
		o := E.object(raw)
		caps := E.array(o["captures"])
		cs := E.array(o["candidates"])
		fs := E.array(o["fields"])
		switch mutation {
		case 0:
			o["schema"] = "lighten/1"
		case 1:
			o["dictionaryHash"] = "foreign"
		case 2:
			set(cs[0], "snippet", "Invented")
		case 3:
			set(cs[0], "captureIds", E.as_value([]string{"foreign"}))
		case 4:
			set(cs[0], "documentId", "Another document")
		case 5:
			set(cs[0], "documentDate", "2025-05-01")
		case 6:
			set(cs[0], "relation", "historical")
		case 7:
			set(cs[0], "snippet", " \n\t")
		case 8:
			o["captures"] = E.as_value([]json.Value{caps[0], caps[0]})
		case 9:
			set(fs[0], "evidence", E.as_value([]string{"foreign"}))
		case 10:
			set(fs[0], "evidence", nil)
		case 11:
			set(caps[0], "confidence", "95")
		case 12:
			set(caps[0], "width", f64(1.5))
		case 13:
			o["history"] = E.as_value([]int{4})
		}
		_, restore_err := E.restore_json(E.encode(o), dictionary(), &env)
		testing.expect(t, restore_err != "", fmt.aprintf("Mutation %d", mutation))
	}
	testing.expect_value(t, E.encode(r), before)
}
@(test) retired_case_formats_fail_without_changing_current_work :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := review(add(fresh(&env), &env), &env)
	before := E.encode(r)
	for schema in ([]string{"unsupported-case/1", "unsupported-case/2"}) {
		value, parse_err := json.parse(before, .JSON)
		testing.expect_value(t, parse_err, json.Error.None)
		object := E.object(value)
		object["schema"] = schema
		_, err := E.restore_json(E.encode(object), dictionary(), &env)
		testing.expect(t, strings.contains(err, "lighten/2"))
		testing.expect_value(t, E.encode(r), before)
	}
}

@(test) capture_limits_and_validation :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := fresh(&env)
	for i in 0..<80 {
		r = add(r, &env, capture(fmt.aprintf("Weight: %d kg.", i+1)))
	}
	duplicate, err := E.add_capture(r, capture("Weight: 80 kg."), dictionary(), &env)
	testing.expect_value(t, err, "")
	testing.expect(t, duplicate.duplicate)
	_, err = E.add_capture(r, capture("Weight: 81 kg."), dictionary(), &env)
	testing.expect(t, strings.contains(err, "Capture limit"))
	for mutation in 0..<8 {
		c := capture()
		switch mutation {
		case 0:
			c.samePatient = false
		case 1:
			c.image = "https://invalid"
		case 2:
			c.width = 2_100_001
		case 3:
			c.height = -1
		case 4:
			c.documentDate = "2025-02-30"
		case 5:
			c.confidence = f64(101)
		case 6:
			c.capturedAt = "not a time"
		case 7:
			c.documentId = " document "}
		testing.expect(t, E.validate_capture(c, c.samePatient) != "")
	}
}
@(test) resource_budget_and_capture_time :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env)
	c := r.captures[0]
	c.image = strings.concatenate({"data:image/png;base64,", strings.repeat("A", 2_000_000)})
	r.captures = make([]E.Capture, 80)
	for &cap in r.captures {
		cap = c
	}
	testing.expect(t, strings.contains(E.check_case(r), "too large"))
	input := capture()
	input.capturedAt = "2024-02-29T10:30:15.000Z"
	r = add(fresh(&env), &env, input)
	testing.expect_value(t, r.captures[0].created, input.capturedAt)
}
@(test) coordinates_unicode_and_repeated_highlights :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	c := capture("😀 Intro. Weight: 64.2 kg. Weight: 64.2 kg.")
	data := E.OCR_Data{text = c.text, words = []E.OCR_Word{{"64.2", {10, 10, 30, 20}}, {"64.2", {10, 30, 30, 40}}}}
	c.words = E.words_from_ocr(data, 100, 100)
	testing.expect_value(t, c.words[0].start, 18)
	r := add(fresh(&env), &env, c)
	boxes := E.evidence_boxes(r, candidate(r).id, r.captures[0].id)
	testing.expect_value(t, len(boxes), 2)
	testing.expect_value(t, len(E.evidence_boxes(r, "foreign", r.captures[0].id)), 0)
	for mutation in 0..<3 {
		bad := slice.clone(c.words)
		switch mutation {
		case 0:
			bad[0].text = "Invented"
		case 1:
			bad[0].bbox.x1 = 101
		case 2:
			bad[0].start = 1}
		testing.expect(t, E.validate_words(bad, c.text, 100, 100) != "")
	}
	_, err := E.restore_json(E.encode(r), dictionary(), &env)
	testing.expect_value(t, err, "")
}
@(test) conflicts_and_temporal_scope :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env)
	c := capture("Weight: 65.2 kg.")
	c.documentDate = "2025-05-01"
	c.relation = "postprocedure"
	r = add(r, &env, c)
	warnings := strings.join(E.field_warnings(r, "2.03"), " ")
	testing.expect(t, strings.contains(warnings, "Different measurements"))
	testing.expect(t, strings.contains(warnings, "dates"))
	testing.expect_value(t, r.fields[E.field_index(r, "2.03")].value, "")
}
@(test) relevance_advisories :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	samples := []struct {text, status: string}{
		{MEMO, "uncertain_context"}, {"Workshop inventory. Weight: 64.2 kg. Board height: 172 cm. Screws measure 25 mm.", "uncertain_context"},
		{DERMATOLOGY, "clinical_no_audit_matches"}, {CLINICAL, "audit_evidence"}, {"25 mm", "insufficient_text"}, {"@@@000###", "insufficient_text"}, {"ToF", "insufficient_text"},
		{"NHS Trust. Patient details. Training ID SYN-DEMO. Appointment list.", "uncertain_context"},
	}
	for sample in samples {
		testing.expect_value(t, assessment(sample.text, &env), sample.status)
	}
	testing.expect_value(t, assessment(CLINICAL, &env, 20), "insufficient_text")
}
@(test) relevance_scope_and_readability :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	initial := add(fresh(&env), &env, capture(CLINICAL))
	for mutation in 0..<4 {
		c := capture("The measurements were stable.")
		switch mutation {
		case 1:
			c.documentId = "Another document"
		case 2:
			c.documentDate = "2025-05-01"
		case 3:
			c.relation = "historical"}
		r := add(initial, &env, c)
		a, err := E.assess_capture(r, r.captures[1].id)
		assert(err == "")
		testing.expect_value(t, a.status, "audit_evidence" if mutation == 0 else "uncertain_context")
	}
	c := capture(CLINICAL)
	c.confidence = f64(10)
	poor := add(fresh(&env), &env, c)
	poor = add(poor, &env, capture(MEMO))
	a, err := E.assess_capture(poor, poor.captures[1].id)
	assert(err == "")
	testing.expect_value(t, a.status, "uncertain_context")
	r := add(initial, &env, capture(strings.repeat(MEMO, 3)))
	a, err = E.assess_capture(r, r.captures[1].id)
	assert(err == "")
	testing.expect_value(t, a.status, "uncertain_context")
}
@(test) assessment_preserves_decisions_and_fictional_sources :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := review(add(fresh(&env), &env, capture(CLINICAL)), &env)
	c := capture(MEMO)
	c.documentId = "Unrelated document"
	r = add(r, &env, c)
	before := E.encode(r)
	_, err := E.assess_capture(r, r.captures[1].id)
	assert(err == "")
	testing.expect_value(t, E.encode(r), before)
	testing.expect_value(t, r.fields[E.field_index(r, "2.03")].status, "accepted")
	for name in ([]string{"clinic-2018", "operation-2019", "catheter-2023"}) {
		text, err := os.read_entire_file(fmt.aprintf("tests/fixtures/%s.txt", name), context.allocator)
		assert(err == nil)
		testing.expect_value(t, assessment(string(text), &env), "audit_evidence")
	}
}

@(test)
ocr_skipped_box_does_not_move_a_later_word_to_an_earlier_passage :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator

	data := E.OCR_Data{
		text = "😀 First 64.2. Later 64.2.",
		words = {{"64.2", {}}, {"64.2", {10, 30, 30, 40}}},
	}
	words := E.words_from_ocr(data, 100, 100)
	testing.expect_value(t, len(words), 1)
	if len(words) != 1 {return}
	testing.expect_value(t, words[0].start, E.utf16_length("😀 First 64.2. Later "))
	testing.expect_value(t, E.validate_words(words, data.text, 100, 100), "")

	// A nested OCR response may omit the top-level words array.
	line := E.OCR_Line{words = data.words}
	paragraph := E.OCR_Paragraph{lines = {line}}
	data.blocks = []E.OCR_Block{{paragraphs = {paragraph}}}
	data.words = nil
	testing.expect_value(t, E.encode(E.words_from_ocr(data, 100, 100)), E.encode(words))
}

@(test)
word_validation_preserves_order_and_rejects_split_surrogates :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator

	text := "A😀B"
	box := E.Box{1, 2, 3, 4}
	words := []E.Word{{"B", 3, 4, box}, {"A", 0, 1, box}, {"😀", 1, 3, box}}
	testing.expect_value(t, E.validate_words(words, text, 100, 100), "")
	for span in ([]E.Span{{-1, 1}, {1, 2}, {2, 3}, {1, 5}, {3, 1}}) {
		words[2].start, words[2].end = span.start, span.end
		testing.expect(t, E.validate_words(words, text, 100, 100) != "")
	}
}
