package lighten_tests

import E "../../src/engine"
import "core:mem"
import "core:encoding/json"
import "core:slice"
import "core:strings"
import "core:testing"

source_wording_record :: proc(text: string, env: ^E.Environment, field := "7.05") -> (E.Record, string) {
	r := add(fresh(env), env, capture(text))
	attached, err := E.attach_evidence(r, field, r.captures[0].id, text, env)
	assert(err == "", err)
	return attached.record, attached.candidateId
}

@(test) source_wording_prepares_verbatim_qualified_draft_without_approving :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	text := "🫀 No coronary compression was seen; vessel perforation remains possible.\nFollow-up is planned."
	r, id := source_wording_record(text, &env)
	draft_err: string
	r, draft_err = E.save_draft(r, "7.05", E.Decision{status = "accepted", value = "Earlier draft", code = "0007", reviewer = "SR", note = "Check dates", evidence = []string{id}})
	assert(draft_err == "")
	before := E.encode(r)
	prepared, err := E.prepare_source_wording(r, "7.05", id, reviewer = "EV")
	testing.expect_value(t, err, "")
	testing.expect_value(t, E.encode(r), before)
	testing.expect_value(t, len(prepared.drafts), 1)
	d := prepared.drafts[0]
	testing.expect_value(t, d.value, text)
	testing.expect_value(t, d.code, "")
	testing.expect_value(t, d.reviewer, "EV")
	testing.expect_value(t, d.note, strings.concatenate({"Check dates\n", E.SOURCE_WORDING_NOTE}))
	testing.expect_value(t, len(d.evidence), 1)
	testing.expect_value(t, d.evidence[0], id)
	testing.expect_value(t, prepared.fields[E.field_index(prepared, "7.05")].status, "unreviewed")
	testing.expect_value(t, len(prepared.history), len(r.history))
	testing.expect(t, !strings.contains(E.export_csv(prepared), E.csv_cell(text)))
	again, again_err := E.prepare_source_wording(prepared, "7.05", id)
	testing.expect_value(t, again_err, "")
	testing.expect_value(t, again.drafts[0].note, d.note)
	restored, restore_err := E.restore_json(E.encode(prepared), dictionary(), &env)
	testing.expect_value(t, restore_err, "")
	testing.expect_value(t, restored.drafts[0].value, text)
	testing.expect_value(t, restored.drafts[0].note, d.note)
	testing.expect_value(t, restored.drafts[0].code, "")
	confirmed, confirm_err := E.review_field(restored, "7.05", E.as_decision(restored.drafts[0]), &env)
	testing.expect_value(t, confirm_err, "")
	testing.expect_value(t, confirmed.fields[E.field_index(confirmed, "7.05")].status, "accepted")
	testing.expect(t, strings.contains(E.export_csv(confirmed), E.csv_cell(text)))
}

@(test) source_wording_selection_uses_exact_utf16_ranges_and_preserves_qualifiers :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, id := source_wording_record("🫀 Coronary compression was documented during catheterisation.", &env)
	selection := E.Source_Selection{3, 3+E.utf16_length("Coronary compression")}
	prepared, err := E.prepare_source_wording(r, "7.05", id, selection, "SR")
	testing.expect_value(t, err, "")
	testing.expect_value(t, prepared.drafts[0].value, "Coronary compression")
	for bad in ([]E.Source_Selection{{-1, 3}, {3, 2}, {3, 3}, {0, 1000}, {1, 3}, {0, 1}}) {
		_, bad_err := E.prepare_source_wording(r, "7.05", id, bad)
		testing.expect(t, bad_err != "")
	}
	for qualifier in ([]string{"No", "Possible", "Planned", "Previous", "History of", "Unknown", "Target"}) {
		text := strings.concatenate({qualifier, " coronary compression."})
		qualified, qualified_id := source_wording_record(text, &env)
		start := E.utf16_length(qualifier)+1
		_, shortened_err := E.prepare_source_wording(qualified, "7.05", qualified_id, E.Source_Selection{start, start+E.utf16_length("coronary compression")})
		testing.expect(t, strings.contains(shortened_err, "Use the full passage"))
		full, full_err := E.prepare_source_wording(qualified, "7.05", qualified_id)
		testing.expect_value(t, full_err, "")
		testing.expect_value(t, full.drafts[0].value, text)
	}
	// Imported advisory flags may be absent; the raw source still prevents a
	// selection from turning a negative statement into a positive diagnosis.
	qualified, qualified_id := source_wording_record("No coronary compression.", &env)
	qualified.candidates = slice.clone(qualified.candidates)
	qualified.candidates[E.candidate_index(qualified, qualified_id)].flags = nil
	_, raw_err := E.prepare_source_wording(qualified, "7.05", qualified_id, E.Source_Selection{3, 23})
	testing.expect(t, raw_err != "")
}

