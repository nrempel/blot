<p align="center">
  <img src="Design/Blot.svg" width="80" height="80" alt="">
</p>

<h1 align="center">Blot</h1>

<p align="center">
  <strong>A personal AI assistant for iPhone, organized by channel.</strong><br>
  Give each channel a role. Delegate a task. Keep talking.
</p>

<p align="center">
  <a href="#run-locally">Try the demo</a> ·
  <a href="docs/guide.md">User guide</a> ·
  <a href="#development-status">Project status</a> ·
  <a href="#contribute">Contribute</a>
</p>

![Blot on iPhone. Start a conversation, narrow a checkout investigation to iOS, and find a blocked task and an upcoming decision in Needs you.](docs/screenshots/ink.jpg)

<p align="center">
  <em>Native SwiftUI · iOS 26+ · Open source under the <a href="LICENSE">MIT License</a></em>
</p>

## Give a channel a job in your own words

> Keep me ahead of renewals and flag avoidable costs. We need three months of expenses in reserve.

Put the responsibility and the decision in the channel brief. Choose which entries Blot should use in replies. When the lease renewal comes up, tap **Prepare** to start a draft, or **Plan together** to weigh it against other commitments.

<p align="center">
  <a href="docs/screenshots/brief.jpg"><img src="docs/screenshots/brief.jpg" width="520" alt="A channel brief with a lease decision, a private note and a reserve rule. Another channel opens on a review due in one hour."></a>
</p>

## Keep talking while work is underway

