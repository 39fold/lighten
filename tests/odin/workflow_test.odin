package lighten_tests

import E "../../src/engine"
import "core:mem"
import "core:strings"
import "core:testing"

workflow_case :: proc(env: ^E.Environment) -> (E.Record, E.Workflow_State) {
	r := add(fresh(env), env, capture("Weight: 64.2 kg. Height: 172 cm."))
	opened := E.workflow_transition(r, E.workflow_new(r), {action = "navigate", target = "review"}, {}, env)
	assert(opened.error == "")
	return r, opened.state
}

@(test) workflow_prefill_queue_and_queries_are_provisional :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	before := E.encode(r)
	view := E.workflow_view(r, state)
	testing.expect_value(t, len(view.rows), 32)
	testing.expect_value(t, view.queue[0], "2.03")
	testing.expect_value(t, view.queue[1], "2.03b")
	testing.expect_value(t, view.editor.decision.value, "64.2 kg")
	testing.expect_value(t, view.editor.decision.status, "accepted")
	testing.expect_value(t, len(view.editor.decision.evidence), 1)
	testing.expect_value(t, view.confirmed, 0)
	testing.expect_value(t, view.remaining, 32)
	testing.expect(t, view.editor.reviewerEntry && !view.editor.correcting)
	testing.expect_value(t, E.encode(r), before)
	testing.expect(t, !strings.contains(E.export_csv(r), "\"accepted\",\"64.2 kg\""))
	result := E.workflow_transition(r, state, {action = "refresh"}, {}, &env)
	_, updated := result.record.?
	testing.expect(t, !updated && !result.changed)
	testing.expect(t, !strings.contains(E.encode(result.view), IMAGE))
	testing.expect(t, !strings.contains(E.encode(result.view), "\"words\""))
}

@(test) workflow_approval_checks_do_not_approve_and_errors_target_controls :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	d := E.workflow_view(r, state).editor.decision
	missing := E.workflow_transition(r, state, {action = "approve", decision = d}, {}, &env)
	testing.expect_value(t, missing.control, "reviewer")
	testing.expect_value(t, missing.error, "Enter reviewer initials.")
	testing.expect(t, !missing.changed)
	d.reviewer = "SR"
	checked := E.workflow_transition(r, state, {action = "approval_check", decision = d}, {}, &env)
	testing.expect_value(t, checked.error, "")
	testing.expect(t, !checked.changed)
	testing.expect_value(t, r.fields[E.field_index(r, "2.03")].status, "unreviewed")
	d.evidence = nil
	missing = E.workflow_transition(r, state, {action = "approve", decision = d}, {}, &env)
	testing.expect_value(t, missing.control, "candidates")
	d = E.workflow_view(r, state).editor.decision
	d.reviewer, d.value = "SR", "64.2 cm"
	missing = E.workflow_transition(r, state, {action = "approve", decision = d}, {}, &env)
	testing.expect_value(t, missing.control, "value")
	d.status, d.value, d.evidence = "unknown", "", nil
	missing = E.workflow_transition(r, state, {action = "approve", decision = d}, {}, &env)
	testing.expect_value(t, missing.control, "review-note")
}

@(test) workflow_approval_waits_for_paused_review :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	d := E.workflow_view(r, state).editor.decision
	d.reviewer = "SR"
	for host in ([]E.Workflow_Context{{busy = true}, {processing = true}, {pending = 1}, {reading = true}, {formProblem = true}}) {
		result := E.workflow_transition(r, state, {action = "approve", decision = d}, host, &env)
		testing.expect(t, result.error != "" && !result.changed)
		testing.expect_value(t, result.state.selected, state.selected)
	}
	state.step = "capture"
	result := E.workflow_transition(r, state, {action = "approve", decision = d}, {}, &env)
	testing.expect(t, strings.contains(result.error, "Open Review"))
	testing.expect(t, !result.changed)
	// Before the first OCR result there may be no selected field at all.
	// The hidden form must still explain the paused-Review boundary.
	state.selected = ""
	for action in ([]string{"approval_check", "approve"}) {
		blocked := E.workflow_transition(r, state, {action = action, decision = d}, {reading = true, processing = true}, &env)
		testing.expect(t, strings.contains(blocked.error, "Open Review") && !blocked.changed)
		testing.expect(t, blocked.record == nil)
	}
}

