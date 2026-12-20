package lighten_tests

import E "../../src/engine"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"

@(test)
size_review_requires_a_named_measurement_and_checked_source :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator

	env := environment()
	for field in ([]string{"5.04", "7.01"}) {
		name := "Valve" if field == "5.04" else "Duct"
		value := strings.concatenate({name, " 5 mm"})
		for text in ([]string{"Size 12,5 mm.", "Size 12–15 mm.", "Size 1 - 5 mm.", "Size 2 to 5 mm.", "Size -5 mm."}) {
			testing.expect_value(t, len(E.measurement_values(field, text)), 0)
		}
		for entry in ([]string{"5 mm", "Valve 0 mm", "Valve 5 cm", "Valve 12,5 mm", "Duct 12–15 mm", "Valve 1.5 x 5 mm",
		                        "5 mm long", "size 5 mm", "5 mm mm", "5 mm x", "Valve 5 mm to 9 mm", "Duct 3.5 × 7 mm"}) {
			testing.expect(t, !E.valid_size_value(entry), entry)
		}
		testing.expect(t, E.valid_size_value("12.5 mm valve"))
		testing.expect(t, E.valid_size_value("Valve S3 25 mm"))
		r := add(fresh(&env), &env, capture(value))
		a, err := E.attach_evidence(r, field, r.captures[0].id, value, &env)
		testing.expect_value(t, err, "")
		d := E.Decision{status = "accepted", value = value, reviewer = "SR", evidence = []string{a.candidateId}}
		testing.expect_value(t, E.approval_problem(a.record, field, d, false).control, "source-checked")
		approved, problem := E.review_field(a.record, field, d, &env, true)
		testing.expect_value(t, problem, "")
		restored, restore_err := E.restore_json(E.encode(approved), dictionary(), &env)
		testing.expect_value(t, restore_err, "")
		testing.expect_value(t, restored.fields[E.field_index(restored, field)].status, "accepted")
		d.value = "Catheter 5 mm"
		testing.expect_value(t, E.approval_problem(a.record, field, d, true).control, "review-note")
		d.value = "5 mm"
		d.note = "A note cannot replace the measurement label."
		testing.expect_value(t, E.approval_problem(a.record, field, d, true).control, "value")

		for data in ([]struct {source, entered: string}{{" 12,5 mm", " 5 mm"}, {" 12–15 mm", " 15 mm"}}) {
			text := strings.concatenate({name, data.source})
			source := add(fresh(&env), &env, capture(text))
			link, link_err := E.attach_evidence(source, field, source.captures[0].id, text, &env)
			testing.expect_value(t, link_err, "")
			d.value = strings.concatenate({name, data.entered})
			d.evidence, d.note = []string{link.candidateId}, ""
			testing.expect_value(t, E.approval_problem(link.record, field, d, true).control, "review-note")
			d.note = "Fictional image checked for an OCR mismatch."
			testing.expect_value(t, E.approval_problem(link.record, field, d, false).control, "source-checked")
		}
	}
}

@(test)
measurement_conflicts_compare_the_same_units_across_review_and_summary :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator

	env := environment()
	for field in ([]string{"7.01", "5.04"}) {
		r := fresh(&env)
		for text in ([]string{"Duct diameter 5 mm.", "Duct diameter 11 mm."}) {
			r = add(r, &env, capture(text))
			link, err := E.attach_evidence(r, field, r.captures[len(r.captures)-1].id, text, &env)
			testing.expect_value(t, err, "")
			r = link.record
		}
		warnings, conflict := E.field_assessment(r, field)
		testing.expect(t, conflict && strings.contains(strings.join(warnings, " "), "Different measurements"))
		state := E.workflow_new(r)
		state.step = "finish"
		summary := E.workflow_view(r, state)
		flagged := false
		count := 0
		for row in summary.rows {
			if !strings.contains(row.status, "Check conflicting evidence") {continue}
			if row.field == field {flagged = true}
			count += 1
		}
		testing.expect(t, flagged)
		testing.expect(t, strings.contains(summary.outstanding, fmt.aprintf("%d possible conflict", count)))
	}
	r := add(fresh(&env), &env, capture("Height: 1.72 m."))
	r = add(r, &env, capture("Height: 172.0 cm."))
	_, conflict := E.field_assessment(r, "2.03b")
	testing.expect(t, !conflict)
	state := E.workflow_new(r)
	state.step, state.selected = "review", "2.03b"
	testing.expect(t, !E.workflow_view(r, state).editor.conflicting)
}

