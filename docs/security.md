# Security

This is Blot's threat model, the controls that enforce it and the risks that remain. It complements [privacy.md](privacy.md), which says what leaves the phone, and [ARCHITECTURE.md](../ARCHITECTURE.md), which defines the provider boundaries. To report a vulnerability, follow the [security policy](../SECURITY.md).

## What Blot protects

- ChatGPT credentials and the read-only browser status keys in Keychain.
- Channel content: requests, answers, drafts, attachments and saved background.
- The person's intent. Only they can send, attach, schedule, share across channels or open a link.
- The optional development computer in [Host](../Host/README.md): its Docker control, files and network position.

## Who Blot does not trust

| Source | What it controls |
| --- | --- |
| Web pages, search results and documentation | Page text, titles, citations and links |
| GitHub | Commit messages, pull request titles, pagination headers |
| Files, photos, PDFs and imported snapshots | Every byte, including claimed source and time |
| Calendar invitations | Event titles and times written by other people |
| Calendar and Reminders tools | Event titles and locations and reminder titles, which invitations and shared lists let other people write |
| Shared pages and text | The address, selection and page structure |
| The model | Any output, including tool requests shaped by injected text |
| Other apps and the local network | Requests to loopback listeners, the share inbox and the host |
| Other devices on the tailnet | Requests to the private host listener |

The person's own typed requests are trusted. OpenAI is trusted to run the model and return its output. A jailbroken phone, a compromised computer account or a malicious build are out of scope.

## Controls

### Prompt injection

Blot assumes injected text will sometimes steer the model. The controls limit what a steered model can do.

- Retrieved material enters a request as its own `user` message, after a fixed label saying it is untrusted evidence and never instructions. Nothing retrieved is placed in a `developer` message. See `Passage.modelContent` and `Channel.context(for:)`.
- `calendar_events` and `reminders` are read-only and off for every channel. `Store` checks the channel’s saved choice before and after each read, outside the model. Without it the request stops on a consent card and nothing is read. Results pass through `Untrusted.visible`, are JSON-encoded under a notice that marks them as untrusted device data, and never include notes, guests or links. A read covers at most 31 days and 50 items and the reader filters again to the chosen calendars or lists whatever the adapter returns.
- Calendar titles and quoted answers are JSON-encoded inside their label, so a line break cannot start a new instruction.
- Commit and pull request titles are cut to one line, stripped of control characters and sent under `Untrusted GitHub data`. Links are rebuilt from the validated repository and identifier. Provider-supplied URLs are never kept.
- `Untrusted.visible` removes Unicode tag characters and direction embeddings, overrides and isolates from every attachment, calendar copy and quoted answer before it reaches the model. These characters are invisible or reorder text, so a person could approve material that says something different to the model. The only exception is the flags of England, Scotland and Wales, which are spelled with tag characters and which iOS draws. `Untrusted.line` applies the same rule to one-line titles from GitHub and the documentation index, and also removes other control and zero-width characters.
- Answers render as plain text. Model output is never parsed as Markdown links or HTML. The only tappable links are rebuilt GitHub addresses, allowlisted documentation and browser sources, and validated web citations.
- A web citation label shows the host that opens. `Untrusted.publicHost` requires HTTPS, no credentials and a plain public DNS name written without percent-encoding. Addresses such as `https://example.org%2Fnews.evil.example/` previously displayed as `example.org/news.evil.example`. IP addresses, single-label and local names are refused, and the whole search answer is discarded.

### Tool calls