@(test) workflow_approve_advances_one_field_and_reuses_initials :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	d := E.workflow_view(r, state).editor.decision
	d.reviewer = "SR"
	result := E.workflow_transition(r, state, {action = "approve", decision = d, advance = true}, {}, &env)
	testing.expect_value(t, result.error, "")
	updated, ok := result.record.?
	testing.expect(t, ok && result.changed && result.navigated)
	testing.expect_value(t, result.focus, "field-heading")
	testing.expect_value(t, result.state.selected, "2.03b")
	testing.expect_value(t, result.view.editor.decision.reviewer, "SR")
	testing.expect(t, !result.view.editor.reviewerEntry && !result.view.editor.correcting)
	testing.expect_value(t, result.view.confirmed, 1)
	testing.expect_value(t, r.fields[E.field_index(r, "2.03")].status, "unreviewed")
	testing.expect_value(t, updated.fields[E.field_index(updated, "2.03")].status, "accepted")
	testing.expect_value(t, updated.fields[E.field_index(updated, "2.03b")].status, "unreviewed")
	testing.expect(t, strings.contains(result.notice, "explicit approval"))
	new_capture := capture("Weight: 65.2 kg.")
	new_capture.documentId = "Later fictional source"
	updated = add(updated, &env, new_capture)
	selected := E.workflow_transition(updated, result.state, {action = "select", field = "2.03"}, {}, &env)
	testing.expect_value(t, selected.view.confirmed, 0)
	testing.expect_value(t, selected.view.editor.stateLabel, "Needs review")
	testing.expect(t, !strings.contains(E.export_csv(updated), "\"accepted\",\"64.2 kg\""))
}

@(test) workflow_changes_and_defer_preserve_drafts_without_approval :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	changed := E.workflow_transition(r, state, {action = "corrections", open = true}, {}, &env)
	testing.expect(t, changed.view.editor.correcting && !changed.changed)
	d := changed.view.editor.decision
	d.value, d.reviewer = "65.2 kg", "SR"
	deferred := E.workflow_transition(r, changed.state, {action = "defer", decision = d}, {}, &env)
	updated, ok := deferred.record.?
	testing.expect(t, ok && deferred.changed)
	testing.expect_value(t, deferred.view.confirmed, 0)
	testing.expect_value(t, deferred.state.selected, "2.03b")
	testing.expect_value(t, len(updated.history), len(r.history))
	testing.expect_value(t, updated.drafts[0].value, "65.2 kg")
	testing.expect(t, !strings.contains(E.export_csv(updated), "\"accepted\",\"65.2 kg\""))
	reopened, err := E.restore_json(E.encode(updated), dictionary(), &env)
	testing.expect_value(t, err, "")
	restored := E.workflow_transition(reopened, deferred.state, {action = "restore"}, {}, &env)
	testing.expect_value(t, restored.state.selected, "2.03")
	testing.expect_value(t, restored.view.editor.decision.value, "65.2 kg")
	testing.expect_value(t, restored.state.reviewer, "")
	testing.expect(t, restored.view.editor.pending && !restored.view.editor.correcting)
}

