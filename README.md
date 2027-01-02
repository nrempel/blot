<div align="center">
  <img src="Design/Blot.svg" width="80" alt="">
  <h1>Blot</h1>
  <p><strong>Give it a task. Keep talking.</strong></p>
  <p>A free, open-source personal assistant for iPhone.</p>
  <p>
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-black" alt="MIT license"></a>
    <img src="https://img.shields.io/badge/iOS-26%2B-black" alt="iOS 26 or newer">
    <img src="https://img.shields.io/badge/built_with-SwiftUI-black" alt="Built with SwiftUI">
  </p>
</div>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/screenshots/ink-dark.jpg">
  <img src="docs/screenshots/ink.jpg" alt="Blot on iPhone: a Lisbon trip conversation, a museum answer with sources, and a Family calendar question in Needs you.">
</picture>

## What it does for you

- **Give each responsibility a place.** Trip plans, the family calendar, email follow-ups, renewals and errands can each have their own channel, role and history.
- **Hand off a task and keep talking.** Ask about something else, send one worker a correction, or stop the work without losing your draft.
- **Hear about what matters.** Choose alerts for each channel and set quiet hours. If Blot can’t check for changes, it asks before setting a recurring reminder instead. Pending decisions land in **Needs you**.
- **See where an answer came from.** Each [public page](docs/guide.md#read-a-public-web-page) Blot reads gets one link with the site’s name. See what Blot found, what it missed, and what it couldn’t check.
- **Stay in charge of consequential actions.** Blot brings decisions back to you and asks for approval before acting on your behalf.
- **Keep your workspace on your iPhone.** History and drafts stay on-device by default. Requests go directly to the providers you use. There’s no Blot server.

## Your models and accounts

Start with **Sign in with ChatGPT** and chat on your eligible plan, no key needed. Today, an optional OpenAI API key gives Blot a hosted computer and browser or lets you [keep read-only work going after you close the app](docs/guide.md#send-and-steer). OpenAI bills your API account; approve hosted access separately.

The [multi-model design](docs/research/multi-model-2027-01-02.md) adds one payer-labelled model picker and **Settings → Accounts**, with optional OpenAI, Claude and Grok keys for chat and supported hosted agents. A key is used for chat only when you pick its model. Every answer and hosted card names the provider and payer, with no silent switch. Keys stay per provider in your iPhone's Keychain, never synced, logged, exported or sent to a model. An opt-in Blot subscription is a [future idea](ROADMAP.md), not part of this rollout.

[Scheduling computer tasks](docs/guide.md#repeat-a-computer-task-on-a-schedule) is unavailable because OpenAI doesn’t support a spending limit for each scheduled run. You can review and run a finished task once more instead.

<table>
  <tr>
    <td width="33%"><a href="docs/screenshots/brief.jpg"><img src="docs/screenshots/brief.jpg" alt="Home channel role and renewal receipt beside the Needs you list."></a><br>Keep track of what’s due</td>
    <td width="33%"><a href="docs/screenshots/thread.jpg"><img src="docs/screenshots/thread.jpg" alt="Dark-mode Lisbon trip conversation with a running worker and an expanded answer with sources."></a><br>Keep talking while work runs</td>
    <td width="33%"><a href="docs/screenshots/review.jpg"><img src="docs/screenshots/review.jpg" alt="Fictional Family calendar approval and demo receipt."></a><br>Review before adding</td>
  </tr>
</table>

Fictional tour · iPhone 17 Simulator · [light gallery](docs/screenshots/light.jpg) · [dark gallery](docs/screenshots/dark.jpg)

## Free and open source

Blot is MIT-licensed, with no Blot account or server and no bundled keys. For everyday chat, sign in with your own ChatGPT account and authorize an eligible plan. There’s no silent switch to paid API usage.

## Get started

1. [Get the code and check what you need](docs/install.md#install-it-yourself): a Mac with Xcode 26+ and an iPhone with iOS 26+.
2. [Configure local signing and build Blot](docs/install.md#install-it-yourself), or [try the fictional tour](docs/install.md#run-locally) in Simulator first.
3. Open Blot, use [your own ChatGPT account](docs/install.md#check-sign-in-in-simulator) to authorize your plan, and give your first channel a job.

## Learn more

[User guide](docs/guide.md) · [Install](docs/install.md) · [Roadmap](ROADMAP.md) · [Privacy](docs/privacy.md) · [Security](docs/security.md) · [Architecture](ARCHITECTURE.md) · [Providers](docs/providers.md) · [Connectors](docs/connectors-plan.md) · [Verification log](docs/progress.md) · [Contributing](CONTRIBUTING.md)

**Status:** Pre-release. Verified flows are logged for Simulator; physical-iPhone verification is in progress. See the [verification log](docs/progress.md).

## Contribute

See the [contributing guide](CONTRIBUTING.md) to build, test, report a bug, or suggest an improvement.

## License

[MIT](LICENSE).
