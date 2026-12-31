# Provider compatibility

Reviewed 2026-12-31. This page distinguishes an available interface from evidence of a successful run in Blot.

## ChatGPT plan

The [OpenAI discovery document](https://auth.openai.com/.well-known/openid-configuration) returned the issuer, authorization, token and revocation endpoints and RS256 signing algorithm used in Blot. The listed [public keys](https://auth.openai.com/.well-known/jwks.json) were RSA signing keys. Blot verifies the signature before reading identity claims. Following [OpenID Connect ID token validation](https://openid.net/specs/openid-connect-core-1_0.html#IDTokenValidation), it accepts only the issued client as audience, as either a string or a single-element array. An authorized party claim, when present, must also match that client.

The offline session test generates a temporary key with the system OpenSSL command and issues local test tokens bound to fresh sign-in attempts. Its key response stays inside the test process. On macOS the test uses the app’s Security framework verifier. Linux checks the same encoded public key and signed bytes using OpenSSL. Neither test uses OpenAI credentials, verifies login in Safari or exercises Keychain storage.

The [open-source sign-in guide](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) documents a dynamic public client with a host ID. The browser response must return to the registered 127.0.0.1 path. This requires [testing on iPhone](device-checks.md). Each saved registration has a dedicated Keychain record, local workspace and account number. A real two-account walkthrough is still required.

The [plan preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) requires stateless streaming requests with explicit input history. Blot uses the account-specific [catalog and Responses route](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). The [namespace function](https://developers.openai.com/api/docs/guides/function-calling) is restricted to an empty-argument UTC clock. One local tool call may lead to one more inference request. Hosted MCP, tool search, code execution, speech and background mode are absent. See [grant and availability errors](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery).

Blot follows the [account session guide](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions). Concurrent workers share one renewal per registration. Sign-out disables access and holds only the refresh token for revocation in Keychain. A concurrent refresh hands its replacement directly to revocation. After up to two retries for network or server failures, the local token is removed. An interrupted sign-out resumes when that registration is opened. If revocation remains unconfirmed, disconnect Blot in ChatGPT Settings. History stays on this iPhone.

If the connection breaks after the HTTP status arrives, Blot retains that status even when it cannot read the entire error body. It marks the body as truncated. A disconnected stream keeps its partial text without authorizing a tool. Check [OpenAI error handling](https://developers.openai.com/api/docs/guides/error-codes) and the [plan-specific recovery rules](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery). A server error can offer a manual retry review. A response with `x-should-retry: false` suppresses retry for that attempt. No automatic inference retry or stream resumption occurs.

After an unconfirmed identity rejection, **Check access** reads the account catalog. **Sign in again** starts an explicit browser flow using the saved registration, fresh state, nonce and PKCE values. The original subject and client must still match. Only a usable model list after a plan grant lifts the access pause. Neither a renewed session nor a model listing proves remaining usage. Usage pauses still require explicit resumption.

The remaining gate is a physical-device walkthrough from authorization to a streamed, interrupted and resumed conversation, including refresh and revocation. Runtime model availability, namespace round trips and usage limits have not been verified with a subscription.

## Finishing an open response on this iPhone

The [plan preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) excludes the Responses `background` field. Blot omits it. A separate [UIKit execution extension](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time) can give an app a short opportunity to finish an existing network task. Time is discretionary and ends on expiration. It cannot relaunch Blot, resume after termination or run a routine.

The [private continuation check](device-checks.md#finish-one-open-response) is available only with an explicit launch argument on a simulator or Debug build. It covers one acknowledged response in one thread, excludes hosted web search and does not allow another model round. A background transition pauses the other tasks. Normal builds retain foreground-only behavior. Physical device timing, expiration, lock and recovery remain unverified.

## Web search in the private simulator

The [plan preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) makes web search subject to model, account and workspace support. The [Responses web search guide](https://developers.openai.com/api/docs/guides/tools-web-search) describes the tool and linked annotations. This gives OpenAI control of retrieval for one question. It grants no computer or browser session to Blot.

The [private check](device-checks.md) requires a completed search action and usable inline HTTPS citations in the final response. Only the final cited result is displayed. Missing evidence or a capability error ends the attempt without fallback. Verify Unicode scalar offsets against a live response before enabling this on phones.

## An isolated computer and browser for a worker

A [private Simulator check](../Host/README.md#delegate-from-a-private-iphone-simulator) shares the local transport with the Swift integration executable. A short-lived grant allows one public page on the operator’s Mac. Reconnection to an existing reservation excludes submission. This route is compiled out on physical iPhones.

The iPhone app does not yet provision a computer or open websites for a worker. A [developer-only local host](../Host/README.md) can render approved public HTML snapshots in separate, detached Chromium containers. It has no connection to an AI account or iPhone. The Safari sheet used for ChatGPT sign-in is exclusively for the person signing in.

| Route | Verified interface | What remains |
| --- | --- | --- |
| ChatGPT plan on iPhone | The [open-source preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) permits client-supplied function and custom tools. Native computer use, Code Interpreter and background requests are excluded. | The phone can coordinate permitted tools while active. A durable worker needs an execution host that can continue independently. |
| Optional paired Mac | A proposal for user-owned compute. The [session guide](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) describes host-specific registration and protected runtime storage. | Verify authorization on the Mac itself, pairing, execution isolation, remote controls and recovery before offering it. Never copy the phone’s credentials into the worker. |
| OpenAI Agents API | [OpenAI-hosted sandboxes](https://developers.openai.com/api/docs/guides/agents-api/environments/openai-hosted) provide Linux workspaces with container and model charges. [Computer use](https://developers.openai.com/api/docs/guides/agents-api/tools/computer-use) provides a hosted browser with per-origin approval. | Requires separate API authorization and funding. Neither capability has been exercised in Blot. A ChatGPT grant cannot silently switch to this route. |

For a first end-to-end test, give one worker an isolated workspace and a fresh browser profile. Ask it to check a public page and return a dated source link. Show the execution location and permissions before starting. Require approval for new website origins. Verify a second worker cannot read the first worker’s files or cookies. Disconnect the phone, reconnect to the same job and check its actual status before retrying. Stop the worker and verify cleanup. Keep private sign-in and consequential actions disabled until exclusive human control, sensitive-input protection and exact action review are proven.

## Public GitHub history

The client uses [List commits](https://docs.github.com/en/rest/commits/commits#list-commits) with a fixed HTTPS origin, default branch, ISO 8601 UTC bounds and up to two pages of 20. No cookies, automatic redirects, OAuth scopes, registration, refresh or provider tokens. Requesting the source grants a single public read for the message. No identity is inferred from the local Git checkout or ChatGPT. A Linux run returned matching public project evidence. iOS plus model synthesis is unverified.

Blot checks GitHub’s [pagination links](https://docs.github.com/en/rest/using-the-rest-api/using-pagination-in-the-rest-api) for a next page, building every request locally. A repeated full SHA within a read can indicate that pages shifted. Blot shows one copy and marks the read partial. A full second page also stays partial. These checks cannot detect every change to a moving default branch.

The optional [associated pull requests](https://docs.github.com/en/rest/commits/commits#list-pull-requests-associated-with-a-commit) check uses the selected commit’s full SHA on the same fixed origin. A single page contains at most ten entries. Additional pages and failed checks have explicit partial coverage. The anonymous adapter verified both an empty association in Blot and [Swift PR 95757](https://github.com/swiftlang/swift/pull/95757).

## Public OpenAI Docs

The [official documentation service](https://developers.openai.com/learn/docs-mcp) is a public, read-only [Streamable HTTP](https://modelcontextprotocol.io/specification/2025-11-25/basic/transports) MCP endpoint. Blot contacts `https://developers.openai.com/mcp` directly without a ChatGPT account, model request, cookies or redirects. Each explicit read [negotiates](https://modelcontextprotocol.io/specification/2025-11-25/basic/lifecycle) version 2025-11-25, checks the server identity and tools capability, and inspects up to five pages of tool definitions. Blot accepts only the expected input fields of `search_openai_docs` and `fetch_openai_doc`. The server receives no authority to call back into Blot. Session-bearing replies, unknown endpoints, unsolicited messages, mismatched response IDs and tool errors fail closed.

This adapter handles the server’s single JSON or event-stream reply per call. It fetches no search results automatically. The picker deduplicates up to ten hits by documentation page and permits only HTTPS pages on developers.openai.com, platform.openai.com and learn.chatgpt.com. Blot rejects envelopes over 4 MiB and shows up to 8,000 Unicode scalars from a page. The preview flags truncation. See the [device walkthrough](device-checks.md). This client implements the limited public service directly with Foundation. Authenticated servers, tool caching, custom endpoints and model-initiated MCP requests remain outside this integration.

## Private GitHub and MCP

[GitHub’s remote server](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md) advertises a read-only repository toolset at `https://api.githubcopilot.com/mcp/x/repos/readonly`. A read-only toolset is only one boundary. Blot still needs appropriate service authorization and an account-specific channel binding.

[Swift SDK 1.0.0](https://github.com/modelcontextprotocol/swift-sdk/blob/1.0.0/Package.swift) declares Swift tools 6.2.3 and iOS 18.0. Blot targets iOS 26 and later with Xcode 26 or newer. The deployment target now permits this SDK. Verify the minimum Swift toolchain before adding it. The upstream SDK includes Streamable HTTP and [OAuth support](https://github.com/modelcontextprotocol/swift-sdk/tree/179db3e62ccac50421e681dd2c3a91f0f83d9cc1/Sources/MCP/Base/Authorization). Review [Apache and MIT notices](https://github.com/modelcontextprotocol/swift-sdk/blob/179db3e62ccac50421e681dd2c3a91f0f83d9cc1/LICENSE) for any version incorporated. No SDK code is included here.

GitHub’s [OAuth app web exchange](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps) documents a client secret. A device flow requires an enabled registration and a client ID. No Blot registration was supplied. Never use an unrelated tool’s registration. Before enabling private reads, verify repository restrictions, denial, two identities, rotation, upstream disconnect and organization policies. Do not give a general OAuth app broad private access just to inspect one project.

## Apple Calendar

For a new event, Blot uses Apple’s [system editor without calendar access](https://developer.apple.com/videos/play/wwdc2023/10052/) and the [editor delegate](https://developer.apple.com/documentation/eventkitui/ekeventeditviewdelegate). The user chooses the destination and approves in the system UI. Blot has no direct event write tool. A local pending record precedes presentation. A confirmed save, explicit cancellation or manual check resolves it. There is no provider object identifier, automatic reconciliation or ongoing synchronization. This path still needs [native testing](device-checks.md#review-in-calendar).

A one-time import uses [EventKit calendar access](https://developer.apple.com/documentation/eventkit/accessing-calendar-using-eventkit-and-eventkitui) and the [full-access usage description](https://developer.apple.com/documentation/bundleresources/information-property-list/nscalendarsfullaccessusagedescription). EventKit offers no read-only event authorization. Blot requests full access only after disclosure and a tap. A dedicated actor performs [synchronous event reads](https://developer.apple.com/documentation/eventkit/ekeventstore/events%28matching%3A%29) for one explicitly selected calendar. [Calendar changes](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/ekeventstorechanged) invalidate the preview. Import uses no provider tokens, web service, calendar mutation or background refresh. Native access, denial and revocation remain device checks.
