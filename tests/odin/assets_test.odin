package lighten_tests

import E "../../src/engine"
import "core:crypto/hash"
import "core:encoding/base64"
import "core:encoding/hex"
import "core:encoding/json"
import "core:fmt"
import "core:mem"
import "core:os"
import "core:strings"
import "core:testing"

read_text :: proc(path: string) -> string {
	b, err := os.read_entire_file(path, context.allocator)
	assert(err == nil)
	return string(b)
}
@(test) offline_template_ids_and_browser_bindings :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	template := read_text("src/template.html")
	ui := read_text("src/browser/ui.js")
	ids: []string
	for match in E.regex_matches(template, `\bid="([^"]+)"`) {
		ids = E.add(ids, match.groups[1])
	}
	testing.expect_value(t, len(ids), len(E.unique(ids)))
	for match in E.regex_matches(ui, `\$\("([^"]+)"\)`) {
		testing.expect(t, E.contains(ids, match.groups[1]), match.groups[1])
	}
	for id in ([]string{"start-session", "pause-session", "resume-session", "capture-now", "change-document", "region-preview", "reading-status", "discard-pending", "previous-source", "next-source"}) {
		testing.expect(t, E.contains(ids, id))
	}
	controls := E.workflow_controls({})
	control_ids: []string
	for control in controls.controls {
		testing.expect(t, E.contains(ids, control.id), control.id)
		control_ids = E.add(control_ids, control.id)
	}
	testing.expect_value(t, len(control_ids), len(E.unique(control_ids)))
	// The optional model client has four explicit loopback paths. A whole
	// origin, wildcard, remote host or duplicate directive is a regression.
	policies := E.regex_matches(template, `connect-src [^;]*;`)
	testing.expect_value(t, len(policies), 1)
	testing.expect(t, strings.contains(template, "connect-src http://127.0.0.1:11434/api/status http://127.0.0.1:11434/api/tags http://127.0.0.1:11434/api/show http://127.0.0.1:11434/api/chat;"))
	testing.expect(t, strings.contains(template, "default-src 'none';"))
	for match in E.regex_matches(read_text("src/browser/workspace.js"), `\$\('([^']+)'\)`) {
		testing.expect(t, E.contains(ids, strings.concatenate({"ws-", match.groups[1]})), match.groups[1])
	}
	testing.expect(t, strings.contains(template, "Synthetic-data proof of concept"))
	testing.expect_value(t, len(E.regex_matches(template, `<(?:script|link|img)[^>]+(?:src|href)=["']https?:`)), 0)
}
@(test) artifact_embeds_wasm_and_keeps_budget :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	html := read_text("Lighten.html")
	testing.expect(t, len(html) <= 15_000_000)
	testing.expect(t, !strings.contains(html, "{{styles}}"))
	testing.expect(t, !strings.contains(html, "{{assets}}"))
	prefix := "globalThis.LightenAssets = "
	start := strings.index(html, prefix)+len(prefix)
	end := strings.index(html[start:], ";\n</script>")
	assets: struct {build, engineWasm, workerSource: string, dictionary: E.Dictionary}
	err := json.unmarshal_string(html[start:start+end], &assets, .JSON)
	testing.expect(t, err == nil)
	testing.expect_value(t, assets.build, strings.trim_space(read_text("VERSION")))
	testing.expect(t, strings.contains(assets.workerSource, "LightenOCRLanguage"))
	testing.expect_value(t, string(hex.encode(hash.hash_string(.SHA256, assets.workerSource))),
		string(hex.encode(hash.hash_string(.SHA256, read_text("src/vendor/ocr.worker.js")))))
	bytes, decode_err := base64.decode(assets.engineWasm)
	testing.expect(t, decode_err == nil)
	testing.expect(t, len(bytes) > 8 && string(bytes[:8]) == "\x00asm\x01\x00\x00\x00")
	testing.expect_value(t, len(assets.dictionary.rows), 648)
}
@(test) vendor_and_fictional_source_provenance :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	manifest: struct {assets: map[string]struct {sha256: string, bytes: int}}
	assert(json.unmarshal_string(read_text("src/vendor/manifest.json"), &manifest, .JSON) == nil)
	for name, asset in manifest.assets {
		text := read_text(fmt.aprintf("src/vendor/%s", name))
		testing.expect_value(t, len(text), asset.bytes)
		testing.expect_value(t, string(hex.encode(hash.hash_string(.SHA256, text))), asset.sha256)
	}
	source: struct {assets: []struct {image, sha256: string}}
	assert(json.unmarshal_string(read_text("tests/fixtures/source-manifest.json"), &source, .JSON) == nil)
	for asset in source.assets {
		data := read_text(fmt.aprintf("tests/fixtures/%s", asset.image))
		testing.expect(t, len(data) > 24 && data[1:4] == "PNG")
		testing.expect_value(t, string(hex.encode(hash.hash_string(.SHA256, data))), asset.sha256)
	}
}
@(test) imported_words_require_every_coordinate_and_offset :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	env := environment()
	c := capture("Weight: 64.2 kg.")
	c.words = []E.Word{{"Weight:", 0, 7, {0, 0, 30, 10}}}
	r := add(fresh(&env), &env, c)
	for key in ([]string{"start", "end", "x0", "y0", "x1", "y1"}) {
		raw, err := json.parse(E.encode(r), .JSON)
		assert(err == .None)
		word := E.object(E.array(E.object(E.array(E.object(raw)["captures"])[0])["words"])[0])
		if key == "start" || key == "end" {
			delete_key(&word, key)
		} else {
			box := E.object(word["bbox"])
			delete_key(&box, key)
		}
		_, restore_err := E.restore_json(E.encode(raw), dictionary(), &env)
		testing.expect(t, restore_err != "", key)
	}
}

