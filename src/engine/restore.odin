package engine

import "core:encoding/json"
import "core:strings"

object :: proc(v: json.Value) -> json.Object {
	o, _ := v.(json.Object)
	return o
}

array :: proc(v: json.Value) -> []json.Value {
	a, _ := v.(json.Array)
	return a[:]
}

has_strings :: proc(o: json.Object, keys: []string, limit := 2000) -> bool {
	for key in keys {
		v, ok := o[key].(string)
		if !ok || !valid_text(v, limit) {
			return false
		}
	}
	return true
}

string_array :: proc(v: json.Value, max_length: int, limit := 2000) -> bool {
	a, ok := v.(json.Array)
	if !ok || len(a) > max_length {
		return false
	}
	for item in a {
		s, is_string := item.(string)
		if !is_string || !valid_text(s, limit) {
			return false
		}
	}
	return true
}
// Reject missing/wrongly typed boundary values before typed decoding, including
// absent arrays and null booleans. Typed zero values are not input validation.
capture_shape :: proc(v: json.Value) -> bool {
	o, ok := v.(json.Object)
	if !ok {
		return false
	}
	if !has_strings(o, []string{"documentId", "documentDate", "relation"}, 160) || !has_strings(o, []string{"text"}, MAX_TEXT) || !has_strings(o, []string{"image"}, 16_000_000) {
		return false
	}
	for key in ([]string{"width", "height"}) {
		n, is_number := o[key].(f64)
		if !is_number || n <= 0 || n > 2_100_000 || n != f64(int(n)) {
			return false
		}
	}
	if confidence, exists := o["confidence"]; !exists {
		return false
	} else {
		#partial switch n in confidence {
		case json.Null:
		case f64:
			if n < 0 || n > 100 {
				return false
			}
		case:
			return false}
	}
	if w, exists := o["words"]; exists {
		a, is_array := w.(json.Array)
		if !is_array || len(a) > 50_000 {
			return false
		}
		for word in a {
			obj := object(word)
			if !has_strings(obj, []string{"text"}, 2000) {
				return false
			}
			for key in ([]string{"start", "end"}) {
				n, is_offset := obj[key].(f64)
				if !is_offset || n < 0 || n > MAX_TEXT || n != f64(int(n)) {
					return false
				}
			}
			box, is_object := obj["bbox"].(json.Object)
			if !is_object {
				return false
			}
			for key in ([]string{"x0", "y0", "x1", "y1"}) {
				if _, is_coordinate := box[key].(f64); !is_coordinate {
					return false
				}
			}
		}
	}
	return true
}

decision_shape :: proc(v: json.Value) -> bool {
	o, ok := v.(json.Object)
	return ok && has_strings(o, []string{"field", "status", "value", "code", "reviewer", "note"}) && string_array(o["evidence"], 50_000, 100)
}

