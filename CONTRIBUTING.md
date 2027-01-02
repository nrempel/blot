# Contributing to Blot

Thanks for helping. Blot is a free, MIT-licensed iPhone assistant: give it a task and keep talking. Contributions of code, design review, documentation and careful bug reports are all welcome.

By taking part you agree to the [Code of Conduct](CODE_OF_CONDUCT.md). Report vulnerabilities privately as described in the [security policy](SECURITY.md), never in a public issue.

## What Blot values

Read [AGENTS.md](AGENTS.md) for the full contributor instructions, [PRODUCT.md](PRODUCT.md) for the experience and [ARCHITECTURE.md](ARCHITECTURE.md) for provider boundaries. In brief:

- **Simple by default.** Powerful capability revealed through a calm, native interface. No bottom tabs, setup wizards or settings sprawl. Prefer one clear default over a new option.
- **Native iPhone.** SwiftUI and Apple frameworks, with the monochrome ink identity from the [design notes](Design/README.md). Support Dynamic Type up to the largest accessibility sizes, VoiceOver and dark mode.
- **The user's own plan.** People sign in with their own ChatGPT account and explicitly authorize their eligible plan. No developer API keys, pasted tokens or paid fallback.
- **Private and local.** History and drafts stay on the device. Credentials live in Keychain, isolated per provider and account. Context crosses channels only when the user allows it.
- **Consent before action.** Investigations stay read-only. Show the exact destination and payload before any write. Never replay an uncertain side effect.
- **Honest state.** Show only work that exists. Keep fictional data behind explicit test launch arguments and never present it as real activity.
- **Small, verified steps.** Deliver the smallest usable end-to-end flow. Say what was verified and what wasn't.

## Set up

Use a Mac with **Xcode 26 or newer** for the app. Blot has no third-party package dependencies and needs no Apple developer account, API key or ChatGPT account to build and run the demo.

```sh
git clone https://github.com/nrempel/blot.git
cd blot
open Blot.xcodeproj
```

