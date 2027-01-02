# Blot on iPhone

**Give it a task. Keep talking.**

Blot is a free, open-source personal assistant for iPhone. Every channel is a proactive chief of a domain the user defines naturally, revealed through a simple Apple-native interface with progressive disclosure, Liquid Glass and a clean monochrome ink identity. You talk to the same assistant across channels, leave a task, change its direction and pick it up later without retelling the story.

A channel can take on any role the user describes. Its name is for navigation. The user defines what to look after, the decisions to respect, when to take initiative and where to ask first. Carry these responsibilities across tasks without requiring a template or guessing a profession from a name. Proactivity is opt-in after a first win, and the role never grants access to an account or permission to act.

This is the intended experience. Blot is free and open source first, with self-install from GitHub as the primary distribution (an optional App Store build is undecided). The [current build](docs/guide.md#development-status) implements part of this experience. See the [roadmap](ROADMAP.md), [verification notes](docs/progress.md) and [architecture](ARCHITECTURE.md) for what still needs to be proven.

See the [design plan](docs/design.md) for the target interface and the order of work, and the [experience review](docs/experience-review.md) for observed gaps, the next walkthrough and checks for release.

## One picker, your accounts

Sign in with ChatGPT is the no-key default. The [multi-model design](docs/research/multi-model-2027-01-02.md) adds user-owned API keys without a Blot server or user-owned runner.

| Authorization | Who pays | What it powers |
| --- | --- | --- |
| **Sign in with ChatGPT** (required) | Your eligible ChatGPT plan | Ordinary chat, the on-phone agent loop, workers, steering, local Apple tools, phone-side MCP and GitHub connectors, web search, voice, Siri, widgets and iCloud sync. OpenAI's [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) exclude background mode, hosted MCP, Code Interpreter, computer use and hosted sandboxes. |
| **OpenAI API key** (optional) | Your OpenAI API organization | Chat (planned), Agents API computer and browser, and background work. New schedules stay blocked pending a per-run spending limit. |
| **Claude API key** (planned) | Your Claude API organization | Chat and Managed Agents for background research and shell work, not browser clicks. |
| **Grok API key** (planned) | Your Grok account; chat API billing versus plan allowance is still unverified | Chat and Grok Build Cloud Agents for background work and browser use. |

- Tap the model name to choose from one native menu with a payer line. Connecting a key doesn't select it. Only an explicit model choice uses a key for chat; no silent switch of provider, account or payer. Every answer and hosted card names the provider and who pays.
- **Settings → Accounts** shows each account with small capability chips. Reuse the rows inline when needed. **Add key** opens one masked field with **Paste**, live validation, one payer line and **Details**. Connected rows show the account and **Remove**.
- Blot keeps keys per provider and account in device-only Keychain; it never syncs, logs, exports or sends them to models. An opt-in Blot subscription is a [future roadmap item](ROADMAP.md), not part of this rollout.

## Who am I talking to?

Blot is the default name of one personal assistant. The first message needs no setup beyond authorization. Personalization can come later. Keep three questions separate.

| Question | What the user sees | Default |
| --- | --- | --- |
| Where does this belong? | A channel such as Studio | General on first use, then the last conversation |
| What did I ask for? | An assignment such as “Investigate the trial drop” | One inline card for work worth tracking. Ordinary questions get an ordinary answer. |
| Who is doing it? | A worker such as “Checkout review” or “Funnel comparison” | Blot coordinates the work and returns one answer. Only show workers that exist. |

A worker is an AI session handling part of an assignment. A saved specialist is a reusable identity and set of instructions. A routine is the user's agreement about what runs and when. Keeping a specialist never schedules a job.

## The first experience to ship

Start with one complete, read-only investigation. A person should be able to ask a question, move on, change the request and return to a trustworthy answer. A single useful result is worth more than a long list of integrations.

| Moment | What the person sees | What must happen |
| --- | --- | --- |
| First open | A non-scrolling sign-in gate with the ink mark, “What’s on your *mind?*”, and **Continue with ChatGPT** | Explain plan usage on the Continue path. No composer, role or responsibilities, sidebar, channel menu or Settings before sign-in. After sign-in, show up to three starters in an empty General. No Blot account, API key, Mac, project setup or connection checklist. |
| Ask | “What changed in Studio since Friday?” | Use the channel and authorized history to infer the project. Show the date range and timezone used. Ask a short question only if the choice matters. |
| Connect | “I need read access to Studio’s commits and pull requests.” **Connect GitHub** · **Later** | Say which data will reach the selected model provider. Return to the original request after authorization. If declined, offer to work from pasted changes. Never ask for a connector sign-in token. |
| Delegate | A compact “Checking Studio” row expands into sources checked, current activity and Stop | Keep typing and switching channels possible. Display actual progress. Avoid invented percentages, continuous log messages and simulated work. |
| Steer | “Only include checkout changes.” | Apply to the right task. Confirm when the change takes effect. If the worker cannot be redirected, explain what can still be filtered or restarted. |
| Leave | Switch to Travel, write a draft, then lock the phone | Preserve both conversations, the draft and the pending investigation. Only claim work is continuing when execution is confirmed. |
| Return | Studio shows one meaningful update. Tap to land on the result. | Lead with the finding, link the evidence, disclose incomplete coverage and offer the next useful action. Never leak Studio results into Travel. |

Example of the intended answer with fictional evidence

> Two checkout changes merged since Friday. One moved plan selection onto the first tap. The other changed the trial button label. I couldn’t read the analytics project, so I can’t tell whether either affected conversion.
>
> **Review two changes** · **Compare trial starts**

“Compare trial starts” is a new request. Ask for analytics access only when needed. Do not infer authorization to edit code, message someone or release a build.

## Conversation and channels

- Open to the last conversation. A left-edge swipe or visible sidebar button opens search, the general conversation, pinned channels and recent channels. No bottom tabs.
- A channel starts with a name or a message. Offer to move related messages into a channel as a conversation grows. Never require organizing work before asking for help.
- Preserve drafts and reading position per channel. If the user is reading history, show a jump-to-latest control instead of moving the screen.
- The channel title opens its work, files and remembered facts. Connections are app-wide, with a pause option in channel options. Keep settings and technical details out of ordinary messages. Use a single composer for text and, as supported, attachments and speech.
- General chat can summarize authorized work across channels. Show the source channel and let the user jump back. Private channels stay out of cross-channel search, summaries and proactive updates unless explicitly included.
- Use a restrained ink mark, readable typography and generous spacing. Respect Dynamic Type, VoiceOver, dark mode and Reduce Motion. Describe status in text even when an icon animates.

### Composing and navigating

- Keep the assistant as the default recipient. A visible reply target above the composer shows when the next message is addressed to a task, worker or earlier message. Clear it with one tap. After sending a targeted reply in the main conversation, return to Blot.
- Preserve in-flight work when a new message arrives. A normal question gets a separate answer. An explicit correction updates the applicable task. Ask for a target if more than one matches. Do not use the most recently active worker as a silent default.
- Show sending, sent and failed states. Preserve failed text for editing. If delivery is unknown, check before retrying. Editing an earlier instruction is a new correction with visible history. It cannot undo completed actions.
- Preview attachments, destination and selected content before sending. Remove individual items without losing the draft. A share extension should open a draft in the chosen channel, never dispatch it automatically. Distinguish dictating editable text from starting a live voice conversation.
- Keep the composer clear of the keyboard and the last message reachable. Offer visible alternatives to swipes and long presses. Restore scroll position, keyboard focus where appropriate and drafts when returning from a worker, file or connection prompt.

## What happens while Blot works

Keep one inline card per assignment. Summarize workers together. Opening the card reveals evidence, artifacts and available controls. The conversation stays usable even if a tool is slow.

| State | Response |
| --- | --- |
| Working | Show the last confirmed step. Offer Stop. Allow corrections in ordinary messages. |
| Needs you | Name the blocker and present one precise question, permission or decision. Preserve the request if dismissed. |
| Waiting for device | Explain which device or app needs to return. Offer to resume when possible. |
| Connection lost | Show the last known state and time. Check the existing task before retrying. |
| Usage limit reached | Save progress. Show a reset time only if known. Never switch to paid execution silently. |
| Stopping | Distinguish a requested stop from a confirmed stop. Report changes already made. |
| Finished, partial or failed | Show the result, evidence, missing pieces and a targeted recovery action. A failed source must never appear as “nothing changed.” |

Show these states with five words: **Working**, **Needs you**, **Paused**, **Ready** and **Stopped**. Follow the word with one fact and its age, so waiting for a device, a lost connection and a usage limit stay distinguishable. Never call a failure Ready. See the [design plan](docs/design.md#honest-status).

When two tasks could match “stop that,” ask which one. If a user replies directly to a card, use its task. On relaunch, restore pending decisions and reconcile work before offering another attempt.

### Steering without managing a team

For one assignment, keep a single summary in the transcript. A compact row might read **Checking trial starts · 1 of 2 checks complete**. Count only known steps. When blocked, lead with the decision even if other work continues.

Expand in place to see assignment, worker identity when named, source, last confirmed state and last update. For example, a single investigation might show the following.

| Assignment | Detail | Available action |
| --- | --- | --- |
| Checkout review | Finn · Studio iOS · Found two changes | Review evidence |
| Funnel comparison | Analytics · Studio production · Access expired | Reconnect or skip |

Tap a row to open its thread with the channel and assignment in the header. Show user instructions, observed actions, files and results. The composer says “Message Finn about checkout” or “Message Funnel comparison.” Back returns to the parent card. A worker reply changes only that assignment. Surface accepted constraints, blockers and the final outcome in the parent conversation. Do not mirror every worker message there.

Use stable assignment labels even if a session restarts. Disambiguate similar work with the source or time, never just a colour or an ID. A saved name has a consistent ink shape, plus a readable name and assignment. An anonymous worker needs no invented first name.

**Stop checkout review** affects that worker. **Stop investigation** asks all remaining workers to stop. Stopping a streamed explanation is separate from cancelling independent work. Show only controls supported by the current session. If a correction arrives too late, explain whether it changes the summary or requires a new run. Preserve independent results when retrying a failed step.

### A specialist worth keeping

After someone repeatedly uses a worker, let them choose **Keep as specialist** from its details. Show a preview of the name, role, working preferences and scope. Default to the current channel. The original transcript, credentials and permissions stay behind. A user may explicitly select useful instructions to carry forward.

Only show **Saved workers** in the sidebar once one exists. Opening a specialist shows its assignments grouped by permitted channel. Resume a specific thread or start a new request with the destination visible. Renaming a specialist preserves history. Removing one stops future reuse without erasing past results. Explain and resolve any dependent routines before removal. Defer the saved-worker UI until temporary workers and direct replies are reliable.

## From a good answer to an ongoing responsibility

The next question after a useful result is often “Can you keep doing that?” Let people teach Blot by correcting work they can see. Keep one assistant and the existing channels. People should never have to create a bot, name a worker or learn an automation editor to repeat a task.

### Turn a correction into a preference

> **You** · Only show changes customers can see. Put the screenshots first.
>
> **Blot** · I moved the screenshots up and removed two internal changes.
>
> **Keep this format in Studio** · **Just this time**

Apply the correction immediately. Only offer to remember it when it looks reusable. Default to this task. On acceptance show the saved rule, scope and Undo. Let the user revise it by speaking normally. Never convert a formatting preference into permission to take an action.

### Turn a result into a routine

> **You** · Do this every Friday. Only bother me if something changed.
>
> **Blot** · Every Friday at 9 AM Pacific, I’ll check Studio for customer-facing changes since the last successful review. I’ll post here if I find any. I’ll also flag a missed check if I lose access.
>
> **Start** · **Change time** · **Try once**

Treat the time as a proposal until confirmed. Use the reviewed result as a sample. Show the source account, scope, destination, next run and what warrants an interruption. If the person says “when a release ships,” show the event instead of a clock. Offer only triggers that can actually run. If unattended work is unavailable, offer **Remind me to run this** and say what still needs a tap.

- Keep a quiet record of each check under the channel title. “Checked, no changes” and “Couldn’t check” must be distinguishable. A missed check must not leave a gap in the next report.
- Let the person say “pause until Monday,” “run it now,” or “stop these reports.” Show the resulting state and next run. Stopping reports leaves prior answers intact.
- A recurring read does not authorize future writes. If a result leads to a draft, keep the draft in the channel for review.

### Make returning effortless

On the channel list use the preview line to show the most useful outcome or the exact outstanding decision. “Approve the reply to Sam?” is more useful than “Task updated.” Put a small **Needs you** indicator on blocked channels. Keep unread results distinct from decisions. Reading a message never dismisses a decision.

List finished results and real changes under **Since you left** in the sidebar, below **Needs you**. On returning to a busy channel, a small pill leads to the exact result or question. Put the one thing that needs attention first. Keep unrelated work moving. A notification opens the exact request. If it was resolved elsewhere, show who handled it and the outcome.

### Give a worker its own computer

Remote delegation is a core product goal. An explicitly approved task can use an isolated workspace on the user's selected hosted provider and keep running after Blot closes or the phone is off. OpenAI Agents API is the existing path; Claude Managed Agents and Grok Build Cloud Agents are planned. If a task needs browser clicks, say plainly that Claude can research the web but can't click in a browser. The person delegates from the channel without provisioning a VM, running a local server or pairing a Mac.

Show where work runs, whose API org pays and what access it needs before starting. Keep files, browser cookies and sessions isolated between jobs by default. Require per-origin approval for browser access and hand sign-in to the user. Switching channels must leave the job running. Reopening the assignment should reconnect to that same job, show its last confirmed step and make returned files, findings and evidence available in the channel. Because Blot runs no server or webhook receiver, it reconciles job state on open, foreground and iOS background refresh, so completion alerts may be late. If the host cannot be reached, show when it last checked in and verify the existing job before starting another.

### Let the user step in briefly

If a supported browser task needs a human step, explain why and show the destination before opening it. Label a saved screenshot with its time. Only offer **Take control** for an interactive session. Pause automated interaction during control, keep sensitive inputs out of the conversation, then offer **Hand back** or **Stop**. Confirm what resumed. Where live takeover is unavailable, offer a supported reconnect flow or explain the blocker.

### Review and act on a result

Answer the original question first. Separate what changed, what might explain it and what could not be verified. Show the time window and source links next to the claim. When workers disagree, explain the difference and what would resolve it. Offer one useful next step.

“Investigate” ends with findings. “Prepare a fix” may authorize a scoped change in an isolated workspace. “Open a pull request” is a separate publication step. Never treat approval to inspect as approval to modify. In a write-capable build, display the exact destination, identity, diff and proposed message. Use a specific action label such as **Open PR**, alongside **Edit** and **Decline**. Dismissing the sheet keeps the decision pending. Declining closes it. Record completion only after confirmation and link to the resulting object.

Keep completed files and reports reachable from the channel title and their original messages. Open the latest result by default, with access to earlier versions. “Use last Friday’s format” should identify the specific report being reused.

### Walkthrough to test after the first investigation

Have a new user refine a report, repeat it on a schedule, leave the app, find a blocked check alongside a quiet success, resolve it and pause the routine. Verify they can explain what will happen next and which actions still need approval. Test the same path without unattended execution. Nobody should leave believing a reminder will perform a check.

Interaction references include [Grok Bot onboarding](https://docs.grok.com/grok-bot/get-started), [mobile interactions](https://docs.grok.com/grok-bot/mobile) and [routine triggers](https://docs.grok.com/grok-bot/routine-triggers). These inform the interaction design only.

## Trust and memory

- Remember stable preferences, channel facts, past decisions, procedures and outstanding commitments separately. Link remembered claims to their source. Give the user a way to inspect, correct, forget and restrict them. A correction supersedes stale summaries.
- Keep connector accounts explicit. Ask before switching identities. Disconnecting stops future access. Explain separately how to remove imported information, stored answers and derived memories.
- Later write actions require an inline preview of the exact account, destination, payload and effect. Offer approve once, edit or decline. A changed payload invalidates approval. If delivery is uncertain, verify before retrying.
- Default to quiet updates in the originating channel. Ask for notification permission when someone wants to leave an active task. Let them mute a channel. Keep lock-screen previews private. Reserve interruptions for requested results, decisions and time-sensitive blockers.
- Recurring work requires a visible schedule, timezone, scope, execution location, usage policy and a pause control. Offer it only when a capable host exists.

### Managing attention and history

- Prioritize decisions over finished work in the sidebar. **Needs you** lists the actual decisions at the top of the sidebar when any exist. Upcoming dates do not count as decisions. Resolve the same decision from any entry point. No separate inbox tab.
- Let people mute updates without cancelling work. Bundle related successes. Do not send a push for each worker. Hide sensitive details on the lock screen by default.
- Archive removes a channel from the recent list. It does not silently cancel work. Explain any continuing routines and keep pending decisions discoverable. Before deletion, show affected tasks, local and synced history, and any external objects the action cannot remove.
- Keep “exclude from other channels” separate from “store only on this device.” Explain when selected material will be sent to a model or connected service even with sync disabled.

## Milestones and evidence

1. **Conversation.** On a real iPhone, authorize an eligible ChatGPT plan, stream a response, interrupt it, switch channels and restore both drafts and history after relaunch. Prove that cancelling sign-in preserves the draft.
2. **Connected investigation.** Complete the Studio scenario above with a real read-only source. GitHub is preferred. If blocked, prove the same interaction with a compatible provider and document the difference. Test denial, wrong account, missing data, rate limits and disconnection.
3. **Delegation (in progress).** With an optional user-owned OpenAI API key, run remote workers through the OpenAI Agents API using an [OpenAI-hosted sandbox VM](https://developers.openai.com/api/docs/guides/agents-api/environments/openai-hosted) and [browser via `computer_use`](https://developers.openai.com/api/docs/guides/agents-api/tools/computer-use) with per-origin approval and user-handled sign-in. Verify that jobs continue after the app is terminated or the phone is off, return artifacts and reconcile on open, foreground and iOS background refresh without duplicate actions (acknowledging that alerts may be late without a webhook receiver). Until verified on device, describe the feature as in progress and keep chat foreground-only on the ChatGPT plan route. Exercise a separate approval scenario before enabling writes.
4. **Continuity and proactive chiefs.** Add [scheduled automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations) on the Agents API path, [vault-backed connectors](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) for unattended jobs (explicit per-connection consent) and opt-in proactive chiefs after a first win, alongside opt-in private iCloud sync and voice (in progress). Losing iCloud must not erase local history.

## Product questions to test

| Question | Starting choice | What to observe |
| --- | --- | --- |
| Can people get value before connecting anything? | Offer ordinary chat and pasted material immediately after sign-in. | Can a new user get a useful answer without opening settings? |
| Is the destination of a follow-up obvious? | Show the active task name when steering is ambiguous. | Can someone redirect one of two running tasks without disturbing the other? |
| Do users trust the status after locking their phone? | Distinguish remote, paused and unknown states. | Can they predict whether work continued and recover it without duplication? |
| When is a notification welcome? | Quiet by default, explicit opt-in for completion. | Do people find a blocked task and understand what it needs without repeated alerts? |
| Can someone tell what Blot remembers? | Show scope and source on remembered facts. | Can they correct a fact and keep it out of an unrelated channel? |

Use fictional accounts and content in public tours. Keep live authentication and background checks separate from screenshot evidence.
