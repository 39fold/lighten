package engine

import "core:encoding/json"
import "core:encoding/base64"
import "core:fmt"
import "core:io"
import "core:math"
import "core:strconv"
import "core:strings"

valid_text :: proc(s: string, limit := 2000) -> bool {
	return utf16_length(s) <= limit
}

source_selection_offset :: proc(value: json.Value) -> (int, bool) {
	#partial switch number in value {
	case f64:
		if math.is_nan(number) || math.is_inf(number) || number < 0 || number > MAX_TEXT {return 0, false}
		return int(number), f64(int(number)) == number
	case i64:
		if number < 0 || number > MAX_TEXT {return 0, false}
		return int(number), true
	case:
		return 0, false
	}
}

// A missing JSON member is a nil union; explicit JSON null is a json.Null arm.
// Both mean the full passage. Objects must specify both integer offsets exactly.
source_selection_from_json :: proc(value: json.Value) -> (Maybe(Source_Selection), string) {
	if value == nil {return nil, ""}
	if _, is_null := value.(json.Null); is_null {return nil, ""}
	object, shape_ok := value.(json.Object)
	if !shape_ok || len(object) != 2 {return nil, "Invalid source selection."}
	start, start_ok := source_selection_offset(object["start"])
	end, end_ok := source_selection_offset(object["end"])
	if !start_ok || !end_ok {return nil, "Invalid source selection."}
	return Source_Selection{start, end}, ""
}

capture_dimensions :: proc(width, height: int) -> (Capture_Dimensions, string) {
	if width <= 0 || height <= 0 || width > MAX_SOURCE_PIXELS || height > MAX_SOURCE_PIXELS/width {
		return {}, "Share a smaller window or select a smaller source image."
	}
	if height <= MAX_CAPTURE_PIXELS/width {return {width, height, false}, ""}
	scale := math.sqrt(f64(MAX_CAPTURE_PIXELS)/f64(width*height))
	w := min(MAX_CAPTURE_PIXELS, max(1, int(f64(width)*scale)))
	h := min(max(1, int(f64(height)*scale)), MAX_CAPTURE_PIXELS/w)
	return {w, h, true}, ""
}