@(test) source_wording_rejects_foreign_fabricated_inexact_or_oversized_sources :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, id := source_wording_record("Coronary compression was documented.", &env)
	other_case, foreign_id := source_wording_record("Vessel perforation was documented.", &env)
	_ = other_case
	_, missing_err := E.prepare_source_wording(r, "7.05", foreign_id)
	testing.expect(t, missing_err != "")
	_, wrong_field_err := E.prepare_source_wording(r, "2.01", id)
	testing.expect(t, wrong_field_err != "")
	_, unknown_field_err := E.prepare_source_wording(r, "not-a-field", id)
	testing.expect(t, unknown_field_err != "")
	for change in 0..<4 {
		bad := r
		bad.candidates = slice.clone(r.candidates)
		index := E.candidate_index(bad, id)
		switch change {
		case 0: bad.candidates[index].snippet = "Invented source text"
		case 1: bad.candidates[index].captureIds = []string{"foreign-capture"}
		case 2: bad.candidates[index].documentId = "Foreign document"
		case 3: bad.candidates[index].captureIds = nil
		}
		_, bad_err := E.prepare_source_wording(bad, "7.05", id)
		testing.expect(t, bad_err != "")
	}
	// Manual attachment historically permits normalised whitespace. Source
	// wording deliberately requires a literal source span instead.
	inexact := add(fresh(&env), &env, capture("Coronary   compression was documented."))
	attached, attach_err := E.attach_evidence(inexact, "2.01", inexact.captures[0].id, "Coronary compression was documented.", &env)
	assert(attach_err == "")
	_, inexact_err := E.prepare_source_wording(attached.record, "2.01", attached.candidateId)
	testing.expect(t, inexact_err != "")
	long := add(fresh(&env), &env, capture(strings.concatenate({"Coronary compression ", strings.repeat("x", 2000)})))
	long.candidates = slice.clone(long.candidates)
	long_index := E.candidate_index(long, candidate(long, "7.05").id)
	long.candidates[long_index].snippet = long.captures[0].text
	_, long_err := E.prepare_source_wording(long, "7.05", long.candidates[long_index].id)
	testing.expect(t, long_err != "")
	note := E.Decision{status = "unreviewed", note = strings.repeat("x", 2000)}
	noted, note_err := E.save_draft(r, "7.05", note)
	assert(note_err == "")
	_, long_note_err := E.prepare_source_wording(noted, "7.05", id)
	testing.expect(t, long_note_err != "")
}

@(test) source_wording_keeps_structured_fields_and_prior_approvals_separate :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	for sample in ([]struct {field, text: string}{
		{"2.03", "Weight: 64.2 kg."}, {"2.03b", "Height: 172 cm."},
		{"5.04", "Valve device: 25 mm."}, {"7.01", "Defect size: 4 mm."},
		{"5.02", "Device model: Azure"},
	}) {
		r := add(fresh(&env), &env, capture(sample.text))
		c := candidate(r, sample.field)
		testing.expect(t, !E.source_wording_allowed(sample.field, c))
		_, err := E.prepare_source_wording(r, sample.field, c.id)
		testing.expect(t, err != "")
	}
	r, id := source_wording_record("Coronary compression was documented.", &env)
	confirmed, confirm_err := E.review_field(r, "7.05", E.Decision{status = "accepted", value = "Earlier reviewed value", code = "0007", reviewer = "SR", note = "Checked source", evidence = []string{id}}, &env)
	assert(confirm_err == "")
	before := E.encode(confirmed.fields)
	prepared, err := E.prepare_source_wording(confirmed, "7.05", id)
	testing.expect_value(t, err, "")
	testing.expect_value(t, E.encode(prepared.fields), before)
	testing.expect_value(t, E.encode(prepared.history), E.encode(confirmed.history))
	testing.expect_value(t, prepared.drafts[0].code, "")
	testing.expect_value(t, prepared.drafts[0].reviewer, "SR")
	testing.expect(t, strings.has_prefix(prepared.drafts[0].note, "Checked source"))
	testing.expect(t, !strings.contains(E.export_csv(prepared), E.csv_cell("Earlier reviewed value")))
	testing.expect(t, strings.contains(E.export_csv(prepared), "Unconfirmed edit retained"))
}

@(test) source_wording_transport_decodes_absent_null_and_strict_integer_ranges :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for request in ([]string{`{}`, `{"selection":null}`}) {
		value, parse_err := json.parse(request, .JSON)
		assert(parse_err == .None)
		selection, err := E.source_selection_from_json(E.object(value)["selection"])
		testing.expect_value(t, err, "")
		testing.expect(t, selection == nil, "Absent/null selection means the entire passage")
	}
	for text in ([]string{`{"start":0,"end":20}`, `{"start":0.0,"end":2e1}`}) {
		value, parse_err := json.parse(text, .JSON)
		assert(parse_err == .None)
		selection, err := E.source_selection_from_json(value)
		testing.expect_value(t, err, "")
		range, ok := selection.?
		testing.expect(t, ok)
		if ok {
			testing.expect_value(t, range.start, 0)
			testing.expect_value(t, range.end, 20)
		}
	}
	for text in ([]string{
		`{}`, `{"end":20}`, `{"start":0}`, `{"start":0,"end":20,"text":"invented"}`,
		`{"start":0,"end":20.5}`, `{"start":0.1,"end":20}`, `{"start":-1,"end":20}`,
		`{"start":0,"end":200001}`, `{"start":"0","end":20}`, `{"start":false,"end":20}`,
		`{"start":null,"end":20}`, `[]`, `false`, `"text"`, `1`,
	}) {
		value, parse_err := json.parse(text, .JSON)
		assert(parse_err == .None)
		_, err := E.source_selection_from_json(value)
		testing.expect(t, err != "", "Malformed selections must not silently become full-passage requests")
	}
}
