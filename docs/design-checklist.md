# Blot product pass

Use the [standard](design-standard.md) and [experience walkthrough](experience-review.md). Copy the relevant sections into the pass. Record revision, device, OS, text size and whether each run used fixtures, Simulator or live device. Mark each tested line **pass** or **fail** with the observed result; list blocked or untested lines separately. A fixture cannot prove delivery, billing, authentication or background execution. Use fictional content; exclude identifiers and secrets.

## Every surface

- [ ] Features appear where and when they're useful. Prefer defaults, suggestions and direct manipulation over forms and descriptive text.
- [ ] On the smallest supported phone, the last control remains reachable with keyboard up.
- [ ] Largest accessibility text reflows without clipping essential content or shrinking copy.
- [ ] In light and dark appearances, measured text contrast reaches 4.5:1.
- [ ] With Increase Contrast and Reduce Transparency, controls remain distinct over busy text.
- [ ] With Reduce Motion, a still indication conveys every change.
- [ ] VoiceOver announces the subject, state and available action in reading order.
- [ ] Hit regions reach 44 × 44 pt; gestures have visible alternatives.
- [ ] No menu exceeds five commands plus one group of at most five.
- [ ] Each sheet closes to its origin without exposing another sheet underneath.

## Signed out

- [ ] A clean launch shows the mark, question and one sign-in action, without scrolling.
- [ ] Continue explains plan use, recipient and cost before opening the browser.
- [ ] Cancel consent or browser sign-in: both return to the same gate.

## First run

- [ ] After sign-in, General accepts a question without a role, key, connector or permission prompt.
- [ ] At most three starters appear; tapping one fills an editable draft without sending.
- [ ] Drafting hides starters; completing the first answer retires them on relaunch.

## Conversation

- [ ] An ordinary question yields readable text, not an empty work card.
- [ ] Scroll up during streaming: position holds and Jump appears only with content below.
- [ ] Return to the bottom: Jump disappears without stealing VoiceOver focus.
- [ ] Switch channels and relaunch: the selected channel, draft and reading position return.
- [ ] Hit a plan limit: the draft survives and recovery never offers paid fallback.

## Composer and add sheet

- [ ] Start a second message mid-answer: Send delivers it without stopping the first.
- [ ] With no draft during work, Stop identifies its target; confirmation precedes Stopped.
- [ ] Reply to a worker: both visible target and spoken Send label name that worker.
- [ ] Clear the target: the next message goes to Blot.
- [ ] Add an attachment with a target selected: at most one accessory row remains.
- [ ] **+** offers Photo, File, Link or source and Earlier answer before draft tools.
- [ ] Cancel picking or remove an attachment: the draft remains editable and unsent.
- [ ] A recognized date can be dismissed without changing Send or scheduling anything.

## Dictation and voice

- [ ] Microphone access waits for explicit use; denial leaves typing available.
- [ ] Stopping dictation leaves editable text and sends nothing.
- [ ] Voice conversation shows when listening, offers a visible end control and stops recording on exit.

## Workers, results and evidence

- [ ] Two workers share one assignment; expanded, it has at most eight controls.
- [ ] Open either worker and return: the originating turn and unsent reply survive.
- [ ] Withhold confirmation for 60 seconds: animation stops and last confirmation age appears.
- [ ] Interrupt local work: Paused names the cause and offers a valid way back.
- [ ] A partial result names missing coverage before expansion; total failure never says Ready.
- [ ] Expand evidence: citations open the claimed source and reported steps are distinct from guesses.
- [ ] Open a saved version: answer and version precede actions, with at most five controls on review.
- [ ] On a changed draft or expired account, a prior write approval cannot execute.
- [ ] Review shows account, destination, payload and effect; Edit returns to review, Decline sends nothing.
- [ ] After an uncertain write, reopening offers verification rather than automatic replay.

## Sidebar and attention

