package main

import "../engine"
import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:slice"
import "core:strings"
import "base:runtime"

request_arena: mem.Dynamic_Arena
storage_arena: mem.Dynamic_Arena
input: []byte
output: string
dictionary: engine.Dictionary
images: map[string]engine.Image_Reference
image_hashes: map[string]string
image_count: int
file_backed: bool
storage: mem.Allocator
Stored_Capture :: struct {caseId: string, value: engine.Capture}
captures: map[string]Stored_Capture

main :: proc() {
	mem.dynamic_arena_init(&request_arena)
	mem.dynamic_arena_init(&storage_arena)
	storage = mem.dynamic_arena_allocator(&storage_arena)
	images = make(map[string]engine.Image_Reference, storage)
	image_hashes = make(map[string]string, storage)
	captures = make(map[string]Stored_Capture, storage)
}
@(export)
engine_initialize :: proc "c" () {
	context = runtime.default_context()
	context.allocator = runtime.default_wasm_allocator()
	main()
}
@(export)
request_begin :: proc "c" (length: i32) -> uintptr {
	context = runtime.default_context()
	if length < 0 || length > 180_000_000 {
		return 0
	}
	mem.dynamic_arena_free_all(&request_arena)
	context.allocator = mem.dynamic_arena_allocator(&request_arena)
	input = make([]byte, int(length))
	output = ""
	return uintptr(raw_data(input))
}
@(export)
response_length :: proc "c" () -> i32 {
	return i32(len(output))
}

respond :: proc(value: any, error := "") -> uintptr {
	output = engine.encode(struct {result: any, error: string}{value, error})
	return uintptr(raw_data(output))
}

intern_image :: proc(image, digest: string) -> string {
	context.allocator = storage
	if token, exists := image_hashes[digest]; exists {return token}
	image_count += 1
	token := fmt.aprintf("lighten-image:%d", image_count)
	// Only validated descriptors live in WASM; encoded source bytes belong to
	// the host's memory/file repository and never accumulate in this instance.
	owned_digest := strings.clone(digest, storage)
	images[token] = {len(image), owned_digest}
	image_hashes[owned_digest] = token
	return token
}

own_capture :: proc(capture: engine.Capture) -> engine.Capture {
	result := capture
	for p in ([]^string{&result.id, &result.documentId, &result.documentDate, &result.relation, &result.text, &result.image, &result.created}) {
		p^ = strings.clone(p^, storage)
	}
	result.words = slice.clone(capture.words, storage)
	for &word in result.words {word.text = strings.clone(word.text, storage)}
	return result
}

wire_record :: proc(record: engine.Record, full := false) -> engine.Record {
	if !file_backed {return record}
	result := record
	result.captures = slice.clone(record.captures)
	for &cap in result.captures {
		stored, exists := captures[cap.id]
		if exists && stored.caseId == record.id && !full {
			cap = engine.Capture{id = cap.id}
			continue
		}
		if !exists || stored.caseId != record.id || engine.encode(stored.value) != engine.encode(cap) {
			owned := own_capture(cap)
			captures[owned.id] = Stored_Capture{strings.clone(record.id, storage), owned}
		}
	}
	return result
}

hydrate_record :: proc(record: ^engine.Record) -> bool {
	for &cap in record.captures {
		if file_backed {
			if stored, exists := captures[cap.id]; exists {
				if stored.caseId != record.id {return false}
				cap = stored.value
				continue
			}
		}
		image, ok := images[cap.image]
		if !ok {
			return false
		}
		cap.imageValidated = true
		cap.imageBytes = image.bytes
	}
	record.fileBacked = file_backed
	return true
}

