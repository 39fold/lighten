package main

import E "../src/engine"
import "core:crypto/hash"
import "core:encoding/base64"
import "core:encoding/hex"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

fail :: proc(message: string) -> ! {
	fmt.eprintln(message)
	os.exit(1)
}

read :: proc(path: string) -> string {
	data, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fail(fmt.aprintf("Cannot read %s: %v", path, err))
	}
	return string(data)
}

write :: proc(path, data: string) {
	if err := os.write_entire_file(path, data); err != nil {
		fail(fmt.aprintf("Cannot write %s: %v", path, err))
	}
}

sha256 :: proc(data: string) -> string {
	return string(hex.encode(hash.hash_string(.SHA256, data)))
}

replace :: proc(s, from, to: string) -> string {
	out, _ := strings.replace_all(s, from, to)
	return out
}

execute :: proc(command: []string) {
	state, out, err, launch_err := os.process_exec({command = command}, context.allocator)
	if len(out) > 0 {
		fmt.print(string(out))
	}
	if len(err) > 0 {
		fmt.eprint(string(err))
	}
	if launch_err != nil || !state.success {
		fail(fmt.aprintf("Command failed: %s (%v)", strings.join(command, " "), launch_err))
	}
}

dictionary :: proc() -> E.Dictionary {
	text := read("src/data/dictionary.json")
	rows: []E.Dictionary_Row
	if json.unmarshal_string(text, &rows, .JSON) != nil {
		fail("Invalid dictionary JSON.")
	}
	dict := E.Dictionary{sha256(text), rows}
	if len(rows) != 648 || len(E.dictionary_fields(dict)) != 32 {
		fail("Unexpected dictionary dimensions; change the contract deliberately.")
	}
	return dict
}

inline :: proc(s: string) -> string {
	// Protect inline script boundaries, including mixed-case source text.
	lower := strings.to_lower(s)
	b: strings.Builder
	cursor := 0
	for {
		index := strings.index(lower[cursor:], "</script")
		if index < 0 {
			strings.write_string(&b, s[cursor:])
			break
		}
		index += cursor
		strings.write_string(&b, s[cursor:index])
		strings.write_string(&b, "<\\/")
		cursor = index+2
	}
	return strings.to_string(b)
}

verify_vendor :: proc() {
	manifest: struct {assets: map[string]struct {sha256: string, bytes: int}}
	if json.unmarshal_string(read("src/vendor/manifest.json"), &manifest, .JSON) != nil {
		fail("Invalid vendor manifest.")
	}
	for name, asset in manifest.assets {
		contents := read(fmt.aprintf("src/vendor/%s", name))
		if sha256(contents) != asset.sha256 || len(contents) != asset.bytes {
			fail(fmt.aprintf("Vendor checksum/size mismatch: %s", name))
		}
	}
}

compile_wasm :: proc() {
	version, out, _, version_err := os.process_exec({command = []string{"odin", "version"}}, context.allocator)
	if version_err != nil || !version.success || strings.trim_space(string(out)) != strings.concatenate({"odin version ", strings.trim_space(read("odin-version.txt"))}) {
		fail("Odin does not match odin-version.txt. Use the pinned compiler, or validate and update the toolchain deliberately.")
	}
	if err := os.make_directory_all(".build"); err != nil && !os.exists(".build") {
		fail("Cannot create .build.")
	}
	root_state, root_out, _, root_err := os.process_exec({command = []string{"odin", "root"}}, context.allocator)
	cwd, cwd_err := os.get_working_directory(context.allocator)
	if root_err != nil || !root_state.success || strings.trim_space(string(root_out)) == "" || cwd_err != nil {
		fail("Cannot resolve compiler/project paths for reproducible WASM.")
	}
	// Keep assertion source locations without embedding developer/runner paths.
	compiler_root := strings.trim_right(strings.trim_space(string(root_out)), "/\\")
	execute([]string{"odin", "build", "src/wasm", "-target:freestanding_wasm32", "-o:size", "-vet", "-warnings-as-errors", "-out:.build/engine.wasm", "-extra-linker-flags:--max-memory=805306368", fmt.aprintf("-path-prefix-map:%s=.", cwd), fmt.aprintf("-path-prefix-map:%s=odin", compiler_root)})
	bytes := read(".build/engine.wasm")
	if len(bytes) < 8 || bytes[:8] != "\x00asm\x01\x00\x00\x00" {
		fail("Invalid compiled WASM artifact.")
	}
}

render_app :: proc() -> string {
	verify_vendor()
	dict := dictionary()
	worker_source := read("src/vendor/ocr.worker.js")
	pages: []string
	for page in ([]int{4,25,32,33,34,35,43}) {
		pages = E.add(pages, base64.encode(transmute([]byte)read(fmt.aprintf("tests/fixtures/synthetic-screenshots/page-%02d.png",page))))
	}
	assets := struct {demoPages: []string, build: string, dictionary: E.Dictionary, workerSource, engineWasm: string}{pages,project_version(), dict, worker_source, base64.encode(transmute([]byte)read(".build/engine.wasm"))}
	bundles := []struct {name, value: string}{
		{"styles", read("src/styles.css")},
		{"brand_mark", base64.encode(transmute([]byte)read("src/brand/mark.svg"))},
		{"library", inline(read("src/vendor/tesseract.bundle.js"))},
		{"assets", strings.concatenate({"globalThis.LightenAssets = ", inline(E.encode(assets)), ";"})},
		{"core", strings.concatenate({read("src/browser/sources.js"), "\n", read("src/browser/bridge.js"), "\n", read("src/browser/ocr.js")})},
		{"ui", strings.concatenate({read("src/browser/workspace.js"), "\n", read("src/browser/ui.js")})},
		{"odin_license", replace(replace(replace(read("src/vendor/odin-LICENSE.txt"), "&", "&amp;"), "<", "&lt;"), ">", "&gt;")},
	}
	html := read("src/template.html")
	for bundle in bundles {
		marker := strings.concatenate({"{{", bundle.name, "}}"})
		if !strings.contains(html, marker) {
			fail("Missing HTML bundle marker.")
		}
		html = replace(html, marker, bundle.value)
	}
	if len(html) > 15_000_000 {
		fail("HTML exceeds the 15 MB core budget.")
	}
	return html
}

