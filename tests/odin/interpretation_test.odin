package lighten_tests

import E "../../src/engine"
import "core:encoding/json"
import "core:mem"
import "core:slice"
import "core:strings"
import "core:testing"

model_fixture :: proc(env: ^E.Environment) -> (E.Record, E.Interpretation_Result) {
	r := fresh(env)
	c := capture("History: Pulmonary valve replacement was completed in 2019. A repeat intervention is planned for 2027; it has not been performed.")
	r = add(r, env, c)
	request, err := E.interpretation_request(r)
	assert(err == "", err)
	result := E.Interpretation_Result{
		schema = E.INTERPRETATION_RESULT, requestId = request.requestId, caseId = r.id,
		dictionaryHash = r.dictionaryHash, procedureDate = r.procedureDate,
		model = "synthetic-model", modelDigest = E.source_hash("synthetic-weights"), serverVersion = "fixture",
		createdAt = env.stamp, sourceHashes = E.interpretation_hashes(request.sources),
		findings = []E.Interpretation_Finding{{field = "2.02", resolved_finding = "Pulmonary valve replacement in 2019; a repeat intervention is planned, not completed.",
			decision_rationale = "Keep completed history separate from the future plan.", updated_running_state = "2019 completed intervention; 2027 planned intervention.", needs_human_review = true,
			evidence = []E.Interpretation_Evidence{{r.captures[0].id, c.text, "", "unknown", "historical"}}}},
	}
	result.findings = slice.clone(result.findings)
	result.findings[0].evidence = slice.clone(result.findings[0].evidence)
	return r, result
}

@(test) retired_model_file_formats_fail_without_changing_current_work :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, result := model_fixture(&env)
	before := E.encode(r)
	request, request_err := E.interpretation_request(r)
	testing.expect_value(t, request_err, "")
	request.schema = "unsupported-interpretation-request/1"
	_, legacy_request := E.interpretation_parse_request(E.encode(request), dictionary())
	testing.expect(t, legacy_request != "")
	result.schema = "unsupported-interpretation-result/1"
	_, legacy_result := E.interpretation_import(r, E.encode(result), &env)
	testing.expect(t, legacy_result != "")
	testing.expect_value(t, E.encode(r), before)
}

@(test) interpretation_generated_dates_are_source_metadata_and_model_dates_are_rejected :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	source := E.Interpretation_Source{"capture", "Fictional retrospective letter", "2025-04-29", "historical", "Operation performed on 2019-06-03: pulmonary valve replacement."}
	finding := E.Model_Finding{field = "2.02", resolved_finding = "Earlier pulmonary valve replacement in 2019.", decision_rationale = "The later letter describes the earlier intervention.", updated_running_state = "Earlier intervention in 2019.", needs_human_review = true,
		evidence = []E.Model_Evidence{{source.captureId, source.text, "historical"}}}
	value := E.as_value([]E.Model_Finding{finding})
	fields := []E.Interpretation_Field{{"2.02", "Previous Procedures"}}
	grounded, err := E.interpretation_ground_output(value, []E.Interpretation_Source{source}, fields)
	testing.expect_value(t, err, "")
	testing.expect_value(t, grounded[0].evidence[0].eventDate, "2025-04-29")
	testing.expect_value(t, grounded[0].evidence[0].dateBasis, "document")
	testing.expect(t, strings.contains(grounded[0].evidence[0].supporting_snippet, "2019-06-03"))
	source.documentDate = ""
	grounded, err = E.interpretation_ground_output(value, []E.Interpretation_Source{source}, fields)
	testing.expect_value(t, err, "")
	testing.expect_value(t, grounded[0].evidence[0].eventDate, "")
	testing.expect_value(t, grounded[0].evidence[0].dateBasis, "unknown")
	spans := E.array(E.object(E.array(value)[0])["evidence"])
	span := E.object(spans[0])
	span["eventDate"] = "2019-01-01"
	spans[0] = json.Value(span)
	_, err = E.interpretation_ground_output(value, []E.Interpretation_Source{source}, fields)
	testing.expect(t, err != "")
	finding.resolved_finding, finding.updated_running_state, finding.evidence = "", "Unknown", nil
	_, err = E.interpretation_ground_output(E.as_value([]E.Model_Finding{finding}), []E.Interpretation_Source{source}, fields)
	testing.expect(t, err != "")
	empty, empty_err := E.interpretation_ground_output(E.as_value([]E.Model_Finding{}), []E.Interpretation_Source{source}, fields)
	testing.expect(t, empty_err == "" && len(empty) == 0)
}

