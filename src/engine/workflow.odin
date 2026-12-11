package engine

import "core:fmt"
import "core:strings"

// Transient application state. This is not a saved-case schema and owns no
// browser objects. Every result belongs to the caller's allocator.
Workflow_State :: struct {
	caseId, selected, step, reviewer, filter: string,
	correcting, reviewerEditing, reviewRequested: bool,
}
Workflow_Context :: struct {busy, reading, processing, formProblem: bool, pending: int}
Workflow_Event :: struct {
	action, field, target, candidateId, value, control, captureId, quote: string,
	serialized, requestId: string,
	decision: Decision,
	selection: Maybe(Source_Selection) `json:"-"`,
	open, advance: bool,
}
Workflow_Row :: struct {field, name, value, status, className: string, hasEvidence, pending: bool}
Workflow_Proposal :: struct {candidateId, value: string}
Workflow_Candidate :: struct {candidateId: string, sourceWording: bool}
Workflow_Editor :: struct {
	field, name, heading, episodeContext, stateLabel, stateClass, position, saveHint, valueHelp, summary: string,
	decision: Decision,
	warnings: []string,
	proposals: []Workflow_Proposal,
	candidates: []Workflow_Candidate,
	pending, correcting, reviewerEntry, codeDetails, sourceWording, conflicting: bool,
	sourceId, sourceCandidateId: string,
	interpretation: Maybe(Interpretation_View),
}
Workflow_View :: struct {
	rows: []Workflow_Row,
	queue: []string,
	confirmed, unknown, notApplicable, remaining, pending, total: int,
	progress, guidance: string,
	editor: Workflow_Editor,
}
Workflow_Result :: struct {
	state: Workflow_State,
	view: Workflow_View,
	// Unchanged actions return null rather than retransferring case metadata.
	record: Maybe(Record),
	error, control, focus, notice: string,
	changed, pause, navigated: bool,
}

workflow_new :: proc(record: Record = {}) -> Workflow_State {
	return {caseId = record.id, step = "open", filter = "all"}
}

workflow_draft :: proc(record: Record, field: string) -> (Draft, bool) {
	for draft in record.drafts {
		if draft.field == field {return draft, true}
	}
	return {}, false
}

workflow_queue :: proc(record: Record) -> []string {
	with_evidence, without_evidence: []string
	model_fields := interpretation_field_ids(record)
	for field in record.fields {
		_, draft := workflow_draft(record, field.field)
		if field.status != "unreviewed" && !draft {continue}
		has_evidence := contains(model_fields, field.field)
		for candidate in record.candidates {
			if candidate.field == field.field {has_evidence = true; break}
		}
		if has_evidence {with_evidence = add(with_evidence, field.field)}
		else {without_evidence = add(without_evidence, field.field)}
	}
	return concat(with_evidence, without_evidence)
}

workflow_decision :: proc(record: Record, state: Workflow_State) -> Decision {
	index := field_index(record, state.selected)
	if index < 0 {return {status = "unreviewed"}}
	d := as_decision(record.fields[index])
	if draft, ok := workflow_draft(record, state.selected); ok {d = as_decision(draft)}
	if d.reviewer == "" {d.reviewer = state.reviewer}
	return d
}

workflow_status :: proc(status: string, pending: bool) -> (string, string) {
	if pending {return "Unconfirmed edit", "status-pill edited"}
	switch status {
	case "accepted": return "Confirmed", "status-pill confirmed"
	case "unknown": return "Unknown", "status-pill"
	case "not_applicable": return "Not applicable", "status-pill"
	}
	return "Needs review", "status-pill"
}

workflow_summary :: proc(d: Decision, status: string, pending, structured, source_available: bool) -> string {
	if d.status == "accepted" && trim(d.value) != "" {
		prefix := "Proposed value"
		if !structured && strings.contains(d.note, SOURCE_WORDING_NOTE) {prefix = "Source wording · free text"}
		else if status == "accepted" && !pending {prefix = "Reviewed value"}
		return fmt.aprintf("%s: %s", prefix, d.value)
	}
	if d.status == "unknown" {return "Unknown / insufficient information"}
	if d.status == "not_applicable" {return "Not applicable"}
	return "No value selected. Use the source wording or choose Change." if source_available else "No prepared value. Choose Change to enter a decision."
}