@(test) workflow_conflicts_and_manual_fields_require_deliberate_selection :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	c := capture("Weight: 65.2 kg.")
	c.documentId = "Different fictional document"
	r = add(r, &env, c)
	view := E.workflow_view(r, state)
	testing.expect_value(t, view.editor.decision.value, "")
	testing.expect_value(t, len(view.editor.proposals), 2)
	testing.expect(t, view.editor.conflicting)
	chosen := view.editor.proposals[1]
	result := E.workflow_transition(r, state, {action = "proposal", candidateId = chosen.candidateId, value = chosen.value}, {}, &env)
	updated, ok := result.record.?
	testing.expect(t, ok && result.changed && result.view.confirmed == 0)
	testing.expect_value(t, updated.drafts[0].value, "65.2 kg")
	testing.expect_value(t, len(updated.drafts[0].evidence), 1)
	for invalid in ([]E.Workflow_Event{{action = "proposal", candidateId = chosen.candidateId, value = "999 kg"}, {action = "proposal", candidateId = "other-case", value = chosen.value}}) {
		rejected := E.workflow_transition(updated, state, invalid, {}, &env)
		testing.expect(t, rejected.error != "" && !rejected.changed)
	}
	selected := E.workflow_transition(r, state, {action = "select", field = "2.01"}, {}, &env)
	testing.expect_value(t, selected.view.editor.decision.status, "unreviewed")
	testing.expect_value(t, len(selected.view.editor.proposals), 0)
}

@(test) workflow_case_binding_and_pending_navigation_are_isolated :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	state.reviewer, state.correcting = "SR", true
	requested := E.workflow_transition(r, state, {action = "request_review"}, {processing = true}, &env)
	testing.expect(t, requested.pause && requested.state.reviewRequested)
	waiting := E.workflow_transition(r, requested.state, {action = "finish_review"}, {pending = 1}, &env)
	testing.expect(t, waiting.state.reviewRequested && !waiting.navigated)
	ready := E.workflow_transition(r, waiting.state, {action = "finish_review"}, {}, &env)
	testing.expect(t, !ready.state.reviewRequested && ready.navigated)
	testing.expect_value(t, ready.state.step, "review")
	other := fresh(&env)
	stale := E.workflow_transition(other, requested.state, {action = "finish_review"}, {}, &env)
	testing.expect(t, !stale.navigated && !stale.state.reviewRequested && !stale.state.correcting)
	testing.expect_value(t, stale.state.reviewer, "")
	testing.expect_value(t, stale.state.caseId, other.id)
	testing.expect_value(t, stale.state.step, "open")
	blocked := E.workflow_transition(r, state, {action = "navigate", target = "capture"}, {formProblem = true}, &env)
	testing.expect(t, blocked.error != "" && !blocked.navigated)
	blocked_advance := E.workflow_transition(r, state, {action = "advance"}, {formProblem = true}, &env)
	testing.expect(t, blocked_advance.error != "" && !blocked_advance.navigated)
	testing.expect_value(t, blocked_advance.state.selected, state.selected)
}

@(test) workflow_failed_edits_can_be_corrected_or_discarded :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	d := E.workflow_view(r, state).editor.decision
	d.note = strings.repeat("x", 2001)
	failed := E.workflow_transition(r, state, {action = "edit", decision = d}, {}, &env)
	testing.expect(t, failed.error != "" && !failed.changed)
	testing.expect_value(t, failed.control, "review-note")
	d.note = "Shortened"
	repaired := E.workflow_transition(r, state, {action = "edit", decision = d}, {formProblem = true, busy = true}, &env)
	updated, ok := repaired.record.?
	testing.expect(t, ok && repaired.error == "")
	testing.expect_value(t, updated.drafts[0].note, "Shortened")
	discarded := E.workflow_transition(updated, state, {action = "discard"}, {formProblem = true}, &env)
	clean, has_clean := discarded.record.?
	testing.expect(t, has_clean && discarded.error == "")
	testing.expect_value(t, len(clean.drafts), 0)
	testing.expect_value(t, len(updated.drafts), 1)
}

