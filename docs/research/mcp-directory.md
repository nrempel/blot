# Curated Remote MCP Directory Research

Status: **research and selection report.** Two entries, Linear (`/readonly`) and Sentry, are now in the bundled list described in [docs/providers.md](../providers.md#reviewed-server-list), still without a verified real sign-in. Nothing else here is implemented or enabled.

This report selects the first **10–20** remote (HTTPS, Streamable HTTP) Model Context Protocol (MCP) servers from official first-party vendors for Blot's in-app curated directory (`ConnectorDirectory` in `Blot/Connector.swift`). It builds on [AGENTS.md](../../AGENTS.md), [ARCHITECTURE.md](../../ARCHITECTURE.md), [docs/providers.md](../providers.md), and [docs/connectors-plan.md](../connectors-plan.md).

**Verification posture (2027-01-01):**
- **Vendor docs:** Endpoints, authentication models, tool families, rate limits, and pricing were verified against each vendor's primary documentation on **2027-01-01**.
- **Unauthenticated live metadata probes:** On **2027-01-01**, unauthenticated HTTP `POST` (MCP `initialize`) and `GET` requests to each server's RFC 9728 (`/.well-known/oauth-protected-resource`) and RFC 8414 (`/.well-known/oauth-authorization-server`) endpoints were run from Linux to check advertised `client_id_metadata_document_supported`, `registration_endpoint`, `code_challenge_methods_supported`, `token_endpoint_auth_methods_supported`, `scopes_supported`, and `revocation_endpoint`.
- **Unverified:** No authenticated OAuth handshake, `ASWebAuthenticationSession` redirect, physical iPhone Keychain flow, token refresh, or authenticated `tools/list` / `tools/call` was executed for any server below (except the anonymous OpenAI Docs baseline already verified in [docs/providers.md](../providers.md#connector-client-and-directory)). Every item where vendor docs omit a specific value (such as MCP-specific rate limits or mobile redirect-URI acceptance) is explicitly marked **Unverified**.

---

## 1. MCP Authorization Specification (`2026-07-28`) — Mobile Client Requirements

The latest revision of the [MCP Authorization specification](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization) (dated `2026-07-28`) defines the transport-level OAuth 2.1 profile that Blot's iOS `ConnectorAuthorizer` must implement for authenticated remote HTTP servers.

### Core normative requirements for an iOS public client

| Requirement | Standard | What Blot (iOS native public client) must do |
| --- | --- | --- |
| **OAuth 2.1 + PKCE (`S256`)** | `draft-ietf-oauth-v2-1-13` | Use Authorization Code flow with PKCE `S256` (mandatory). Never bundle a `client_secret` (`token_endpoint_auth_method: "none"`). Verify `code_challenge_methods_supported` includes `S256` before starting authorization. |
| **Protected Resource Metadata (PRM)** | [RFC 9728](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/authorization-server-discovery) | On HTTP `401`, parse `WWW-Authenticate: Bearer resource_metadata="…"`. If absent, fall back in order to `/.well-known/oauth-protected-resource/<endpoint-path>` then `/.well-known/oauth-protected-resource`. Validate that `resource` matches the target MCP endpoint and that `authorization_servers` are HTTPS. (Partially implemented in `Blot/Connector.swift`.) |
| **Authorization Server (AS) Discovery** | RFC 8414 & OIDC Discovery 1.0 | Must support **both** RFC 8414 and OIDC Discovery. For an issuer with a path (e.g., `https://auth.example.com/tenant1`), probe in order: (1) `/.well-known/oauth-authorization-server/tenant1`, (2) `/.well-known/openid-configuration/tenant1`, (3) `/tenant1/.well-known/openid-configuration`. For pathless issuers, probe `/.well-known/oauth-authorization-server` then `/.well-known/openid-configuration`. Maintain separate credentials/registrations per AS. |
| **Client Registration Priority** | [Client Registration](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration) | Follow priority order: **(1)** Pre-registered client ID (when Blot has one, e.g. Google/GitHub), **(2)** Client ID Metadata Document (CIMD) when AS advertises `client_id_metadata_document_supported: true`, **(3)** Dynamic Client Registration (RFC 7591) fallback when AS advertises `registration_endpoint`, **(4)** manual entry (never required for curated entries). **Note:** DCR is officially **deprecated as of `2026-07-28`** (PR #2858; retained for at least 12 months for backwards compatibility). |
| **Resource Indicators (`resource`)** | [RFC 8707](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization#resource-parameter-implementation) | **MUST** send the `resource` parameter in **both** the authorization request and the token request, set to the canonical URI of the MCP server (lowercase scheme and host, matching RFC 9728 `resource`, no fragment). This binds the issued access token's audience (`aud`) to that single MCP server and prevents token passthrough/replay across servers. |
| **Issuer Validation (`iss`)** | [RFC 9207](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization#authorization-response-validation) | Record the AS `issuer` alongside the per-request PKCE verifier and `state`. On callback (including error callbacks), if `authorization_response_iss_parameter_supported` is `true`, **reject** responses missing `iss`; whenever `iss` is present, compare byte-for-byte (RFC 3986 simple string comparison — no case folding, default-port stripping, or trailing-slash normalization) before exchanging the code or displaying error fields. |
| **Scope Selection & Step-Up** | [Scope Selection Strategy](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization#scope-selection-strategy) | Priority: (1) use `scope` from `WWW-Authenticate` on `401` if present; (2) otherwise use `scopes_supported` from PRM (or omit `scope` if undefined). For Blot's read-only-first contract, intersect with the entry's minimum read-only scopes and never silently escalate to write scopes. |
| **Native Redirect URIs** | RFC 8252 + `ASWebAuthenticationSession` | Use `ASWebAuthenticationSession` (system browser, never an embedded `WKWebView`). Prefer **claimed HTTPS Universal Links** (e.g., `https://blot.example/oauth/callback`) or a **reverse-DNS custom URI scheme** (e.g., `com.nrempel.blot:/oauth/callback`). Loopback (`http://127.0.0.1:<port>/callback`) is awkward on iOS because backgrounding can suspend a local listener, though RFC 8252 §7.3 allows ephemeral ports for `application_type: "native"`. |
| **Token & Audience Hygiene** | [Security Considerations](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/security-considerations) | Never send a token to any host other than the exact MCP endpoint it was issued for; never forward ChatGPT tokens to MCP servers or MCP tokens to OpenAI. Store per-server, per-account tokens in iOS Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). |

### Client ID Metadata Documents (CIMD) & GitHub Pages Hosting

Under `draft-ietf-oauth-client-id-metadata-document-00` and [MCP Client Registration](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/client-registration), an MCP client without a pre-existing relationship with a vendor identifies itself using an **HTTPS URL with a path component** as its `client_id` (for example, `https://blot.example/oauth/client-metadata.json`). The authorization server fetches that JSON document, validates that the document's `client_id` matches its URL byte-for-byte, and checks the request's `redirect_uri` against `redirect_uris`.

Example CIMD JSON for Blot:

```json
{
  "client_id": "https://<blot-domain>/oauth/client-metadata.json",
  "client_name": "Blot",
  "client_uri": "https://<blot-domain>",
  "logo_uri": "https://<blot-domain>/icon.png",
  "redirect_uris": [
    "https://<blot-domain>/oauth/callback",
    "com.nrempel.blot:/oauth/callback"
  ],
  "application_type": "native",
  "grant_types": ["authorization_code", "refresh_token"],
  "response_types": ["code"],
  "token_endpoint_auth_method": "none"
}
```

**Can Blot host its static CIMD JSON on GitHub Pages?**
- **Technically yes — with one critical caveat on domain trust:**
  - GitHub Pages serves static JSON over HTTPS with a path component (e.g., `https://nrempel.github.io/blot/oauth/client-metadata.json`), proper `Content-Type: application/json`, and standard HTTP cache headers, at **$0 cost** and with **zero backend servers** — matching Blot's zero-infrastructure architecture.
  - **Custom domain strongly recommended over `*.github.io`:** The MCP [Security Considerations](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization/security-considerations) explicitly note that authorization servers MAY enforce **domain-based trust policies** (CIMD draft §§6.4, 6.8) and may block or warn on shared hosting suffixes like `github.io` where any user can publish arbitrary metadata. Binding a maintainer-owned custom domain to GitHub Pages (e.g., `https://blotapp.org/oauth/client-metadata.json`) gives Blot a dedicated origin, enables **Universal Links** (`/.well-known/apple-app-site-association` on the same GitHub Pages repo), and avoids shared-subdomain trust penalties.
  - **Forks and self-builders:** Consistent with Blot's open-source build contract, `BLOT_CIMD_URL` should be an overridable build setting (`Config/Base.xcconfig` / `Local.xcconfig`). A fork can publish its own CIMD JSON on its own GitHub Pages site with its own `CFBundleIdentifier` redirect URI and never impersonate official Blot.
  - **Vendor-specific CIMD constraints observed:** Vercel documents that `logo_uri` must be a PNG or JPEG under 100 KB and accepts HTTPS, custom-scheme, or loopback redirect URIs ([Vercel MCP docs](https://vercel.com/docs/agent-resources/vercel-mcp)). Whether every CIMD-advertising server below accepts custom-scheme vs Universal Link redirects from a GitHub Pages URL is **Unverified** until live device testing.

### Gaps between `Blot/Connector.swift` and the `2026-07-28` spec

Before shipping authenticated directory entries, `Blot/Connector.swift` needs four targeted upgrades (tracked here for future engineering PRs; no code changed in this PR):
1. **Protocol version negotiation:** `MCPServer` currently offers `2025-11-25` (and accepts `2025-06-18` / `2025-03-26`). Add `2026-07-28` while retaining backwards compatibility with `2025-11-25`.
2. **OAuth 2.1 public-client authorizer:** Implement RFC 9728 PRM fallback, RFC 8414 + OIDC Discovery, CIMD -> DCR -> pre-registered client ID selection, RFC 8707 `resource` on authorize + token requests, RFC 9207 `iss` validation, PKCE `S256`, `ASWebAuthenticationSession`, Keychain storage, and RFC 7009 revocation.
3. **Query-less endpoint rule:** `ConnectorEntry.safe(_:)` currently rejects query strings (`url.query == nil`). Every recommended Top 10 entry below uses a clean path-only HTTPS URL that already satisfies `ConnectorEntry.safe(_:)`. (Servers that rely on query params such as `?tools=all` or `?read_only=true` are flagged below.)
4. **Flat-schema & static-allowlist tension:** `Connector` drops nested tool input schemas and allowlists exact tool names. Servers using **Code Mode** (Cloudflare API MCP) or **Dynamic Discovery** (Atlassian Rovo MCP) require explicit design review before enabling write or open-ended execution tools.

---

## 2. Ranked Evaluation Table (24 Official First-Party Remote MCP Candidates)

**Ranking criteria** (weighted for Blot's open-source native iPhone contract):
1. **Public-client mobile auth** (anonymous, CIMD + `none`, DCR + `none`, or free pre-registered public client — zero bundled secrets, zero Blot broker).
2. **Read-only enforcement** (server-side `/readonly` endpoint, read-only OAuth scope, or clean read-tool allowlist).
3. **Everyday assistant utility** on iPhone (docs, issues, knowledge, deployments, calendar, monitoring, finance, support).
4. **Operability & cost** ($0 maintainer cost, no enterprise-only/waitlist gate, sane rate limits).
5. **Data sensitivity & blast radius** (lower risk prioritized for early directory waves).

| Rank | Vendor & Server | Streamable HTTP URL | Auth & Registration (Docs + Live Probe 2027-01-01) | Mobile Public Client (`none`)? | Read vs Write Boundary | Rate Limits | Plan / Cost | Data Sensitivity | Tier |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| **0** | **OpenAI Docs** *(baseline — already in Blot)* | `https://developers.openai.com/mcp` | Anonymous (no auth) | Yes (no auth) | Read-only (`search_openai_docs`, `fetch_openai_doc`) | Unverified (public docs) | Free | Low (public docs) | **Shipped** |
| **1** | **Microsoft Learn** | `https://learn.microsoft.com/api/mcp` | Anonymous (no auth) | Yes (no auth) | Read-only (`microsoft_docs_search`, `microsoft_docs_fetch`, `microsoft_code_sample_search`) | Unverified (public docs) | Free | Low (public docs) | **Top 10 (Wave 1)** |
| **2** | **Cloudflare Docs** | `https://docs.mcp.cloudflare.com/mcp` | Anonymous (no auth) | Yes (no auth) | Read-only (docs search & fetch) | Unverified (public docs) | Free | Low (public docs) | **Top 10 (Wave 1)** |
| **3** | **Linear** *(read-only endpoint)* | `https://mcp.linear.app/mcp/readonly` | OAuth 2.1 + PKCE (`S256`); **CIMD + DCR**; revocation; API key optional | **Yes** (`none` advertised; team scoping) | **Excellent:** dedicated `/readonly` URL + `read` scope; `/mcp` adds writes | GraphQL leaky bucket (MCP-specific cap unverified) | Free & paid plans | Medium (issues, projects, comments) | **Top 10 (Wave 2)** |
| **4** | **Notion** | `https://mcp.notion.com/mcp` | OAuth 2.1 + PKCE (`S256`); **CIMD + DCR**; revocation; Business/Ent MCP token optional | **Yes** (`none` advertised) | Mixed R/W tools (page/DB search, fetch, create, update); **Blot allowlist enforces read-only** | 180 req/min (Free/Plus), 600 req/min (Bus/Ent); 3 req/s DB query; per-workspace cap | All plans (free included) | Medium–High (private docs, wikis, notes) | **Top 10 (Wave 2)** |
| **5** | **Vercel** | `https://mcp.vercel.com` | OAuth 2.1 + PKCE (`S256`); **CIMD + DCR**; revocation | **Yes** (`none` advertised; docs explicitly allow HTTPS, custom scheme, or loopback for CIMD) | Mixed R/W tools (docs, projects, deployments, logs, analytics); Blot allowlist enforces read-only | Unverified (standard Vercel API limits) | All plans (Hobby free included) | Medium (deployments, logs, analytics) | **Top 10 (Wave 2)** |
| **6** | **Sentry** | `https://mcp.sentry.dev/mcp` | OAuth 2.1 + PKCE (`S256`); **CIMD + DCR**; revocation; optional org/project path scoping | **Yes** (`none` advertised) | Mixed R/W tools (issues, stack traces, snapshots, events, alerts); Blot allowlist enforces read-only | 300 req/min/IP (pre-auth), **60 req/min/user** (post-auth) + Sentry API per-endpoint limits | Free & paid plans | Medium–High (stack traces, error payloads, potential PII) | **Top 10 (Wave 2)** |
| **7** | **PostHog** | `https://mcp.posthog.com/mcp` | OAuth 2.1 + PKCE (`S256`); **CIMD + DCR**; revocation; auto US/EU routing | **Yes** (`none` advertised) | Mixed R/W tools (analytics, flags, errors, HogQL, experiments); Blot allowlist enforces read-only | **480 req/min & 4,800 req/hr** per credential (every MCP call counts, incl. init/list) | Free MCP; standard PostHog usage/AI billing | Medium–High (product analytics, user events, flags) | **Top 10 (Wave 2)** |
| **8** | **Atlassian Rovo** *(Jira & Confluence)* | `https://mcp.atlassian.com/v2/mcp` | OAuth 2.1 + PKCE (`S256`); **CIMD + DCR**; revocation; API token optional | **Yes** (`none` advertised) | Granular read scopes (`read:jira:agent-interface`, `read:confluence:agent-interface`, etc.); **caveat:** dynamic `discover` + `executeRead`/`executeWrite` meta-tools | Unverified for Rovo MCP (Jira/Confluence API limits + Rovo credit caps apply) | Cloud plans; **enriched tools consume Rovo credits** (1–10 credits/call) | High (enterprise tickets, wikis, JSM, Bitbucket) | **Top 10 (Wave 3)** |
| **9** | **Google Calendar** | `https://calendarmcp.googleapis.com/mcp/v1self` | Pre-registered iOS OAuth 2.0 + PKCE (`S256`); `oauth2.googleapis.com/revoke` | **Yes** (reversed client ID scheme `com.googleusercontent.apps.<id>:/oauth2redirect`, no secret) | Read-only via `calendar.readonly` / `calendar.events.readonly` + Blot allowlist | **5,000 req/day/project** Standard Tier (free, eff. 2027-04-01); 600 units/min/user | Free ($0 CASA; Sensitive scope review ~10 business days) | High (personal & work schedules, attendees) | **Top 10 (Wave 3)** |
| **10** | **GitHub** *(read-only repos toolset)* | `https://api.githubcopilot.com/mcp/x/repos/readonly` | RFC 9728 PRM -> `github.com/login/oauth`; **no CIMD, no DCR**; Device Flow (public client) or PAT | **Conditional:** OAuth web flow requires secret; **Device Flow** (pre-registered public client ID) works without secret | **Excellent:** server-side `/readonly` path + toolset scoping (`/x/repos/readonly`, `/x/issues/readonly`, etc.) | Standard GitHub API limits (5,000 req/hr authenticated; MCP-specific cap unverified) | Free & paid GitHub accounts; org admins may gate OAuth apps | High (private source code, issues, PRs) | **Top 10 (Wave 3)** |
| **11** | **Cloudflare API** | `https://mcp.cloudflare.com/mcp` | OAuth 2.1 + PKCE (`S256`); **CIMD + DCR**; revocation | **Yes** (`none` advertised) | **Caveat:** Code Mode (`search` + `execute` JS against 2,500+ endpoints) + `docs`, `whoami`; PRM advertises `user:read`, `account:read` | Standard Cloudflare API limits (MCP-specific cap unverified) | Free & paid Cloudflare accounts | High (DNS, Workers, R2, Zero Trust infra) | **Next 10 (Wave 4)** |
| **12** | **Stripe** | `https://mcp.stripe.com` | OAuth 2.1 + PKCE (`S256`); **DCR only** (no CIMD yet); revocation; Agent API key optional | **Yes** (`none` only advertised); **14-day hard session cap** | Mixed R/W tools (docs, customers, invoices, balances, metrics); granular consent per live/sandbox | Standard Stripe API limits (MCP-specific cap unverified) | Free MCP; Stripe account required | **Critical** (live financial & payment data, PII) | **Next 10 (Wave 4)** |
| **13** | **Intercom** | `https://mcp.intercom.com/mcp` *(US)* / `https://mcp.eu.intercom.com/mcp` *(EU)* | OAuth 2.1 + PKCE (`S256`); **DCR only** (no CIMD yet); revocation; Bearer token optional | **Yes** (`none` advertised); US & EU endpoints (no AU) | 19 CRM/conversation tools + 5 Fin Operator tools (async proposals); Blot allowlist for reads | Standard Intercom API limits (MCP-specific cap unverified) | Intercom paid workspace (trial supports Operator) | **Critical** (customer support PII, conversations) | **Next 10 (Wave 4)** |
| **14** | **Zapier** | `https://mcp.zapier.com/api/v1/connect` | OAuth 2.1 + PKCE (`S256`); **DCR only** (no CIMD yet); revocation; connection token optional | **Yes** (`none` advertised); docs say OAuth is for "supported list" clients — **unverified for custom iOS client** | Broad R/W actions across 10,000+ apps + code execution; user configures allowed actions on Zapier | Zapier plan task limits (MCP-specific req/min unverified) | **1 task per successful MCP call starting 2027-01-05** | **Critical** (transitive access to all connected user apps) | **Next 10 (Wave 4)** |
| **15** | **Dropbox API Docs** *(not user files)* | `https://docs.dropboxapi.com/_mcp/server` | Anonymous (no auth) | Yes (no auth) | Read-only (Dropbox API documentation only — **no user file access**) | Unverified | Free | Low (public API docs) | **Optional Docs** |
| **16** | **Google Gmail** | `https://gmailmcp.googleapis.com/mcp/v1self` | Pre-registered iOS OAuth 2.0 + PKCE (`S256`); `oauth2.googleapis.com/revoke` | **Yes** (reversed client ID scheme, no secret) | Read-only via `gmail.readonly` + Blot allowlist | **5,000 req/day/project** Standard Tier (eff. 2027-04-01) | **Gated:** Restricted scope (~6 wk) + **annual paid CASA lab (~$500–$1,500+/yr)** | **Critical** (full private email corpus) | **Gated / Forks** |
| **17** | **Supabase** | `https://mcp.supabase.com/mcp` | OAuth 2.1 + PKCE (`S256`/`plain`); **DCR only** (no CIMD); no revocation endpoint | **Blocked / Unverified:** AS metadata lists only `client_secret_basic`, `client_secret_post` (**no `none`**) | Mixed R/W (`execute_sql`, `apply_migration`, `deploy_edge_function`, `secrets:read`); `?read_only=true` uses query string | Unverified | Free & paid (branching requires paid) | **Critical** (production DBs, secrets, SQL) | **Defer** |
| **18** | **Figma** | `https://mcp.figma.com/mcp` | OAuth 2.1 + PKCE (`S256`); DCR endpoint present, no CIMD; revocation | **Blocked:** docs state **only Figma MCP catalog clients** may connect (waitlist); AS omits `none` | Mixed R/W (design context, variables, `create_new_file`, `generate_figma_design`) | 20/mo (Starter/View/Collab), 200–600/day (Dev), 5,000–10,000/day (Full) | Paid Full/Dev seat required for real usage | Medium (proprietary design files) | **Blocked (Catalog)** |
| **19** | **Slack** | `https://mcp.slack.com/mcp` | Pre-registered Marketplace/internal Slack app; **no CIMD, no DCR**; no revocation | **No** (confidential OAuth: docs + AS metadata require `client_secret_post`) | Granular user-token scopes (`search:read.*`, `channels:history`, `chat:write`, etc.) | Slack Web API tier limits (MCP-specific cap unverified) | Slack workspace (admin approval often required) | **Critical** (DMs, private channels, files) | **Excluded (Needs Secret)** |
| **20** | **Asana (V2)** | `https://mcp.asana.com/v2/mcp` | Pre-registered Asana MCP app; **no CIMD, no DCR**; revocation | **No** (docs + AS metadata require `client_id` + `client_secret`: `client_secret_post`/`basic`) | Mixed R/W tasks/projects (V1 `/sse` deprecated) | 150 req/min (Free), 1,500 req/min (Paid) per token | Free & paid (Command MCP needs Command license) | Medium–High (projects, tasks, internal plans) | **Excluded (Needs Secret)** |
| **21** | **HubSpot** | `https://mcp.hubspot.com` | Pre-registered custom MCP connector; **no CIMD, no DCR**; no revocation | **No** (AS metadata lists only `client_secret_post`) | Mixed R/W CRM records (contacts, deals, companies, tickets) | Standard HubSpot API limits (MCP-specific cap unverified) | HubSpot account; custom connector per org | **Critical** (CRM PII, sales pipeline) | **Excluded (Needs Secret)** |
| **22** | **Box** | `https://mcp.box.com` | Admin Console pre-registered integration; **no CIMD, no DCR**; revocation | **No** (docs + AS metadata require `client_secret_basic`/`post` + admin setup) | Mixed R/W files, folders, Box AI | Standard Box API limits (MCP-specific cap unverified) | Enterprise/Business Box Admin Console | **Critical** (enterprise document store) | **Excluded (Needs Secret)** |
| **23** | **Microsoft 365 / Work IQ** | Enterprise Work IQ MCP *(legacy Mail/Calendar MCP deprecated)* | Entra ID enterprise tenant | **No** (enterprise-only; personal Outlook.com excluded) | Broad M365 Graph / Copilot context | Copilot Credits consumption | **Paid Copilot Credits** (M365 billing admin) | **Critical** (enterprise mail, files, Teams) | **Excluded (Use Graph REST)** |
| **24** | **Dropbox (User Files / Dash)** | None for general user files *(Dash MCP is enterprise-only)* | Enterprise Dash only | **No** (no public user-file remote MCP endpoint) | Dash universal search (enterprise) | N/A | Enterprise Dash | High (cross-app workplace index) | **Excluded (No Public MCP)** |

---

## 3. Recommended First 10 Directory Entries (Rollout Plan)

Alongside the already-shipped **OpenAI Docs** (`#0`), these **10 entries** maximize user value on iPhone while strictly upholding Blot's zero-secret, public-client, read-only-first contract:

### Wave 1 — Zero-Auth Public Documentation (ship immediately on existing `Blot/Connector.swift`)
1. **Microsoft Learn** (`https://learn.microsoft.com/api/mcp`) — Zero auth, free, read-only official Microsoft/Azure/.NET/Windows docs and code samples. Works with Blot's existing anonymous `MCPServer` with zero OAuth work.
2. **Cloudflare Docs** (`https://docs.mcp.cloudflare.com/mcp`) — Zero auth, free, read-only official Cloudflare developer docs. Same zero-friction fit as OpenAI Docs.

### Wave 2 — Native CIMD Public-Client OAuth (first authenticated wave; requires Blot's `2026-07-28` OAuth + CIMD client)
3. **Linear (Read-Only)** (`https://mcp.linear.app/mcp/readonly`) — Gold-standard reference target for Blot's first authenticated CIMD + PKCE flow: server-enforced `/readonly` endpoint, `read` scope, workspace team scoping, `none` auth method, and RFC 7009 revocation.
4. **Notion** (`https://mcp.notion.com/mcp`) — High everyday personal and team utility (notes, wikis, databases), works on Free plans, advertises CIMD + `none` + revocation, and clearly documents per-connection and per-workspace rate limits (`retry_after_seconds` in structured errors). Enforce read-only via Blot's tool allowlist.
5. **Vercel** (`https://mcp.vercel.com`) — Explicit first-party CIMD documentation confirming support for native custom-scheme, HTTPS, and loopback redirect URIs without review; available on all plans including Hobby; strong mobile utility for checking deployment status, build logs, and analytics.
6. **Sentry** (`https://mcp.sentry.dev/mcp`) — High mobile on-call/triage value (checking crash stack traces and issue details from iPhone), advertises CIMD + `none` + revocation, supports path-level org/project scoping, and has transparent rate limits (60 req/min/user).
7. **PostHog** (`https://mcp.posthog.com/mcp`) — Strong mobile check-in utility (product metrics, feature flags, errors), advertises CIMD + `none` + revocation, automatic US/EU region routing from one URL, and clear MCP rate limits (480 req/min, 4,800 req/hr).

### Wave 3 — High-Utility Pre-Registered / Special-Pattern Connectors
8. **Atlassian Rovo (Jira & Confluence)** (`https://mcp.atlassian.com/v2/mcp`) — Advertises CIMD + `none` + revocation and granular read scopes (`read:jira:agent-interface`, `read:confluence:agent-interface`). Placed in Wave 3 because Blot must handle its dynamic `discover`/`executeRead` tool pattern safely and warn users when enriched Teamwork Graph tools spend Rovo credits.
9. **Google Calendar** (`https://calendarmcp.googleapis.com/mcp/v1self`) — Pre-registered iOS public client (no CASA fee; Sensitive scope review ~10 business days), mandatory MCP route starting **2027-02-01**, high daily iPhone utility. Coordinates directly with [docs/connectors-plan.md](../connectors-plan.md#recommended-implementation-order) Phase 2.
10. **GitHub (Read-Only Repos)** (`https://api.githubcopilot.com/mcp/x/repos/readonly`) — Core developer workflow with server-side `/readonly` toolset paths. Placed in Wave 3 because GitHub does not yet advertise CIMD or DCR; Blot must pair it with a pre-registered public-client **Device Flow** (building on `Blot/GitHubConnection.swift`) and enforce explicit per-channel repo binding.

**Next 4 (Wave 4 — after DCR fallback and high-sensitivity UX):**
- **Cloudflare API** (#11, CIMD; defer until Blot has a safe read-only policy for Code Mode `search`/`execute`), **Stripe** (#12, DCR + 14-day session + financial data), **Intercom** (#13, DCR + US/EU region selector + customer PII), and **Zapier** (#14, DCR + task billing warning + broad blast radius).

**Excluded from Blot's public-client directory (unless vendor adds public-client OAuth or Blot later adopts a documented stateless broker):**
- **Slack, Asana V2, HubSpot, Box** (require confidential `client_secret`), **Figma** (catalog allowlist/waitlist + omits `none`), **Supabase** (AS omits `none` + high DB risk), **Microsoft 365 Work IQ** (use direct Graph REST per [docs/connectors-plan.md](../connectors-plan.md)), **Dropbox User Files** (no public remote MCP), and **Google Gmail** (gated on annual CASA lab funding per [docs/connectors-plan.md](../connectors-plan.md)).

---

## 4. Per-Vendor Primary-Source Profiles

### Ranked Top 10 (+ Baseline)

#### 0. OpenAI Docs *(shipped baseline)*
- **URL:** `https://developers.openai.com/mcp`
- **Auth:** Anonymous (no credentials).
- **Mobile public client:** Yes.
- **Read vs write:** Read-only (`search_openai_docs`, `fetch_openai_doc`).
- **Rate limits / Pricing / Sensitivity:** Public documentation; free; low sensitivity. MCP-specific rate limits: **Unverified**.
- **Sources:** [OpenAI Docs MCP](https://developers.openai.com/learn/docs-mcp), [docs/providers.md](../providers.md#public-openai-docs).

#### 1. Microsoft Learn
- **URL:** `https://learn.microsoft.com/api/mcp`
- **Auth:** None required (anonymous Streamable HTTP; probe returned HTTP `200`).
- **Mobile public client:** Yes.
- **Read vs write:** Read-only (`microsoft_docs_search`, `microsoft_docs_fetch`, `microsoft_code_sample_search`). Tool list may evolve dynamically per docs.
- **Rate limits:** **Unverified** (not published on overview or developer reference pages).
- **Pricing / Plan:** Free, publicly available (subject to Microsoft Learn Terms of Use).
- **Data sensitivity:** Low (public technical documentation).
- **Sources:** [Microsoft Learn MCP Server overview](https://learn.microsoft.com/en-us/training/support/mcp), [Developer reference](https://learn.microsoft.com/en-us/training/support/mcp-developer-reference).

#### 2. Cloudflare Docs
- **URL:** `https://docs.mcp.cloudflare.com/mcp`
- **Auth:** None required (anonymous Streamable HTTP; probe returned HTTP `200`).
- **Mobile public client:** Yes.
- **Read vs write:** Read-only documentation search/retrieval.
- **Rate limits:** **Unverified**.
- **Pricing / Plan:** Free, publicly available.
- **Data sensitivity:** Low (public Cloudflare developer documentation).
- **Sources:** [Cloudflare's own MCP servers](https://developers.cloudflare.com/agents/model-context-protocol/cloudflare/servers-for-cloudflare/).

#### 3. Linear
- **URL:** `https://mcp.linear.app/mcp/readonly` (read-only) and `https://mcp.linear.app/mcp` (read-write).
- **Auth:** OAuth 2.1 + PKCE (`S256`). Live probe verified `client_id_metadata_document_supported: true`, `registration_endpoint` (DCR), and `revocation_endpoint`. PRM at `/mcp/readonly` advertises `scopes_supported: ["read"]`. Bearer token / Linear API key also supported (Blot will use OAuth only).
- **Mobile public client:** **Yes** (`token_endpoint_auth_methods_supported` includes `"none"`). Consent screen supports read-only toggle and per-team scoping. Live iOS custom-scheme/Universal-Link redirect: **Unverified**.
- **Read vs write:** `/mcp/readonly` exposes only read tools; requesting `read` scope prevents write API access at the token layer. `/mcp` exposes issue/project/comment create & update tools.
- **Rate limits:** Backed by Linear's leaky-bucket GraphQL API rate limiter; MCP-specific numeric quota is **Unverified**.
- **Pricing / Plan:** Works on Linear Free and paid plans (workspace admins may enable third-party app approvals).
- **Data sensitivity:** Medium (issues, roadmaps, project docs, comments; team-scopable).
- **Sources:** [Linear MCP server docs](https://linear.app/docs/mcp), [Linear rate limiting](https://linear.app/developers/rate-limiting.md).

#### 4. Notion
- **URL:** `https://mcp.notion.com/mcp`
- **Auth:** OAuth 2.1 + PKCE (`S256`). Live probe verified `client_id_metadata_document_supported: true`, DCR, and revocation. Business/Enterprise plans also support owner-created static MCP tokens and SAML Enterprise-Managed Authorization (Blot will use interactive OAuth).
- **Mobile public client:** **Yes** (`token_endpoint_auth_methods_supported` includes `"none"`). Live iOS redirect: **Unverified**.
- **Read vs write:** Single endpoint exposes both read (search, fetch, `notion-get-tool-access`) and write (create/update pages, comments, databases) tools. No separate `/readonly` endpoint; Blot must enforce read-only via `ConnectorEntry` allowlist.
- **Rate limits:** Standard Notion API limits: **180 req/min** (Free/Plus) or **600 req/min** (Business/Enterprise) per connection; ~3 req/s for data-source queries; plus a shared per-workspace budget. Notion MCP retries once if wait <= 2s, otherwise returns structured `rate_limited` error with `retry_after_seconds` and `rate_limit_reason`.
- **Pricing / Plan:** Available on **all Notion plans** (free included).
- **Data sensitivity:** Medium–High (private personal notes, company wikis, databases; user selects pages/access during OAuth consent).
- **Sources:** [Get started with Notion MCP](https://developers.notion.com/guides/mcp/get-started-with-mcp), [Notion MCP rate limits](https://developers.notion.com/guides/mcp/rate-limits), [Notion request limits](https://developers.notion.com/reference/request-limits), [Notion MCP tools & FAQs](https://developers.notion.com/guides/mcp/tools-faqs).

#### 5. Vercel
- **URL:** `https://mcp.vercel.com`
- **Auth:** OAuth 2.1 + PKCE (`S256`). Docs and live probe verify **CIMD** (`client_id_metadata_document_supported: true`), DCR, and revocation.
- **Mobile public client:** **Yes** (`none` advertised; Vercel docs explicitly state CIMD clients need no review and may use HTTPS, custom-scheme, or loopback redirect URIs, with PNG/JPEG `logo_uri` < 100 KB). Live iOS flow: **Unverified**.
- **Read vs write:** Exposes docs search, project/deployment inspection, build logs, Web Analytics, and project management tools. Blot's allowlist will expose read-only inspection/log/doc tools first.
- **Rate limits:** **Unverified** (not specified on Vercel MCP docs).
- **Pricing / Plan:** Available on **all Vercel plans** (Hobby free included), subject to Vercel AI Product Terms.
- **Data sensitivity:** Medium (deployment metadata, runtime/build logs that may contain accidental log PII, analytics).
- **Sources:** [Use Vercel's MCP server](https://vercel.com/docs/agent-resources/vercel-mcp), [Vercel MCP tools](https://vercel.com/docs/agent-resources/vercel-mcp/tools).

#### 6. Sentry
- **URL:** `https://mcp.sentry.dev/mcp` (optional path scoping: `/mcp/{orgSlug}` or `/mcp/{orgSlug}/{projectSlug}`).
- **Auth:** OAuth 2.1 + PKCE (`S256`). Live probe verified `client_id_metadata_document_supported: true`, DCR, and revocation. Upstream Sentry bearer token also accepted in direct testing (Blot uses OAuth).
- **Mobile public client:** **Yes** (`none` advertised). Live iOS redirect: **Unverified**.
- **Read vs write:** Mixed read (issues, events, stack traces, dashboards, snapshots) and write (`project:write`, `event:write`, `alerts:write`, etc. listed in PRM). Blot should request read scopes (`org:read`, `dashboard:read`, `saved_query:read`) where accepted and allowlist read-only tools.
- **Rate limits:** Documented in Sentry's MCP Cloudflare Worker implementation: **300 req / 60 s per IP** (pre-auth) and **60 req / 60 s per Sentry user** (post-auth, shared across clients), plus upstream Sentry REST API per-endpoint and concurrency limits (`X-Sentry-Rate-Limit-*` headers).
- **Pricing / Plan:** Available across Sentry accounts (snapshot workflow in Beta; Seer/AI features depend on plan).
- **Data sensitivity:** Medium–High (stack traces, breadcrumbs, request headers, potential user PII if server-side scrubbing is misconfigured).
- **Sources:** [Sentry Agentic Workflow / MCP setup](https://docs.sentry.io/product/snapshots/agentic-workflow/), [Sentry API rate limits](https://docs.sentry.io/api/ratelimits/), [getsentry/sentry-mcp#844](https://github.com/getsentry/sentry-mcp/issues/844).

#### 7. PostHog
- **URL:** `https://mcp.posthog.com/mcp` (automatically routes to US or EU cloud based on account).
- **Auth:** OAuth 2.1 + PKCE (`S256`). Live probe verified `client_id_metadata_document_supported: true`, DCR, and revocation. Personal API key optional (Blot uses OAuth). Enterprise-Managed Authorization also supported.
- **Mobile public client:** **Yes** (`none` advertised). Live iOS redirect: **Unverified**.
- **Read vs write:** Mixed R/W across analytics, HogQL SQL queries, feature flags, experiments, error tracking, surveys, and CDP. Note: PRM advertises `:write` group scopes; Blot must verify minimal read-only scope acceptance and allowlist read tools only.
- **Rate limits:** **480 req/min and 4,800 req/hr per credential** (applies to every MCP HTTP request including `initialize` and `tools/list`; `429` includes `Retry-After`). OAuth calls bypass default personal-API-key rate limits, though per-project/org endpoint caps still apply.
- **Pricing / Plan:** MCP server is **free**; standard PostHog query/usage billing applies, and AI-powered MCP tools incur PostHog AI spend (only exposed if org enables AI data processing).
- **Data sensitivity:** Medium–High (product telemetry, user properties, session/error analytics).
- **Sources:** [PostHog MCP docs](https://posthog.com/docs/model-context-protocol), [PostHog MCP FAQ & rate limits](https://posthog.com/docs/model-context-protocol/faq).

#### 8. Atlassian Rovo (Jira, Confluence, JSM, Bitbucket)
- **URL:** `https://mcp.atlassian.com/v2/mcp` (flat tool list at `?tools=all`, which currently fails `ConnectorEntry.safe` query check).
- **Auth:** OAuth 2.1 + PKCE (`S256`). Live probe verified `client_id_metadata_document_supported: true`, DCR, and revocation against `https://auth.atlassian.com/…`. API token also supported for headless use.
- **Mobile public client:** **Yes** (`none` advertised). Live iOS redirect: **Unverified**.
- **Read vs write:** Granular per-app read scopes (`read:jira:agent-interface`, `search:jira:agent-interface`, `read:confluence:agent-interface`, `search:confluence:agent-interface`). **Architectural caveat:** `/v2/mcp` uses dynamic discovery (`discover` + `executeRead` / `executeWrite` / `executeDestructive`) rather than exposing flat per-action tools; Blot must request read/search scopes only and never allowlist `executeWrite` or `executeDestructive`.
- **Rate limits:** MCP-specific numeric rate limit: **Unverified** (subject to Jira/Confluence Cloud API throttling and Rovo credit limits).
- **Pricing / Plan:** Atlassian Cloud plans; **enriched Teamwork Graph tools consume 1–10 Rovo credits per call** even if Rovo AI is disabled on the site.
- **Data sensitivity:** High (corporate issues, wikis, service desk tickets, source repos; token is bound to consented `cloudId`).
- **Sources:** [Atlassian Rovo MCP Overview](https://developer.atlassian.com/cloud/rovo-mcp/), [Configuring OAuth 2.1](https://developer.atlassian.com/cloud/rovo-mcp/guides/configuring-oauth-2-1/), [Supported tools](https://developer.atlassian.com/cloud/rovo-mcp/guides/supported-tools/).

#### 9. Google Calendar
- **URL:** `https://calendarmcp.googleapis.com/mcp/v1self`
- **Auth:** Pre-registered Google **iOS** OAuth 2.0 public client with PKCE (`S256`), flagged "Use this client for an AI-powered agent", revocable via `POST https://oauth2.googleapis.com/revoke`.
- **Mobile public client:** **Yes** (reversed client ID custom scheme `com.googleusercontent.apps.<id>:/oauth2redirect`, no client secret).
- **Read vs write:** Request only `calendar.events.readonly` + `calendar.calendarlist.readonly` (or `calendar.readonly`); Blot allowlist drops all write tools exposed by `/mcp/v1self`.
- **Rate limits:** Standard Tier (free): **5,000 req/day per project** (effective 2027-04-01), 10,000 units/min/project, 600 units/min/user.
- **Pricing / Plan:** $0 maintainer cost (Brand + Sensitive scope verification ~10 business days; **no CASA lab fee**). Mandatory MCP path for external AI agents starting **2027-02-01**.
- **Data sensitivity:** High (personal and work schedules, meeting notes, attendees).
- **Sources:** Verified in [docs/connectors-plan.md](../connectors-plan.md#provider-2-google-google-calendar-and-gmail); [Google Workspace MCP](https://developers.google.com/workspace/guides/mcp).

#### 10. GitHub (Read-Only Toolsets)
- **URL:** `https://api.githubcopilot.com/mcp/x/repos/readonly` (and composable toolsets `/mcp/x/issues/readonly`, `/mcp/x/pull_requests/readonly`, or `X-MCP-Readonly: true`).
- **Auth:** RFC 9728 PRM points to `https://github.com/login/oauth`. Live probe and [github-mcp-server#2977](https://github.com/github/github-mcp-server/issues/2977) confirm **neither CIMD nor DCR** is supported (`dcr: false`, `cimd: null`, no revocation endpoint advertised). OAuth App web flow requires a `client_secret`; **Device Flow** (using a pre-registered public client ID, as prototyped in `Blot/GitHubConnection.swift`) works without a secret. PATs are supported by GitHub but violate Blot's no-pasted-tokens contract.
- **Mobile public client:** **Conditional** — yes via pre-registered Device Flow (no client secret); **no** via standard OAuth web code flow without a secret. Fine-grained PAT / GitHub App repository scoping behavior against `/mcp/x/repos/readonly`: **Unverified** live.
- **Read vs write:** Server-enforced `/readonly` URL path disables all write tools regardless of other headers.
- **Rate limits:** Standard authenticated GitHub API rate limits (5,000 req/hr per user); MCP-specific cap: **Unverified**.
- **Pricing / Plan:** Works with GitHub accounts (organization OAuth App access restrictions may require org admin approval).
- **Data sensitivity:** High (private repositories, source code, issues, PR comments).
- **Sources:** [GitHub Remote MCP Server docs](https://github.com/github/github-mcp-server/blob/main/docs/remote-server.md), [Server configuration](https://github.com/github/github-mcp-server/blob/main/docs/server-configuration.md), [Host integration](https://github.com/github/github-mcp-server/blob/main/docs/host-integration.md), [github-mcp-server#2977](https://github.com/github/github-mcp-server/issues/2977).

---

### Next Tier, Gated, and Excluded Vendors (#11–#24)

- **#11 Cloudflare API (`https://mcp.cloudflare.com/mcp`):** OAuth 2.1 + PKCE (`S256`), **CIMD + DCR + `none` + revocation** verified by probe; PRM scopes `user:read`, `account:read`. Uses **Code Mode** (`search` + `execute` JS in a Dynamic Worker sandbox covering 2,500+ endpoints) plus `docs` and `whoami`. Deferred to Wave 4 because Blot's static tool allowlist cannot easily distinguish read vs mutating calls inside a generic `execute` tool without strict read-only token scoping. ([Cloudflare MCP docs](https://developers.cloudflare.com/agents/model-context-protocol/cloudflare/servers-for-cloudflare/))
- **#12 Stripe (`https://mcp.stripe.com`):** Public preview. OAuth 2.1 + PKCE (`S256`), **DCR + `none` + revocation** (no CIMD yet). Hard **14-day OAuth session expiration** (refresh does not extend past 14 days). Granular live vs sandbox permissions on consent screen; legacy secret/restricted API keys deprecated 2027-01-11 in favor of OAuth or Agent API keys. Rate limits: **Unverified** (standard Stripe API limits). High financial sensitivity -> Wave 4. ([Stripe MCP docs](https://docs.stripe.com/mcp))
- **#13 Intercom (`https://mcp.intercom.com/mcp` US, `https://mcp.eu.intercom.com/mcp` EU):** OAuth 2.1 + PKCE (`S256`), **DCR + `none` + revocation** (no CIMD yet). AU region unsupported. 19 CRM/conversation tools + 5 async Fin Operator tools. Rate limits: **Unverified**. Paid Intercom workspace required; high customer PII sensitivity + dual-region UX -> Wave 4. ([Intercom MCP docs](https://developers.intercom.com/docs/guides/mcp), [Fin Operator tools](https://developers.intercom.com/docs/guides/fin-operator-mcp))
- **#14 Zapier (`https://mcp.zapier.com/api/v1/connect`):** OAuth 2.1 + PKCE (`S256`), **DCR + `none` + revocation** (no CIMD yet). Connects 10,000+ apps with Zapier holding third-party credentials. **Two caveats:** (1) Docs state OAuth is for clients "on the supported list" (custom iOS public-client acceptance via DCR is **Unverified**); (2) starting **2027-01-05**, each successful MCP tool call consumes **1 Zapier task** from the user's plan. High transitive blast radius -> Wave 4. ([Zapier MCP](https://zapier.com/mcp), [How connections work](https://docs.zapier.com/mcp/overview/how-connections-work), [Zapier auth.md](https://zapier.com/auth.md))
- **#15 Dropbox API Docs (`https://docs.dropboxapi.com/_mcp/server`):** Anonymous public read-only MCP for Dropbox API reference only — no access to user Dropbox files. Optional docs entry. ([Dropbox Tech blog](https://dropbox.tech/developers/new-dropbox-api-documentation))
- **#16 Google Gmail (`https://gmailmcp.googleapis.com/mcp/v1self`):** Pre-registered iOS public client, `gmail.readonly`, 5,000 req/day/project Standard Tier (eff. 2027-04-01), mandatory 2027-02-01. **Gated** on Restricted scope verification (~6 weeks) and **annual paid CASA security assessment (~$500–$1,500+/yr)**. See [docs/connectors-plan.md](../connectors-plan.md#provider-2-google-google-calendar-and-gmail).
- **#17 Supabase (`https://mcp.supabase.com/mcp`):** DCR present, no CIMD, no revocation endpoint, and live AS metadata lists only `client_secret_basic` and `client_secret_post` (**omits `none`**). Exposes powerful database/migration/edge-function/secrets tools (`?read_only=true` uses query string). Deferred until Supabase supports public-client CIMD/`none`. ([Supabase MCP docs](https://supabase.com/docs/guides/ai-tools/mcp))
- **#18 Figma (`https://mcp.figma.com/mcp`):** DCR present, no CIMD, AS metadata omits `none`. Vendor docs explicitly restrict connections to **clients listed in the Figma MCP catalog** (new clients must join a waitlist). Tight rate limits on free/view seats (20 calls/month; Full seats 5,000–10,000/day). Blocked until catalog admission and public-client support. ([Figma remote MCP setup](https://developers.figma.com/docs/figma-mcp-server/remote-server-installation/), [Figma rate limits](https://developers.figma.com/docs/figma-mcp-server/rate-limits-access/))
- **#19 Slack (`https://mcp.slack.com/mcp`):** Explicitly no DCR, no CIMD, no revocation. Docs and live AS metadata require a registered Slack Marketplace or internal app with **`client_id` and `client_secret`** (`client_secret_post`). Excluded unless Blot adds a documented stateless OAuth broker. ([Slack MCP server overview](https://docs.slack.dev/ai/slack-mcp-server/), [Connect to harnesses](https://docs.slack.dev/ai/slack-mcp-server/connect-to-harnesses/))
- **#20 Asana V2 (`https://mcp.asana.com/v2/mcp`):** V1 `/sse` deprecated. V2 explicitly requires a pre-registered Asana MCP app with **`client_id` and `client_secret`** (`client_secret_post`/`basic`; no CIMD, no DCR). Rate limits: 150 req/min (Free), 1,500 req/min (Paid). Excluded for public-client mobile. ([Integrating with Asana's MCP Server](https://developers.asana.com/docs/integrating-with-asanas-mcp-server), [Connecting coding clients](https://developers.asana.com/docs/connecting-mcp-clients-to-asanas-v2-server), [Asana rate limits](https://developers.asana.com/docs/rate-limits))
- **#21 HubSpot (`https://mcp.hubspot.com`):** Requires a custom MCP connector in the user's HubSpot account; live AS metadata lists only `client_secret_post` (no CIMD, no DCR, no `none`, no revocation). Excluded for public-client mobile. ([Remote HubSpot MCP overview](https://developers.hubspot.com/docs/apps/developer-platform/build-apps/integrate-with-the-remote-hubspot-mcp-server))
- **#22 Box (`https://mcp.box.com`):** Explicitly no DCR, no CIMD. Requires a Box Admin Console integration generating a **`client_id` and `client_secret`** (`client_secret_basic`/`post`). Excluded for public-client mobile. ([Box MCP setup](https://developer.box.com/guides/box-mcp/setup), [Box MCP overview](https://developer.box.com/guides/box-mcp))
- **#23 Microsoft 365 / Work IQ MCP:** Legacy Mail/Calendar MCP servers are deprecated previews; Work IQ MCP is enterprise-only and billed via **Copilot Credits**. Use direct Microsoft Graph REST API v1.0 instead (see [docs/connectors-plan.md](../connectors-plan.md#provider-1-microsoft-365--outlook-mail-and-calendar)).
- **#24 Dropbox (User Files / Dash):** No public remote MCP server for consumer/business Dropbox files; Dash MCP is enterprise-only. ([Dropbox Dash MCP post](https://dropbox.tech/security/dropbox-mcp-dash-design-code-security))

*Note on Google Cloud MCP servers:* Google Cloud also offers remote MCP endpoints (e.g., BigQuery `https://bigquery.googleapis.com/mcp`, AlloyDB, Apigee) documented at [Google Cloud MCP supported products](https://docs.cloud.google.com/mcp/supported-products), but they target GCP IAM / `x-goog-user-project` / ADC developer workflows rather than consumer iPhone assistant workflows and are left out of the initial curated directory.

---

## 5. Key Risks and Mitigations

1. **CIMD domain trust & redirect-URI rejection (High):** Some authorization servers may distrust `*.github.io` origins or reject custom URI schemes in CIMD documents.
   - *Mitigation:* Host Blot's CIMD JSON on a maintainer-owned custom domain (backed by GitHub Pages) alongside `apple-app-site-association` for Universal Links, keep `BLOT_CIMD_URL` overridable for forks, and verify every Wave 2 vendor on a physical iPhone before marking any entry `verified`.
2. **DCR deprecation & orphaned client registrations (Medium):** RFC 7591 DCR is deprecated in MCP `2026-07-28`. Servers that only support DCR today (Stripe, Intercom, Zapier) may rotate or prune dynamically registered clients, and every iPhone install creates a separate client registration.
   - *Mitigation:* Prioritize the 6 CIMD-capable servers first; implement DCR strictly as a spec-compliant fallback for Wave 4 and migrate each vendor to CIMD as soon as its AS advertises `client_id_metadata_document_supported: true`.
3. **Meta-tool / Code Mode bypass of static allowlists (High):** Cloudflare API MCP (`execute`) and Atlassian Rovo MCP (`discover` + `executeRead`/`executeWrite`) tunnel many operations behind generic tools, weakening Blot's static tool-name allowlist and flat-schema checks.
   - *Mitigation:* Request strictly read-only OAuth scopes (`read:*:agent-interface`, `user:read`, `account:read`), never allowlist `executeWrite`/`executeDestructive`, and hold Cloudflare API MCP until server-side read-only token enforcement is live-verified.
4. **Confidential-client wall on major workplace apps (High):** Slack, Asana V2, HubSpot, and Box all require `client_secret` and omit `none`, while Figma gates access behind a client catalog waitlist.
   - *Mitigation:* Do not weaken Blot's zero-secret rule or ask users to paste PATs. Keep these excluded until either the vendor adds public-client CIMD/PKCE or Blot's maintainer explicitly approves and audits a minimal, open-source, zero-storage stateless OAuth exchange broker (per [ARCHITECTURE.md](../../ARCHITECTURE.md#one-tool-interface) step 4).
5. **Prompt injection and PII exfiltration (High):** Retrieved Notion pages, Sentry stack traces, Jira tickets, emails, and Intercom chats are untrusted third-party text that may contain hidden prompt injections or secrets.
   - *Mitigation:* Keep all directory entries read-only by default, enforce `Blot/Connector.swift`'s 32 KB output cap, bidi/control-character stripping, credential redaction, allowlisted source hosts, and fixed untrusted-evidence heading, and always require explicit per-channel binding plus user review before sending excerpts to OpenAI.
6. **Rate-limit exhaustion and hidden vendor billing (Medium):** Sentry's 60 req/min/user cap, PostHog's per-request accounting (counting `initialize` and `tools/list`), Google's 5,000 req/day/project shared quota, Atlassian Rovo credits, and Zapier's 1-task-per-call billing (effective 2027-01-05) can surprise users or exhaust shared quotas.
   - *Mitigation:* Reuse MCP sessions and cache `tools/list` per server/account/grant (rather than re-initializing per turn), honor `Retry-After` without tight retry loops, surface partial results cleanly, and disclose third-party credit/task consumption on the consent sheet before enabling Atlassian or Zapier.
7. **Token lifecycle & missing revocation endpoints (Medium):** Stripe enforces a 14-day hard session lifetime; GitHub does not advertise an RFC 7009 revocation endpoint.
   - *Mitigation:* Call `revocation_endpoint` on disconnect wherever advertised (Linear, Notion, Vercel, Sentry, PostHog, Atlassian, Google, Stripe, Intercom, Zapier), delete Keychain items unconditionally, and show a direct vendor account-revocation URL when programmatic revocation is unavailable or fails.
