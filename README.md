<img src="src/brand/mark.svg" width="96" height="76" alt="" />

# Second Read

Read visible documents alongside an offline second reader. Collect passages and
source images, then check and approve each proposed value yourself.

**[Download Second Read — ScreenRead.html](https://github.com/ai-mindset/second-read/releases/latest/download/ScreenRead.html)**

1. Download the HTML file using the link above.
2. Open it in desktop Chrome or Edge. Everything needed for OCR is in that file;
   there is no installation, account or build step.
3. Enter a fictional case name and choose **Open case**, then **Use screenshots
   instead → Try fictional operation image** to try the included example.

**Synthetic material only.** This is an experimental demo, not a validated clinical
tool. **Save your case before closing:** unsaved work is lost.

<details>
<summary>Read your own fictional documents and review the results</summary>

Share the records window, check the proposed view and case, then choose
**Start automatic reading**. Scroll with Second Read visible; use **Change
document** before reading another document. Pasted/chosen screenshots work too.

Choose **Continue to review** to pause collection and finish pending reads.
Check each passage against its source image, then **Approve**, **Change** or
**Defer**. Choosing a suggestion never approves it; new evidence requires
reapproval. Save the case to retain images and unfinished edits, and export CSV
for manual transfer. Nothing writes to an EPR or audit database.

Only visible views are collected. Fast scrolling can leave gaps, and large views
may be reduced for OCR: check readability and revisit missed content. The
[fictional records viewer](tests/fixtures/records.html) supplies more sample
documents; to use it offline, download its HTML file too.

</details>

<details>
<summary>What is included, and where is my data kept?</summary>

- **Local OCR and search:** embedded Tesseract and a provisional dictionary of
  648 rows across 32 NICOR/NCHDA fields. The HTML needs no runtime downloads.
- **Evidence and review:** retained images, OCR coordinates and document context;
  prepared measurements/device identifiers/NYHA values, source-wording drafts
  and manual corrections. Dictionary hints do not establish submission codes.
- **Storage:** memory-only cases allow 80 views/160 MB serialized data. An
  explicitly selected local evidence file allows 1,000 views/1 GB, with 20 MB
  metadata. Reopened archives are read-only until selected for writing.
  Only completed saves/checkpoints retain work. [Storage details](docs/source-storage.md).
- **Offline core:** the browser makes no model connections and bundles no model
  runtime or weights. Capture, OCR and human review use the downloaded HTML.

</details>

<details>
<summary>Optional local AI interpretation</summary>

AI interpretation requires separate setup. A developer command sends exported
synthetic text through an explicitly configured SSH tunnel to Ollama; you import
the evidence-linked proposals into paused Review and approve each field yourself.
The single HTML does not include a language model.

Live probes exposed semantic errors and omissions despite valid quotations.
Model quality and reviewer benefit remain unverified.
[Setup and workflow](docs/ollama-interpretation.md).

</details>

<details>
<summary>Verification and current limitations</summary>

Native tests, vetted builds, generated-file checks and automated Linux browser/OCR
checks pass, including the first [GitHub-hosted main run](https://github.com/ai-mindset/second-read/actions/runs/49010535952).
Real sharing, offline network inspection, memory, accessibility, Windows/macOS
support and reviewer benefit remain open. Chrome on Linux has automated test
evidence; Edge and other platforms still need hands-on verification.

A lightweight 16 GB CPU-only laptop is the target. Server inference does not
establish that target or clinical accuracy. This is not a NICOR submission system.
[Evidence and open gates](docs/evaluation.md).

</details>

<details>
<summary>For developers: build, test and release</summary>

Downloading the ready-to-open HTML requires none of these tools. To change the
app, use the compiler pinned in [odin-version.txt](odin-version.txt) and `wasm-ld`.
Odin owns domain logic and compiles to embedded WASM with zero host imports;
JavaScript handles browser APIs, rendering and OCR promises. No Node/npm setup is
required. Edit source and rebuild the generated HTML.

```sh
odin build tools -o:speed -vet -warnings-as-errors -out:second-read-tools
./second-read-tools build
odin test tests/odin -vet -warnings-as-errors -out:second-read-tests
odin test tools -vet -warnings-as-errors -out:second-read-tool-tests
./second-read-tools check
```

[Architecture](docs/odin-architecture.md) · [CI and publishing](docs/ci.md) ·
[Laptop checklist](docs/laptop-checklist.csv). Original `references/` and local
reports stay ignored; neither is needed for ordinary builds.

`VERSION` is the sole working version. After a bump, rebuild; snapshot branches
must match `./second-read-tools branch-name`. Historical evaluation identities
stay fixed. Push a `v<VERSION>` tag from `main` to run CI and create a draft
release with the verified HTML attached. Review and publish the draft on GitHub;
no GitHub CLI is required. Users download the HTML directly from the release.

</details>

[MIT licence](LICENSE) · Embedded third-party notices retain their own terms;
[vendor provenance and hashes](src/vendor/manifest.json).
