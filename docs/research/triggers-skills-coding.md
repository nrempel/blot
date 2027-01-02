# Research & Architecture: Event Triggers, Skills/Routines, and Coding-Agent Handoff

*Status: **research & decision document (docs-only; nothing here is implemented or enabled).***  
*Checked date: **2027-01-01** · Sources: official provider documentation (OpenAI, Apple, Microsoft, Google, GitHub, Anthropic, SpaceXSI/xAI, Agent Skills specification) and existing Blot architecture docs ([ARCHITECTURE.md](../../ARCHITECTURE.md), [docs/connectors-plan.md](../connectors-plan.md), [docs/research/grok.md](grok.md), [docs/research/duet.md](duet.md), [docs/research/platform-2027.md](platform-2027.md)).*

*Follow-up: [event-triggers.md](event-triggers.md) narrows section 1 to a recommended first set and records the one implemented piece, the Run a Blot Routine App Intent.*

## Evidence Labels Used in This Document

- **Verified:** Directly observed in official primary-source documentation checked on **2027-01-01** (linked inline).
- **Inference:** Architectural design recommendation or synthesis derived from verified platform constraints and Blot's product contract.
- **Unverified:** Documented behavior or edge case not yet exercised in a live end-to-end test on a physical iPhone or real provider account.

## Architectural Constraints Respected

- **Zero Blot-operated server:** Free, MIT open-source native iPhone SwiftUI app; no hosted webhook receiver, push relay, or credential broker operated by Blot.
- **Two clean execution routes:** Ordinary chat uses **Sign in with ChatGPT (SIWC)** (device-local Keychain tokens, `store: false`, `stream: true`, no hosted sandbox or `background` mode). Optional hosted VM, browser, background, and scheduled work uses the **OpenAI Agents API** with a user-owned OpenAI API key entered once and stored in device-local Keychain.
- **Simplicity & safety:** Progressive disclosure, monochrome ink UI, no settings sprawl; read-only by default; out-of-model permission enforcement and single-use inline approval for consequential writes; all external/imported content treated as untrusted input.

---

## 1. Event Triggers

How can Blot react to external events — such as *"when an email from X arrives"*, *"when this PR merges"*, or *"when a calendar event changes"* — without running a Blot server?

### 1.1 Competitor Baseline: Grok Automations, Grok Bot, and Claude Duet

