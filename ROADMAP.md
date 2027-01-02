# Blot roadmap

Blot is a free, open-source personal assistant for iPhone. [Install from source](docs/install.md) or check the [verification log](docs/progress.md) for what has actually been tested.

## Merged on main

- **D1–D8 redesign:** [channels, evidence, composer, routines and consent](docs/design.md); channel alerts and quiet hours, the **Needs you** widget and Live Activity, and Safari sign-in reuse.
- **Hosted computer and browser:** live on iPhone Simulator with a user-owned OpenAI API key. [Vault-backed background connectors](docs/providers.md#connected-servers-in-hosted-jobs) are merged but unverified live.
- **Connectors:** [Google Calendar](docs/install.md#optional-google-calendar) and [Gmail](docs/install.md#optional-gmail-your-own-google-client-only) are read-only for self-builders; neither is verified on a physical iPhone. Reviewed GitHub writes are gated and stub-tested only.
- **iOS 26 continued processing ([#112](https://github.com/nrempel/blot/pull/112)):** merged with fixture coverage. The actual iOS scheduler and its recovery behavior still need physical-device verification.
- **Keep going on your key ([#113](https://github.com/nrempel/blot/pull/113)):** opt-in handoff to OpenAI for read-only work after closing Blot, with a separate off-by-default setting for iOS background expiration. The live API path was exercised; physical-device verification remains open.
- **Computer-task alerts ([#105](https://github.com/nrempel/blot/pull/105)):** follow each channel’s alert setting and quiet hours. Covered by portable tests; notification delivery and taps still need Simulator and device verification.
- **Scheduled jobs ([#74](https://github.com/nrempel/blot/pull/74)):** [repeat a finished computer task](docs/guide.md#repeat-a-computer-task-on-a-schedule) daily, on weekdays or weekly through OpenAI’s Agents API automations on your own API key, as one of the channel’s routines. Covered by portable tests and a local test server. Create, Run now, pause, resume and delete were probed once with `curl`; runs started by the clock, failed runs, the per-run spend limit, the app in Simulator or on a device, and notifications are unverified.
- **Reviewed server list ([#72](https://github.com/nrempel/blot/pull/72)):** a short bundled list of read-only remote servers (Linear and Sentry) under **Settings → Connections → Your servers**, with custom addresses behind **Advanced** and a per-channel choice of who may read. Covered by portable tests; no real sign-in to either server is verified, and conversations don’t call these servers’ tools yet.

## Still open

- [D9 cut and polish](docs/design.md#d9-cut-and-polish), [physical-iPhone verification](docs/device-checks.md), and [TestFlight](docs/release.md).

**Parked:** Grok and Gemini.
