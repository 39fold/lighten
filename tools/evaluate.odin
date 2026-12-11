package main

import E "../src/engine"
import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"

Retrieval_Case :: struct {id, split, documentDate: string, passages: []struct {field, text: string}}
Score :: struct {expected, found: int, missed: []struct {caseId, field, text: string}, recall: f64}
fixture_capture :: proc(text, image: string) -> E.Capture {
	return {id = "fixture", documentId = "Fictional operation", documentDate = "2025-04-29", relation = "procedure", samePatient = true, text = text, image = image, confidence = f64(95), width = 1203, height = 1700}
}

evaluate :: proc() {
	dict := dictionary()
	env := E.Environment{stamp = fmt.aprintf("%v", time.now()), seed = "synthetic-evaluation"}
	cases: []Retrieval_Case
	if json.unmarshal_string(read("tests/fixtures/retrieval-cases.json"), &cases, .JSON) != nil {
		fail("Invalid retrieval fixtures.")
	}
	scores := make(map[string]Score)
	for sample in cases {
		passages: []string
		for p in sample.passages {
			passages = E.add(passages, p.text)
		}
		candidates := E.extract_candidates(fixture_capture(strings.join(passages, "\n\n"), ""), dict, &env)
		score := scores[sample.split]
		for expected in sample.passages {
			score.expected += 1
			found := false
			for c in candidates {
				if c.field == expected.field && strings.contains(E.normalize(c.snippet), E.normalize(expected.text)) {
					found = true
					break
				}
			}
			if found {
				score.found += 1
			} else {
				score.missed = E.add(score.missed, struct {caseId, field, text: string}{sample.id, expected.field, expected.text})
			}
		}
		score.recall = f64(score.found)/f64(score.expected)
		scores[sample.split] = score
	}
	manifest: struct {assets: []struct {name, text: string, expected: []struct {field, quote: string}}}
	if json.unmarshal_string(read("tests/fixtures/source-manifest.json"), &manifest, .JSON) != nil {
		fail("Invalid fictional-source manifest.")
	}
	source_checks: []struct {document: string, checks: []struct {field, quote: string, found: bool}}
	source_ok := true
	for asset in manifest.assets {
		text := read(fmt.aprintf("tests/fixtures/%s", asset.text))
		cs := E.extract_candidates(fixture_capture(text, ""), dict, &env)
		checks: []struct {field, quote: string, found: bool}
		for expected in asset.expected {
			found := false
			for c in cs {
				if c.field == expected.field && strings.contains(strings.to_lower(E.normalize(c.snippet)), strings.to_lower(E.normalize(expected.quote))) {
					found = true
					break
				}
			}
			checks = E.add(checks, struct {field, quote: string, found: bool}{expected.field, expected.quote, found})
			source_ok = source_ok && found
		}
		source_checks = E.add(source_checks, struct {document: string, checks: []struct {field, quote: string, found: bool}}{asset.name, checks})
	}
	image := strings.concatenate({"data:image/png;base64,", base64.encode(transmute([]byte)read("tests/fixtures/operation-2019.png"))})
	record, err := E.new_case(dict, "SYN-BENCHMARK", "2025-04-29", &env)
	if err != "" {
		fail(err)
	}
	times := make([]f64, 80)
	total: f64
	for i in 0..<80 {
		started := time.tick_now()
		result, add_err := E.add_capture(record, fixture_capture(fmt.aprintf("Weight: %.1f kg. Height: 172 cm. Observation %d.", 50+f64(i)/10, i), image), dict, &env)
		if add_err != "" {
			fail(add_err)
		}
		record = result.record
		times[i] = f64(time.tick_since(started))/f64(time.Millisecond)
		total += times[i]
	}
	slice.sort(times)
	report := struct {
		generatedAt, compiler, methodology: string,
		splits: map[string]Score,
		sourceChecks: type_of(source_checks),
		nativeCoreUpdates: struct {captures, imageBytes, serializationBytes: int, totalMs, p50Ms, p95Ms, maxMs: f64},
		browserOCR, browserWasm, crossPlatform, reviewerTrial, model: string,
	}{fmt.aprintf("%v", time.now()), ODIN_VERSION, "Odin native text retrieval and case updates only. No browser WASM throughput, OCR, capture, clinical coding, browser memory or reviewer time is measured. Fixtures deliberately use known dictionary terms.", scores, source_checks, {80, len(image), E.json_size(record), total, times[39], times[75], times[79]}, "NOT RUN", "NOT RUN", "NOT RUN", "NOT RUN", "NOT RUN by native evaluation; optional Ollama interpretation available"}
	output := E.encode(report)
	fmt.println(output)
	if len(os.args) > 2 {
		if len(os.args) != 4 || os.args[2] != "--output" {
			fail("Usage: evaluate [--output path]")
		}
		write(os.args[3], output)
	}
	if scores["heldout"].recall < 0.95 || !source_ok {
		fail("Retrieval evaluation failed.")
	}
}