@(test) interpretation_requests_are_text_only_complete_and_case_bound :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, _ := model_fixture(&env)
	request, err := E.interpretation_request(r)
	testing.expect_value(t, err, "")
	testing.expect_value(t, request.sources[0].text, r.captures[0].text)
	testing.expect_value(t, request.sources[0].documentDate, r.captures[0].documentDate)
	testing.expect_value(t, len(request.fields), 32)
	serialized := E.encode(request)
	for forbidden in ([]string{"data:image", "reviewer", "value_hint", "bbox", "words", r.reference}) {testing.expect(t, !strings.contains(serialized, forbidden))}
	other := r
	other.id = "another-case"
	testing.expect(t, E.interpretation_current_id(other) != request.requestId)
	r.captures[0].text = strings.repeat("Synthetic narrative. ", 2000)
	_, err = E.interpretation_request(r)
	testing.expect(t, strings.contains(err, "no text was truncated"))
	_, err = E.interpretation_request(fresh(&env))
	testing.expect(t, err != "")
}

@(test) interpretation_import_and_drafts_never_approve_or_erase_work :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, model := model_fixture(&env)
	r, _ = E.save_draft(r, "2.02", {status = "unreviewed", note = "Reviewer context to preserve", reviewer = "SR"})
	imported, err := E.interpretation_import(r, E.encode(model), &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, E.encode(imported.fields), E.encode(r.fields))
	testing.expect_value(t, E.encode(imported.drafts), E.encode(r.drafts))
	testing.expect_value(t, len(imported.captures), len(r.captures))
	prepared: E.Record
	prepared, err = E.interpretation_prepare(imported, "2.02", model.requestId, "SR", &env)
	testing.expect_value(t, err, "")
	draft, ok := E.workflow_draft(prepared, "2.02")
	testing.expect(t, ok && draft.code == "" && strings.contains(draft.note, E.MODEL_NOTE) && strings.contains(draft.note, "Reviewer context to preserve"))
	testing.expect_value(t, prepared.fields[E.field_index(prepared, "2.02")].status, "unreviewed")
	testing.expect(t, !strings.contains(E.export_csv(prepared), "\"accepted\""))
	reopened: E.Record
	reopened, err = E.restore_json(E.encode(prepared), dictionary(), &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, E.encode(reopened.drafts), E.encode(prepared.drafts))
	approved: E.Record
	approved, err = E.review_field(reopened, "2.02", E.as_decision(draft), &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, approved.fields[E.field_index(approved, "2.02")].status, "accepted")
	new_view := capture("Fictional unrelated narrative with no intervention keyword.")
	new_view.documentId = "Different source"
	changed := add(approved, &env, new_view)
	testing.expect_value(t, changed.fields[E.field_index(changed, "2.02")].status, "unreviewed")
	testing.expect(t, !strings.contains(E.export_csv(changed), "\"accepted\""))
	_, err = E.review_field(changed, "2.02", E.as_decision(draft), &env)
	testing.expect(t, strings.contains(err, "predates changed evidence"))
	_, err = E.restore_json(E.encode(changed), dictionary(), &env)
	testing.expect_value(t, err, "")
	view, exists := E.interpretation_view(changed, "2.02").?
	testing.expect(t, exists && view.stale && !view.canPrepare)
	_, err = E.interpretation_prepare(changed, "2.02", model.requestId, "SR", &env)
	testing.expect(t, err != "")
}

