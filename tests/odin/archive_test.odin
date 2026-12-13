package lighten_tests

import E "../../src/engine"
import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:strings"
import "core:testing"

archive_replace :: proc(s, from, to: string) -> string {
	result, _ := strings.replace_all(s, from, to)
	return result
}

@(test) source_hash_matches_standard_sha256_vectors :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	testing.expect_value(t, E.source_hash(""), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
	testing.expect_value(t, E.source_hash("abc"), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
}

@(test) cached_capture_sizes_match_unicode_and_coordinate_serialization :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	input := capture("😀 Weight: 64.2 kg. Fictional \"quoted\" context. µg is not kg.")
	input.words = []E.Word{{"Weight:", 3, 10, {0, 0, 50, 20}}}
	r := add(fresh(&env), &env, input)
	testing.expect(t, r.captures[0].metadataBytes > 0)
	testing.expect_value(t, E.json_size(r), len(E.encode(r)))
	input.text = "Another fictional source. Weight: 65.2 kg."
	input.words = nil
	r = add(r, &env, input)
	testing.expect_value(t, E.json_size(r), len(E.encode(r)))
	roundtrip, err := E.restore_json(E.encode(r), dictionary(), &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, E.json_size(roundtrip), len(E.encode(roundtrip)))
}

@(test) evidence_footer_rejects_truncation_ranges_and_missing_fields :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	digest := E.source_hash("fictional")
	text := E.encode(struct {lightenCheckpoint, offset, bytes: int, sha256: string}{1, 200, 100, digest})
	footer_offset := 301
	r, err := E.archive_footer(text, footer_offset+len(text)+1, footer_offset)
	testing.expect_value(t, err, "")
	testing.expect_value(t, r.offset, 200)
	for invalid in ([]string{
		archive_replace(text, `"bytes":100`, `"bytes":-1`),
		archive_replace(text, `"bytes":100`, `"bytes":100.5`),
		archive_replace(text, `"lightenCheckpoint":1`, `"lightenCheckpoint":0`),
		archive_replace(text, `"lightenCheckpoint":1`, `"unsupportedCheckpoint":1`),
		archive_replace(text, `"offset":200`, `"offset":201`),
		archive_replace(text, digest, "bad"),
		`{}`, `null`,
	}) {
		_, fail := E.archive_footer(invalid, footer_offset+len(invalid)+1, footer_offset)
		testing.expect(t, fail != "", invalid)
	}
	_, truncated := E.archive_footer(text, footer_offset+len(text), footer_offset)
	testing.expect(t, truncated != "")
	_, oversized := E.archive_footer(text, E.MAX_ARCHIVE_BYTES+1, footer_offset)
	testing.expect(t, oversized != "")
}

@(test) evidence_manifest_keeps_case_ownership_and_nonoverlapping_sources :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	header := `{"schema":"lighten-evidence/1","caseId":"fictional-a"}`
	id := E.source_hash(IMAGE)
	manifest := archive_replace(`{"schema":"lighten-evidence/1","caseId":"fictional-a","record":{"schema":"lighten/2","id":"fictional-a","captures":[{"image":"DIGEST"}]},"sources":[{"id":"DIGEST","offset":100,"bytes":200}]}`, "DIGEST", id)
	_, parsed := json.parse(manifest, .JSON)
	testing.expect(t, parsed == .None, manifest)
	result, err := E.archive_manifest(manifest, E.source_hash(manifest), header, 400)
	testing.expect_value(t, err, "")
	testing.expect_value(t, len(result.sources), 1)
	legacy_manifest := archive_replace(manifest, "lighten-evidence/1", "unsupported-evidence/1")
	legacy_header := archive_replace(header, "lighten-evidence/1", "unsupported-evidence/1")
	_, legacy_err := E.archive_manifest(legacy_manifest, E.source_hash(legacy_manifest), legacy_header, 400)
	testing.expect(t, legacy_err != "")
	_, corruption := E.archive_manifest(strings.concatenate({manifest, " "}), E.source_hash(manifest), header, 400)
	testing.expect(t, corruption != "")
	for invalid in ([]string{
		archive_replace(manifest, `"caseId":"fictional-a"`, `"caseId":"fictional-b"`),
		archive_replace(manifest, `"id":"fictional-a"`, `"id":"fictional-b"`),
		archive_replace(manifest, `"schema":"lighten/2"`, `"schema":"unsupported-case/2"`),
		archive_replace(manifest, `"offset":100`, `"offset":1`),
		archive_replace(manifest, `"bytes":200`, `"bytes":301`),
		archive_replace(manifest, `"offset":100`, `"offset":100.1`),
		archive_replace(manifest, `"sources":[`, strings.concatenate({`"sources":[{"id":"`, E.source_hash("another"), `","offset":100,"bytes":200},`})),
		archive_replace(manifest, id, "invalid-digest"),
		`{"schema":"lighten-evidence/1","caseId":"fictional-a","record":{"schema":"lighten/2","id":"fictional-a","captures":[{"image":"missing"}]},"sources":[]}`,
	}) {
		_, fail := E.archive_manifest(invalid, E.source_hash(invalid), header, 400)
		testing.expect(t, fail != "", invalid)
	}
}

@(test) image_registry_trust_cannot_be_imported_from_json :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env)
	parsed, _ := json.parse(E.encode(r), .JSON)
	cap := E.object(E.array(E.object(parsed)["captures"])[0])
	cap["image"] = "lighten-image:1"
	cap["imageValidated"] = true
	cap["imageBytes"] = f64(len(IMAGE))
	root := E.object(parsed)
	root["fileBacked"] = true
	_, forged := E.restore_json(E.encode(parsed), dictionary(), &env)
	testing.expect(t, forged != "")
	table := make(map[string]E.Image_Reference)
	table["lighten-image:1"] = {len(IMAGE), E.source_hash(IMAGE)}
	restored, trusted := E.restore_json(E.encode(parsed), dictionary(), &env, table, true)
	testing.expect_value(t, trusted, "")
	testing.expect(t, restored.fileBacked && restored.captures[0].imageValidated)
	testing.expect_value(t, E.case_stats(restored).maxCaptures, E.MAX_ARCHIVE_CAPTURES)
	testing.expect_value(t, E.case_stats(restored).bytes, E.case_stats(r).bytes)
}

@(test) evidence_mode_keeps_a_hard_metadata_and_capture_bound :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := fresh(&env)
	r.fileBacked = true
	r.captures = make([]E.Capture, E.MAX_ARCHIVE_CAPTURES)
	for &c, i in r.captures {
		c = capture()
		c.id = fmt.aprintf("source-%d", i)
		c.image = "lighten-image:1"
		c.imageValidated = true
		c.imageBytes = len(IMAGE)
	}
	input := capture(); input.documentId = "A new document"
	_, overflow := E.add_capture(r, input, dictionary(), &env)
	testing.expect(t, strings.contains(overflow, "Capture limit"))
	testing.expect_value(t, E.case_stats(r).maxCaptures, 1000)
	for &c in r.captures {c.text = strings.repeat("x", 33_000)}
	testing.expect(t, strings.contains(E.check_case(r), "metadata"))
}
