package engine

import "core:crypto/sha2"
import "core:encoding/hex"
import "core:encoding/json"

ARCHIVE_SCHEMA :: "lighten-evidence/1"
IMAGE_BUFFER_BYTES :: 8_000_000
MAX_MANIFEST_BYTES :: MAX_METADATA_BYTES+1_000_000

Source_Entry :: struct {id: string, offset, bytes: int}
Archive_Footer :: struct {offset, bytes: int, sha256: string}
Archive_Manifest :: struct {caseId: string, record: json.Value, sources: []Source_Entry}

source_hash :: proc(content: string) -> string {
	state: sha2.Context_256
	sha2.init_256(&state)
	sha2.update(&state, transmute([]byte)content)
	digest: [sha2.DIGEST_SIZE_256]byte
	sha2.final(&state, digest[:])
	return string(hex.encode(digest[:]))
}
valid_source_hash :: proc(s: string) -> bool {
	if len(s) != 64 {return false}
	for c in s {if !(c >= '0' && c <= '9') && !(c >= 'a' && c <= 'f') {return false}}
	return true
}
archive_integer :: proc(o: json.Object, key: string, limit: int) -> (int, bool) {
	n, ok := o[key].(f64)
	if !ok || n < 0 || n > f64(limit) {return 0, false}
	value := int(n)
	return value, f64(value) == n
}
archive_footer :: proc(content: string, file_bytes, footer_offset: int) -> (Archive_Footer, string) {
	if file_bytes <= 0 || file_bytes > MAX_ARCHIVE_BYTES || footer_offset < 0 ||
		footer_offset+len(content)+1 != file_bytes || len(content) > 256 {
		return {}, "Invalid evidence file footer."
	}
	parsed, err := json.parse(content, .JSON)
	if err != .None {return {}, "Invalid evidence file footer."}
	o := object(parsed)
	version, version_ok := archive_integer(o, "lightenCheckpoint", 1)
	offset, offset_ok := archive_integer(o, "offset", MAX_ARCHIVE_BYTES)
	bytes, bytes_ok := archive_integer(o, "bytes", MAX_MANIFEST_BYTES)
	digest := value_string(o["sha256"])
	if !version_ok || version != 1 || !offset_ok || !bytes_ok || bytes <= 0 ||
		offset+bytes+1 != footer_offset || !valid_source_hash(digest) {
		return {}, "Invalid evidence file checkpoint."
	}
	return {offset, bytes, digest}, ""
}
archive_manifest :: proc(content, digest, header: string, manifest_offset: int) -> (Archive_Manifest, string) {
	if len(content) > MAX_MANIFEST_BYTES || source_hash(content) != digest {
		return {}, "Evidence checkpoint checksum does not match."
	}
	head, head_err := json.parse(header, .JSON)
	parsed, err := json.parse(content, .JSON)
	if head_err != .None || err != .None {return {}, "Invalid evidence manifest."}
	h, o := object(head), object(parsed)
	case_id := value_string(h["caseId"])
	record := object(o["record"])
	entries, entries_ok := o["sources"].(json.Array)
	if value_string(h["schema"]) != ARCHIVE_SCHEMA || value_string(o["schema"]) != ARCHIVE_SCHEMA ||
		case_id == "" || !valid_text(case_id, 100) || value_string(o["caseId"]) != case_id ||
		value_string(record["id"]) != case_id || value_string(record["schema"]) != SCHEMA ||
		!entries_ok || len(entries) > MAX_ARCHIVE_CAPTURES {
		return {}, "Evidence file belongs to another case or has invalid sources."
	}
	result := Archive_Manifest{caseId = case_id, record = o["record"]}
	seen := make(map[string]bool)
	previous_end := len(header)+1
	result.sources = make([]Source_Entry, len(entries))
	for item, i in entries {
		entry := object(item)
		id := value_string(entry["id"])
		offset, offset_ok := archive_integer(entry, "offset", MAX_ARCHIVE_BYTES)
		bytes, bytes_ok := archive_integer(entry, "bytes", 16_000_000)
		if !valid_source_hash(id) || seen[id] || !offset_ok || !bytes_ok || bytes <= 0 ||
			offset < previous_end || offset+bytes > manifest_offset {
			return {}, "Invalid or overlapping evidence image ranges."
		}
		seen[id] = true
		previous_end = offset+bytes
		result.sources[i] = {id, offset, bytes}
	}
	captures, captures_ok := record["captures"].(json.Array)
	if !captures_ok || len(captures) > MAX_ARCHIVE_CAPTURES {return {}, "Invalid evidence capture list."}
	for capture in captures {
		if !seen[value_string(object(capture)["image"])] {return {}, "Missing evidence image."}
	}
	return result, ""
}
