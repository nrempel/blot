# Blot experience and design plan

This is the authoritative plan for how Blot looks, behaves and gets there. [PRODUCT.md](../PRODUCT.md) says what Blot promises. [ARCHITECTURE.md](../ARCHITECTURE.md) says who is responsible for what. This page decides which surfaces exist, and a change that adds one has to change this page first.

> "this app needs to be SIMPLE. Like do all things and make it amazing but make it revealed by a beautiful simple interface."

**The plan in one paragraph.** Blot has three places: a conversation, a sidebar and a channel page. Anything that wants attention appears in one list with two groups, **Needs you** and **Since you left**. Each channel is a proactive chief of whatever the user wrote, and it says plainly what it can and cannot do. Send always sends. Everything else is one tap deeper or gone.

## Where we are today

Baseline: [095231e](https://github.com/nrempel/blot/tree/095231e), built with Xcode 26.6 and walked on an iPhone 17 simulator running iOS 27.0, on January 1, 2027. The walk used a fresh workspace, `--tour`, `--tour --brief-tour`, `--tour --review-updates` and `--source-tour`. Nobody signed in and no device was used. Findings marked **seen** were on screen. Findings marked **code** were read from source.

| # | Finding | Evidence |
| --- | --- | --- |
| 1 | First launch is close to right: the ink companion, "What's on your *mind?*" and a composer. **Give Blot a role** and a subtitle compete with the one invitation that matters. | seen |
| 2 | Write a role while creating a channel and the next screen says "Private role · Off for replies". The chief has been hired and told nothing. | seen |
| 3 | **Needs you · 3** counted one blocked task and two follow-ups that were only "Coming up". The number overstates what is needed. | seen |
| 4 | Needs you is a switch in a list. It filters the sidebar instead of showing the items. | seen |
| 5 | Returning has five names: Needs you, Ready for review, Since you left, Catch Up and Plan my day. | seen, code |
| 6 | The channel title and the **…** menu both open channel details. The brief is a second sheet, and results, drafts, checks and reminders are further screens inside the first. | seen |
| 7 | Channel details mixes the channel with the account, and explains two switches with two dense footers. | seen, code |
| 8 | The Send key can become ten other actions, such as a bell, a pencil or a calendar. More than a dozen kinds of row can stack above the composer. | code |
| 9 | **+** shows eight actions once a draft exists. | seen |
| 10 | The jump-to-latest arrow appears when the whole conversation already fits on screen. | seen |
| 11 | The return summary is a full-width material band directly under the system toolbar. | seen |
| 12 | Prominent glass buttons sit inside scrolling content in eight files. | code |

## Principles

1. **Three places.** A new capability joins the conversation, the sidebar or the channel page. It never gets its own tab, mode or home.
2. **One list for attention.** If something wants the user, it is in that list. If it is not there, it does not want the user.
3. **Send means send.** The arrow posts the message. Blot answers with a proposal if the message was really an instruction.
4. **Say one thing.** One status line on each card, one suggestion after an answer, one primary button on a screen.
5. **Silence has a receipt.** When nothing changed, Blot stays quiet and leaves a dated record.
6. **Never ahead of the truth.** No animation, label or count claims work that is not confirmed.

These follow from the research: [Duet](research/duet.md) users get lost between three kinds of thread, [Grok](research/grok.md) split into tabs and a second app, [delegation](research/delegation-apps.md) fails when people cannot tell waiting from working, and [voice and proactive](research/voice-proactive.md) features are welcome only when they are quiet, bounded and requested. [Simplicity](research/simplicity.md) and [assistant apps](research/assistant-apps.md) reach the same answer from Apple's guidance and from reviews.

## 1. Information architecture

```text
Sidebar                      Conversation                     Channel page
  Needs you                    transcript                       role
  Since you left               one card per assignment          looking after
  channels                     composer                         remembers · can use · results
  search · settings                                             channel options
```

On iPhone this is a [NavigationSplitView](https://developer.apple.com/documentation/swiftui/navigationsplitview) that opens on the conversation. Back, or the system edge swipe, reveals the sidebar. The channel page and a worker thread are pushed. Apple's [modality guidance](https://developer.apple.com/design/human-interface-guidelines/modality) warns against an app within your app, which is what today's nested sheets are. PRODUCT.md already asks for a visible sidebar button, a left-edge swipe and no bottom tabs, and all three remain.

### First launch

The user sees the ink companion, "What's on your *mind?*", **Continue with ChatGPT** and the composer with the cursor available. Nothing else.

- They can write before signing in. The caption under the button appears only when a draft exists: "Your draft stays here."
- **Continue with ChatGPT** opens one consent sheet: what OpenAI receives, whose plan pays, **Continue** and **Not now**. This replaces a 50-word alert.
- No role prompt in General, no tour, no connection list and no notification request.

### In a channel

- **Top:** sidebar button, channel seal and name. The **…** menu is removed. Tapping the name opens the channel page.
- **Empty channel:** the role in the user's own words, in serif, with one honest line beneath it, such as "Nothing scheduled. I'll use this when you write here."
- **Transcript:** full-width answers. Work worth tracking gets one card. An ordinary question gets an ordinary answer with no card.
- **Attention pill:** if this channel has something waiting, one glass pill under the toolbar reads "1 needs you" or "2 since you left". Tapping scrolls to the exact card. It never opens a sheet, and scrolling to the item retires a *since you left* entry but never a decision.
- **Composer:** **+**, text, arrow. At most one line above it, chosen in this order: reply target, account or limit notice, attachments, suggestion.
- **+** opens one sheet: **Photo**, **File**, **Link or source**, **Earlier answer**. Actions on a draft move to a touch-and-hold on the text field and to the same sheet under **More**, so nothing is gesture-only.

### In the sidebar

1. **Needs you**: each item is the question itself ("Trial figures are missing. Keep the partial findings?") with its channel. Absent when empty.
2. **Since you left**: finished answers and real changes. Absent when empty.
3. **Channels**: General first, pinned next, then recent. No group headings until a group has something to separate. The preview line is the most useful fact: a decision, a result, a draft or the next date.
4. **Search**, a **new channel** button and **Settings** at the edges. Search covers channels, answers and archived channels.

Working tasks are not a section. A channel with confirmed running work shows moving ink beads in its row.

### On returning

Blot restores the same channel, draft and reading position. It never opens the sidebar by itself. The ink drop on the sidebar button carries the **Needs you** count, and the pill covers this channel. That is the whole return experience.

### One surface: Needs you and Since you left

| | Needs you | Since you left |
| --- | --- | --- |
| Contains | A decision, a blocked or interrupted task, a partial result with a choice, an expired connection, a follow-up that is due now | A finished answer not yet seen, a watched source that changed, a check that could not finish when nothing is asked of the user |
| Never contains | Anything in the future | "No changes", progress, suggestions |
| Leaves when | It is resolved. Reading does not dismiss it. | It is seen, or cleared with **Mark all seen** |
| Counted on the ink drop | Yes | No |
| Order | Oldest decision first | Newest first |

Both groups come from one value in one file, so the sidebar, the pill, a notification and a shortcut always agree. Upcoming dates stay in the channel's preview line and on its page. Muted channels contribute only to Needs you. This extends the rule in PRODUCT.md that there is no separate inbox tab.

### What merges, what hides

| Today | Becomes |
| --- | --- |
| Needs you filter, Ready for review, Since you left sheet, return band, Catch Up | The one list above |
| Channel details, Channel brief, Work and results, Channel files, Saved checks, Saved drafts, Reminders | One channel page with four sections and search |
| Channel brief "Use in replies", Brief sharing, Review recent context | A role is used because the user wrote it. Other entries show an eye that toggles use. Excluding an exchange stays in that exchange's menu. |
| Responsibility, decision, procedure, note, commitment | The user just writes. Blot files it as **Role**, **Remembers** or **Looking after**. |
| Writing preference field | An item under **Remembers**, usually saved from a correction |
| Return check, other-channel check, background check, frequency, docs watch, weekly start | One **routine** with a source, a schedule and "tell me when" |
| Proactive update switches, change alerts, failed-check alerts, mute, quiet hours | One **Alerts** choice per channel |
| ChatGPT accounts, plan, model, usage and sign out | **Settings**, one screen |
| Errors shown as a "Blot" alert | A line on the thing that failed, with its one recovery action |

### The channel page

One scrolling page, pushed from the title.

1. **Role.** Large serif text, edited in place. Beneath it: "Sent to OpenAI with your messages in this channel."
2. **Looking after.** Routines and follow-ups, soonest first. Each row shows its next date and last receipt.
3. **Remembers.** Decisions, preferences and facts, with source and **Forget**.
4. **Can use.** Connections and files, with the account named.
5. **Results.** The latest three, then **All results** with search.
6. **Channel options**, collapsed: Alerts, Use recent messages, Share answers with other channels, Archive, Clear, Delete.

Empty sections are not drawn. A new channel's page is a role and a single sentence inviting the user to say more.

### The count

Counted from source at the baseline with `grep -oE` over `Blot/*.swift`. "After" is a budget, checked in CI by workstream D1.

| | Before | After |
| --- | --- | --- |
| `.sheet` and `.fullScreenCover` sites | 53 | 8 or fewer |
| Of those, attached to the conversation | 31 | 1, driven by a route |
| `.alert` sites | 49 | 12 or fewer |
| `.confirmationDialog` sites | 23 | 10 or fewer, destructive or irreversible only |
| `Toggle` sites | 40 | 12 or fewer |
| Persistent settings per channel | 15 | 4: Alerts, Recent messages, Share answers, Connection |
| Persistent settings per workspace | 3 | 3: Account, Model, Connections |
| Ways into channel settings | 3 | 1, the title |

The 15 are pin, mute, writing preference, recent messages, excluded exchanges, result selection, repository, check on return, check from other channels, check in background, pause, new-change alert, failed-check alert, quiet nonmatching checks and the docs watch. The open [proactive updates PR](https://github.com/nrempel/blot/pull/14) adds six more as proposed. Pin becomes a list action. A routine keeps three fields of its own: schedule, what counts as news, and pause.

The eight sheets: consent, add, source preview, schedule, full review before a consequential action, Apple's calendar editor, sign-in browser and import review. Sheets never open sheets. [Apple's sheet guidance](https://developer.apple.com/design/human-interface-guidelines/sheets) says one at a time.

## 2. Visual language

Paper, ink and a little glass. Content is flat ink on paper. Controls float above it.

### Liquid Glass

Apple says it forms a layer for controls and navigation, and ["Don't use Liquid Glass in the content layer"](https://developer.apple.com/design/human-interface-guidelines/materials). Apple's SwiftUI engineers added in the [WWDC26 group lab](https://developer.apple.com/videos/play/wwdc2026/8120/) that glass with nothing scrolling beneath it gives no benefit.

| Glass | Never glass |
| --- | --- |
| System toolbar, menus and sheets, unmodified | Messages, answers, cards, evidence |
| The composer | Roles, memories, list rows |
| The attention pill | Buttons inside scrolling content |
| Jump to latest, only when there is somewhere to jump | Anything stacked on other glass |

- Regular variant only. The [clear variant](https://developer.apple.com/design/human-interface-guidelines/materials) is for rich media, and Blot is text.
- No custom backgrounds under bars. [Apple asks for these to be removed](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) because they interfere with the scroll edge effect. The return band goes.
- The composer, its one line and the pill share a [GlassEffectContainer](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) per edge, so they can merge. No more than three custom glass shapes on screen.
- One prominent action per screen, filled with ink. Color guidance says to [tint the background, not the label, and only for the primary action](https://developer.apple.com/design/human-interface-guidelines/color).
- Check Reduce Transparency, Increase Contrast and both ends of the [iOS 27 Liquid Glass slider](https://developer.apple.com/videos/play/wwdc2026/269/). `WritingSurface` already has an opaque fallback. The pill needs one.

### Ink type scale

System [text styles](https://developer.apple.com/design/human-interface-guidelines/typography) only, so Dynamic Type works everywhere. Two families: New York for words that matter, San Francisco for everything else.

| Token | Style | Used for |
| --- | --- | --- |
| `inkDisplay` | Large Title, serif, semibold | The opening line. One per screen. |
| `inkRole` | Title 2, serif, regular | The role, on the empty channel and channel page |
| `inkTitle` | Headline | Channel names, card titles, the question in Needs you |
| `inkBody` | Body | Messages and answers |
| `inkStatus` | Subheadline, medium | The status line |
| `inkMeta` | Footnote, secondary, monospaced digits | Source, age and dates |

Three ink levels: primary, secondary and a 4.5% wash for cards and the user's messages. Nothing relies on shade alone. Uppercase headings and tracked captions go. Rounded type appears only inside a channel seal. Semantic red stays for destructive actions.

### Motion and haptics

[Apple's motion guidance](https://developer.apple.com/design/human-interface-guidelines/motion) asks for brief, purposeful and optional. So: 0.15 to 0.35 seconds, interruptible, no more than one moving thing at rest, and a still equivalent under Reduce Motion. Motion shows where something came from or that something happened. Streamed text never animates per token.

| Moment | Haptic |
| --- | --- |
| Message accepted | Light impact |
| Stop confirmed, not requested | Medium impact |
| Decision or approval recorded | Success |
| A card becomes *Needs you* while on screen | Warning |
| Companion tapped | Light impact (today's behaviour) |

Nothing else vibrates. Copy loses its haptic. Each has a visible equivalent, per [Playing haptics](https://developer.apple.com/design/human-interface-guidelines/playing-haptics).

### Whimsy with a purpose

| Moment | What happens | What it tells you |
| --- | --- | --- |
| The listener | The companion leans toward the composer as you type (exists) | You can start before signing in |
| The seal | Creating a channel presses its seal onto the page once | This channel now has its own identity |
| Wet ink | Beads move only while work is confirmed. When the last confirmation is over a minute old they settle and the age appears. | Ink that has dried is not working |
| The stamp | The mark stamps once when an answer finishes (exists) | Done, and only when it is |
| The drop | The sidebar button's drop swells to hold the Needs you count | Something is waiting, from anywhere |
| The line | One brush stroke marks where you stopped reading | New things are below |
| The receipt | A decided card shrinks to a pressed "Approved" or "Declined" with its time | It is settled, and there is a record |
| The nap | Clearing the last Needs you item shows the companion, eyes closed, once | You are finished. Go outside. |

No idle loops, no sounds, no mascot commentary, and no whimsy on errors, consent or deletion.

## 3. The channel as a proactive chief

A channel is hired with a sentence: "Keep me ahead of renewals and flag avoidable costs." Blot never asks for a profession and never infers one from the name.

**Hiring.** New channel asks one question, "What should this channel look after?", then a name. If the name is blank, it uses the first words of the sentence, which the user can change. The role is used in that channel's replies immediately, and the page says so. It still grants no access and schedules nothing.

**The loop.** Look, notice, say one thing, ask, remember.

1. *Look* only at sources and times the user agreed to.
2. *Notice* a change, a due date or a blocker. Comparison happens on the iPhone where it can.
3. *Say one thing* in the channel, with evidence.
4. *Ask* before spending plan requests the user did not start, and before any consequence.
5. *Remember* a correction only when the user agrees to keep it.

**Earning initiative.** After a useful result, the chief may propose one routine inline: "Do this every Friday? · **Start** · **Change time** · **Try once**". One suggestion per answer. A dismissed suggestion does not return for that request. Nothing proactive is on by default.

### Honest status

Every card and routine uses five words, then one fact and its age. The app's seven stored phases map onto them without a data migration.

| Word | Means | Example | Stored phases |
| --- | --- | --- | --- |
| **Working** | Confirmed activity | Working · Read 2 of 3 sources · just now | running |
| **Needs you** | One question | Needs you · GitHub access expired | blocked, partial with a choice |
| **Paused** | Not running, resumable | Paused when you left · Continue | paused |
| **Ready** | A result with evidence | Ready · Couldn't check trial counts | finished, partial without a choice |
| **Stopped** | The user ended it | Stopped · Kept the first finding | stopped, closed |

What a chief may claim depends on what exists today:

| Kind of work | The truth now | What the channel says |
| --- | --- | --- |
| An AI answer | Runs while Blot is open | "Runs while Blot is open", before the user leaves |
| A public GitHub check | On return, or when iOS grants a background refresh. No AI. | "Checks when you return, and sometimes before" |
| A reminder or follow-up | A local notification | "Reminds you. Needs a tap to run." |
| A remote computer | Not available | Nothing. Blot does not mention it. |

Never use "watching", "monitoring" or "on it" for something that runs only on return. Apple's [BGContinuedProcessingTask](https://developer.apple.com/documentation/backgroundtasks/performing-long-running-tasks-on-ios-and-ipados) can carry user-started work past backgrounding and shows its own progress. It is worth a device experiment, but it is not a promise, and nothing here depends on it. Unattended inference waits for the [architecture's gates](../ARCHITECTURE.md#leaving-the-app).

### Change-only alerts

One choice per channel, asked the first time the user leaves something running or starts a routine. Default is **In Blot only**.

| Choice | Alerts for |
| --- | --- |
| In Blot only | Nothing |
| When it needs me | Needs you items |
| When something changes | Needs you items, finished results and real changes |

- "Checked, no changes" never alerts. It writes a receipt: "Checked Fri 9:02. No changes."
- "Couldn't check" alerts only if the user can fix it, and only once per cause.
- One alert for each assignment, never for each worker. Repeats replace the earlier alert.
- Text is fixed and private: "A channel needs you." It opens the exact card.
- No quiet hours. [Focus and scheduled delivery](https://developer.apple.com/design/human-interface-guidelines/managing-notifications) already do this, and [Settings guidance](https://developer.apple.com/design/human-interface-guidelines/settings) says not to duplicate system options. Use the *passive* level for results, *active* for decisions and never *time sensitive* for a result.
- With notifications denied, the list and the drop still show everything.

### The inline evidence card

One card for each assignment, in the transcript, flat ink on paper.

```text
Ready · 2 of 3 sources · 9:02                         ⌄
Two checkout changes merged since Friday.

  Plan selection moved to the first tap      github.com ↗
  Trial button label changed                 github.com ↗

Couldn't check  Trial counts. Analytics isn't connected.
                [ Compare trial starts ]
```

- **Closed:** the status line and the finding.
- **Open:** sources beside the claims they support, the window and timezone, each worker on one line, and **Stop** or **Reply** where they work.
- **Couldn't check** appears only when something is missing, and always outranks the next step visually.
- A claim without a source is never styled like one with a source.
- One next step. **Reply**, **Copy**, **Read aloud** and everything else live in one menu.
- A decision uses the same card with its question on top and the exact destination and payload visible. Once decided, it becomes a receipt.
- Model, tool readings and earlier versions are under **How this was made**, closed.

## 4. Implementation plan

Nine workstreams, one PR each. D1 is first and alone. D2 to D8 run in parallel. D9 is last.

```text
open feature PRs → D1 → D2 D3 D4 D5 D6 D7 D8 → D9
```

**Before D1:** merge or close [#2](https://github.com/nrempel/blot/pull/2), [#3](https://github.com/nrempel/blot/pull/3), [#13](https://github.com/nrempel/blot/pull/13), [#14](https://github.com/nrempel/blot/pull/14) and [#17](https://github.com/nrempel/blot/pull/17). Each edits `Blot.swift`, `Channels.swift` or `Store.swift`, and D1 moves that code. #14's scheduling is worth keeping; its settings screen is replaced by D7.

### Who owns which file after D1

`Blot.swift` (2,712 lines), `Channels.swift` (2,699) and `Store.swift` (4,702) are why parallel work collides. D1 splits them so that each file has one owner.

| Owner | Files |
| --- | --- |
| D2 | `Ink.swift`, new `InkStyle.swift` |
| D3 | `Conversation.swift`, `Sidebar.swift`, `Attention.swift`, `Store+Attention.swift` |
| D4 | `ChannelPage.swift`, `NewChannel.swift`, `ChannelBrief.swift`, `WorkHistory.swift`, `CalendarImport.swift`, `Brief.swift`, `Store+Brief.swift` |
| D5 | `Assignment.swift`, `WorkerThread.swift`, `Results.swift`, new `WorkStatus.swift` |
| D6 | `Composer.swift`, `Sources.swift`, `DocumentImport.swift`, `ShareReview.swift`, `Store+Draft.swift` |
| D7 | `Reminders.swift`, `Routine.swift`, `ProactiveUpdates.swift`, `Checks.swift`, `Store+Checks.swift` |
| D8 | `Settings.swift`, `AccountNotices.swift`, `Browser.swift`, `GitHubSettings.swift`, `Store+Account.swift` |
| D9 | `Specialists.swift`, `BrowserLab.swift`, the guide and README screenshots |
| Frozen until D9 | `Router.swift`, `Store.swift`, `Workspace.swift`, the Xcode project, `scripts/test.sh` |

A stream that needs a frozen file asks in its PR and keeps the edit to a few lines. Each stream adds tests in its own `Tests/<Name>Checks.swift` and `BlotUITests/<Name>Tests.swift`, which D1 creates and registers. Everyone appends to `docs/progress.md`; keep both sections when it conflicts.

| | Screens | Effort | Depends on | Runs beside |
| --- | --- | --- | --- | --- |
| **D1 Foundation** | none change | Large, mechanical | open PRs | nothing |
| **D2 Ink and glass** | all, through tokens | Small | D1 | D3–D8 |
| **D3 One list** | sidebar, conversation frame, return | Large | D1 | D2, D4–D8 |
| **D4 Channel page** | details, brief, results, new channel | Large | D1 | D2, D3, D5–D8 |
| **D5 Evidence card** | cards, worker thread | Medium | D1 | D2–D4, D6–D8 |
| **D6 Composer** | composer, + sheet | Medium | D1 | D2–D5, D7, D8 |
| **D7 The chief** | routines, alerts | Large | D1 | D2–D6, D8 |
| **D8 Settings and consent** | settings, sign-in consent | Small | D1 | D2–D7 |
| **D9 Cut and polish** | all | Medium | D2–D8 | nothing |

### D1. Foundation: split files, add a router, change nothing visible

- Move code out of the three large files into the files above. Move attention types out of `Workspace.swift` into `Attention.swift` and check types into `Checks.swift`. Split `Store` into extensions, widening `private` only where an extension needs it.
- Replace the conversation's 31 sheet modifiers with `Router`: one `Route` for pushes, one `Sheet` enum and one `.sheet(item:)`. Preserve the rule that a notification never dismisses unfinished work.
- Use a [synchronized folder](https://developer.apple.com/documentation/xcode/managing-files-and-folders-in-your-xcode-project) in the project, and derive the portable file list in `scripts/test.sh` from files that import no Apple UI framework. Adding a file then touches neither.
- Add the surface budget to `Tests/Project.py`, set to the numbers at that commit. Each later PR may only lower it.

*Accept:* the tour captures match before and after; every saved workspace still opens; `Blot.swift` is under 200 lines and no moved view file exceeds 1,300. *Tests:* all existing portable and UI tests unmodified, plus a router test for the busy-navigation rule.

### D2. Ink and glass: the visual system

- Add the type, ink and motion tokens, `inkHaptic`, a glass modifier with an opaque fallback, and a `BrushLine`.
- Build the seal press, drying beads, count drop, receipt stamp and nap as views with previews. The other streams place them.
- Remove the haptic from copying.

*Accept:* every component renders in light, dark, largest text, Reduce Motion, Reduce Transparency and Increase Contrast; no timer runs at rest. *Tests:* a debug gallery behind `--ink-gallery` with UI captures; a portable test that beads are still when the last confirmation is old.

### D3. One list: sidebar, return and conversation frame

- Build `Attention` with the two groups and the rules above. Upcoming items leave Needs you.
- Replace the sidebar sheet with `NavigationSplitView`. Remove the custom edge drag, the filter switch, the Working and Scheduled sections, Catch Up and the return band and sheet.
- Add the pill, the count drop and the brush line. Simplify first launch and the empty channel. Show jump to latest only when the end is off screen.

*Accept:* `--tour --brief-tour` shows **Needs you** with one item, not three; a blocked task is reachable in two taps from any channel; draft and reading position survive the round trip; relaunch opens the last conversation. *Tests:* each item kind lands in the right group; reading never clears a decision; muted and archived rules; update `testReturnToGroupedUpdates`, `testReturnReviewAtLargestTextSize` and the sidebar steps of `testDomainBrief`.

### D4. Channel page: one page for what a channel is

- Merge `Details` and `ChannelBrief` into the pushed page with the sections above. Keep `BriefItem` kinds in storage and stop asking the user to choose one.
- New channel asks for the responsibility first. A role written by the user is used in that channel's replies by default. Existing private entries stay private.
- One results list replaces Work and results, Channel files, Saved checks and Saved drafts.

*Accept:* create a channel from one sentence and a name, with the role in use and disclosed; no nested sheets; every stored entry is still reachable, editable and deletable; four channel settings remain. *Tests:* migration keeps `shared` as saved; the new default applies only to new roles; update `testPrivateRoleSurvivesChannelCreation`, `testSwitchUnsentDraftsAfterRelaunch` and the brief and history steps of `testDomainBrief`.

### D5. Evidence card: one card, five words

- Map stored phases to the five words in a portable `WorkStatus`, with a fact and an age.
- Rebuild the card with finding, sources, couldn't check and one next step. Collapse the action rows into one menu. Show at most one suggestion after an answer.
- The worker thread uses the same card and status.

*Accept:* an ordinary answer has no card; a partial result names what is missing without expanding; Stop shows *Stopping* until confirmed; VoiceOver reads assignment, status, age and action in that order. *Tests:* every phase maps to one word; a claim with no source has no link style; old confirmations show their age; update the assignment steps of `testScreenshotTour` and `testCombinedAnswers`.

### D6. Composer: send means send

- One line above the field, by the stated priority. Remove the Send key's other meanings. Keep an unmistakable **Stop** request local: the card asks which task, and no plan request is used.
- A recognized instruction (a role change, schedule, reminder or format) posts as the user's message, and Blot answers with an inline proposal labelled "On this iPhone". It uses no plan request. D7 supplies the routine card; until then the existing review opens from the proposal.
- Replace the **+** menu with one add sheet, and the shared-item review with the same sheet.

*Accept:* the arrow's icon never changes; never more than one line above the field at any text size; draft, attachment and reply target survive relaunch; no local instruction reaches OpenAI without a tap. *Tests:* priority order; each recognized phrase produces a proposal and no request; update `testDraftSurvivesConsentCancellationAndRelaunch`, `testLocalStopWithoutSignIn`, `testPublicReviewTour` and `testSelectByTitleBeforeAttaching`.

### D7. The chief: routines, receipts and change-only alerts

- One `Routine` covers return checks, weekly checks, the docs watch and result reminders. Migrate saved records and keep their permissions exactly.
- Inline proposal card with **Start**, **Change time** and **Try once**. Receipts for every run. Honest wording from the table in section 3.
- One alert choice per channel. Remove quiet hours and per-type switches, and move anyone who had enabled an alert to the nearest choice without widening it.

*Accept:* "Do this every Friday, only bother me if something changed" becomes a routine in two taps after a result; an unchanged check makes a receipt and no alert; a failed check never reads as no change; denying notifications loses nothing. *Tests:* migration, no widened permission, one alert per assignment, alert wording carries no content, deep link to a resolved item explains the outcome.

### D8. Settings and consent

- One Settings screen from the sidebar: ChatGPT account, model, usage link, connections, privacy, about. Remove these from the channel and the menu.
- One consent sheet used for the ChatGPT plan, GitHub and web search: what is sent, to whom, who pays, **Continue** and **Not now**.
- Move account and limit notices into the composer's one line, worded with a reset time only when one is known.

*Accept:* Settings fits one screen at the default text size; cancelling consent preserves the draft; identity never implies plan access; nothing provider-specific leaves the account layer. *Tests:* consent cancellation, ineligible and paused states, two accounts; keep `testSafariLoopbackDenial` and `testSignedOutHandoff` passing.

### D9. Cut and polish

- Remove the features listed below with their UI, tests and docs. Keep decoding their stored data so no history is lost.
- Move the private browser experiment out of the app's main files.
- Rewrite [the guide](guide.md) to match, aiming for a third of its present length. Refresh the tour and README screenshots.
- Walk the [experience review](experience-review.md) at the smallest phone, largest text, dark mode, VoiceOver and both Liquid Glass extremes.

*Accept:* the "After" budget is met and enforced; an old archive with every removed feature opens without loss; no screen has two prominent buttons. *Tests:* an archive fixture containing each removed type; the full local tour.

## 5. Delete or demote

**Delete** removes the interface and the code that creates new records. Existing records stay readable. **Demote** keeps the capability one level deeper.

| Feature | Decision | Why |
| --- | --- | --- |
| Catch Up across channels | Delete | The one list replaces it |
| Plan my day, conflict finder, follow-up spacing | Delete | A planner inside an assistant. Ask the question instead. Calendar import stays. |
| Plan together for follow-ups | Delete | Same |
| Independent review and Weigh both answers | Delete | Doubles plan use for a power-user idea. Asking "check that" does it in words. |
| Compare answers, compare saved pages | Delete | Version comparison is a different product |
| Keep this outline, attach a format example, "last Friday's format" review | Delete | Keep format as a remembered preference and "use the earlier answer" in + |
| Select several follow-ups from an answer | Delete | One suggestion per answer |
| Reuse a brief, and brief export and import as JSON | Delete | Writing a sentence is quicker than managing templates |
| Move a conversation to a new channel | Demote | Keep for one exchange, in its menu. Drop the multi-select review. |
| Saved specialists | Demote | PRODUCT.md defers them until routing is reliable. Hidden unless one exists. No new ones until then. |
| Multiple saved drafts | Demote | One automatic parked draft when a prepared draft needs the space. Existing ones appear in Results. |
| OpenAI Docs search and watch | Demote | A source in + and an ordinary routine, not its own feature |
| Title filters and quiet nonmatching checks | Demote | Part of a routine's "what counts as news" |
| Model picker | Demote | Settings only. The model used is under **How this was made**. |
| Read aloud | Demote | In the answer's menu, and it stays for accessibility |
| Quiet hours, three alert switches (proposed in #14) | Do not ship | One alert choice, and Focus |
| Private browser experiment | Demote | Developer-only, out of the main files, until [delegation](../ARCHITECTURE.md#leaving-the-app) is proven |

## What this changes in stated rules

PRODUCT.md and AGENTS.md stand unchanged. This plan tightens how they are met. Two documented behaviours do change when the workstreams land, and those PRs must update the docs: a role written for a channel is used in its replies by default (D4; [the guide](guide.md) says roles start private), and preferences, facts and routines are shown on the channel page instead of in a separate brief (D4).

Blot stays OpenAI-only. No workstream adds a provider, moves provider logic out of its layer or shows an integration that does not work.

## Deciding later

- Voice, writes and remote workers get no placeholder in the interface. When proven, they join the composer, the evidence card and the routine.
- Widgets, Live Activities and shortcuts read the same one list. A Live Activity must never say *Working* unless something outside the app can confirm it.
- The plan is a design judgment from research and a simulator walk. Before D9 ships, watch five people return to a blocked task and a finished one, and ask: "Is it still working? What does it need? Do you believe the answer?"
