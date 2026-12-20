package engine

import "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:strings"

INTERPRETATION_REQUEST :: "lighten-interpretation-request/1"
INTERPRETATION_RESULT :: "lighten-interpretation-result/1"
MAX_INTERPRETATION_INPUT :: 128_000
MAX_MODEL_BATCH :: 16_000
MAX_INTERPRETATION_RESULT :: 256_000
MODEL_NOTE :: "Local model interpretation; verify every claim. Request: "
PROPOSAL_NOTE :: " Proposal: "
TEMPORAL_STATES :: []string{"absent", "suspected", "confirmed", "historical", "planned", "unclear", "conflicting"}

Interpretation_Source :: struct {captureId, documentId, documentDate, relation, text: string}
Interpretation_Hash :: struct {captureId, sha256: string}
Interpretation_Field :: struct {field, name: string}
Interpretation_Request :: struct {
	schema, requestId, caseId, dictionaryHash, procedureDate: string,
	fields: []Interpretation_Field,
	sources: []Interpretation_Source,
}
Interpretation_Evidence :: struct {
	captureId, supporting_snippet, eventDate, dateBasis, temporal_state: string,
}
Interpretation_Finding :: struct {
	field, resolved_finding, code, decision_rationale, updated_running_state: string,
	needs_human_review: bool,
	evidence: []Interpretation_Evidence,
}
Interpretation_Result :: struct {
	schema, requestId, caseId, dictionaryHash, procedureDate: string,
	model, modelDigest, serverVersion, createdAt: string,
	sourceHashes: []Interpretation_Hash,
	findings: []Interpretation_Finding,
}
Interpretation_View :: struct {model, requestId, proposalId: string, stale, canPrepare: bool, finding: Interpretation_Finding}

interpretation_source :: proc(capture: Capture) -> Interpretation_Source {
	return {capture.id, capture.documentId, capture.documentDate, capture.relation, capture.text}
}

interpretation_fields :: proc(fields: []Field) -> []Interpretation_Field {
	result := make([]Interpretation_Field, len(fields))
	for field, i in fields {result[i] = {field.field, field.name}}
	return result
}

interpretation_hashes :: proc(sources: []Interpretation_Source) -> []Interpretation_Hash {
	result := make([]Interpretation_Hash, len(sources))
	for source, i in sources {result[i] = {source.captureId, source_hash(encode(source))}}
	return result
}
interpretation_id :: proc(case_id, dictionary_hash, procedure_date: string, hashes: []Interpretation_Hash) -> string {
	return source_hash(encode(struct {schema, caseId, dictionaryHash, procedureDate: string, sources: []Interpretation_Hash}{INTERPRETATION_REQUEST, case_id, dictionary_hash, procedure_date, hashes}))
}
interpretation_current_id :: proc(record: Record) -> string {
	hashes := make([]Interpretation_Hash, len(record.captures))
	for capture, i in record.captures {hashes[i] = {capture.id, source_hash(encode(interpretation_source(capture)))}}
	return interpretation_id(record.id, record.dictionaryHash, record.procedureDate, hashes)
}
interpretation_request :: proc(record: Record) -> (Interpretation_Request, string) {
	if record.id == "" || len(record.captures) == 0 {return {}, "Collect source text before requesting interpretation."}
	request := Interpretation_Request{
		schema = INTERPRETATION_REQUEST,
		caseId = record.id,
		dictionaryHash = record.dictionaryHash,
		procedureDate = record.procedureDate,
		fields = interpretation_fields(record.fields),
		sources = make([]Interpretation_Source, len(record.captures)),
	}
	for capture, i in record.captures {request.sources[i] = interpretation_source(capture)}
	request.requestId = interpretation_id(record.id, record.dictionaryHash, record.procedureDate, interpretation_hashes(request.sources))
	if _, problem := interpretation_batches(request); problem != "" {return {},problem}
	return request, ""
}

