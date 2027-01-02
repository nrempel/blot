# Blot roadmap

Blot is a free, open-source personal assistant for iPhone. [Install from source](docs/install.md) or check the [verification log](docs/progress.md) for what has actually been tested.

## Merged on main

- **Conversation and channels.** The [D1–D8 redesign](docs/design.md) includes channel alerts, quiet hours, the **Needs you** widget and Live Activity. You can [send a follow-up while Blot writes](docs/guide.md#send-and-steer) and keep frequently used prompts in [Saved requests](docs/guide.md#saved-requests). Safari sign-in reuse is available.
- **Hosted computer and browser:** live on iPhone Simulator with a user-owned OpenAI API key. [Vault-backed background connectors](docs/providers.md#connected-servers-in-hosted-jobs) are merged but unverified live. [Run once…](docs/guide.md#repeat-a-computer-task-on-a-schedule) lets you review and repeat a finished task.
- **Connectors:** [Google Calendar](docs/install.md#optional-google-calendar) and [Gmail](docs/install.md#optional-gmail-your-own-google-client-only) are read-only for self-builders; neither is verified on a physical iPhone. Reviewed GitHub writes are gated and stub-tested only.
- **iOS 26 continued processing ([#112](https://github.com/nrempel/blot/pull/112)):** merged with fixture coverage. The actual iOS scheduler and its recovery behavior still need physical-device verification.
- **Keep going on your key ([#113](https://github.com/nrempel/blot/pull/113)):** opt-in handoff to OpenAI for read-only work after closing Blot, with a separate off-by-default setting for iOS background expiration. The live API path was exercised; physical-device verification remains open.
- **Computer-task alerts ([#105](https://github.com/nrempel/blot/pull/105)):** follow each channel’s alert setting and quiet hours. Covered by portable tests; notification delivery and taps still need Simulator and device verification.
- **Reviewed server list ([#72](https://github.com/nrempel/blot/pull/72)):** a short bundled list of read-only remote servers (Linear and Sentry) under **Settings → Connections**, with custom addresses behind **Advanced** and a per-channel choice of who may read. Covered by portable tests; no real sign-in to either server is verified, and conversations don’t call these servers’ tools yet.

## Still open

- **Multi-model accounts:** [Design and provider matrix](docs/research/multi-model-2027-01-02.md), then a behavior-preserving Swift provider layer, then Claude Messages/Managed Agents and Grok chat/Cloud Agents. ChatGPT plan chat stays the no-key default. One model picker and **Settings → Accounts** make user-owned OpenAI, Claude and Grok keys optional; chat uses a key only on explicit model selection. Each answer and hosted card shows provider and payer. No silent fallback or Blot server; keys stay per provider/account in device-only Keychain, never synced, logged, exported or sent to a model.

- **Scheduled computer jobs ([#74](https://github.com/nrempel/blot/pull/74)):** new schedules are blocked until OpenAI supports a per-run spending limit. Verify capped creation, runs, receipts and alerts before enabling setup. The local test server simulates future support; [one-time repeats and existing job controls](docs/guide.md#repeat-a-computer-task-on-a-schedule) remain available.
- [D9 cut and polish](docs/design.md#d9-cut-and-polish), [physical-iPhone verification](docs/device-checks.md), and [TestFlight](docs/release.md).

## Later

- **Blot subscription:** Evaluate an opt-in, open-source offering with an open-weight/open-code model and hosted computers such as Cloudflare. It would plug into the same provider protocol with account type **Blot subscription**, its own payer label and capability flags. Not a fallback; no server or subscription is built in this rollout.
- **Parked:** Gemini.
