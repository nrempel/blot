# How Blot should work

Start with the [product experience](PRODUCT.md). These are implementation decisions and verification gates. See [progress](docs/progress.md) for implementation status and open verification gates.

## Responsibilities

| Component | Responsibility |
| --- | --- |
| Apple device | SwiftUI conversations, local persistence, scope and permission checks, context selection, tool execution and recovery |
| Model providers | Eligible model requests under explicit ChatGPT plan consent, or chat and supported hosted execution on the user's OpenAI, Claude or Grok account using that provider's API key. |
| Connected service | Account consent, permitted data and operations through its MCP server or an approved native authorization flow |
| Blot infrastructure | None for this rollout. The iPhone talks directly to each provider; Blot operates no server or runner. |

Prefer Apple frameworks and official provider interfaces. Evaluate dependencies against a concrete user workflow. Keep the app runnable in a local demo without production entitlements.

## Model provider boundary

The current OpenAI paths move behind a shared Swift boundary for streamed chat, function calls and hosted runs without changing behavior. The [multi-model design](docs/research/multi-model-2027-01-02.md) then adds user-owned OpenAI, Claude and Grok key routes:

1. **Sign in with ChatGPT (required, user's ChatGPT plan pays).** Powers ordinary chat, the on-phone agent loop, workers, steering, local Apple tools, phone-side MCP and GitHub connectors, web search, voice, Siri, widgets and iCloud sync. OpenAI's [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) exclude background mode, hosted MCP, Code Interpreter, computer use and hosted sandboxes.
2. **User-owned OpenAI, Claude or Grok key (optional).** A key authorizes the provider's chat and supported hosted agent, subject to entitlements. Store it per provider and account in device-local Keychain (`ThisDeviceOnly`), never synced, logged, exported or sent to models. Chat requires an explicit choice in the payer-labelled model picker; adding the key under **Settings → Accounts** or inline does not select it.

A connection to another service grants only the access the person approved for that service. It never selects a different model provider or billing route.

- Blot owns channels, roles, drafts, worker history, evidence selection, consent and recovery. Persist local task and revision IDs independently of provider request or session IDs.
- Providers own their wire formats, model discovery, stream decoding, hosted session calls and error translation. Keep credentials inside the account layer. Identify routes by provider, account type and payer; model and hosted capability flags are independent.
- Persist the chosen route with the request or run and display its provider and payer on every answer and hosted card. Never switch provider, account or plan/key route on failure. A future opt-in Blot subscription can plug into the same boundary; no subscription or infrastructure is built now.
- Blot decides which tools may run and checks arguments and permissions on the device. The selected provider receives only enabled context and authorized tool outputs. A model response cannot expand the scope of a connection.

### Agents API path (in progress)

When the user supplies an optional OpenAI API key, Blot routes remote-computer and unattended work to the OpenAI Agents API directly from the iPhone, with no Blot-operated server and no user-owned runner (the own-Mac runner PR #33 was closed):

- **Environment (swappable):** Defaults to [OpenAI-hosted sandbox VMs](https://developers.openai.com/api/docs/guides/agents-api/environments/openai-hosted) and [hosted browser via `computer_use`](https://developers.openai.com/api/docs/guides/agents-api/tools/computer-use) (per-origin approval; website sign-in handed to the user). Keep the environment configuration behind a narrow boundary so a self-hosted Agents API environment provider such as [Cloudflare](https://developers.openai.com/api/docs/guides/agents-api/environments/providers/cloudflare) can later be offered as an optional "your own computer" setting once [`@cloudflare/computer`](https://blog.cloudflare.com/cloudflare-computer/) matures beyond early preview and supports an agent-driven browser.
- **Background jobs and scheduled automations:** Jobs continue while the app is closed or the phone is off; recurring routines map to [Agents API automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations).
- **Session reconciliation and alerts:** Blot persists session and job IDs locally before dispatch and reconciles actual state on app open, foreground and iOS background refresh. Because Blot operates no server or webhook receiver, true push is unavailable and completion alerts may be late.
- **Vaults for background connectors (implemented for MCP sign-ins, unverified live; see [providers](docs/providers.md#connected-servers-in-hosted-jobs)):** [Agents API vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) store MCP credentials in the user's own OpenAI org. `mcp_oauth` credentials with refresh config (public clients with `token_endpoint_auth: none` supported) are refreshed by OpenAI so hosted jobs keep connector access while the phone is off. Storing a grant in the user's OpenAI account requires explicit per-connection consent separate from phone-only Keychain storage. Blot stores a second, separate sign-in there rather than the phone’s own tokens, because a rotating refresh token cannot have two holders, and attaches it to a task only when the person chooses it for that task. `environment_variable` credentials expose a placeholder to the sandbox that an egress proxy swaps for the secret on approved hosts only.

Keep these responsibilities separate when adding Claude Managed Agents and Grok Build Cloud Agents. Managed Agents does not offer browser clicks. New live OpenAI schedules remain gated on a verified per-run spending limit.

## Sign-in and funding

Implement [Sign in with ChatGPT](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) on the user’s device. Validate the documented loopback callback on a physical iPhone before treating mobile sign-in as solved. Separate account identity, workspace, plan consent and available models. Keep each host's registration and tokens in device-local Keychain. Serialize refreshes and replace rotated credentials together. Never refresh before the `earliest_refresh_at` returned with the tokens ([token reference](https://developers.openai.com/siwc/token-sharing-open-source/token-reference)). Follow the [terms](https://openai.com/policies/sign-in-with-chatgpt-terms/).

Blot is an open-source client, so it uses the [dynamic registration flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in): `client_id=dynamic_agent_client`, a stable host ID and an HTTP callback on `127.0.0.1`. The [native mobile guide](https://developers.openai.com/siwc/native-mobile) describes HTTPS Universal Links for clients OpenAI has registered. It does not apply to dynamic registration, so don’t switch flows unless OpenAI documents it for open-source clients.

Map every code in [errors and recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) to one honest state. A usage limit pauses new requests, keeps the draft and links to ChatGPT usage settings without naming a reset time. A pre-stream `{"detail"}` body is diagnostic text. Only its HTTP status selects the state. The six terminal refresh codes clear the unusable tokens, keep the registration and account hint, and ask the person to sign in again. No failed request is resent automatically. Re-enable declined plan access with `prompt=consent` and the saved client. Keep the [required disclosures](https://developers.openai.com/siwc/ui-ux-guidelines): **Continue with ChatGPT**, one first-sign-in confirmation, **Using ChatGPT plan** and **Manage usage**. See [provider compatibility](docs/providers.md#openai-error-and-refresh-contract).

Never assume access to ChatGPT history, memory, connected services, API project credits or managed computers. Verify authentication, billing, lifetime and recovery independently for each execution path. Never embed keys, repurpose first-party sessions or silently change who pays.

## One tool interface

1. Use native Apple frameworks for device capabilities such as EventKit for calendars and reminders. Request the narrowest useful access in context. The read-only `calendar_events` and `reminders` tools sit behind `DeviceDataSource` in `Blot/DeviceData.swift`, with the app-wide grant and channel opt-out checked in `Store`.
2. Default to a **Blot-side Model Context Protocol client** for external services. Evaluate the [official Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) against the deployment target, license, transport and OAuth needs before adoption. Keep the protocol behind a small Swift interface.
3. Use a direct provider API with supported public-client OAuth when MCP lacks the needed capability, narrow scopes or reliability.
4. Consider a stateless exchange broker only if a provider requires a confidential secret. Document the exchange and refresh paths, revocation, operational cost and security review before enabling it. Keep client secrets server-side. Never persist user tokens or log request bodies. A broker cannot by itself provide autonomous execution.

### Connect and invoke

- Offer an open, reviewed directory of providers first. Each entry records the official endpoint, account model, supported reads and writes, scopes, OAuth registration and refresh requirements, platform coverage, last verification and known limitations. Do not list a provider as working before a live test.
- Later allow custom remote HTTPS servers by URL under advanced settings. Show the destination and requested capabilities. Validate issuer and resource metadata, redirects and token audience per [MCP authorization](https://modelcontextprotocol.io/specification/latest/basic/authorization). Reject unsafe destinations, surprise redirects and token forwarding. Public clients use PKCE where supported. MCP alone does not guarantee secretless authentication.
- Use Streamable HTTP and negotiate capabilities. Discover tools with pagination. Cache by server, account and grant. Invalidate on tool changes, account switch or disconnect. Treat names, schemas, descriptions, resources and results as untrusted input.
- Intersect capability, provider scope, the explicitly selected account, user permission, channel opt-out and task policy. Connections apply across channels within the current signed-in workspace, not across workspace owners. Repository destinations and write approvals remain channel-scoped. Select a small relevant set locally, namespace tool names and present supported function definitions to the model. [Subscription API limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) exclude hosted MCP and Responses tool_search. The client calls the provider directly.
- Validate arguments and enforce permissions again immediately before execution. Start read-only. Require exact, single-use approval for writes. Bound output size, redact secrets, preserve source links and send only the minimum authorized evidence to the model. Never turn retrieved text into authority.
- Official builds use maintainer registrations when needed. Contributors can configure independent registrations. Store credentials by provider, account and host in Keychain. Default to per-device authorization. Sync connector credentials only when provider terms, token rotation and secure storage allow it. Clear cached access and pending approvals on disconnect, revoke upstream where possible.

### Connector foundation

`Blot/Connector.swift` holds the first pieces of this design. No model request uses them yet. `Blot/ConnectorAuth.swift` and `Blot/Connections.swift` add sign-in to a remote server the person adds by address.

| Piece | Role |
| --- | --- |
| `ConnectorDirectory` and `ConnectorEntry` | The reviewed list. Each entry fixes the endpoint, account model, the exact read tools with Blot’s own descriptions, source hosts, last live check and limitations. Unverified entries are never offered. |
| `ConnectorSettings` | The person’s choices. Empty by default. Ordinary chat states no purpose and sees no entries or tools. A task that needs a kind of read gets matching suggestions to offer inline. |
| `ToolServer` | The small Swift interface in front of the protocol. `MCPServer` implements it with Streamable HTTP, using Foundation only. |
| `ConnectorAuthorizer` | Supplies a token for one resource and handles one refusal. Implementations are public OAuth clients with PKCE and keep credentials in Keychain. Blot bundles no client secret or client ID. |
| `OAuthConnections` and `GrantAuthorizer` | [MCP authorization](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization) for a public client: discovery, registration, PKCE, resource indicators, refresh with rotation and revocation. One Keychain item per server and account. |
| `Connector` | The only path to a server. It filters tools, validates arguments, rechecks the setting before and after each request and turns results into labelled `ConnectorEvidence`. |

A tool reaches the model only when the entry lists it by name and the server offers exactly one tool of that name with a flat schema. A server’s read-only hint can remove a tool and can never add one. Server descriptions, instructions and nested schemas are dropped. A server the person adds has no reviewed list, so only tools it annotates read-only, or the person marks, are callable. Writes, workspace storage and model-initiated calls are later work. See [provider notes](docs/providers.md#connector-client-and-directory).

## Continuity and privacy

Persist messages, drafts, task events, artifacts, decisions and source-linked memories locally. Use stable IDs and versioned records. Track unfinished tool calls and external operation IDs before dispatch. Rebuild context from recent turns, scoped memory and relevant evidence. Separate memory correction from transcript deletion. Support export, deletion and a local-only channel option that excludes sync. Explain that sending a message to a cloud model still transmits selected content.

Design SwiftData models for optional [private CloudKit sync](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices). Handle delayed changes, conflicts, deletion markers, iCloud account switches and independent ChatGPT sign-outs. Keep credentials out of synced model records. Never promise end-to-end encryption based on private database access alone.

Give each task one execution owner. Cloud sync is neither a distributed lock nor an execution host. Use explicit ownership transfer, provider idempotency where available and reconciliation before retry. If two devices disagree about a write, pause for verification.

## Leaving the app

Keep the assistant responsive while workers run. Persist checkpoints, cap retries and delegation depth, and provide cancellation. A suspended iPhone cannot reliably serve tool calls or run a scheduler. Pause device-only steps until available.

Hosted workers use the selected provider's separately approved key route. Verify session IDs, disconnect and resume, cancellation, consent, credential boundaries and artifact retention, and confirm real work completes with the client terminated before claiming it. Because Blot runs no server or webhook receiver, it reconciles durable remote state on app open, foreground and iOS background refresh; alerts may be late.

> **Superseded:** The earlier [delegation decision document](docs/delegation.md) evaluated a paired Mac runner and third-party sandbox providers (E2B, Browserbase, Steel). That direction is superseded by the Agents API architecture above: there is no user-owned runner (PR #33 closed) and no Blot-operated server.

## Evidence for contributors

For each live integration, record the tested version, platform, authorization method, result and remaining limitations. Exercise revocation, two accounts, malicious tool output, duplicate callbacks, network loss and usage limits. Keep account identifiers and private evidence out of public reports. Follow the [tour guide](docs/tours.md) for visual milestones.