@(test)
new_conflict_withdraws_selection_and_keeps_unapproved_work :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator

	env := environment()
	r, state := workflow_case(&env)
	d := E.workflow_view(r, state).editor.decision
	d.reviewer, d.code, d.note = "AB", "0007", "Earlier fictional note"
	edit := E.workflow_transition(r, state, {action = "edit", control = "reviewer", decision = d}, {}, &env)
	original := edit.record.?
	before := E.encode(original)
	updated := add(original, &env, capture("Weight: 99 kg."))
	testing.expect_value(t, E.encode(original), before)
	view := E.workflow_view(updated, edit.state).editor
	testing.expect(t, view.conflicting && view.choosing && view.pending)
	testing.expect_value(t, view.decision.value, "64.2 kg")
	testing.expect_value(t, view.decision.reviewer, "AB")
	testing.expect_value(t, view.decision.evidence[0], d.evidence[0])
	manual := E.workflow_transition(updated, edit.state, {action = "outcome", control = "choose-value", decision = d}, {}, &env)
	testing.expect_value(t, manual.error, "")
	blank := manual.view.editor.decision
	testing.expect(t, blank.status == "accepted" && blank.value == "" && blank.code == "" && blank.note == "")
	testing.expect(t, blank.reviewer == "AB" && blank.evidence[0] == d.evidence[0])
	reopened, reopen_err := E.restore_json(E.encode(manual.record.?), dictionary(), &env)
	testing.expect_value(t, reopen_err, "")
	reference := E.workflow_view(reopened, edit.state).editor.earlierEntry
	for part in ([]string{d.value, d.code, d.note}) {
		testing.expect(t, strings.contains(reference, part))
		testing.expect(t, !strings.contains(E.export_csv(reopened), part))
	}
	for action in ([]string{"approval_check", "approve"}) {
		blocked := E.workflow_transition(updated, edit.state, {action = action, decision = d}, {}, &env)
		testing.expect(t, blocked.error != "" && !blocked.changed && blocked.view.confirmed == 0)
		for value in ([]E.Decision{blank, d}) {
			rejected := E.workflow_transition(reopened, edit.state, {action = action, decision = value}, {}, &env)
			testing.expect(t, rejected.error != "" && !rejected.changed)
		}
	}
	updated.drafts = original.drafts // Simulate a draft saved before the safeguard.
	restored, err := E.restore_json(E.encode(updated), dictionary(), &env)
	testing.expect_value(t, err, "")
	testing.expect(t, E.workflow_view(restored, edit.state).editor.choosing)
	choice := view.proposals[1]
	selected := E.workflow_transition(restored, edit.state, {action = "proposal", value = choice.value, candidateId = choice.candidateId}, {}, &env)
	testing.expect(t, selected.changed && selected.view.confirmed == 0)
	testing.expect(t, selected.view.editor.decision.note == "" && selected.view.editor.decision.code == "")
	approved := E.workflow_transition(selected.record.?, selected.state, {action = "approve", decision = selected.view.editor.decision}, {}, &env)
	testing.expect_value(t, approved.error, "")
	testing.expect_value(t, approved.view.confirmed, 1)
}

