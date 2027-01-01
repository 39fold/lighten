# Lighten

<!-- rumdl-configure-file { "MD033": { "allowed-elements": ["img", "details", "summary", "a"] } } -->

<img src="src/brand/mark.svg" width="112" height="88" alt="" />

Turn screenshots and scrolling documents into searchable text. Lighten reads
printed English offline and keeps each image beside its text for checking.

**[Download Lighten.html](https://github.com/39fold/lighten/releases/latest/download/Lighten.html)**
· [Latest release](https://github.com/39fold/lighten/releases/latest)

Open the downloaded file in a modern desktop browser. Some features depend
on browser support and device permissions. Reading, search and demos need no
installation, account or internet connection. Choose **Theme → Light** to
switch from dark mode.

**Privacy by design.** OCR and search run entirely in your browser. Lighten
sends selected text to the AI service you authorise only when you run a task.
Store exported files securely. Lighten does not encrypt them.

**Use fictional material only.** Lighten is experimental and has not been
clinically validated.

The download connects to local Ollama only when you choose **Connect to Ollama**.
If IT has set up an [intranet gateway](#intranet-setup-for-it), open your
organisation’s Lighten bookmark and sign in to use it.

## Get started

1. **Collect** - paste a screenshot, check the preview and choose **Read this
   view**.
2. **Explore** - search for a phrase and compare the text with the image. Tick
   the views you want to use for AI. Search can hide selected views without
   deselecting them.
3. **Ask** (optional) - choose a summary, key points or a question. See
   **Connect to AI or use a manual chat** below. Check your selection before
   sending and verify each answer against the originals.

## Try the fictional demo

[Follow the case on 39fold](https://39fold.github.io/#lighten) to see how
two records from the same day give different weights.
[More projects from 39fold](https://39fold.github.io/#work)

Start in an empty workspace. In **Collect**, choose **Try a fictional case**
to read 12 records. In **Explore**, try **Find “closure”**. Which procedure
went ahead?

Stay in **Explore**. Reopen **Case guide** after each
search. Try **Find “weight”** to compare conflicting measurements. **Prepare a
question about all 12 records** opens **Ask** with all 12 selected and sends
nothing.

## Save and reopen

Choose **Save workspace** (**Save** on narrow screens).
Verify the JSON download and tick the confirmation box before closing or
choosing **New workspace**. To resume, choose **Collect → Open saved workspace**
and select the file.

<details>
<summary>Read a scrolling document</summary>

In **Collect**, choose **Share a window** and grant permission for the intended
window. Check the document name and crop. Tick **I checked the document name and
the area to collect.** Then choose **Read as I scroll**.

Keep Lighten visible and scroll slowly. Choose **Pause reading** and wait for
pending views to finish. Check **Collection gaps** if shown. Scrolling can miss
passages even without a warning. Choose **Stop sharing** when done. If sharing
is blocked, paste screenshots instead.

</details>

<details>
<summary>Connect to AI or use a manual chat</summary>

**Downloaded file.** Use an approved Ollama server with a text model installed.
Open [Ollama status](http://127.0.0.1:11434/api/status) on the computer running
Lighten. If you see `"disabled": true` under `cloud`, skip setup and go to
**Ask**. If the downloaded page can't connect, see
**Ollama works through SSH but Lighten can’t connect** below.

<details>
<summary>Start Ollama or connect through SSH</summary>

If Ollama runs as a system service, ask its administrator to
[disable cloud features](https://docs.ollama.com/faq) and restart it. Don’t
start a second copy.

**Local Ollama app.** Quit the app first. Run the commands for your system to
disable cloud features for this session.

Windows PowerShell

```powershell
$env:OLLAMA_NO_CLOUD = "1"
ollama serve
```

macOS or Linux Terminal

```sh
OLLAMA_NO_CLOUD=1 ollama serve
```

**SSH tunnel.** Your selected text goes to the remote server. If Ollama is
running there and the tunnel isn’t open yet, replace `USER@SERVER` with your
approved SSH login and run this on the computer running Lighten.

```sh
ssh -N -o ExitOnForwardFailure=yes -L 127.0.0.1:11434:127.0.0.1:11434 USER@SERVER
```

Leave the terminal open and recheck
[Ollama status](http://127.0.0.1:11434/api/status). Press Ctrl+C when finished.

</details>

**Intranet.** Use the bookmark provided by IT. Check the server address shown in
**Ask**. You need only your browser.

In **Ask**, leave limits on **Auto**. Choose **Connect to Ollama** or, on the
intranet, **Connect to AI**. Select a model, check **Review selection** and
choose the task button showing the view count, such as **Summarise 12 views**.

Connecting sends no document text. Running the task sends selected text, source
details, gap count, task and any question. Images stay in the browser.

**Manual chat.** Open **Manual handoff** and choose **Prepare local prompt**. Copy the
prompt into a fresh approved local chat with cloud features and tools disabled.
Paste only the JSON reply into Lighten and choose **Check reply and show
draft**. The clipboard and chat may retain text.

</details>

<details>
<summary>Ollama works through SSH but Lighten can’t connect</summary>

Open [Ollama status](http://127.0.0.1:11434/api/status) on the same computer. If
it is unreachable, check the tunnel. If it reports `"disabled": true` under
`cloud`, check whether Ollama rejects the downloaded page’s file origin. In
[Windows PowerShell](https://learn.microsoft.com/en-us/windows/curl/), replace
`curl` with `curl.exe`.

```sh
curl -i -H 'Origin: null' http://127.0.0.1:11434/api/status
```

A `403 Forbidden` here means the server rejected that origin. Keep the tunnel
open and save your workspace. If local servers are restricted, use the intranet
bookmark or manual chat.

If permitted, use [Python 3](https://docs.python.org/3/library/http.server.html)
to serve the standalone file locally. Create an empty folder, copy **only**
`Lighten.html` into it and open a terminal in that folder.

**Windows PowerShell** with the
[Python launcher](https://docs.python.org/3.13/using/windows.html#launcher)

```powershell
py -3 -m http.server 8787 --bind 127.0.0.1
```

macOS or Linux

```sh
python3 -m http.server 8787 --bind 127.0.0.1
```

Once the server starts, open
[Lighten locally](http://127.0.0.1:8787/Lighten.html), reopen your workspace and
connect to Ollama. Press Ctrl+C in the terminal when finished.

</details>

<details>
<summary>Review structured fields in the NCHDA example</summary>

Save your workspace first. Choose **Workflow → NCHDA example**, then **Try a
one-page demo**. Confirm the screenshot belongs to the case and choose **Read
screenshot**. Compare the proposed weight with the image. Enter your initials
and choose **Approve & next**, or choose **Change** or **Defer**. Unapproved
values stay out of the draft CSV.

Use **Save case** for this separate case format. Optional AI proposals require
the separate Lighten tool and a fictional-only file exchange.

</details>

<a name="intranet-setup-for-it"></a>
<details>
<summary>Intranet setup for IT</summary>

Use a dedicated HTTPS origin with sign-in for both the page and API. Keep Ollama
private, install only approved text models, set `OLLAMA_NO_CLOUD=1` and restart
Ollama.

1. Download the source for the [latest release](https://github.com/39fold/lighten/releases/latest)
   and build the tools and HTML as described below. Replace the example with your
   lowercase HTTPS origin, without a path or trailing slash.

   ```sh
   ./lighten-tools intranet https://lighten.example.org
   ```

2. Serve `.build/intranet/Lighten.html` at the site root. The original
   `Lighten.html` remains standalone. The hosted copy connects only at its
   configured origin.

3. Configure your gateway to forward only four routes under `/lighten-ai/api/`
   to Ollama’s `/api/` endpoint. Allow GET for `status` and `tags` and POST
   for `show` and `chat`. Require same-origin requests with
   `X-Lighten-Request: 1`. Return `X-Lighten-Gateway: 1` on success and 401 or
   403 for denied requests. Lighten refuses redirects. Keep browser credentials
   at the gateway. Do not cache or log payloads.

4. Test the fictional demo in a managed browser. Verify that AI requests start
   only after **Connect to AI** and only the final action sends text. Confirm
   that the gateway rejects signed-out requests. Check that Lighten blocks
   sending if cloud features are enabled, the model changes before sending or
   the page opens on another origin.

**Compatibility.** Intranet drafts record the gateway address. Reopen workspaces
containing those drafts with the standalone or hosted build of Lighten v1.2.0.
Lighten v1.0.0 and v1.1.0 reject the additional field.

</details>

<details>
<summary>Build and test</summary>

Use the [pinned Odin compiler](odin-version.txt) and `wasm-ld`. Edit `src/` and
regenerate the HTML from the repository root.

```sh
odin build tools -o:speed -vet -warnings-as-errors -out:lighten-tools
./lighten-tools build
./lighten-tools check
odin test tests/odin -vet -warnings-as-errors -out:lighten-tests
odin test tools -vet -warnings-as-errors -out:lighten-tool-tests
```

For [browser checks](.github/workflows/ci.yml), run `./lighten-tools browser`
with sandboxed Chromium available.

</details>

[MIT licence](LICENSE).