- **Get a second opinion.** Add an independent review to run two requests side by side. Reply to one worker without losing your draft for the channel.
- **[Keep a specialist](docs/guide.md#keep-a-specialist).** When a follow-up gets the approach just right, save the instructions you want to use again. Give the next task a fresh thread.
- **Bring the evidence.** Review public GitHub changes without signing in. Ask for a private alert when a new commit title matches a phrase. Choose pages from a PDF, attach a text file, or compare selected excerpts from earlier answers. You choose what goes into the next message.
- **Pick up loose ends.** Open **Needs you** for decisions and upcoming follow-ups. Turn a passage from a finished answer into a follow-up. For a repeating responsibility, completing it adds the next date. [Set aside a draft](docs/guide.md#keep-several-drafts-in-a-channel) when something else needs attention.

<details>
<summary><strong>See more screenshots</strong> · Channels, worker threads, evidence and results</summary>

### From a draft to a channel

![The channel list, a new channel created from a draft, and two earlier answers selected for comparison.](docs/screenshots/channels.jpg)

### A reply to one worker

<p align="center">
  <a href="docs/screenshots/thread.jpg"><img src="docs/screenshots/thread.jpg" width="520" alt="A dark mode checkout review before and after starting a reply to that worker."></a>
</p>

### From a GitHub link to selected commits

![Blot recognizes a public GitHub link in a draft. The user previews a date range and selects two of three commits.](docs/screenshots/review.jpg)

### A decision and a draft to review

<p align="center">
  <a href="docs/screenshots/results.jpg"><img src="docs/screenshots/results.jpg" width="520" alt="Needs you lists a lease renewal. A saved answer drafts a question about the monthly rate and notice period."></a>
</p>

</details>

*All screenshots use fictional data from the [iPhone simulator tour](https://github.com/nrempel/blot/tree/acac4548eb8aae9dbf2a8cd3a34d71b9a58d9411). The current build includes changes since that capture.*

## Development status

**Blot is in early development.** You can try the interface without an account. The ChatGPT integration uses OpenAI’s open-source preview. Sign-in on a physical iPhone and live inference still need end-to-end verification.

| | How it works |
| --- | --- |
| **Your plan** | Sending requires permission to use your eligible ChatGPT plan. Blot pauses at usage limits. There’s no developer API key or paid fallback. |
| **Your data** | History and drafts stay on your iPhone. Credentials live in Keychain. Requests go directly to OpenAI with the context you enable. Sharing across channels is off by default. |
| **Your time** | AI work runs in the foreground. Opt into daily or weekly [public GitHub checks](docs/guide.md#check-for-changes-when-you-return) on return or when iOS allows background refresh. Reminders open a request and wait for you. |

<details>
<summary><strong>What can I try today?</strong></summary>

| Access | What you can try |
| --- | --- |
| **No account** | Draft across channels, [reuse a private brief](docs/guide.md#reuse-a-brief), preview public commits and pull requests, watch an OpenAI Docs excerpt for changes when you return, or select pages from a PDF. |
| **iPhone permissions** | Preview selected Calendar events, review an event in Apple’s editor or set local reminders. The Share extension needs an App Group. |
| **Eligible ChatGPT plan** | The app implements streaming answers, parallel reviews, steering, source attachments and local calculations. Live authorization and model behavior still need an eligible account walkthrough. |
| **Developer experiments** | [Review two public pages](Host/README.md#review-two-pages-in-separate-channels) in separate channels, [choose a screen](Host/README.md#choose-a-screen) or [schedule one public read](Host/README.md#schedule-one-public-read) on your computer with a Debug build. [Cited web search](docs/device-checks.md#optional-cited-search-check) is gated to a private simulator check. |

Blot doesn’t provision a hosted computer, run scheduled investigations while closed or control a signed-in browser. See the [product direction](PRODUCT.md) for the longer-term experience.

</details>

[Privacy and recovery](docs/privacy.md) · [Provider support](docs/providers.md) · [Verification log](docs/progress.md) · [Device checks](docs/device-checks.md) · [Verify sign-in](docs/verify-sign-in.md)

## Run locally

Use a Mac with **Xcode 26 or newer**. Blot has no third-party package dependencies.

```sh
git clone https://github.com/nrempel/blot.git
cd blot
open Blot.xcodeproj
```

1. Select the **Blot** scheme and an iPhone simulator.
2. For the fictional demo, open **Product → Scheme → Edit Scheme → Run → Arguments** and add `--tour` under **Arguments Passed On Launch**.
3. Press **⌘R**. The demo runs in memory and skips ChatGPT and GitHub. Disable `--tour` to return to your own workspace.

**Try real ChatGPT sign-in without a phone.** On a private Mac with an iOS 26+ iPhone simulator installed, run `python3 scripts/sign-in.py --verify-connection` from the repository. Sign in yourself in the dedicated simulator. The check ends when Blot loads models after a fresh plan grant. No message is needed. Use `--verify-session` instead for streaming and recovery checks. See the [interactive sign-in check](docs/device-checks.md#sign-in-without-a-phone) for consent, cleanup and limitations. To check each Milestone 1 step with your own account, in the Simulator and then on a physical iPhone, follow [Verify ChatGPT sign-in](docs/verify-sign-in.md).

For a physical iPhone, set the project’s **BLOT_BUNDLE_ID** to your own reverse DNS identifier. Select the same development team for **Blot** and **BlotShare**. The extension adds `.share` to that identifier. Register [an App Group](https://developer.apple.com/documentation/xcode/configuring-app-groups) named `group.<your bundle identifier>` for both targets and refresh their provisioning profiles. For local development without App Groups, clear **Code Signing Entitlements** on both targets. Sharing then stays unavailable. See [the share check](docs/device-checks.md#share-from-another-app).

## Contribute

Start with the [contributor instructions](AGENTS.md), [product walkthrough](PRODUCT.md), [architecture](ARCHITECTURE.md) and [design notes](Design/README.md).

Run `scripts/test.sh` with Swift 6, Python 3.10+ and the system `/usr/bin/openssl` on Linux or macOS. Tests use a disposable local signing key to exercise ID-token validation. The iPhone app uses Apple’s Security framework. The default suite runs offline. It needs local socket access for disposable HTTP redirects on `127.0.0.1`. The sign-in tests use fictional authorization codes and never contact OpenAI. Use `--live-identity` to compare Blot’s configuration with OpenAI’s public sign-in and signing-key metadata. It reads two public endpoints without credentials. The signing-key read can retry once. This check cannot confirm account access.

Use `--live` for anonymous public GitHub reads and add `--live-association` to verify a known merged pull request. Use `--live-channel` for a public read across a channel switch and local relaunch, followed by a local review of real commits and a weekly check for later changes from another channel with a controlled wake time. Use `--live-page` to recover a second page of commits after reopening local history without fetching the first page again. Use `--live-resume` to interrupt a public check after one pull request lookup and finish the others after reloading. Use `--live-question` to test a dated question against this public repository, including local review after relaunch. Use `--live-docs` to search OpenAI’s public documentation MCP server, read a page and recheck its first excerpt at a controlled return time without an account. Use `--live-connector` to run one anonymous search through the [general read-only MCP client](docs/providers.md#connector-client-and-directory), which the app does not use yet.

Run affected native tests in Xcode. For visual changes, see the [simulator review guide](docs/tours.md). Include reproduction steps, checks and remaining gaps in pull requests. Report security issues privately through GitHub when available. Keep credentials and real conversations out of issues, screenshots and logs.
