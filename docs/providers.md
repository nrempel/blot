# Provider compatibility

Reviewed 2026-12-31. This page distinguishes an available interface from evidence of a successful run in Blot.

## ChatGPT plan

The [OpenAI discovery document](https://auth.openai.com/.well-known/openid-configuration) returned the issuer, endpoints and RS256 signing algorithm used in Account.swift. The [open-source sign-in guide](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) documents a dynamic public client with a host ID. The browser response must return to the registered 127.0.0.1 path. This requires [testing on iPhone](device-checks.md). Each saved registration has a dedicated Keychain record, local workspace and account number. A real two-account walkthrough is still required.

The [plan preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) requires stateless streaming requests with explicit input history. Blot uses the account-specific [catalog and Responses route](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). The [namespace function](https://developers.openai.com/api/docs/guides/function-calling) is restricted to an empty-argument UTC clock. One local tool call may lead to one more inference request. Hosted MCP, tool search, code execution, speech and background mode are absent. See [grant and availability errors](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery).

Blot follows the [account session guide](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions). Concurrent workers share one renewal per registration. Sign-out disables access and holds only the refresh token for revocation in Keychain. A concurrent refresh hands its replacement directly to revocation. After up to two retries for network or server failures, the local token is removed. An interrupted sign-out resumes when that registration is opened. If revocation remains unconfirmed, disconnect Blot in ChatGPT Settings. History stays on this iPhone.

The remaining gate is a physical-device walkthrough from authorization to a streamed, interrupted and resumed conversation, including refresh and revocation. Runtime model availability, namespace round trips and usage limits have not been verified with a subscription.

## Public GitHub history

The client uses [List commits](https://docs.github.com/en/rest/commits/commits#list-commits) with a fixed HTTPS origin, default branch, ISO 8601 UTC bounds and up to two pages of 20. No cookies, automatic redirects, OAuth scopes, registration, refresh or provider tokens. Requesting the source grants a single public read for the message. No identity is inferred from the local Git checkout or ChatGPT. A Linux run returned matching public project evidence. iOS plus model synthesis is unverified.

The optional [associated pull requests](https://docs.github.com/en/rest/commits/commits#list-pull-requests-associated-with-a-commit) check uses the selected commit’s full SHA on the same fixed origin. A single page contains at most ten entries. Additional pages and failed checks have explicit partial coverage. The anonymous adapter verified both an empty association in Blot and [Swift PR 95757](https://github.com/swiftlang/swift/pull/95757).

## Private GitHub and MCP

[GitHub’s remote server](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md) advertises a read-only repository toolset at `https://api.githubcopilot.com/mcp/x/repos/readonly`. A read-only toolset is only one boundary. Blot still needs appropriate service authorization and an account-specific channel binding.

[Swift SDK 1.0.0](https://github.com/modelcontextprotocol/swift-sdk/blob/1.0.0/Package.swift) declares Swift tools 6.2.3 and iOS 18.0. Blot targets iOS 26 and later with Xcode 26 or newer. The deployment target now permits this SDK. Verify the minimum Swift toolchain before adding it. The upstream SDK includes Streamable HTTP and [OAuth support](https://github.com/modelcontextprotocol/swift-sdk/tree/179db3e62ccac50421e681dd2c3a91f0f83d9cc1/Sources/MCP/Base/Authorization). Review [Apache and MIT notices](https://github.com/modelcontextprotocol/swift-sdk/blob/179db3e62ccac50421e681dd2c3a91f0f83d9cc1/LICENSE) for any version incorporated. No SDK code is included here.

GitHub’s [OAuth app web exchange](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps) documents a client secret. A device flow requires an enabled registration and a client ID. No Blot registration was supplied. Never use an unrelated tool’s registration. Before enabling private reads, verify repository restrictions, denial, two identities, rotation, upstream disconnect and organization policies. Do not give a general OAuth app broad private access just to inspect one project.

## Apple Calendar

A one-time import uses [EventKit calendar access](https://developer.apple.com/documentation/eventkit/accessing-calendar-using-eventkit-and-eventkitui) and the [full-access usage description](https://developer.apple.com/documentation/bundleresources/information-property-list/nscalendarsfullaccessusagedescription). EventKit offers no read-only event authorization. Blot requests full access only after disclosure and a tap. A dedicated actor performs [synchronous event reads](https://developer.apple.com/documentation/eventkit/ekeventstore/events%28matching%3A%29) for one explicitly selected calendar. [Calendar changes](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/ekeventstorechanged) invalidate the preview. No provider tokens, web service, calendar mutation or background refresh. Native access, denial and revocation remain device checks.
