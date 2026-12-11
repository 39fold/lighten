package lighten_tests

import E "../../src/engine"
import "core:mem"
import "core:strings"
import "core:testing"

@(test) prepared_device_and_nyha_values_are_literal_and_provisional :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env, capture("Device details:\nManufacturer: Medtronic\nModel: Azure\nSerial number: SN-001\nNYHA class II."))
	for sample in ([]struct {field, value: string}{{"5.01", "Medtronic"}, {"5.02", "Azure"}, {"5.03", "SN-001"}, {"6.01", "NYHA class II."}}) {
		c := candidate(r, sample.field)
		values := E.suggestions(sample.field, c)
		testing.expect_value(t, len(values), 1)
		if len(values) == 1 {
			testing.expect_value(t, values[0], sample.value)
			testing.expect(t, strings.contains(c.snippet, values[0]), "A prepared value must be a literal source span")
		}
		f := r.fields[E.field_index(r, sample.field)]
		testing.expect_value(t, f.status, "unreviewed")
		testing.expect_value(t, f.value, "")
		testing.expect_value(t, f.code, "")
	}
	csv := E.export_csv(r)
	testing.expect(t, !strings.contains(csv, "\"accepted\",\"Medtronic\""))
	_, err := E.restore_json(E.encode(r), dictionary(), &env)
	testing.expect_value(t, err, "")
}

@(test) prepared_values_refuse_unsafe_context_even_without_flags :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	// Imported flags cannot grant safety. Exercise raw source qualifiers directly.
	for qualifier in ([]string{"No", "Not", "Possible", "Suspected", "Planned", "Previous", "Previously", "Historical", "Unknown", "Pending", "Target", "Reference", "Training", "Estimated", "Risk", "Laptop", "May", "Could", "Proposed", "Awaiting", "Considered"}) {
		for sample in ([]struct {field, text: string}{{"2.03", "Weight: 64.2 kg."}, {"2.03b", "Height: 172 cm."}, {"5.01", "Device details:\nManufacturer: Medtronic"}, {"5.02", "Device details:\nModel: Azure"}, {"5.03", "Device details:\nSerial number: SN-001"}, {"6.01", "NYHA class II"}}) {
			c := E.Candidate{field = sample.field, snippet = strings.concatenate({qualifier, "\n", sample.text}), relation = "procedure"}
			testing.expect_value(t, len(E.suggestions(sample.field, c)), 0)
		}
	}
	c := E.Candidate{field = "2.03", snippet = "Weight: 64.2 kg.", relation = "historical"}
	testing.expect_value(t, len(E.suggestions("2.03", c)), 0)
	c.relation = "procedure"
	c.flags = []string{"Context truncated: read full capture"}
	testing.expect_value(t, len(E.suggestions("2.03", c)), 0)
	c.flags = []string{"Check OCR against image"}
	testing.expect_value(t, len(E.suggestions("2.03", c)), 0)
	c.flags = nil
	testing.expect_value(t, len(E.suggestions("2.03b", c)), 0)
}

@(test) explicit_labels_do_not_infer_devices_codes_or_classes :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	for sample in ([]struct {field, text: string}{
		{"5.01", "Medtronic device was discussed."},
		{"5.01", "Manufacturer: Medtronic"},
		{"5.02", "The Azure device was implanted."},
		{"5.03", "Serial number: SN-001"},
		{"5.03", "Device serial number: unknown"},
		{"5.03", "Device serial number: not recorded"},
		{"5.03", "Device serial number: N/A"},
		{"5.03", "Device serial number: SN-001 was replaced"},
		{"5.01", "Device manufacturer: Medtronic or Abbott"},
		{"5.03", "Device serial number: SN-001; model: Azure"},
		{"5.02", "Device model: Azure; serial number: SN-001"},
		{"5.01", "Device manufacturer: Medtronic: Model Azure"},
		{"5.01", strings.concatenate({"Device manufacturer: ", strings.repeat("A", 81)})},
		{"5.04", "A 25 mm valve was implanted."},
		{"7.01", "The duct was measuring 4 mm."},
		{"6.01", "Breathless on stairs."},
		{"6.01", "NYHA class II-III"},
		{"6.01", "NYHA class II/III"},
		{"6.01", "NYHA class II–III"},
		{"6.01", "NYHA class 2.5"},
		{"6.01", "NYHA class IIB"},
		{"6.01", "NYHA class V"},
		{"2.01", "Diagnosis: tetralogy of Fallot."},
		{"2.03", "Height: 172 cm."},
		{"2.03b", "Weight: 64.2 kg."},
		{"2.03", "Weight: 64.2 cm."},
	}) {
		c := E.Candidate{field = sample.field, snippet = sample.text, relation = "procedure"}
		testing.expect_value(t, len(E.suggestions(sample.field, c)), 0)
	}
	for sample in ([]struct {field, text, value: string}{
		{"5.01", "Device manufacturer: Boston Scientific", "Boston Scientific"},
		{"5.02", "Implant details:\nModel: Azure\nSerial number: 001A", "Azure"},
		{"5.03", "Pacemaker details:\nSerial number: 001-AB", "001-AB"},
		{"6.01", "NYHA: IV", "NYHA: IV"},
		{"6.01", "New York Heart Association class 2", "New York Heart Association class 2"},
	}) {
		c := E.Candidate{field = sample.field, snippet = sample.text, relation = "preprocedure"}
		values := E.suggestions(sample.field, c)
		testing.expect_value(t, len(values), 1)
		if len(values) == 1 {testing.expect_value(t, values[0], sample.value)}
	}
}

