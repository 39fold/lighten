LIGHTEN - 40 FICTIONAL SCREENSHOTS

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