@(test)
model_quote_must_survive_context_selection_and_approval :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator

	env := environment()
	_, model := model_fixture(&env)
	quote := "Pulmonary valve replacement was completed in 2019."
	text := strings.concatenate({"Patient attended.\r\nHistory:\r\n", quote})
	r := add(fresh(&env), &env, capture(text))
	request, err := E.interpretation_request(r)
	testing.expect_value(t, err, "")
	model.caseId, model.requestId, model.sourceHashes = r.id, request.requestId, E.interpretation_hashes(request.sources)
	model.findings[0].resolved_finding = quote
	model.findings[0].evidence[0].captureId = r.captures[0].id
	model.findings[0].evidence[0].supporting_snippet = text
	imported, import_err := E.interpretation_import(r, E.encode(model), &env)
	testing.expect_value(t, import_err, "")
	original := E.encode(imported)
	_, problem := E.interpretation_prepare(imported, "2.02", model.requestId, "SR", &env)
	testing.expect(t, problem != "")
	testing.expect_value(t, E.encode(imported), original)
	_, manual_err := E.selected_passage(r, r.captures[0].id, {0, E.utf16_length(text, textarea = true)})
	testing.expect(t, manual_err != "")

	model.findings[0].evidence[0].supporting_snippet = quote
	imported, import_err = E.interpretation_import(r, E.encode(model), &env)
	testing.expect_value(t, import_err, "")
	prepared, prepare_err := E.interpretation_prepare(imported, "2.02", model.requestId, "SR", &env)
	testing.expect_value(t, prepare_err, "")
	draft, ok := E.workflow_draft(prepared, "2.02")
	testing.expect(t, ok)
	d := E.as_decision(draft)
	c := prepared.candidates[E.candidate_index(prepared, d.evidence[0])]
	testing.expect(t, strings.contains(c.snippet, quote) && strings.contains(c.snippet, "History:"))
	approved, approve_err := E.review_field(prepared, "2.02", d, &env)
	testing.expect_value(t, approve_err, "")
	unrelated, link_err := E.attach_evidence(approved, "2.02", r.captures[0].id, "Patient attended.", &env)
	testing.expect_value(t, link_err, "")
	d.evidence = []string{unrelated.candidateId}
	_, problem = E.review_field(unrelated.record, "2.02", d, &env)
	testing.expect(t, problem != "")
	index := E.field_index(unrelated.record, "2.02")
	unrelated.record.fields[index].status = "accepted"
	unrelated.record.fields[index].evidence = d.evidence
	reopened, restore_err := E.restore_json(E.encode(unrelated.record), dictionary(), &env)
	testing.expect_value(t, restore_err, "")
	testing.expect_value(t, reopened.fields[index].status, "unreviewed")
}

@(test)
size_inputs_keep_identifiers_and_unfinished_edits_separate :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	text := "Valve S3 25 mm"
	r := add(fresh(&env), &env, capture(text))
	link, err := E.attach_evidence(r, "5.04", r.captures[0].id, text, &env)
	testing.expect_value(t, err, "")
	state := E.Workflow_State{caseId = r.id, selected = "5.04", step = "review"}
	d := E.Decision{status = "accepted", reviewer = "SR", evidence = []string{link.candidateId}}
	for entry in ([]E.Size_Entry{{"", "25"}, {"Valve S3", ""}, {"Valve S3", "2."}, {"Valve S3", "12,5"}, {"size", "5"}, {"", "5 mm valve"}}) {
		edit := E.workflow_transition(link.record, state, {action = "edit", control = "size-name", hasSize = true, size = entry, decision = d}, {}, &env)
		testing.expect_value(t, edit.error, "")
		restored, problem := E.restore_json(E.encode(edit.record.?), dictionary(), &env)
		testing.expect_value(t, problem, "")
		view := E.workflow_view(restored, state).editor
		testing.expect_value(t, view.size, entry)
		testing.expect(t, !view.canSummarize)
		rejected := E.workflow_transition(restored, state, {action = "approve", decision = view.decision, sourceChecked = true, size = entry, hasSize = true}, {}, &env)
		testing.expect(t, rejected.error != "" && !rejected.changed)
	}
	valid := E.Size_Entry{"Valve S3", "25"}
	edit := E.workflow_transition(link.record, state, {action = "edit", decision = d, control = "size-amount", size = valid, hasSize = true}, {}, &env)
	testing.expect_value(t, edit.view.editor.decision.value, text)
	approved := E.workflow_transition(edit.record.?, edit.state, {action = "approve", decision = edit.view.editor.decision, sourceChecked = true, size = valid, hasSize = true}, {}, &env)
	testing.expect_value(t, approved.error, "")
	testing.expect(t, strings.contains(E.export_csv(approved.record.?), text))
}

