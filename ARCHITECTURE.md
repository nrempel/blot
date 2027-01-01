# How Blot should work

Start with the [product experience](PRODUCT.md). These are implementation decisions and verification gates. See [progress](docs/progress.md) for implementation status and open verification gates.

## Responsibilities

| Component | Responsibility |
| --- | --- |
| Apple device | SwiftUI conversations, local persistence, scope and permission checks, context selection, tool execution and recovery |
| OpenAI | Eligible model requests under the user's explicit ChatGPT plan authorization. Verify separate entitlements for managed execution. |
| Connected service | Account consent, permitted data and operations through its MCP server or an approved native authorization flow |
| Blot infrastructure | None required by design for ordinary chat. Add a small open-source service only for a demonstrated gap. No persistent custody of user tokens. |

Prefer Apple frameworks and official OpenAI interfaces. Evaluate dependencies against a concrete user workflow. Keep the app runnable in a local demo without production entitlements.

## Model provider boundary

OpenAI is the only model provider for now. Keep one ChatGPT sign-in path and the account’s eligible model list. A connection to another service grants only the access the person approved for that service. It never selects a different model provider or billing route.

- Blot owns channels, roles, drafts, worker history, evidence selection, consent and recovery. Persist local task and revision IDs independently of provider request IDs.
- The OpenAI integration owns registration, plan grants, model discovery, Responses payloads, stream decoding and provider error codes. Keep token handling inside the account layer. Translate failures into actions the person can take.
- Blot decides which tools may run and checks their arguments and permissions on the device. OpenAI receives only the context the person enables and authorized tool outputs. A model response cannot expand the scope of a connection.

Keep these responsibilities separate as features evolve. Introduce shared model-provider abstractions only when a concrete second integration requires them.

## Sign-in and funding

Implement [Sign in with ChatGPT](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) on the user’s device. Validate the documented loopback callback on a physical iPhone before treating mobile sign-in as solved. Separate account identity, workspace, plan consent and available models. Keep each host's registration and tokens in device-local Keychain. Serialize refreshes and replace rotated credentials together. Follow the [terms](https://openai.com/policies/sign-in-with-chatgpt-terms/).

Never assume access to ChatGPT history, memory, connected services, API project credits or managed computers. Verify authentication, billing, lifetime and recovery independently for each execution path. Never embed keys, repurpose first-party sessions or silently change who pays.

## One tool interface

1. Use native Apple frameworks for device capabilities such as EventKit for calendars and reminders. Request the narrowest useful access in context.
2. Default to a **Blot-side Model Context Protocol client** for external services. Evaluate the [official Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) against the deployment target, license, transport and OAuth needs before adoption. Keep the protocol behind a small Swift interface.
3. Use a direct provider API with supported public-client OAuth when MCP lacks the needed capability, narrow scopes or reliability.
4. Consider a stateless exchange broker only if a provider requires a confidential secret. Document the exchange and refresh paths, revocation, operational cost and security review before enabling it. Keep client secrets server-side. Never persist user tokens or log request bodies. A broker cannot by itself provide autonomous execution.

### Connect and invoke