valid_date :: proc(s: string) -> bool {
	if s == "" {
		return true
	}
	if len(s) != 10 || s[4] != '-' || s[7] != '-' {
		return false
	}
	for c, i in s {
		if i != 4 && i != 7 && (c < '0' || c > '9') {
			return false
		}
	}
	y, _ := strconv.parse_int(s[:4])
	m, _ := strconv.parse_int(s[5:7])
	d, _ := strconv.parse_int(s[8:])
	if m < 1 || m > 12 {
		return false
	}
	days := [12]int{31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
	if y%4 == 0 && (y%100 != 0 || y%400 == 0) {
		days[1] = 29
	}
	return d > 0 && d <= days[m-1]
}

valid_timestamp :: proc(s: string) -> bool {
	// Persisted capture times are ISO 8601 UTC. Do not accept normalized bad dates.
	if len(s) != 20 && len(s) != 24 {
		return false
	}
	if !valid_date(s[:10]) || s[10] != 'T' || s[13] != ':' || s[16] != ':' || s[len(s)-1] != 'Z' {
		return false
	}
	for part in ([]Span{{11, 13}, {14, 16}, {17, 19}}) {
		for c in s[part.start:part.end] {
			if c < '0' || c > '9' {
				return false
			}
		}
	}
	h, _ := strconv.parse_int(s[11:13])
	m, _ := strconv.parse_int(s[14:16])
	sec, _ := strconv.parse_int(s[17:19])
	if len(s) == 24 {
		if s[19] != '.' {
			return false
		}
		for c in s[20:23] {
			if c < '0' || c > '9' {
				return false
			}
		}
	}
	return h < 24 && m < 60 && sec < 60
}

valid_image :: proc(s: string) -> bool {
	prefix := ""
	for kind in ([]string{"png", "jpeg", "webp"}) {
		p := fmt.aprintf("data:image/%s;base64,", kind)
		if strings.has_prefix(s, p) {
			prefix = p
			break
		}
	}
	if prefix == "" || len(s) <= len(prefix) || len(s) > 16_000_000 {
		return false
	}
	bytes, err := base64.decode(s[len(prefix):], options = {.Strict})
	defer delete(bytes)
	if err != nil {
		return false
	}
	// Check encoding and declared media type here. The browser must also decode
	// every imported image and verify its dimensions before installing the case.
	switch prefix {
	case "data:image/png;base64,":
		return len(bytes) >= 33 && string(bytes[:8]) == "\x89PNG\r\n\x1a\n" && string(bytes[12:16]) == "IHDR"
	case "data:image/jpeg;base64,":
		return len(bytes) >= 4 && string(bytes[:3]) == "\xff\xd8\xff"
	case "data:image/webp;base64,":
		return len(bytes) >= 16 && string(bytes[:4]) == "RIFF" && string(bytes[8:12]) == "WEBP"
	}
	return false
}

valid_box :: proc(b: Box, width, height: int) -> bool {
	for n in ([]f64{b.x0, b.y0, b.x1, b.y1}) {
		if math.is_nan(n) || math.is_inf(n) {
			return false
		}
	}
	return b.x0 >= 0 && b.y0 >= 0 && b.x1 > b.x0 && b.y1 > b.y0 && b.x1 <= f64(width) && b.y1 <= f64(height)
}

validate_words :: proc(words: []Word, content: string, width, height: int) -> string {
	if len(words) > 50_000 {
		return "Invalid OCR coordinates."
	}
	if len(words) == 0 {return ""}

	// Imported words may arrive out of order. Index the text once and mark
	// the invalid boundary between the two halves of each surrogate pair.
	offsets := make([]int, utf16_length(content) + 1)
	defer delete(offsets)
	unit := 0
	for r, i in content {
		offsets[unit] = i
		unit += 1
		if r > 0xffff {
			offsets[unit] = -1
			unit += 1
		}
	}
	offsets[unit] = len(content)
	for word in words {
		if word.start < 0 || word.end <= word.start || word.end > unit {
			return "OCR word does not match its source."
		}
		a, b := offsets[word.start], offsets[word.end]
		if a < 0 || b < 0 || !valid_text(word.text) || content[a:b] != word.text {
			return "OCR word does not match its source."
		}
		if !valid_box(word.bbox, width, height) {
			return "OCR coordinates are outside the image."
		}
	}
	return ""
}

validate_capture :: proc(input: Capture, confirmed: bool) -> string {
	if input.capturedAt != "" && !valid_timestamp(input.capturedAt) {
		return "Invalid capture timestamp."
	}
	if trim(input.documentId) == "" || !valid_text(input.documentId, 160) {
		return "Enter a document identifier/title."
	}
	if input.documentId != trim(input.documentId) {
		return "Remove leading/trailing spaces from the document name."
	}
	if !valid_date(input.documentDate) {
		return "Use a valid document date."
	}
	if !contains(RELATIONS, input.relation) {
		return "Invalid episode relationship."
	}
	if trim(input.text) == "" || !valid_text(input.text, MAX_TEXT) {
		return "No OCR text found. Try a clearer crop."
	}
	if !confirmed {
		return "Confirm that the capture belongs to this case."
	}
	if input.width <= 0 || input.height <= 0 || input.width > MAX_CAPTURE_PIXELS || input.height > MAX_CAPTURE_PIXELS/input.width {
		return "Crop the screenshot to at most 2.1 million pixels before reading."
	}
	if err := validate_words(input.words, input.text, input.width, input.height); err != "" {
		return err
	}
	if (input.imageValidated && (input.imageBytes <= 0 || input.imageBytes > 16_000_000)) ||
		(!input.imageValidated && !valid_image(input.image)) {
		return "Use a PNG, JPEG or WebP image."
	}
	if n, ok := input.confidence.?; ok && (math.is_nan(n) || math.is_inf(n) || n < 0 || n > 100) {
		return "Invalid OCR confidence."
	}
	return ""
}

Decision_Problem :: struct {message, control: string}

validate_decision :: proc(record: Record, field: string, d: Decision, confirming: bool) -> string {
	return decision_problem(record, field, d, confirming).message
}

decision_problem :: proc(record: Record, field: string, d: Decision, confirming: bool) -> Decision_Problem {
	if field_index(record, field) < 0 {
		return {"Unknown field.", "field-heading"}
	}
	if !contains(STATUSES, d.status) {
		return {"Invalid review status.", "decision"}
	}
	for item in ([]struct {text, control: string}{{d.value, "value"}, {d.code, "code"}, {d.reviewer, "reviewer"}, {d.note, "review-note"}}) {
		if !valid_text(item.text) {return {"Invalid or oversized text.", item.control}}
	}
	if len(d.evidence) != len(unique(d.evidence)) {
		return {"Select evidence belonging to this field.", "candidates"}
	}
	for id in d.evidence {
		index := candidate_index(record, id)
		if index < 0 || record.candidates[index].field != field {
			return {"Select evidence belonging to this field.", "candidates"}
		}
	}
	if !confirming {
		return {}
	}
	if d.status == "accepted" {
		if trim(d.value) == "" {
			return {"Enter a reviewed value.", "value"}
		}
		if len(d.evidence) == 0 {
			for c in record.candidates {
				if c.field == field {return {"Tick Keep as evidence on the passage that supports your value.", "candidates"}}
			}
			if len(record.captures) == 0 {return {"Capture a screenshot showing your value or defer this field.", "add-more"}}
			return {"Your value is still a draft. Highlight the supporting sentence, then choose Link selected text.", "manual-source-text"}
		}
		if size_field(field) && !valid_size_value(d.value) {
			return {"Name the device or structure and enter one positive size in mm. Use a decimal point for fractions.", "value"}
		}
		if field == "2.03" || field == "2.03b" {
			pattern := `^\s*([0-9]+(?:\.[0-9]+)?)\s*kg\s*$` if field == "2.03" else `^\s*([0-9]+(?:\.[0-9]+)?)\s*(?:cm|m)\s*$`
			matches := regex_matches(d.value, pattern)
			valid := false
			if len(matches) > 0 {
				n, _ := strconv.parse_f64(matches[0].groups[1])
				valid = n > 0
			}
			if !valid {
				return {"Enter a positive weight in kg, for example 64.2 kg." if field == "2.03" else "Enter a positive height in cm or m, for example 172 cm.", "value"}
			}
		}
	}
	if d.status != "unreviewed" && trim(d.reviewer) == "" {
		return {"Enter reviewer initials.", "reviewer"}
	}
	if d.status == "unknown" || d.status == "not_applicable" {
		if trim(d.note) == "" {
			return {"Explain why this field is unknown or not applicable.", "review-note"}
		}
		if trim(d.value) != "" || trim(d.code) != "" {
			return {"Clear value and code for unknown/not applicable.", "review-note"}
		}
	}
	return {}
}

// Count JSON bytes without allocating a serialized case or copying retained images.
capture_metadata_size :: proc(capture: Capture) -> int {
	metadata := capture
	metadata.image = ""
	return json_size_metadata(metadata)
}

record_metadata_size :: proc(record: Record, image_refs := false) -> int {
	shell := record
	shell.captures = nil
	bytes := json_size_metadata(shell)+max(0, len(record.captures)-1)
	for capture in record.captures {
		bytes += capture.metadataBytes if capture.metadataBytes > 0 else capture_metadata_size(capture)
		if image_refs {bytes += len(capture.image)}
	}
	return bytes
}

Byte_Counter :: struct {n: int}
count_write :: proc(data: rawptr, mode: io.Stream_Mode, p: []byte, offset: i64, whence: io.Seek_From) -> (i64, io.Error) {
	if mode == .Write {
		(cast(^Byte_Counter)data).n += len(p)
		return i64(len(p)), nil
	}
	return 0, nil
}

json_size :: proc(value: any) -> int {
	if record, ok := value.(Record); ok {
		// Image data URLs are validated ASCII without JSON escapes. Count them
		// directly rather than scanning/copying every retained image on updates.
		images := 0
		seen: map[string]bool
		if record.fileBacked {seen = make(map[string]bool)}
		for capture in record.captures {
			if !record.fileBacked || !seen[capture.image] {
				images += capture.imageBytes if capture.imageValidated else len(capture.image)
				if record.fileBacked {seen[capture.image] = true}
			}
		}
		return images+record_metadata_size(record)
	}
	return json_size_metadata(value)
}

json_size_metadata :: proc(value: any) -> int {
	count: Byte_Counter
	err := json.marshal_to_writer(io.Writer{data = &count, procedure = count_write}, value, {spec = .JSON})
	assert(err == nil)
	return count.n
}

case_stats :: proc(record: Record) -> Stats {
	gaps := 0
	for event in record.history {
		if obj, ok := event.(json.Object); ok && value_string(obj["action"]) == "collection_gap" {
			gaps += 1
		}
	}
	return {len(record.captures), MAX_ARCHIVE_CAPTURES if record.fileBacked else MAX_CAPTURES,
		json_size(record), MAX_ARCHIVE_BYTES if record.fileBacked else MAX_BYTES, gaps,
		record_metadata_size(record, record.fileBacked), MAX_METADATA_BYTES if record.fileBacked else MAX_BYTES}
}

check_case :: proc(record: Record) -> string {
	if len(record.captures) > (MAX_ARCHIVE_CAPTURES if record.fileBacked else MAX_CAPTURES) {
		return "Capture limit reached. Save your work before continuing."
	}
	if len(record.history) >= 20_000 || json_size(record.history) >= 20_000_000 {
		return "Review history limit reached. Download your work before continuing."
	}
	if record.fileBacked && record_metadata_size(record, true) > MAX_METADATA_BYTES {
		return "Case metadata limit reached. Save your evidence file before continuing."
	}
	if len(record.candidates) >= 50_000 || json_size(record) > (MAX_ARCHIVE_BYTES if record.fileBacked else MAX_BYTES) {
		return "Case is too large. Download your work and start a new case with smaller captures."
	}
	return ""
}
