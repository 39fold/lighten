package engine

import "core:fmt"

BATCH_REVIEW :: "Compare batches against the full record before deciding."

// Budget the exact JSON envelope and whole views. A changed batch has a
// different request ID, while the final result binds every original source.
interpretation_batches :: proc(request: Interpretation_Request) -> ([]Interpretation_Request, string) {
	if len(request.sources) == 0 || len(request.sources) > MAX_ARCHIVE_CAPTURES {
		return nil, "Invalid number of views."
	}
	part := request
	part.sources = request.sources[:0]
	base := len(encode(part))
	total, used, start := base, base, 0
	batches := make([dynamic]Interpretation_Request, 0, 16)
	for source, i in request.sources {
		size := len(encode(source))
		total += size + int(i > 0)
		if total > MAX_INTERPRETATION_INPUT {
			return nil, "Case exceeds 128 KB. No text was truncated."
		}
		if base + size > MAX_MODEL_BATCH {
			return nil, "A single view exceeds the 16 KB model budget. Use smaller crops; no text was truncated."
		}
		if used + size + int(i > start) > MAX_MODEL_BATCH {
			part.sources = request.sources[start:i]
			append(&batches, part)
			start, used = i, base
		}
		used += size + int(i > start)
	}
	part.sources = request.sources[start:]
	append(&batches, part)
	for &batch in batches {
		batch.requestId = interpretation_id(
			batch.caseId,
			batch.dictionaryHash,
			batch.procedureDate,
			interpretation_hashes(batch.sources),
		)
	}
	return batches[:], ""
}

// A batch never has sufficient context to resolve another batch's findings.
// Preserve each quote and its status. Force manual comparison across batches.
combine_batches :: proc(request: Interpretation_Request, parts: []Interpretation_Result) -> (Interpretation_Result, string) {
	batches, err := interpretation_batches(request)
	if err != "" || len(parts) != len(batches) {return {}, "Incomplete interpretation."}
	result := parts[0]
	result.requestId = request.requestId
	result.sourceHashes = interpretation_hashes(request.sources)
	findings := make([dynamic]Interpretation_Finding, 0, len(request.fields))
	positions := make(map[string]int)
	defer delete(positions)
	for part, i in parts {
		batch := batches[i]
		if part.requestId != batch.requestId || part.caseId != request.caseId ||
		   part.dictionaryHash != request.dictionaryHash || part.procedureDate != request.procedureDate ||
		   part.modelDigest != result.modelDigest || part.model != result.model ||
		   part.serverVersion != result.serverVersion {
			return {}, "Mismatched model batch."
		}
		if problem := interpretation_findings_problem(part.findings, batch.sources, request.fields); problem != "" {
			return {}, problem
		}

		result.createdAt = part.createdAt
		for f in part.findings {
			pos, exists := positions[f.field]
			if !exists {
				pos = len(findings)
				positions[f.field] = pos
				append(&findings, Interpretation_Finding{
					field = f.field,
					needs_human_review = true,
					decision_rationale = BATCH_REVIEW,
				})
			}
			row := &findings[pos]
			row.evidence = concat(row.evidence, f.evidence)
			row.decision_rationale = batch_text(row.decision_rationale, f.decision_rationale, i + 1)
			row.updated_running_state = batch_text(row.updated_running_state, f.updated_running_state, i + 1)
			row.resolved_finding = batch_text(row.resolved_finding, f.resolved_finding, i + 1)
		}
	}
	result.findings = findings[:]
	if problem := interpretation_findings_problem(result.findings, request.sources, request.fields); problem != "" {
		return {}, "Combined findings exceed review limits. No partial result was accepted."
	}
	if len(encode(result)) > MAX_INTERPRETATION_RESULT {
		return {}, "Combined result exceeds 256 KB."
	}
	return result, ""
}

batch_text :: proc(previous, text: string, number: int) -> string {
	if trim(text) == "" {return previous}
	separator := "" if previous == "" else "\n"
	return fmt.aprintf("%s%sBatch %d · %s", previous, separator, number, text)
}