// These are protocol checks, not a semantic or clinical correctness claim.
interpretation_findings_problem :: proc(findings: []Interpretation_Finding, sources: []Interpretation_Source, fields: []Interpretation_Field) -> string {
	if len(findings) > len(fields) {return "Too many model findings."}
	seen := make(map[string]bool)
	for finding in findings {
		known := false
		for field in fields {if field.field == finding.field {known = true; break}}
		if !known || seen[finding.field] || !finding.needs_human_review || finding.code != "" ||
			!valid_text(finding.resolved_finding, 1000) || !valid_text(finding.decision_rationale, 1500) ||
			!valid_text(finding.updated_running_state, 1000) || trim(finding.decision_rationale) == "" || len(finding.evidence) > 32 {
			return "Invalid model field, code, review flag or finding text."
		}
		seen[finding.field] = true
		if trim(finding.resolved_finding) != "" && len(finding.evidence) == 0 {return "A model finding requires quoted source evidence."}
		if len(finding.evidence) == 0 && finding.updated_running_state != "" {return "Running state requires quoted source evidence."}
		for evidence in finding.evidence {
			index := -1
			for source, i in sources {if source.captureId == evidence.captureId {index = i; break}}
			if index < 0 || trim(evidence.supporting_snippet) == "" || !valid_text(evidence.supporting_snippet, 2000) ||
				!strings.contains(sources[index].text, evidence.supporting_snippet) || !contains(TEMPORAL_STATES, evidence.temporal_state) || !valid_date(evidence.eventDate) {
				return "Model evidence must quote an exact retained source with a valid temporal state."
			}
			switch evidence.dateBasis {
			case "unknown": if evidence.eventDate != "" {return "Unknown event dates must remain empty."}
			case "document": if evidence.eventDate == "" || evidence.eventDate != sources[index].documentDate {return "Model document date does not match its source."}
			case "explicit": if evidence.eventDate == "" || !strings.contains(evidence.supporting_snippet, evidence.eventDate) {return fmt.aprintf("Field %s: an explicit event date must appear verbatim in its supporting quote.", finding.field)}
			case: return "Invalid model date basis."
			}
		}
	}
	return ""
}

interpretation_result_problem :: proc(record: Record, result: Interpretation_Result, current := true) -> string {
	if result.schema != INTERPRETATION_RESULT || result.caseId != record.id || result.dictionaryHash != record.dictionaryHash || result.procedureDate != record.procedureDate ||
		trim(result.model) == "" || !valid_text(result.model, 160) || !valid_source_hash(result.modelDigest) || !valid_text(result.serverVersion, 80) ||
		trim(result.serverVersion) == "" || !valid_timestamp(result.createdAt) || len(result.sourceHashes) == 0 || len(result.sourceHashes) > MAX_ARCHIVE_CAPTURES || len(encode(result)) > MAX_INTERPRETATION_RESULT {
		return "Invalid model result identity, provenance or size."
	}
	seen := make(map[string]bool)
	sources := make([]Interpretation_Source, len(result.sourceHashes))
	for entry, i in result.sourceHashes {
		index := capture_index(record, entry.captureId)
		if index < 0 || seen[entry.captureId] {return "Model result refers to missing or duplicate sources."}
		seen[entry.captureId] = true
		source := interpretation_source(record.captures[index])
		if source_hash(encode(source)) != entry.sha256 {return "Model source text or document context has changed."}
		sources[i] = source
	}
	if result.requestId != interpretation_id(result.caseId, result.dictionaryHash, result.procedureDate, result.sourceHashes) {return "Model request checksum does not match."}
	if current && result.requestId != interpretation_current_id(record) {return "This interpretation is stale. Export and interpret the current collected text again."}
	return interpretation_findings_problem(result.findings, sources, interpretation_fields(record.fields))
}

exact_keys :: proc(value: json.Value, keys: []string) -> bool {
	o, ok := value.(json.Object)
	if !ok || len(o) != len(keys) {return false}
	for key in keys {if _, exists := o[key]; !exists {return false}}
	return true
}
interpretation_findings_shape :: proc(value: json.Value, generated := false) -> bool {
	items, ok := value.(json.Array)
	if !ok || len(items) > 32 {return false}
	for item in items {
		if !exact_keys(item, []string{"field", "resolved_finding", "code", "decision_rationale", "updated_running_state", "needs_human_review", "evidence"}) {return false}
		o := object(item)
		if !has_strings(o, []string{"field", "resolved_finding", "code", "decision_rationale", "updated_running_state"}, 1500) {return false}
		if review, typed := o["needs_human_review"].(bool); !typed || !review {return false}
		evidence, typed := o["evidence"].(json.Array)
		if !typed || len(evidence) > 32 {return false}
		for span in evidence {
			keys := []string{"captureId", "supporting_snippet", "eventDate", "dateBasis", "temporal_state"}
			if generated {keys = []string{"captureId", "supporting_snippet", "temporal_state"}}
			if !exact_keys(span, keys) || !has_strings(object(span), keys, 2000) {return false}
		}
	}
	return true
}
interpretation_parse_result :: proc(serialized: string) -> (Interpretation_Result, string) {
	if len(serialized) > MAX_INTERPRETATION_RESULT {return {}, "Model result is too large."}
	value, err := json.parse(serialized, .JSON)
	keys := []string{"schema", "requestId", "caseId", "dictionaryHash", "procedureDate", "model", "modelDigest", "serverVersion", "createdAt", "sourceHashes", "findings"}
	if err != .None || !exact_keys(value, keys) {return {}, "Invalid model result format."}
	o := object(value)
	if !has_strings(o, keys[:9], 160) || !interpretation_findings_shape(o["findings"]) {return {}, "Invalid model result fields."}
	hashes, ok := o["sourceHashes"].(json.Array)
	if !ok || len(hashes) > MAX_ARCHIVE_CAPTURES {return {}, "Invalid model source hashes."}
	for entry in hashes {
		if !exact_keys(entry, []string{"captureId", "sha256"}) || !has_strings(object(entry), []string{"captureId", "sha256"}, 100) {return {}, "Invalid model source hashes."}
	}
	result: Interpretation_Result
	if json.unmarshal_string(serialized, &result, .JSON) != nil {return {}, "Invalid model result JSON."}
	return result, ""
}
interpretation_import :: proc(record: Record, serialized: string, env: ^Environment) -> (Record, string) {
	result, err := interpretation_parse_result(serialized)
	if err != "" {return {}, err}
	if problem := interpretation_result_problem(record, result); problem != "" {return {}, problem}
	updated := record
	updated.history = add(record.history, as_value(struct {at, action: string, result: Interpretation_Result}{env.stamp, "model_interpretation", result}))
	// Import and reopen use the same evidence and proposal checks. A result
	// can supersede an earlier finding even with identical source hashes.
	model := Model_Review{result, result.requestId}
	updated.fields = slice.clone(record.fields)
	for &f in updated.fields {
		if f.status == "accepted" && strings.contains(f.note, MODEL_NOTE) &&
		   stored_approval_problem(updated, f, &model).message != "" {
			f.status = "unreviewed"
		}
	}
	updated.drafts = reopen_model_drafts(updated, &model)
	return updated, check_case(updated)
}

