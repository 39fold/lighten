package main

import E "../src/engine"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

Screenshot_Quote :: struct {page: int, quote, focus: string}
Screenshot_Asset :: struct {
	id, title, documentDateText, image, text: string,
	sourcePage, width, height, bytes: int,
	sha256, textSha256, expectedQuote, reviewFocus: string,
}

png_dimensions :: proc(data: string) -> (width, height: int, ok: bool) {
	if len(data) < 24 || data[:8] != "\x89PNG\r\n\x1a\n" || data[12:16] != "IHDR" {
		return 0, 0, false
	}
	for i in 0..<4 {
		width = width<<8 | int(data[16+i])
		height = height<<8 | int(data[20+i])
	}
	return width, height, width > 0 && height > 0 && width <= 2100000 && height <= 2100000 && width*height <= 2100000
}

renderer_version :: proc(command: string) -> string {
	state, output, errors, err := os.process_exec({command = []string{command, "-v"}}, context.allocator)
	if err != nil || !state.success {
		fail(fmt.aprintf("Screenshot regeneration requires %s from Poppler. The checked-in PNG set needs no renderer.", command))
	}
	message := string(output) if len(output) > 0 else string(errors)
	if strings.trim_space(message) == "" {
		fail(fmt.aprintf("%s did not report its version.", command))
	}
	return strings.split_lines(message)[0]
}

screenshots :: proc() {
	root :: "tests/fixtures/synthetic-screenshots"
	source :: "references/Synthetic_Congenital_Heart_Longitudinal_Record_Pack.pdf"
	provenance: struct {sourceSha256: string}
	if json.unmarshal_string(read("tests/fixtures/source-manifest.json"), &provenance, .JSON) != nil || sha256(read(source)) != provenance.sourceSha256 {
		fail("The source must be the supplied fictional PDF recorded in source-manifest.json.")
	}
	quotes: []Screenshot_Quote
	if json.unmarshal_string(read("tests/fixtures/screenshot-quotes.json"), &quotes, .JSON) != nil || len(quotes) != 40 {
		fail("Expected one source-quote annotation for each of the 40 fictional documents.")
	}
	for path in ([]string{root, ".build"}) {
		if err := os.make_directory_all(path); err != nil && !os.exists(path) {
			fail(fmt.aprintf("Cannot create %s.", path))
		}
	}
	render_version := renderer_version("pdftoppm")
	text_version := renderer_version("pdftotext")
	execute([]string{"pdftotext", "-layout", source, ".build/fictional-reference.txt"})
	pages := strings.split(read(".build/fictional-reference.txt"), "\f")
	if len(pages) != 44 || strings.trim_space(pages[43]) != "" {
		fail("Expected 43 PDF pages and a terminal form feed; do not guess document boundaries.")
	}
	// The first three pages are cover/index, not clinical narratives. Complete
	// document pages preserve headings, negation, chronology and training footers.
	execute([]string{"pdftoppm", "-f", "4", "-l", "43", "-scale-to", "1700", "-png", source, root+"/page"})
	assets: []Screenshot_Asset
	image_hashes := make(map[string]bool)
	zip_args := []string{"zip", "-q", "-X", "-FS", "-j", "tests/fixtures/synthetic-screenshots.zip"}
	for annotation, index in quotes {
		page := index+4
		text := pages[page-1]
		lines := strings.split_lines(strings.trim_space(text))
		if annotation.page != page || annotation.quote == "" || annotation.focus == "" || !strings.contains(E.normalize(text), E.normalize(annotation.quote)) || !strings.contains(text, "NOT A REAL PATIENT") || !strings.has_prefix(lines[0], fmt.aprintf("%02d ", index+1)) {
			fail(fmt.aprintf("Source page %d does not match its fictional document and expected quotation.", page))
		}
		image_name := fmt.aprintf("page-%02d.png", page)
		text_name := fmt.aprintf("page-%02d.txt", page)
		image_path := fmt.aprintf("%s/%s", root, image_name)
		text_path := fmt.aprintf("%s/%s", root, text_name)
		image := read(image_path)
		width, height, ok := png_dimensions(image)
		hash := sha256(image)
		if !ok || len(image) > 10000000 || image_hashes[hash] {
			fail(fmt.aprintf("Screenshot %s is oversized, invalid or duplicated.", image_name))
		}
		image_hashes[hash] = true
		write(text_path, text)
		date_parts := strings.split(lines[1], "|")
		date_text := strings.trim_space(replace(date_parts[0], "Document date:", ""))
		assets = E.add(assets, Screenshot_Asset{fmt.aprintf("SYN-REFERENCE-%02d", index+1), lines[0], date_text, image_name, text_name,
			page, width, height, len(image), hash, sha256(text), annotation.quote, annotation.focus})
		zip_args = E.add(zip_args, image_path)
		zip_args = E.add(zip_args, text_path)
	}
	manifest := struct {
		schema, source, sourceSha256, dictionarySha256, rulesSha256, pdftoppmVersion, pdftotextVersion, method, limitations: string,
		assets: []Screenshot_Asset,
	}{"lighten-synthetic-screenshots/1", source, provenance.sourceSha256,
		sha256(read("src/data/dictionary.json")), sha256(read("references/clinical_rules.md")), render_version, text_version,
		"Complete pages 4-43 rendered with pdftoppm -scale-to 1700 -png; pdftotext -layout transcripts. Original fictional/training footers retained. No cover/index, rescaled duplicates or added clinical facts.",
		"Synthetic PDF-derived narrative pages, not representative real-EPR screenshots or adjudicated coding answers. Quotations are literal source facts for transcription spot checks. A 40-image run is one cold and 39 warm reads, not an 80-capture memory test. Source PDF has some missing-glyph boxes; transcripts preserve its extracted text.", assets}
	write(root+"/manifest.json", E.encode(manifest))
	write(root+"/README.txt", `LIGHTEN - 40 FICTIONAL SCREENSHOTS

All images reproduce complete clinical-document pages from the supplied fictional
congenital-heart longitudinal PDF. No real patient data is present. Files page-04
through page-43 correspond to source documents 01 through 40; cover/index omitted.

TO RUN THE TIMING CHECK:
1. Open reports/local/browser-check.html and let the nine functional groups finish.
2. Choose screenshots: select all 40 PNG files in this extracted directory.
3. Tick "These are representative fictional narrative crops; no real records."
4. Run OCR timing check; keep the tab visible. This closes the current synthetic case.
5. Download the test report. One worker-cold and 39 warm reads are measured.

Every PNG is at most 2.1 million pixels and 10 MB. manifest.json identifies source
pages, dates, hashes, dimensions and a literal expected quote per screenshot.
Matching TXT files are PDF-extracted transcription references, not OCR output.
Review-focus notes reflect the supplied abstraction rules; no codes are adjudicated.
Some symbols in the source PDF render as boxes; they have not been silently fixed.

These are synthetic PDF pages, not a validated sample of hospital EPR layouts.
For clinical-context review, use the source date and procedure relationship.
Timing-harness document metadata is artificial and must not be used for coding.
Forty images cannot establish the 80-capture memory target. Do not repeat or rename
copies to satisfy a count. Annotations/measurements do not establish clinical accuracy.

REGENERATE (development only, with original ignored references, Odin, Poppler and zip):
odin run tools -o:speed -out:lighten-tools -- screenshots
`)
	zip_args = E.add(zip_args, root+"/manifest.json")
	zip_args = E.add(zip_args, root+"/README.txt")
	execute(zip_args)
	fmt.println("Generated 40 distinct complete fictional document screenshots and tests/fixtures/synthetic-screenshots.zip.")
}