- Offer an open, reviewed directory of providers first. Each entry records the official endpoint, account model, supported reads and writes, scopes, OAuth registration and refresh requirements, platform coverage, last verification and known limitations. Do not list a provider as working before a live test.
- Later allow custom remote HTTPS servers by URL under advanced settings. Show the destination and requested capabilities. Validate issuer and resource metadata, redirects and token audience per [MCP authorization](https://modelcontextprotocol.io/specification/latest/basic/authorization). Reject unsafe destinations, surprise redirects and token forwarding. Public clients use PKCE where supported. MCP alone does not guarantee secretless authentication.
- Use Streamable HTTP and negotiate capabilities. Discover tools with pagination. Cache by server, account and grant. Invalidate on tool changes, account switch or disconnect. Treat names, schemas, descriptions, resources and results as untrusted input.
- Intersect capability, provider scope, channel binding, user permission and task policy. Select a small relevant set locally, namespace tool names and present supported function definitions to the model. [Subscription API limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) exclude hosted MCP and Responses tool_search. The client calls the provider directly.
- Validate arguments and enforce permissions again immediately before execution. Start read-only. Require exact, single-use approval for writes. Bound output size, redact secrets, preserve source links and send only the minimum authorized evidence to the model. Never turn retrieved text into authority.
- Official builds use maintainer registrations when needed. Contributors can configure independent registrations. Store credentials by provider, account and host in Keychain. Default to per-device authorization. Sync connector credentials only when provider terms, token rotation and secure storage allow it. Clear cached access and pending approvals on disconnect, revoke upstream where possible.

### Connector foundation

`Blot/Connector.swift` holds the first pieces of this design. Nothing in the app uses them yet, and no connection appears in the interface.

| Piece | Role |
| --- | --- |
| `ConnectorDirectory` and `ConnectorEntry` | The reviewed list. Each entry fixes the endpoint, account model, the exact read tools with Blot’s own descriptions, source hosts, last live check and limitations. Unverified entries are never offered. |
| `ConnectorSettings` | The person’s choices. Empty by default. Ordinary chat states no purpose and sees no entries or tools. A task that needs a kind of read gets matching suggestions to offer inline. |
| `ToolServer` | The small Swift interface in front of the protocol. `MCPServer` implements it with Streamable HTTP, using Foundation only. |
| `ConnectorAuthorizer` | Supplies a token for one resource and handles one refusal. Implementations are public OAuth clients with PKCE and keep credentials in Keychain. Blot bundles no client secret or client ID. |
| `Connector` | The only path to a server. It filters tools, validates arguments, rechecks the setting before and after each request and turns results into labelled `ConnectorEvidence`. |

A tool reaches the model only when the entry lists it by name and the server offers exactly one tool of that name with a flat schema. A server’s read-only hint can remove a tool and can never add one. Server descriptions, instructions and nested schemas are dropped. Custom servers, writes, a Connections screen, workspace storage and model-initiated calls are later work. See [provider notes](docs/providers.md#connector-client-and-directory).

## Continuity and privacy

Persist messages, drafts, task events, artifacts, decisions and source-linked memories locally. Use stable IDs and versioned records. Track unfinished tool calls and external operation IDs before dispatch. Rebuild context from recent turns, scoped memory and relevant evidence. Separate memory correction from transcript deletion. Support export, deletion and a local-only channel option that excludes sync. Explain that sending a message to a cloud model still transmits selected content.

Design SwiftData models for optional [private CloudKit sync](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices). Handle delayed changes, conflicts, deletion markers, iCloud account switches and independent ChatGPT sign-outs. Keep credentials out of synced model records. Never promise end-to-end encryption based on private database access alone.

Give each task one execution owner. Cloud sync is neither a distributed lock nor an execution host. Use explicit ownership transfer, provider idempotency where available and reconciliation before retry. If two devices disagree about a write, pause for verification.

## Leaving the app

Keep the assistant responsive while workers run. Persist checkpoints, cap retries and delegation depth, and provide cancellation. A suspended iPhone cannot reliably serve tool calls or run a scheduler. Pause device-only steps until available. Treat push notifications as hints and reconcile from durable state on return.

For later managed workers or a paired Mac, verify session IDs, disconnect and resume, cancellation, consent, credential boundaries and artifact retention. Confirm real work completes with the client terminated before claiming it. The [delegation decision document](docs/delegation.md) compares execution locations and proposes the first slice. Delegation is not enabled in the app. Push notifications are deferred.

### Bounded jobs on your own host

The [host runner](Host/README.md#run-a-bounded-job-on-your-mac) can advance a locally reviewed job without a connected phone on the user's Mac or a Linux VM only they control. It reserves a job ID against one specification, saves atomic checkpoints and exposes a resumable event log with cursors. Public HTML is fetched from the existing allowlist and rendered in networkless, read-only Chromium containers. Evidence is untrusted and cannot change the reviewed step list. After restart, the runner checks the original container rather than launching a replacement.

The only write adapter saves a job-local note. It pauses with the exact action, destination and payload; the paired phone approves that preview with a single-use token. The runner rechecks approval and expiry and records intent before writing. An unconfirmed write requires review and is never repeated. Pairing reuses the one-time invitation over private HTTPS, binds to loopback by default and does not expose a public listener.

The iPhone never sends its ChatGPT plan credentials. Phone model steps pause when the phone cannot answer. For expressly reviewed host model steps, the runner has an optional local adapter boundary for the user's separate [Sign in with ChatGPT](https://developers.openai.com/siwc/token-sharing-open-source/self-hosted-vms) registration, with its own `ext_agent_host_id` and express background consent naming the host under [Terms §3.1](https://openai.com/policies/sign-in-with-chatgpt-terms/). Missing, expired or rejected host sign-in and missing consent leave work paused; there is no developer-funded fallback. OpenAI does not yet offer host-specific usage attribution or per-host revocation for the documented VM transfer path. Blot does not transfer the iPhone session or ship a host OAuth/model adapter in this foundation. The app is not wired to the runner.

## Evidence for contributors

For each live integration, record the tested version, platform, authorization method, result and remaining limitations. Exercise revocation, two accounts, malicious tool output, duplicate callbacks, network loss and usage limits. Keep account identifiers and private evidence out of public reports. Follow the [tour guide](docs/tours.md) for visual milestones.
