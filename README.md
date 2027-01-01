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

- **Get a second opinion.** Add an independent review to run two requests side by side. The composer shows which worker will get your reply. Clear that target to return to your Blot draft without losing the reply.
- **[Keep a specialist](docs/guide.md#keep-a-specialist).** When a follow-up gets the approach just right, save the instructions you want to use again. Give the next task a fresh thread.
- **Bring the evidence.** Review public GitHub changes without signing in. Ask for a private alert when a new commit title matches a phrase. Choose pages from a PDF, attach a text file, or compare selected excerpts from earlier answers. You choose what goes into the next message.
- **Pick up loose ends.** Open **Needs you** for decisions and upcoming follow-ups. Turn a passage from a finished answer into a follow-up. For a repeating responsibility, completing it adds the next date. [Set aside a draft](docs/guide.md#keep-several-drafts-in-a-channel) when something else needs attention.
- **[Jump in from iPhone Search or Shortcuts](docs/guide.md#open-blot-from-shortcuts-or-search).** Open a channel, prepare a draft to review and send yourself, or go straight to **Needs you**.
- **Make a good answer stick.** After a correction like “Put the screenshots first”, choose [Keep this format in](docs/guide.md#send-and-steer) the channel or **Just this time**. A saved format only changes how answers read, shows its scope and can be undone. After a finished answer, “Do this every Friday” proposes a [reminder routine](docs/guide.md#return-to-a-decision) that lists its source, destination, next run and what still needs your tap. Blot can’t run AI work while you’re away. [Saved checks](docs/guide.md#check-for-changes-when-you-return) tell “Checked, no changes” apart from “Couldn’t check”.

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

Blot doesn’t provision a hosted computer, run scheduled investigations while closed or control a signed-in browser. See the [product direction](PRODUCT.md) for the longer-term experience and the [delegation decision document](docs/delegation.md) for the options under consideration.

</details>

[Privacy policy (draft)](docs/privacy-policy.md) · [Privacy and recovery](docs/privacy.md) · [Security](docs/security.md) · [Provider support](docs/providers.md) · [Verification log](docs/progress.md) · [Device checks](docs/device-checks.md) · [Release checklist](docs/release.md) · [Verify sign-in](docs/verify-sign-in.md)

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

Read the [contributing guide](CONTRIBUTING.md) for setup, the `--tour` demo, `scripts/test.sh`, swift-format and what a pull request needs. It summarizes the [contributor instructions](AGENTS.md), [product walkthrough](PRODUCT.md), [architecture](ARCHITECTURE.md) and [design notes](Design/README.md).

Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md). Report vulnerabilities privately as described in the [security policy](SECURITY.md). Use the [issue templates](https://github.com/nrempel/blot/issues/new/choose) for bugs and feature ideas. Keep credentials and real conversations out of issues, screenshots and logs.