@(test)
measurement_extraction_keeps_first_occurrences_with_linear_allocation_growth :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	tracker: mem.Tracking_Allocator
	mem.tracking_allocator_init(&tracker, mem.dynamic_arena_allocator(&arena))
	defer mem.tracking_allocator_destroy(&tracker)
	context.allocator = mem.tracking_allocator(&tracker)
	context.temp_allocator = context.allocator
	previous := 0
	for n in ([]int{250, 500, 1000, 2000}) {
		text := strings.concatenate({strings.repeat("Duct 5 mm. ", n), "Valve S3 25 mm. Duct 12 TO 18 mm. Valve S3 25 mm."})
		before := tracker.total_memory_allocated
		values := E.measurement_values("7.01", text)
		bytes := int(tracker.total_memory_allocated - before)
		testing.expect_value(t, strings.join(values, "|"), "5 mm|25 mm")
		if previous > 0 {testing.expect(t, bytes < 3 * previous)}
		previous = bytes
	}
}

@(test)
model_decisions_follow_the_exact_proposal_through_import_restore_and_export :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, model := model_fixture(&env)
	first := E.encode(model)
	imported, err := E.interpretation_import(r, first, &env)
	testing.expect_value(t, err, "")
	prepared, prepare_err := E.interpretation_prepare(imported, "2.02", model.requestId, "SR", &env)
	testing.expect_value(t, prepare_err, "")
	d := E.as_decision(prepared.drafts[0])
	confirmed, confirm_err := E.review_field(prepared, "2.02", d, &env)
	testing.expect_value(t, confirm_err, "")
	before := E.encode(confirmed)
	i := E.field_index(confirmed, "2.02")
	same, same_err := E.interpretation_import(confirmed, first, &env)
	testing.expect_value(t, same_err, "")
	testing.expect_value(t, same.fields[i].status, "accepted")
	testing.expect(t, strings.contains(E.export_csv(same), d.value))

	// Same sources and quotes, but a different interpretation, a different
	// run, or no finding at all. Each must invalidate the old proposal.
	rerun := model
	rerun.createdAt = "2026-12-11T12:00:00Z"
	abstained := model
	abstained.findings = []E.Interpretation_Finding{}
	rerun_text := E.encode(rerun)
	model.findings[0].resolved_finding = "Different fictional resolution of the same quote."
	for replacement in ([]string{E.encode(abstained), rerun_text, E.encode(model)}) {
		changed, problem := E.interpretation_import(confirmed, replacement, &env)
		testing.expect_value(t, problem, "")
		testing.expect_value(t, E.encode(confirmed), before)
		testing.expect_value(t, changed.fields[i].status, "unreviewed")
		csv := E.export_csv(changed)
		testing.expect(t, !strings.contains(csv, d.value) && !strings.contains(csv, `"accepted"`))
		reopened, reopen_err := E.restore_json(E.encode(changed), dictionary(), &env)
		testing.expect_value(t, reopen_err, "")
		testing.expect_value(t, E.export_csv(reopened), csv)
		_, review_err := E.review_field(changed, "2.02", d, &env)
		testing.expect(t, review_err != "")
		// Even a stale in-memory status cannot bypass the export check.
		changed.fields[i].status = "accepted"
		testing.expect_value(t, E.export_csv(changed), csv)
		draft_case, draft_err := E.interpretation_import(prepared, replacement, &env)
		testing.expect_value(t, draft_err, "")
		testing.expect_value(t, draft_case.drafts[0].status, "unreviewed")
		testing.expect_value(t, draft_case.drafts[0].value, d.value)
		testing.expect_value(t, prepared.drafts[0].status, "accepted")
	}
	legacy := d
	legacy.note = strings.concatenate({E.MODEL_NOTE, model.requestId})
	_, legacy_err := E.review_field(prepared, "2.02", legacy, &env)
	testing.expect(t, legacy_err != "")
}
