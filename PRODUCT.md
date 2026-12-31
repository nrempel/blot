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