- [ ] Sidebar button and edge swipe reach the same list; Back restores the conversation.
- [ ] Needs you counts only unresolved items due now, oldest decision first.
- [ ] Opening a decision leaves it counted; resolving it removes it once.
- [ ] Since you left lists new results newest first; progress and unchanged checks are absent.
- [ ] Fling past an answer or cover it with a sheet: it stays unseen.
- [ ] The offscreen pill reaches the exact card; Mark all seen leaves decisions intact.
- [ ] Search reaches archived channels and answers; no matches offers a way to clear the search.

## Channel page and options

- [ ] Tapping the title opens the only channel page; no duplicate Options route appears.
- [ ] A new role applies here without scheduling work, granting access or changing another channel.
- [ ] The empty page states what happens next and offers a way to start.
- [ ] Persistent choices fit Alerts, Recent messages, Share answers and Connection.
- [ ] Results show the latest three before All results; search leaves the last match reachable.
- [ ] Archive and restore retain channel history and draft.

## Routines, reminders and schedules

- [ ] Saving instructions alone neither runs them nor creates a schedule.
- [ ] Trigger a routine without send permission: it leaves a draft or explains why nothing was sent.
- [ ] A local reminder asks what, when and repeat; a differing time zone is visible.
- [ ] A due reminder opens its origin and never starts paid work.
- [ ] Before scheduling, review shows next run, time zone, trigger, payer and spending limits.
- [ ] Scheduling without opting into alerts preserves the channel preference and causes no permission prompt.
- [ ] An unchanged run leaves a dated receipt, not an interruption.
- [ ] Pause, resume and delete each distinguish a pending request from provider confirmation.

## Settings

- [ ] From Channels, Settings opens populated and Back returns to the same list.
- [ ] Account, Model and Connections are discoverable without opening a channel.
- [ ] Sign-out states what stays on this phone, including any separately stored API key.
- [ ] Turning off sync distinguishes keeping local data from deleting the cloud copy.

## API key and computer setup

- [ ] Only an explicit hosted task or key-management action presents key setup.
- [ ] Before entry, the screen names OpenAI, separate billing, device-only storage, scopes and a spending limit.
- [ ] Key entry is masked; cancel returns to the intact request without starting work.
- [ ] Before Start, the exact request, shared context, selected sources and payer are visible.
- [ ] Site review names the exact origin, task duration and limits of click control before Allow or Deny.
- [ ] A hosted result identifies its source and shows cost or “not reported,” never an invented zero.
- [ ] Removing the key describes outstanding remote work without claiming cancellation.

## Connections

- [ ] Calendar and Reminders precede developer services; unavailable integrations offer no broken setup.
- [ ] At first use, review identifies account, purpose, data shared with the model and scope.
- [ ] With two accounts, revoking the selected one asks for reconnection instead of switching.
- [ ] Disconnect explains retained history; background access requires separate approval.

## Alerts

- [ ] Opt in: the chosen checkmark survives leaving and reopening the channel.
- [ ] Deny: prior selection survives and notification settings are reachable.
- [ ] Quiet hours suppress interrupting updates; due reminders follow the displayed deferral rule.
- [ ] One event produces at most one notification, with generic lock-screen text.
- [ ] Tap an alert after resolution: the origin or a useful unavailable state opens, never a different decision.

## Widget

- [ ] No snapshot says to open Blot; a known zero says All clear.
- [ ] Small opens the leading decision or last answer; medium links each independently.
- [ ] A due follow-up appears at its timeline boundary without requiring another conversation.
- [ ] Privacy redaction hides channel names, item titles and excerpts; sign-out clears the old snapshot.

## Live Activity

- [ ] Lock Screen, compact, minimal and expanded presentations fit without exposing private prompts.
- [ ] One task has one progress presentation, including when iOS grants continued processing.
- [ ] After expiry, no presentation claims current progress; opening routes to the correct work.
- [ ] Stop or finish local work: the activity ends; a hosted task is not falsely marked stopped.
