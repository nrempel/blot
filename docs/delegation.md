# Delegation: giving a worker its own computer

Status: **decision document for Milestone 3. Nothing here is implemented or enabled.** Blot does not provision a hosted computer today. This document inventories what exists, compares the options, and ends with a recommendation, a minimal first slice and the decisions the maintainer must make.

It follows the [product experience](../PRODUCT.md#give-a-worker-its-own-computer), the [architecture](../ARCHITECTURE.md#leaving-the-app) and the [contributor rules](../AGENTS.md). Provider facts were read from the linked official pages on 2027-01-01. They were **not exercised with any account**: treat every capability and price as a documented claim until the first slice verifies it, and re-read the pages before relying on them.

## What Milestone 3 requires

From [PRODUCT.md](../PRODUCT.md#milestones-and-evidence):

- Two remote workers, each with an isolated computer and browser.
- Each continues after the iPhone app is terminated and returns an artifact.
- Reopening reconnects to the same job without duplicate actions.
- One worker needs a private browser handoff. The person takes control, hands back and sees what resumed while the sibling continues.

And from the product contract: show where work runs, whose compute it uses and what access it needs before starting. Keep files, cookies and sessions isolated between jobs by default. Blot is free and open source, bundles no developer API key, never falls back to developer-funded inference and keeps no persistent user credentials on Blot servers.

## What already exists

The [local host experiment](../Host/README.md) already covers part of the job protocol on a developer's own machine. It is the starting point, not something to rebuild.

| Need | Exists today | Missing |
| --- | --- | --- |
| Isolated browser per job | One detached, read-only, networkless Chromium container per job with separate files, under rootless Docker. | Shared host kernel. No hardened sandbox, no interactive or signed-in browsing. |
| Client-chosen job ID, no duplicate start | The client creates a UUID, a repeated submit checks the existing job, and a missing status never starts a replacement. | Only one job kind: snapshot one approved public page. |
| Continue after the app closes | Jobs run detached from the listener and survive its restart. A simulator check covered relaunch and reconnect. | Not verified on a physical iPhone outside a private network. No hosted location. |
| Pairing and scoped grants | One-time pairing over private HTTPS, short-lived single-page grants, optional read-only return access. | Debug only. No production pairing, expiry policy or security review. |
| Step in and hand back | Choose a screen of a static copy and hand back to text extraction. | No live session, no pause of running automation, no sensitive input. |
| Model reasoning on the host | None. The host has no AI connection or credential. | Any unattended reasoning. See [the plan boundary](#the-chatgpt-plan-boundary-for-unattended-work). |

The host's own [limits](../Host/README.md#limits) say a production service needs a hardened sandbox, authenticated pairing, scoped grants, recovery after host loss, expiry, cleanup and independent review. Those are the gaps this document addresses.

## Three separate questions

Most confusion about "hosted workers" comes from merging three choices that have different owners and rules:

1. **Where the computer runs**: the person's Mac, a sandbox in the person's own provider account, or a machine someone else operates.
2. **Where the model loop runs**: on the iPhone while Blot is active, or on a runtime that can keep calling the model unattended.
3. **Where credentials live**: the ChatGPT grant, any compute-provider key, and website logins inside the remote browser are three different secrets.

The options below answer the first. The [plan boundary](#the-chatgpt-plan-boundary-for-unattended-work) constrains the second. [Credentials](#isolation-and-credentials) covers the third.

## The ChatGPT plan boundary for unattended work

This is the hardest constraint, so it comes first. Sources: the [Sign in with ChatGPT terms](https://openai.com/policies/sign-in-with-chatgpt-terms/), [overview](https://developers.openai.com/siwc/token-sharing-open-source), [self-hosted VMs](https://developers.openai.com/siwc/token-sharing-open-source/self-hosted-vms), [token reference](https://developers.openai.com/siwc/token-sharing-open-source/token-reference) and [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations).

What the documents say:

- Persistent storage of authentication tokens must be local and under the user's control, "not in a remote or managed environment".
- Requests must originate from the user's local runtime or "a remote runtime only that user controls".
- Background use needs the user's express consent. Tokens cannot be pooled, and one person's plan cannot serve another's requests.
- The published flow covers open-source and locally hosted apps. A paid or remotely hosted app is directed to an [interest form](https://openai.com/form/sign-in-with-chatgpt-interest/) instead.
- A self-hosted VM is a documented agent host: create a separate host ID for it, finish OAuth locally, move the protected credential over a secure channel such as SSH and let the VM own later refreshes. Host-specific usage attribution and revocation for transferred sessions "are not yet available".
- Access tokens last one hour. Refresh tokens last 30 days and rotate on every refresh, so two runtimes must never refresh the same credential.
- The plan route excludes native computer use, Code Interpreter, hosted MCP and connectors, `tool_search` and the `background` request field. Function and custom tools and image input are supported.

What follows for Blot:

| Runtime | May it hold the ChatGPT grant and call the model unattended? |
| --- | --- |
| iPhone | Yes while the app can run. A suspended app cannot. |
| Mac the person owns | Yes under the self-hosted pattern, as its own agent host with express consent for background use. Not exercised in Blot. |
| VM in the person's own provider account | Plausibly "a remote runtime only that user controls", but it is also a managed environment. **Unconfirmed. Do not enable without an answer from OpenAI.** |
| Computer operated by the Blot project or any third party for many users | No under the published terms. Needs the interest-form route and a written answer. |

Consequences:

- **A hosted computer is a tool executor, not an agent.** It runs bounded steps that the iPhone already reviewed and issued. It holds no ChatGPT credential and makes no model request.
- **Unattended reasoning has exactly one documented home today: a runtime the person controls.** The paired Mac is the only candidate this document recommends pursuing for it, and only as a later, separately gated capability.
- **Browser control cannot use OpenAI's native computer-use tool on the plan route.** It has to be Blot's own function tools (navigate, read, click a described target) executed by the host, with screenshots sent as image input only where the model accepts them. This is unverified.
- **No API fallback.** The [Agents API sandboxes and computer use](providers.md#an-isolated-computer-and-browser-for-a-worker) need separate API authorization and funding. A ChatGPT grant must never switch to that route silently.
- On an exhausted allowance the remote job keeps its state and stops issuing new steps. The app shows the plan state with the documented [Manage usage](https://developers.openai.com/siwc/ui-ux-guidelines) link. Nothing is retried on another route.

So "work continues after the app closes" means two different things, and the interface must say which applies:

- **Bounded job** (any location): the steps already issued keep running to their deadline and leave an artifact. Available without any ChatGPT credential off the phone.
- **Unattended agent** (person-controlled runtime only): the worker can also decide its next step while the phone is away.

## Options

### A. The person's own Mac

Extend the existing host. Replace the shared-kernel Docker container with a per-job lightweight VM, for example Apple's open-source [`container`](https://github.com/apple/container) (Apache-2.0, Linux containers as lightweight virtual machines, Apple silicon, macOS 26 or later). A self-hosted streaming browser such as [Neko](https://github.com/m1k1o/neko) (Apache-2.0, WebRTC) or [noVNC](https://github.com/novnc/noVNC) (MPL-2.0 core) can provide takeover.

- **Pays**: the person, with hardware they already own. No account and no metered bill.
- **Fits**: every credential rule, fully open source, and the only location with a documented path to unattended reasoning.
- **Does not fit**: PRODUCT.md requires the ordinary hosted experience to work from an iPhone alone. The Mac must be awake and reachable, and reaching it away from home needs a private network or relay that Blot does not provide.

### B. A sandbox in the person's own provider account

The phone calls the provider's API directly with the person's own key and starts one microVM per job from a public, open-source image containing the same job runner as option A.

[E2B](https://e2b.dev/docs/sandbox) is the strongest documented fit:

- Each sandbox is an isolated Linux VM. The [runtime](https://github.com/e2b-dev/runtime) is Apache-2.0, uses Firecracker microVMs and can be self-hosted, including on a single Linux host with KVM.
- [Metadata and listing](https://e2b.dev/docs/sandbox/list) let a client find a running or paused sandbox by its own job ID. [Pause and resume](https://docs.e2b.dev/sandbox/persistence) keep filesystem and memory.
- The [desktop template](https://docs.e2b.dev/template/examples/desktop) is Ubuntu with XFCE streamed through noVNC, which gives a takeover surface.
- [Outbound network](https://e2b.dev/docs/sandbox/internet-access) can be switched off or restricted with allow and deny lists. Current SDKs [authenticate access](https://e2b.dev/docs/sandbox/secured-access) to the in-sandbox controller.
- [Pricing](https://e2b.dev/pricing): Hobby is free with a one-time $100 credit, sessions up to 1 hour and 10 concurrent. Pro is $150 a month with sessions up to 24 hours. Usage is per second: $0.000014 per vCPU and $0.0000045 per GiB of memory.

Trade-offs: the person must create a provider account and give Blot a key, which is setup the product wants to avoid. Whether E2B offers public-client OAuth or scoped, revocable keys suitable for a phone was **not verified**. The hosted service is a proprietary operation of open-source code.

### C. A managed browser service in the person's own account

Browser only, no general workspace.

- [Browserbase](https://www.browserbase.com/pricing): Free includes 1 browser hour with 15-minute sessions. Developer is $20 a month with 100 hours, then $0.12 an hour. Startup is $99 a month with 500 hours, then $0.10 an hour. It documents an embeddable interactive or read-only [live view](https://docs.browserbase.com/platform/browser/observability/session-live-view) including a mobile viewport, [keep-alive](https://docs.browserbase.com/platform/browser/long-sessions/keep-alive) across disconnects on paid plans only, a [6-hour maximum session](https://docs.browserbase.com/platform/browser/long-sessions/timeouts) and [contexts](https://docs.browserbase.com/platform/browser/core-features/contexts) that persist cookies. The service is closed source, and a free account cannot survive a disconnect, so it cannot meet Milestone 3 without a paid plan.
- [Steel](https://steel.dev/pricing): Launch is $0 plus usage with $30 of one-time credit, $0.10 a browser hour and sessions up to 1 hour. Scale is $250 a month at $0.08 an hour. The [live view](https://steel.dev/docs/observability/live-view) streams over WebRTC and can hand control to a person. [Steel Browser](https://steel.dev/docs/self-hosting/docker) is Apache-2.0 and self-hostable, but runs one session per instance and does not check an API key, so anyone who can reach its ports controls the browser. It needs its own isolation and authentication wrapper.

### D. Self-hosted open-source infrastructure

Someone runs the open-source stack: the E2B runtime, or [Firecracker](https://github.com/firecracker-microvm/firecracker) or [gVisor](https://github.com/google/gvisor) (both Apache-2.0) under a small job API, with Neko or noVNC for takeover.

- Run **by the person or a fork's operator**, this is option A on a Linux server: same protocol, same rules.
- Run **by the Blot project for everyone**, it needs funding, abuse handling, an on-call operator and an independent security review. It also puts many people's browser sessions on project-operated machines. It cannot hold ChatGPT grants. The project has no funding source that fits "Blot is free" and "never developer-funded inference", and the terms require that people can use their plan through Blot without paying Blot.

Generic container hosts can run the same image but were not evaluated for isolation: [Cloudflare Containers](https://developers.cloudflare.com/containers/pricing/) bills active time at $0.000020 per vCPU-second and $0.0000025 per GiB-second on the $5 Workers plan, and [Fly Machines](https://fly.io/docs/about/pricing/) lists a shared 2-vCPU, 2 GB machine at $13.39 a month, billed per second, with stopped machines at $0.15 per GB of root filesystem a month.

### Rejected

- **Daytona**: [pricing](https://www.daytona.io/pricing) is competitive, but its [public repository](https://github.com/daytonaio/daytona) is archived and states that core development moved to a private codebase. That fails the open-source requirement.
- **OpenAI-hosted sandboxes and computer use**: API-funded and outside the plan route. See [providers](providers.md#an-isolated-computer-and-browser-for-a-worker).
- **A Blot-funded shared pool as the default**: see option D.

### Comparison

| | A. Own Mac | B. Own E2B account | C. Own browser-service account | D. Project-operated |
| --- | --- | --- | --- | --- |
| Works from iPhone alone | No | Yes, after account setup | Yes, after account setup | Yes |
| Who pays | Person's hardware | Person, metered | Person, subscription or metered | Project or donors |
| How the person authorizes | Pair once, approve each job | Connect account, approve each job with its cost ceiling | Same | Sign-up, quota and abuse controls |
| Isolation per job | Lightweight VM (to build) | Firecracker microVM | Provider-defined, closed | Whatever the project builds and audits |
| Blot servers hold user credentials | No | No | No | Browser sessions live on project machines |
| Survives app termination | Yes while the Mac is awake | Yes to the session limit | Paid plans only (Browserbase) | Yes |
| Find the same job again | Job ID on host | Job ID in sandbox metadata | Session ID | Job ID |
| Takeover surface | Neko or noVNC (to build) | noVNC desktop stream | Embedded live view | Neko or noVNC (to build) |
| Unattended model reasoning on plan | Documented pattern, unexercised | Unconfirmed | No | No |
| Open source | Entirely | Runtime and image yes, hosted operation no | Browserbase no, Steel browser yes | Entirely |
| Workspace beyond a browser | Yes | Yes | No | Yes |

## Design

These rules apply to every location. They extend the existing host protocol instead of replacing it.

### One protocol, several locations

Define a small **worker host protocol**, the current `submit`, `status`, `stop` and artifact calls plus control leases, and implement it once in an open-source job runner. The Mac, a self-hosted server and a provider sandbox all run that runner. The app stores the location with each assignment and shows it on the worker: *On your Mac*, or *On E2B, your account*. Adding a provider is a small adapter that creates, finds and destroys a machine. No provider SDK, key or identifier is bundled, and a fork can point at its own host or template.

### Who pays and consent

Before the first job in a location, and again whenever the terms change, show:

- Where it runs and whose account or machine it uses.
- What it may reach: named origins, whether sign-in is allowed, whether anything is sent to the model.
- The ceiling: maximum run time and, for a metered provider, an estimate from the published rate marked as an estimate. The person's bill is between them and the provider. Blot never holds a payment method.
- How to stop it and when the machine and its files are destroyed.

Each job carries a hard deadline enforced by the runner and by the provider timeout, so a lost phone cannot leave a machine billing indefinitely. Paused or retained machines are listed with their age and a destroy action. Each capability is gated separately: location, interactive browsing, signed-in browsing, unattended reasoning. Approving one does not enable another.

### Isolation and credentials

- **One job, one machine, one browser profile.** Nothing is shared between siblings. The machine is destroyed at the end of the retention window. Persistent provider features such as saved browser contexts and profiles stay off by default.
- **ChatGPT grant**: stays in the iPhone Keychain. It is never sent to a provider sandbox or any project-operated machine.
- **Provider key** (options B and C): in the Keychain, one item per provider and account, sent only to that provider. Never to the model, the sandbox, logs or screenshots. Disconnect stops running jobs after confirmation, destroys machines, deletes the key and tells the person to revoke it at the provider where Blot cannot.
- **Per-job token**: the phone generates it and passes it at creation. The runner accepts only that token, scoped to one job, and it expires with the job. Read-only return access stays separate, as in the current experiment.
- **Website sessions**: cookies typed during takeover exist only inside that job's machine and are destroyed with it. On options B and C they sit on the provider's infrastructure under the person's account. Say so before a signed-in session starts. They never reach a Blot server because there is none in the path.
- **No Blot control plane.** The phone talks to the provider and the runner directly. The only service that might be needed later is a notification relay, which would carry opaque identifiers only.
- **Untrusted content**: pages and files are untrusted. The runner enforces the origin list, deadline and step policy itself. Model output cannot widen them.

### Continuing after the app closes, and coming back

1. The phone creates the job ID and the per-job token and persists both with the assignment **before** any network call.
2. It creates the machine with the job ID attached as metadata, then submits the reviewed steps to the runner. Submit is idempotent on the job ID.
3. The runner appends every step to a journal: *intended* before acting and *confirmed* with its evidence after.
4. On return the phone looks up the machine by job ID and reads the journal. It shows the last confirmed step and when the host last answered.
5. If creation or submission had an unknown outcome, the phone looks up by job ID first. It never creates a second machine for an assignment whose first attempt is unresolved.
6. If the host cannot be reached, the worker shows *Last checked in* with the time and offers **Check again** or **Stop**. Starting a replacement is a separate, explicit action that first verifies or destroys the original.
7. A step that is *intended* but not *confirmed* is an uncertain side effect. The runner does not repeat it. The worker asks the person to verify the destination.
8. The phone is the single execution owner of the assignment. A second device may read status but cannot submit steps until ownership is transferred explicitly.

Notifications are optional and deferred. Without them the app reconciles on launch. A foreground task may extend a visible run using [`BGContinuedProcessingTask`](https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask) (iOS 26), but correctness must not depend on it.

### Take control and hand back

1. The runner reaches a step it may not perform, such as a sign-in, a CAPTCHA or a consent screen, and records `needs-person` with the reason and the current origin.
2. The worker explains why and shows the destination. **Take control** appears only when the location has a live interactive stream.
3. Granting control issues a short-lived **control lease**. While it is held the runner sends no input and takes no screenshot, and says so in its status.
4. The stream opens in a separate sheet, directly between the phone and the machine. Keystrokes never enter the conversation, the model request, the journal or any log.
5. **Hand back** ends the lease. The runner does not replay the interrupted step. It observes the page again, records the origin and title and confirms in the channel what resumed. A screenshot taken after handback may contain private content, so it needs the person's approval before it is sent to the model.
6. **Stop** ends the job and destroys the machine. A lease that expires with the app closed leaves the job paused, not resumed.
7. The sibling worker has its own machine and journal and is unaffected throughout.

Where a location has no interactive stream, the existing static screen choice stays available and the worker explains why live takeover is not offered.

### Costs

Estimates from published rates. They exclude taxes, egress and storage and were not measured.

| Location | Published rate | Ten-minute job | Notes |
| --- | --- | --- | --- |
| Own Mac | None | $0 | Electricity and an awake Mac. |
| E2B, 2 vCPU and 2 GiB | $0.000037 a second, about $0.13 an hour | about $0.02 | The free tier's one-time $100 credit is roughly 750 hours at this size. |
| E2B, desktop default 8 vCPU and 8 GiB | $0.000148 a second, about $0.53 an hour | about $0.09 | Choose a smaller size explicitly. |
| Browserbase Developer | $20 a month including 100 hours | Within the plan | Keep-alive needs a paid plan. |
| Steel Launch | $0.10 a browser hour | about $0.02 | One-hour sessions. |

A job that idles in takeover bills for the whole wait, which is why the deadline and lease expiry are mandatory.

### Open-source requirements

- The job runner, machine image definition, protocol and any relay are MIT and live in this repository. The image builds from public sources with no private registry.
- Dependencies considered are permissive or file-level copyleft: E2B runtime, Steel Browser, Firecracker, gVisor, Neko and Apple `container` are Apache-2.0, and noVNC's core is MPL-2.0. [KasmVNC](https://github.com/kasmtech/KasmVNC) is GPL-2.0 and should stay a separate, unmodified process if used at all.
- No location may be the only way to use the feature if its server side is closed. A closed managed service may be an optional adapter next to an open, self-hostable one.
- No bundled keys, project-specific account IDs or template IDs. Everything is configurable by a fork.

## Maintainer decision, 2027-01-01

The maintainer chose a different route from the recommendation below, which is kept as the record of the analysis. The agent’s computer, browser, long-running jobs and scheduled jobs use OpenAI’s Agents API with an optional API key from the person’s own OpenAI API organization. There is no user-owned runner, no E2B adapter and no Blot server. The model loop for these tasks runs on OpenAI under the API account, not under the ChatGPT plan, so the plan boundary above does not apply to them. Chat stays on the ChatGPT sign-in and never falls back to the key.

This answers decisions 1 (the person pays OpenAI), 2 (one key step, shown only when a task needs a computer), 3 (OpenAI-hosted environment first, others by configuration), 4 (a guided Release flow for a restricted, device-local key) and 9 (no relay, reconcile on launch, foreground and background refresh). Decision 7 is narrowed: a sign-in is handed to the person per request and never saved by Blot.

The first slice is one read-only browser task. See [providers](providers.md#use-a-computer-through-the-agents-api) for the exact calls, the limits and what is unverified. Writes and purchases are forbidden by instruction only. OpenAI’s origin approval does not confirm individual actions, so Blot cannot enforce read-only browsing inside an allowed site. You can repeat a finished task once. [New schedules](providers.md#scheduled-jobs-through-agents-api-automations) are blocked until OpenAI supports a spending limit per run. [Vault-backed connectors](providers.md#connected-servers-in-hosted-jobs) await live verification. Self-hosted environments are planned. A site request offers **Allow for this task** or **Deny**. It does not grant access for later tasks in the channel.

## Recommendation

1. **Hosted computers execute bounded, reviewed jobs and never hold the ChatGPT grant.** The model loop stays on the iPhone for hosted locations.
2. **Specify one worker host protocol and one open-source runner**, grown from `Host/`, with the journal and control lease described above.
3. **Offer two locations for Milestone 3**: the person's own Mac, and a Firecracker sandbox in the person's own E2B account. E2B is preferred over browser-only services because the same Apache-2.0 runtime can be self-hosted, it gives a workspace as well as a browser, and its documentation places no paid-plan condition on a sandbox outliving its client.
4. **Do not operate project-funded compute** until there is a funding decision, an abuse plan and a security review.
5. **Treat unattended reasoning as a later capability on the person's own Mac**, after a written answer from OpenAI about remote runtimes.

The honest cost of this recommendation is one setup step on the iPhone-only path: connecting a provider account. That conflicts with "without provisioning" in spirit and is the first decision below.

## Minimal first slice

Prove the protocol and the lifecycle with no new trust in anything. Each step is gated and stops if its check fails.

1. **Runner and protocol, local only.** Add the step journal, deadline and control lease to the existing runner, with a job kind that reads two or three approved public pages in sequence. Portable tests cover idempotent submit, unknown-outcome recovery, an *intended* step that is never replayed, lease expiry and sibling isolation.
2. **One hosted adapter behind a Debug capability gate, off by default.** The developer supplies their own E2B key at run time. Create by job ID, find by metadata, enforce the timeout, destroy on completion. No signed-in browsing and outbound access limited to the approved origins.
3. **Verify on a physical iPhone**: start two jobs, terminate the app, wait, relaunch, and confirm both reconnect to the original machines with their artifacts and that no second machine was created. Repeat with the network dropped during creation.
4. **Takeover on a public page only**: open the stream, scroll, hand back, and confirm the runner sent no input during the lease and re-observed afterwards, while the sibling finished.
5. **Record** the provider version, measured cost, latency and every failure in [progress](progress.md). Only then consider a Release gate, signed-in takeover or the Mac VM.

Not in the slice: notifications, signed-in sessions, saved profiles, unattended reasoning, any project-operated service.

## Decisions for the maintainer

Each has a reversible default that the recommendation assumes.

1. **Who pays for hosted compute?** Default: the person, through their own provider account. Alternative: a project-funded or donated pool, which needs a funding source, abuse controls and an operator.
2. **Is a provider-account step acceptable for "works from an iPhone alone"?** Default: yes for Milestone 3, stated plainly in the interface. Alternative: hold the milestone until a no-setup route exists.
3. **Which provider is the first hosted adapter?** Default: E2B. Alternatives: Steel (browser only, open-source browser) or Browserbase (closed, paid plan needed).
4. **How does the app receive a provider key?** Default: Debug-only key entry until the provider's OAuth or scoped-key options are verified. A Release flow that asks people to paste a long-lived key needs an explicit decision.
5. **Ask OpenAI, through the interest form, whether a VM in the person's own cloud account counts as a runtime "only that user controls", and whether a remotely hosted open-source app may use the plan at all?** Default: assume no and keep the grant on the phone.
6. **Does a bounded job satisfy "continues after termination" for Milestone 3, or must the worker also reason while the phone is away?** Default: bounded jobs satisfy it, and the interface labels them as such.
7. **May a remote browser hold a signed-in session on provider infrastructure at all?** Default: no until the public-page slice passes. Then only inside one job, never saved.
8. **Retention**: how long a finished machine and its artifacts are kept before automatic destruction. Default: destroy the machine on completion once artifacts are copied to the phone, and at most 24 hours otherwise.
9. **Is a notification relay acceptable as the project's first operated service?** Default: no relay. Reconcile on launch.
10. **Minimum macOS for the Mac location.** Default: macOS 26 on Apple silicon for VM isolation, with the current Docker path remaining a developer experiment.
11. **Independent security review before any Release gate.** Default: required.

## Verified and unverified

Verified by reading on 2027-01-01: the OpenAI terms and Sign in with ChatGPT pages, provider documentation and pricing pages, and repository licenses linked above, plus this repository's existing host experiment and its documented results.

Unverified: every provider capability in practice, including creation, lookup by metadata, pause and resume, network restriction, stream behavior in an iPhone web view and real cost. Also unverified are a phone-suitable provider authorization flow, lightweight VMs for the Mac location, function-tool browser control on the plan route, any transfer of a ChatGPT credential to a Mac, and OpenAI's position on remote runtimes. No account, key or paid service was used to write this document.
