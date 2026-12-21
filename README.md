<img src="src/brand/mark.svg" width="112" height="88" alt="" />

# Lighten

Turn screenshots and scrolling documents into searchable text. Lighten reads
printed English offline and keeps the original images beside the text for checking.

**[Download Lighten.html](https://github.com/39fold/lighten/releases/download/v1.0.0/Lighten.html)** (9.72 MB) · [Lighten v1.0.0 release](https://github.com/39fold/lighten/releases/tag/v1.0.0)

Open the downloaded file in a modern desktop browser. Some features depend
on browser support and device permissions. The single HTML file includes
OCR and the demos. No installation, account or internet connection
is needed to use them. Ollama is optional. Lighten opens in dark mode.
Choose **Theme → Light** to switch.

**Use fictional material only.** Lighten has no clinical validation.
Save your work before closing the page. Downloads are unencrypted.

## Try the built-in demo

1. **Collect** — choose **Read 12 fictional records** to follow Patient A
   through three years of cardiac care.
2. **Explore** — try **Find “closure”** and **Find “weight”**. Check your
   timeline against the originals using the built-in answer key.
3. **Ask** (optional) — choose **Prepare a question about all 12 records**.
   Check the selection before running a local model. Verify each quote.

For your own example, start a **New workspace**, paste a screenshot and choose
**Read this view**. Or **Share a window**, check the crop and choose **Read
as I scroll**. Scroll slowly and check **Collection gaps** for missed text.
Use **Save workspace** to keep the images, OCR and drafts together.

## Ask a local model (optional)

For summaries, key points or answers with quotations, use an approved Ollama
service at `127.0.0.1:11434` with an installed text model. Set
`OLLAMA_NO_CLOUD=1` and restart Ollama. If you use an SSH tunnel, the selected
text goes to the computer at the other end.

In **Ask**, authorise the connection, choose **Connect to Ollama** and select
a model. Leave context and reply limits on **Auto**. Preview the selected
text before choosing **Run on selected sources**. Images stay in the browser.
If the browser blocks the connection, choose **Use manual chat without
connecting**. Check each draft against the original images.

## Review structured fields

Choose **Workflow → NCHDA example → Try a one-page demo**. Confirm the case,
choose **Read screenshot** and compare the proposed weight with the original.
Enter your initials to **Approve & next**, or choose **Change** or **Defer**.
The draft CSV leaves unapproved values blank. Cases and workspaces save separately.

## Build and test

Use the [pinned Odin compiler](odin-version.txt) and `wasm-ld`. Edit `src/` and
regenerate the HTML from the repository root.

```sh
odin run tools -o:speed -out:lighten-tools -- build
odin run tools -o:speed -out:lighten-tools -- check
odin test tests/odin -out:lighten-tests
odin test tools -out:lighten-tool-tests
```

See [CI](.github/workflows/ci.yml) for browser checks. [MIT licence](LICENSE).