// Decode and hash the sources once when rechecking several decisions.
Model_Review :: struct {result: Interpretation_Result, currentId: string}

current_model :: proc(record: Record) -> Model_Review {
	for i := len(record.history)-1; i >= 0; i -= 1 {
		event := object(record.history[i])
		if value_string(event["action"]) != "model_interpretation" {continue}
		result, err := interpretation_parse_result(encode(event["result"]))
		if err != "" {return {}}
		return {result, interpretation_current_id(record)}
	}
	return {}
}

interpretation_view :: proc(record: Record, field: string) -> Maybe(Interpretation_View) {
	return model_view(current_model(record), field)
}

model_view :: proc(model: Model_Review, field: string) -> Maybe(Interpretation_View) {
	result := model.result
	for finding in result.findings {
		if finding.field != field {continue}
		stale := result.requestId != model.currentId
		conflicting := false
		for evidence in finding.evidence {if evidence.temporal_state == "conflicting" {conflicting = true}}
		// Absence-of-information wording is not a patient finding. It must
		// go through the reviewer's explicit Unknown/other decision route.
		value := strings.to_lower(normalize(finding.resolved_finding))
		unsupported := strings.has_prefix(finding.decision_rationale, BATCH_REVIEW)
		for prefix in ([]string{"no explicit", "no documented", "not stated", "not documented", "not mentioned", "not available", "insufficient"}) {
			if strings.has_prefix(value, prefix) {unsupported = true; break}
		}
		proposal_id := source_hash(encode(struct {
			requestId, model, modelDigest, serverVersion, createdAt: string,
			finding: Interpretation_Finding,
		}{result.requestId, result.model, result.modelDigest, result.serverVersion, result.createdAt, finding}))
		can_prepare := !stale && !conflicting && !unsupported && value != "" && len(finding.evidence) > 0 &&
		               !contains([]string{"2.03", "2.03b", "5.01", "5.02", "5.03", "5.04", "7.01", "6.01"}, field)
		return Interpretation_View{result.model, result.requestId, proposal_id, stale, can_prepare, finding}
	}
	// A newer run supersedes earlier findings, including abstentions.
	return nil
}

interpretation_field_ids :: proc(record: Record) -> []string {
	model := current_model(record)
	if model.result.requestId != model.currentId {return nil}
	fields := make([dynamic]string, 0, len(model.result.findings))
	for finding in model.result.findings {
		if len(finding.evidence) > 0 {append(&fields, finding.field)}
	}
	return fields[:]
}

model_marker :: proc(view: Interpretation_View) -> string {
	return strings.concatenate({MODEL_NOTE, view.requestId, PROPOSAL_NOTE, view.proposalId})
}