Select the **Blot** scheme and an iPhone simulator, then press **⌘R**. For a physical iPhone, follow [Install it yourself](README.md#install-it-yourself).

You can work on portable code and docs on Linux or macOS with Swift 6 and Python 3.10+. Linux can't build the app or run UI tests.

## Try the fictional demo

Launch with `--tour` to explore Blot with fictional channels and workers. In Xcode open **Product → Scheme → Edit Scheme → Run → Arguments** and add `--tour` under **Arguments Passed On Launch**. The demo runs in memory and never contacts ChatGPT or GitHub. Add `--dark-tour`, `--brief-tour` or `--comparison-tour` for other fictional states. See the [simulator review guide](docs/tours.md).

Use the demo for screenshots. Never include real conversations, accounts or credentials in screenshots, logs or issues.

To check real ChatGPT sign-in with your own eligible account, follow [Verify ChatGPT sign-in](docs/verify-sign-in.md). Keep that run private.

## Run the checks

```sh
scripts/test.sh
```

This compiles the portable Swift code with assertions enabled and runs the project and Python checks. It needs Swift 6, Python 3.10+ and the system `/usr/bin/openssl`. It runs offline, with local socket access for disposable HTTP redirects on `127.0.0.1`. Tests use a disposable local signing key and fictional authorization codes and never contact OpenAI. It also checks that local links in Markdown files resolve.

Optional live flags read public endpoints without credentials:

| Flag | What it checks |
| --- | --- |
| `--live-identity` | Blot's configuration against OpenAI's public sign-in and signing-key metadata. It can't confirm account access. |
| `--live` | Anonymous public GitHub reads. Add `--live-association` to verify a known merged pull request. |
| `--live-channel` | A public read across a channel switch and local relaunch, a local review of real commits and a weekly check from another channel with a controlled wake time. |
| `--live-page` | Recovery of a second page of commits after reopening local history, without fetching the first page again. |
| `--live-resume` | Finishing an interrupted public check after reloading. |
| `--live-question` | A dated question against this public repository, including local review after relaunch. |
| `--live-docs` | A search of OpenAI's public documentation MCP server, a page read and a recheck at a controlled return time. |
| `--live-connector` | One anonymous search through the [general read-only MCP client](docs/providers.md#connector-client-and-directory), which the app does not use yet. |

On a Mac, also build the app and UI tests the way CI does:

```sh
xcodebuild build-for-testing -quiet -project Blot.xcodeproj -scheme Blot \
  -derivedDataPath /tmp/BlotBuild -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

Run the native tests affected by your change from Xcode's Test navigator.

For account-free Simulator coverage of inference and recovery, see [Test Blot without an account](docs/testing.md).

Every pull request automatically runs [Portable checks](.github/workflows/portable.yml) on Ubuntu. Pull requests that touch build-relevant paths (`Blot/`, `Share/`, `BlotUITests/`, `Blot.xcodeproj/`, `Tests/`, `scripts/test.sh`, `.swift-format`, or the workflow itself) also run the unsigned [iOS build](.github/workflows/native.yml) on macOS (strict `swift-format` lint, `xcodebuild build-for-testing` with `CODE_SIGNING_ALLOWED=NO` and a cached Xcode module cache, and `scripts/test.sh` including PDFKit) with no credentials or secrets and concurrency cancellation, while docs-only pull requests skip it. Simulator tours and Xcode Cloud stay manual and disabled on pull requests.

The static landing site and draft privacy policy live in `site/` (with `site/.nojekyll` so a future `site/.well-known/` OAuth client metadata file can be served without Jekyll filtering; never commit credentials there). [Deploy site to GitHub Pages](.github/workflows/pages.yml) runs only on pushes to `main` that touch `site/**`, `docs/oauth/client-metadata.json`, or the workflow itself and manual `workflow_dispatch`, so it never fails pull request checks. When `docs/oauth/client-metadata.json` is present on `main`, the workflow stages it to `oauth/client-metadata.json` in the Pages artifact (served at `https://nrempel.github.io/blot/oauth/client-metadata.json` with `.nojekyll`). To publish the site for the first time, the maintainer must enable GitHub Pages in **Settings → Pages → Source: GitHub Actions** (GitHub Pages allows only one source, so this workflow publishes both the landing site and OAuth metadata). Preview locally with `python3 -m http.server -d site`.

## Adding files

`Blot/`, `Share/` and `BlotUITests/` are Xcode buildable folders, so adding or removing a `.swift` file in those folders needs no `Blot.xcodeproj/project.pbxproj` edit. If a new file in `Blot/` has no Apple UI or Keychain dependencies and should compile in the portable suite, add its path in sorted order to [scripts/portable-files.txt](scripts/portable-files.txt). Register new portable test suites as one line in the sorted block near the bottom of [Tests/main.swift](Tests/main.swift).

## Format Swift code

Blot uses [swift-format](https://github.com/swiftlang/swift-format) with the repository's [.swift-format](.swift-format) configuration. Lint strictly before opening a pull request:

```sh
xcrun swift-format lint --strict --recursive Blot Share BlotUITests Tests   # macOS with Xcode
swift format lint --strict --recursive Blot Share BlotUITests Tests         # Swift 6 toolchain
```

## Open a pull request

1. Open an issue first for anything large or user-visible, so the approach can be agreed before you build it.
2. Keep each pull request focused on one change. Avoid broad refactors alongside a feature or fix.
3. Rebase on `main` before asking for review. Record new verification in one dated file under [`docs/progress/`](docs/progress/README.md), not in the shared `docs/progress.md`.
4. Run `scripts/test.sh` and strict swift-format. On a Mac, build with `xcodebuild` and run the affected native tests.
5. For visual changes, check the screen in the iPhone Simulator with `--tour` at the default size and the largest accessibility size, in light and dark mode. Add screenshots to the pull request.
6. Update [README.md](README.md) and [docs](docs/guide.md) for anything users can see or any setup change. Add one evidence file for this pull request using the format in [`docs/progress/`](docs/progress/README.md).
7. Keep secrets, personal identifiers, private URLs and real conversations out of code, commits, screenshots and logs. Configuration must stay overridable by forks, and a fresh clone must build without the maintainer's accounts.
8. Fill in the [pull request template](.github/pull_request_template.md). CI must pass before review.

Contributions are accepted under the [MIT License](LICENSE).
