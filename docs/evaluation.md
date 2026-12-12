# Evaluation and demonstration readiness

The current working version is recorded in [VERSION](../VERSION). Versions and
checksums below identify measured snapshots; they are historical evidence and do
not automatically apply to a later version.

## Branding — 12 December 2026

On `feat/branding`, based on `main` commit `3a9fc8b`, the approved screen/passage/
quotation concept now has an editable SVG, embedded in the header and tab icon.
The app uses the Second Read name, navy/mint/paper colours and system fonts.
The unchanged concept and usage notes live in `src/brand/`; the PNG is not
embedded in the app. No capture, review, case-format or model policy changed.

The vetted native tools/WASM builds, generated-file/vendor comparison, 84
application tests and nine tooling tests pass with memory tracking. Sandboxed
Chrome 159.0.8154.58 on Linux passed all 21 browser groups for the branded HTML,
SHA-256 `798ec8aced65850522fa7d3c0b5cd97b6352435ec678dd1b07b3e43ed8be03d9`,
7,942,949 bytes. Production screenshots at 1440×1000 and 390×932 were inspected:
the mark loaded, the header wrapped and no horizontal overflow was visible.
Measured contrast ratios are 13.19:1 for navy on paper, 5.70:1 for caption text,
6.95:1 for white button text and 10.73:1 for navy on mint. These checks do not
establish full accessibility, offline network behaviour, real screen permissions,
other platforms, target-laptop memory/latency or reviewer benefit. Synthetic
screenshots and a copy of the browser report stay in `reports/local/branding/`.

## Tag-triggered draft release — 12 December 2026

Pushing `v<VERSION>` now runs the full CI suite before a separate job can draft
an experimental release. The job checks version equality and main ancestry,
uses the built-in token through curl/jq, and attaches the tested commit's HTML.
It refuses existing releases and leaves publication to the maintainer. Draft
creation, hosted upload and public download verification remain pending until
the first version tag is pushed. No GitHub CLI or local API token is required.

Local Actionlint and generated app/viewer/vendor comparison pass. Ten synthetic
shell probes pass for success, existing published/draft releases, pagination,
API/network/malformed-response failures, creation/upload failure and wrong byte
counts. These use a mock HTTP client and do not establish hosted API integration.

## Release preparation — 12 December 2026

The README now leads with a direct HTML download and a three-step fictional
example; longer usage, limitations and developer instructions are collapsed.
Maintainers publish the HTML from a successful `main` CI run through GitHub's
Releases website. No GitHub CLI or local API token is required. The release
instructions use a fresh version tag at the tested commit and retain the
synthetic-only designation.

Local Actionlint, generated app/viewer/vendor comparison, 84 application tests
and nine tooling tests pass, with vetting and default memory tracking. The
release has not been published, and download/open verification is pending.
The README download link becomes available only after publication. Branding
browser evidence is recorded separately above; these documentation changes do
not constitute another browser run.

## CI review follow-up — 12 December 2026