@(test) interpretation_rejects_fabricated_quotes_foreign_sources_codes_and_dates :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for scenario in 0..<10 {
		env := environment()
		r, model := model_fixture(&env)
		switch scenario {
		case 0: model.caseId = "foreign"
		case 1: model.sourceHashes[0].sha256 = E.source_hash("different text")
		case 2: model.findings[0].evidence[0].captureId = "foreign"
		case 3: model.findings[0].evidence[0].supporting_snippet = "Invented completed intervention."
		case 4: model.findings[0].code = "010101"
		case 5: model.findings[0].needs_human_review = false
		case 6: model.findings[0].evidence[0].dateBasis, model.findings[0].evidence[0].eventDate = "explicit", "2019-01-01"
		case 7: model.findings[0].evidence[0].dateBasis, model.findings[0].evidence[0].eventDate = "document", "2026-01-01"
		case 8: model.findings[0].evidence = nil
		case 9: model.findings[0].field = "unknown-field"
		}
		_, err := E.interpretation_import(r, E.encode(model), &env)
		testing.expect(t, err != "")
		testing.expect_value(t, len(r.history), 1)
	}
}

@(test) interpretation_strict_shape_and_restore_reject_untrusted_history :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, model := model_fixture(&env)
	value := E.object(E.as_value(model))
	value["approve"] = true
	_, err := E.interpretation_import(r, E.encode(value), &env)
	testing.expect(t, err != "")
	delete_key(&value, "approve")
	finding := E.object(E.array(value["findings"])[0])
	finding["needs_human_review"] = json.Null{}
	_, err = E.interpretation_import(r, E.encode(value), &env)
	testing.expect(t, err != "")
	imported, _ := E.interpretation_import(r, E.encode(model), &env)
	event := E.object(imported.history[len(imported.history)-1])
	event["result"] = json.Value(value)
	_, err = E.restore_json(E.encode(imported), dictionary(), &env)
	testing.expect(t, err != "")
}

@(test) interpretation_dates_states_and_measurement_route_stay_distinct :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, model := model_fixture(&env)
	for temporal in E.TEMPORAL_STATES {
		model.findings[0].evidence[0].temporal_state = temporal
		model.findings[0].evidence[0].dateBasis, model.findings[0].evidence[0].eventDate = "document", r.captures[0].documentDate
		testing.expect_value(t, E.interpretation_result_problem(r, model), "")
	}
	conflicted, conflict_err := E.interpretation_import(r, E.encode(model), &env)
	testing.expect_value(t, conflict_err, "")
	conflict_view, conflict_ok := E.interpretation_view(conflicted, "2.02").?
	testing.expect(t, conflict_ok && !conflict_view.canPrepare)
	model.findings[0].evidence[0].temporal_state = "unclear"
	model.findings[0].resolved_finding = "No explicit previous intervention stated in the sources."
	missing, missing_err := E.interpretation_import(r, E.encode(model), &env)
	testing.expect_value(t, missing_err, "")
	missing_view, missing_ok := E.interpretation_view(missing, "2.02").?
	testing.expect(t, missing_ok && !missing_view.canPrepare)
	model.findings[0].resolved_finding = "64.2 kg"
	model.findings[0].evidence[0].temporal_state = "confirmed"
	for field in ([]string{"2.03", "2.03b", "5.01", "5.02", "5.03", "5.04", "7.01", "6.01"}) {
		model.findings[0].field = field
		imported, err := E.interpretation_import(r, E.encode(model), &env)
		testing.expect_value(t, err, "")
		_, err = E.interpretation_prepare(imported, field, model.requestId, "SR", &env)
		testing.expect(t, err != "")
	}
}