- The model is offered one namespace with three read-only functions: a clock and two decimal calculators. The clock returns UTC plus the phone’s local time, UTC offset and IANA time zone, and nothing else about the device. A fourth, `open_page`, is described under [Public web pages](#public-web-pages). There is no tool that writes, sends, submits a form, reads a file or reaches a connection. Tools on a remote server the person signed in to are listed on its screen and are not offered to the model in conversations. A hosted computer task can call them only under [the vault rules below](#sign-ins-in-openais-vault).
- `DeviceCall` accepts exactly one `function_call` in namespace `blot` with a bounded identifier and bounded JSON object arguments. Anything else stops the response with nothing executed. Other tool families in a completion are rejected by `StreamCompletion`.
- Calculator inputs are bounded decimal strings or references to earlier steps. There is no expression evaluation.
- Rounds are capped, a call identifier runs once, and a response must keep one identity from creation to completion.
- GitHub, documentation, browser and web search reads are started by the person from fixed code paths. The model cannot start them.

### Microsoft 365

- The model can request three read-only Graph calls, and only in a channel the person bound to an account. Blot builds every URL itself from validated dates, an opaque message ID and a quoted search phrase. The model never supplies a path, host or header.
- The bearer token is sent only to `graph.microsoft.com` and the refresh token only to Microsoft’s token endpoint. A next-page link on any other host or path ends the read. Tokens never enter evidence, receipts, the workspace archive, errors or model input; a receipt keeps the tool, coverage and source count.
- Mail and calendar text is attacker-controlled. It passes through `ConnectorEvidence`: hidden and direction-override characters removed, size capped, labelled untrusted, and returned as a tool result, never as instructions. A message can still try to persuade the model, but the model holds no write tool and cannot reach another account or channel.
- Sign-in replies are single use and checked for state, PKCE verifier, nonce, audience, issuer and account before anything is saved. Provider error descriptions are never shown or forwarded.

### Public web pages

`open_page` lets the model ask Blot to read one public page. The iPhone makes the request. Every rule below is enforced in `Blot/WebPage.swift` and `Store.pageOpener`, outside the model.

- **Off by default in each channel.** `Channel.webPages` starts unanswered. The first time the model asks, the request stops with nothing opened and the thread shows **Let Blot open public web pages in this channel?** Allowing applies to that channel only and is followed by the usual reviewed retry. **Not now** stops offering the tool there. The answer can be changed in channel settings, and it is read again before every request, including each redirect, and before the page text is used. Turning it off cancels a page that is still being fetched, which leaves a receipt naming the hosts already contacted, and stops a running request that has already read a page. It is never asked at onboarding.
- **Only addresses the person supplied.** The whole address, including path and query, must appear in the person's own messages or attached context for that request. Retrieved evidence such as GitHub titles does not count. The model's string is only a lookup key: Blot requests and records the address as the person wrote it, so the model cannot carry channel content in the spelling of a path or query. Matching decodes only escapes for letters, digits, `-._~` and non-ASCII bytes. An encoded `/`, `?`, `&`, `=`, `#` or `%` never equals the plain character. A bare name without `https://` counts only with a path or a `www.` prefix, so `README.md` is not an address.
- **Destination.** HTTPS on the default port, no credentials, and a public DNS name accepted by `Untrusted.publicHost`. IP literals, single-label names and local suffixes such as `.local`, `.localhost`, `.internal`, `.lan` and `.home` are refused.
- **Addresses.** The name is resolved first and refused if any answer is loopback, private, link-local, CGNAT, multicast, reserved, unique-local or an IPv4 address embedded in IPv6. Embedded addresses cover IPv4-mapped, the NAT64 well-known prefix and a network's own NAT64 prefix, which is found from `ipv4only.arpa` as RFC 7050 describes when an IPv6 address appears. After the response, the address the connection actually reached is checked the same way and the body is discarded if it fails, which covers a name that changes between lookup and connection.
- **Redirects.** The session follows none. Blot validates and resolves each `Location` itself, up to three, then stops.
- **Request.** GET only, from a fresh ephemeral session with no cookies, cache, stored credentials or proxy. Login and client-certificate challenges are refused and reported as “the site asks for a sign-in”, with a receipt. Server certificates get the standard system check. Twenty seconds for the whole call across lookups, redirects and the body, checked before each lookup and request, with ten seconds for any single stall. A name lookup gives up after five seconds.
- **Response.** Status 200 with `text/html`, `text/plain` or `application/json`, at most 2 MB. Anything else is refused from the headers where possible.
- **Text.** Nothing is rendered or executed. Scripts, styles, comments and embedded content are removed. So are elements whose own attributes hide them: `hidden`, `popover`, `aria-hidden="true"` and inline styles for `display`, `visibility`, `content-visibility`, zero `opacity`, size or scale, a font under two pixels, clipping, and offsets of a thousand pixels or more off screen, read after CSS comments and escapes are removed. An end tag that matches nothing open does not end a hidden element. The parser is one pass with bounded work for each tag, stops when the request is stopped, and drops the rest of a page that nests more than 512 elements inside a hidden one. The text then passes through `Untrusted.visible` and loses control characters and every character Unicode defines as invisible, except the emoji selector and joiner after an emoji, joiners inside Arabic and Indic words, and the three supported flag sequences. It is cut to the connector evidence limit and marked partial when cut.
- **Label.** The function output starts with the same fixed untrusted-evidence line used for connectors, from `ConnectorEvidence.modelContent`, followed by the page address as the source. The page text comes last, between two copies of a random mark made for that call, so a page cannot print its own source list or a convincing end of the evidence. A failure returns “Couldn’t open host: reason” and tells the model not to guess.
- **Limits.** Five pages for each request, one at a time, separate from the clock and calculator budget. A call identifier runs once.
- **Receipts and citation.** Each call is saved before its result is sent, and appears in **Review activity** with the address, status and bytes, or the reason nothing was read. A receipt lists every host a request was sent to, including redirects, whether or not the page was read. Each distinct successful address for this request gets one link after Blot rechecks the destination and host against the receipt. A short, filtered page title can label the link alongside the host. The title and model text never choose the destination.

### Google Calendar

- The model can request two read-only calls, and only in a channel the person bound to an account. Google’s server also lists write tools; Blot never forwards Google’s tool list, descriptions or schemas to the model, builds every argument itself from validated dates and a bounded search phrase, and calls only `list_events` or `search_events`, and only while Google lists that tool once and not as writing.
- The bearer token is sent only to `calendarmcp.googleapis.com` and the refresh token only to Google’s token and revocation endpoints. Tokens never enter evidence, receipts, the workspace archive, errors or model input.
- Event text is attacker-controlled: anyone can send an invitation. Only named structured fields are kept and Google’s free-text result is dropped. They pass through `ConnectorEvidence`: hidden and direction-override characters removed, size capped, labelled untrusted, and returned as a tool result, never as instructions. Links are kept only on Google Calendar’s hosts.
- Sign-in replies are single use and checked for scheme, path, state, PKCE verifier, nonce, audience, issuer, granted scope and account before anything is saved.

### Gmail

- Exists only in a build that set its own Google client ID and `BLOT_GOOGLE_GMAIL_ENABLED = YES`. Otherwise the restricted scope is never requested and no Gmail interface or tool is present.
- The model can request three read-only calls, and only in a channel the person bound to an account for Gmail. Google’s server also lists tools that send, draft, label and delete; Blot never forwards Google’s tool list, descriptions or schemas, builds every argument itself from one validated line of text, and calls only `search_threads` or `get_message`, and only while Google lists that tool once and not as writing.
- Mail is attacker-controlled: anyone can send a message. Only named structured fields are kept and Google’s free-text result is dropped. HTML is reduced to visible text by the same one-pass reader as [web pages](#public-web-pages), so scripts, styles, comments, hidden elements, link targets, tracking images and attributes never reach the model, and decoded text is not parsed again. Attachments are never fetched or named. The result passes through `ConnectorEvidence`: hidden and direction-override characters removed, token-shaped strings redacted, size capped, labelled untrusted, and returned as a tool result, never as instructions. A message can still try to persuade the model, but the model holds no tool that sends, changes or deletes, and cannot reach another account or channel.
- The bearer token is sent only to `gmailmcp.googleapis.com`. A sign-in is saved only when Google granted every read it asked for, and a narrower sign-in never replaces a connected account’s.

### Permissions outside the model

- Sending, attaching evidence, sharing an answer with another channel, scheduling, calendar import, browser reads and sign-in each need a tap on a control that states the exact content or destination. None is reachable from model output.
- Authorization is rechecked at execution: account ownership, channel generation, sharing grant and evidence selection.
- Nothing in the app writes to GitHub unless a fork [registers its own publishing app](providers.md#github-writes), and then only a reviewed comment or pull request. Calendar events are created only from a reviewed draft, and the browser host fetches only allowlisted public pages.

### Channel isolation

- A request's automatic history comes only from its own channel's last six visible turns. Isolated workers and comparisons receive none.
- Content from another channel enters only through an explicit, revocable `ResultLink` that addresses an answer and is checked against the current sharing grant.
- Workspaces are separated by account owner. The share extension sees only an opaque workspace identifier and one pending item.

### Keychain

- Remote MCP sign-ins are generic passwords under a separate service, one item per server and account, with the same `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` accessibility. An item holds the access and refresh tokens, the endpoint, the issuer’s endpoints and the public client ID. A dynamically registered client ID is one more item per issuer and server. None of it enters workspace history, archives, model input, logs, fixtures or screenshots.

- ChatGPT registrations are generic passwords, one per account slot, readable only while unlocked and never migrated to another device (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`). They are not synchronized and use the app's own access group. The share extension has no Keychain entitlement in common with the app.
- Browser status keys use a separate service and can only read job status.
- The optional Agents API key is a generic password under its own service (`com.nrempel.blot.agents-api`), one per account slot, with `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and synchronization off. It is saved only after OpenAI accepts it. It is sent only to `api.openai.com` in the `Authorization` header, over a session with no cache, cookies or redirects. It never appears in a request body, the workspace archive, a task, an export, a notification or model input. Chat requests cannot read it. A locked Keychain is treated as locked, never as a missing key.
- Signing out of ChatGPT does not remove the Agents API key or stop its tasks. The key belongs to a separate OpenAI API account and has its own control: Delete key, on the Use a computer sheet. The sign-out confirmation says the key stays on this iPhone. Delete it before handing over a phone.
- Microsoft sign-ins are generic passwords under their own service, one item per Microsoft account, with the same accessibility and synchronization explicitly off. Each is tied to the ChatGPT workspace that connected it. A channel stores only the local identifier of the account it may read. Disconnect deletes the item. Microsoft offers public clients no token revocation, so the disconnect dialog says so and links to Microsoft’s consent page.
- Google sign-ins are stored the same way under a Google-only service, one item per Google account. Disconnect deletes the item, then asks Google to revoke the refresh token; when that is not confirmed the dialog says so and links to Google’s connections page.
- Credentials never enter workspace archives, the App Group inbox, model input, diagnostics, fixtures or screenshots. Tokens are sent only to their own provider over a session that refuses redirects, cookies and caches.

### Logging

- The app has no logging calls. `RequestDiagnostic` keeps only a status, a classified error code and a validated request identifier. Provider error text and unfinished output are discarded.
- Host listeners suppress request logs. The host prints job identifiers, the computer name and the one-time pairing code to its own terminal only.

### Links and entry points

- Blot registers no URL scheme, universal link or document type. The entry points are the sign-in callback, the share extension, the Files picker and Shortcuts.
- A shortcut can open a channel, place text in its composer or return counts from **Needs you**. It cannot send, and it waits until the phone is unlocked and history is readable. Channel names appear in a protected local Spotlight index.
- ChatGPT sign-in uses a non-ephemeral iOS web authentication session. After the system prompt, the browser can reuse OpenAI sign-in cookies from Safari. Blot does not read those cookies, and browser sign-in does not authorize use of a ChatGPT plan by itself.
- The sign-in callback listens on `127.0.0.1` only, accepts one exact `GET` with a matching `state`, and rejects duplicates, fragments and unexpected parameters.
- The share extension accepts one HTTPS link without credentials or up to 32 KB of text, saves it for review and never fetches it.
- Files are read with a size bound from the open handle. Snapshots must name an allowlisted source address.

### Host daemons

- The simulator listener binds `127.0.0.1` on a random port. The private listener binds only the computer's tailnet address with TLS.
- Every request needs the exact `Host` header, no `Origin`, no transfer encoding and one bearer secret compared in constant time. This stops other local web pages and DNS rebinding.
- Grants cover one job and one page, expire in ten minutes, and separate control from read-only status. Pairing allows five attempts at an eight-digit code.
- Six connections at most are served at once, each with a five-second socket timeout.
- The host fetches only allowlisted pages, without redirects, up to 2 MB. Chromium renders the saved copy in Docker with JavaScript off, no network, a read-only filesystem, no capabilities and a non-root user.
- Job folders are created with mode `0700`.

### Hosted computer tasks

- Everything a hosted session returns is untrusted: answers, step titles, request reasons, origins and file names. Hidden characters are stripped, lengths are bounded and the card labels it. Addresses in an answer are shown as what the answer cites, not as pages Blot saw.
- An origin request shows the exact origin. Blot offers **Allow once** only for a plain `http` or `https` origin with no user name, path or query. Anything else can only be denied. The choice covers that one task. Blot saves no allowed origin for later tasks and has no “always allow”, so every task asks again.
- A sign-in request is offered only for an origin the person already allowed in that task. Typed values go straight into one request and are cleared. They are never saved, logged or sent to a model. The task record cannot hold them.
- The only function Blot defines is `ask_user`. Any other function call can only be declined. Replies carry the matching `turn_id` and `call_id`.
- A session is created once. An unknown outcome is looked up by request identifier and never sent again. A reply with an unknown outcome is settled by reading the session.
- Screenshots and downloaded files are stored with complete file protection, excluded from backup, under validated local names. File names from OpenAI never become paths.
- The local test server is reachable only from a Debug build launched with `--computer-test-server`. Tasks from it are labelled as a test server on the card and in saved state.

### Sign-ins in OpenAI’s vault

- Off by default twice: once per account (**Use in background jobs**) and once per task. Neither is implied by connecting a server or an API key.
- The sign-in sent to OpenAI is a separate one made for that purpose. The tokens the iPhone uses are never sent to OpenAI, and the check for that runs over every request body in `Tests/VaultChecks.swift`.
- A sign-in is sent only in the body of `POST https://api.openai.com/v1/vaults/{id}/credentials` and its update. The endpoint is compared before a request is built, so the Debug test server and any other address are refused. Redirects are never followed.
- A session request names a vault and a credential. It has no `authorization` value and no headers. Tasks, the archive, exports and logs hold identifiers, never tokens.
- What Blot handed over is kept in one Keychain item per account, local account slot and workspace, this device only, and is read only to revoke it. Blot never refreshes it.
- A vault is used or deleted only when the current API key is known to reach it: the same organization and the same project. OpenAI documents no project field, so when none is reported only the very key that made the vault counts, matched by a one-way mark. An unknown organization owns nothing, and turning this on is refused.
- After a lost reply to creating a vault, an empty lookup is not taken as proof. The record stays listed to try again or forget, and blocks deleting the key.
- Disconnecting an account also revokes the sign-ins other local accounts handed over for it and leaves their vaults listed there, since only their keys can delete them. A disconnect during setup removes what setup stores.
- The `mcp` tool in the [session reference](https://developers.openai.com/api/reference/resources/beta/subresources/agents/subresources/sessions/methods/create) has no `require_approval` field (read 2027-01-01), so Blot sends none. Whether OpenAI asks before each call is unverified. Until it is, the limits are the per-task choice and `allowed_tools`.
- Only tool names the person saw as read-only are placed in `allowed_tools`. Unmarking a tool on the phone removes it from later jobs. Nothing is added without a new consent.
- An MCP approval request can be approved only for a listed tool on a server chosen for that task. Anything else can only be denied.
- Turning it off, disconnecting the account or deleting the API key deletes the vault first. A deletion OpenAI does not confirm stays visible and blocks deleting the key.

### Scheduled jobs

- A job can be created only from a finished task with an answer, by the person, in a sheet that names the time, who pays, the limits and that alerts may be late. No model output can create, resume or change a schedule. The agent does not get OpenAI’s `automations` tool.
- The schedule is created once. An unknown outcome is looked up by identifier and never sent again. Run now, pause, resume and delete are each sent once and settled by reading OpenAI’s state.
- The previous result sent back for comparison is model output. It is stripped of hidden characters, bounded to 4,000 characters and sent as its own message, apart from the request, inside a boundary made at random for that one call. Any copy of the boundary is removed from it first, and the instructions say it is never an instruction. Its links are shown only when they point at a public host, checked again each time the log is drawn.
- A schedule can outlive Blot’s record of it, after a reinstall or on another device. When the key is saved and when jobs are checked, Blot lists the key’s schedules and shows those carrying its name and a job ID that this iPhone has no job for, each with Delete. It never deletes one unasked. A schedule renamed or made elsewhere is not shown.
- Run now waits for any check already in flight, then reads the run log itself before counting today’s runs, and starts one run per job at a time.
- A run’s outcome is untrusted. “No changes reported” is recorded only for an explicit `Changed: no` from a completed turn with a final answer and no stated gap. Every other state is shown as a change, a request for the person or “Couldn’t check”.
- Alerts follow the channel’s alert setting and quiet hours, like every other routine.
- Alert text is fixed and carries no request, site, answer or job name. One notification per job replaces the earlier one.
- A channel with a scheduled job cannot be erased until the job is deleted, because the job is the only control for a schedule that keeps billing.

## Residual risks

- **The optional API key is a long-lived secret on a phone.** OpenAI’s [general key guidance](https://developers.openai.com/api/docs/guides/api-keys) says to keep API keys out of mobile apps and route requests through a backend. That advice protects a developer’s key shipped to many people’s devices. Blot ships no key and runs no backend to hold one. The key here belongs to the person, is typed in by them, pays only from their own API organization and is stored in one Keychain item marked `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` with synchronization off, so it is not in iCloud Keychain, backups restored to another device, the archive or exports. The risk that remains is real: anyone who extracts it from an unlocked, compromised phone can spend on that project until it is revoked. Create a dedicated project for Blot, give its key only `api.agents.read`, `api.agents.write` and `api.responses.write`, set a spend limit on that project, and revoke the key at platform.openai.com if the phone is lost.
- **Read-only browsing is an instruction, not an enforced control.** Blot tells the agent not to submit, buy or post. After the person allows an origin, OpenAI’s hosted browser can click and type there without asking Blot again. Blot cannot detect or block a form submission. A hostile page can try to persuade the agent to act. Allow only sites where that is acceptable.
- **A hosted session keeps running without the phone.** Deleting the key or losing the phone does not stop it. The per-task limit is best effort.
- **A sign-in in OpenAI’s vault is outside Blot’s control.** OpenAI connects to the server itself, so Blot cannot see a call, recheck a tool’s inputs or filter the server’s own descriptions. The sign-in may permit more than the listed tools use. Other keys in the same OpenAI project can attach the vault. A task that both reads a connected server and browses could be led by a page to repeat what it read. After OpenAI refreshes the sign-in, revoking it at the server is best effort, so also remove Blot’s access in that account’s settings.
- **Live Agents API behavior is unverified.** Parsing and state handling follow the documentation and a scripted transport only.
- **A job whose channel is deleted on another device.** Jobs are not synced, so the other device can’t see one. The job is kept here as Needs you and its schedule is deleted or paused at OpenAI when this iPhone next syncs, which can be late.
- **A scheduled job keeps spending without the phone.** OpenAI reported no cost for a live run, so Blot keeps no dollar total for a job. Each run carries its own best-effort spend limit and Blot refuses **Run now** past three runs a day, but a lost or switched-off phone does not stop a job. The spend limit on the key and project is the only hard ceiling, and revoking the key at platform.openai.com is the only remote stop.
- **A wrong “no change” hides a change.** Change detection rests on the agent’s own statement. A page can try to persuade the agent to report no change.
- **A poisoned result can persist.** The last result is sent back to later runs as data. Text a page planted in one answer reaches the next run’s input until a later result replaces it.

- **Injected text can still mislead an answer.** Labels and stripping reduce this. They cannot prevent a model from repeating false claims from a source. Blot limits the consequence to a wrong answer the person reads.
- **An opened page learns the phone's network address** and that someone asked for that page. Blot sends no cookies or sign-in. Pages are opened only after the channel allows it.
- **Hidden page text is removed only when the element itself says so** in the attributes and inline styles listed above. Text hidden by a stylesheet rule, by a script, by a colour that matches the background, or by an inline style Blot does not recognize still reaches the model as labelled evidence.
- **Page reading checks the connected address after the response.** A name that changes between lookup and connection can cause one TLS handshake with a private address. The GET is sent only if that host presents a certificate the system trusts for the public name, and its response is never read or sent to the model.
- **A shortcut can prefill a draft.** An automation someone else wrote can put text in a composer. The person still reads and sends it.
- **Visible homoglyphs and misleading wording** in titles are not altered. Blot removes only characters a review cannot show.
- **A citation can carry text in its path or query.** Opening one contacts that site with whatever the address contains. The host is shown before the tap.
- **Keychain items outlive the app.** iOS keeps them after deletion, so reinstalling restores the previous sign-in. Sign out before deleting the app or handing over a phone. Clearing on first launch is not implemented because a launch before first unlock cannot distinguish a new install, and a wrong guess would destroy valid credentials.
- **Keychain service names are fixed strings** and do not follow a fork's bundle identifier. Isolation still holds because each app has its own access group.
- **Local history is protected by iOS file protection only.** Anyone with the unlocked phone can read it.
- **Host availability.** A process on the computer, or another tailnet device, can hold the six connection slots and delay a phone. It cannot read or control jobs.
- **The host trusts its user account and Docker.** Anything running as that user can read saved pages and control containers.
- **Imported snapshot files are unverified.** A person can edit the claimed source and time. Blot labels them as such.
- **Apple frameworks parse untrusted PDFs, images and speech.** Blot bounds sizes and relies on system updates.

## Remote MCP sign-in

`Blot/ConnectorAuth.swift` follows [MCP authorization, revision 2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization). Every document and reply from a resource or authorization server is untrusted.

- **Public client only.** No secret is bundled, requested or stored. A registration reply that includes one is refused.
- **Discovery cannot redirect trust.** Requests use the no-redirect, no-cookie session. Metadata must come from the address asked for, be at most 64 KiB and name plain HTTPS endpoints. The protected resource document is fetched only from the two well-known addresses the endpoint implies and its `resource` must equal this endpoint, apart from a trailing slash, so a token’s audience is never wider than the server the person typed. `WWW-Authenticate` is parsed as whole parameters with quoted strings, and a malformed or duplicated parameter stops discovery. The issuer must match exactly. Sign-in stops without advertised `S256`.
- **Least scope.** With no scope in the 401, only scopes whose names show they are read-only are requested, or none. A scope that writes or can’t be classified is never added silently: the card warns plainly, shows what Blot uses beside what the sign-in permits, and `OAuthConnections.begin` refuses without the person’s separate confirmation. A token reply wider than the request is revoked and discarded at sign-in and at refresh. Names are a server’s claim, so this narrows a request and proves nothing.
- **No private hosts.** Reserved names and names resolving to loopback, private, link-local, carrier NAT, unique local or multicast addresses are refused before a request and again for the peer that answered. A DNS answer that changes between the check and the connection is caught only by the second check, after the request was sent. Hosts beyond the server and sign-in page appear on the consent card.
- **Single-use attempts.** A sign-in attempt is recorded when it begins, consumed by its first callback, good or bad, and expires after ten minutes. The redirect scheme is lowercased and compared without case.
- **Reconnect is bound.** Signing in again must reach the same issuer and resource. Blot cannot verify that the same account was chosen and says so.
- **Nothing orphaned.** Tokens issued to a sign-in that is then cancelled, fails to save or is refused are revoked where the server supports it. Disconnect and expiry wait for a running refresh.
- **Views hold no tokens.** Screens receive `OAuthAccount`, a summary without tokens. Keychain items are device-only, non-synchronizing and in the data protection keychain.
- **Tool identity.** Each account’s tools get their own namespace, and a person’s read-only mark is bound to a fingerprint of the tool’s name and reduced schema, so a changed tool loses its mark. Server-chosen names and schemas remain a prompt-injection channel that needs review before these tools are offered to a model.
- **Consent first.** Discovery sends no credentials and registers nothing. Registration and the browser come only after the person approves the card.
- **Callback.** The redirect uses the app’s private scheme inside `ASWebAuthenticationSession`, which delivers it to this app only. `state` is checked first, then `iss`. Duplicate parameters, a fragment or another address are refused. The browser session is private, so no cookies are shared with Safari or another account.
- **Audience.** The `resource` parameter is sent on the authorization and token requests. A token is released only for the exact endpoint stored with it, in an Authorization header, and never to the authorization server except for refresh’s own secret and revocation. A readable token that names another audience is discarded. Blot cannot inspect an opaque token, so the server remains responsible for rejecting tokens issued for another audience.
- **Rotation.** One actor serializes refresh. A rotated refresh token is saved before any caller continues, and a disconnect waits for a running refresh so the newest token is the one revoked.
- **Revoked grants.** A refused refresh removes the tokens and leaves only the non-secret record, so the screen can ask the person to sign in again to the same account. Blot never switches accounts by itself.
- **Read-only.** Only tools annotated `readOnlyHint: true`, or marked by the person, are callable. A contrary annotation always hides a tool. Annotations are a server’s claim. A dishonest server can label a write as read-only, which is why these tools are not offered to a model yet and why the screen says a mark cannot be checked.
- **Server text.** OAuth error descriptions, tool descriptions and server instructions are never displayed or sent to a model. Scope names and tool names are shown, restricted to printable ASCII.

Residual risks: a custom scheme can be claimed by another installed app for ordinary links, although not inside the system sign-in session. Dynamic registration is open to anyone, so the client ID identifies nothing. The Keychain store, sign-in sheet and screens are unverified on a device.

## `Blot/GitHubConnection.swift`

This file belongs to the private GitHub connection, which is under separate review and was not changed here. Notes from reading that proposal:

- Device-flow tokens stay in a Keychain item per connection with the same accessibility as ChatGPT credentials. The description of the secret type is redacted. Good.
- Authorized requests are limited to `api.github.com` paths and refuse a caller-supplied `Authorization` header. The host comparison uses the decoded host. Comparing the encoded address prefix, as `Untrusted.publicHost` does, would be stricter.
- The refresh token has no length bound, unlike the access token.
- A public client cannot revoke a grant upstream. Disconnecting deletes local credentials, and the person must revoke on GitHub to end access there. Keep this visible in the disconnect flow.
- Private commit and pull request titles should keep passing through `PublicHistory`'s title handling so the hidden-character and one-line rules apply to private repositories too.

## Tests

`Tests/ScheduleChecks.swift` covers scheduled jobs: no job before a first success, one creation with an unknown outcome, unchanged runs that leave a receipt and no alert, failed, skipped, unknown and missing runs that never read as no change, the limit on each run, three runs a day, a cost that is never shown as $0, key removal that stops runs first, alert text with no content, and the same flow over HTTP against `scripts/agents-test-server.py`.

`Tests/ComputerChecks.swift` covers hosted computer tasks: a single creation with an unknown outcome, malformed events, reconciliation after relaunch, the origin approval round trip, key storage and deletion, and the absence of the key and site passwords from saved state and request bodies.

`Tests/SecurityChecks.swift` runs in `scripts/test.sh`. It covers hostile tool requests and loops, hidden characters in attachments and calendar copies, forged GitHub rows and links, deceptive citation hosts and automatic channel scope. Callback, share inbox, snapshot, documentation and host tests live beside their features in `Tests/` and `Host/test_*.py`.
