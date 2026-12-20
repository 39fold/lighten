<img src="src/brand/mark.svg" width="112" height="88" alt="" />

# Lighten

## TL;DR: download and use

1. Open [Lighten.html](Lighten.html) and click **Download raw file** in
   GitHub's file toolbar. Save it as `Lighten.html`.
2. Open the saved file in desktop Chrome or Edge. OCR runs offline; no
   installation or account is needed.
3. Choose **Try a one-page demo**, confirm the fictional case and choose
   **Read screenshot**. Check the proposed weight against the original image.
   Enter your initials to **Approve & next**, or choose **Change** or **Defer**.
4. For a longer review, close the demo and choose **Try the full fictional case**.
   Add letters and ward notes with the **Fictional record** picker. Check the
   timeline and collection gaps before choosing **Continue to review**.
5. Save the case before closing. Only approved values appear in the draft CSV.
   Use fictional material only. Downloads are unencrypted.

This is an **experimental** demo. Only captured views are read, so check for
missed text when scrolling. Unsaved work is lost on closing. The HTML includes
OCR, not a language model; optional interpretation uses separate Ollama tooling.

## Contribute

Choose your OS below to clone the repository and install the compiler pinned in
[odin-version.txt](odin-version.txt). Tool downloads go into the ignored
`.build/` directory; the PATH changes apply to your current terminal.

<details>
<summary>Windows x64 - PowerShell with WinGet</summary>

Install Git and the C++ build tools (skip any you already have):

```powershell
winget install --id Git.Git --exact --source winget
winget install --id Microsoft.VisualStudio.2022.BuildTools --exact --source winget --override '--wait --passive --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended'
```

After installation finishes, restart if requested and open a new PowerShell:

```powershell
git clone https://github.com/ai-mindset/lighten.git
Set-Location lighten
$odinRelease = (Get-Content odin-version.txt -Raw).Trim().Split(':')[0] -replace '-nightly$', ''
New-Item -ItemType Directory -Force .build | Out-Null
Invoke-WebRequest "https://github.com/odin-lang/Odin/releases/download/$odinRelease/odin-windows-amd64-$odinRelease.zip" -OutFile .build/odin.zip
Expand-Archive .build/odin.zip -DestinationPath .build/odin
$odinDir = (Get-ChildItem .build/odin -Filter odin.exe -Recurse | Select-Object -First 1).Directory.FullName
$env:Path = "$odinDir;$env:Path"
```

The Windows archive includes `wasm-ld`; no separate LLVM installation is needed.

</details>

<details>
<summary>macOS - Terminal (Apple Silicon or Intel)</summary>

Install [Homebrew](https://brew.sh/) first. If Xcode command-line tools are
missing, run `xcode-select --install` and finish that installation before
continuing. This builds the pinned compiler from source on either architecture:

```sh
brew install git llvm@21 lld@21
git clone https://github.com/ai-mindset/lighten.git
cd lighten
odin_version=$(cat odin-version.txt)
odin_release=${odin_version%-nightly:*}
git clone --depth 1 --config core.abbrev=7 --branch "$odin_release" https://github.com/odin-lang/Odin.git .build/odin
LLVM_CONFIG="$(brew --prefix llvm@21)/bin/llvm-config" make -C .build/odin nightly
export PATH="$PWD/.build/odin:$(brew --prefix lld@21)/bin:$PATH"
```

</details>

<details>
<summary>Linux - Bash (Ubuntu/Debian, x64 or ARM64)</summary>

```sh
sudo apt-get update
sudo apt-get install -y git curl clang lld
git clone https://github.com/ai-mindset/lighten.git
cd lighten
odin_version=$(cat odin-version.txt)
odin_release=${odin_version%-nightly:*}
case "$(uname -m)" in
  x86_64) odin_arch=amd64 ;;
  aarch64|arm64) odin_arch=arm64 ;;
  *) echo 'Use the Odin source-build instructions for this architecture.'; exit 1 ;;
esac
mkdir -p .build/odin
curl --fail --location "https://github.com/odin-lang/Odin/releases/download/$odin_release/odin-linux-$odin_arch-$odin_release.tar.gz" -o .build/odin.tar.gz
tar -xzf .build/odin.tar.gz -C .build/odin --strip-components=1
export PATH="$PWD/.build/odin:$PATH"
```

On other distributions, install Git, curl, Clang and LLD with your package
manager in place of the two `apt-get` commands.

</details>

Then build and check from the repository root. These commands work in
PowerShell, Bash and Zsh:

```sh
odin version
odin run tools -o:speed -vet -warnings-as-errors -out:lighten-tools -- build
odin test tests/odin -vet -warnings-as-errors -out:lighten-tests
odin test tools -vet -warnings-as-errors -out:lighten-tool-tests
odin run tools -o:speed -vet -warnings-as-errors -out:lighten-tools -- check
odin run tools -o:speed -vet -warnings-as-errors -out:lighten-tools -- evaluate
```

For browser checks, install Chrome/Chromium and set its executable path:

```powershell
# Windows PowerShell (adjust if Chrome is installed elsewhere)
$env:LIGHTEN_BROWSER_PATH = "$env:ProgramFiles\Google\Chrome\Application\chrome.exe"
```

```sh
# macOS
export LIGHTEN_BROWSER_PATH='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
```

```sh
# Linux (or set the full path to Chrome)
export LIGHTEN_BROWSER_PATH=chromium
```

```sh
odin run tools -o:speed -vet -warnings-as-errors -out:lighten-tools -- browser
```

Linux browser checks run in CI; Windows/macOS setup and browser checks still
need hands-on verification. No Node/npm setup is needed. See the
[Odin installation guide](https://odin-lang.org/docs/install/) for
troubleshooting and [LLD documentation](https://lld.llvm.org/WebAssembly.html)
for `wasm-ld`.

Edit `src/engine/` for domain logic, `src/wasm/` for transport, and
`src/browser/`, `src/template.html` and `src/styles.css` for the browser
interface. Rebuild `Lighten.html`; it is generated, so do not edit it
directly.

Open a pull request with the change, a synthetic example and the checks you ran.
Keep processing local and preserve explicit reviewer approval. The project uses
the [MIT licence](LICENSE); embedded third-party licences retain their own
terms.

To release, push a `v<VERSION>` tag for a commit on `main`. CI publishes the tested
`Lighten.html` and leaves an identical existing attachment unchanged. To release
an existing Lighten tag, run **CI → Run workflow** on `main` with `release_tag` set to it.