workflow_view :: proc(record: Record, state: Workflow_State) -> Workflow_View {
	view := Workflow_View{queue = workflow_queue(record), total = len(record.fields), pending = len(record.drafts)}
	model_fields := interpretation_field_ids(record)
	with_evidence := 0
	for field in record.fields {
		draft, pending := workflow_draft(record, field.field)
		has_evidence := contains(model_fields, field.field)
		for candidate in record.candidates {
			if candidate.field == field.field {has_evidence = true; break}
		}
		status, class := workflow_status(field.status, pending)
		value := draft.value if pending else field.value
		if !(state.filter == "evidence" && !has_evidence || state.filter == "needs" && !pending && field.status != "unreviewed") {
			view.rows = add(view.rows, Workflow_Row{field.field, field.name, value, status, class, has_evidence, pending || field.status == "unreviewed"})
		}
		if pending || field.status == "unreviewed" {
			if has_evidence {with_evidence += 1}
		} else {
			switch field.status {
			case "accepted": view.confirmed += 1
			case "unknown": view.unknown += 1
			case "not_applicable": view.notApplicable += 1
			}
		}
	}
	view.remaining = view.total-view.confirmed-view.unknown-view.notApplicable
	view.progress = fmt.aprintf("%d confirmed · %d unknown · %d not applicable · %d still need review", view.confirmed, view.unknown, view.notApplicable, view.remaining)
	if view.pending > 0 {view.progress = fmt.aprintf("%s (%d with unconfirmed edits)", view.progress, view.pending)}
	view.guidance = fmt.aprintf("%d fields with collected evidence await review. These come first; you can browse any field below.", with_evidence) if with_evidence > 0 else "No more fields with matched passages await review. Check the remaining fields: attach evidence the search missed, or record Unknown with a reason. A missing match does not mean an absent finding."
	index := field_index(record, state.selected)
	if index < 0 {return view}
	f := record.fields[index]
	_, pending := workflow_draft(record, state.selected)
	editor := Workflow_Editor{field = f.field, name = f.name, heading = fmt.aprintf("%s %s", f.field, f.name), decision = workflow_decision(record, state), pending = pending, correcting = state.correcting, warnings = field_warnings(record, state.selected)}
	editor.interpretation = interpretation_view(record, state.selected)
	editor.episodeContext = fmt.aprintf("Case %s · Target procedure %s. Check that this finding belongs to this procedure.", record.reference, record.procedureDate if record.procedureDate != "" else "date not specified")
	editor.stateLabel, editor.stateClass = workflow_status(f.status, pending)
	values: []string
	for candidate in record.candidates {
		if candidate.field != state.selected {continue}
		prepared := suggestions(state.selected, candidate)
		editor.candidates = add(editor.candidates, Workflow_Candidate{candidate.id, source_wording_eligible(state.selected, candidate) && len(prepared) == 0})
		for value in prepared {
			editor.proposals = add(editor.proposals, Workflow_Proposal{candidate.id, value})
			values = add(values, value)
		}
	}
	// Never pick an arbitrary document or resolve competing evidence by order.
	if !pending && f.status == "unreviewed" && editor.decision.value == "" && len(editor.decision.evidence) == 0 && len(editor.candidates) == 1 && len(editor.proposals) == 1 {
		editor.decision.status = "accepted"
		editor.decision.value = editor.proposals[0].value
		editor.decision.evidence = make([]string, 1)
		editor.decision.evidence[0] = editor.proposals[0].candidateId
	}
	editor.conflicting = len(unique(values)) > 1
	editor.reviewerEntry = state.reviewerEditing || trim(editor.decision.reviewer) == ""
	editor.codeDetails = contains([]string{"unknown", "not_applicable"}, editor.decision.status)
	editor.sourceWording = strings.contains(editor.decision.note, SOURCE_WORDING_NOTE)
	structured, source_available := false, false
	for proposal in editor.proposals {
		if contains(editor.decision.evidence, proposal.candidateId) && proposal.value == editor.decision.value {structured = true; break}
	}
	for candidate in editor.candidates {if candidate.sourceWording {source_available = true; break}}
	editor.summary = workflow_summary(editor.decision, f.status, pending, structured, source_available)
	editor.saveHint = "Unapproved draft. Approve to include it in the spreadsheet." if pending else "Approved. Save the case to keep its evidence." if f.status == "accepted" else "Awaiting your field approval."
	editor.valueHelp = "Suggestions are copied from the source; confirm only after checking the image."
	switch f.field {
	case "2.03": editor.valueHelp = "Enter a positive weight in kg, for example 64.2 kg."
	case "2.03b": editor.valueHelp = "Enter a positive height in cm or m, for example 172 cm."
	case "5.04": editor.valueHelp = "Check the device identity and enter its size in mm from the image. Other measurements may describe vessels or catheters."
	}
	editor.position = "Previously reviewed field · You can inspect or change your decision"
	for id, i in view.queue {
		if id == state.selected {
			editor.position = fmt.aprintf("Field %d of %d awaiting review · %s", i+1, len(view.queue), "Collected evidence below" if len(editor.candidates) > 0 else "No matched passage; inspect available sources")
			break
		}
	}
	for candidate in record.candidates {
		if candidate.field != state.selected {continue}
		if len(candidate.captureIds) == 0 {continue}
		if editor.sourceId == "" || contains(editor.decision.evidence, candidate.id) {
			editor.sourceId, editor.sourceCandidateId = candidate.captureIds[0], candidate.id
			if contains(editor.decision.evidence, candidate.id) {break}
		}
	}
	if editor.sourceId == "" && len(record.captures) > 0 {editor.sourceId = record.captures[0].id}
	view.editor = editor
	return view
}