Hosted follow-up: the first `main` push run for merged commit `3a9fc8b`
[passed on GitHub](https://github.com/ai-mindset/second-read/actions/runs/49010535952).
This closes the first-hosted-run gap for that commit. Required-check settings,
release publication/download verification and the manual product gates remain
unverified. The intended release commit must pass CI before publication.

The full browser harness is now uploaded only on failed, non-cancelled runs;
small diagnostics remain available on all non-cancelled runs. Native and WASM
vetting occurs during their existing builds, eliminating duplicate check-only
compilations while retaining `-vet -warnings-as-errors`.

Actionlint, the native tools build and generated-artifact comparison pass.
Temporary source probes confirmed that unused-variable vet violations fail both
the native build and the WASM build invoked by `check`. Product source and HTML
are unchanged by this follow-up; the full regression evidence below remains the
11 December run. Hosted execution and required-check setup remain pending.

## CI preparation — 11 December 2026

[GitHub CI](ci.md) now defines native/vet, generated-artifact, synthetic retrieval
and sandboxed browser gates, with checksum-pinned tools, read-only permissions,
reviewed action updates and bounded artifact retention. Its first GitHub-hosted
run and the `main` required-check setting remain pending; local verification does
not establish that the hosted runner passes.

Local checks pass: **84 application tests and nine tooling tests** with memory
tracking, both Odin vet checks, Actionlint, generated app/viewer comparisons,
vendor checksums and the HTML budget. Retrieval remains 96/96 development,
96/96 held-out and 5/5 selected fictional source checks. Two separate checkout and
compiler installation directories produced identical WASM/HTML using the
checksum-verified official compiler archive. A deliberately changed HTML fixture
was rejected by `check`, then restored.

On Pop!_OS/Linux, sandboxed headless **Google Chrome 159.0.8154.58** passed all
**21 functional groups** in harness revision `2026-12-11.2`, from 22:28:09.636 to
22:28:55.975 UTC. This includes actual embedded OCR/WASM, collection/draining,
proposal selection and explicit approval, model-file validation, source hashes,
save/reopen/CSV and case isolation. The simulated evidence-file exercise retained
600 views across 15 documents, sharing 40 images; peak pending source bytes were
7,950,598 and the file was 19,222,957 bytes. These figures measure the pending
buffer and synthetic archive, not total browser memory, real disk performance or
permissions. Initial app screenshots at 1440×1000 and 430×932 were inspected;
both were readable without horizontal overflow. Full keyboard/accessibility
inspection remains open.

Verification exposed and corrected absolute paths embedded in WASM, premature
completion from virtual-time advancement, JSON re-encoding that disagreed with
the Odin byte budget, and a form input handler that cleared conflicting proposal
radio selections before their change handler ran. The Review guard now explains
the paused-review boundary even before a first field is selected. Browser tests
also now use the current waiting label and explicitly navigate to a previously
approved field after reopening, which otherwise prioritizes unfinished fields.
Approval remains explicit and per field.

The regenerated app is 7,940,349 bytes, SHA-256
`4bb5a65ae9f0ac65f23d4f41747551a83c41eaf34b2a7676c0ddde11574beb98`.
Synthetic reports, console logs and screenshots remain ignored under
`reports/local/`. Real screen selection, actual save dialogs, disconnected
network inspection, target-laptop latency/memory, Windows/macOS and reviewer
benefit remain unverified. No new live inference or model-quality validation was
performed for CI; the semantic limitations below still apply.

## Recorded build: 0.9.0 — 11 December 2026

This recorded build added optional Odin/curl interpretation through the explicitly
configured local Ollama SSH tunnel. The HTML stays offline; exported synthetic
text is sent only by the separately invoked tool. Its proposals retain quotes,
document/event date bases, temporal states, rationale and provisional running
state. Importing or preparing a narrative draft never approves a field. New
captured text invalidates old interpretations and reopens model-derived approvals.
Structured measurements/device details/NYHA keep their existing review routes;
no authoritative submission code is inferred. Crop validation and source
navigation policy have also moved from JavaScript into Odin.

On 11 December, 84 application tests and six tooling tests passed with memory
tracking, both Odin vet checks passed, and modified browser scripts passed syntax
checks. Retrieval remains 96/96 development, 96/96 held-out and 5/5 selected
fictional source checks. The current browser harness revision is `2026-12-11.1`
with 21 functional groups, including the model file round trip, case isolation,
source-hash interoperability, drafts/reopen/CSV and stale results. Its generation
succeeded; execution is **blocked** because no sandbox-capable Chromium is
available. This is not a browser pass. Existing OS, platform, memory, accessibility,
offline-network and reviewer-benefit gates remain open.

The final app is 7,943,276 bytes, SHA-256
`4e170efef900e0b62f167cd5ae641d695114d858611a81cb933b6e17edd076f7`.
Generated app/viewer and vendor/dictionary checksums match. `second-read-tools`
is built locally as the optional native runner; it is ignored by Git.

The live metadata diagnostic reached Ollama 0.40.21 at `127.0.0.1:11434` and
confirmed installed `qwen3.8:27b`, digest
`aaee06c39dcf2437cde036998d960e1fc1494b8191be7cc9657d01e509097813`.
A small basic chat returned successfully. Structured probe attempts exposed and
fixed schema limits being serialized as floating-point literals (HTTP 400).
Independent timeout/error and bounded I/O handling were exercised. Earlier replies
failed completion, exact-date or unsourced-running-state validation; none produced
an accepted result file. The initial completion failure's exact cause was not
preserved, so output-token exhaustion is not established for that historical run.

Two six-source runs passed literal/protocol checks: an earlier configuration
returned seven proposals in 55.13 seconds; the final configuration returned seven
in **175.75 seconds**. The final server report records 175.659 seconds total,
111.498 seconds load, 1,833 prompt tokens and 2,065 generated tokens. The tool's
wall interval covers chat, validation and the post-request identity check, excluding
initial preflight/export and human review. These are uncontrolled single samples,
not a latency benchmark or laptop feasibility result. Server hardware and model
memory have not been measured.

Manual source comparison found material semantic errors/omissions despite literal
validation: the earlier run put a procedure in Diagnosis and labelled a negated
complication confirmed. The final run preserved the 2019 earlier intervention,
the dated weight alternatives and the unresolved 23/25 mm target-device conflict,
but omitted the NYHA deterioration/recovery synthesis. It also returned
absence-of-information statements as field values and used unsupported assumptions
about audit timepoints/field definitions. Common absence-of-information wording
now cannot prepare an accepted-value draft; it requires a manual decision.
This gate does not constitute a general semantic validator. **Model quality has
not passed**, and no improved reviewer benefit or clinical accuracy is claimed.

Citation dates are now attached deterministically from document metadata, labelled
as document dates or unknown. Generated date fields are refused. Clinical event
dates remain in exact quotations and provisional narrative for human checking;
the model cannot turn a date absent from a quote into validated event provenance.
Unsupported generated rows must be omitted; no field becomes Unknown/NA by import.
The final synthetic files are ignored under
`reports/local/ollama-temporal-20261211.sourced.result.json` and
`reports/local/ollama-temporal-20261211.sourced.raw.json`; the shared request is
`reports/local/ollama-temporal-20261211.request.json`. The workload
uses authored transcripts, not OCR or an adjudicated clinical answer set. Browser,
platform, memory and reviewer-benefit gates remain open. See
[the usage and protocol](ollama-interpretation.md).

The sections below preserve earlier-build measurements and their limitations.

Build 0.8.0 moves review workflow and control eligibility into Odin, preserving
the evidence-linked flow and explicit per-field approval. Build 0.7.3 added
full-passage and selected-text preparation without retyping.
Build 0.7.0 separated source-image storage from active case metadata. An optional,
explicitly selected local evidence file permits older images to leave the source
buffer and reload for review. It keeps the live preview, automatic OCR and explicit
field-approval boundary. It requires a fresh browser run with harness revision
`2026-12-10.1` (eighteen functional groups).
The user reported all eleven functional groups passing for
the preceding build on 7 December 2026 with revision `2026-12-07.2`, including the
four peer-review fixes. A structured JSON report for that run has not been supplied;
the earlier nine-group report was validated separately.
A Trust-facing
demonstration remains **unverified**:
managed-device sharing, visual/accessibility inspection, Windows/macOS
compatibility, browser memory and reviewer benefit still need observation. The
40-image synthetic timing report meets the cold/warm targets, independently
recalculated from its samples. A representative production workflow remains
outstanding, and source spot checks exposed OCR unit-prefix loss.
Use fictional material only. No inference runtime or model weights are bundled.

## Odin migration and recorded checks

Domain logic, validation, evidence extraction, review/export and collection policy
are now Odin. `src/wasm/main.odin` compiles to a standalone WASM module with no
host imports. The browser adapter retains DOM, file/image/canvas/sharing APIs,
OCR promises and transport. Build/evaluation tools and native tests also use Odin;
the Node package, scripts and JavaScript domain implementation have been removed.
The dictionary and OCR payloads are retained. Existing v2 JSON cases still open;
the optional local evidence file uses a separate `screen-read-evidence/1` envelope.

The development machine is Linux x86_64, Intel i7-1160G7, approximately 16 GB RAM.
The compiler is pinned in `odin-version.txt`; the installed linker is LLD 14.0.0.
This environment does not establish managed Windows compatibility.

| Check | Recorded evidence | Limit |
| --- | --- | --- |
| Native Odin tests | 73 application/asset tests and 2 tooling tests passed with memory tracking for 0.8.0 | Includes workflow, source-wording selection/ownership/draft/transport checks, proposal safety/full extraction paths, archive integrity/ranges, registry trust, cached Unicode/coordinate byte counts, mode-specific limits and SHA-256 vectors; no embedded-browser OCR measurement |
| Transitional WASM parity checks | 71 behavior checks passed against the compiled WASM through the browser adapter, hosted temporarily in Node | Image/file/DOM/OCR substitutes were used for UI-handler checks; no browser claim |
| Packaged artifact smoke check | Four scripts parsed; zero WASM host imports; case/review/save/reset/reopen/CSV and failed-startup handling passed | A temporary JavaScript host exercised the packaged module, not a browser |
| Engineered development retrieval | 96/96 labelled passages surfaced | Authored text with known dictionary terms, before OCR |
| Reserved held-out retrieval | 96/96 labelled passages surfaced | Same construction as development fixtures; not clinical accuracy |
| Selected fictional PDF-text passages | 5/5 surfaced | Limited retrieval regression, before OCR |
| Native 80-capture case updates | Latest 0.8.0 run: approximately 133 ms total; 2.07 ms p95 | Not a controlled before/after benchmark. Excludes browser transport, WASM throughput, image decoding, OCR and reviewer time |
| Hosted source storage stress | 600 distinct images across 15 documents, checkpoint/reopen preserved; pending-source peak 7,941,828 bytes; WASM peak 7,667,712 bytes | Actual packaged module and adapter, simulated file system/PNG decoder, empty OCR word arrays; not total browser memory or OCR timing |
| Hosted rich metadata stress | 600 accepted views with 300 synthetic words each survived checkpoint/reopen; collection WASM 22.6 MB, case-size request 14.5 ms; strict reopening WASM peak 568 MB | Implementation component run with simulated file/image APIs; full browser and native disk behavior remain unmeasured |
| Functional browser harness | All eleven groups passed in the user's 7 December output for the preceding build with revision `2026-12-07.2`; the earlier nine-group structured report is recorded below | Build 0.8.0's eighteen groups, including Odin workflow, source-wording review, local evidence files and source-backed approval, are pending a real-browser run |
| 40-image browser timing | Uploaded report validated for that earlier build: 40/40 retained; cold 6,000.2 ms; independently recalculated warm p95 4,688.9 ms over 39 warm reads | User executed the browser run; agent reconciled its JSON against that app, fixture hashes and saved-case image order; current rebuild unmeasured |
| Real permissions and platform checks | Outstanding | Synthetic sharing does not verify the OS picker or managed devices |

[Current machine-readable results](core-evaluation.json) come from:

```sh
odin run tools -o:speed -out:second-read-tools -- evaluate --output docs/core-evaluation.json
```

Native core timings do not establish an application-wide speed improvement. The
native evaluation JSON leaves browser measurements unmeasured; subsequent browser
observations are recorded separately below.

The 71 transitional assertions were ported to the actual WASM/adapter before the
obsolete Node test files were removed. Their byte-budget assertion was updated
to compare with the actual Odin-produced download. Odin can encode an integral
floating-point value as `95.0`; JavaScript's serializer may emit `95`. Native tests
reconcile the counted bytes with the complete encoded output, including Unicode,
quotes and newlines. The case schema and numeric values are unchanged.

The permanent regression suite is now native Odin, with browser-only integration
checks embedded in a separate development HTML. The temporary VM-host checks do
not replace that browser gate. No test result establishes complete screen coverage
or clinical coding accuracy.

## Peer-review fixes preserved

### Odin review controller: build 0.8.0

Review queue ordering, progress, proposal prefill/selection, correction state,
initials reuse, draft reconciliation, defer/discard, source-wording preparation,
manual attachment, approval and navigation now use one Odin controller. Control
eligibility also comes from Odin. The browser adapter renders its view model and
performs browser I/O. Validation supplies stable control IDs rather than asking
JavaScript to interpret English messages. Existing native HTML/CSS, vendored OCR,
CSP, dictionary, source checks and saved-case formats are preserved.

The view references existing evidence by ID and excludes source images and OCR
word arrays. Query responses return null for case metadata; mutation responses
reuse the existing capture-reference transport. Case-bound transient state
prevents carried initials and pending navigation crossing into another case.
Edits during asynchronous source verification remain drafts and invalidate the
approval being checked. Each commit still requires explicit per-field approval.
Group approval and changing ownership of the whole canonical case remain separate
proposals. See [controller architecture](odin-architecture.md).

Verification: 73 application/asset tests and two tooling tests passed with memory
tracking, both Odin vet checks passed, and all six first-party browser scripts
passed syntax checks. Generated app/viewer and vendor checksums match. Native
retrieval remains 96/96 development, 96/96 held-out and 5/5 selected fictional
source checks. Nine hosted scenarios exercised the actual packaged WASM and UI
with simulated DOM/events/images: prefill/export exclusion, approval/advancement,
initials, corrections/defer/reopen, conflicts/new evidence, unknown reasons,
failed/stale source checks including intervening edits, failed-draft recovery,
free-text wording and file-backed approval/checkpoint/read-only reopen. The file
scenario used native Blob/File bytes with simulated disk handles and image
decoding; it does not establish real disk permissions or browser behavior.

The [component report](../reports/local/odin-workflow-0.8.0.json) records the
workload, artifact identities, samples and limitations. On the development CPU,
80 synthetic captures with 156 words each, four warmups and 20 alternating
weight/height selections changed from 242 WASM calls per selection to one. The
temporary host measured p50/p95 of 269/275 ms for 0.7.3 and 246/252 ms for 0.8.0.
The measured WASM linear memory was 49.2 MB and 56.5 MB respectively; this excludes
JavaScript, images, OCR and browser memory. These are component observations,
not a controlled browser speed or memory claim. JavaScript browser API/resource
code remains necessary; runtime source `ui.js` decreased from 1,836 to 1,567
lines without introducing a renderer framework or new dependency.

The app is 7,899,105 bytes, SHA-256
`7d62505bb75c9c63461e8d7dae54a6dc05aecd5106d00ba502d7d1341bade7f7`.
`reports/local/SecondRead-0.8.0.zip` contains this app, the fictional viewer,
three sample PNGs and the licence. Its six entries and CRCs were checked.
`reports/local/browser-check.html` records this app identity and harness revision
`2026-12-10.1`, with eighteen groups. Browser execution remains blocked: no
sandbox-capable Chromium executable is available and the installed Flatpak fails
with `Could not connect: Operation not permitted`. No sandbox bypass was used.
Actual browser OCR, DOM/Range behavior, keyboard/focus, layout, offline network
inspection, permissions, sustained memory and reviewer benefit remain unverified.

### Review without retyping: build 0.7.3

When there is no reliable structured suggestion, **Use source wording** prepares
the retained passage as a free-text finding. **Use selected text** prepares an
exact quotation within that passage, including text across highlighted terms.
Both actions create an ordinary unapproved draft with one exact evidence link,
clear any previous code and retain a note identifying free text. They do not
infer a diagnosis, completed procedure, clinical status or submission code.
Existing notes and earlier approvals/history remain intact. Defer and saved-case
reopening preserve the draft; CSV excludes it until explicit field approval.
Review copy is shorter, correction inputs stay behind Change, and preparation
focuses the visible proposal for checking. Initials are still reused within the
case, and approval still rechecks file-backed source bytes.

Selection uses UTF-16 offsets inside one rendered passage and refuses split
surrogate pairs, cross-passage ranges, foreign evidence, fabricated source text,
malformed ranges and oversized drafts. A shortened passage with retained flags
or source wording indicating negation, uncertainty, planning or history is
refused; the whole passage remains available. This guard covers the retained
candidate context. It cannot recover qualifiers outside a capture or already
omitted from an imported/manually attached passage; inspect the full image and
adjacent views. Source wording deliberately requires an exact source span;
normalised-whitespace manual attachments may still need the existing correction
route.

Weight, height, device size and vessel/defect size keep their structured-value
route. A safe existing prepared value also keeps that route. No whole quotation
is substituted for a required number and unit. Where a numeric proposal is
unavailable, manual correction remains necessary. This change adds a literal
review aid, not wider semantic extraction or the deferred model stage. Group
approval remains a separate proposed contract change.

Verification: all 62 application/asset tests and two tooling tests passed with
memory tracking; both Odin vet checks passed. Five new native groups cover
qualified wording, exact Unicode ranges, source ownership/size failures and prior
approval/draft/export isolation, plus null/absent and malformed selection transport.
The full-passage transport regression fixes an integration failure where explicit
JSON null was initially rejected as an invalid range. Text retrieval remains 96/96 on each split and
5/5 on selected fictional source passages. Harness revision `2026-12-09.3` adds
a seventeenth browser group with actual DOM Range operations, native PNG input,
a controlled OCR transcript, pointer-focus selection preservation and saved
draft reopening. Existing real-OCR groups remain. Browser execution, rendering,
keyboard/assistive-technology and permission checks remain pending.

A temporary host ran eight workflow scenarios against the embedded WASM and
browser host source: whole wording, selected wording across highlights, Unicode
pointer-selection preservation, qualifiers, cross-passage rejection, measurement
exclusions, deferred reopening and stale case controls. The local report was
`wording-hosted-0.7.3.json`; that ignored copy is no longer present. Its recorded
app identity is preserved below, rather than reconstructed from the summary.
DOM, Range, events and image APIs were simulated; these results do not establish
real browser behavior. The sandboxed Chromium Flatpak launch still fails with
`Could not connect: Operation not permitted`; sandboxing was not bypassed.

The rebuilt app is 7,862,473 bytes, SHA-256
`64d36668478b80c98ef498c17e4ab041258c37f8345f7e37d61c6816f564bf0f`.
This historical build had seventeen unrun browser groups. The current harness
and its app identity are listed in the 0.8.0 section above.
The retained `SecondRead-0.7.3.zip` contains that historical app, fictional viewer,
three source images and licence. Artifact consistency and ZIP contents/integrity
were checked; the package does not include the development harness.

### Evidence-linked proposals: build 0.7.2

Review presents prepared values linked to their supporting passages and source
images. Only one candidate with one safe proposal is prefilled automatically.
Other candidates and conflicting values remain separate; the reviewer must select
an alternative or enter a correction. Proposals never select submission codes.
**Approve & next** and **Approve this field** approve only the current field.
**Change** reveals the decision/value/code/note inputs; **Defer** retains the
unfinished decision and advances without approving it. Existing code and decision
notes remain readable while correction inputs are hidden. Initials are entered
once and reused within the open case, with a separate Change initials control.
Closing the case clears that reuse. Validation errors reveal and focus the input
that needs attention. File-backed approval still verifies supporting source bytes
and rejects changed case/field state during that check.

Prepared values extend beyond weight/height only to separately labelled device
manufacturer/model/serial number and complete explicit NYHA class lines. These
are literal source proposals, not coding definitions or inferred clinical states.
Device labels need device context; unsupported wording, ambiguous punctuation,
unsafe context and uncertainty stay manual. Negated, historical, planned,
placeholder, reference and low-confidence contexts suppress preparation without
removing their evidence. Patient height needs an explicit height label; equipment
lengths and mixed equipment/body dimensions stay manual. No preparation is added for diagnoses, complications,
device sizes or vessel measurements. Wider semantic extraction and the requested
local-model interpretation remain unimplemented.

Harness revision `2026-12-09.2` checks source-linked prefill, radio alternatives,
hidden correction inputs, explicit field approval, Defer/drafts, case-scoped
initials, source rejection and progress/completion. Actual browser execution,
visual inspection, native keyboard events and assistive-technology checks remain
pending. The installed Chromium Flatpak still fails even `--version` with
`Could not connect: Operation not permitted`; sandboxing has not been bypassed.

Verification: 57 application/asset tests and two tooling tests passed with memory
tracking, both Odin vet checks passed, and the generated app/viewer check passed.
Native text retrieval remains 96/96 on each split and 5/5 on selected fictional
source passages. Six new native regression groups cover literal proposals,
unsafe contexts without trusted flags, string conflicts, sentence-slice/label
integrity and equipment dimensions. A temporary host ran ten workflow scenarios
against the actual embedded WASM and browser host source, with simulated DOM,
events and images. They cover prefill, correction/defer/reopen, source failures
and stale checks, conflicts/new evidence, completion and each newly supported
proposal field. Its ignored local report, `proposals-hosted-0.7.2.json`, is no
longer present; the recorded summary does not establish browser correctness.

The rebuilt app is 7,849,107 bytes, SHA-256
`d01dd3f993ee068ff57f834a968f5a1c7892fc7da40482532cde8e30489afc9f`.
Its matching harness was `browser-check-2026-12-09-2.html`; that copy and
`SecondRead-0.7.2.zip` are no longer present. Their app bytes and ZIP integrity
were checked at the time. Use the current harness/package listed above and the
[laptop checklist](laptop-checklist.csv).

Group approval is a **separate proposed contract change**, not implemented here.
It would need an explicitly agreed review payload, per-field evidence/status and
conflict handling, and reapproval semantics when new evidence arrives. Current
controls do not approve multiple fields together.

### Guided review: build 0.7.1

**Continue to review** is available above and below collection. It pauses reading
and drains accepted views before opening Review; stopping sharing still remains
separate from approval. Review puts pending fields with evidence first, collapses
the optional full field list and keeps the source beside the decision on wide
screens. **Approve & next** validates and confirms the current field before
moving focus to the next. **Approve this field** keeps the current field open.
Typing a value prepares an unconfirmed draft, as selecting a suggestion already
did. Initials carry forward within the case. Skipping preserves drafts and never
approves them. Progress excludes unfinished edits; after every field has an
approved decision, save/download guidance receives focus. Fields without matches
still require inspection or an explicit unknown/not-applicable decision and reason.

Harness revision `2026-12-09.1` adds regression checks for evidence-first ordering,
missing evidence/initials/reasons, skipped drafts, CSV exclusion, explicit approval
and advancement, initials reuse, reopening the remaining field, completion focus
and reopening progress after an edit. These browser checks and visual/keyboard
inspection remain pending in a real browser. No claim of reduced reviewer effort
is established by this UI change.

Verification: 51 native application/asset tests and two tooling tests passed with
memory tracking, along with both Odin vet checks, JavaScript syntax checks and
generated-artifact consistency. A temporary host executed the current review
queue and approval handler against the packaged WASM core: ten workflow scenarios
passed, including invalid evidence/initials/units, skipped-draft CSV exclusion,
approval/advancement, unknown reasons, final-decision focus, failed/stale source
verification, pending reads and approval without advancement. DOM controls were
simulated; this does not verify rendering, browser events or native file access.
The installed Ungoogled Chromium Flatpak was identified, but launching even
`--version` failed here with `Could not connect: Operation not permitted`.
Open the regenerated `reports/local/browser-check.html` from the desktop to run
the sixteen browser groups, then inspect narrow/wide layouts and keyboard focus.

### Long-session source retention: build 0.7.0

The app is 7,829,138 bytes, SHA-256
`6c25bf8b2e4be21121caf186068ce3a1bb78f8ce3d4c3e2056560828afe48b93`.
The matching generated harness is `reports/local/browser-check-2026-12-08-4.html`.
The local component report `source-storage-0.7.0.json` recorded this app identity;
`source-metadata-0.7.0.json` complemented its source-buffer measurement. Those
ignored copies are no longer present; the recorded measurements below remain
historical results, not reproducible report files in a fresh checkout.

The previous exact-view cache did not provide a scalable source-storage model.
A packaged-WASM reproduction using valid fictional screenshots at one-pixel
scroll offsets retained 80 images for one text finding and rejected image 81.
Separate document identities could also produce 75 view records referencing only
five physical image payloads, so captured-view count alone overstated image RAM.

After the operator explicitly selects a local evidence file, source bytes are
stored once per encoded-image SHA-256. The active case contains references;
WASM retains validated image descriptors rather than image payloads. A bounded
pending-image buffer is released after successful checkpoints. Shifted/changed
views keep their source evidence even if OCR text repeats. Document/date/episode
identity, coordinates and human review remain separate from physical image reuse.
Memory-only cases keep the 80-view/160 MB limit. File-backed cases allow 1,000
views, a 20 MB serialized metadata budget and a 1 GB file, with an 8 MB pending-image target and a
temporary allowance for one larger source. These component bounds do not measure
total browser memory or establish a one-hour performance claim.

File-backed capture updates also reference immutable, case-owned OCR metadata by
ID. Without this, an initial 600-view/300-word case-size request took 2.55 seconds
and expanded WASM memory to 470 MB despite moving images to a file. Owned capture
references and cached exact byte counts remove that repeated word transfer and
parsing. Full checkpoints/imports still materialize and validate metadata; their
higher transient memory is a separate limit, not hidden by the collection result.

Tests exercise 600 views across 15 documents, source sharing, exact source reload,
case checkpoint reopening, draft exclusion, failed writes/commits, pending-data
recovery and case isolation. Valid matching files append; unrelated or malformed
files are not overwritten. Imported files verify every source checksum, decoding
and dimensions before Review. File-backed approval/export rechecks supporting
bytes. The UI's explicit file selection, corrupt-source rejection, approval and
reopen flow also passed in a temporary host with simulated DOM/file/image APIs.
The permanent browser groups use native File/Blob/image decoding with simulated
disk handles. They remain unrun in an actual browser here.

See [source-storage design and format](source-storage.md). Actual native file
permissions, sustained disk I/O and whole-browser memory over a one-hour mixed
patient/document session remain required target-laptop checks. Saving provisional
evidence does not approve fields or create clinical database entries.

### Revisited views: build 0.6.1

The rebuilt app is 7,780,662 bytes, SHA-256
`b8950f724f5df5925cf75748b9a8f404cb0647e92a37a2db7f38e15dd41711ee`.
Its generated download and matching harness were `SecondRead-0.6.1.zip` and
`browser-check-2026-12-08-3.html`. Superseded generated copies were removed during
cleanup; the current package and harness are listed above.

Previously, only the last submitted pixel signature was remembered. Returning to
A after reading B encoded another PNG and invoked OCR, even if A had already been
retained. The collection policy now remembers up to 80 completed fingerprints and
the bounded queued/in-flight fingerprints for the current confirmed document.
It skips exact revisits before PNG encoding and OCR. A fingerprint combines
dimensions with SHA-256 of every selected OCR pixel; partial overlap and fuzzy
similarity do not suppress new work. This deliberately preserves changed numbers,
units, negation and context, at the cost of rereading shifted or animated views.

Only a successfully retained result enters completed history. Blank, failed,
cancelled or rejected results remain eligible on a later visit/resume. Pause
preserves history; stop and a new document/case clear it. Case JSON is unchanged
and does not persist this cache. The optional Read this view now bypasses the
automatic cache; retained-source deduplication still applies after that reread.
The live preview continues on revisits and the status explains skipped reads.

A deterministic temporary host executed both packaged builds on 30 alternating
visits to two view signatures. Build 0.6.0 called snapshot and OCR callbacks 30
times each; 0.6.1 called each twice. This used the real WASM policy and browser
adapter with simulated snapshot creation and successful OCR. It measures avoided
work requests, not actual PNG encoding, browser pixels, OCR latency or memory.
Native regression tests reproduce the original queued-view
bug and cover completed revisits, pause/resume, changes, bounded eviction,
immutable updates, cancellation and document isolation. The new browser group
uses native canvas/video and embedded OCR for A/B/A/B revisits, pause/resume, a
blank-view retry, forced reread and identical pixels under a new document. It is pending execution
on a sandbox-capable Chromium.

A separate temporary host exercised the packaged UI through A/B/A, verifying no
repeat snapshot/OCR call, pause/resume, forced reread, changed pixels, a thrown
OCR error followed by successful retry, blank/cached/blank retry, new document/case
isolation and the explicit approval boundary. Its DOM, canvas and OCR APIs were
simulated; the real-browser gate remains outstanding.

### Continuous reading and explicit approval: build 0.6.0

The rebuilt app is 7,779,333 bytes, SHA-256
`e97ebdc47fd96e2ee515aea16b408cc77546b110adf4970fa038f40bcfc478f5`.
The historical `SecondRead-0.6.0.zip` package contained that app, the
fictional records viewer, three source images and the repository licence. Archive
CRCs, exact source bytes and viewer links were checked. Its harness was
`browser-check-2026-12-08-2.html`; superseded generated copies were removed during cleanup.

The selected shared area refreshes every 200 ms independently of OCR. A separate
canvas freezes each accepted source, so later preview updates cannot change saved
images or OCR coordinates. After one explicit start, changed views are eligible
after a one-second settle or at three-second intervals during continuous motion.
Sampling runs every 500 ms; these intervals are scheduling targets, not latency
guarantees. Only one OCR job and two waiting views are allowed. Queue pressure
records a gap once per overload episode and reading resumes with the latest view
as capacity returns. Intermediate or rapidly scrolled text may be missed. Empty
automatic reads also record gaps and continue. Hidden windows, changed source
dimensions, delayed capture and other read failures still require explicit recovery.

The collection screen shows provisional passages from the latest retained view.
Review pauses collection and drains accepted work. Selecting a suggestion or
editing a value does not approve it: the operator must inspect its sources,
provide evidence and initials and press Approve this field. The host rejects
approval while collecting or draining; the core retains validation and export
rules. Subsequent evidence reopens affected decisions. There is no database
connector or EPR/audit write operation. Any future write requires explicit
approval of the reviewed payload, separately from capture or saving provisional
case evidence.

Native policy tests cover continuous motion, queue bounds, gap deduplication and
automatic recovery. A temporary host exercised the packaged WASM and UI through
live-preview updates during held OCR, queue draining, empty-read recovery, draft
CSV exclusion, explicit approval and later reapproval. Its browser/image/OCR APIs
were simulated; this verifies control flow, not rendered pixels or OCR quality.
The permanent browser scenario uses an actual canvas stream and embedded OCR to
check preview pixels during held OCR, bounded collection, empty-read recovery,
explicit approval and reapproval. That scenario has not yet run in a real browser
for this build.

### Shared-reading simplification: build 0.5.0

Choosing a window prepares its view and a unique neutral document label. The
operator checks one combined readability/case/document confirmation, then chooses
Start reading. Cropping and document title/date/relationship remain optional
adjustments. Dates and relationships stay unknown until supplied; labels never
infer clinical chronology. A different document needs a fresh label/confirmation;
its crop is reused only at unchanged window dimensions. Screenshot input remains
available under Use screenshots instead.

Large views are reduced proportionally, without clipping, to at most 2.1 million
OCR pixels. The preview discloses this and asks the operator to check readability.
The saved source is the actual reduced OCR image, not the larger native display
image. Smaller crops or larger source text remain necessary where downsampling
loses detail. No new accuracy or native-resolution preservation claim is made.

Review is available during automatic collection: it pauses new submissions, drains
all accepted work and opens Review automatically. Recorded interruptions remain
visible in the resulting notice. No evidence or field is automatically confirmed.
Native tests cover fitting bounds, source-label uniqueness and cross-document
chronology warnings. The browser scenario exercises a large real canvas stream,
three queued reads, one confirmation, crop reuse and distinct documents. Actual
execution of that updated browser scenario remains outstanding; temporary-host
checks use simulated browser/OCR APIs and provide control-flow evidence only.

### Earlier correctness fixes

| Finding | Behavior and verification |
| --- | --- |
| Duplicate source references made saved cases unreadable | Source IDs remain unique on merge; older v2 duplicates are validated and normalised with a history entry. Confirmations and drafts survive reopening; foreign sources and invented quotations still fail. |
| Qualifiers/headings were lost | Recognised section scope survives paragraph breaks and ends at the next heading, including unpunctuated text. Clipped and edge context is disclosed. Adjacent views stay within one document/date/episode and remain separate passages. |
| A stale crop replaced a newer image | Image generations own both decode stages; stale results/errors are ignored. Replacement, discard and case closure cancel obsolete preparation. |
| A waiting unreadable image blocked collection | Explicit discard clears only the waiting preview. Saved evidence, confirmations and drafts remain unchanged. |
| A late picker attached a stream after case closure | Sharing generations and case ownership cover the picker and video playback. Stop/closure invalidate pending requests; late streams are stopped. Obsolete failures and ended events cannot stop a newer stream. |
| Vessel measurements appeared as Device Size suggestions | Device Size is entered manually from the image. All mm passages remain evidence and raw measurements still trigger conflict warnings. Weight/height suggestions remain available. |
| Invalid source images retained exportable confirmations | Odin checks strict Base64 and media signatures. Before installing an imported case, the browser decodes every source sequentially and checks its dimensions. Any failed source rejects the whole import, clears temporary engine storage and unlocks controls. |
| Saved cases at the history limit could not reopen | An unchanged reopen adds no history entry. Repeated round trips preserve confirmations, drafts and history at 19,999 entries and at 19,999,999 history bytes. Legacy reference repairs still add an audit entry and must fit the case limits. |

Native tests cover the extraction, validation and policy regressions. Transitional
UI-handler checks exercised the crop/discard/navigation scenarios. The browser
harness contains corresponding checks with native image decoding and embedded OCR.
The latest source-validation and sharing regression groups also passed against
the rebuilt packaged WASM/UI in a temporary host with simulated DOM, image and
video APIs. They cover delayed source decoding, invalid data/dimensions, a damaged
later source, picker completion after closure/stop, obsolete rejection, delayed
playback and old ended events. This is control-flow evidence, not a browser run.

On 7 December the user supplied the first five passing groups, ending with source
image validation, without a final pass/fail marker. Treat that as a partial run.
The next sharing group reused a canvas painted only before creating its streams
and awaited video playback without a deadline. Canvas capture depends on new
painting ([capture specification](https://w3c.github.io/mediacapture-fromelement/#html-canvas-element-media-capture-extensions));
the harness now repaints a small test pixel and requests frames while the group
runs, then clears its timer and stops its tracks. Sharing waits have ten-second
deadlines with stage-specific errors instead of an indefinite wait. The test
continues to use native video playback; no sharing assertions were removed.
The missing-frame condition reproduced in a frame-dependent simulated video host,
and the corrected group completed there. The user subsequently reported a complete
browser pass, as recorded below.
This harness-only change leaves production `ScreenRead.html` unchanged.
The same five-line partial output was subsequently reported again. Harness
revision `2026-12-07.2` now displays a `RUNNING:` stage and times every sharing
await, including closing/opening cases, which the earlier media-only deadlines
did not cover. Its report download is available at the top before tests finish,
uses the native download handler despite test interception, and records both
`harnessRevision` and `functional.activeStage`. These diagnostics distinguish an
old harness from an identified stalled operation; no underlying browser failure
is inferred from the five passing lines alone.

## Browser verification

```sh
odin run tools -o:speed -out:second-read-tools -- browser
```

The command generates `reports/local/browser-check.html` and attempts to run a
sandboxed Chromium. Set `SECOND_READ_BROWSER_PATH` to an existing compatible
executable when necessary. The command fails if launch fails, times out, or the
rendered result lacks the passing marker. Keep browser sandboxing and the app's
CSP enabled. The agent environment could not launch a sandbox-capable Chromium;
the user subsequently supplied a successful harness result, recorded below.

The generated harness is a self-contained development copy of the app. It uses
actual WASM, DOM, native image/canvas decoding and OCR, with a controlled decode
delay for races. Its synthetic shared stream tests integration, not OS permission
or window selection. Download Blobs are inspected before the OS save dialog.
The saved-case regression delays file reading, checks that controls stay locked
until loading finishes, and requires automatic Review navigation with the saved
draft selected. Malformed files and read failures must unlock controls without
opening Review. This regression reproduced the loading-order bug before its fix
and passed afterward using the actual WASM/adapter/UI in a temporary minimal DOM
host. It also passed in the user-reported browser run.

### Reported browser pass: 7 December 2026

The user supplied the complete output headed `Browser harness revision:
2026-12-07.2`, listing all eleven passing groups and ending with
`ALL BROWSER CHECKS PASSED`. This includes sequential source decoding and atomic
rejection of invalid imports, plus case-owned sharing requests, stop/closure,
obsolete failures, delayed playback and ended-event isolation. The remaining
groups cover embedded OCR, reopening/drafts, headings, adjacent views, crop races,
discard/capture integration and overflow at the run's viewport.

The locally generated harness for this revision embeds the then-current 7,765,227-byte
production app, SHA-256
`775e6a117f50e43c4f6c33f749a8b44c651e411060ee093f365ee73116779cb4`.
That identity was checked locally. No structured JSON report was supplied for
this latest run, so its app hash, browser/environment and timing samples have not
been independently reconciled. Do not copy the earlier run's timing or manual
statuses into this result. Real window selection, OS downloads, disconnected
network inspection, memory, wider layouts/platforms and reviewer benefit remain
outstanding. The agent still cannot launch a sandbox-capable browser here.

### Recorded browser result

On 5 December 2026 the user supplied this complete harness output:

```text
Saved-case reopening waits for loading, selects the draft and enters Review; failed reads/imports unlock controls without navigating
Embedded WASM + actual OCR: repeated sentences, coordinates, confirmation and save/reopen
Failed draft storage blocks export until discarded
Actual OCR preserves section headings and the review boundary
Scrolling excerpts remain separate and adjacent captured views expose qualifiers
Native image/canvas crop races preserve the newer image at both decoding stages
Unreadable preview can be discarded; a synthetic shared stream reaches capture and review
No horizontal overflow at the current viewport; inspect other widths and keyboard behavior manually
ALL BROWSER CHECKS PASSED
```

This initial result recorded a successful functional run, including actual OCR
and the saved-case reopening regression. The user subsequently identified Linux,
Chromium and 16 GiB RAM. A later structured report supplies the build identity and
viewport, as recorded below. The machine-readable native evaluation predates
these browser results and does not record browser runs.

### Structured browser report: 6 December 2026

The user supplied an updated [second-read-browser-report.json](../second-read-browser-report.json).
Its schema, exact list of nine check groups, production HTML size/SHA-256,
dictionary SHA-256 and timing samples were checked against the then-current app.
The recorded production hash below predates the four latest peer-review fixes.
The uploaded report's SHA-256 is
`6f4f4c707b3fa55f34d2efde12effed66c193f3cb5e543be4ef1f6fdb0bb656f`.

| Field | Recorded value |
| --- | --- |
| Functional run | Passed; 10:32:22.815–10:32:29.960 UTC; no reported functional error |
| App | Build 0.4.0; 7,759,402 bytes |
| App SHA-256 | `00e3e2bafcb0714ec46085924142eb3645755784da2eee072ba482f838b0db45` |
| Browser/platform | User-agent reports `Chrome/158.0.0.0`, `Linux x86_64`; user identifies Chromium |
| Viewport | 1106 × 596 CSS px; device pixel ratio 3.125; tab visible |
| Hardware | Browser reports 8 logical CPUs and a 16 GiB device-memory hint; user separately reports 16 GiB RAM |
| Timing run | `completed`; 10:33:12.331–10:35:51.209 UTC; 40 expected images and 40 samples |
| Manual checks | Real sharing, case-file disk round trip, offline operation, visual/keyboard checks and memory all `not_run` |

The earlier upload at 09:59 UTC was rejected at its required fictional-data
declaration and had no timing samples. The user replaced that upload with this
completed report; the earlier failure remains historical context. Memory
remains unmeasured.
The user-agent string does not establish the exact OS distribution or full
Chromium build, and one passing viewport does not verify the other layouts.

### Validated 40-image timing result: 6 December 2026

The user first supplied rounded browser-display values, then the complete JSON.
Results below were reconciled against the raw samples:

| Measurement | Validated value | Target | Result |
| --- | --- | --- | --- |
| Retained screenshots | 40/40 | All selected images retained | Passed |
| Worker-cold read | 6,000.2 ms | ≤15,000 ms | Passed |
| Warm p95 over the remaining 39 reads | 4,688.9 ms | ≤8,000 ms | Passed |
| Latest read | 4,477.3 ms | No separate per-read gate | Recorded |
| Warm range | 2,413.8–4,689.6 ms | No separate range gate | Recorded |

All 40 samples have finite nonnegative durations and sequential ordinals: one
cold read followed by 39 warm reads. Per-sample hashes, dimensions and byte sizes
match the synthetic manifest; hashes also match all 40 saved-case images in order.
Cold time equals the first sample. Independent nearest-rank calculation selects
the 38th of 39 sorted warm durations and exactly reproduces the reported p95.
Both reported Boolean gates agree with independent comparisons to 15,000/8,000 ms.
The app/dictionary hashes and Linux/Chromium environment match the supplied run.
Numbers above are rounded to 0.1 ms; the report preserves the original values.

This is a validated user-supplied latency report, not an agent-executed browser
measurement. It does not establish OCR/coding accuracy, real-window sharing or
memory use. All five manual checks are still `not_run`, and operator notes are
empty. Record OS baseline and peak total browser/worker memory across 80 distinct
captures before marking the memory gate passed.

### Saved timing case inspection: 6 December 2026

The user supplied `SYN-TIMING-1796553192382.screenread.json`, a saved evidence case
(`screen-read/2`), rather than the separate browser test report. Inspection found:

| Check | Observation |
| --- | --- |
| Case size | 7,119,975 bytes; dictionary hash matches this checkout |
| Source retention | 40 unique embedded PNGs; their hashes exactly match all 40 pack images |
| Evidence | 181 candidate passages and 5,444 OCR word/coordinate entries |
| Review state | All 32 fields unreviewed; no drafts or confirmations |
| Import/save/reopen | Passed through the actual WASM/adapter of the earlier app hash above, hosted temporarily in a VM; images, candidates, fields and drafts unchanged apart from that build's restore-history entries |
| Export/accounting | Actual serialized UTF-8 byte count matches core accounting; no unreviewed value exported as accepted |
| Timing and memory | No timing samples or manual-check measurements in this case format |

Of the 40 selected literal source quotations, 38 matched the saved OCR after
whitespace/case normalisation. Two exposed unit-prefix loss: source PDF pages 34
and 36 contain `µmol/L`, but saved OCR reads `mol/L`. This changes the unit and
requires source-image review; do not infer or silently repair a missing prefix.
These are selected transcription spot checks, not a clinical accuracy score or
an exhaustive list of OCR errors. The timing harness uses artificial document
metadata, as described in the pack, so this case is not an adjudicated abstraction.

Successful retention and reopening do not establish correct transcription of
every measurement. The separate timing report has now been validated above.
**Download test report** at the top of the harness
includes the cold/warm samples. **Save case JSON** downloads the evidence case
inspected here. OS memory and the manual gates remain outstanding.

### Laptop timing and manual checks

Regenerate the harness with the browser command above, then open
`reports/local/browser-check.html` in Chromium. The command writes the page even
if its automatic browser launch is blocked. The production HTML is unchanged by
this development-only tooling.

The harness includes a ninth check group for report encoding and timing-summary
regressions. Its **Download test report** control saves JSON with the production
HTML's SHA-256/size, dictionary hash, build, browser user-agent, viewport and check
results. Add exact OS/browser versions, physical RAM and run conditions to the
notes. The browser's device-memory hint is approximate and does not establish
physical RAM or total process memory. Headless runs also write
`reports/local/browser-results.json`; incomplete or failed runs cannot pass the
runner by displaying a success message alone.

For the optional timing run, select 21–80 distinct representative fictional
narrative screenshots, each at most 10 MB and 2.1 million pixels. The first read
uses a newly created OCR worker; all remaining reads reuse it. Timing starts after
preview preparation and covers the normal form's decoding, OCR, evidence update
and Review rendering. It excludes choosing files, reading them into previews and
hashing them. Cold time must be at most 15,000 ms; warm p95 uses the nearest-rank
method over at least 20 warm reads and must be at most 8,000 ms. This measures
worker-cold startup in an already loaded page, not browser startup from disk.
Input order is the file picker's order; per-image hashes identify every sample.

Ready-made inputs are in the
[40-image synthetic screenshot ZIP](../tests/fixtures/synthetic-screenshots.zip).
Extract it and choose **all 40 PNGs**, then check the fictional-data declaration.
The set reproduces complete source PDF pages 4–43: 40 different clinical documents,
with the cover/index omitted and the original training footers retained. Each is
1203 × 1700 pixels (2,045,100 pixels), below the 2.1-million-pixel cap. The set is
40 different documents, not resized or renamed copies of the same screenshot.
It supports one worker-cold read and 39 warm reads; the 80-capture memory gate
still requires additional distinct material.

The [manifest](../tests/fixtures/synthetic-screenshots/manifest.json) records source
PDF/rules/dictionary checksums, renderer versions, source page/title/date, image
dimensions and hashes. Matching TXT files preserve PDF-extracted source text;
each image has a selected literal quote checked against that text and a
review-focus note informed by the supplied abstraction rules. The documents cover
history, plans, uncertainty, negation, different device sizes, changing weights,
transient physiology, deterioration and recovery. These are transcription/context
spot checks, not adjudicated coding labels. Source PDF missing-glyph boxes have
been preserved and are a limitation of the input.

Regenerate with `odin run tools -o:speed -out:second-read-tools -- screenshots`
from the repository root. It requires the ignored original references, Poppler
(`pdftoppm`, `pdftotext`) and `zip`; using the supplied PNGs/ZIP requires no such
installation. The generator rejects a changed source PDF rather than guessing its
document boundaries. Original reference files remain ignored. Native checks
verify all image/text hashes, distinct images, quotes, page sequence and size
bounds. These PDF-derived screenshots provide a reproducible synthetic workload;
they do not establish representative hospital EPR layout or clinical accuracy.
On 6 December 2026, all 40 PNGs decoded and passed size/hash/uniqueness checks;
all 82 ZIP members passed CRC and matched the generated files. Source pages 4,
33 and 43 were visually inspected, and system Tesseract read their selected
expected quotes. The three previously established source PNG fixtures also match
their corresponding new-pack images byte for byte. These input checks do not
measure embedded-browser OCR performance. The later user-reported timing result
is recorded separately above.

The run explicitly closes the current synthetic case. It rejects identical image
bytes, requires a fictional-data declaration, and fails if the tab becomes hidden.
Stop finishes the current image and records cancellation without a latency pass.
Errors keep accepted evidence in the case and leave an explicit failed result.
The retained case permits manual source inspection and actual disk downloads.
Timing alone does not establish OCR or coding accuracy; representative inputs and
readability still require human inspection. The development page adds report and
test overhead; repeat a representative production workflow before final sign-off.

For memory, record total browser/worker memory in a clean profile **before opening
the harness**, then track peak memory through an 80-image run. Record the same
metric, baseline/peak/end values, units and measurement method in the notes. Count
each process once. Peak minus baseline must be at most 1,000,000,000 bytes; a JS
heap reading or WASM memory cap cannot establish that result. Memory, real sharing,
disk downloads, offline inspection and visual checks start as `not_run`; their
report statuses are explicit operator observations.

Use the [laptop checklist](laptop-checklist.csv) for the manual scenarios below.
Do not replace missing measurements with passing statuses. In this environment,
the measurement flow was exercised with the real WASM/UI in a temporary DOM host
using simulated image decoding/OCR: a 21-image run, duplicate rejection, missing
declaration, cancellation and OCR failure passed their control-flow checks.
These checks provide no actual OCR latency, memory or rendering measurements.
Native tooling tests validate structured report parsing, including missing,
duplicate, malformed and non-passing result handling.

### Remaining manual checks

Run the same page interactively and inspect its result, then perform these checks:

1. Open the production HTML directly in a clean profile while disconnected. Read
   fictional images, crop, confirm, download JSON/CSV and reopen. Inspect network
   requests and CSP failures; app-originated traffic must remain absent. Browser
   and operating-system services are outside that claim.
2. Share the fictional records window using the real picker. Select the document
   area, retain relevant headings, confirm the case/document and start collection.
   Scroll normally with the companion visible but unfocused. Verify Capture now,
   pause/drain, resume and stop. The app never reads unseen pages automatically.
3. Scroll too quickly, hide the companion, resize the source and stop sharing.
   Verify visible/persisted interruptions and revisit missing views. Brief views
   between observations can be missed without detection: no completeness claim.
4. Pause/drain before changing document and stop before changing case. No stale
   image or OCR result may enter another case. Repeat passages must preserve all
   sources; different dates, numbers, negation and episodes remain separate.
5. Check repeated sentences with save/reopen, headings separated by blank lines,
   an unpunctuated section change, a qualifier split across views, conflicts and
   measurement units. Inspect highlights against the original image. New evidence,
   failed edits and drafts must not export stale confirmations.
6. Select a new image while a crop is preparing. Verify the newer preview remains.
   After blank-image OCR fails, discard its preview and start collection without
   losing case work. Test invalid images/cases and sharing denial visibly.
7. Inspect widths 390, 768 and 1366 px, display scaling, keyboard/focus order,
   labels, announcements, dialog navigation and long content. Save synthetic-only
   screenshots in `reports/local/`; a passing DOM check does not verify usability.
8. Run at least 20 representative narrative crops for warm p95, and 80 captures
   for memory. Measure the full browser/OCR-worker increment against a clean
   baseline, including transport and WASM memory. Native timing is insufficient.

## Completion gates

These are engineering targets, not clinical validation criteria.

| Gate | Target | Current status |
| --- | --- | --- |
| Distribution | One HTML ≤15 MB; direct-file/offline core, no end-user install/server/download | Most recent recorded build passes size/asset checks; optional native Ollama runner is separate. Native file permissions and browser/offline inspection remain pending |
| Cold OCR | ≤15 seconds on the recorded CPU-only laptop | Earlier build: validated 6,000.2 ms synthetic run; current rebuild unmeasured |
| Warm OCR | p95 ≤8 seconds over ≥20 representative crops, each ≤2.1 million pixels | Earlier build: validated 4,688.9 ms over 39 warm reads; current rebuild unmeasured |
| Browser memory | ≤1 GB incremental browser/worker memory through a one-hour file-backed mixed-document/patient run; retain the 80-capture memory-mode check | Unmeasured; source-buffer/WASM component measurements do not replace it; WASM linear memory separately capped at 768 MiB |
| Offline | No app requests during capture/OCR/save/reopen | Static CSP and bundled-asset checks pass; browser inspection outstanding |
| Collection | Explicit start, bounded queue, pause/drain/resume, safe stop and visible gaps | Native policy checks and user-reported synthetic-stream browser check pass; real sharing outstanding |
| Evidence/review | Ownership, source images, unknown versus negative, units, drafts/history and stale exclusion survive reopening | Native checks and user-reported browser confirmation/reopen/draft checks pass; OS downloads and wider manual scenarios outstanding |
| Retrieval | ≥95% readable labelled passages with supported terms | Engineered text check passes; OCR-to-evidence retrieval unmeasured |
| Platforms | Windows/Edge primary, macOS/Chrome and Linux/Chrome smoke checks | Linux/Chromium functional smoke passed at the reported viewport; Windows/macOS and manual platform checks outstanding; no Safari/Firefox support claim |
| Reviewer benefit | ≥20% median time reduction without more erroneous confirmations | Not measured |

One OCR job and at most two waiting snapshots are accepted. Queue overload records
a visible gap and continues with the latest view when capacity returns. Other
capture interruptions pause. Pause drains accepted work; stop cancels stale/queued
results. Memory-only cases retain at most 80 captures and 160 MB of serialized
data; explicitly enabled file-backed cases have the limits described above.
Images use validated references across the WASM boundary, while metadata is
transferred per call. Legacy JSON includes images; evidence files store sources
once and checkpoint the case metadata. Request arenas are freed between operations,
rejected new images are released and case closure replaces the WASM instance.
These bounds need full-browser memory verification.

## Reviewer exercise

Use two representative reviewers and the six cases in
`tests/fixtures/records.html`. The [trial sheet](reviewer-trial.csv) assigns each
case to manual and assisted work across reviewers in opposite orders. Give a
practice run outside timed cases. Keep requested fields and expected source facts
identical; include review, correction, saving and transfer preparation in timing.

Record omissions, incorrect confirmations and corrections against a separately
checked answer sheet. A domain specialist must adjudicate coding labels; dictionary
hints are not authoritative answers. Compare per-case time, report the median
percentage reduction and errors by mode. The small exercise is descriptive. If
quality worsens or the target is missed, report and investigate it before claiming
benefit. No trial results or client approvals are asserted.

## Optional model

The optional Ollama implementation and current live checks are described at the
top of this report and in [the workflow notes](ollama-interpretation.md). Metadata
checks are available with an explicit endpoint/model; they do not establish model
quality. No inference runtime or weights are bundled. Millie remains deferred.
The earlier [Millie research recommendation](millie-research.md) compares smaller
Millie releases with Millie 2 using the paper and official documentation. It
recommends a separate smaller-model native CPU experiment before integration;
Millie 2 has no established CPU-only path for this target. Actual model latency,
memory and extraction-quality measurements are blocked by missing assets and
download access; the [feasibility record](millie-feasibility.json) leaves them null.
Any future experiment must preserve offline direct-file loading, bounded
CPU/memory, cancellation, validated structured evidence and human confirmation.
Pin runtime/model identity, licences and checksums, then measure judged correctness,
abstentions, correction effort, latency, memory and benefit on held-out examples.
Do not weaken CSP, add a server requirement or silently use cloud inference.
Real-record use, authoritative audit coding, managed deployment and clinical
approval remain separate work.