@(test) workflow_source_wording_and_structured_proposals_keep_their_contract :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env, capture("No coronary compression."))
	state := E.Workflow_State{caseId = r.id, selected = "7.05", step = "review", reviewer = "SR"}
	c := candidate(r, "7.05")
	view := E.workflow_view(r, state)
	testing.expect(t, view.editor.candidates[0].sourceWording)
	prepared := E.workflow_transition(r, state, {action = "wording", candidateId = c.id, decision = {reviewer = "SR"}}, {}, &env)
	updated, ok := prepared.record.?
	testing.expect(t, ok && prepared.changed)
	testing.expect_value(t, updated.drafts[0].value, c.snippet)
	testing.expect(t, strings.contains(prepared.view.editor.summary, "Source wording"))
	testing.expect(t, strings.contains(updated.drafts[0].note, E.SOURCE_WORDING_NOTE))
	testing.expect_value(t, prepared.view.confirmed, 0)
	shortened := E.workflow_transition(r, state, {action = "wording", candidateId = c.id, selection = E.Source_Selection{3, E.utf16_length(c.snippet)}}, {}, &env)
	testing.expect(t, shortened.error != "" && !shortened.changed)
}

@(test) workflow_filter_outcome_and_completion_are_derived_in_odin :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	filtered := E.workflow_transition(r, state, {action = "filter", target = "evidence"}, {}, &env)
	testing.expect_value(t, len(filtered.view.rows), 2)
	testing.expect_value(t, filtered.view.total, 32)
	d := E.workflow_view(r, state).editor.decision
	d.status, d.reviewer, d.note, d.code = "unknown", "SR", "Unavailable", "010"
	result := E.workflow_transition(r, state, {action = "outcome", decision = d}, {}, &env)
	updated, ok := result.record.?
	testing.expect(t, ok && result.error == "")
	testing.expect_value(t, updated.drafts[0].value, "")
	testing.expect_value(t, updated.drafts[0].code, "")
	for &field in updated.fields {field.status, field.reviewer, field.note = "unknown", "SR", "Synthetic incomplete source"}
	updated.drafts = nil
	complete := E.workflow_transition(updated, state, {action = "advance"}, {}, &env)
	testing.expect_value(t, complete.focus, "review-complete")
	testing.expect_value(t, complete.view.remaining, 0)
}

control_disabled :: proc(view: E.Controls_View, id: string) -> bool {
	for control in view.controls {if control.id == id {return control.disabled}}
	panic("Missing control")
}

@(test) workflow_export_and_pending_navigation_recheck_failed_edits :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	for host in ([]E.Workflow_Context{{formProblem = true}, {busy = true}, {processing = true}, {pending = 1}, {reading = true}}) {
		checked := E.workflow_transition(r, state, {action = "export_check"}, host, &env)
		testing.expect(t, checked.error != "" && !checked.changed)
		_, updated := checked.record.?
		testing.expect(t, !updated)
	}
	checked := E.workflow_transition(r, state, {action = "export_check"}, {}, &env)
	testing.expect_value(t, checked.error, "")
	testing.expect(t, !checked.changed)
	requested := E.workflow_transition(r, state, {action = "request_review"}, {busy = true}, &env)
	blocked := E.workflow_transition(r, requested.state, {action = "finish_review"}, {formProblem = true}, &env)
	testing.expect(t, blocked.state.reviewRequested && !blocked.navigated)
	testing.expect_value(t, blocked.state.selected, state.selected)
	recovered := E.workflow_transition(r, blocked.state, {action = "finish_review"}, {}, &env)
	testing.expect(t, recovered.navigated && !recovered.state.reviewRequested)
}