restore_json :: proc(serialized: string, dictionary: Dictionary, env: ^Environment, image_table: map[string]Image_Reference = nil, file_backed := false) -> (Record, string) {
	if len(serialized) > 180_000_000 {
		return {}, "Session file too large."
	}
	source, parse_error := json.parse(serialized, .JSON)
	if parse_error != .None {
		return {}, "Invalid case JSON."
	}
	o, ok := source.(json.Object)
	if !ok || value_string(o["schema"]) != SCHEMA || value_string(o["dictionaryHash"]) != dictionary.sha256 {
		return {}, "Case format/dictionary does not match Lighten (lighten/2). Older formats are not supported."
	}
	if !has_strings(o, []string{"id", "created"}, 100) || !has_strings(o, []string{"reference"}, 120) || !has_strings(o, []string{"procedureDate"}, 10) {
		return {}, "Invalid or oversized text."
	}
	captures, cap_ok := o["captures"].(json.Array)
	candidates, cand_ok := o["candidates"].(json.Array)
	fields, field_ok := o["fields"].(json.Array)
	history, hist_ok := o["history"].(json.Array)
	if !cap_ok || len(captures) > (MAX_ARCHIVE_CAPTURES if file_backed else MAX_CAPTURES) {
		return {}, "Invalid capture list."
	}
	if !cand_ok || len(candidates) >= 50_000 {
		return {}, "Invalid candidates."
	}
	if !field_ok || len(fields) != len(dictionary_fields(dictionary)) {
		return {}, "Invalid field list."
	}
	if !hist_ok || len(history) >= 20_000 || json_size(history) >= 20_000_000 {
		return {}, "Invalid history."
	}
	for c in captures {
		if !capture_shape(c) || !has_strings(object(c), []string{"id", "created"}, 100) {
			return {}, "Invalid saved capture."
		}
	}
	for c in candidates {
		v := object(c)
		if !has_strings(v, []string{"id"}, 100) || !has_strings(v, []string{"field"}, 20) || !has_strings(v, []string{"snippet"}, MAX_TEXT) || !has_strings(v, []string{"documentId"}, 160) || !has_strings(v, []string{"documentDate", "relation"}, 20) {
			return {}, "Invalid candidate details."
		}
		if !string_array(v["captureIds"], MAX_BYTES, 100) {
			return {}, "Evidence does not belong to its source."
		}
		for key in ([]string{"matches", "hints", "notes", "flags"}) {
			if !string_array(v[key], 1999, 20_000) {
				return {}, "Invalid candidate details."
			}
		}
		if kind, exists := v["kind"]; exists && value_string(kind) != "manual" {
			return {}, "Invalid evidence kind."
		}
	}
	for f in fields {
		if !decision_shape(f) || !has_strings(object(f), []string{"reviewedAt"}, 100) {
			return {}, "Invalid saved field decision."
		}
	}
	if drafts, exists := o["drafts"]; exists {
		a, is_array := drafts.(json.Array)
		if !is_array || len(a) > len(fields) {
			return {}, "Invalid field drafts."
		}
		for d in a {
			if !decision_shape(d) {
				return {}, "Invalid field drafts."
			}
		}
	}
	for e in history {
		v, is_object := e.(json.Object)
		if !is_object || !has_strings(v, []string{"at", "action"}, 100) {
			return {}, "Invalid history entry."
		}
		if strings.has_prefix(value_string(v["action"]), "collection_") {
			for key in ([]string{"documentId", "reason"}) {
				if item, exists := v[key]; exists {
					s, is_string := item.(string)
					limit := 160 if key == "documentId" else 500
					if !is_string || !valid_text(s, limit) {
						return {}, "Invalid history entry."
					}
				}
			}
		}
	}
	record: Record
	if err := json.unmarshal_string(serialized, &record, .JSON); err != nil {
		return {}, "Invalid saved case data."
	}
	if image_table != nil {
		for &cap in record.captures {
			image, exists := image_table[cap.image]
			if !exists {
				return {}, "Invalid case/image reference."
			}
			cap.imageValidated = true
			cap.imageBytes = image.bytes
		}
	}
	record.fileBacked = file_backed
	if trim(record.reference) == "" || !valid_date(record.procedureDate) {
		return {}, "Invalid case reference or procedure date."
	}
	if _, problem := scope_from(record); problem != "" {return {}, problem}
	record.reference = trim(record.reference)
	ids := make(map[string]bool)
	for &c in record.captures {
		if ids[c.id] {
			return {}, "Duplicate capture ID."
		}
		ids[c.id] = true
		if err := validate_capture(c, true); err != "" {
			return {}, err
		}
		c.metadataBytes = capture_metadata_size(c)
	}
	ids = make(map[string]bool)
	normalized_count := 0
	for &c in record.candidates {
		if ids[c.id] {
			return {}, "Duplicate evidence ID."
		}
		ids[c.id] = true
		if field_index(record, c.field) < 0 {
			return {}, "Unknown candidate field."
		}
		if !contains(RELATIONS, c.relation) || !valid_date(c.documentDate) {
			return {}, "Invalid candidate relationship/date."
		}
		if len(c.captureIds) == 0 || normalize(c.snippet) == "" {
			return {}, "Evidence does not belong to its source."
		}
		for id in c.captureIds {
			index := capture_index(record, id)
			if index < 0 {
				return {}, "Evidence does not belong to its source."
			}
			cap := record.captures[index]
			if !candidate_source(c, cap) || !strings.contains(normalize(cap.text), normalize(c.snippet)) {
				return {}, "Evidence does not belong to its source."
			}
		}
		refs := unique(c.captureIds)
		normalized_count += len(c.captureIds)-len(refs)
		c.captureIds = refs
	}
	expected := dictionary_fields(dictionary)
	model := current_model(record)
	ids = make(map[string]bool)
	for &f in record.fields {
		if ids[f.field] {
			return {}, "Duplicate field."
		}
		ids[f.field] = true
		found := false
		for spec in expected {
			if spec.field == f.field {
				f.name = spec.name
				found = true
				break
			}
		}
		if !found {
			return {}, "Unknown field."
		}
		if err := validate_decision(record, f.field, as_decision(f), false); err != "" {
			return {}, err
		}
		if f.status == "unreviewed" {continue}
		if problem := stored_approval_problem(record, f, &model); problem.message != "" {
			if f.status == "accepted" {
				f.status = "unreviewed"
			} else {
				return {}, "Invalid saved field decision."
			}
		}
	}
	ids = make(map[string]bool)
	for d in record.drafts {
		if ids[d.field] {
			return {}, "Duplicate field draft."
		}
		ids[d.field] = true
		if err := validate_decision(record, d.field, as_decision(d), false); err != "" {
			return {}, err
		}
	}
	record.drafts = reopen_conflicting_drafts(record, record.candidates)
	record.drafts = reopen_model_drafts(record, &model)
	for event in record.history {
		entry := object(event)
		if value_string(entry["action"]) != "model_interpretation" {continue}
		result, err := interpretation_parse_result(encode(entry["result"]))
		if err != "" {return {}, err}
		if problem := interpretation_result_problem(record, result, false); problem != "" {return {}, problem}
	}
	// Opening an unchanged case is a read, not a history mutation. Otherwise a
	// valid download at the entry/byte limit cannot reopen, or repeated reopening
	// alone exhausts its capacity. Repairs still require an explicit audit entry.
	if normalized_count > 0 {
		event := object(as_value(struct {at, action: string}{env.stamp, "session_restored"}))
		event["normalizedSourceReferences"] = f64(normalized_count)
		record.history = add(record.history, json.Value(event))
	}
	return record, check_case(record)
}