- **Grok Automations (`grok.com` / Grok iOS & Android)** *(Verified)*: Launched July 16, 2026 ([Automations in Grok](https://grok.com/news/grok-automations), checked 2027-01-01). Supports two trigger types: (1) **schedules** (once, daily, weekdays, weekly, monthly, or yearly in the user's timezone) and (2) **email triggers** watching a connected inbox with sender, recipient, or subject filters, firing with the matching email as context. Includes a **Run now** test button, full-conversation run logs, and Email + App notifications.
- **Grok Bot (cloud-hosted companion agent)** *(Verified)*: Separates **Skills** (reusable instructions) from **Routines** (when to run) ([Skills and routines](https://docs.grok.com/grok-bot/skills-routines-and-automations), updated 2026-12-01, checked 2027-01-01). Routines run on a schedule, on **app event triggers** (such as Slack messages or GitHub events once the account is connected), or via an inbound **webhook**. SpaceXSI explicitly warns that frequent schedules or busy Slack triggers can burn a weekly usage limit in a single day, and Grok Bot may auto-pause routines after extended user inactivity.
- **Claude Duet (Anthropic)** *(Verified)*: Runs proactively on its own cloud VM ([Get started with Claude Duet](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet), updated 2026-12-22; [Introducing Claude Duet](https://claude.com/resources/articles/claude-duet), checked 2027-01-01). Delivers a daily morning brief, **polls connected apps every few hours** throughout the day to surface items needing attention, and supports scheduled reminders and routines (e.g., *"Every Friday..."*). Official Duet docs do not document arbitrary third-party webhook or real-time push-event triggers for end users.
- **Takeaway** *(Inference)*: Both Grok and Duet rely on vendor-operated cloud backends for push/polling. Even so, Duet's user feedback ([docs/research/duet.md](duet.md)) shows two sharp lessons for Blot: (a) frequent background polling burns quota fast and creates notification fatigue, and (b) users prefer quiet, high-signal briefings and explicit opt-in watches over always-on nagging.

### 1.2 OpenAI Agents API: Automations, Webhooks, and Vaults

Checked against OpenAI's official Agents API documentation on **2027-01-01**:

- **Scheduled automations are time-based only (cron or one-shot)** *(Verified)*: `POST /v1/agents/automations` accepts `AutomationScheduleParam`, which is a union of:
  1. `type: "periodic"` — a standard **five-field cron expression** (`expression`) plus an IANA `timezone`.
  2. `type: "once"` — a single scheduled `run_at` timestamp.
  Each automation targets either a `new_session` (with `agent_id`, `environment`, `input`, and `vault_ids`) or continues an existing session. Agents can also be given the `automations` tool to schedule follow-ups inside their own session, and apps inspect runs via `/v1/agents/automations/{automation_id}/invocations` ([Scheduled automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations); [Create an automation](https://developers.openai.com/api/reference/resources/beta/subresources/agents/subresources/automations/methods/create), checked 2027-01-01).
- **No inbound event triggers or inbound webhooks** *(Verified)*: The Agents API does **not** expose an inbound webhook URL or native third-party event trigger (e.g., "fire when Gmail/GitHub sends a webhook").
- **Session webhooks are outbound-only** *(Verified)*: Agents API [Session webhooks](https://developers.openai.com/api/docs/guides/agents-api/sessions/webhooks) (checked 2027-01-01) send signed HTTP POST events (`agent.session.created`, `agent.session.action_required`, `agent.session.in_progress`, `agent.session.idle`, `agent.session.failed`) **from OpenAI to a developer's public HTTPS endpoint**. Because Blot has no server, Blot cannot receive these webhooks; instead, Blot polls session/invocation state when the app opens or during iOS background refresh.
- **Polling from a scheduled automation with Vault credentials IS supported** *(Verified)*: Agents API [Vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) and [Vaults API Reference](https://developers.openai.com/api/reference/resources/beta/subresources/agents/subresources/vaults/index.md) (checked 2027-01-01) store write-only credentials outside prompts and attach them to sessions via `vault_ids`:
  - **`static_bearer`** or **`mcp_oauth`** for OpenAI-to-MCP connections. Notably, `mcp_oauth` accepts a `refresh` object (`client_id`, `refresh_token`, `token_endpoint`, `token_endpoint_auth`) so **OpenAI automatically refreshes expired OAuth access tokens** for long-running scheduled automations ([Vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults); [Build a Slack bot with the Agents API](https://developers.openai.com/cookbook/examples/agents_api/apps/slack_bot/readme), checked 2027-01-01).
  - **`environment_variable`** for HTTP API calls originating from an `openai_hosted` sandbox (the sandbox sees only a placeholder env var; OpenAI's egress proxy injects the real secret only for approved hosts).
- **Credential-boundary note** *(Verified + Inference)*: Under [Sign in with ChatGPT Terms](https://openai.com/policies/sign-in-with-chatgpt-terms/) §1, SIWC ChatGPT tokens must stay device-local and must **never** be placed in a remote vault. Storing a *third-party* connector credential (such as a read-only GitHub token or MCP OAuth grant) in the user's own OpenAI API project Vault is technically possible, but it moves that provider credential off the iPhone and therefore requires explicit, separate user consent and clear revocation steps.

### 1.3 Provider Push APIs: Microsoft Graph, Gmail, and GitHub

| Provider Push Mechanism | Requires Public HTTPS Receiver or Cloud Broker? | Verified Official Details (Checked 2027-01-01) | Official Serverless / Polling Alternative |
| --- | --- | --- | --- |
| **Microsoft Graph Change Notifications** (Mail, Calendar) | **Yes** *(Verified)* | Webhooks require a **publicly accessible HTTPS `notificationUrl`** that responds to synchronous validation tokens ([Webhooks](https://learn.microsoft.com/en-us/graph/change-notifications-delivery-webhooks)). Alternatives ([Azure Event Hubs](https://learn.microsoft.com/en-us/graph/change-notifications-delivery-event-hubs), [Azure Event Grid](https://learn.microsoft.com/en-us/azure/event-grid/subscribe-to-graph-api-events)) avoid a public URL but require provisioning Azure cloud resources and a consumer service. | Graph **delta queries** (`/me/messages/delta`, `/me/calendarView/delta`) via scheduled polling. |
| **Gmail `users.watch` / Cloud Pub/Sub** | **Yes** *(Verified)* | `POST /gmail/v1/users/{userId}/watch` publishes mailbox change events to a **Google Cloud Pub/Sub topic** with `gmail-api-push@system.gserviceaccount.com` granted `publish` rights, consumed via a push webhook (public HTTPS) or an always-on pull subscriber ([Push notifications](https://developers.google.com/workspace/gmail/api/guides/push); [`users.watch`](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users/watch)). Google's own docs explicitly note: *"For notifications to user-owned devices (for example, installed apps, mobile devices, or browsers), the poll-based Synchronize clients with Gmail guide is still the recommended approach."* | Gmail MCP / `history.list` incremental polling. |
| **GitHub Webhooks** (PR merge, review, CI) | **Yes** *(Verified)* | Repository/org webhooks require a **public HTTPS payload URL** with SSL verification that returns `2xx` within **10 seconds** ([Best practices for using webhooks](https://docs.github.com/en/webhooks/using-webhooks/best-practices-for-using-webhooks); [Repository webhooks](https://docs.github.com/en/rest/repos/webhooks?apiVersion=2026-03-10)). | Authenticated **conditional `GET` requests** using `ETag` (`If-None-Match`) or `Last-Modified`: `304 Not Modified` responses **do not count against GitHub's primary rate limit**, and endpoints advertise `x-poll-interval` ([REST API best practices](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api)). |

**Bottom line** *(Verified)*: None of Microsoft Graph, Gmail, or GitHub can push real-time events directly to an iPhone app without a public HTTPS server or cloud message broker (Azure / GCP).

### 1.4 What Works with Zero Blot Server

#### A. Scheduled Polling Automations in OpenAI Agents API (with Vault Credentials)
- **What it solves** *(Verified + Inference)*: Runs reliably 24/7 in OpenAI's cloud even when the iPhone is locked, offline, or terminated. Can check *"did PR #42 merge?"*, *"any emails from X since last check?"*, or *"did tomorrow's calendar change?"* on a cron cadence (e.g., every 15–60 minutes, or weekdays at 08:00), persist a cursor/watermark in session state, and emit a result only when a condition matches.
- **Constraints** *(Verified + Inference)*: Requires the user's optional OpenAI API key (pay-as-you-go API billing). Frequent polling (e.g., every 5 minutes) is expensive if every tick wakes a full LLM turn; a lightweight sandbox script checking a cheap conditional `GET` / delta query before invoking reasoning (or running on a coarser cadence) is much cheaper. Requires explicit consent to place a read-only provider credential in the user's OpenAI Vault.

#### B. Apple Shortcuts Personal Automations (iOS 26 / iOS 27) + Blot App Intents
- **Exact iPhone triggers verified in Apple Support** *(Verified)*: Per Apple's official Shortcuts guide ([Add automations to Shortcuts on iPhone or iPad](https://support.apple.com/guide/shortcuts/add-automations-apdfbdbd7123/ios), Copyright © 2027; [What's new in Shortcuts for iOS 26](https://support.apple.com/en-us/125148), published 2026-03-26; [Intro to shortcuts with automations](https://support.apple.com/guide/shortcuts/intro-to-automation-shortcuts-apd690170742/ios), checked 2027-01-01), **20 personal automation triggers** on iPhone can run **automatically without asking** (via *Edit -> Privacy -> Allow Running When Locked*):
  - **Communication:** `Email`, `Message`
  - **Time & Sleep:** `Time of Day`, `Alarm`, `Sleep`
  - **Location & Transit:** `Arrive`, `Leave`, `CarPlay`
  - **Commerce & Context:** `Transaction` (Apple Wallet), `App`, `Apple Watch Workout`, `NFC`, `Sound Recognition`
  - **Connectivity & Device State:** `Wi-Fi`, `Bluetooth`, `Airplane Mode`, `Do Not Disturb`, `Low Power Mode`, `Battery Level`, `Charger`
  *(Note: macOS 26 also added `Folder`, `File`, `External Drive`, `Display`, and `Stage Manager` personal automation triggers; those are macOS-specific, not iOS.)*
- **Verified gaps and caveats** *(Verified)*:
  1. **No Calendar event-change trigger** and **no third-party webhook/GitHub trigger** exist in Apple Shortcuts on iOS.
  2. **`Email` trigger is tied to Apple Mail** on-device (filtering by sender/subject/account/recipient); it does not fire for accounts accessed only in the Gmail or Outlook apps unless synced to Apple Mail.
  3. **Device-specific sync:** Automation triggers are device-local; iCloud backs them up, but they sync to other devices **disabled** ([Intro to shortcuts with automations](https://support.apple.com/guide/shortcuts/intro-to-automation-shortcuts-apd690170742/ios)).
  4. **Individual actions** inside a shortcut may also need permission to run automatically while locked.
- **How Blot integrates** *(Inference)*: By exposing a small set of native **App Intents** (e.g., `RunRoutineIntent`, `SendEventToChannelIntent`), a user can wire *"When I receive an email from X"* or *"When I arrive at the office"* in Shortcuts directly into Blot — **near-instant, zero server, and works even without an OpenAI API key** (for quick SIWC triage or queuing into a channel). *(Unverified: exact payload fields passed from iOS 26/27 Mail/Message triggers into a third-party `AppIntent` while the device is locked require physical-device verification.)*

#### C. iOS `BackgroundTasks` (`BGAppRefreshTask`, `BGProcessingTask`, `BGContinuedProcessingTask`)
- **Verified system limits** *(Verified)*: Per Apple Developer Documentation ([Background Tasks](https://developer.apple.com/documentation/backgroundtasks); [Choosing Background Strategies](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app); [`BGAppRefreshTask`](https://developer.apple.com/documentation/backgroundtasks/bgapprefreshtask); [`BGProcessingTask`](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtask); [WWDC25 Session 227](https://developer.apple.com/videos/play/wwdc2025/227/), checked 2027-01-01):
  - `BGAppRefreshTask`: **up to 30 seconds** of background runtime; scheduled opportunistically by iOS based on app usage history (not fixed-interval, not real-time).
  - `BGProcessingTask`: minutes of runtime, but **only runs while the device is idle** and is terminated when the user picks up the phone.
  - `BGContinuedProcessingTask` (iOS 26+): starts in the foreground and continues in the background — useful for finishing an active stream/task, **not** for waking on external events.
- **Role in Blot** *(Inference)*: Use `BGAppRefreshTask` strictly for **opportunistic, low-cost reconciliation** — checking for completed Agents API automation invocations, running cheap GitHub `If-None-Match` (`304`) or EventKit calendar-diff checks, and firing a local `UNUserNotificationCenter` alert if something matched. Never promise exact timing or real-time delivery from `BGAppRefreshTask`.

### 1.5 Recommended Serverless Trigger Design for Blot *(Inference)*

Adopt a **3-tier, progressive-disclosure trigger architecture** with zero Blot server:

1. **Tier 1 — Scheduled Polling via OpenAI Agents API + Vaults (Optional API-Key Route):**
   - For *"watch this PR until it merges"*, *"check my inbox every morning at 8 AM"*, or *"watch for calendar conflicts"*.
   - Blot creates a `periodic` (or `once`) Agents API automation with read-only Vault credentials (`mcp_oauth` or host-scoped `environment_variable`).
   - **Cost & noise guardrails:** Default to sensible intervals (hourly or daily; minimum 15 min), instruct the automation to stay silent when nothing changed, auto-pause one-shot watches once the condition is met (e.g., PR merged), and auto-pause recurring watches after extended inactivity or user-set budget cap.
2. **Tier 2 — Apple Shortcuts Personal Automations -> Blot App Intents (Zero API Key, Instant On-Device):**
   - Ship 2 clean App Intents (`Run Routine`, `Send to Channel`) and an optional one-tap guide inside Blot's routine sheet showing how to connect an iOS Shortcut trigger (*Email*, *Message*, *Time of Day*, *Arrive/Leave*, *Transaction*).
   - Covers instant *"when an email from X arrives"* (via Apple Mail) with zero server and zero API key.
3. **Tier 3 — Opportunistic `BGAppRefreshTask` + Foreground Reconciliation:**
   - When the app wakes via `BGAppRefreshTask` or returns to the foreground, reconcile Agents API invocation results, run zero-cost GitHub `ETag` (`304`) checks and local EventKit diffs, and surface matches in **Needs You** / **Catch Up** (plus optional local notification).
- **Explicit non-goal:** Do **not** build a Blot-operated webhook relay or APNs server in v1. Revisit only if real user demand proves that sub-minute Gmail/Outlook/GitHub push latency cannot be met by Tiers 1–3.

---

## 2. Skills & Routines

### 2.1 Competitor & Standard Landscape

| System | Concept & Format (Verified 2027-01-01) | Creation & Sharing | Execution & Safety Notes |
| --- | --- | --- | --- |
| **Grok Bot** | **Skills** (reusable instructions) separate from **Routines** (triggers/schedules) ([Skills and routines](https://docs.grok.com/grok-bot/skills-routines-and-automations); [Best Practices](https://learn.grok.com/courses/grok-bot-best-practices)). | Save from chat (*"after 2 good results"*) or **Teach a task** (records visible browser interaction up to 10 min, no mic audio, outputs a draft skill). Team Publish/Sync on desktop. | Docs warn to keep passwords out of demonstrations (use secure handoff) and explicitly state approval boundaries in every skill. |
| **Claude Duet / Claude** | **Skills**: directory anchored by `SKILL.md` with YAML frontmatter (`name` <= 64 chars, `description` <= 1024 chars, optional `dependencies`) + optional scripts/assets ([Use skills](https://support.claude.com/en/articles/12512180-use-skills-in-claude); [Create custom skills](https://support.claude.com/en/articles/12512198-how-to-create-custom-skills)). | Packaged as `.zip`, uploaded in Plugins/Skills; Duet inherits the user's Claude account skills automatically ([Get started with Claude Duet](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet)). | Progressive disclosure (frontmatter loaded first, body on demand); requires code execution enabled; Team/Enterprise org sharing. |
| **OpenAI Agents API & Responses API** | **Skills** compatible with the open Agent Skills standard (`SKILL.md` + `scripts/`, `references/`, `assets/`) ([Skills guide](https://developers.openai.com/api/docs/guides/tools-skills); [Agents Session Create](https://developers.openai.com/api/reference/resources/beta/subresources/agents/subresources/sessions/methods/create)). | Upload versioned bundles via `/v1/skills` (`skill_reference`) **or** attach as **inline ZIP** directly on `POST /v1/agents/sessions` (`skills`, 0–200 items). Agents API sandboxes discover skills from directories. | **SIWC boundary:** Sign in with ChatGPT excludes hosted shell/containers ([Preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)), so SIWC cannot use OpenAI's hosted `/v1/skills` container mount; Blot must host skills client-side on the SIWC route. |
| **Agent Skills Open Standard (`SKILL.md`)** | Open directory format ([agentskills.io/specification](https://agentskills.io/specification)): `skill-name/SKILL.md` with YAML frontmatter (`name`, `description`, optional `license`, `compatibility`, `metadata`, experimental `allowed-tools`) + Markdown body, plus optional `scripts/`, `references/`, `assets/`. | Plain files / folders / `.zip` archives; portable across Claude, OpenAI Codex / Agents API, and open-source harnesses. | `name` must be 1–64 lowercase alphanumeric + hyphens matching directory name; `description` is 1–1024 chars explaining what it does and when to use it. |

### 2.2 Recommended Blot Model: "Save as Routine" *(Inference)*

To preserve Blot's simplicity contract (no concept sprawl between "Skills", "Routines", "Specialists", and "Plugins"):

1. **One User-Facing Concept ("Routines"), Backed by Standard `SKILL.md`:**
   - Users see **Routines** — reusable procedures they can run on demand (and optionally attach a Tier 1 schedule or Tier 2 Shortcut trigger).
   - Under the hood, every Routine is stored in the open **Agent Skills (`SKILL.md`)** format so it works natively across both Blot's SIWC chat route and the optional OpenAI Agents API route, and stays portable with Codex and Claude.
2. **Creation Flow ("Save as routine"):**
   - Place a single **"Save as routine"** action on any completed task/worker message (and allow asking Blot in chat: *"Save how we just did that as a routine"*).
   - Blot drafts a clean `SKILL.md` from the successful run with five short sections: **When to use**, **Inputs & connections**, **Steps**, **Output format**, and **Approval rules** — then opens a minimal plain-text editor so the user trims/confirms before saving.
   - **Defer teach-by-demonstration:** Recording browser sessions adds high UI/privacy complexity (credential leakage risk on screen, mobile viewport friction) and depends on a mature hosted computer-use viewer; revisit only after hosted browser handoff ships.
3. **Dual-Route Execution (One Format, Two Hosts):**
   - **On the SIWC ChatGPT plan route:** Blot acts as the progressive-disclosure host. Only active routine `name` + `description` lines (capped and budgeted) are included in the developer instructions; the full `SKILL.md` body is loaded only when the user invokes the routine explicitly (e.g., from the composer picker) or approves loading it.
   - **On the optional OpenAI Agents API route:** Blot attaches the exact same `SKILL.md` bundle as an `inline` ZIP (or `/v1/skills` reference) in `POST /v1/agents/sessions`.
4. **Storage & Optional Sync:**
   - Store routine metadata (ID, origin: `authored` vs `imported`, trust state, enabled channels, optional schedule ID) in **SwiftData** and the `SKILL.md` bundle on disk in Application Support.
   - Eligible for Blot's optional private CloudKit sync because routines contain **zero credentials** (reject saving/exporting if secret patterns are detected).
5. **Sharing as Files:**
   - Export/import via standard iOS Share Sheet / Files / AirDrop as either a single `SKILL.md` (for instruction-only routines, the 90% case) or a `.zip` bundle matching the `agentskills.io` directory spec.
   - No central Blot marketplace or server required.
6. **Safety: Imported Routines Are Untrusted Instructions:**
   - Treat every imported `SKILL.md` as **untrusted third-party text** (same security posture as `ConnectorEvidence` in `Blot/Connector.swift`):
     - **Mandatory plain-text inspection on import:** Show the full decoded Markdown (sanitized with `Untrusted.visible` to strip hidden Unicode/bidi control characters) before enabling.
     - **Ignore `allowed-tools` in untrusted frontmatter:** Never let an imported file pre-approve tools, expand connector scopes, or bind channels. Blot's out-of-model permission intersection (`Connector.swift`) remains authoritative.
     - **Quarantine bundled `scripts/` by default:** In v1, support instruction-only `SKILL.md` routines on iOS and **strip or refuse executable `scripts/`** on import (if sandbox script bundles are enabled later on the API-key Agents API route, require explicit per-file diff review and sandbox-only execution with no vault credentials by default).
     - **Immutable approval boundaries:** Wrap routine instructions as a distinct, lower-privilege procedural layer that cannot override Blot's single-use inline approval cards for sends, deletes, writes, or credential use.

---

## 3. Coding-Agent Handoff

Can Blot start and monitor remote coding agents directly from iPhone with zero Blot server?

| Coding Agent | Auth Supported | Official Programmatic Start & Monitor API? | Serverless Feasibility for Blot |
| --- | --- | --- | --- |
| **OpenAI Codex Cloud (`chatgpt.com/codex`) via SIWC ChatGPT Plan Token** | SIWC OAuth access token | **No** *(Verified)* — SIWC is restricted to `GET /v1/models` and `POST /v1/responses` (`store: false`, `stream: true`, no `background`, no hosted sandbox); `backend-api` endpoints are prohibited ([Models and inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference); [Preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations)). `codex app-server` with SIWC is local-only ([Codex app-server](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server)). | **Not feasible** (no official API). |
| **OpenAI Agents API (Managed Codex Harness) via OpenAI API Key** | User-owned `OPENAI_API_KEY` (`api.agents.read`, `api.agents.write`, `api.responses.write`, optional `api.vaults.*`) | **Yes** *(Verified)* — OpenAI's official programmatic Codex cloud harness ([Agents API overview](https://developers.openai.com/api/docs/guides/agents-api/overview); [Quickstart](https://developers.openai.com/api/docs/guides/agents-api/quickstart)). Start durable `openai_hosted` sandbox sessions via `POST /v1/agents/sessions`, stream or poll `/v1/agents/sessions/{id}/events`, and supply a GitHub token via `vault_ids`. | **Feasible serverless** — reuses the exact Agents API integration Blot already plans for hosted VM/browser/automations. |
| **GitHub Copilot Cloud Agent (Coding Agent) via GitHub API** | GitHub **user-to-server token** (OAuth app token, GitHub App user-to-server token, or PAT) + paid Copilot plan | **Yes (public preview)** *(Verified)* — Dedicated **Agent Tasks REST API**: `POST /agents/repos/{owner}/{repo}/tasks`, `GET /agents/tasks`, `GET /agents/repos/{owner}/{repo}/tasks/{task_id}` (`state`: `queued`, `in_progress`, `completed`, `failed`, `idle`, `waiting_for_user`, `timed_out`, `cancelled`). Also **Issues REST & GraphQL APIs** (`target_repo`, `base_branch`, `custom_instructions`, `custom_agent`, `model`) ([Using Copilot cloud agent via the API](https://docs.github.com/en/copilot/how-tos/use-copilot-agents/cloud-agent/use-cloud-agent-via-the-api)). | **Feasible serverless** — works with **zero OpenAI API key** for users with a paid GitHub Copilot plan. Requires explicit opt-in write scopes (`actions`, `contents`, `issues`, `pull_requests`). |
| **Claude Code Remote (Cloud Sessions & Remote Control)** | `claude.ai` subscription login only | **No** *(Verified)* — Official docs state both **Cloud sessions** and **Remote Control** require signing in with a `claude.ai` account and are *"not reachable with an Anthropic Console API key or from a third-party provider"* ([Feature availability](https://code.claude.com/docs/en/feature-availability); [Cloud sessions](https://code.claude.com/docs/en/claude-code-on-the-web); [Remote Control](https://code.claude.com/docs/en/remote-control)). | **Not feasible** (no third-party OAuth/API; Anthropic's separate Agent SDK / Managed Agents also sit outside Blot's OpenAI-only cloud model boundary). |

### Recommended Serverless Coding-Agent Handoff Design *(Inference)*

1. **Path A — GitHub Copilot Cloud Agent (Zero OpenAI API Key Needed):**
   - For users who connect GitHub and have a paid Copilot plan, offer an opt-in **"Send to Copilot"** write action directly from a channel or investigation summary.
   - Keep Blot's default GitHub connection **read-only**; request elevated write scopes (`actions`, `contents`, `issues`, `pull_requests`) only via incremental consent when the user enables coding handoff.
   - Require a **single-use inline approval card** showing the exact repository, base branch, prompt, and model before calling `POST /agents/repos/{owner}/{repo}/tasks` (or assigning an issue).
   - Monitor progress serverlessly by polling `GET /agents/repos/{owner}/{repo}/tasks/{task_id}` (and linking directly to the resulting GitHub PR for review).
2. **Path B — OpenAI Agents API Managed Codex Sandbox (Optional OpenAI API Key Route):**
   - For users who have configured their optional OpenAI API key (and do not use GitHub Copilot, or want multi-step browser/script/code workflows beyond a single repo), dispatch coding tasks to an `openai_hosted` Agents API session with a user-approved GitHub Vault credential.
   - Reuses the exact same session, event-stream, cancellation, and reconciliation machinery as Blot's hosted VM/automations — zero extra protocol surface.
3. **Explicitly Deferred:**
   - `chatgpt.com/codex` web tasks (no official API; never scrape or call `backend-api`).
   - Claude Code remote (no third-party API).
   - Self-hosted `codex exec-server` on a paired Mac ([Self-hosted sandboxes](https://developers.openai.com/api/docs/guides/agents-api/environments/self-hosted)): technically documented under the Agents API, but requires a running desktop daemon + separate environment key — keep out of v1 to preserve zero-setup iPhone onboarding.

---

## 4. Prioritized Recommendations

### P0 — Ship First (High Leverage, Zero Server, Minimal UI Surface)
1. **Routines (`SKILL.md`) with "Save as routine" and File Import/Export:** Standardize Blot's reusable procedures on the open `SKILL.md` format from day one. Host progressive disclosure locally on the SIWC chat route, pass as `inline` ZIP on the Agents API route, enforce plain-text import inspection, strip scripts in v1, and ignore untrusted `allowed-tools`.
2. **Blot App Intents for Apple Shortcuts Personal Automations:** Expose `Run Routine` and `Send to Channel` App Intents so users get instant, serverless on-device triggers (*Email* via Apple Mail, *Message*, *Time of Day*, *Arrive/Leave*, *Transaction*) with zero OpenAI API key.
3. **Opportunistic `BGAppRefreshTask` Reconciliation:** Use iOS background refresh for lightweight, zero-rate-limit-cost GitHub `ETag` (`304`) checks, local EventKit calendar diffs, and Agents API invocation polling, feeding **Needs You** / **Catch Up**.

### P1 — Ship Alongside Optional OpenAI API Key & GitHub Write Opt-In
4. **Scheduled Polling Automations via OpenAI Agents API + Vaults:** Support `periodic` (cron) and `once` watches for PR merges, inbox triage, and calendar checks when the user supplies an OpenAI API key and explicitly consents to storing a read-only connector credential in their OpenAI Vault. Include silence-on-no-change, auto-pause on match/inactivity, and clear cost disclosure.
5. **Coding-Agent Handoff — GitHub Copilot Cloud Agent (`POST /agents/repos/{owner}/{repo}/tasks`):** Add opt-in, approval-gated handoff for GitHub Copilot subscribers using their GitHub user-to-server token, plus lightweight status polling and PR links.
6. **Coding-Agent Handoff — OpenAI Agents API Managed Codex Sandbox:** Reuse Blot's Agents API session client + GitHub Vault credential for API-key users who want cloud coding sessions without Copilot.

### P2 — Revisit Later / Explicitly Decline for v1
- **Decline for v1:** Blot-operated webhook relay / APNs push server (violates zero-server simplicity).
- **Decline:** `chatgpt.com/codex` web-task integration (no official API; `backend-api` prohibited) and Claude Code remote integration (no third-party API).
- **Defer to P2:** Teach-by-demonstration browser recording (wait for hosted computer-use maturity and credential-safe handoff), sandboxed `scripts/` execution inside imported `SKILL.md` bundles, and paired-Mac `codex exec-server` self-hosted sandboxes.

---

## 5. Explicit Open Questions

1. **Agents API Vault `mcp_oauth` refresh with public iOS OAuth clients** *(Unverified)*: Does OpenAI's `mcp_oauth` refresh flow support public-client OAuth grants (no `client_secret`, as required by Blot's iOS Microsoft/Google registrations) and rotating refresh tokens (Microsoft Entra replaces the refresh token on every use)? Must be verified in a live Agents API test before promising unattended Mail/Calendar polling.
2. **Agents API beta pricing, quotas, and minimum cron cadence** *(Unverified)*: OpenAI's `agents=v1` beta docs do not publish a minimum allowed cron interval or per-automation limits for `POST /v1/agents/automations`, nor exact per-hour sandbox billing impact for short polling runs. Needs empirical measurement to set safe default intervals and cost estimates in Blot's UI.
3. **GitHub Copilot Agent Tasks API token compatibility & GA timeline** *(Unverified)*: The Agent Tasks REST API (`/agents/repos/{owner}/{repo}/tasks`) is currently in **public preview**. Verify in a live test whether a GitHub OAuth App device-flow user token (matching `Blot/GitHubConnection.swift`) is accepted identically to a fine-grained PAT or GitHub App user-to-server token, and which exact scopes are required.
4. **Apple Shortcuts iOS 26/27 locked-device payload handoff** *(Unverified)*: Verify on a physical iPhone running iOS 26/27 whether an `Email` or `Message` personal automation set to *Allow Running When Locked* reliably passes sender/subject/body content into a third-party `AppIntent` without waking the UI or prompting, and whether Blot can safely execute a short SIWC or API request inside the intent's runtime budget.
5. **Credential-boundary policy for OpenAI Vaults** *(Product decision)*: Blot's current [ARCHITECTURE.md](../../ARCHITECTURE.md) keeps all provider tokens device-local in iOS Keychain. Placing a third-party connector token (e.g., a read-only GitHub token or MCP OAuth grant) into the user's own OpenAI API project Vault enables 24/7 scheduled polling, but is a deliberate expansion of trust to OpenAI's API platform. Confirm exact consent copy and whether Vault sync should be strictly per-automation with one-tap deletion.
6. **Instruction-only vs. scripted `SKILL.md` routines** *(Product decision)*: Should Blot v1 enforce instruction-only `SKILL.md` files (maximum safety, identical behavior across SIWC and Agents API) and defer `.zip` bundles containing `scripts/` until a dedicated sandboxed review flow exists?

---

## 6. Primary Source Index (All Checked 2027-01-01)

### OpenAI
- [Agents API Overview](https://developers.openai.com/api/docs/guides/agents-api/overview)
- [Agents API Quickstart](https://developers.openai.com/api/docs/guides/agents-api/quickstart)
- [Scheduled Automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations)
- [Create an Automation (API Reference)](https://developers.openai.com/api/reference/resources/beta/subresources/agents/subresources/automations/methods/create)
- [Session Webhooks](https://developers.openai.com/api/docs/guides/agents-api/sessions/webhooks)
- [Vaults Guide](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) & [Vaults API Reference](https://developers.openai.com/api/reference/resources/beta/subresources/agents/subresources/vaults/index.md)
- [Build a Slack Bot with the Agents API (Cookbook)](https://developers.openai.com/cookbook/examples/agents_api/apps/slack_bot/readme)
- [Skills Guide](https://developers.openai.com/api/docs/guides/tools-skills) & [Create an Agent Session (API Reference)](https://developers.openai.com/api/reference/resources/beta/subresources/agents/subresources/sessions/methods/create)
- [Self-Hosted Sandboxes (`codex exec-server`)](https://developers.openai.com/api/docs/guides/agents-api/environments/self-hosted)
- [SIWC Models and Inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference), [SIWC Preview Limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [SIWC Codex app-server](https://developers.openai.com/siwc/token-sharing-open-source/codex-app-server), and [SIWC Terms](https://openai.com/policies/sign-in-with-chatgpt-terms/)

### Apple
- [Add Automations to Shortcuts on iPhone or iPad](https://support.apple.com/guide/shortcuts/add-automations-apdfbdbd7123/ios)
- [Intro to Shortcuts with Automations on iPhone or iPad](https://support.apple.com/guide/shortcuts/intro-to-automation-shortcuts-apd690170742/ios)
- [What's New in Shortcuts for iOS, iPadOS, macOS, watchOS, and visionOS 26](https://support.apple.com/en-us/125148)
- [Background Tasks Framework](https://developer.apple.com/documentation/backgroundtasks), [Choosing Background Strategies](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app), [`BGAppRefreshTask`](https://developer.apple.com/documentation/backgroundtasks/bgapprefreshtask), [`BGProcessingTask`](https://developer.apple.com/documentation/backgroundtasks/bgprocessingtask), and [WWDC25 Session 227](https://developer.apple.com/videos/play/wwdc2025/227/)

### Microsoft, Google, GitHub
- [Microsoft Graph Change Notifications — Webhooks](https://learn.microsoft.com/en-us/graph/change-notifications-delivery-webhooks), [Azure Event Hubs](https://learn.microsoft.com/en-us/graph/change-notifications-delivery-event-hubs), and [Azure Event Grid](https://learn.microsoft.com/en-us/azure/event-grid/subscribe-to-graph-api-events)
- [Gmail API Push Notifications](https://developers.google.com/workspace/gmail/api/guides/push) & [`users.watch` Reference](https://developers.google.com/workspace/gmail/api/reference/rest/v1/users/watch)
- [GitHub Webhooks Best Practices](https://docs.github.com/en/webhooks/using-webhooks/best-practices-for-using-webhooks), [Repository Webhooks REST API](https://docs.github.com/en/rest/repos/webhooks?apiVersion=2026-03-10), and [GitHub REST API Best Practices (Conditional Requests)](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api)
- [Using GitHub Copilot Cloud Agent via the API](https://docs.github.com/en/copilot/how-tos/use-copilot-agents/cloud-agent/use-cloud-agent-via-the-api)

### SpaceXSI (Grok), Anthropic (Claude Duet / Claude Code), & Agent Skills
- [Automations in Grok](https://grok.com/news/grok-automations), [Grok Bot Skills and Routines](https://docs.grok.com/grok-bot/skills-routines-and-automations), and [Grok Bot Best Practices](https://learn.grok.com/courses/grok-bot-best-practices)
- [Get Started with Claude Duet](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet), [Introducing Claude Duet](https://claude.com/resources/articles/claude-duet), [Use Skills in Claude](https://support.claude.com/en/articles/12512180-use-skills-in-claude), and [How to Create Custom Skills](https://support.claude.com/en/articles/12512198-how-to-create-custom-skills)
- [Claude Code Feature Availability](https://code.claude.com/docs/en/feature-availability), [Claude Code in the Cloud](https://code.claude.com/docs/en/claude-code-on-the-web), and [Claude Code Remote Control](https://code.claude.com/docs/en/remote-control)
- [Agent Skills Specification (`SKILL.md`)](https://agentskills.io/specification)