@(test) workflow_action_sequences_preserve_ownership_immutability_and_approval :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r, state := workflow_case(&env)
	actions := []string{"select", "edit", "outcome", "proposal", "defer", "discard", "wording", "attach", "approval_check", "approve", "navigate", "request_review", "finish_review", "filter", "corrections", "reviewer", "advance", "refresh", "export_check", "invalid"}
	fields := []string{"2.03", "2.03b", "7.05", "2.01"}
	seed: u64 = 20261210
	mutations, approvals, failures := 0, 0, 0
	for step in 0..<600 {
		seed = seed*48271%2147483647
		if step > 0 && step%71 == 0 {
			old := state
			r, state = workflow_case(&env)
			isolated := E.workflow_transition(r, old, {action = "refresh"}, {}, &env)
			testing.expect_value(t, isolated.state.caseId, r.id)
			testing.expect_value(t, isolated.state.reviewer, "")
			testing.expect(t, !isolated.state.reviewRequested && !isolated.state.correcting)
		}
		view := E.workflow_view(r, state)
		d := view.editor.decision
		if d.status == "" {d.status = "unreviewed"}
		d.reviewer = "SR"
		if step%7 == 0 {d.status, d.value, d.code, d.note = "unknown", "", "", "Synthetic unavailable information"}
		if step%11 == 0 {d.status, d.value = "accepted", "64.2 cm"}
		if step%13 == 0 {d.note = strings.repeat("x", 2001)}
		event := E.Workflow_Event{action = actions[int(seed%u64(len(actions)))], field = fields[step%len(fields)], decision = d, control = "value", open = step%2 == 0, advance = true}
		switch event.action {
		case "navigate": event.target = "capture" if step%3 == 0 else "review"
		case "filter": event.target = "needs" if step%3 == 0 else "evidence" if step%3 == 1 else "all"
		case "proposal":
			if len(view.editor.proposals) > 0 {
				proposal := view.editor.proposals[0]
				event.candidateId, event.value = proposal.candidateId, proposal.value
			} else {event.candidateId, event.value = "missing", "Invented value"}
		case "wording":
			if len(view.editor.candidates) > 0 {event.candidateId = view.editor.candidates[0].candidateId}
		case "attach": event.captureId, event.quote = r.captures[0].id, "Weight: 64.2 kg."
		}
		host := E.Workflow_Context{busy = step%19 == 0, reading = step%23 == 0, processing = step%29 == 0, pending = 1 if step%31 == 0 else 0, formProblem = step%17 == 0}
		before, before_fields := E.encode(r), E.encode(r.fields)
		result := E.workflow_transition(r, state, event, host, &env)
		testing.expect_value(t, E.encode(r), before)
		updated, has_record := result.record.?
		if result.error != "" {
			failures += 1
			testing.expect(t, !has_record && !result.changed && !result.navigated)
		} else if has_record {
			mutations += 1
			testing.expect(t, result.changed)
			testing.expect_value(t, E.check_case(updated), "")
			if event.action == "approve" {
				approvals += 1
				testing.expect_value(t, len(updated.history), len(r.history)+1)
				for field, i in r.fields {
					if field.field != state.selected {testing.expect_value(t, E.encode(updated.fields[i]), E.encode(field))}
				}
			} else if event.action != "attach" {
				testing.expect_value(t, E.encode(updated.fields), before_fields)
			}
			r = updated
		}
		state = result.state
		testing.expect_value(t, state.caseId, r.id)
		if step%60 == 0 {
			restored, err := E.restore_json(E.encode(r), dictionary(), &env)
			testing.expect_value(t, err, "")
			testing.expect_value(t, E.encode(restored.fields), E.encode(r.fields))
			testing.expect_value(t, E.encode(restored.drafts), E.encode(r.drafts))
		}
	}
	testing.expect(t, mutations > 20 && approvals > 0 && failures > 20)
}

@(test) workflow_controls_preserve_loading_collection_and_approval_boundaries :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	host := E.Controls_Host{hasCase = true, hasStream = true, hasRegion = true, confirmed = true, session = {mode = "reading"}}
	view := E.workflow_controls(host)
	testing.expect(t, control_disabled(view, "approve-next"))
	testing.expect(t, !control_disabled(view, "go-review"))
	testing.expect(t, view.sample)
	host.session.mode, host.session.pending, host.busy, host.reviewRequested = "paused", 1, true, true
	view = E.workflow_controls(host)
	testing.expect(t, control_disabled(view, "approve-next") && control_disabled(view, "go-review"))
	testing.expect(t, control_disabled(view, "save-session") && control_disabled(view, "restore"))
	host.session.pending, host.busy, host.reviewRequested = 0, false, false
	view = E.workflow_controls(host)
	testing.expect(t, !control_disabled(view, "approve-next") && !control_disabled(view, "save-session"))
	host.formProblem = true
	view = E.workflow_controls(host)
	testing.expect(t, control_disabled(view, "approve-next") && control_disabled(view, "export-csv"))
}
