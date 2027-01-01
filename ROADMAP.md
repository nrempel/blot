# Blot roadmap

Where Blot is going, in order. Items marked **in progress** or **unverified** are not shipped yet. See [PRODUCT.md](PRODUCT.md) for the experience contract and [ARCHITECTURE.md](ARCHITECTURE.md) for boundaries.

Self-install from GitHub is already supported (`Config/Local.xcconfig`, free-team switch, `scripts/doctor.sh`; see [Install it yourself](README.md#install-it-yourself)), and the [D2 ink and Liquid Glass visual kit](docs/design.md#d2-ink-and-glass-the-visual-system) is merged.

## Now

- **Physical iPhone verification (Milestone 1).** Complete real-device ChatGPT sign-in, model discovery, streamed response, tool round trip, refresh and revocation. See [verify sign-in](docs/verify-sign-in.md) and [device checks](docs/device-checks.md).
- **Interface redesign foundation and core surfaces (D1, D3–D8).** Split the monolithic views and add a single router ([D1](docs/design.md#d1-foundation-split-files-add-a-router-change-nothing-visible)), then land in parallel: [D3 one attention list](docs/design.md#d3-one-list-sidebar-return-and-conversation-frame), [D4 channel page](docs/design.md#d4-channel-page-one-page-for-what-a-channel-is), [D5 evidence card](docs/design.md#d5-evidence-card-one-card-five-words), [D6 composer](docs/design.md#d6-composer-send-means-send), [D7 routines and change-only alerts](docs/design.md#d7-the-chief-routines-receipts-and-change-only-alerts), and [D8 settings and consent](docs/design.md#d8-settings-and-consent).
- **Hosted VM and browser via OpenAI Agents API (in progress, Milestone 3).** Optional user-owned OpenAI API key in device-local Keychain powering [OpenAI-hosted sandbox VMs](https://developers.openai.com/api/docs/guides/agents-api/environments/openai-hosted), [hosted browser via `computer_use`](https://developers.openai.com/api/docs/guides/agents-api/tools/computer-use) (per-origin approval, user-handled sign-in), jobs that continue while the app is closed or phone is off, and reconciliation on open, foreground and iOS background refresh. See [PRODUCT.md](PRODUCT.md#two-accounts-one-app), [ARCHITECTURE.md](ARCHITECTURE.md#agents-api-path-in-progress) and [platform research](docs/research/platform-2027.md#addendum-2027-01-01-agents-api-vaults-and-cloudflare).

## Next

- **Redesign cut and polish (D9).** Remove demoted surfaces, enforce the control budget, update the guide and refresh screenshots. See [D9](docs/design.md#d9-cut-and-polish).
- **Scheduled automations and proactive chiefs (Milestone 4).** Recurring jobs via [Agents API automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations) and opt-in proactive channel routines offered after a first win. See [PRODUCT.md](PRODUCT.md#milestones-and-evidence) and [design plan](docs/design.md#3-the-channel-as-a-proactive-chief).
- **Vault-backed connectors for background jobs.** Follow-up after the first VM/browser PR: store MCP credentials in the user's own OpenAI org via [Agents API vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) (`mcp_oauth` with OpenAI-managed refresh and `environment_variable` egress-proxy placeholders) behind explicit per-connection consent. See [ARCHITECTURE.md](ARCHITECTURE.md#agents-api-path-in-progress) and [connectors plan](docs/connectors-plan.md#background-jobs-via-agents-api-vaults).
- **Read-only email and calendar connectors.**
  - **Phase 0:** Physical-device verification of native EventKit Calendar import.
  - **Phase 1:** Microsoft 365 / Outlook (Calendar + Mail via direct Microsoft Graph REST API v1.0).
  - **Phase 2:** Google Calendar via Google Calendar MCP (`calendarmcp.googleapis.com/mcp/v1self`).
  - **Phase 3 (gated on CASA funding decision):** Gmail via Gmail MCP (`gmailmcp.googleapis.com/mcp/v1self`), with build-time client ID support for self-builders.
  - See [connectors plan](docs/connectors-plan.md#recommended-implementation-order).
- **TestFlight and App Store release.** Publish the final [privacy policy](docs/privacy-policy.md), prepare an App Review account, start internal TestFlight once physical-device sign-in is verified, and ship v1.0. See [release checklist](docs/release.md).

## Later

- **Optional "your own computer" environment via Cloudflare.** Keep the Agents API environment swappable so users can point at a self-hosted [Cloudflare environment provider](https://developers.openai.com/api/docs/guides/agents-api/environments/providers/cloudflare) once [`@cloudflare/computer`](https://blog.cloudflare.com/cloudflare-computer/) moves past early preview and supports an agent-driven browser. See [ARCHITECTURE.md](ARCHITECTURE.md#agents-api-path-in-progress) and [platform research](docs/research/platform-2027.md#addendum-2027-01-01-agents-api-vaults-and-cloudflare).
- **Opt-in private iCloud sync.** Sync non-secret SwiftData state across a user's own devices while keeping ChatGPT tokens and API keys strictly device-local. See [ARCHITECTURE.md](ARCHITECTURE.md#continuity-and-privacy).
- **On-device Apple platform capabilities.** On-device voice-to-draft dictation via `SpeechAnalyzer`, local channel titling and reply-target routing via `SystemLanguageModel` (strictly on-device, never Apple cloud inference), `BGContinuedProcessingTask` for foreground-started turns, and Control Center / Action Button widgets. See [platform research](docs/research/platform-2027.md#3-top-10-concrete-opportunities-for-blot-ranked).
- **Scoped write flows.** Exact destination, diff and payload preview with single-use approval rechecked at execution, only after read-only investigations and delegation are verified. See [PRODUCT.md](PRODUCT.md#review-and-act-on-a-result).
