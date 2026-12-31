# Blot on iPhone

**Give it a task. Keep talking.**

Blot is a free, open-source personal assistant. You talk to the same assistant across channels. You can leave a task, change its direction, and pick it up later without retelling the story.

This is the intended experience. The [current build](README.md#try-the-interface) demonstrates four screens with fictional data. The [architecture](ARCHITECTURE.md) covers what still needs to be proven.

## The first experience to ship

Start with one complete, read-only investigation. A person should be able to ask a question, move on, change the request and return to a trustworthy answer. A single useful result is worth more than a long list of integrations.

| Moment | What the person sees | What must happen |
| --- | --- | --- |
| First open | A composer in a general conversation and one clear invitation to sign in with ChatGPT | Let them draft before sign-in. Explain plan usage and preserve the draft through consent or cancellation. No Blot account, API key, Mac, project setup or connection checklist. |
| Ask | “What changed in Studio since Friday?” | Use the channel and authorized history to infer the project. Show the date range and timezone used. Ask a short question only if the choice matters. |
| Connect | “I need read access to Studio’s commits and pull requests.” **Connect GitHub** · **Later** | Say which data will reach OpenAI. Return to the original request after authorization. If declined, offer to work from pasted changes. Never ask for a token. |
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
- The channel title opens its work, files, remembered facts and connection choices. Keep settings and technical details out of ordinary messages. Use a single composer for text and, as supported, attachments and speech.
- General chat can summarize authorized work across channels. Show the source channel and let the user jump back. Private channels stay out of cross-channel search, summaries and proactive updates unless explicitly included.
- Use a restrained ink mark, readable typography and generous spacing. Respect Dynamic Type, VoiceOver, dark mode and Reduce Motion. Describe status in text even when an icon animates.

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

When two tasks could match “stop that,” ask which one. If a user replies directly to a card, use its task. On relaunch, restore pending decisions and reconcile work before offering another attempt.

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

On returning to a busy channel, offer a short **Since you left** summary with links to the original results. Lead with the one thing that needs attention. Keep unrelated work moving. A notification opens the exact request. If it was resolved elsewhere, show who handled it and the outcome.

### Let the user step in briefly

If a supported browser task needs a human step, explain why and show the destination before opening it. Label a saved screenshot with its time. Only offer **Take control** for an interactive session. Pause automated interaction during control, keep sensitive inputs out of the conversation, then offer **Hand back** or **Stop**. Confirm what resumed. Where live takeover is unavailable, offer a supported reconnect flow or explain the blocker.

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

## Milestones and evidence

1. **Conversation.** On a real iPhone, authorize an eligible ChatGPT plan, stream a response, interrupt it, switch channels and restore both drafts and history after relaunch. Prove that cancelling sign-in preserves the draft.
2. **Connected investigation.** Complete the Studio scenario above with a real read-only source. GitHub is preferred. If blocked, prove the same interaction with a compatible provider and document the difference. Test denial, wrong account, missing data, rate limits and disconnection.
3. **Delegation.** Verify a remote task continues after termination of the iPhone app, returns an artifact and can be reconciled without duplicate actions. Until proven, describe the feature as foreground work with recovery. Exercise a separate approval scenario before enabling writes.
4. **Continuity.** Add opt-in private sync, proactive updates, voice and optional Mac execution as each becomes reliable. Losing iCloud or a paired device must not erase local history.

## Product questions to test

| Question | Starting choice | What to observe |
| --- | --- | --- |
| Can people get value before connecting anything? | Offer ordinary chat and pasted material immediately after sign-in. | Can a new user get a useful answer without opening settings? |
| Is the destination of a follow-up obvious? | Show the active task name when steering is ambiguous. | Can someone redirect one of two running tasks without disturbing the other? |
| Do users trust the status after locking their phone? | Distinguish remote, paused and unknown states. | Can they predict whether work continued and recover it without duplication? |
| When is a notification welcome? | Quiet by default, explicit opt-in for completion. | Do people find a blocked task and understand what it needs without repeated alerts? |
| Can someone tell what Blot remembers? | Show scope and source on remembered facts. | Can they correct a fact and keep it out of an unrelated channel? |

Use fictional accounts and content in public tours. Keep live authentication and background checks separate from screenshot evidence.
