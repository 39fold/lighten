package main

import E "../src/engine"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"

@(test)
all_transcripts_fit_bounded_requests_and_keep_their_sources :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	request := interpretation_probe_request()
	request.sources = make([]E.Interpretation_Source, 40)
	for &source, i in request.sources {
		path := fmt.aprintf("tests/fixtures/synthetic-screenshots/page-%02d.txt", i + 4)
		source = {fmt.aprintf("view-%d", i), path, "", "unknown", read(path)}
	}
	request.requestId = E.interpretation_id(
		request.caseId,
		request.dictionaryHash,
		request.procedureDate,
		E.interpretation_hashes(request.sources),
	)
	batches, err := E.interpretation_batches(request)
	testing.expect(t, err == "" && len(batches) > 2)
	parts := make([]E.Interpretation_Result, len(batches))
	seen := 0
	for b, i in batches {
		testing.expect(t, len(E.encode(b)) <= 16000)
		_, problem := interpretation_parse_request(E.encode(b), dictionary())
		testing.expect_value(t, problem, "")
		testing.expect(t, len(interpretation_chat_body(b, "test")) > 0)
		for source in b.sources {
			testing.expect(t, source == request.sources[seen])
			seen += 1
		}
		first := b.sources[0]
		quote := strings.split(first.text, "\n")[0]
		finding := E.Interpretation_Finding {
			field              = "2.02",
			resolved_finding   = "Inspect source",
			decision_rationale = "Synthetic batch",
			updated_running_state = "Retained state",
			needs_human_review = true,
			evidence           = make([]E.Interpretation_Evidence, 1),
		}
		finding.evidence[0] = {first.captureId, quote, "", "unknown", "unclear"}
		parts[i] = {
			caseId    = b.caseId,
			dictionaryHash = b.dictionaryHash,
			procedureDate = b.procedureDate,
			requestId = b.requestId,
			findings  = make([]E.Interpretation_Finding, 1),
		}
		parts[i].findings[0] = finding
	}
	testing.expect_value(t, seen, 40)
	result, problem := E.combine_batches(request, parts)
	testing.expect_value(t, problem, "")
	testing.expect(
		t,
		len(result.sourceHashes) == 40 &&
		len(result.findings) == 1 &&
		len(result.findings[0].evidence) == len(parts),
	)
	_, problem = E.combine_batches(request, parts[1:])
	testing.expect(t, problem != "")
	testing.expect(t, strings.has_prefix(result.findings[0].updated_running_state, "Batch 1 · Retained state"))
	testing.expect(t, strings.has_prefix(result.findings[0].decision_rationale, E.BATCH_REVIEW))
	parts[0].procedureDate = "2019-01-01"
	_, problem = E.combine_batches(request, parts)
	testing.expect(t, problem != "")
	parts[0].procedureDate = request.procedureDate
	parts[0].caseId = "another"
	_, problem = E.combine_batches(request, parts)
	testing.expect(t, problem != "")
}
