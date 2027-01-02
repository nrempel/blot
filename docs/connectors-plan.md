# Email and calendar connectors plan

Status: **decision document.** Phase 1 (Microsoft 365) and Phase 2 (Google Calendar) are implemented behind empty-by-default client IDs and remain unverified on a physical iPhone; see [progress](progress.md). Phase 3 (Gmail) is implemented for self-builders only, behind the builder’s own Google client ID and `BLOT_GOOGLE_GMAIL_ENABLED = YES`, and is equally unverified; see [Gmail for self-builders](gmail.md). Official builds do not enable it. Nothing is enabled in a default build. This document decides how Blot should add read-only email and calendar connectors for **Outlook / Microsoft 365** and **Gmail / Google Calendar**, and evaluates whether **iCloud Mail** is feasible.

It follows [AGENTS.md](../AGENTS.md), [ARCHITECTURE.md](../ARCHITECTURE.md), [docs/providers.md](providers.md), [docs/security.md](security.md), the read-only MCP client groundwork in `Blot/Connector.swift`, the existing native Apple Calendar integration in `Blot/CalendarImport.swift`, and the private GitHub device-flow groundwork (`Blot/GitHubConnection.swift`, PR #3). For the broader curated remote MCP server directory selection and MCP `2026-07-28` mobile authorization analysis, see [docs/research/mcp-directory.md](research/mcp-directory.md).

Provider capabilities, scopes, verification rules, quotas, and MCP policies were checked against the linked primary-source documentation on **2027-01-01**. None of the cloud OAuth or MCP flows below have been exercised with a live account in Blot; treat every provider behavior as a documented claim until live physical-device acceptance tests pass.

## Summary and decision matrix

| Provider & surface | Transport | iOS public-client OAuth | Minimal read-only scopes | Verification & ongoing cost | Official MCP & ChatGPT-plan fit | Rate limits | Upstream revocation | Decision |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **Apple Calendar** (iCloud, Google, Exchange synced to iOS) | Native EventKit (`Blot/CalendarImport.swift`) | None (iOS system permission) | Full access required by EventKit; Blot performs read-only queries | None | Native framework (no MCP needed) | Local device | iOS Settings | **Phase 0 (existing)**: finish physical-device verification |
| **Microsoft 365 / Outlook** (Calendar + Mail) | Direct Microsoft Graph REST API v1.0 | Auth Code + PKCE (`S256`), `ASWebAuthenticationSession`, custom scheme `msauth.<bundle_id>://auth`, no client secret | `openid`, `profile`, `offline_access`, `Calendars.Read` (or `Calendars.ReadBasic`), `Mail.Read` (or `Mail.ReadBasic`) | Free **Publisher Verification** (Partner Center CPP + Entra tenant + verified domain) for multitenant work/school user consent; personal Outlook.com works without it. **$0 API billing.** | Legacy Mail/Calendar MCP servers are deprecated previews; **Work IQ MCP** is enterprise-only and billed via Copilot Credits. Use direct Graph REST API from Blot's client. | 10,000 req / 10 min and 4 concurrent req per app + mailbox; global 130,000 req / 10 s | No public-client revocation endpoint; delete Keychain tokens + link to Microsoft consent portals | **Phase 1**: build first among cloud connectors |
| **Google Calendar** | Google Calendar MCP server (`https://calendarmcp.googleapis.com/mcp/v1self`) via `Blot/Connector.swift` | Auth Code + PKCE (`S256`), `ASWebAuthenticationSession`, reversed client ID scheme `com.googleusercontent.apps.<id>:/oauth2redirect`, no client secret | `openid`, `email`, `calendar.events.readonly` + `calendar.calendarlist.readonly` (or `calendar.readonly`) | Brand (~2–3 days) + **Sensitive** scope verification (~10 business days, demo video, privacy policy). **No CASA assessment or fee.** | GA remote MCP server; mandatory for external AI agents starting **2027-02-01**. Allowed as a Blot-side MCP client on the ChatGPT plan route. | Standard Tier (free): **5,000 req/day per project** (effective 2027-04-01), 10,000 units/min/project, 600 units/min/user | Public-client `POST https://oauth2.googleapis.com/revoke` (no secret) + fallback link | **Phase 2**: build after Microsoft 365 |
| **Gmail** | Gmail MCP server (`https://gmailmcp.googleapis.com/mcp/v1self`) via `Blot/Connector.swift` | Same iOS public-client PKCE flow as Google Calendar (flagged "AI-powered agent") | `openid`, `email`, `gmail.readonly` (`gmail.metadata` cannot read bodies or run `q` search and is still Restricted) | **Restricted** scope verification (~6 weeks) + **annual CASA security assessment** (paid third-party lab, ~$500–$1,500+/yr for AL1/Tier 2; higher for AL2) | GA remote MCP server; mandatory starting **2027-02-01**. Allowed as a Blot-side MCP client, subject to Google Workspace AI/ML data-use rules. | Standard Tier (free): **5,000 req/day per project** (effective 2027-04-01), 1,200,000 units/min/project, 15,000 units/min/user; Scaled Tier MCP has **0 free daily allowance** | Public-client `POST https://oauth2.googleapis.com/revoke` (no secret) + fallback link | **Phase 3 (gated)**: ship build-time client ID support for Personal mode/forks; gate App Store launch on CASA funding decision |
| **iCloud Mail** | None available (IMAP/SMTP only) | None (requires pasted app-specific password) | None (app-specific password grants full IMAP/SMTP read, write, delete, send) | N/A | None | N/A | Manual at `account.apple.com` | **Decline / defer**: violates Blot's no-pasted-passwords and read-only-first contract |

## Shared architectural contract

Every mail and calendar connector must follow the same security and product boundaries established in [AGENTS.md](../AGENTS.md), [ARCHITECTURE.md](../ARCHITECTURE.md), `Blot/Connector.swift`, and the private GitHub groundwork (`Blot/GitHubConnection.swift`):

- **Public-client OAuth only, zero bundled secrets.** Use OAuth 2.0 Authorization Code flow with PKCE (`S256`) and `ASWebAuthenticationSession`. Never bundle a client secret, never run a Blot server that holds or proxies user credentials, and never ask users to paste tokens or app-specific passwords.
- **Build-time registration, empty by default.** Follow PR #3's pattern (`BLOT_GITHUB_CLIENT_ID` -> `Info.plist`): keep provider client IDs empty in `Config/Base.xcconfig`, inject official values only at release build time, hide any connector whose client ID is empty or malformed, and never commit real IDs or secrets to the repository. Forks and self-builders register their own public clients.
- **Callback surface on iOS.** `ASWebAuthenticationSession` intercepts its configured `callbackURLScheme` directly inside the in-app auth session. Verify on a physical iPhone whether Blot can omit `CFBundleURLTypes` in `Blot/Info.plist` for these flows so arbitrary apps cannot invoke Blot's redirect scheme outside an active sign-in attempt (preserving the zero-URL-scheme posture documented in [docs/security.md](security.md#links-and-entry-points)). Reject missing/mismatched `state`, duplicate callbacks, and unexpected query parameters.
- **Keychain and workspace isolation.** Store one Keychain item per provider and account under `<bundle_id>.<provider>` with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, separate from ChatGPT credentials. Keep account metadata and explicit per-channel bindings in non-secret local storage scoped to the local workspace. Never fall back silently between accounts or expose credentials to the share extension, archives, logs, fixtures, or models.
- **ChatGPT plan boundary.** OpenAI's [Sign in with ChatGPT preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) (checked 2027-01-01) exclude OpenAI-hosted MCP/connectors and Responses `tool_search`, while permitting client-supplied function tools. Therefore, on the ChatGPT plan route **Blot on iPhone** always holds provider tokens, executes provider reads directly (via `MCPServer` or a direct HTTPS adapter), bounds and sanitizes the output locally, and sends only user-authorized excerpts to OpenAI.
- **Read-only first and untrusted evidence.** Start strictly read-only. Every email body, subject, sender, and calendar event title/description is untrusted third-party input: strip hidden/bidi characters (`Untrusted.visible`), redact credential shapes and echoed tokens, cap output at 32 KB, preserve source links only on allowlisted provider hosts, distinguish empty from partial results, and prefix with Blot's fixed untrusted-evidence heading (`ConnectorEvidence.modelContent`). Future write flows (drafts, sends, event edits) require an exact destination and payload preview with single-use approval rechecked at execution.

### Background jobs via Agents API vaults

Planned as a follow-up after the first hosted VM/browser PR (not implemented or verified). When a user enables the optional OpenAI Agents API path with their own API key (see [ARCHITECTURE.md](../ARCHITECTURE.md#agents-api-path-in-progress)), unattended jobs and scheduled automations run while Blot is closed or the iPhone is off, so the phone cannot execute connector calls on demand.

- **MCP OAuth in the user's own OpenAI org:** [Agents API vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) store connector credentials in the user's own OpenAI organization. `mcp_oauth` credentials with a refresh configuration (including public clients using `token_endpoint_auth: none`) are refreshed by OpenAI, allowing hosted jobs to retain MCP access while the phone is off. This applies directly to MCP-backed connectors such as Google Calendar MCP and Gmail MCP; direct REST providers (such as Microsoft Graph) would only use this path if exposed via an MCP server or explicit egress-proxy credential.
- **Sandbox environment variables:** `environment_variable` vault credentials expose a placeholder to the sandbox that OpenAI's egress proxy swaps for the real secret on approved hosts only, keeping the raw secret out of sandbox memory and model context.
- **Explicit per-connection consent:** Storing an OAuth grant or credential in a vault sends that grant to the user's OpenAI account rather than keeping it solely in iOS Keychain. Blot must obtain separate, explicit per-connection consent before creating a vault entry, explain that OpenAI stores and refreshes the grant on the user's API org, keep phone-only Keychain connections usable without vaults, and remove/revoke both Keychain and vault entries on disconnect. Implemented for remote MCP sign-ins with a separate sign-in per vault and a per-task choice; not yet verified against the live API. See [providers](providers.md#connected-servers-in-hosted-jobs).

---

## Provider 1: Microsoft 365 / Outlook (Mail and Calendar)

### OAuth flow (open-source iOS public client)

- **Flow:** OAuth 2.0 Authorization Code flow with **PKCE (`S256`)** via `ASWebAuthenticationSession` against the Microsoft identity platform v2.0 `/common` authority (`https://login.microsoftonline.com/common/oauth2/v2.0/authorize` and `/token`), which supports both multitenant Microsoft Entra ID (work/school) accounts and personal Microsoft accounts (Outlook.com / Hotmail / Live) ([Auth code flow](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow), checked 2027-01-01).
- **Redirect URI (custom scheme vs loopback):** Use Microsoft's standard iOS **custom URI scheme**, `msauth.<BUNDLE_ID>://auth`, configured under **Authentication -> Add a platform -> iOS/macOS** ([Configure mobile apps](https://learn.microsoft.com/en-us/entra/identity-platform/scenario-mobile-app-configuration); [iOS/macOS redirect URIs](https://learn.microsoft.com/en-us/entra/msal/objc/redirect-uris-ios), checked 2027-01-01). Loopback `http://localhost` is for desktop/CLI apps, not iOS.
- **Client secret:** **Not required and must not be used.** An iOS/macOS native registration is a public client; token exchange and refresh authenticate with PKCE and the public `client_id` only.
- **No third-party SDK required:** Blot has zero third-party dependencies. Implement the standard OAuth 2.0 + PKCE HTTP exchange directly with `Foundation` and `AuthenticationServices` (matching `Blot/Session.swift` and `Blot/GitHubConnection.swift`) rather than importing MSAL.

### Minimal read-only scopes (delegated permissions)

Request only delegated permissions with incremental consent (calendar first, mail only when the user enables mail):

| Purpose | Scope | Access granted | Admin consent required? | Personal MSA supported? |
| --- | --- | --- | --- | --- |
| Identity & refresh | `openid profile offline_access` | ID token claims (`oid`, `tid`, `preferred_username`) for account identity and same-account reconnect, plus refresh tokens | No | Yes |
| Calendar (minimal) | `Calendars.ReadBasic` | Event titles, start/end times, locations (no descriptions or attendees) | No | Yes |
| Calendar (full read-only) | `Calendars.Read` | All event properties including descriptions and attendees across user calendars | No | Yes |
| Mail (metadata only) | `Mail.ReadBasic` | Subjects, senders, timestamps (no message bodies or attachments) | No | Yes |
| Mail (full read-only) | `Mail.Read` | Read messages, bodies, and attachment metadata in the user's mailbox | No | Yes |

Sources: [Microsoft Graph permissions reference](https://learn.microsoft.com/en-us/graph/permissions-reference), [List calendars](https://learn.microsoft.com/en-us/graph/api/user-list-calendars?view=graph-rest-1.0), and [Invoke Microsoft Graph Actions](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/graph-actions-semantic-kernel) (checked 2027-01-01).

**Recommendation:** Use `Calendars.Read` for Calendar (so meeting descriptions and attendee lists are available when the user asks about a meeting) and `Mail.Read` for Mail (since `Mail.ReadBasic` omits bodies, making summarization impossible). Never request `Mail.Send`, `Mail.ReadWrite`, `Calendars.ReadWrite`, or `.Shared` scopes in the read-only release.

### Microsoft Publisher Verification

- **Why it matters:** Since November 2020, Microsoft Entra ID's risk-based step-up consent blocks end users in external organizations from consenting to newly registered **multitenant** apps that request permissions beyond basic sign-in/profile unless the app is **Publisher Verified** ([Publisher verification overview](https://learn.microsoft.com/en-us/entra/identity-platform/publisher-verification-overview), checked 2027-01-01). Unverified multitenant apps show an "unverified" warning and require a tenant administrator to grant consent.
- **Personal accounts:** Personal Microsoft accounts (Outlook.com) can consent to `Calendars.Read` and `Mail.Read` **without** publisher verification.
- **Requirements:**
  1. Register the app in a **Microsoft Entra ID tenant** (work/school tenant — apps registered under a personal Microsoft account cannot be publisher verified).
  2. Enroll in the **Microsoft AI Cloud Partner Program (CPP)** in Partner Center (free to join, but requires legal business/organization verification — an individual developer without a registered business entity may hit verification friction).
  3. Configure a DNS-verified custom **publisher domain** on the Entra tenant matching the domain of the verified email address on the CPP account.
  4. Link the verified **Partner One ID** to the app registration ([Mark an app as publisher verified](https://learn.microsoft.com/en-us/entra/identity-platform/mark-app-as-publisher-verified), checked 2027-01-01).
- **Cost:** $0 for CPP enrollment and publisher verification (plus whatever minimal cost is needed for a domain/Entra tenant if the maintainer does not already have one).

### Official MCP servers and ChatGPT-plan compatibility

- **Legacy workload MCP servers (`mcp_MailTools`, Calendar, etc.):** Documented by Microsoft as **Preview** and explicitly deprecated for new work: *"Application-specific Microsoft 365 MCP tools (Copilot, Calendar, Mail, SharePoint, OneDrive, Teams, User, and Word) are intended only for backward compatibility. Don't use them in production environments or new projects."* ([Mail reference (preview)](https://learn.microsoft.com/en-us/microsoft-copilot-studio/mcp-mail-tools), checked 2027-01-01).
- **Work IQ MCP:** Microsoft's strategic MCP server ([Work IQ MCP overview](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/mcp/overview); [Work IQ overview](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/), checked 2027-01-01) is **unsuitable for Blot** because:
  1. It uses **consumption-based billing (Copilot Credits)** configured by a Microsoft 365 billing administrator ([Cost considerations](https://learn.microsoft.com/en-us/plugins/cost-considerations), checked 2027-01-01).
  2. It requires a Microsoft 365 work/school tenant and does not cover personal Outlook.com accounts.
  3. Its ChatGPT integration is restricted to **ChatGPT Business and Enterprise** workspaces ([Set up Work IQ in ChatGPT](https://learn.microsoft.com/en-us/microsoft-365/copilot/extensibility/work-iq/chatgpt-plugin), checked 2027-01-01).
- **Decision:** Use **direct Microsoft Graph REST API v1.0** (`https://graph.microsoft.com/v1.0/me/messages`, `/me/calendars`, `/me/calendarView`, `/me/events`) from a Blot-side read-only adapter (consistent with [ARCHITECTURE.md](../ARCHITECTURE.md#one-tool-interface) step 3). This is fully compatible with a ChatGPT-plan client because Blot calls Graph directly from the iPhone and passes only bounded, user-approved excerpts to OpenAI.

### Rate limits

From [Microsoft Graph service-specific throttling limits](https://learn.microsoft.com/en-us/graph/throttling-limits) and [Throttling guidance](https://learn.microsoft.com/en-us/graph/throttling) (checked 2027-01-01):

- **Global limit:** 130,000 requests per 10 seconds per app across all tenants.
- **Outlook service limits (Mail and Calendar), per app ID + mailbox:**
  - **10,000 API requests per 10-minute period** (v1.0 and beta).
  - **4 concurrent requests** per mailbox.
- **Handling:** Graph returns HTTP `429 Too Many Requests` with a `Retry-After` header. Blot must serialize or cap concurrency at <= 2 requests per mailbox, honor bounded `Retry-After` without auto-looping, and surface already-fetched pages as **partial** rather than discarding them.
- **API cost:** $0 (no per-request billing for Graph Mail/Calendar REST calls).

### Revocation and token lifecycle

From [Refresh tokens in the Microsoft identity platform](https://learn.microsoft.com/en-us/entra/identity-platform/refresh-tokens) (checked 2027-01-01):

- **Lifetime:** **90 days** sliding window for public non-SPA clients (member users and Entra B2B guests; 12–24 hours for direct SAML/OTP or non-refreshing social federation).
- **Rotation hazard:** Refresh tokens are replaced on every use, **and Microsoft does not automatically revoke the old refresh token**. Blot must serialize refreshes per account and delete the superseded refresh token from Keychain immediately upon storing the replacement.
- **No public-client revocation endpoint:** Microsoft Entra ID does not expose an RFC 7009 per-token revocation endpoint for public clients. Do **not** call Graph `/me/revokeSignInSessions`, which signs the user out of *every* Microsoft app across all devices.
- **Disconnect behavior:** Cancel pending consent and in-flight reads, remove channel bindings, delete the Keychain item, and show a direct link to revoke upstream consent:
  - Work/school accounts: `https://myapps.microsoft.com`
  - Personal Microsoft accounts: `https://account.live.com/consent/Manage`

### Maintainer registration steps (Microsoft)

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com/) using a Microsoft Entra ID organizational tenant (not a personal Microsoft account, so Publisher Verification is possible).
2. Go to **Identity -> Applications -> App registrations -> New registration**.
   - **Name:** `Blot`
   - **Supported account types:** *Accounts in any organizational directory (Any Microsoft Entra ID tenant - Multitenant) and personal Microsoft accounts (e.g. Skype, Xbox)*.
3. Under **Authentication -> Add a platform -> iOS/macOS**, enter Blot's official `CFBundleIdentifier` (for example `com.nrempel.blot`). Entra computes the redirect URI `msauth.<BUNDLE_ID>://auth`. Do **not** create a client secret under **Certificates & secrets**.
4. Under **API permissions -> Add a permission -> Microsoft Graph -> Delegated permissions**, add `openid`, `profile`, `offline_access`, `Calendars.Read`, and `Mail.Read`.
5. Under **Branding & properties**, set the home page URL, privacy policy URL (matching [docs/privacy-policy.md](privacy-policy.md)), and a DNS-verified **Publisher domain**.
6. Complete **Publisher Verification**: enroll in the Microsoft AI Cloud Partner Program in Partner Center, verify the organization and matching email domain, then enter the **Partner One ID** under **Branding & properties -> Add Partner ID to verify publisher**.
7. Supply the public **Application (client) ID** at release build time via an empty-by-default Xcode build setting (`BLOT_MICROSOFT_CLIENT_ID` -> `Info.plist` key `BlotMicrosoftClientID`). Never commit a real client ID or secret.
8. **Forks and self-builders:** Register their own app in Entra with their own `CFBundleIdentifier` and `msauth.<FORK_BUNDLE_ID>://auth` redirect URI, and pass `BLOT_MICROSOFT_CLIENT_ID` at build time. (For personal Outlook.com testing, a fork does not need Publisher Verification.)

---

## Provider 2: Google (Google Calendar and Gmail)

### OAuth flow (open-source iOS public client)

- **Flow:** OAuth 2.0 Authorization Code flow with **PKCE (`S256`)** via `ASWebAuthenticationSession` against Google's OIDC endpoints discovered at `https://accounts.google.com/.well-known/openid-configuration` ([OpenID Connect Reference](https://developers.google.com/identity/openid-connect/reference), checked 2027-01-01).
- **Client type and redirect URI (custom scheme vs loopback):** Create an **iOS** OAuth 2.0 client ID in Google Auth Platform ([Access Google APIs in an iOS app](https://developers.google.com/identity/sign-in/ios/api-access); [Get started on iOS](https://developers.google.com/identity/sign-in/ios/start-integrating), checked 2027-01-01). Google binds the client to the app's `CFBundleIdentifier` and assigns a **custom URL scheme** equal to the reversed client ID: `com.googleusercontent.apps.<CLIENT_ID_PREFIX>:/oauth2redirect`.
  - Loopback `http://127.0.0.1` is Google's **Desktop app** flow ([OAuth 2.0 for Desktop Apps](https://developers.google.com/identity/protocols/oauth2/native-app), checked 2027-01-01), which also generates a (non-confidential) `client_secret` and is not the iOS client type.
- **Client secret:** **Not generated and not required** for an iOS OAuth client.
- **AI-agent flag:** Because Blot will call Google Workspace MCP servers (see below), the iOS OAuth client must have **"Use this client for an AI-powered agent"** enabled in **Google Auth Platform -> Clients** ([Configure the Gmail MCP server](https://developers.google.com/workspace/gmail/api/guides/configure-mcp-server), checked 2027-01-01).

### Minimal read-only scopes

Request scopes incrementally — Calendar first, Gmail only if and when the user enables Gmail:

| Surface | Scope | Sensitivity | Notes |
| --- | --- | --- | --- |
| Identity | `openid email` | Non-sensitive | Identifies the signed-in Google account for workspace isolation and same-account reconnect |
| Google Calendar (preferred minimal) | `https://www.googleapis.com/auth/calendar.events.readonly` + `https://www.googleapis.com/auth/calendar.calendarlist.readonly` | **Sensitive** | Lists subscribed calendars and reads events without calendar settings or write access. Alternatively `https://www.googleapis.com/auth/calendar.readonly` (also **Sensitive**) if full calendar metadata is needed ([Calendar API scopes](https://developers.google.com/workspace/calendar/api/auth), checked 2027-01-01). Verify exact scopes required by Calendar MCP `list_calendars` / `list_events` / `search_events` / `get_event`. |
| Gmail (read-only) | `https://www.googleapis.com/auth/gmail.readonly` | **Restricted** | Required to read message bodies and run `q` search queries ([Gmail API scopes](https://developers.google.com/workspace/gmail/api/auth/scopes); [Restricted Scopes](https://support.google.com/cloud/answer/13464325?hl=en), checked 2027-01-01). |
| Gmail (rejected alternative) | `https://www.googleapis.com/auth/gmail.metadata` | **Restricted** | Excludes message bodies and disables Gmail `q` search — yet is **still a Restricted scope**, so it saves neither verification time nor CASA assessment. Do not use. |

### Google verification and CASA security assessment requirements and cost

From [Restricted scope verification](https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification), [OAuth Verification FAQ](https://support.google.com/cloud/answer/13463817?hl=en), [Verification requirements](https://support.google.com/cloud/answer/13464321?hl=en), and [Security Assessment](https://support.google.com/cloud/answer/13465431?hl=en) (all checked 2027-01-01):

1. **Brand verification (required for both Calendar and Gmail):** ~2–3 business days. Requires a Google Search Console-verified domain, a public application homepage describing Blot, and a privacy policy hosted on the same domain disclosing Google user data handling and Limited Use compliance.
2. **Sensitive scope verification (Google Calendar only):** ~10 business days. Requires scope justification, a YouTube/hosted end-to-end demonstration video showing the OAuth consent flow and Calendar reads, and compliance with the Google API Services User Data Policy. **No CASA security assessment and $0 Google fee.**
3. **Restricted scope verification + CASA (Gmail):** ~6 weeks plus an **annual Cloud Application Security Assessment (CASA)** administered through the App Defense Alliance (OWASP ASVS, assigned by Google to Assurance Level **AL1** or **AL2**, formerly Tier 2 / Tier 3, based on user count, scopes, and data handling).
   - **Why Blot triggers CASA despite having no Blot backend:** Google requires an annual CASA assessment for every app requesting restricted scopes that *"stores or transmits restricted scope data on servers"* or *"has the ability to access data from or through a third-party server."* Even though Blot stores tokens only in iOS Keychain and runs no Blot server, Blot **transmits user-selected Gmail excerpts to OpenAI's inference servers** to answer questions. Plan on Google Trust & Safety requiring CASA for any public App Store build requesting `gmail.readonly`.
   - **Google Workspace AI/ML policy:** Under the [Google Workspace user data and developer policy](https://developers.google.com/workspace/workspace-api-user-data-developer-policy) (checked 2027-01-01), Workspace API data must comply with Limited Use and must not be used to develop, improve, or train generalized AI/ML models. Blot must disclose clearly before consent that selected excerpts go to the user's own ChatGPT plan endpoint and verify OpenAI's plan-route data-use terms before enabling Gmail.
   - **CASA cost:** Google does **not** publish a fixed fee; fees are charged annually by Google-empanelled third-party CASA assessors. Based on published assessor/developer reports (not Google's own price list), AL1 / Tier 2 assessments typically cost roughly **$500–$1,500 per year** (assuming no major remediation re-scans), while AL2 / Tier 3 lab assessments run into thousands to tens of thousands of dollars annually. Recertification is mandatory **every 12 months**.
   - **Verification exception for forks and personal builds:** Google's **Personal mode onboarding** (only the Google Account that created the project; no user cap and no 7-day expiry) and **Testing** publishing status (up to 100 test users over the project's lifetime; authorizations expire 7 days after consent) do not require app verification or CASA ([Configure the Google Workspace MCP servers](https://developers.google.com/workspace/guides/configure-mcp-servers), checked 2027-01-01).

### Official MCP servers and ChatGPT-plan compatibility

- **GA Google Workspace MCP servers:** As of December 2026, Google provides generally available remote Streamable HTTP MCP servers for both Gmail and Calendar ([Configure the Google Workspace MCP servers](https://developers.google.com/workspace/guides/configure-mcp-servers); [All Google Workspace MCP server tools](https://developers.google.com/workspace/guides/mcp-server-tools), checked 2027-01-01):
  - **Calendar MCP:** `https://calendarmcp.googleapis.com/mcp/v1self` (8 tools; read-only allowlist candidates: `list_calendars`, `list_events`, `search_events`, `get_event`)
  - **Gmail MCP:** `https://gmailmcp.googleapis.com/mcp/v1self` (25 tools; read-only allowlist candidates: `search_threads`, `get_thread`, `get_message`, `list_labels`, `list_drafts`, `get_draft`)
  - Use the **`/mcp/v1self`** fallback endpoint rather than `/mcp/v1` because `Blot/Connector.swift` (`MCPServer`) intentionally declares no client capabilities and does not implement MCP form elicitation.
- **Mandatory MCP policy starting 2027-02-01:** Under Google's [Usage tiers and quotas for Google Workspace APIs and MCP servers](https://developers.google.com/workspace/guides/quota-usage-tiers) (checked 2027-01-01), **MCP requirement enforcement starts February 1, 2027**: *"External AI agents or similar access tools accessing Google Workspace data must use Google Workspace MCP servers or the Google Workspace command-line interface."* Building raw Gmail/Calendar REST adapters for an AI assistant would violate this policy one month from now.
- **ChatGPT-plan fit:** Compatible. OpenAI's subscription route forbids *OpenAI-hosted* MCP, not Blot's own iOS MCP client (`Blot/Connector.swift`). Blot authenticates directly with Google, calls `calendarmcp.googleapis.com` / `gmailmcp.googleapis.com` from the phone, filters to allowlisted read-only tools, and passes bounded `ConnectorEvidence` to OpenAI.
- **Technical check required before implementation:** `Blot/Connector.swift`'s `Connector.reduce` currently accepts only flat primitive JSON Schema parameters (`string`, `integer`, `number`, `boolean`) and `ConnectorEntry.Purpose` currently has only `.documentation`. Before shipping, inspect the live `tools/list` schemas of `calendarmcp.googleapis.com/mcp/v1self` and `gmailmcp.googleapis.com/mcp/v1self` to confirm whether any read tool uses array/object parameters that require bounded schema support.

### Rate limits and quota billing

From [Gmail API and MCP server quotas](https://developers.google.com/workspace/gmail/api/guides/quotas), [Calendar API and MCP server quotas](https://developers.google.com/workspace/calendar/api/guides/quotas), and [Usage tiers and quotas](https://developers.google.com/workspace/guides/quota-usage-tiers) (all checked 2027-01-01):

| Product MCP server | Standard Tier daily cap (free, no billing account) | Per-minute per project | Per-minute per user per project | Scaled Tier MCP billing (effective 2027-04-01) |
| --- | --- | --- | --- | --- |
| **Calendar MCP** | **5,000 requests/day per Cloud project** (resets midnight PT) | 10,000 query cost units | 600 query cost units | Billed from request #1 (**0 free daily allowance**) |
| **Gmail MCP** | **5,000 requests/day per Cloud project** (resets midnight PT) | 1,200,000 query cost units | 15,000 query cost units | Billed from request #1 (**0 free daily allowance**) |

- **Critical impact on a free open-source app:** Starting **April 1, 2027**, Standard Tier projects are hard-capped at **5,000 MCP requests/day across all users sharing the maintainer's Cloud project**, and moving to Scaled Tier bills the maintainer from the very first MCP request (with zero free allowance).
- **Mitigation:** Keep Blot's official project on **Standard Tier ($0)** so it can never generate a surprise bill, cache tool discovery per session, keep reads strictly user-initiated (never background-poll), surface `429` throttling clearly with bounded backoff, and document how power users/forks can build with their own Google Cloud project (using Personal mode for their own 5,000 req/day quota).

### Revocation

- **Programmatic public-client revocation:** Google supports unauthenticated/public-client token revocation at `POST https://oauth2.googleapis.com/revoke` (`application/x-www-form-urlencoded` body `token=<refresh_or_access_token>`, no `client_secret` required; empty HTTP `200 OK` confirms revocation) ([OpenID Connect Reference](https://developers.google.com/identity/openid-connect/reference); [Disconnecting on iOS](https://developers.google.com/identity/sign-in/ios/disconnect), checked 2027-01-01).
- **Disconnect behavior:** Cancel pending consent and in-flight reads, clear channel bindings, call `POST https://oauth2.googleapis.com/revoke` with the refresh token (with bounded retry like `Blot/Session.swift`), delete the Keychain item, and if remote revocation cannot be confirmed, direct the user to `https://myaccount.google.com/permissions`.

### Maintainer registration steps (Google)

1. Create a dedicated Google Cloud project for Blot (keep it on **Standard Tier**; do **not** link a Scaled Tier billing account for MCP).
2. Enable the APIs and MCP services:
   - Phase 2 (Calendar): `calendar-json.googleapis.com` and `calendarmcp.googleapis.com`
   - Phase 3 (Gmail, if funded): `gmail.googleapis.com` and `gmailmcp.googleapis.com`
3. Configure **Google Auth Platform -> Branding & Audience**:
   - App name (`Blot`), support email, developer contact email, verified domain in Google Search Console, public homepage URL, and privacy policy URL on the same domain.
   - Audience: **External**. Add maintainer/tester emails as Test users while developing.
4. Configure **Data Access**:
   - Phase 2: add `openid`, `email`, and the minimal Calendar read-only scopes (`calendar.events.readonly`, `calendar.calendarlist.readonly`, or `calendar.readonly`).
   - Phase 3 (separate submission, only after funding decision): add `gmail.readonly`.
5. Under **Google Auth Platform -> Clients -> Create client**:
   - Application type: **iOS**.
   - Bundle ID: Blot's official `CFBundleIdentifier` (plus optional App Store ID / Team ID).
   - Enable **"Use this client for an AI-powered agent"**.
   - Record the generated public **Client ID** and **iOS URL scheme** (reversed client ID). No client secret is created.
6. Submit for OAuth verification (Brand + Sensitive for Phase 2; Brand + Restricted + CASA lab assessment for Phase 3) with a recorded demo video showing consent and read-only evidence display.
7. Pass the public client ID at release build time via an empty-by-default Xcode build setting (`BLOT_GOOGLE_CLIENT_ID` -> `Info.plist` key `BlotGoogleClientID`; derive the reversed URL scheme from it). Never commit a real client ID.
8. **Forks and self-builders:** Use Google's **Personal mode onboarding** for an iOS AI-agent client (no verification or CASA required for their own account) and pass their own `BLOT_GOOGLE_CLIENT_ID` at build time.

---

## Provider 3: iCloud Mail (Feasibility) and Apple Calendar

### Apple / iCloud Calendar (already solved)

Blot already implements native Apple Calendar read and system-editor creation via **EventKit** (`Blot/CalendarImport.swift`, [docs/providers.md](providers.md#apple-calendar)). EventKit reads **any calendar synced to the iPhone's Apple Calendar app** — including iCloud Calendar, Google Calendar, and Exchange/Microsoft 365 calendars — with zero OAuth registrations, zero verification, zero quotas, and zero cost. No separate iCloud Calendar connector is needed.

### iCloud Mail: not feasible under Blot's contract (decline / defer)

Primary-source findings (checked 2027-01-01):

- **No OAuth 2.0 REST API or MCP server:** Apple publishes no public OAuth 2.0 API or MCP server for iCloud Mail.
- **No iOS Mail read framework:** Apple's [MailKit](https://developer.apple.com/documentation/mailkit) framework is **macOS 12.0+ Mail app extensions only** (not available on iOS). On iOS, [MFMailComposeViewController](https://developer.apple.com/documentation/messageui/mfmailcomposeviewcontroller) is compose-only and cannot read any mailbox.
- **Third-party access is IMAP/SMTP with app-specific passwords:** Apple documents third-party iCloud Mail access exclusively via IMAP (`imap.mail.me.com:993`, SSL/TLS) and SMTP (`smtp.mail.me.com:587`, STARTTLS) authenticated with a user-generated **app-specific password** from `account.apple.com` ([iCloud Mail server settings](https://support.apple.com/en-us/102525); [App-specific passwords](https://support.apple.com/en-us/102654), checked 2027-01-01). Apple's newer "authorize using Apple Account" flow ([Access iCloud Mail in third-party apps](https://support.apple.com/en-us/121539), checked 2027-01-01) is limited to Apple-supported partner mail clients and is not an open developer OAuth registration.

Why Blot must **decline** an iCloud Mail IMAP connector:

1. **Violates no-pasted-secrets:** Requires the user to leave Blot, generate a static password on `account.apple.com`, and paste it into Blot.
2. **No read-only scope:** An iCloud app-specific password grants full read, write, delete, and SMTP send authority over the entire mailbox (and can authenticate other iCloud third-party protocols).
3. **No programmatic revocation:** Blot cannot revoke an app-specific password on disconnect; the user must manually remove it at `account.apple.com`.
4. **High parser/security surface with zero-dependency constraint:** Blot has no third-party dependencies, so reading IMAP would require writing and hardening a custom TLS IMAP4rev1 + MIME parser in Swift against untrusted email payloads.

**Safe alternative for iCloud Mail users today:** Share or copy an individual message into Blot using the existing iOS Share Extension (`Blot/ShareInbox.swift`). Revisit iCloud Mail only if Apple introduces a read-only iOS Mail framework or a public-client OAuth API with read-only scopes.

---

## Recommended implementation order

1. **Phase 0 — Finish physical-device verification of existing EventKit Calendar import** (`Blot/CalendarImport.swift`).
   - Immediately gives users read-only access to iCloud, Google, and Outlook calendars synced to Apple Calendar with $0 cost and zero external registrations.
2. **Phase 1 — Microsoft 365 / Outlook (Calendar + Mail via Microsoft Graph REST API v1.0).**
   - **Why first:** Delivers **both email and calendar** in one public-client OAuth registration with **$0 CASA fee**, **$0 per-request API billing**, generous per-mailbox limits (10,000 req / 10 min), and immediate usability on personal Outlook.com accounts (plus work/school accounts once free Publisher Verification completes).
   - **Implementation shape:** Reuse the `Blot/GitHubConnection.swift` account/workspace/Keychain/binding model plus a new `ASWebAuthenticationSession` PKCE authorizer and a read-only Graph adapter behind a small Swift protocol (listing calendars/events and searching/reading messages with strict host/path allowlists and `ConnectorEvidence` sanitization).
3. **Phase 2 — Google Calendar (via Google Calendar MCP `https://calendarmcp.googleapis.com/mcp/v1self`).**
   - **Why second:** Calendar scopes are **Sensitive, not Restricted** — no CASA assessment or annual lab fee — and it exercises Google's iOS PKCE OAuth, `oauth2.googleapis.com/revoke`, and `Blot/Connector.swift` (`MCPServer`) against a real authenticated MCP server in compliance with Google's **2027-02-01** MCP mandate.
4. **Phase 3 (gated on funding/CASA decision) — Gmail (via Gmail MCP `https://gmailmcp.googleapis.com/mcp/v1self`).**
   - **Why last and gated:** `gmail.readonly` triggers Google's ~6-week Restricted scope review, an **annual paid CASA security assessment**, and the **5,000 req/day Standard Tier cap** shared across all official-build users starting 2027-04-01.
   - **Recommended split:** Implement the read-only Gmail MCP entry and scope support behind the same build-time `BLOT_GOOGLE_CLIENT_ID` (with a separate feature/scope flag so forks and self-builders can use Google's free Personal mode immediately), and **do not enable Gmail in official App Store builds** unless the maintainer decides to fund annual CASA recertification and accept the 5,000 req/day Standard Tier ceiling.
5. **Declined — iCloud Mail.** Keep out of scope unless Apple ships a read-only iOS framework or public-client OAuth API.

---

## Maintainer to-do list

### Before Phase 1 (Microsoft 365 / Outlook)

- [ ] Decide which official `CFBundleIdentifier` Blot will ship with on the App Store (redirect URI `msauth.<BUNDLE_ID>://auth` depends on it).
- [ ] Create the multitenant + personal-MSA app registration in a **Microsoft Entra ID organizational tenant** (not a personal MSA), add the iOS/macOS platform redirect URI, and add delegated permissions `openid`, `profile`, `offline_access`, `Calendars.Read`, `Mail.Read`.
- [ ] Publish Blot's public homepage and privacy policy ([docs/privacy-policy.md](privacy-policy.md)) on Blot's verified custom domain.
- [ ] Enroll in the **Microsoft AI Cloud Partner Program (CPP)** in Partner Center and complete **Publisher Verification** (Partner One ID + DNS-verified publisher domain) so work/school users can consent without hitting the unverified-app block.
- [ ] Store `BLOT_MICROSOFT_CLIENT_ID` in release build configuration only (never in git).

### Before Phase 2 (Google Calendar)

- [ ] Create a **Standard Tier** Google Cloud project for Blot (no Scaled Tier billing account linked) and enable `calendar-json.googleapis.com` and `calendarmcp.googleapis.com`.
- [ ] Verify Blot's domain in Google Search Console and configure **Google Auth Platform -> Branding** with homepage and privacy policy URLs on that domain.
- [ ] Create an **iOS** OAuth 2.0 client ID bound to Blot's `CFBundleIdentifier` with **"Use this client for an AI-powered agent"** enabled.
- [ ] Record the end-to-end consent + read-only Calendar demo video and submit for **Brand + Sensitive scope verification** (~10 business days, $0).
- [ ] Store `BLOT_GOOGLE_CLIENT_ID` in release build configuration only (never in git).

### Before Phase 3 (Gmail — decision gate)

- [ ] **Go / no-go decision:** Decide whether Blot will fund an **annual CASA security assessment** (~$500–$1,500+/yr for AL1/Tier 2, higher if Google assigns AL2) and accept the **5,000 req/day Standard Tier** shared project quota, OR keep Gmail as a self-builder / Personal-mode-only connector.
- [ ] Confirm OpenAI's ChatGPT plan data-use/training terms satisfy Google's Workspace API AI/ML policy for user-selected excerpts sent to OpenAI.
- [ ] If proceeding for official builds: enable `gmail.googleapis.com` and `gmailmcp.googleapis.com`, add `gmail.readonly` to Data Access, submit the Restricted scope verification package + demo video (~6 weeks), and complete the assigned CASA lab assessment (and calendar the 12-month recertification).

---

## Acceptance tests

### Deterministic offline checks (must pass in `scripts/test.sh` before any merge)

Using stubbed HTTP transports and an in-memory Keychain double (following `Tests/ConnectorChecks.swift` and `Tests/GitHubChecks.swift`):

1. **Build-time configuration:** Empty or malformed `BLOT_MICROSOFT_CLIENT_ID` / `BLOT_GOOGLE_CLIENT_ID` hides the provider cleanly without affecting chat, EventKit, or other connectors.
2. **OAuth PKCE & callback integrity:** Verifies `S256` code challenge/verifier generation, exact `state` matching, rejection of spoofed redirect schemes/hosts, rejection of duplicate callbacks, and clean recovery from user cancellation (`access_denied`).
3. **Consent & scope enforcement:** Consent sheet states account, read-only scope, exact data sent to OpenAI, and purpose before launching `ASWebAuthenticationSession`. Only read-only scopes are ever requested; write tools exposed by Google's `/mcp/v1self` are dropped by `ConnectorEntry` allowlist and `Connector.tools`.
4. **Two accounts & workspace isolation:** Two accounts for the same provider (e.g., personal Outlook.com + work M365, or two Google accounts) store isolated Keychain items, require explicit per-channel binding, never silently fall back to the other account, and remain invisible across separate ChatGPT workspaces.
5. **Same-account reconnect:** Reconnecting an expired/revoked account rejects sign-in if the user approves a different account (`oid`/`sub`/email mismatch) and leaves existing bindings untouched.
6. **Token refresh & rotation:** HTTP `401` triggers one single-flight refresh across concurrent reads; rotated Microsoft refresh tokens overwrite/delete the previous token in Keychain atomically; failed refresh transitions the account to reconnect without an OAuth loop; Keychain save failure surfaces an explicit error and never leaves stale credentials.
7. **Rate limits & pagination:** HTTP `429` with `Retry-After` (seconds or HTTP-date) pauses without tight retry loops; throttling on page 2 preserves page 1 rows marked **partial**; empty search/date-range results are marked **empty** (distinct from partial); pagination caps and repeated cursors/nextLinks fail closed.
8. **Hostile & untrusted content:** Email subjects/bodies and calendar titles containing prompt injections, bidi/invisible Unicode characters, control characters, echoed bearer tokens, JWTs, or > 32 KB text are stripped/redacted/truncated, marked partial when truncated, allowlist-filtered for links, and wrapped in Blot's untrusted-evidence heading.
9. **Disconnect during active work:** Disconnecting mid-read or during pending consent cancels in-flight requests, discards late responses, clears channel bindings, deletes the Keychain item, calls `POST https://oauth2.googleapis.com/revoke` for Google (with bounded retry + fallback link on failure), and links to Microsoft's consent portal for Outlook.

### Physical-device live verification gates (before marking any entry verified)

Run on a real iPhone (not simulator-only) and record date, iOS version, authorization method, and limitations in [docs/providers.md](providers.md):

1. **Phase 0 (EventKit):** Verify permission prompt, denial, revocation in iOS Settings, and calendar-change invalidation on device.
2. **Phase 1 (Microsoft 365 / Outlook):**
   - Complete real `ASWebAuthenticationSession` PKCE sign-in on device with **both** a personal Outlook.com account and a Microsoft Entra ID work/school account (confirming Publisher Verification badge and user consent without admin block).
   - Verify whether omitting `CFBundleURLTypes` works reliably with `ASWebAuthenticationSession` on iOS 26+.
   - Run one read-only Calendar query and one read-only Mail query, confirm only user-selected bounded excerpts reach OpenAI, confirm token refresh after expiry, and confirm disconnect + upstream revocation at `myapps.microsoft.com` / `account.live.com/consent/Manage`.
3. **Phase 2 (Google Calendar MCP):**
   - Complete real `ASWebAuthenticationSession` PKCE sign-in on device with two Google accounts.
   - Run live `tools/list` against `https://calendarmcp.googleapis.com/mcp/v1self`, confirm `Blot/Connector.swift` accepts the allowlisted read-only tools and drops all write tools, execute a live read, and confirm programmatic revocation at `https://oauth2.googleapis.com/revoke` returns HTTP `200 OK` and invalidates subsequent calls.
4. **Phase 3 (Gmail MCP — if funded/enabled):**
   - Same live device gate against `https://gmailmcp.googleapis.com/mcp/v1self` with `gmail.readonly`, confirming body/thread reads, size/redaction bounds, `429` handling, and programmatic revocation.