decode :: proc(value: json.Value, ptr: ^$T) -> bool {
	return json.unmarshal_string(engine.encode(value), ptr, .JSON) == nil
}
@(export)
request_run :: proc "c" () -> uintptr {
	context = runtime.default_context()
	context.allocator = mem.dynamic_arena_allocator(&request_arena)
	context.temp_allocator = context.allocator
	value, parse_error := json.parse(string(input), .JSON)
	if parse_error != .None {
		return respond(nil, "Invalid engine request.")
	}
	req, ok := value.(json.Object)
	if !ok {
		return respond(nil, "Invalid engine request.")
	}
	op := engine.value_string(req["op"])
	env := engine.Environment{stamp = engine.value_string(req["stamp"]), seed = engine.value_string(req["seed"])}
	if strings.has_prefix(op, "workspace") {return workspace_dispatch(op, req, &env)}
	if op == "workflowNew" {return respond(engine.workflow_new())}
	if op == "workflowControls" {
		host: engine.Controls_Host
		if !decode(req["host"], &host) {return respond(nil, "Invalid browser resource state.")}
		return respond(engine.workflow_controls(host))
	}
	if op == "initialize" {
		context.allocator = storage
		if !decode(req["dictionary"], &dictionary) || dictionary.sha256 == "" {
			return respond(nil, "Invalid dictionary.")
		}
		return respond(true)
	}
	if op == "registerImage" {
		image := engine.value_string(req["image"])
		if !engine.valid_image(image) {
			return respond(nil, "Use a PNG, JPEG or WebP image.")
		}
		digest := engine.source_hash(image)
		id := intern_image(image, digest)
		return respond(struct {id, sha256: string, bytes: int}{id, digest, len(image)})
	}
	if op == "validateSource" {
		id := engine.value_string(req["id"])
		info, exists := images[id]
		image := engine.value_string(req["image"])
		if !exists || len(image) != info.bytes || engine.source_hash(image) != info.sha256 {
			return respond(nil, "Source image changed or is unavailable. Restore an intact evidence file.")
		}
		return respond(true)
	}
	if op == "forgetImage" {
		id := engine.value_string(req["id"])
		if info, exists := images[id]; exists {
			delete_key(&image_hashes, info.sha256)
			delete_key(&images, id)
		}
		return respond(true)
	}
	if op == "setSourceMode" {
		file_backed, _ = req["fileBacked"].(bool)
		return respond(true)
	}
	if op == "sourceLimits" {
		return respond(struct {bufferBytes, fileBytes, manifestBytes: int}{engine.IMAGE_BUFFER_BYTES, engine.MAX_ARCHIVE_BYTES, engine.MAX_MANIFEST_BYTES})
	}
	if op == "interpretationLimits" {return respond(struct {inputBytes, resultBytes: int}{engine.MAX_INTERPRETATION_INPUT, engine.MAX_INTERPRETATION_RESULT})}
	if op == "archiveFooter" {
		arg: struct {content: string, fileBytes, footerOffset: int}
		if !decode(req, &arg) {return respond(nil, "Invalid evidence footer request.")}
		result, err := engine.archive_footer(arg.content, arg.fileBytes, arg.footerOffset)
		return respond(result, err)
	}
	if op == "archiveManifest" {
		arg: struct {content, sha256, header: string, offset: int}
		if !decode(req, &arg) {return respond(nil, "Invalid evidence manifest request.")}
		result, err := engine.archive_manifest(arg.content, arg.sha256, arg.header, arg.offset)
		return respond(result, err)
	}
	if op == "newCase" {
		record, err := engine.new_case(dictionary, engine.value_string(req["reference"]), engine.value_string(req["procedureDate"]), &env)
		if _, scoped := req["scope"]; scoped && err == "" {
			scope: engine.Scope
			if !decode(req["scope"], &scope) {return respond(nil,"Invalid procedure details.")}
			record, err = engine.scope_case(record,scope)
		}
		return respond(wire_record(record), err)
	}
	if op == "streamDocument" {
		label, err := engine.stream_document(engine.value_string(req["stream"]),engine.value_string(req["name"]))
		return respond(label,err)
	}
	if op == "restoreJSON" {
		record, err := engine.restore_json(engine.value_string(req["serialized"]), dictionary, &env, images, file_backed)
		if err != "" {
			return respond(nil, err)
		}
		return respond(wire_record(record, true))
	}
	if op == "sessionNew" {
		return respond(engine.session_new())
	}
	if op == "sessionTransition" {
		s: engine.Session
		if !decode(req["session"], &s) {
			return respond(nil, "Invalid collection state.")
		}
		arg: struct {action, documentId, reason: string, now: f64, confirmed, gap, retained: bool, signature: Maybe(string), generation: int}
		if !decode(req["args"], &arg) {
			return respond(nil, "Invalid collection transition.")
		}
		result, err := engine.session_transition(s, arg.action, arg.now, arg.documentId, arg.confirmed, arg.reason, arg.gap, arg.signature, arg.generation, arg.retained)
		return respond(result, err)
	}
	if op == "dictionaryFields" {
		return respond(engine.dictionary_fields(dictionary))
	}
	if op == "captureDimensions" {
		arg: struct {width, height: int}
		if !decode(req, &arg) {return respond(nil, "Invalid source dimensions.")}
		result, err := engine.capture_dimensions(arg.width, arg.height)
		return respond(result, err)
	}
	if op == "validateCrop" {
		arg: struct {width, height: int}
		if !decode(req, &arg) {return respond(nil, "Invalid source dimensions.")}
		result, err := engine.crop_from_json(req["crop"], arg.width, arg.height)
		return respond(result, err)
	}
	if op == "sourceWordingNote" {return respond(engine.SOURCE_WORDING_NOTE)}
	if op == "sourceWordingAllowed" {
		c: engine.Candidate
		if !decode(req["candidate"], &c) {return respond(nil, "Invalid candidate.")}
		return respond(engine.source_wording_allowed(engine.value_string(req["field"]), c))
	}
	if op == "suggestions" {
		c: engine.Candidate
		if !decode(req["candidate"], &c) {
			return respond(nil, "Invalid candidate.")
		}
		return respond(engine.suggestions(engine.value_string(req["field"]), c))
	}
	if op == "wordsFromOCR" {
		arg: struct {data: engine.OCR_Data, width, height: int}
		if !decode(req["args"], &arg) {
			return respond(nil, "Invalid OCR result.")
		}
		return respond(engine.words_from_ocr(arg.data, arg.width, arg.height))
	}
	if op == "extractCandidates" {
		c: engine.Capture
		if !decode(req["input"], &c) {
			return respond(nil, "Invalid capture.")
		}
		dict := dictionary
		if custom, exists := req["dictionary"]; exists && !decode(custom, &dict) {
			return respond(nil, "Invalid dictionary.")
		}
		return respond(engine.extract_candidates(c, dict, &env))
	}
	record: engine.Record
	if !decode(req["record"], &record) || !hydrate_record(&record) {
		return respond(nil, "Invalid case/image reference.")
	}
	field := engine.value_string(req["field"])
	switch op {
	case "interpretationRequest":
		result, err := engine.interpretation_request(record)
		return respond(result, err)
	case "sourceNavigation":
		return respond(engine.source_navigation(record, engine.value_string(req["captureId"])))
	case "workflow":
		state: engine.Workflow_State
		event: engine.Workflow_Event
		host: engine.Workflow_Context
		if !decode(req["state"], &state) || !decode(req["event"], &event) || !decode(req["host"], &host) {return respond(nil, "Invalid workflow request.")}
		selection, selection_err := engine.source_selection_from_json(engine.object(req["event"])["selection"])
		if selection_err != "" {return respond(nil, selection_err)}
		event.selection = selection
		result := engine.workflow_transition(record, state, event, host, &env)
		if updated, has_update := result.record.?; has_update {result.record = wire_record(updated)}
		return respond(result)
	case "validateFileMode":
		record.fileBacked = true
		return respond(true, engine.check_case(record))
	case "scopeView": return respond(engine.scope_view(record))
	case "nextDocumentName":
		return respond(engine.next_document_name(record))
	case "addCapture", "validateCapture":
		c: engine.Capture
		if !decode(req["input"], &c) {
			return respond(nil, "Invalid capture.")
		}
		obj := engine.object(req["input"])
		c.samePatient, _ = obj["samePatient"].(bool)
		c.capturedAt = engine.value_string(obj["capturedAt"])
		image, exists := images[c.image]
		if !exists {return respond(nil, "Invalid source image reference.")}
		c.imageValidated = true
		c.imageBytes = image.bytes
		result, err := engine.add_capture(record, c, dictionary, &env)
		if op == "validateCapture" {return respond(err == "", err)}
		if err != "" {return respond(nil, err)}
		result.record = wire_record(result.record)
		return respond(result, err)
	case "saveDraft", "reviewField":
		d: engine.Decision
		if !decode(req["decision"], &d) {
			return respond(nil, "Invalid review decision.")
		}
		result: engine.Record
		err: string
		if op == "saveDraft" {
			result, err = engine.save_draft(record, field, d)
		} else {
			result, err = engine.review_field(record, field, d, &env)
		}
		return respond(wire_record(result), err)
	case "prepareSourceWording":
		selection, selection_err := engine.source_selection_from_json(req["selection"])
		if selection_err != "" {return respond(nil, selection_err)}
		result, err := engine.prepare_source_wording(record, field, engine.value_string(req["candidateId"]), selection, engine.value_string(req["reviewer"]))
		if err != "" {return respond(nil, err)}
		return respond(wire_record(result))
	case "attachEvidence":
		result, err := engine.attach_evidence(record, field, engine.value_string(req["captureId"]), engine.value_string(req["quote"]), &env)
		result.record = wire_record(result.record)
		return respond(result, err)
	case "recordCollectionEvent":
		meta := engine.object(req["metadata"])
		result, err := engine.collection_event(record, engine.value_string(req["type"]), engine.value_string(meta["documentId"]), engine.value_string(meta["reason"]), &env)
		return respond(wire_record(result), err)
	case "caseStats":
		return respond(engine.case_stats(record))
	case "fieldWarnings":
		return respond(engine.field_warnings(record, field))
	case "assessCapture":
		result, err := engine.assess_capture(record, engine.value_string(req["captureId"]))
		return respond(result, err)
	case "evidenceBoxes":
		return respond(engine.evidence_boxes(record, engine.value_string(req["candidateId"]), engine.value_string(req["captureId"])))
	case "exportCSV":
		return respond(engine.export_csv(record))
	case "serializeJSON":
		if err := engine.check_case(record); err != "" {
			return respond(nil, err)
		}
		return respond(engine.encode(record))
	}
	return respond(nil, "Unknown engine operation.")
}