@(test) prepared_string_conflicts_remain_separate_and_new_evidence_reopens :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	r := add(fresh(&env), &env, capture("Device manufacturer: Medtronic"))
	id := candidate(r, "5.01").id
	d := E.Decision{status = "accepted", value = "Medtronic", reviewer = "SR", evidence = []string{id}}
	err: string
	r, err = E.review_field(r, "5.01", d, &env)
	testing.expect_value(t, err, "")
	testing.expect_value(t, r.fields[E.field_index(r, "5.01")].status, "accepted")
	c := capture("Device manufacturer: Abbott")
	c.documentId = "Another fictional procedure"
	c.documentDate = "2025-05-01"
	c.relation = "postprocedure"
	r = add(r, &env, c)
	values: []string
	for proposal in r.candidates {
		if proposal.field == "5.01" {values = E.concat(values, E.suggestions("5.01", proposal))}
	}
	testing.expect_value(t, len(E.unique(values)), 2)
	testing.expect(t, strings.contains(strings.join(E.field_warnings(r, "5.01"), " "), "Different source values"))
	testing.expect(t, strings.contains(strings.join(E.field_warnings(r, "5.01"), " "), "Capture order"))
	testing.expect_value(t, r.fields[E.field_index(r, "5.01")].status, "unreviewed")
	testing.expect(t, !strings.contains(E.export_csv(r), "\"accepted\",\"Medtronic\""))
}

@(test) prepared_identifiers_refuse_sentence_slices_wrapped_labels_and_prose :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	// Drive the real capture -> context_at -> candidate -> proposal path. Label
	// terms deliberately retrieve malformed lines too, instead of allowing a
	// missing dictionary match to make a refusal test vacuously successful.
	dict := E.Dictionary{sha256 = "label-pipeline-test", rows = []E.Dictionary_Row{
		{field = "5.01", field_name = "Device Manufacturer", search_term = "manufacturer"},
		{field = "5.02", field_name = "Device Model", search_term = "model"},
		{field = "5.03", field_name = "Device Serial Number", search_term = "serial number"},
	}}
	for sample in ([]struct {field, text: string}{
		{"5.01", "Device manufacturer: St. Jude Medical"},
		{"5.01", "Device manufacturer: Medtronic."},
		{"5.03", "Device serial number: SN-001."},
		{"5.03", "Device serial number: SN.001"},
		{"5.02", "Device model: Azure was removed"},
		{"5.01", "Device manufacturer: Medtronic was reported"},
		{"5.02", "Device model: Azure\nwas removed yesterday"},
		{"5.01", "Device manufacturer: Boston\nScientific"},
		{"5.03", "Device serial number:\nSN-001"},
		{"5.02", "Device model:\nAzure"},
		{"5.03", "Device serial number: ??SN-001"},
		{"5.02", "Device model: Azure?"},
		{"5.01", "Device manufacturer: unknown"},
	}) {
		r, create_err := E.new_case(dict, "SYN-LABELS", "2025-04-29", &env)
		assert(create_err == "")
		result, err := E.add_capture(r, capture(sample.text), dict, &env)
		testing.expect_value(t, err, "")
		testing.expect(t, len(result.record.candidates) > 0, "Malformed labels must still be retained for manual evidence review")
		for c in result.record.candidates {
			testing.expect_value(t, len(E.suggestions(c.field, c)), 0)
		}
	}
	for sample in ([]struct {field, text, value: string}{
		{"5.01", "Device manufacturer: Boston Scientific", "Boston Scientific"},
		{"5.02", "Device model: Azure", "Azure"},
		{"5.03", "Device serial number: SN-001", "SN-001"},
	}) {
		r, create_err := E.new_case(dict, "SYN-LABELS", "2025-04-29", &env)
		assert(create_err == "")
		result, err := E.add_capture(r, capture(sample.text), dict, &env)
		testing.expect_value(t, err, "")
		values := E.suggestions(sample.field, candidate(result.record, sample.field))
		testing.expect_value(t, len(values), 1)
		if len(values) == 1 {testing.expect_value(t, values[0], sample.value)}
	}
}

@(test) prepared_height_requires_body_measurement_not_equipment_length :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	for text in ([]string{
		"Catheter length: 25 cm.", "Device length: 25 cm.", "Vessel length: 25 cm.",
		"Length: 25 cm.", "Body length: 25 cm.", "Catheter height: 25 cm.",
		"Device height: 25 cm.", "Measurements:\nHeight: 172 cm\nCatheter length: 25 cm",
	}) {
		r := add(fresh(&env), &env, capture(text))
		count := 0
		for c in r.candidates {
			if c.field != "2.03b" {continue}
			count += 1
			testing.expect_value(t, len(E.suggestions("2.03b", c)), 0)
		}
		testing.expect(t, count > 0, "Dimensional evidence remains available for manual review")
	}
	for sample in ([]struct {text, value: string}{
		{"Height: 172 cm.", "172 cm"},
		{"Body height: 172 cm.", "172 cm"},
		{"Patient height: 1.72 m.", "1.72 m"},
	}) {
		r := add(fresh(&env), &env, capture(sample.text))
		values := E.suggestions("2.03b", candidate(r, "2.03b"))
		testing.expect_value(t, len(values), 1)
		if len(values) == 1 {testing.expect_value(t, values[0], sample.value)}
	}
	for text in ([]string{"Target weight: 64.2 kg.", "Estimated weight: 64.2 kg."}) {
		r := add(fresh(&env), &env, capture(text))
		testing.expect_value(t, len(E.suggestions("2.03", candidate(r))), 0)
	}
	r := add(fresh(&env), &env, capture("Height: 172 cm."))
	r = add(r, &env, capture("Height: 173 cm."))
	testing.expect(t, strings.contains(strings.join(E.field_warnings(r, "2.03b"), " "), "Different measurements"))
}
