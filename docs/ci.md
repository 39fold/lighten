# Continuous integration

[CI](../.github/workflows/ci.yml) runs on pull requests to `main`, pushes to
`main` or `v*` tags, merge-queue candidates, manual dispatch and a weekly schedule.
There are no path filters: documentation and automation changes receive the same check.
New commits cancel older runs for the same pull request. Main-branch runs are
not interrupted by subsequent pushes.

The single **CI checks** job on `ubuntu-24.04` must pass all of these gates:

- Actionlint validates the workflow, including shell snippets when the runner's
  ShellCheck is available.
- The native tools build uses `-vet -warnings-as-errors`.
- `second-read-tools check` rebuilds WASM and compares the app/viewer against the
  committed files, verifies vendor hashes and enforces the 15 MB HTML budget.
  Its WASM build also uses `-vet -warnings-as-errors`, so separate check-only
  compilations are unnecessary. CI compares HTML before any regeneration.
- Both native test suites run with their default memory tracking enabled.
- Synthetic retrieval must meet the existing held-out recall threshold of 95%
  and pass the fictional source checks.
- The existing browser harness runs in the runner's Google Chrome, with its
  sandbox enabled, using actual embedded WASM/OCR and synthetic fixtures. Missing
  sandbox support, failure or an incomplete report fails the job. The Odin runner
  waits for an explicit terminal console report under a four-minute real deadline;
  it does not fast-forward timers while OCR workers are running. Logs are bounded
  to 4 MB, and the runner terminates and reaps Chrome on completion or failure.
- The checkout must remain unchanged after all checks.

The workflow downloads the official Odin archive recorded in
[the checksum lock](../.github/odin-linux-amd64.json), checks SHA-256 before
extraction, and requires its compiler identity to match
[odin-version.txt](../odin-version.txt). The monthly release archive contains the
pinned nightly binary. Ubuntu's LLVM 14 WASM linker matches the existing build's
linker major version. Archive/compiler/linker changes need a deliberate update,
artifact comparison and the complete checks. Actionlint is also checksum-pinned.
The runner image, browser and Ubuntu package patch versions receive upstream
updates; exact compiler/linker/browser versions are retained in each run.
WASM compilation maps project and compiler paths to stable prefixes, retaining
assertion locations while making the generated HTML independent of checkout and
compiler installation directories.

The checks job has a 20-minute limit, a read-only repository token, no persisted checkout
credentials and no project secrets. Actions are pinned to full commit hashes;
Dependabot proposes weekly updates for review. Pull requests execute through
`pull_request` on GitHub-hosted runners. No private SSH keys, Ollama server,
self-hosted hospital machine or patient records belong in this workflow.

Synthetic environment/evaluation/browser diagnostics are retained for seven days,
including after a failed check when available. The full browser harness is a
separate seven-day artifact on failed, non-cancelled runs only; successful runs
retain the small reports/logs without duplicating the embedded app. Only a
successful complete run uploads the verified `ScreenRead.html`, identified by
its tested commit, for fourteen days. Ordinary checks do not change repository
source files or publish releases. Version-tag pushes additionally create a
private draft with the tested HTML attached, after the checks job succeeds.

## Draft a release by pushing a tag

End users download `ScreenRead.html` from a GitHub Release and open it locally.
They need no compiler, source checkout, ZIP extraction or GitHub account. The
README's permanent download address is:

`https://github.com/ai-mindset/second-read/releases/latest/download/ScreenRead.html`

Maintainers need only ordinary Git and the GitHub website; no GitHub CLI or
local API token is required. First merge the intended source, rebuilt HTML,
`VERSION`, release workflow and [release notes](release-notes.md) into `main`.
Then, from a clean checkout:

```sh
git switch main
git pull --ff-only origin main
git tag -a "v$(cat VERSION)" -m "Second Read $(cat VERSION) experimental demo"
git push origin "refs/tags/v$(cat VERSION)"
```

The tag push runs the full CI suite. A separate job then requires the tag to
match `VERSION` and the tagged commit to be in `main` history. It creates a
**draft** release and attaches the unchanged `ScreenRead.html` from that exact
commit, which has already passed the generated-artifact and browser checks.
Only this tag-triggered job receives `contents: write`; it uses the built-in
GitHub token through curl and jq, with no extra secret or local installation.
No public release is made automatically.

After the tag run succeeds:

1. Open **Releases**, review the draft and its attached `ScreenRead.html`, and
   check the release notes. The job summary also links to the draft.
2. Select **Set as the latest release**, leave **Set as a pre-release** unchecked,
   and publish. An ordinary release makes the permanent `latest/download` link
   work; the experimental title and notes retain the synthetic-only limits.
3. Download the HTML through the README link, compare it with the tested file,
   open it and try the fictional image. Until this succeeds, do not report
   download verification as passed.

Each new release needs an unused version. Never replace a release or retarget
its tag. The job refuses an existing release, including a draft; if an upload
fails, inspect the draft before recovering it manually. Do not blindly rerun
an incomplete release or report a failed upload as ready. CI never deletes or
overwrites releases/assets. The HTML is the only required user download;
GitHub's automatically generated source archives are for developers.

This release remains a synthetic-only proof of concept; publication makes no
clinical or production-readiness claim. The permanent download URL becomes
available only after a draft is published.

## Repository setup

Once the workflow has run, configure a ruleset or branch protection on `main` to
require **CI checks** before merging, require the branch to be up to date (or use
the merge queue), and require pull requests with review. Keep force pushes and
branch deletion disabled. Workflow files cannot enforce repository settings;
adding this configuration alone does not make CI a merge requirement.

Review action updates and changes under `.github/` as executable code. Check the
job logs and download diagnostics when a gate fails. Fix and rerun the failed
check; do not disable the sandbox, memory tracking or artifact comparisons.

## What CI does not establish

Hosted Linux checks do not establish Windows/macOS compatibility, real screen
permissions, real file dialogs, accessibility, disconnected network behaviour,
target-laptop OCR latency/memory or reviewer benefit. See
[evaluation](evaluation.md) for those gates. Deterministic interpretation tests
exercise validation and review boundaries without inference; live model quality
and server/SSH availability remain separate local synthetic tests described in
[the Ollama guide](ollama-interpretation.md). A green run is regression evidence,
not clinical validation or a guarantee of correctness.

The workflow follows GitHub's guidance for
[secure use](https://docs.github.com/en/actions/reference/security/secure-use),
[concurrency](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/control-workflow-concurrency),
[artifacts](https://docs.github.com/en/actions/tutorials/store-and-share-data),
[Dependabot action updates](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/secure-your-dependencies/auto-update-actions)
and [required status checks](https://docs.github.com/en/repositories/configuring-branches-and-merges-in-your-repository/managing-protected-branches/about-protected-branches).