workspace_dispatch :: proc(op: string, req: json.Object, env: ^engine.Environment) -> uintptr {
	if op == "workspaceControls" {
		host: engine.Workspace_Host
		if !decode(req["host"], &host) {return respond(nil, "Invalid reader state.")}
		return respond(engine.workspace_controls(host))
	}
	if op == "workspaceNew" {return respond(engine.workspace_new(env))}
	if op == "workspaceDemo" {return respond(engine.patient_demo())}
	if op == "workspaceModels" {
		result, err := engine.workspace_models(req["status"], req["tags"])
		return respond(result, err)
	}
	w, problem := engine.workspace_decode(req["workspace"])
	if problem != "" {return respond(nil, problem)}
	for &c in w.captures {
		image, ok := images[c.image]
		if !ok {return respond(nil, "Unknown workspace source image.")}
		c.imageValidated, c.imageBytes, c.imageDigest = true, image.bytes, image.sha256
	}
	if check_problem := engine.workspace_check(w); check_problem != "" {return respond(nil, check_problem)}
	switch op {
	case "workspaceRestore": return respond(w)
	case "workspaceNextDocument": return respond(engine.workspace_document_name(w))
	case "workspaceAdd":
		c: engine.Capture
		if !decode(req["input"], &c) {return respond(nil, "Invalid OCR capture.")}
		c.capturedAt = engine.value_string(engine.object(req["input"])["capturedAt"])
		image, ok := images[c.image]
		if !ok {return respond(nil, "Unknown new source image.")}
		c.imageValidated, c.imageBytes, c.imageDigest = true, image.bytes, image.sha256
		result, err := engine.workspace_add(w, c, env)
		return respond(result, err)
	case "workspaceGap":
		result, err := engine.workspace_gap(w, engine.value_string(req["documentId"]), engine.value_string(req["reason"]), env)
		return respond(result, err)
	case "workspaceTitle":
		w.title = engine.value_string(req["title"])
		return respond(w, engine.workspace_check(w))
	case "workspaceSearch": return respond(engine.workspace_search(w, engine.value_string(req["query"])))
	case "workspaceText": return respond(engine.workspace_text(w))
	case "workspaceView":
		warnings := make([]string, len(w.captures))
		for c, i in w.captures {warnings[i] = engine.workspace_warning(c)}
		stale := make([]bool, len(w.answers))
		hash := engine.workspace_snapshot(w)
		for answer, i in w.answers {stale[i] = answer.snapshot != hash}
		total, _ := engine.workspace_bytes(w)
		return respond(struct {bytes, maxBytes, maxCaptures: int, stale: []bool, warnings: []string}{total, engine.MAX_BYTES, engine.MAX_CAPTURES, stale, warnings})
	case "workspaceRequest", "workspaceHandoff", "workspacePlan":
		arg: struct {sourceIds: []string, task, question: string, model: engine.Workspace_Model, contextSize, replyTokens: int}
		if !decode(req, &arg) {return respond(nil, "Invalid AI task.")}
		if op == "workspaceHandoff" {
			result, err := engine.workspace_handoff(w, arg.sourceIds, arg.task, arg.question, env)
			return respond(result, err)
		}
		if op == "workspacePlan" {
			_, plan := engine.workspace_request_body(w, arg.sourceIds, arg.task, arg.question, arg.model, req["details"], arg.contextSize, arg.replyTokens)
			return respond(plan)
		}
		result, err := engine.workspace_request(w, arg.sourceIds, arg.task, arg.question, arg.model, req["details"], arg.contextSize, arg.replyTokens)
		return respond(result, err)
	case "workspaceReceive":
		request: engine.Workspace_Request
		if !decode(req["request"], &request) {return respond(nil, "Invalid AI request snapshot.")}
		result, err := engine.workspace_receive(w, request, engine.value_string(req["serialized"]), env, engine.value_string(req["gateway"]))
		return respond(result, err)
	}
	return respond(nil, "Unknown workspace operation.")
}