workflow_advance :: proc(record: Record, state: ^Workflow_State) -> (string, bool) {
	queue := workflow_queue(record)
	if len(queue) == 0 {return "review-complete", false}
	index := -1
	for id, i in queue {if id == state.selected {index = i; break}}
	next := queue[(index+1)%len(queue)]
	if next == state.selected {return "", false}
	state.selected, state.correcting, state.reviewerEditing = next, false, false
	return "field-heading", true
}

workflow_decisions_equal :: proc(a, b: Decision) -> bool {
	if a.status != b.status || a.value != b.value || a.code != b.code || a.reviewer != b.reviewer || a.note != b.note || len(a.evidence) != len(b.evidence) {return false}
	for id in a.evidence {if !contains(b.evidence, id) {return false}}
	return true
}

workflow_retain :: proc(record: Record, field: string, d: Decision) -> (Record, string) {
	if err := validate_decision(record, field, d, false); err != "" {return {}, err}
	index := field_index(record, field)
	if !workflow_decisions_equal(d, as_decision(record.fields[index])) {return save_draft(record, field, d)}
	result := record
	result.drafts = nil
	for draft in record.drafts {if draft.field != field {result.drafts = add(result.drafts, draft)}}
	return result, ""
}

workflow_transition :: proc(current: Record, previous: Workflow_State, event: Workflow_Event, host: Workflow_Context, env: ^Environment) -> Workflow_Result {
	state := previous
	// A case binding is mandatory. Old initials, pending navigation and editor
	// state must never cross case boundaries, even if a caller passes stale state.
	if state.caseId != current.id {state = workflow_new(current)}
	if state.step == "" {state.step = "open"}
	result := Workflow_Result{state = state}
	record := current
	mutated := false
	err, control: string
	waiting := host.busy || host.processing || host.pending > 0
	switch event.action {
	case "reset":
		result.state = workflow_new(current)
	case "refresh":
		if field_index(record, result.state.selected) < 0 && len(record.fields) > 0 {
			queue := workflow_queue(record)
			result.state.selected = queue[0] if len(queue) > 0 else record.fields[0].field
		}
	case "restore":
		result.state = workflow_new(current)
		queue := workflow_queue(record)
		if len(record.drafts) > 0 {result.state.selected = record.drafts[0].field}
		else if len(queue) > 0 {result.state.selected = queue[0]}
		else if len(record.candidates) > 0 {result.state.selected = record.candidates[0].field}
		else if len(record.fields) > 0 {result.state.selected = record.fields[0].field}
	case "captured":
		if result.state.selected == "" {
			for candidate in record.candidates {
				if contains(candidate.captureIds, event.captureId) {result.state.selected = candidate.field; break}
			}
		}
	case "filter":
		if !contains([]string{"all", "evidence", "needs"}, event.target) {err = "Unknown field filter."}
		else {result.state.filter = event.target}
	case "select":
		if host.formProblem {err = "Shorten the current edit or discard it before changing field."}
		else if field_index(record, event.field) < 0 {err = "Unknown field."}
		else {
			if result.state.selected != event.field {result.state.correcting, result.state.reviewerEditing = false, false}
			result.state.selected, result.focus = event.field, "field-heading"
		}
	case "navigate":
		if !contains([]string{"open", "capture", "review"}, event.target) {err = "Unknown workflow step."}
		else if host.formProblem && event.target != "review" {err = "Shorten the current edit or discard it before leaving this field."}
		else if event.target != "open" && record.id == "" {err, control = "Open a case first.", "reference"}
		else {
			result.pause = event.target == "review"
			if result.pause && waiting {err = "Collection is paused. Wait for pending screenshots, then choose Continue to review again."}
			else {
				result.state.step = event.target
				result.navigated = true
				if event.target != "review" {result.state.reviewRequested = false}
				result.focus = fmt.aprintf("%s-heading", "case" if event.target == "open" else event.target)
			}
		}
	case "request_review":
		if record.id == "" {err, control = "Open a case first.", "reference"}
		else if host.formProblem {err = "Shorten the current edit or discard it before reviewing."}
		else {result.state.reviewRequested, result.pause = true, true}
	case "cancel_review": result.state.reviewRequested = false
	case "finish_review":
		if result.state.reviewRequested && !waiting && !host.reading && !host.formProblem {
			result.state.reviewRequested = false
			result.state.step = "review"
			queue := workflow_queue(record)
			if len(queue) > 0 {result.state.selected = queue[0]}
			result.navigated, result.focus = true, "review-heading"
			gaps := 0
			for h in record.history {if value_string(object(h)["action"]) == "collection_gap" {gaps += 1}}
			result.notice = fmt.aprintf("Review is ready with %d recorded collection interruptions. Use Collect evidence to inspect and revisit the affected views.", gaps) if gaps > 0 else "Collected evidence is ready. Check the sources before confirming values."
		}
	case "corrections": result.state.correcting = event.open
	case "reviewer": result.state.reviewerEditing = event.open
	case "export_check":
		if record.id == "" {err, control = "Open a case first.", "reference"}
		else if host.formProblem {err = "The current edit is not retained. Shorten or discard it before exporting."}
		else if waiting || host.reading {err = "Wait for pending screenshots before exporting."}
	case "advance":
		if host.formProblem {err = "Shorten the current edit or discard it before changing field."}
		else {result.focus, result.navigated = workflow_advance(record, &result.state)}
	case "interpretation_import", "interpretation_export":
		if state.step != "review" || record.id == "" || host.busy || waiting || host.reading || host.formProblem {err = "Open paused Review and finish pending reads/edits before interpretation."; break}
		if event.action == "interpretation_import" {
			record, err = interpretation_import(current, event.serialized, env)
			mutated = err == ""
			result.notice = "Local model proposals imported. No decision or draft was approved. Inspect each field and its sources."
		} else {
			_, err = interpretation_request(record)
		}
	case "edit", "outcome", "proposal", "defer", "discard", "wording", "model_proposal", "attach", "approval_check", "approve":
		field := result.state.selected
		if field_index(record, field) < 0 {err = "Unknown field."; break}
		if !contains([]string{"edit", "outcome", "discard"}, event.action) && host.formProblem {err = "Shorten the current edit or discard it before confirming."; break}
		if event.action != "discard" && (state.step != "review" || host.reading || host.processing || host.pending > 0) {err = "Open Review and finish pending reads before approving a field."; break}
		// An edit during asynchronous source verification must be retained. Its
		// new case/state revision invalidates the approval already in progress.
		if host.busy && !contains([]string{"edit", "outcome", "discard"}, event.action) {err = "Wait for the screenshot to finish."; break}
		d := event.decision
		switch event.action {
		case "edit", "outcome", "defer":
			if event.action == "edit" && event.control == "value" && d.status == "unreviewed" && trim(d.value) != "" {d.status = "accepted"}
			if event.action == "outcome" && contains([]string{"unknown", "not_applicable"}, d.status) {d.value, d.code = "", ""}
			record, err = workflow_retain(current, field, d)
			mutated = err == ""
			if mutated {result.state.reviewer = d.reviewer}
			if event.control == "reviewer" {result.state.reviewerEditing = true}
			if event.action == "defer" && err == "" {
				result.focus, result.navigated = workflow_advance(record, &result.state)
				result.notice = "Field deferred. Its unfinished decision is kept; no approval was recorded."
			}
		case "proposal":
			index := candidate_index(record, event.candidateId)
			if index < 0 || record.candidates[index].field != field || !contains(suggestions(field, record.candidates[index]), event.value) {err = "Select a prepared value belonging to this field and case."; break}
			d = workflow_decision(record, result.state)
			if event.decision.status != "" {
				if problem := decision_problem(record, field, event.decision, false); problem.message != "" {err, control = problem.message, problem.control; break}
				d = event.decision
			}
			d.status, d.value, d.code, d.evidence = "accepted", event.value, "", []string{event.candidateId}
			note, _ := strings.replace_all(d.note, SOURCE_WORDING_NOTE, "")
			d.note = trim(note)
			record, err = workflow_retain(current, field, d)
			mutated = err == ""
			if mutated {result.state.reviewer = d.reviewer}
			result.notice = "Proposal selected. Check its source, then Approve this field or Defer. No approval has been recorded."
		case "discard":
			record.drafts = nil
			for draft in current.drafts {if draft.field != field {record.drafts = add(record.drafts, draft)}}
			mutated = true
			result.notice = "Unconfirmed edit discarded. The earlier field decision is shown."
		case "wording":
			record, err = prepare_source_wording(current, field, event.candidateId, event.selection, event.decision.reviewer)
			mutated = err == ""
			if mutated {result.state.reviewer, result.state.correcting = event.decision.reviewer, false}
			result.focus, result.notice = "proposal-summary", "Source wording prepared as an unapproved draft. Check it before approving."
		case "model_proposal":
			proposal, exists := interpretation_view(current, field).?
			if !exists || event.field != field || event.target != proposal.proposalId {err = "This model proposal belongs to an earlier field or interpretation. Check the current proposal again."; break}
			record, err = interpretation_prepare(current, field, event.requestId, event.decision.reviewer, env)
			mutated = err == ""
			result.focus, result.notice = "proposal-summary", "Model finding prepared as an unapproved draft. Check every linked source and claim before approving this field."
		case "attach":
			attached, attach_err := attach_evidence(current, field, event.captureId, event.quote, env)
			if attach_err != "" {err, control = attach_err, "manual-quote"; break}
			d = workflow_decision(current, result.state)
			d.evidence = unique(add(d.evidence, attached.candidateId))
			record, err = save_draft(attached.record, field, d)
			mutated = err == ""
			result.notice = "Source attached manually. Check the original image, enter the value, then confirm this field."
		case "approval_check", "approve":
			if d.status == "unreviewed" {err, control = "Choose a value to approve, Unknown or Not applicable.", "decision"; break}
			problem := decision_problem(record, field, d, true)
			err, control = problem.message, problem.control
			if err != "" {break}
			if event.action == "approval_check" {break}
			record, err = review_field(current, field, d, env)
			mutated = err == ""
			if mutated {
				result.state.reviewer, result.state.correcting, result.state.reviewerEditing = d.reviewer, false, false
				if event.advance {result.focus, result.navigated = workflow_advance(record, &result.state)}
				name := current.fields[field_index(current, field)].name
				result.notice = fmt.aprintf("%s %s: your explicit approval was recorded. %s", field, name, "Next field ready; check its evidence before approving." if result.navigated else "Save the case to keep this decision and its evidence.")
			}
		}
		if err != "" && control == "" {control = decision_problem(current, field, d, false).control}
	case: err = "Unknown workflow action."
	}
	if err != "" {
		result.state = state
		result.error, result.control = err, control
		result.focus, result.notice, result.changed, result.navigated = "", "", false, false
		record = current
	} else if mutated {
		result.record, result.changed = record, true
	}
	if result.state.step == "review" && field_index(record, result.state.selected) < 0 && len(record.fields) > 0 {
		queue := workflow_queue(record)
		result.state.selected = queue[0] if len(queue) > 0 else record.fields[0].field
	}
	result.view = workflow_view(record, result.state)
	return result
}