@(test) interpretation_workflow_requires_paused_review_and_case_identity :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, model := model_fixture(&env)
	state := E.workflow_new(r)
	for host in ([]E.Workflow_Context{{}, {busy = true}, {reading = true}, {processing = true}, {pending = 1}, {formProblem = true}}) {
		rejected := E.workflow_transition(r, state, {action = "interpretation_import", serialized = E.encode(model)}, host, &env)
		testing.expect(t, rejected.error != "" && !rejected.changed)
	}
	state.step, state.selected = "review", "2.02"
	accepted := E.workflow_transition(r, state, {action = "interpretation_import", serialized = E.encode(model)}, {}, &env)
	testing.expect_value(t, accepted.error, "")
	imported, ok := accepted.record.?
	testing.expect(t, ok && accepted.changed && accepted.view.confirmed == 0)
	view, _ := E.interpretation_view(imported, "2.02").?
	proposal := E.Workflow_Event{action = "model_proposal", field = "2.02", target = view.proposalId, requestId = model.requestId, decision = {reviewer = "SR"}}
	prepared := E.workflow_transition(imported, accepted.state, proposal, {}, &env)
	testing.expect_value(t, prepared.error, "")
	testing.expect(t, prepared.changed && prepared.view.confirmed == 0 && prepared.view.editor.pending)
	proposal.field = "2.01"
	wrong_field := E.workflow_transition(imported, accepted.state, proposal, {}, &env)
	testing.expect(t, wrong_field.error != "" && !wrong_field.changed)
	proposal.field = "2.02"
	model.createdAt = "2026-12-11T12:00:00Z"
	new_run, import_err := E.interpretation_import(imported, E.encode(model), &env)
	testing.expect_value(t, import_err, "")
	old_button := E.workflow_transition(new_run, accepted.state, proposal, {}, &env)
	testing.expect(t, old_button.error != "" && !old_button.changed)
	new_view := capture("New document text.")
	new_view.documentId = "Another source"
	changed := add(r, &env, new_view)
	_, err := E.interpretation_import(changed, E.encode(model), &env)
	testing.expect(t, strings.contains(err, "stale"))
}

@(test) odin_crop_policy_rejects_null_fraction_overflow_and_missing_bounds :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for raw in ([]string{`{"x":0,"y":0,"w":100,"h":100}`, `{"x":50,"y":25,"w":50,"h":75}`}) {
		value, _ := json.parse(raw, .JSON)
		_, err := E.crop_from_json(value, 100, 100)
		testing.expect_value(t, err, "")
	}
	for raw in ([]string{`{"x":null,"y":0,"w":100,"h":100}`, `{"x":0.1,"y":0,"w":100,"h":100}`, `{"x":0,"y":0,"w":101,"h":100}`, `{"x":0,"y":0,"w":0,"h":100}`, `{"x":1e100,"y":0,"w":1,"h":1}`, `{"x":0,"y":0,"w":10}`, `{"x":0,"y":0,"w":10,"h":10,"extra":true}`}) {
		value, _ := json.parse(raw, .JSON)
		_, err := E.crop_from_json(value, 100, 100)
		testing.expect(t, err != "")
	}
}

@(test) odin_source_navigation_preserves_document_date_relation_and_capture_order :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env, capture("Weight: 64 kg."))
	other := capture("Weight: 65 kg.")
	other.documentDate = "2024-04-29"
	r = add(r, &env, other)
	r = add(r, &env, capture("Weight: 66 kg."))
	view := E.source_navigation(r, r.captures[0].id)
	testing.expect_value(t, view.nextId, r.captures[2].id)
	testing.expect_value(t, view.total, 2)
	view = E.source_navigation(r, r.captures[2].id)
	testing.expect_value(t, view.previousId, r.captures[0].id)
	testing.expect_value(t, view.position, 2)
	testing.expect_value(t, E.source_navigation(r, "foreign").total, 0)
}
