package engine

import "core:encoding/json"
import "core:fmt"

SCHEMA :: "lighten/2"
MAX_TEXT :: 200_000
MAX_CAPTURES :: 80
MAX_BYTES :: 160_000_000
MAX_ARCHIVE_CAPTURES :: 1000
MAX_ARCHIVE_BYTES :: 1_000_000_000
MAX_METADATA_BYTES :: 20_000_000
MAX_CAPTURE_PIXELS :: 2_100_000
MAX_SOURCE_PIXELS :: 20_000_000
STATUSES :: []string{"unreviewed", "accepted", "unknown", "not_applicable"}
RELATIONS :: []string{"unknown", "historical", "preprocedure", "procedure", "postprocedure"}

Dictionary_Row :: struct {
	field, field_name, search_term, value_hint, notes, match_type: string,
}

Dictionary :: struct {sha256: string, rows: []Dictionary_Row}
Box :: struct {x0, y0, x1, y1: f64}
Word :: struct {text: string, start, end: int, bbox: Box}
Capture :: struct {
	id, documentId, documentDate, relation, text, image, created: string,
	confidence: Maybe(f64),
	width, height: int,
	words: []Word,
	// Input-only confirmations are not persisted.
	samePatient: bool `json:"-"`,
	capturedAt: string `json:"-"`,
	// Set only by the trusted image registry, never decoded from case JSON.
	imageValidated: bool `json:"-"`,
	imageDigest: string `json:"-"`,
	imageBytes: int `json:"-"`,
	metadataBytes: int `json:"-"`,
}

Image_Reference :: struct {bytes: int, sha256: string}

Candidate :: struct {
	id, field, documentId, documentDate, relation, snippet: string,
	captureIds, matches, hints, notes, flags: []string,
	kind: string `json:",omitempty"`,
}

Decision :: struct {
	status, value, code, reviewer, note: string,
	evidence: []string,
}

Field :: struct {
	field, name, status, value, code, reviewer, note, reviewedAt: string,
	evidence: []string,
}

Draft :: struct {
	field, status, value, code, reviewer, note: string,
	evidence: []string,
}

Record :: struct {
	schema, dictionaryHash, id, reference, procedureDate, created: string,
	captures: []Capture,
	candidates: []Candidate,
	fields: []Field,
	history: []json.Value,
	drafts: []Draft,
	fileBacked: bool `json:"-"`,
}

Environment :: struct {stamp, seed: string, counter: int}
Stats :: struct {captures, maxCaptures, bytes, maxBytes, gaps, metadataBytes, maxMetadataBytes: int}
Assessment :: struct {status, message: string}
Capture_Dimensions :: struct {width, height: int, resized: bool}

fresh_id :: proc(env: ^Environment) -> string {
	env.counter += 1
	return fmt.aprintf("%s-%d", env.seed, env.counter)
}

encode :: proc(value: any) -> string {
	bytes, err := json.marshal(value, {spec = .JSON, sort_maps_by_key = true})
	assert(err == nil, "Internal JSON encoding error")
	return string(bytes)
}

as_value :: proc(value: any) -> json.Value {
	result, err := json.parse(encode(value), .JSON)
	assert(err == .None, "Internal JSON conversion error")
	return result
}

// Immutable updates to shared case slices. Use append on a local dynamic
// array when accumulating a list in a loop.
add :: proc(items: []$T, item: T) -> []T {
	result := make([]T, len(items)+1)
	copy(result, items)
	result[len(items)] = item
	return result
}

concat :: proc(a, b: []$T) -> []T {
	result := make([]T, len(a)+len(b))
	copy(result, a)
	copy(result[len(a):], b)
	return result
}

value_string :: proc(value: json.Value) -> string {
	s, _ := value.(string)
	return s
}

contains :: proc(items: []$T, item: T) -> bool {
	for value in items {
		if value == item {
			return true
		}
	}
	return false
}

add_unique :: proc(items: []string, item: string) -> []string {
	if contains(items, item) {return items}
	return add(items, item)
}

unique :: proc(items: []string) -> []string {
	seen := make(map[string]bool)
	defer delete(seen)
	result := make([dynamic]string, 0, len(items))
	for item in items {
		if seen[item] {continue}
		seen[item] = true
		append(&result, item)
	}
	return result[:]
}

field_index :: proc(record: Record, field: string) -> int {
	for f, i in record.fields {
		if f.field == field {
			return i
		}
	}
	return -1
}

capture_index :: proc(record: Record, id: string) -> int {
	for c, i in record.captures {
		if c.id == id {
			return i
		}
	}
	return -1
}

candidate_index :: proc(record: Record, id: string) -> int {
	for c, i in record.candidates {
		if c.id == id {
			return i
		}
	}
	return -1
}

same_source :: proc(a, b: Capture) -> bool {
	return a.documentId == b.documentId && a.documentDate == b.documentDate && a.relation == b.relation
}

candidate_source :: proc(c: Candidate, source: Capture) -> bool {
	return c.documentId == source.documentId && c.documentDate == source.documentDate && c.relation == source.relation
}

as_decision :: proc(f: $T) -> Decision {
	return {f.status, f.value, f.code, f.reviewer, f.note, f.evidence}
}