fixtures :: proc(check: bool) {
	data: json.Value
	text := read("tests/fixtures/retrieval-cases.json")
	if json.unmarshal_string(text, &data, .JSON) != nil {
		fail("Invalid retrieval fixtures.")
	}
	html := replace(read("src/records.html"), "{{cases}}", inline(E.encode(data)))
	if check {
		if read("tests/fixtures/records.html") != html {
			fail("Fictional records viewer is stale.")
		}
	} else {
		write("tests/fixtures/records.html", html)
	}
}

browser_report :: proc(dom: string, pattern := `data-browser-report="([A-Za-z0-9+/=]+)"`) -> (string, string, string) {
	matches := E.regex_matches(dom, pattern)
	if len(matches) != 1 {
		return "", "", "Browser report is missing or ambiguous."
	}
	bytes, decode_err := base64.decode(matches[0].groups[1])
	if decode_err != nil {
		return "", "", "Browser report encoding is invalid."
	}
	report: struct {schema: string, functional: struct {status: string}}
	if json.unmarshal(bytes, &report, .JSON) != nil || report.schema != "lighten-browser-report/1" {
		return "", "", "Browser report format is invalid."
	}
	if report.functional.status != "passed" && report.functional.status != "failed" && report.functional.status != "running" {
		return "", "", "Browser report status is invalid."
	}
	return string(bytes), report.functional.status, ""
}

browser :: proc() {
	if err := os.make_directory_all("reports/local"); err != nil && !os.exists("reports/local") {
		fail("Cannot create browser report directory.")
	}
	app := read("Lighten.html")
	identity := struct {sha256: string, bytes: int}{sha256(app), len(app)}
	write("reports/local/browser-results.json", E.encode(struct {
		schema: string, app: type_of(identity), functional: struct {status: string},
	}{"lighten-browser-report/1", identity, {"running"}}))
	html := replace(app, "</body>", strings.concatenate({"<script>\nglobalThis.LightenAutomatedCheck = true;\nglobalThis.LightenTestBuild = ", inline(E.encode(identity)), ";\n", read("src/browser/source-check.js"), "\n", read("src/browser/check.js"), "\n</script></body>"}))
	write("reports/local/browser-check.html", html)
	// A real, sandboxed Chromium is mandatory. Never add --no-sandbox.
	path := os.get_env("LIGHTEN_BROWSER_PATH", context.allocator)
	if path == "" {
		path = "chromium"
	}
	cwd, err := os.get_working_directory(context.allocator)
	if err != nil {
		fail("Cannot resolve browser artifact path.")
	}
	prefix := "file://" if strings.has_prefix(cwd, "/") else "file:///"
	url := strings.concatenate({prefix, replace(cwd, "\\", "/"), "/reports/local/browser-check.html"})
	report, report_status, report_err := run_browser_process(path, url)
	if report_err != "" {
		fail(report_err)
	}
	write("reports/local/browser-results.json", report)
	if report_status != "passed" {
		fail("Browser checks failed. Inspect reports/local/browser-results.json and browser-console.log.")
	}
	fmt.println("Browser harness passed. OS window selection, actual disk downloads, offline network inspection and visual/platform checks remain manual gates.")
}

main :: proc() {
	if len(os.args) < 2 {
		fail("Usage: odin run tools -out:lighten-tools -- build|intranet|check|test|fixtures|screenshots|evaluate|browser|model-check|model-example|interpret|version|branch-name|branch-check")
	}
	switch os.args[1] {
	case "intranet":
		if len(os.args) != 3 {fail("Usage: lighten-tools intranet https://lighten.example.org")}
		page, issue := intranet_page(read("Lighten.html"), os.args[2])
		if issue != "" {fail(issue)}
		if err := os.make_directory_all(".build/intranet"); err != nil && !os.exists(".build/intranet") {
			fail("Cannot create .build/intranet.")
		}
		write(".build/intranet/Lighten.html", page)
		fmt.println("Prepared .build/intranet/Lighten.html for", os.args[2])
	case "build", "check":
		_ = project_version()
		compile_wasm()
		html := render_app()
		if os.args[1] == "check" {
			if read("Lighten.html") != html {
				fail("Lighten.html is stale; run the Odin build command.")
			}
			fixtures(true)
			check_snapshot_branch()
			fmt.println("Generated app/viewer and asset checksums match.")
		} else {
			write("Lighten.html", html)
			fmt.printf("Built Lighten.html (%d bytes).\n", len(html))
		}
	case "fixtures":
		fixtures(false)
	case "screenshots":
		screenshots()
	case "test":
		execute([]string{"odin", "test", "tests/odin", "-vet", "-warnings-as-errors", "-out:lighten-tests"})
	case "evaluate":
		evaluate()
	case "browser":
		browser()
	case "model-check":
		interpretation_command(true)
	case "interpret":
		interpretation_command()
	case "model-example":
		interpretation_example()
	case "version":
		fmt.println(project_version())
	case "branch-name":
		fmt.println(snapshot_branch(project_version()))
	case "branch-check":
		check_snapshot_branch(true)
		fmt.println("Branch matches VERSION.")
	case:
		fail("Unknown command.")
	}
}
