# Blot experience review

## Current evidence

[Reviewed simulator captures](../README.md) and the [verification log](progress.md) track the working app. The simulator tests cover a draft through cancellation and relaunch, a reply to one worker with the general draft intact, and returning to blocked work. They use fictional data. Live steering, actual consent, device notifications and suspension remain [device checks](device-checks.md).

## Original baseline

Review baseline [beb3083](https://github.com/nrempel/blot/tree/beb30833dddd62ec56e09d1f7d2c061e7dcdf999). This is a walkthrough of the SwiftUI source, [four simulator captures](https://github.com/nrempel/blot/actions/runs/52924021517), UI test and product specification. Findings below are design judgments. No interviews, live provider calls or physical-device tests were performed. The captures are temporary GitHub artifacts. The [fixture](../Blot/Blot.swift) and [tour test](../BlotUITests/BlotUITests.swift) document the baseline.

**The deciding moment is the second message.** Can someone change one part of an investigation, ask an unrelated question and return to an answer that reflects the correction? The original tour started after the work is done. Make that interaction visible before adding more integrations.

## What to keep

The full-width conversation is easy to read. One inline disclosure keeps supporting detail close to the answer. The channel list is familiar and the absence of bottom tabs gives the conversation room. Keep these. Spend the next design pass on a working composer, clear destinations and evidence.

## Observed gaps at the baseline

| Priority and surface | Observation | Change and acceptance check |
| --- | --- | --- |
| First milestone · Launch | Outside the tour, the only screen is an unavailable message. In the tour the first screen is a channel list with one working destination. | Open a usable general conversation. Type before signing in, cancel, and recover the exact draft. Every visible destination opens or explains why it cannot. |
| First milestone · Conversation | “Message Blot” is a label. The tour has no keyboard, send, streaming or interruption. | Send a second message during work. Verify the keyboard never covers the last action, and moving channels preserves unsent text. |
| First milestone · Scope | “Check the trial funnel” leads to “2 files changed” and an offer to open a pull request. The user never requested a fix. | End the read with evidence and uncertainty. Offer a separate change request. An investigation must produce zero edits and zero publication attempts. |
| First milestone · Evidence | Test counts and a diff summary do not establish why trials fell. There is no source link or date range. | Let someone open the relevant change and see the comparison window. Say what analytics are missing. Never present a code change as proof of causation. |
| Delegation milestone · Activity | No visible work in progress, named source of a finding or way to steer a worker. | From one compact card, target one of two workers, see the exact scope of a stop, and return to the same scroll position. |
| Write milestone · Decision | The only reply to “Open a pull request?” is “Hold off.” The last two screenshots differ chiefly by one line. | Use a separate decision flow. Review the actual diff, destination, account and title. Let the person approve once, revise or decline. A resolved card becomes a receipt. |

The baseline screenshots do not show a keyboard, long replies, dark mode, larger text or VoiceOver. Treat those as untested. A passing screenshot export only establishes that the fixture ran.

## The next walkthrough

Use fictional data and preserve the user's wording. Test the steps in sequence, including the transitions between screenshots.

1. **Start cold.** In General, ask “What changed in Studio since Friday?” Cancel sign-in once. Resume the draft. With no source connected, decline access and paste release notes. The answer must label its evidence as pasted material. A first-time user must never have to create a channel.
2. **Start a connected investigation.** From Studio, ask “Why are fewer people starting trials? Just investigate.” Check the displayed account and time window. Start a checkout review and a funnel comparison only when the test supports both. One compact card identifies both assignments. Keep the composer available.
3. **Correct one worker.** Open Checkout review, send “Only look at iOS,” and return. The card records the accepted correction. Funnel comparison continues unchanged. Ask “What does activation mean?” in the channel. The reply must not replace or restart either task.
4. **Leave.** Begin an unsent message in Travel. Lock the phone. Test both confirmed remote execution and device-only suspension. Reopen to the Travel draft. Find Studio’s pending decision without relying on a push notification. No Studio content should appear inside the Travel transcript.
5. **Return with a partial result.** Analytics access expired. Show “Checkout changed on Friday. I couldn’t check trial counts.” Offer **Reconnect** and **Use current findings**. The latter closes the outstanding request, preserves the limitation and does not retry in the background.
6. **Finish.** After reconnecting in a separate run, reuse the completed review. Link the two evidence sources and explain conflicting findings. Save a format preference for Studio and verify it is absent from Travel. Ask for a repeat check. With no host available, the only scheduling offer is a clearly labeled reminder.

## Stress cases before expanding the product

| Situation | Expected behaviour |
| --- | --- |
| Two workers have the same role | Distinguish them by assignment and source. A spoken “stop the review” with two matches prompts a choice. Neither stops in the meantime. |
| A saved worker is used in two channels | Its name and working style follow it. Account permissions, files, private facts and open tasks stay scoped. A direct reply in one channel cannot steer the other. |
| A user changes direction during an approval | Invalidate the stale approval. Show the new request and only the affected work. A delayed notification opens the current state. |
| A send times out or the user taps twice | Preserve the original message and operation. Resolve delivery before offering another attempt. Never duplicate an external action. |
| A worker returns after a stop request | Record what finished and when. Do not start dependent work. Show any already completed side effects. |
| A long report arrives while reading history | Preserve the reading position. Offer a jump to the new result. Copy and share actions use only the selected artifact or passage. |
| A file is missing, stale or inaccessible | Identify which version was used, mark the limitation and offer to replace or reconnect. Never silently substitute another file. |
| An account is disconnected or switched | Do not retarget an active task. Explain which tasks paused, what prior results remain and how to clear them. |
| A channel with active work is archived | Explain the effect before archiving. Keep outstanding decisions reachable. Deletion and stopping recurring work require distinct choices. |
| A user cannot see colour, use gestures or hear audio | Offer visible equivalents. Read worker, assignment, state and action scope together. Avoid announcing every streamed token. Support text equivalents for spoken instructions. |

## Combined review when needed

Start with the existing captures. Check these four moments together when the underlying flows change. Use the existing [tour guide](tours.md). Change the XCTest step names and exporter expectations together if the story changes. Do not trigger hosted builds for this document.

1. Conversation with the keyboard open, a real draft and a compact running assignment.
2. Expanded assignment with two distinguishable workers and one targeted correction.
3. Channel switcher with an unresolved request, an ordinary unread result and a preserved draft.
4. Partial answer with inspectable sources and a specific recovery choice.

Run behavioural assertions for sign-in cancellation, correct routing, no writes and draft restoration. Separately exercise a small phone, accessibility text sizes, dark mode, Reduce Motion and VoiceOver. Use a real device for sign-in, lock, relaunch and notifications. Check that long names wrap and controls remain reachable. Keep public screenshots free of credentials and real account data.

## How to decide whether it works

Give a first-time participant the goal without naming the controls. Before each consequential tap ask “What will happen?” Then observe the result.

- **Destination:** Can they tell who will receive their next message and which work will change?
- **Continuity:** Can they return to a blocked task, explain what continued and find their unsent draft?
- **Evidence:** Can they distinguish a verified change, a hypothesis and missing information?
- **Control:** Can they stop one worker, decline access and tell whether anything was sent or modified?

Record the first wrong turn, recovery and perceived outcome. Treat unintended writes, privacy leaks, false completion and duplicate actions as release blockers. If the participant needs a tour of the worker system to answer an ordinary question, simplify the conversation first.