interpretation_prepare :: proc(record: Record, field, request_id, reviewer: string, env: ^Environment) -> (Record, string) {
	if field_index(record, field) < 0 {return {}, "Unknown model proposal field."}
	view, ok := interpretation_view(record, field).?
	if !ok || !view.canPrepare || view.requestId != request_id {return {}, "No current narrative model proposal is available. Check the sources and use Change for structured measurements."}
	updated := record
	ids := make([dynamic]string, 0, len(view.finding.evidence))
	for evidence in view.finding.evidence {
		index := capture_index(record, evidence.captureId)
		if index < 0 {return {}, "Model evidence does not belong to this case."}
		capture := record.captures[index]
		start := strings.index(capture.text, evidence.supporting_snippet)
		if start < 0 || trim(evidence.supporting_snippet) == "" {return {}, "The model quote does not match its source."}
		if strings.last_index(capture.text, evidence.supporting_snippet) != start {return {}, "The model quote occurs more than once. Attach the intended source context manually."}
		excerpt, problem := passage_context(capture.text, start, start+len(evidence.supporting_snippet))
		if problem != "" {return {}, "The model quote cannot be linked in full. Use Change and link the supporting passages manually."}
		attached, err := attach_evidence(updated, field, capture.id, trim(excerpt.scope), env)
		if err != "" {return {}, "The model quotation needs manual source attachment with its full context."}
		updated = attached.record
		// Copy changed metadata even when attach_evidence reused an existing
		// candidate, so model preparation never mutates the caller's record.
		updated.candidates = slice.clone(updated.candidates)
		candidate := &updated.candidates[candidate_index(updated, attached.candidateId)]
		if !strings.contains(candidate.snippet, trim(evidence.supporting_snippet)) {
			return {}, "The linked passage does not contain the complete model quote. Check the original and link it manually."
		}
		candidate.flags = unique(concat(candidate.flags, add(context_flags(excerpt, capture), "Model-cited source: verify the full image and temporal interpretation")))
		append(&ids, attached.candidateId)
	}
	// Preparing is a draft operation. It cannot approve, infer a code or set Unknown/NA.
	note := model_marker(view)
	previous := as_decision(record.fields[field_index(record, field)])
	if draft, exists := workflow_draft(record, field); exists {previous = as_decision(draft)}
	old_note := value_note(previous)
	// Replace only generated request markers. Preserve the reviewer's other notes.
	for {
		index := strings.index(old_note, MODEL_NOTE)
		if index < 0 {break}
		start := index+len(MODEL_NOTE)
		end := start+64
		if end > len(old_note) || !valid_source_hash(old_note[start:end]) {
			return {}, "Remove the incomplete model request marker from the old note before preparing a new finding."
		}
		if strings.has_prefix(old_note[end:], PROPOSAL_NOTE) {
			proposal_start := end+len(PROPOSAL_NOTE)
			end = proposal_start+64
			if end > len(old_note) || !valid_source_hash(old_note[proposal_start:end]) {
				return {}, "Remove the incomplete model proposal marker from the old note before preparing a new finding."
			}
		}
		old_note = strings.concatenate({old_note[:index], old_note[end:]})
	}
	if trim(old_note) != "" {note = fmt.aprintf("%s\n%s", trim(old_note), note)}
	return save_draft(updated, field, {status = "accepted", value = view.finding.resolved_finding, reviewer = reviewer, note = note, evidence = unique(ids[:])})
}

// A request identifies the source collection. Only the proposal ID also
// identifies the model run, field, interpretation and exact cited passages.
model_decision_problem :: proc(record: Record, field: string, d: Decision, model: Model_Review) -> Decision_Problem {
	marker_start := strings.index(d.note, MODEL_NOTE)
	if marker_start < 0 {return {}}
	marker := d.note[marker_start:]
	if !strings.has_prefix(marker[len(MODEL_NOTE):], model.currentId) || model.currentId == "" {
		return {"This model draft predates changed evidence. Prepare a new finding or review the value manually and remove its old model note.", "review-note"}
	}
	view, ok := model_view(model, field).?
	if !ok || !view.canPrepare || !strings.has_prefix(marker, model_marker(view)) ||
	   strings.contains(marker[len(MODEL_NOTE):], MODEL_NOTE) {
		return {"The original model proposal is no longer current. Prepare the current finding or review this field manually.", "review-note"}
	}
	for quote in view.finding.evidence {
		linked := false
		for id in d.evidence {
			index := candidate_index(record, id)
			if index < 0 {continue}
			c := record.candidates[index]
			if c.field == field && contains(c.captureIds, quote.captureId) &&
			   strings.contains(c.snippet, trim(quote.supporting_snippet)) {
				linked = true
				break
			}
		}
		if !linked {
			return {"A complete model quote is missing from the linked evidence. Prepare the finding again or review it manually and remove the model note.", "review-note"}
		}
	}
	return {}
}

reopen_model_drafts :: proc(record: Record, model: ^Model_Review) -> []Draft {
	drafts := record.drafts
	copied := false
	for d, i in record.drafts {
		if d.status != "accepted" || !strings.contains(d.note, MODEL_NOTE) {continue}
		if model_decision_problem(record, d.field, as_decision(d), model^).message == "" {continue}
		if !copied {
			drafts = slice.clone(record.drafts)
			copied = true
		}
		drafts[i].status = "unreviewed"
	}
	return drafts
}
