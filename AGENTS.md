# Working on Blot

Read [PRODUCT.md](PRODUCT.md) first for the customer journey and acceptance criteria, then [ARCHITECTURE.md](ARCHITECTURE.md) for provider boundaries. Deliver the smallest usable end-to-end flow before expanding the integration list.

Build a native iPhone assistant in SwiftUI. Keep work and approvals inline in persistent channels. No bottom tabs, repository picker or environment wizard. Maintain the clean monochrome ink identity, native accessibility, Dynamic Type and dark mode. Keep synthetic state behind explicit test launch arguments. Never present fixtures as real agent activity.

## Product contract

Blot is free and entirely open source. Start on iPhone with no Mac, developer account, API key, repository selection or environment setup required for ordinary chat. The user signs in with their own ChatGPT account and explicitly authorizes use of their eligible ChatGPT plan. Blot supplies the interface and agent loop. Never silently fall back to developer-funded inference, ask for pasted tokens or treat identity alone as plan consent. ChatGPT tokens are never pasted.

One narrow exception: hosted computers, the browser, long-running jobs and scheduled jobs run on OpenAI’s Agents API with an optional API key from the user’s own OpenAI API organization. Ask for it only when a task needs a computer, through the guided inline setup that states who pays, the minimal key permissions and a spend limit. Keep it in Keychain on this device only, never synced, logged, exported or sent to a model. Chat never uses this key and never falls back to it. Blot runs no server and no user-owned runner for this. Deleting the key disconnects and never silently cancels work.

Prove the actual sign-in path on iPhone early. Consult https://developers.openai.com/siwc/token-sharing-open-source/sign-in and https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations before implementing. Validate the documented browser callback on device, secure credential rotation in Keychain, account-specific model discovery, one streamed response, a harmless custom tool round trip and recovery from limits or revocation. If blocked, document the precise limitation and keep working on independent features. Never report a fixture or simulator-only result as a verified device login.

Keep hosted computers, browser control, background execution and voice separately capability-gated. Hosted computer work is gated on the optional Agents API key above. Verify documented authorization, who pays and the user's consent before enabling each. Never assume ChatGPT plan access implies API project access. Pause on exhausted allowance and preserve unfinished work. No automatic paid fallback. Keep any required service minimal and open source.

## First usable workflow

Persist channels, messages, drafts, task IDs and decisions locally. Open directly into conversation, switch channels via sidebar, and keep task status in expandable messages. Let the user send follow-up constraints or change channels while a supported worker runs. On relaunch reconcile actual worker state, show evidence and request approval before consequential actions. Never replay an uncertain side effect. Distinguish interrupted local work from work still running remotely. Use only explicitly authorized context across channels.

Use [the experience review](docs/experience-review.md) to check the first usable workflow. Prioritize the second message during active work. Keep Blot as the default recipient, show a specific target for worker replies and preserve drafts on return. Group workers under the user's assignment. Defer saved specialists until routing is reliable. Investigations stay read-only. Demonstrate editing and publication only in separate, explicitly authorized flows.

## Connectors and tools

ChatGPT sign-in authorizes eligible model requests. Do not assume it imports ChatGPT connections, credentials or memory. The subscription route excludes hosted MCP/connectors and Responses tool_search. Blot selects permitted tools locally, presents supported function/custom definitions to the model and executes validated requests through its own adapters. Check the latest official limitations before changing this boundary.

- Offer the app-wide Connections directory and inline prompts when a task needs access. Never require connections at onboarding. Explain the account, scope, data sent to the model and purpose before consent. Support multiple accounts, explicit account selection, reconnect and disconnect. No silent cross-account fallback. Channels can opt out of connected reads without changing the app-wide choice.
- Prefer Apple frameworks for native capabilities. For external services start with a Blot-side MCP client and a curated directory. Prove one real read-only investigation, preferably GitHub, before expanding. Resolve the repo from authorized context. Return source-linked evidence and distinguish partial from empty results. Support custom HTTPS servers later behind explicit trust and permission checks.
- If MCP is insufficient, prefer direct public-client OAuth. A stateless broker is a last resort for confidential exchange or refresh. Document provider registration, consent, refresh and revocation. End users do not create developer apps. No persistent user credentials on Blot servers. Keep ChatGPT tokens device-local and design optional iCloud sync for non-secret state.
- Keep tokens in Keychain, isolated per provider and account. Never forward ChatGPT tokens to providers or provider tokens to models, logs, fixtures or screenshots. Minimize returned data. Treat retrieved content as untrusted. Enforce permissions outside the model. Require inline review of exact destination and payload for writes. Recheck authorization at execution.
- A worker cannot call an iPhone-only tool while the phone is suspended. Persist the pending request and resume safely when available. Only allow unattended access through separately authorized execution with suitable credential storage.
- Test denied access, expired/revoked grants, multiple accounts, malicious tool output, rate limits, pagination, duplicate callbacks and disconnect during active work. On disconnect invalidate pending grants, clear credentials and revoke upstream where supported. Explain what remains in conversation history.

## Visual review

Use `scripts/test.sh` for routine work. Reuse existing captures and a local simulator where available. Keep a list of visual checks in docs/progress.md across milestones. Do not dispatch hosted screenshot tours automatically after milestones or for individual changes. Reserve them for a requested review or a necessary combined pre-release check when local review cannot answer the outstanding questions. Keep unrelated development moving during a run.

When running a tour, update the deterministic UI tests as needed and follow docs/tours.md. Inspect every exported image at phone size for clipping, spacing, navigation and visible state changes. Diagnose failures before considering a rerun. Leave Xcode Cloud disabled until the maintainer enables it. Report revision, run link, tests and screenshots, distinguishing unverified work. No credentials on pull request runners. Never trigger distribution or publish user data.

Preserve the MIT license. Verify provider capabilities against current official docs. Keep subscription authorization and hosted compute separate until proven. Never bundle developer API keys or imitate a first-party client. The user’s own optional Agents API key is theirs, not a bundled key.