@(test) synthetic_screenshot_set_preserves_sources_and_unique_images :: proc(t: ^testing.T) {
	arena: mem.Dynamic_Arena
	mem.dynamic_arena_init(&arena)
	defer mem.dynamic_arena_destroy(&arena)
	context.allocator = mem.dynamic_arena_allocator(&arena)
	context.temp_allocator = context.allocator
	manifest: struct {
		schema, sourceSha256, dictionarySha256: string,
		assets: []struct {
			image, text, sha256, textSha256, expectedQuote, documentDateText: string,
			sourcePage, width, height, bytes: int,
		},
	}
	root :: "tests/fixtures/synthetic-screenshots/"
	assert(json.unmarshal_string(read_text(root+"manifest.json"), &manifest, .JSON) == nil)
	testing.expect_value(t, manifest.schema, "lighten-synthetic-screenshots/1")
	testing.expect_value(t, manifest.sourceSha256, "04180e66a1dd4bc833d36b9c7c8be7d5ecd8f8061a02322e2ef623b583337b17")
	testing.expect_value(t, manifest.dictionarySha256, string(hex.encode(hash.hash_string(.SHA256, read_text("src/data/dictionary.json")))))
	testing.expect_value(t, len(manifest.assets), 40)
	hashes := make(map[string]bool)
	for asset, index in manifest.assets {
		testing.expect_value(t, asset.sourcePage, index+4)
		image := read_text(fmt.aprintf("%s%s", root, asset.image))
		text := read_text(fmt.aprintf("%s%s", root, asset.text))
		testing.expect_value(t, len(image), asset.bytes)
		testing.expect(t, len(image) > 24 && len(image) <= 10000000)
		testing.expect(t, image[:8] == "\x89PNG\r\n\x1a\n")
		// Independent fixed-size check for this A4/1700-pixel corpus.
		testing.expect(t, image[16:24] == "\x00\x00\x04\xb3\x00\x00\x06\xa4")
		testing.expect_value(t, asset.width, 1203)
		testing.expect_value(t, asset.height, 1700)
		testing.expect_value(t, asset.sha256, string(hex.encode(hash.hash_string(.SHA256, image))))
		testing.expect_value(t, asset.textSha256, string(hex.encode(hash.hash_string(.SHA256, text))))
		testing.expect(t, !hashes[asset.sha256])
		hashes[asset.sha256] = true
		testing.expect(t, asset.expectedQuote != "" && strings.contains(E.normalize(text), E.normalize(asset.expectedQuote)))
		testing.expect(t, asset.documentDateText != "" && strings.contains(text, "NOT A REAL PATIENT"))
	}
}
