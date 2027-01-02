# Multi-model Blot · 2027-01-02

**Decision:** Keep Sign in with ChatGPT as the no-key default for chat. Add OpenAI, Anthropic Claude and xAI Grok as first-class choices on the user's own accounts. Each provider key is intended to unlock both chat and that provider's hosted agent, subject to account entitlement. This is a design, not a release announcement.

## Capability matrix

These are documented provider capabilities, not claims that Blot implements or has live-tested them.

| Capability | ChatGPT plan | OpenAI API key | Claude API key | Grok API key |
| --- | --- | --- | --- | --- |
| Chat | Eligible models via Responses | Responses; planned in Blot | Messages; planned | Responses; planned |
| Streaming | Required for HTTP Responses | Responses streaming and agent session events | Messages and Managed Agents SSE | Responses streaming; verify hosted status and event delivery in the public beta |
| Tool calling | Function/custom tools executed by Blot | Responses function calls; hosted tools separately gated | Messages client tools; Managed Agents built-ins and client tools separately gated | Grok function calls; hosted tools separately gated |
| Hosted VM | No | Agents API sandbox | Managed Agents research sandbox, shell and files | Cloud Agents isolated VM; API documents no-repository creation |
| Browser clicks | No | Agents API computer use; per-origin approval and user-handled sign-in | **No computer use in Managed Agents**; search and fetch are not clicks | Cloud Agents desktop and browser computer use; verify the API supports Blot's approval and takeover flow |
| Web search | Subject to model and workspace policy | Supported on eligible models; independently gated | Messages web search and Managed Agents search/fetch | Grok text API web search; verify hosted search separately from browser control |
| MCP | Blot-side only; no hosted MCP or Responses tool search | Blot-side and separately consented vault-backed hosted MCP | Blot-side and Managed Agents MCP | Blot-side; Cloud Agents API accepts MCP definitions |
| Schedules | No hosted schedules or background mode | Automations documented; new Blot schedules stay blocked pending verified per-run spending limits. Existing controls and one-time repeats are unaffected | Scheduled deployments documented; not in the initial integration | Grok Build automations documented; API coverage and safe Blot setup unverified |
| Spend caps | Plan allowance; no paid fallback | Best-effort session control can overshoot and is not a per-run automation cap | Console monthly organization/workspace limits; no Managed Agents per-run cap verified | Cloud Agents asks for a spend limit at setup; API enforcement and per-run caps unverified |
| Billing | User's eligible ChatGPT plan with explicit consent | User's OpenAI API organization; eligible linked plan credits can offset API use | User's Claude API organization; eligible Max, Ultra and Team credits cover API and Managed Agents | [Pricing FAQ](https://grok.com/pricing): Grok API usage is billed separately at standard model rates and does not draw from the plan's usage pool. [Cloud Agents](https://docs.grok.com/build/agents-window/cloud-agent#billing) uses the user's eligible plan (current consumer Premium and up) |
| Data retention | Responses requires `store: false`; this is not a zero-retention guarantee | API abuse-monitoring logs generally up to 30 days; Responses state depends on storage settings; hosted sessions have separate deletion/retention controls | Messages follows commercial and model-specific policy; hosted sessions keep server-side state and transcripts until deleted, not eligible for ZDR | Stored Responses persist 30 days for retrieval; hosted transcripts/artifacts are retained indefinitely by default; VM snapshots expire after 30 days of inactivity |
| Auth | Official open-source Sign in with ChatGPT; identity is not plan consent, no pasted tokens | User's OpenAI API project key | User's Claude Console API key, not Claude.ai credentials | Chat: [xAI Console API key](https://docs.grok.com/developers/quickstart) ([`xai-`](https://docs.x.ai/docs/overview)). Cloud Agents: separate [Grok Build key](https://docs.grok.com/build/agents-window/api#authentication) (`crsr_`) from Grok Dashboard |

## Official references and policy

- **ChatGPT plan:** [Open-source sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [preview limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [terms](https://openai.com/policies/sign-in-with-chatgpt-terms/). Plan consent does not grant API project access or import ChatGPT history, memory or connections.
- **OpenAI key:** [Hosted environment](https://developers.openai.com/api/docs/guides/agents-api/environments/openai-hosted), [computer use](https://developers.openai.com/api/docs/guides/agents-api/tools/computer-use), [vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults), [session budget and retention](https://developers.openai.com/api/docs/guides/agents-api/sessions/manage), [automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations), [API data controls](https://developers.openai.com/api/docs/guides/your-data), [eligible API credits](https://developers.openai.com/api/docs/guides/chatgpt-api-credits). See [Blot's verification log](../progress.md) for evidence about the existing browser and Keep going paths.
- **Claude:** [Legal and compliance](https://code.claude.com/docs/en/legal-and-compliance) forbids third-party use of Claude.ai login or Free/Pro/Max/Ultra credentials. [Sign in with Claude](https://platform.claude.com/docs/en/manage-claude/oauth-apps/sign-in-with-claude) is beta OIDC for identity only. [Linked billing](https://platform.claude.com/docs/en/manage-claude/oauth-apps/linked-billing) requires an app backend, is not subscription-plan inference and excludes Managed Agents. Use a Console key even with [plan-linked API credits](https://platform.claude.com/docs/en/about-claude/api-credits-for-subscribers). See [Messages streaming](https://platform.claude.com/docs/en/build-with-claude/streaming), [Managed Agents](https://platform.claude.com/docs/en/managed-agents/overview) (beta header `managed-agents-2026-04-01`), [agent tools](https://platform.claude.com/docs/en/managed-agents/tools), [spend limits](https://platform.claude.com/docs/en/api/rate-limits) and [retention](https://platform.claude.com/docs/en/build-with-claude/zero-data-retention).
- **Grok:** [Pricing](https://grok.com/pricing), [text API](https://docs.grok.com/developers/model-capabilities/text/generate-text), [API tools](https://docs.grok.com/developers/tools), [Cloud Agents API endpoints](https://docs.grok.com/build/agents-window/cloud-agent/api/endpoints) (public beta), [hosted billing](https://docs.grok.com/build/agents-window/cloud-agent), [computer capabilities](https://docs.grok.com/build/agents-window/cloud-agent/capabilities), [automations](https://docs.grok.com/build/agents-window/cloud-agent/automations), [security and retention](https://docs.grok.com/build/agents-window/cloud-agent/security). The published subscription OAuth paths for [OpenCode](https://grok.com/news/grok-opencode) and [Kilo Code](https://grok.com/news/grok-kilocode) are not a grant for Blot. Do not reuse another app's client ID.

## Routing and consent

- A connected key runs chat only when the user explicitly picks a model on that route. Do not switch providers, accounts or plan/key routes on limits, revocation, errors or missing capabilities. Preserve the draft and let the user choose.
- Show the provider and payer on every answer and hosted card, including when reopened. Changing the selected model does not relabel history or move active work. Before a hosted handoff, show who pays, what is sent, what the agent can do and the applicable limit; get separate approval.
- Keep keys per provider and account in device-local `ThisDeviceOnly` Keychain items, never synced, logged, exported or sent to a model or sandbox. Use a key only to authenticate requests to its provider. Removing a key disconnects it; it does not cancel remote work or erase history.
- Blot runs no server or user-owned runner. The iPhone talks directly to providers. Gate chat, hosted capabilities, connectors, background execution and schedules independently. Persist remote IDs and reconcile actual state without replaying uncertain side effects.

## Product design

**Pick a model.** Tap the model name in the composer/toolbar to open one native Liquid Glass menu. Each available choice shows a small payer line (“Your ChatGPT plan”, “Your Claude API account”), with a checkmark for the current choice. Offer **Add Claude**, **Add Grok** and **Add OpenAI** when unconnected, using the same key flow below. Adding a key preserves the draft and neither selects a model nor sends. Keep this separate from the composer Add menu and don't add another accessory row. Respect the [design standard](../design-standard.md) menu budget; put overflow in **More models**.

**Settings → Accounts.** One screen absorbs the separate OpenAI API-key/computer setup entry. Use capability chips, not paragraphs. Mark a gated capability unavailable rather than offering setup that cannot succeed.

| Row | Disconnected action | Capability chips |
| --- | --- | --- |
| ChatGPT | Sign in with ChatGPT (button label **Continue with ChatGPT**) | Chat on your plan |
| OpenAI | Add key | Chat · Browser · Background · Schedules |
| Claude | Add key | Chat · Research computer · Background |
| Grok | Add key for chat or Cloud Agents | Chat on API credits · Cloud agent on your plan · Browser · Background |

Connected rows show the account and **Remove**. Use a provider-confirmed account name if available; otherwise show “Key connected,” never the key or a guessed identity. Reuse these rows inline from the picker or when a task needs a capability. For browser tasks: **“Claude can research the web, but it can’t click in a browser.”** Offer a compatible route or research only; no automatic handoff.

**Add key.** One screen: provider title, one masked field, **Paste**, one visible who-pays line and **Details** for permissions, device-only storage, retention and limit setup. For Grok, use the same screen separately for the chat and Cloud Agents keys. Validate live with a minimal request containing no conversation data. Distinguish checking, valid, invalid and unavailable; authentication does not prove entitlement to all features. Do not guess who's charged or promise included credits. No extra forms, paragraphs or task start. Cancel returns to the intact request.

**UI review.** Follow the [design standard](../design-standard.md) and [screen checklist](../design-checklist.md). Include before/after Simulator screenshots on SE and iPhone 17 in light/dark and at AX5. Check payer legibility, wrapping chips, 44-point targets, VoiceOver order, Reduce Transparency, draft restoration and denied/unavailable states. Label fixture captures as such.

## Delivery and verification

1. Keep this design separate. Move existing ChatGPT-plan and OpenAI-key behavior behind the Swift provider boundary for streaming chat, client tool calls and hosted runs before adding providers. Enable OpenAI-key chat separately only after explicit model selection and payer disclosure are in place.
2. Recheck official docs before implementation. Use test-server fixtures for Claude Messages/Managed Agents and Grok chat/Cloud Agents, covering streams and client tool calls, key and usage failures, remote reconciliation, Claude's browser refusal and Grok's browser consent. No Claude or Grok key is available; live authentication, billing and hosted behavior remain unverified.
3. When an authorized Grok test account is available, check the documented billing split against actual plan and API usage. Validate the Console and Grok Build keys on their respective routes, and verify hosted browser approval, takeover, remote completion and cancellation before advertising them. Do not infer chat billing from hosted billing or request success.
4. Keep new scheduled runs gated until per-run spending enforcement, receipts and recovery are verified. Account budgets and best-effort session limits do not prove per-run enforcement.

**Future only:** An opt-in, open-source **Blot subscription** could pair an open-weight/open-code model with hosted computers such as Cloudflare. Treat it as a first-class plug-in to the same provider protocol with account type **Blot subscription**, its own payer label and capability flags, not a fallback. Do not build a server, subscription or hosted service in this rollout.
