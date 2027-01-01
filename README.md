<img src="src/brand/mark.svg" width="112" height="88" alt="" />

# Lighten

Turn screenshots and scrolling documents into searchable text. Lighten reads
printed English offline and keeps the original images beside the text for
checking.

**[Download Lighten.html](https://github.com/39fold/lighten/releases/latest/download/Lighten.html)**
· [Latest release](https://github.com/39fold/lighten/releases/latest)

These instructions cover the [v1.1.0 repository build](Lighten.html).
In v1.0.0, the demo button reads **Read 12 fictional records** and the AI
connection requires a separate authorisation checkbox.

Open the downloaded file in a modern desktop browser. Some features depend on
browser support and device permissions. The single HTML file includes OCR and
the demos. No installation, account or internet connection is needed to use
them. Ollama is optional. Lighten opens in dark mode. Choose **Theme → Light**
to switch.

**Use fictional material only.** Lighten has no clinical validation. Save your
work before closing the page. Downloads are unencrypted.

## Try the built-in demo

1. **Collect** — choose **Try a fictional case** to follow Patient A through 12
   records spanning three years of cardiac care.
2. **Explore** — try **Find “closure”**. Reopen **Case guide** to **Find
   “weight”** or check your timeline against the originals.
3. **Ask** (optional) — choose **Prepare a question about all 12 records**. This
   includes records hidden by search. Check the selection before running a local
   model. Verify each quote.

For your own example, start a **New workspace**, paste a screenshot and choose
**Read this view**. Or **Share a window**, check the crop and choose **Read as I
scroll**. Scroll slowly and check **Collection gaps** for missed text. Use
**Save workspace** to keep the images, OCR and drafts together. On small screens
this button reads **Save**.

## Ask about your documents

Reading and searching work offline. Direct AI requires an approved Ollama
service at `127.0.0.1:11434` with an installed text model. Set
`OLLAMA_NO_CLOUD=1` and restart Ollama. If you use an SSH tunnel, the selected
text goes to the computer at the other end. If your browser blocks the connection,
choose **Manual handoff**.

In **Explore**, ticking a view selects it for AI. Search keeps your selection.
**Clear selection** unticks all views and keeps the search. If the search hides
selected views, Lighten highlights the count before you run or prepare a prompt.

In **Ask**, choose the views to include, then follow three steps.

1. **Connect to Ollama** authorises the connection. Lighten checks the
   service and lists installed models without sending document text.
2. **Choose a model**. Lighten checks compatibility and sizes the request
   automatically.
3. Check **Review selection**, then choose **Summarise** with the view count.
   You can also extract key points or ask a question. Only the final action
   sends the selected text. Images stay in the browser.

**Connection help**, **Advanced settings** and **Manual handoff** are optional.
Check each draft against the original images.

## Review structured fields

Choose **Workflow → NCHDA example → Try a one-page demo**. Confirm the case,
choose **Read screenshot** and compare the proposed weight with the original.
Enter your initials to **Approve & next**, or choose **Change** or **Defer**.
The draft CSV leaves unapproved values blank. Cases and workspaces save
separately.

## Build and test

Use the [pinned Odin compiler](odin-version.txt) and `wasm-ld`. Edit `src/` and
regenerate the HTML from the repository root.

```sh
odin build tools -o:speed -vet -warnings-as-errors -out:lighten-tools
./lighten-tools build
./lighten-tools check
odin test tests/odin -out:lighten-tests
odin test tools -out:lighten-tool-tests
```

See [CI](.github/workflows/ci.yml) for browser checks. [MIT licence](LICENSE).
