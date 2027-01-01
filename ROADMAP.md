# Blot roadmap

Where Blot is going, in order. Items marked **in progress** or **unverified** are not shipped yet. See [PRODUCT.md](PRODUCT.md) for the experience contract and [ARCHITECTURE.md](ARCHITECTURE.md) for boundaries.

Blot is free and open source first; primary distribution is self-install from GitHub (`Config/Local.xcconfig`, free-team switch, `scripts/doctor.sh`; see [Install it yourself](README.md#install-it-yourself)). The [D2 ink and Liquid Glass visual kit](docs/design.md#d2-ink-and-glass-the-visual-system) is merged.

## Now (in progress)

- **Physical iPhone verification (Milestone 1).** Complete real-device ChatGPT sign-in, model discovery, streamed response, tool round trip, refresh and revocation. See [verify sign-in](docs/verify-sign-in.md) and [device checks](docs/device-checks.md).
- **Interface redesign foundation and core surfaces (D1, D3–D8, in progress).** Split monolithic views and add a single router ([D1](docs/design.md#d1-foundation-split-files-add-a-router-change-nothing-visible)), then land [D3](docs/design.md#d3-one-list-sidebar-return-and-conversation-frame)–[D8](docs/design.md#d8-settings-and-consent) in parallel.
- **Hosted VM and browser via OpenAI Agents API (in progress, Milestone 3).** Optional user-owned OpenAI API key in device-local Keychain powering [OpenAI-hosted sandbox VMs](https://developers.openai.com/api/docs/guides/agents-api/environments/openai-hosted), [hosted browser via `computer_use`](https://developers.openai.com/api/docs/guides/agents-api/tools/computer-use) (per-origin approval, user-handled sign-in), background jobs and reconciliation on open/foreground/background refresh. See [PRODUCT.md](PRODUCT.md#two-accounts-one-app) and [ARCHITECTURE.md](ARCHITECTURE.md#agents-api-path-in-progress).
- **MCP OAuth login (in progress, PR #46).** Public-client OAuth with PKCE for Blot-side MCP servers. See [ARCHITECTURE.md](ARCHITECTURE.md#connect-and-invoke).
- **Approved write flows with exact preview (in progress, PR #40).** Inline destination, diff and payload preview with single-use approval rechecked at execution. See [PRODUCT.md](PRODUCT.md#review-and-act-on-a-result).
- **Outlook / Microsoft 365 read-only connector (in progress, Phase 1).** Direct Microsoft Graph REST API v1.0 for Calendar and Mail. See [connectors plan](docs/connectors-plan.md#provider-1-microsoft-365--outlook-mail-and-calendar).
- **Calendar & Reminders read-only agent tools (in progress, Phase 0).** Native EventKit read-only tools exposed to the on-phone agent loop. See [connectors plan](docs/connectors-plan.md#apple--icloud-calendar-already-solved).
- **Opt-in private iCloud sync (in progress).** Non-secret SwiftData sync across a user's own devices while keeping credentials device-local. See [ARCHITECTURE.md](ARCHITECTURE.md#continuity-and-privacy).
- **On-device dictation and read-aloud (in progress).** Voice-to-draft dictation via `SpeechAnalyzer` and answer playback. See [platform research](docs/research/platform-2027.md#25-speechanalyzer-on-device-transcription-ios-26).
- **Live two-way voice conversation (in progress).** Full transcript saved in the channel with barge-in; consequential approvals still require a tap. See [Duet research](docs/research/duet.md) and [voice research](docs/research/voice-proactive.md).
- **Live camera ask (in progress).** Ask about what the iPhone camera sees directly from the composer. See [Grok research](docs/research/grok.md).
- **Widget, Live Activity and local notifications (in progress).** Honest 5-word status and **Needs you** entry points with lock-screen privacy redaction. See [platform research](docs/research/platform-2027.md#24-live-activities-updates-activitykit-ios-26--27).
- **Automatic model and reasoning choice (in progress, PR #37).** Pick the right eligible model and reasoning effort per turn without settings sprawl. See [platform research](docs/research/platform-2027.md#3-top-10-concrete-opportunities-for-blot-ranked).
- **Local fake-responses test server (in progress, PR #47).** Deterministic local server for offline end-to-end streaming and tool tests. See [device checks](docs/device-checks.md).

## Next

- **Self-install polish.** Primary release path: tighten `Config/Local.xcconfig`, `scripts/doctor.sh`, free-team guidance and physical-device setup. See [Install it yourself](README.md#install-it-yourself).
- **Redesign cut and polish (D9).** Remove demoted surfaces, enforce the control budget, update the guide and refresh screenshots. See [D9](docs/design.md#d9-cut-and-polish).
- **Scheduled automations and proactive chiefs (Milestone 4).** Recurring jobs via [Agents API automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations) and opt-in proactive channel routines offered after a first win. See [PRODUCT.md](PRODUCT.md#milestones-and-evidence) and [design plan](docs/design.md#3-the-channel-as-a-proactive-chief).
- **Run now and per-run logs for scheduled jobs.** Trigger any routine on demand and inspect dated per-run receipts and failure causes. See [Duet research](docs/research/duet.md) and [Grok research](docs/research/grok.md).
- **Living documents.** Briefs, docs and dashboards that a channel keeps updated, living inside the channel page rather than a new tab. See [Duet research](docs/research/duet.md) and [design plan](docs/design.md#the-channel-page).
- **Vault-backed connectors for background jobs.** Follow-up after the first VM/browser PR: store MCP credentials in the user's own OpenAI org via [Agents API vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) behind explicit per-connection consent. See [ARCHITECTURE.md](ARCHITECTURE.md#agents-api-path-in-progress) and [connectors plan](docs/connectors-plan.md#background-jobs-via-agents-api-vaults).
- **Curated MCP directory and remaining read-only connectors.** Reviewed directory of read-only MCP servers plus Google Calendar MCP (Phase 2) and build-time Gmail MCP support (Phase 3, gated on CASA for official builds). See [ARCHITECTURE.md](ARCHITECTURE.md#connect-and-invoke) and [connectors plan](docs/connectors-plan.md#recommended-implementation-order).

## Later

- **TestFlight and App Store release (optional, undecided).** An App Store distribution is optional and undecided; one option under consideration is a paid "easy mode" convenience build of the same MIT code (which could fund Google CASA for Gmail and Microsoft Publisher Verification). See [release checklist](docs/release.md) and [privacy policy (draft)](docs/privacy-policy.md).
- **Optional "your own computer" environment via Cloudflare.** Keep the Agents API environment swappable so users can point at a self-hosted [Cloudflare environment provider](https://developers.openai.com/api/docs/guides/agents-api/environments/providers/cloudflare) once [`@cloudflare/computer`](https://blog.cloudflare.com/cloudflare-computer/) moves past early preview and supports an agent-driven browser. See [ARCHITECTURE.md](ARCHITECTURE.md#agents-api-path-in-progress) and [platform research](docs/research/platform-2027.md#addendum-2027-01-01-agents-api-vaults-and-cloudflare).
- **Event triggers.** Reactive routines such as "when an email arrives" (needs polling or webhooks, with no Blot server today). See [Grok research](docs/research/grok.md) and [Duet research](docs/research/duet.md).
- **Skills and reusable routines.** Reusable procedures including teach-by-demonstration. See [Duet research](docs/research/duet.md) and [PRODUCT.md](PRODUCT.md#from-a-good-answer-to-an-ongoing-responsibility).
- **CarPlay voice.** Hands-free voice access in the car while keeping consequential approvals out of driving flows. See [voice research](docs/research/voice-proactive.md).
- **Coding-agent handoff (unverified).** Hand off repository tasks to a coding agent with explicit review before publication. See [Duet research](docs/research/duet.md).
- **On-device `SystemLanguageModel` and `BGContinuedProcessingTask`.** Private local channel titling/routing (never Apple cloud inference), foreground-started turn continuation, and Control Center / Action Button controls. See [platform research](docs/research/platform-2027.md#3-top-10-concrete-opportunities-for-blot-ranked).

## Known limits

- **Completion alerts may be late.** Instant push alerts would require a webhook receiver and Blot server; Blot reconciles remote job state on app open, foreground and iOS background refresh.
- **Hosted work requires an optional OpenAI API key.** Remote sandbox VMs, `computer_use` browser tasks, scheduled automations and vault-backed connectors bill the user's own OpenAI API org (ChatGPT Pro and Business include [monthly API credits](https://developers.openai.com/api/docs/guides/chatgpt-api-credits); Plus does not).
- **Gmail in official builds is gated on Google CASA.** Official App Store builds cannot enable Gmail without funding an annual CASA assessment; self-builders can use Google's Personal or Testing mode with their own client ID. See [connectors plan](docs/connectors-plan.md#google-verification-and-casa-security-assessment-requirements-and-cost).
