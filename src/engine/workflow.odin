package engine

import "core:fmt"
import "core:slice"
import "core:strings"

// Transient application state. This is not a saved-case schema and owns no
// browser objects. Every result belongs to the caller's allocator.
Workflow_State :: struct {
	caseId, selected, step, reviewer, filter: string,
	deferred: []string,
	preferredCandidate, preferredCapture: string,
	checkpoint: bool,
	correcting, reviewerEditing, reviewRequested: bool,
}
Workflow_Context :: struct {busy, reading, processing, formProblem, unreadImage: bool, pending: int}
Workflow_Event :: struct {
	action, field, target, candidateId, value, control, captureId, quote: string,
	serialized, requestId: string,
	decision: Decision,
	size: Size_Entry,
	hasSize: bool,
	selection: Maybe(Source_Selection) `json:"-"`,
	open, advance, sourceChecked: bool,
}
Workflow_Row :: struct {field, name, value, status, className: string, hasEvidence, pending: bool}
Workflow_Proposal :: struct {candidateId, value: string}
Workflow_Candidate :: struct {candidateId, date: string, sourceWording, outside: bool}
Workflow_Editor :: struct {
	field, name, heading, episodeContext, stateLabel, stateClass, position, saveHint, valueHelp, summary: string,
	earlierEntry, sizeLabel: string,
	size: Size_Entry,
	decision: Decision,
	warnings: []string,
	proposals: []Workflow_Proposal,
	candidates: []Workflow_Candidate,
	pending, correcting, reviewerEntry, sourceWording, conflicting: bool,
	choosing, needsReason, confirmSwitch, canSummarize: bool,
	approvalLabel, noteLabel, discrepancy, sizeCheck: string,
	evidenceAction, evidenceTarget, evidenceHelp: string,
	unknownReason: string,
	sourceId, sourceCandidateId, checkCapture, checkCandidate: string,
	canSearch: bool,
	interpretation: Maybe(Interpretation_View),
}
Review_Item :: struct {field, name: string}
Review_Group :: struct {name: string, items: []Review_Item}
Workflow_View :: struct {
	groups: []Review_Group,
	rows: []Workflow_Row,
	queue: []string,
	confirmed, unknown, notApplicable, remaining, pending, total: int,
	progress, guidance, outstanding: string,
	editor: Workflow_Editor,
}
Workflow_Result :: struct {
	state: Workflow_State,
	hits: []Source_Hit,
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

// Each outstanding field appears once, even when a draft also has evidence.
// Deferral changes the current pass only. A new capture starts a fresh pass.
Review_Work :: struct {
	groups: []Review_Group,
	queue: []string,
	linked: map[string]bool,
}

review_work :: proc(record: Record, deferred: []string = nil) -> Review_Work {
	work := Review_Work{linked = make(map[string]bool)}
	for id in interpretation_field_ids(record) {work.linked[id] = true}
	for c in record.candidates {work.linked[c.field] = true}
	names := [?]string{"With evidence", "Drafts", "No linked evidence", "Deferred"}
	work.groups = make([]Review_Group, len(names))
	for name, i in names {work.groups[i].name = name}
	for f in record.fields {
		_, draft := workflow_draft(record, f.field)
		if f.status != "unreviewed" && !draft {continue}
		group := &work.groups[0]
		switch {
		case contains(deferred, f.field): group = &work.groups[3]
		case draft: group = &work.groups[1]
		case !work.linked[f.field]: group = &work.groups[2]
		}
		group.items = add(group.items, Review_Item{f.field, f.name})
	}
	queue := make([dynamic]string, 0, len(record.fields))
	for group in work.groups {
		for item in group.items {append(&queue, item.field)}
	}
	work.queue = queue[:]
	return work
}

workflow_queue :: proc(record: Record) -> []string {
	return review_work(record).queue
}

unknown_reason :: proc(record: Record, field: Field, linked, pending: bool, d: Decision) -> string {
	if linked || len(record.captures) == 0 || field.status != "unreviewed" || field.reviewedAt != "" ||
	   !(d.status == "unreviewed" || d.status == "unknown") || d.note != "" || d.code != "" || d.value != "" || len(d.evidence) != 0 {return ""}
	if pending && d.status == "unreviewed" && d.reviewer == "" {return ""}
	return fmt.aprintf("The available records do not establish %s.", field.name)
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

workflow_summary :: proc(d: Decision, status: string, pending, structured: bool) -> string {
	if d.status == "accepted" && trim(d.value) != "" {
		prefix := "Proposed value"
		if !structured && strings.contains(d.note, SOURCE_WORDING_NOTE) {prefix = "Source wording · free text"}
		else if status == "accepted" && !pending {prefix = "Reviewed value"}
		return fmt.aprintf("%s: %s", prefix, d.value)
	}
	if d.status == "unknown" {return "Unknown / insufficient information"}
	if d.status == "not_applicable" {return "Not applicable"}
	if d.status == "unreviewed" && trim(d.value) != "" {return fmt.aprintf("Earlier value: %s. Check the new evidence.", d.value)}
	return ""
}

workflow_view :: proc(record: Record, state: Workflow_State) -> Workflow_View {
	work := review_work(record, state.deferred)
	view := Workflow_View{
		queue = work.queue,
		groups = work.groups,
		total = len(record.fields),
		pending = len(record.drafts),
	}
	workflow_rows(record, state, work, &view)
	if state.step == "finish" {return view}
	view.guidance = "Choose a group to jump to a field. Deferred work stays open until you revisit it."
	if len(work.groups[0].items) == 0 && len(work.groups[1].items) == 0 {
		view.guidance = "Check the remaining fields manually or save and return later. Unreviewed fields stay blank in the draft CSV. A missing match does not mean absence."
	}
	view.editor = workflow_editor(record, state, work)
	return view
}

// The review table can show drafts. The transfer summary must contain every
// field regardless of filters and suppress all unresolved values.
workflow_rows :: proc(record: Record, state: Workflow_State, work: Review_Work, view: ^Workflow_View) {
	finishing := state.step == "finish"
	rows := make([dynamic]Workflow_Row, 0, len(record.fields))
	priority, unmatched: [dynamic]Workflow_Row
	unlinked := 0
	for field in record.fields {
		id := field.field
		draft, pending := workflow_draft(record, id)
		open := pending || field.status == "unreviewed"
		linked := work.linked[id]
		if !open {
			switch field.status {
			case "accepted": view.confirmed += 1
			case "unknown": view.unknown += 1
			case "not_applicable": view.notApplicable += 1
			}
		}
		if !finishing && (state.filter == "evidence" && !linked || state.filter == "needs" && !open) {
			continue
		}

		status, class := workflow_status(field.status, pending)
		row := Workflow_Row{id, field.name, field.value, status, class, linked, open}
		if !finishing {
			if pending {row.value = draft.value}
		} else if open {
			row.value = ""
			deferred := contains(state.deferred, id)
			if deferred {row.status = fmt.aprintf("Deferred · %s", row.status)}
			if !linked {
				unlinked += 1
				row.status = fmt.aprintf("%s · No linked evidence", row.status)
				if !pending && !deferred {
					append(&unmatched, row)
					continue
				}
			} else if _, conflict := field_assessment(record, id); conflict {
				row.className = "status-pill edited"
				row.status = fmt.aprintf("%s · Check conflicting evidence", row.status)
				append(&priority, row)
				continue
			}
		} else if field.status != "accepted" {
			row.value = field.note
		} else if field.code != "" {
			row.value = fmt.aprintf("%s · Code %s", field.value, field.code)
		}
		append(&rows, row)
	}

	reviewed := view.confirmed + view.unknown + view.notApplicable
	view.remaining = view.total - reviewed
	view.progress = fmt.aprintf(
		"%d of %d reviewed · %d confirmed · %d unknown · %d not applicable",
		reviewed, view.total, view.confirmed, view.unknown, view.notApplicable,
	)
	view.rows = rows[:]
	if finishing {
		append(&rows, ..unmatched[:])
		view.rows = concat(priority[:], rows[:])
		view.outstanding = fmt.aprintf(
			"%d still open · %d possible conflict%s · %d deferred · %d without linked evidence · %d draft%s. Counts can overlap.",
			view.remaining, len(priority), "" if len(priority) == 1 else "s", len(work.groups[3].items),
			unlinked, view.pending, "" if view.pending == 1 else "s",
		)
	}
}

// Keep a withdrawn draft available for comparison, outside the active inputs.
earlier_entry :: proc(record: Record, field: string) -> string {
	for i := len(record.history)-1; i >= 0; i -= 1 {
		event := object(record.history[i])
		if value_string(event["field"]) != field {continue}
		switch value_string(event["action"]) {
		case "field_reviewed": return ""
		case "entry_withdrawn":
			before := object(event["before"])
			if !has_strings(before, []string{"value", "code", "note"}) {return ""}
			text := value_string(before["value"])
			if code := value_string(before["code"]); code != "" {text = fmt.aprintf("%s\nCode %s", text, code)}
			if note := value_string(before["note"]); note != "" {text = fmt.aprintf("%s\n%s", text, note)}
			return text
		}
	}
	return ""
}

workflow_editor :: proc(record: Record, state: Workflow_State, work: Review_Work) -> Workflow_Editor {
	index := field_index(record, state.selected)
	if index < 0 {return {}}
	f := record.fields[index]
	_, pending := workflow_draft(record, state.selected)
	editor := Workflow_Editor{
		field = f.field,
		name = f.name,
		heading = fmt.aprintf("%s %s", f.field, f.name),
		decision = workflow_decision(record, state),
		pending = pending,
		warnings = field_warnings(record, state.selected),
	}
	if pending {editor.earlierEntry = earlier_entry(record, f.field)}
	editor.interpretation = interpretation_view(record, state.selected)
	editor.unknownReason = unknown_reason(record, f, work.linked[f.field] || editor.interpretation != nil, pending, editor.decision)
	scope, _ := scope_from(record)
	editor.episodeContext = fmt.aprintf("Case %s · %s. Check event dates against the target.", record.reference, scope_heading(scope, record.procedureDate))
	outside := false
	editor.stateLabel, editor.stateClass = workflow_status(f.status, pending)
	candidates: [dynamic]Workflow_Candidate
	proposals: [dynamic]Workflow_Proposal
	first_key := ""
	for candidate in record.candidates {
		if candidate.field != state.selected {continue}
		prepared := suggestions(state.selected, candidate)
		external_date := outside_scope(scope, candidate.documentDate)
		outside = outside || external_date
		append(&candidates, Workflow_Candidate{
			candidate.id, candidate.documentDate,
			source_wording_eligible(state.selected, candidate) && len(prepared) == 0, external_date,
		})
		for value in prepared {
			key := proposal_key(state.selected, value)
			if len(proposals) == 0 {first_key = key}
			else if first_key != key {editor.conflicting = true}
			append(&proposals, Workflow_Proposal{candidate.id, value})
		}
	}
	editor.candidates = candidates[:]
	editor.proposals = proposals[:]
	slice.sort_by(editor.candidates, proc(a, b: Workflow_Candidate) -> bool {
		return a.date != "" && (b.date == "" || a.date < b.date)
	})
	if outside {
		editor.warnings = add(editor.warnings, "Some documents fall outside the review period. Check their event dates and whether they supply relevant history.")
	}
	// Never pick an arbitrary document or resolve competing evidence by order.
	if !outside && !pending && f.reviewedAt == "" && f.status == "unreviewed" && editor.decision.value == "" && len(editor.decision.evidence) == 0 && len(editor.candidates) == 1 && len(editor.proposals) == 1 {
		editor.decision.status = "accepted"
		editor.decision.value = editor.proposals[0].value
		editor.decision.evidence = make([]string, 1)
		editor.decision.evidence[0] = editor.proposals[0].candidateId
	}
	editor.reviewerEntry = state.reviewerEditing || trim(editor.decision.reviewer) == ""
	d := editor.decision
	if size_field(f.field) {
		editor.sizeLabel = "Device name" if f.field == "5.04" else "Vessel or defect name"
		editor.size = size_entry(d.value)
	}
	editor.choosing = d.status == "unreviewed"
	if d.status == "accepted" && len(d.evidence) == 0 {
		switch {
		case len(editor.candidates) > 0:
			editor.evidenceAction, editor.evidenceTarget = "Choose a passage", "candidates"
			editor.evidenceHelp = "Tick Keep as evidence on the passage that supports your value."
		case len(record.captures) > 0:
			editor.evidenceAction, editor.evidenceTarget = "Link a screenshot passage", "manual-source-text"
			editor.evidenceHelp = "Find your value in the screenshots, then link the sentence that supports it."
		case:
			editor.evidenceAction, editor.evidenceTarget = "Collect a screenshot", "add-more"
			editor.evidenceHelp = "Capture the record showing this value, or defer this field."
		}
	}
	editor.needsReason = d.status == "unknown" || d.status == "not_applicable"
	editor.canSummarize = !editor.choosing && trim(d.note if editor.needsReason else d.value) != ""
	incomplete_size := editor.sizeLabel != "" && d.status == "accepted" && !valid_size_value(d.value)
	if incomplete_size {editor.canSummarize = false}
	editor.correcting = state.correcting || !editor.canSummarize
	editor.confirmSwitch = pending && (d.note != "" || d.value != "" || d.code != "")
	editor.approvalLabel, editor.noteLabel = "Approve & next", "Decision note (optional)"
	switch d.status {
	case "unknown":
		editor.approvalLabel, editor.noteLabel = "Approve Unknown & next", "Why is the information insufficient? (required)"
	case "not_applicable":
		editor.approvalLabel, editor.noteLabel = "Approve Not applicable & next", "Why does this field not apply? (required)"
	}
	if !incomplete_size {
		editor.discrepancy, editor.checkCandidate = source_discrepancy(record, f.field, d)
	}
	if !incomplete_size && size_check_required(f.field, d) {
		editor.sizeCheck = "I checked the device or structure and its size against the original image."
		if editor.checkCandidate == "" {editor.checkCandidate = d.evidence[0]}
	}
	editor.canSearch = !incomplete_size && d.status == "accepted" && trim(d.value) != "" &&
		len(record.captures) > 0 && editor.evidenceTarget != "manual-source-text" &&
		(state.correcting || editor.discrepancy != "" || len(d.evidence) == 0)
	if editor.discrepancy != "" {
		editor.noteLabel = "How does the original support your correction? (required)"
		if size_field(f.field) {editor.noteLabel = "Which measurement supports this entry? (required)"}
	}
	editor.sourceWording = strings.contains(editor.decision.note, SOURCE_WORDING_NOTE)
	structured := false
	for proposal in editor.proposals {
		if contains(editor.decision.evidence, proposal.candidateId) && proposal.value == editor.decision.value {structured = true; break}
	}
	editor.summary = workflow_summary(d, f.status, pending, structured)
	if editor.evidenceTarget != "" && trim(d.value) != "" {
		editor.saveHint = "Your value is kept as a draft. Link its source before approving."
	} else if editor.choosing {
		editor.saveHint = "Still checking? Defer leaves this field open."
	} else if pending {
		editor.saveHint = "Draft only. Check before approving."
	} else if f.status != "unreviewed" {
		editor.saveHint = "Approved. Save the case to keep your work."
	}
	editor.valueHelp = "Enter the value as documented in the original."
	switch f.field {
	case "2.03": editor.valueHelp = "Enter a positive weight in kg, for example 64.2 kg."
	case "2.03b": editor.valueHelp = "Enter a positive height in cm or m, for example 172 cm."
	case "7.01", "5.04": editor.valueHelp = "Enter one number, for example 4.5. Check what was measured against the original image."
	}
	editor.position = "Previously reviewed field · You can inspect or change your decision"
	for group in work.groups {
		for item, i in group.items {
			if item.field == state.selected {
				editor.position = fmt.aprintf("%s · %d of %d awaiting review", group.name, i+1, len(group.items))
				break
			}
		}
	}
	workflow_sources(record, state, &editor)
	return editor
}

// Use the linked source in preference to the first candidate. A manual link
// may refer to a later screenshot contributing to the same passage.
workflow_sources :: proc(record: Record, state: Workflow_State, editor: ^Workflow_Editor) {
	for candidate in record.candidates {
		if candidate.field != state.selected {continue}
		if len(candidate.captureIds) == 0 {continue}
		if editor.sourceId == "" || contains(editor.decision.evidence, candidate.id) {
			editor.sourceId, editor.sourceCandidateId = candidate.captureIds[0], candidate.id
			if contains(editor.decision.evidence, candidate.id) {break}
		}
	}
	if i := candidate_index(record, state.preferredCandidate); i >= 0 {
		c := record.candidates[i]
		if c.field == state.selected && contains(editor.decision.evidence, c.id) && contains(c.captureIds, state.preferredCapture) {
			editor.sourceId, editor.sourceCandidateId = state.preferredCapture, c.id
		}
	}
	if i := candidate_index(record, editor.checkCandidate); i >= 0 && len(record.candidates[i].captureIds) > 0 {
		editor.checkCapture = editor.sourceId if editor.sourceCandidateId == editor.checkCandidate else record.candidates[i].captureIds[0]
	}
	if editor.sourceId == "" && len(record.captures) > 0 {editor.sourceId = record.captures[0].id}
}

workflow_advance :: proc(record: Record, state: ^Workflow_State) -> (string, bool) {
	queue := review_work(record, state.deferred).queue
	if len(queue) == 0 {return "review-complete", false}
	index := -1
	for id, i in queue {if id == state.selected {index = i; break}}
	next := queue[(index+1)%len(queue)]
	if contains(state.deferred, state.selected) && !contains(state.deferred, queue[0]) {next = queue[0]}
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
	result.drafts = update_drafts(record.drafts, field)
	return result, ""
}

withdraw_entry :: proc(current: Record, field: string, original: Decision, env: ^Environment) -> Record {
	if original.status != "unreviewed" || original.value == "" {return current}
	record := current
	record.history = add(current.history, as_value(struct {
		at, action, field: string,
		before: Decision,
	}{env.stamp, "entry_withdrawn", field, original}))
	return record
}

workflow_edit :: proc(current: Record, event: Workflow_Event, result: ^Workflow_Result, env: ^Environment) -> (Record, bool, string) {
	state := result.state
	field := state.selected
	d := event.decision
	record := current
	mutated := false
	err: string
	if event.action == "edit" && event.control == "value" && d.status == "unreviewed" && trim(d.value) != "" {d.status = "accepted"}
	original := workflow_decision(current, state)
	if event.candidateId != "" {
		if i := candidate_index(current, event.candidateId); i >= 0 && contains(d.evidence, event.candidateId) && len(current.candidates[i].captureIds) > 0 {
			result.state.preferredCandidate = event.candidateId
			result.state.preferredCapture = current.candidates[i].captureIds[0]
		}
	}
	if event.action == "outcome" {
		// Selecting the manual route is not a choice of the previous value.
		record = withdraw_entry(current, field, original, env)
		d.value, d.code, d.note = "", "", ""
		result.state.correcting = true
	}
	// Reused initials alone are not an edit to an untouched field.
	if event.action != "defer" || !workflow_decisions_equal(original, d) {
		record, err = workflow_retain(record, field, d)
		mutated = err == ""
	}
	if mutated {result.state.reviewer = d.reviewer}
	if event.control == "reviewer" {result.state.reviewerEditing = true}
	if contains([]string{"value", "size-name", "size-amount", "review-note"}, event.control) {result.state.correcting = true}
	if event.action == "defer" && err == "" {
		if !contains(state.deferred, field) {result.state.deferred = add(state.deferred, field)}
		result.focus, result.navigated = workflow_advance(record, &result.state)
		result.notice = "Field deferred. Its unfinished decision is kept; no approval was recorded."
	}
	return record, mutated, err
}

workflow_attach :: proc(current: Record, event: Workflow_Event, result: ^Workflow_Result, env: ^Environment) -> (Record, string, string) {
	field := result.state.selected
	quote := event.quote
	if selection, selected := event.selection.?; selected {
		err: string
		quote, err = selected_passage(current, event.captureId, selection)
		if err != "" {return {}, err, "manual-source-text"}
	}
	attached, problem := attach_evidence(current, field, event.captureId, quote, env)
	if problem != "" {return {}, problem, "manual-source-text"}

	d := workflow_editor(current, result.state, review_work(current, result.state.deferred)).decision
	d.evidence = add_unique(d.evidence, attached.candidateId)
	if len(attached.record.candidates) > len(current.candidates) && d.status == "accepted" {
		if _, conflict := field_assessment(attached.record, field); conflict {d.status = "unreviewed"}
	}
	record, err := save_draft(attached.record, field, d)
	if err != "" {return {}, err, ""}
	result.state.preferredCandidate, result.state.preferredCapture = attached.candidateId, event.captureId
	result.focus = fmt.aprintf("quote-%s", attached.candidateId)
	result.notice = "Passage linked. Check it against the original screenshot before approving."
	if d.status == "accepted" && trim(d.value) != "" {
		result.notice = "Passage linked. Your value is unchanged. Check both before approving."
	} else if d.status == "unreviewed" && trim(d.value) != "" {
		result.notice = "Passage linked. Check the conflicting evidence and choose the value again."
	}
	return record, "", ""
}

workflow_approve :: proc(current: Record, event: Workflow_Event, result: ^Workflow_Result, env: ^Environment) -> (Record, string, string) {
	field := result.state.selected
	d := event.decision
	problem := approval_problem(current, field, d, event.sourceChecked)
	if problem.message != "" || event.action == "approval_check" {return current, problem.message, problem.control}

	record, err := record_approval(current, field, d, env, event.sourceChecked)
	if err != "" {return {}, err, ""}
	result.state.reviewer, result.state.correcting, result.state.reviewerEditing = d.reviewer, false, false
	remaining: [dynamic]string
	for id in result.state.deferred {if id != field {append(&remaining, id)}}
	result.state.deferred = remaining[:]
	if event.advance {result.focus, result.navigated = workflow_advance(record, &result.state)}
	name := current.fields[field_index(current, field)].name
	next := "Next field ready. Check its evidence before approving." if result.navigated else "Save the case to keep your work."
	result.notice = fmt.aprintf("%s %s received your explicit approval. %s", field, name, next)
	return record, "", ""
}

review_ready_notice :: proc(record: Record) -> string {
	gaps := 0
	for h in record.history {if value_string(object(h)["action"]) == "collection_gap" {gaps += 1}}
	if gaps > 0 {
		return fmt.aprintf("Review is ready. Collection interruptions: %d. Use Read records to inspect and revisit the affected views.", gaps)
	}
	return "Review is ready. Check each value against the original before approving."
}

workflow_transition :: proc(current: Record, previous: Workflow_State, input: Workflow_Event, host: Workflow_Context, env: ^Environment) -> Workflow_Result {
	event := input
	state := previous
	// A case binding is mandatory. Old initials, pending navigation and editor
	// state must never cross case boundaries, even if a caller passes stale state.
	if state.caseId != current.id {state = workflow_new(current)}
	if state.step == "" {state.step = "open"}
	result := Workflow_Result{state = state}
	record := current
	mutated := false
	err, control: string
	waiting := host.busy || host.processing || host.pending > 0 || host.unreadImage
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
		result.state.deferred = nil
		if result.state.selected == "" {
			for candidate in record.candidates {
				if contains(candidate.captureIds, event.captureId) {result.state.selected = candidate.field; break}
			}
		}
	case "filter":
		if !contains([]string{"all", "evidence", "needs"}, event.target) {err = "Unknown field filter."}
		else {result.state.filter = event.target}
	case "find_sources":
		if state.step != "review" || waiting || host.reading || host.formProblem || field_index(record, state.selected) < 0 {
			err = "Pause collection and open the field to search its value."
			break
		}
		value := workflow_editor(record, state, review_work(record, state.deferred)).decision.value
		if trim(value) == "" {err, control = "Enter a value to find in the screenshots.", "value"; break}
		result.hits = find_sources(record, value)
		if len(result.hits) > 0 {
			result.notice = fmt.aprintf("Matching screenshots: %d. Check the highlighted text and original image before linking.", len(result.hits))
		} else {
			result.notice = "No exact text match. Choose the screenshot and highlight the supporting sentence yourself. If you cannot verify it, defer this field."
		}
	case "select":
		if host.formProblem {err = "Shorten the current edit or discard it before changing field."}
		else if field_index(record, event.field) < 0 {err = "Unknown field."}
		else {
			if result.state.selected != event.field {result.state.correcting, result.state.reviewerEditing = false, false}
			result.state.checkpoint = false
			result.state.selected, result.focus = event.field, "field-heading"
		}
	case "navigate":
		if !contains([]string{"open", "capture", "review", "finish"}, event.target) {err = "Unknown workflow step."}
		else if event.target == "review" && host.unreadImage {err = "Read or discard the waiting screenshot before reviewing."}
		else if event.target == "finish" && (waiting || host.reading || state.step != "review" && state.step != "finish") {err = "Finish reading and open Review before checking the summary."}
		else if host.formProblem && event.target != "review" {err = "Shorten the current edit or discard it before leaving this field."}
		else if event.target != "open" && record.id == "" {err, control = "Open a case first.", "reference"}
		else {
			result.pause = event.target == "review"
			if result.pause && waiting {err = "Collection is paused. Wait for pending screenshots, then choose Continue to review again."}
			else {
				result.state.step = event.target
				if event.target == "review" {result.notice = review_ready_notice(record)}
				if event.target == "finish" {result.notice = "Check the review status and source coverage before transferring any values."}
				if event.target == "capture" {
					result.state.checkpoint = false
					result.notice = "Choose or paste a screenshot, or share a document window."
				}
				result.navigated = true
				if event.target != "review" {result.state.reviewRequested = false}
				result.focus = fmt.aprintf("%s-heading", "case" if event.target == "open" else event.target)
			}
		}
	case "request_review":
		if record.id == "" {err, control = "Open a case first.", "reference"}
		else if host.unreadImage {err = "Read or discard the waiting screenshot before reviewing."}
		else if host.formProblem {err = "Shorten the current edit or discard it before reviewing."}
		else {result.state.reviewRequested, result.pause = true, true}
	case "cancel_review": result.state.reviewRequested = false
	case "finish_review":
		if result.state.reviewRequested && !waiting && !host.reading && !host.formProblem {
			result.state.reviewRequested = false
			result.state.step = "review"
			result.state.checkpoint = false
			queue := review_work(record, result.state.deferred).queue
			if len(queue) > 0 {result.state.selected = queue[0]}
			result.navigated, result.focus = true, "review-heading"
			result.notice = review_ready_notice(record)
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
			result.state.deferred = nil
			result.state.checkpoint = false
			record, err = interpretation_import(current, event.serialized, env)
			mutated = err == ""
			result.notice = "Local model results imported. Check each proposal against its sources."
			if mutated {
				reopened := 0
				for f, i in current.fields {
					if f.status == "accepted" && record.fields[i].status == "unreviewed" {reopened += 1}
				}
				if reopened > 0 {
					result.notice = fmt.aprintf("Local model results imported. Previously approved fields requiring review again: %d.", reopened)
				}
			}
		} else {
			_, err = interpretation_request(record)
		}
	case "edit", "outcome", "proposal", "prepare_unknown", "defer", "discard", "wording", "model_proposal", "attach", "approval_check", "approve":
		field := result.state.selected
		if !contains([]string{"edit", "outcome", "discard"}, event.action) && host.formProblem {err = "Shorten the current edit or discard it before confirming."; break}
		if event.action != "discard" && (state.step != "review" || host.unreadImage || host.reading || host.processing || host.pending > 0) {err = "Open Review and finish pending reads before approving a field."; break}
		// An edit during asynchronous source verification must be retained. Its
		// new case/state revision invalidates the approval already in progress.
		if host.busy && !contains([]string{"edit", "outcome", "discard"}, event.action) {err = "Wait for the screenshot to finish."; break}
		if state.checkpoint {err, control = "Choose a field to review first.", "worklist"; break}
		if field_index(record, field) < 0 {err = "Unknown field."; break}
		if event.hasSize && size_field(field) && event.decision.status == "accepted" &&
		   size_entry(event.decision.value) != event.size {
			event.decision.value = size_value(event.size)
		}
		d := event.decision
		switch event.action {
		case "prepare_unknown":
			view := workflow_editor(current, state, review_work(current, state.deferred))
			if event.field != field || view.unknownReason == "" {
				err = "Check the current field and its evidence before choosing an outcome."
				break
			}
			d = view.decision
			d.status, d.note = "unknown", view.unknownReason
			record, err = save_draft(current, field, d)
			mutated = err == ""
			result.state.correcting = true
			result.focus, result.notice = "review-note", "Check the suggested reason before approving Unknown."
		case "edit", "outcome", "defer":
			record, mutated, err = workflow_edit(current, event, &result, env)
		case "proposal":
			index := candidate_index(record, event.candidateId)
			if index < 0 || record.candidates[index].field != field || !contains(suggestions(field, record.candidates[index]), event.value) {err = "Select a prepared value belonging to this field and case."; break}
			original := workflow_decision(record, result.state)
			d = original
			if event.decision.status != "" {
				if problem := decision_problem(record, field, event.decision, false); problem.message != "" {err, control = problem.message, problem.control; break}
				d = event.decision
			}
			d.note = value_note(d)
			if original.status == "unreviewed" && original.value != "" {
				record = withdraw_entry(current, field, original, env)
				d.note = ""
			}
			d.status, d.value, d.code, d.evidence = "accepted", event.value, "", []string{event.candidateId}
			note, _ := strings.replace_all(d.note, SOURCE_WORDING_NOTE, "")
			d.note = trim(note)
			record, err = workflow_retain(record, field, d)
			mutated = err == ""
			if mutated {result.state.reviewer, result.state.correcting = d.reviewer, false}
			result.notice = "Proposal selected. Check its source, then Approve this field or Defer. No approval has been recorded."
		case "discard":
			result.state.correcting = false
			record.drafts = update_drafts(current.drafts, field)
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
			if mutated {result.state.correcting = false}
			result.focus, result.notice = "proposal-summary", "Model finding prepared as an unapproved draft. Check every linked source and claim before approving this field."
		case "attach":
			record, err, control = workflow_attach(current, event, &result, env)
			mutated = err == ""
		case "approval_check", "approve":
			record, err, control = workflow_approve(current, event, &result, env)
			mutated = err == "" && event.action == "approve"
		}
		if err != "" && control == "" {control = decision_problem(current, field, d, false).control}
		if event.hasSize && size_field(field) && control == "value" {
			control = "size-amount" if valid_size_name(event.size.name) else "size-name"
		}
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
	if result.state.selected != state.selected || event.action == "discard" && err == "" {
		result.state.preferredCandidate, result.state.preferredCapture = "", ""
	}
	result.view = workflow_view(record, result.state)
	if (event.action == "approve" || event.action == "defer") && result.navigated && len(result.view.groups[0].items) == 0 &&
	   len(result.view.groups[1].items) == 0 && len(result.view.groups[2].items) > 0 {
		work := review_work(current, state.deferred)
		if work.linked[state.selected] && !contains(state.deferred, state.selected) {
			result.state.checkpoint = true
			result.focus = "worklist"
			result.notice = "End of this review pass. Check unmatched fields, revisit deferred work or view the summary."
		}
	}
	return result
}
