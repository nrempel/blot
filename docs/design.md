# Blot experience and design plan

This is the authoritative plan for how Blot looks, behaves and gets there. [PRODUCT.md](../PRODUCT.md) says what Blot promises. [ARCHITECTURE.md](../ARCHITECTURE.md) says who is responsible for what. This page decides which surfaces exist, and a change that adds one has to change this page first.

For changes today, apply the [design standard](design-standard.md) and walk the [screen checklist](design-checklist.md). The [January 2027 research](research/design-research-2027-01-02.md) ranks the next changes and checks API availability. The dated baseline and workstreams below are not a current feature inventory; use the product and architecture contracts for execution and billing.

> "this app needs to be SIMPLE. Like do all things and make it amazing but make it revealed by a beautiful simple interface."

**The plan in one paragraph.** Blot has three places: a conversation, a sidebar and a channel page. Anything that wants attention appears in one list with two groups, **Needs you** and **Since you left**. Each channel is a proactive chief of whatever the user wrote, and it says plainly what it can and cannot do. Send always sends. Everything else is one tap deeper or gone.

## Where we are today

Counts are from main at [483d535](https://github.com/nrempel/blot/tree/483d535). Two simulator walks ground the findings, both on January 1, 2027:

- **This plan's walk** built [095231e](https://github.com/nrempel/blot/tree/095231e) with Xcode 26.6 and ran a fresh workspace, `--tour`, `--tour --brief-tour`, `--tour --review-updates` and `--source-tour` on an iPhone 17 with iOS 27.0. The only app change since then is the named reply target in the composer ([#17](https://github.com/nrempel/blot/pull/17)).
- **[The simplicity audit](research/simplicity-audit.md)** ran separately on an iPhone 17 Pro with iOS 26.5. It counts the controls on each screen and ranks 15 simplifications. Screenshot links below are its captures.

Nobody signed in and no physical device was used. **Seen** was on screen in this walk, **audit** was on screen in the audit and **code** was read from source.

| # | Finding | Evidence |
| --- | --- | --- |
| 1 | First launch is close to right: the ink companion, "What's on your *mind?*" and a composer ([capture](research/audit/01-first-launch.png)). **Give Blot a role** and a subtitle compete with the one invitation that matters. | seen, audit |
| 2 | Write a role while creating a channel and the next screen says "Private role · Off for replies". The chief has been hired and told nothing. | seen |
| 3 | **Needs you · 3** counted one blocked task and two follow-ups that were only "Coming up". The number overstates what is needed ([capture](research/audit/04-channels.png)). | seen, audit |
| 4 | Needs you is a switch in a list. It filters the sidebar instead of showing the items. | seen, audit |
| 5 | Returning has five names: Needs you, Ready for review, Since you left, Catch Up and Plan my day. | seen, code |
| 6 | The channel title and the **…** menu both open channel details. The brief is a second sheet, and results, drafts, checks and reminders are further screens inside the first. | seen, audit |
| 7 | Channel details mixes the channel with the account, and carries up to 11 lines of fine print ([capture](research/audit/11-channel-details.png)). | seen, audit |
| 8 | The Send key can become ten other actions, such as a bell, a pencil or a calendar. More than a dozen kinds of row can stack above the composer. | code |
| 9 | **+** shows eight actions once a draft exists, and mixes attachments with an inference mode. | seen, audit |
| 10 | The jump-to-latest arrow appears when the whole conversation already fits on screen. | seen, audit |
| 11 | The return summary is a full-width material band under the system toolbar. It repeats, word for word, the question on the card below it ([capture](research/audit/03-conversation.png)). | seen, audit |
| 12 | Glass button styles appear at 16 places in five files. Some are inside scrolling content, such as **Attach to saved question** and **Ask about changes**. | code |
| 13 | There are two reminder systems: **Remind me** on a request and repeating follow-ups in the brief. The second has 10 controls and three warning footers ([capture](research/audit/35-repeating-follow-up.png)). | audit |
| 14 | **Review answer** puts five action rows above the answer and two below it ([capture](research/audit/31-share-answer-ready.png)). | audit |
| 15 | A pasted GitHub link takes three screens to reach its commits. | audit |
| 16 | Search floats over the last row in the sidebar, brief and answer list. | audit |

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

Signed out, Blot shows a hard, non-scrolling gate: the ink companion, “What’s on your *mind?*”, and **Continue with ChatGPT**. There’s no composer, **Give Blot a role** prompt, role or responsibility picker, sidebar, channel menu or Settings. The full flow is in [the first-run research](research/first-run.md).

- **Continue with ChatGPT** opens the plan-consent step before the sign-in browser. Canceling either step returns to the same gate.
- Starters appear only after sign-in, in an empty General, three at most, and only ones that work. **Read a document** leads until web search is verified. A starter fills the composer and never sends. They hide while there is a draft and do not return after the first finished answer.
- No role prompt in General, no tour, no connection list and no notification request.

### In a channel

- **Top:** sidebar button, channel seal and name. The **…** menu is removed. Tapping the name opens the channel page.
- **Empty channel:** the role in the user's own words, in serif, with one honest line beneath it, such as "Nothing scheduled. I'll use this when you write here."
- **Transcript:** full-width answers. Work worth tracking gets one card. An ordinary question gets an ordinary answer with no card.
- **Attention pill:** if this channel has something waiting that is off screen, one glass pill under the toolbar reads "1 needs you" or "2 since you left". Tapping scrolls to the exact card. It never opens a sheet, and scrolling to the item retires a *since you left* entry but never a decision.
- **Composer:** **+**, text, arrow. At most one line above it, chosen in this order: reply target, account or limit notice, attachments, suggestion, plan label. The plan label, **Using ChatGPT plan · Manage usage**, shows only when signed in with plan use and both the conversation and the composer are empty. The reply target and the **Send to …** label from #17 stay. While dictating, the dictation status replaces that line.
- **+** opens one sheet: **Photo**, **File**, **Link or source**, **Earlier answer**. Actions on a draft move to a touch-and-hold on the text field and to the same sheet under **More**, so nothing is gesture-only.

### In the sidebar

1. **Needs you**: each item is the question itself ("Trial figures are missing. Keep the partial findings?") with its channel. Absent when empty.
2. **Since you left**: finished answers and real changes. Absent when empty.
3. **Channels**: General first, pinned next, then recent. No group headings until a group has something to separate. The preview line is the most useful fact: a decision, a result, a draft or the next date.
4. **Saved workers**, one row, only once one exists.
5. **Search**, a **new channel** button and **Settings** at the edges. Search covers channels, answers and archived channels, and never covers a row.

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

Both groups come from one value in one file, so the sidebar, the pill, a notification and a shortcut always agree. Upcoming dates stay in the channel's preview line and on its page. Muted channels contribute only to Needs you. There is still no inbox tab.

### What merges, what hides

| Today | Becomes |
| --- | --- |
| Needs you filter, Ready for review, Since you left sheet, return band, Catch Up | The one list above |
| Channel details, Channel brief, Work and results, Channel files, Saved checks, Saved drafts, Reminders | One channel page with four sections and search |
| Channel brief "Use in replies", Brief sharing, Review recent context | A new role is used because the user wrote it. Every entry, including the role, has one labelled **Use in replies** choice in its menu. Excluding an exchange stays in that exchange's menu. |
| Responsibility, decision, procedure, note, commitment | The user just writes. Blot files it as **About this channel**, **Remembers** or **Coming up**. |
| Writing preference field | An item under **Remembers**, usually saved from a correction |
| Return check, other-channel check, background check, frequency, docs watch, weekly start | One **routine** with a source, a schedule and "tell me when" |
| Remind me, repeating follow-ups, result reminders | One **Remind me** sheet with three controls: what, when and repeat. The timezone appears only when it differs from the iPhone's. |
| Repository preview and Check in channel, with their footers | One action, **Show changes**, and one line: "Reads public commits from GitHub. No account used." |
| Proactive update switches, change alerts, failed-check alerts, mute, quiet hours | One **Alerts** choice per channel |
| ChatGPT accounts, plan, model, usage and sign out | **Settings**, one screen |
| Errors shown as a "Blot" alert | A line on the thing that failed, with its one recovery action |

### The channel page

One scrolling page, pushed from the title.

1. **About this channel.** Large serif text, edited in place. Beneath it: "Sent to OpenAI with your messages in this channel."
2. **Coming up.** Checks and follow-ups, soonest first, then Reminders and Saved requests. Saved requests have no schedule of their own.
3. **Remembers.** Decisions, preferences and facts, with source and **Forget**.
4. **Can use.** Connections and files, with the account named.
5. **Results.** The latest three, then **All results** with search. Opening one shows the answer first, with its version in the title, **Copy**, **Share** and one **…** menu.
6. **Channel options**, collapsed, four rows: Alerts (with its current value), Connections, Memory (Use recent messages, Share answers with other channels), Manage (Rename, Pin, Archive, Clear, Delete). iCloud sync is in Settings.

Empty sections are not drawn. A new channel's page is a role and a single sentence inviting the user to say more.

### The count

Counted from source on main with `grep -oE` over `Blot/*.swift`. "After" is a budget, checked in CI by workstream D1.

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

The screens people see most, using the audit's control counts:

| Screen | Before | After | What goes |
| --- | --- | --- | --- |
| First launch, signed out | 7 | 1 | Everything except **Continue with ChatGPT** |
| Conversation with a blocked task | 10 | 6 | **…**, the band's two icons, the jump arrow |
| Expanded card, two workers | 12 | 8 or fewer | Separate **Reply** and chevron targets. The row opens the thread. |
| Repeating follow-up | 10 | 3, plus Cancel and Save | Everything except what, when and repeat |
| Review answer | 8 | 5 or fewer | Five action rows and **Save to Files**, which Share already offers |

The eight sheets: consent, add, source preview, schedule, full review before a consequential action, Apple's calendar editor, sign-in browser and import review. Sheets never open sheets. [Apple's sheet guidance](https://developer.apple.com/design/human-interface-guidelines/sheets) says one at a time.

## 2. Visual language

Paper, ink and a little glass. Content is flat ink on paper. Controls float above it.

### Liquid Glass

Apple says it forms a layer for controls and navigation, and ["Don't use Liquid Glass in the content layer"](https://developer.apple.com/design/human-interface-guidelines/materials). In the [WWDC26 SwiftUI group lab](https://developer.apple.com/videos/play/wwdc2026/8120/), Apple's engineers add that without content scrolling underneath, "the glass effect really isn't providing any benefit."

| Glass | Never glass |
| --- | --- |
| System toolbar, menus and sheets, unmodified | Messages, answers, cards, evidence |
| The composer | Roles, memories, list rows |
| The attention pill | Buttons inside scrolling content |
| Jump to latest, only when there is somewhere to jump | Anything stacked on other glass |

- Regular variant only. The [clear variant](https://developer.apple.com/design/human-interface-guidelines/materials) is for rich media, and Blot is text.
- No custom backgrounds under bars. [Apple asks for these to be removed](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass) because they interfere with the scroll edge effect. The return band goes.
- The composer, its one line and the pill share a [GlassEffectContainer](https://developer.apple.com/documentation/swiftui/applying-liquid-glass-to-custom-views) per edge, so they can merge. No more than three custom glass shapes on screen.
- One prominent action per screen, filled with ink. Apple's guidance is to [color the background rather than the label to emphasize a primary action](https://developer.apple.com/design/human-interface-guidelines/color).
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

Three ink levels: primary, secondary and a 4.5% wash for cards and the user's messages. Nothing relies on shade alone. No uppercase headings or tracked captions. Rounded type appears only inside a channel seal. Semantic red stays for destructive actions.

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
| The listener | The companion leans toward the composer as you type after sign-in (exists) | You can start with a question, without setup |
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
| **Stopped** | It ended without a full answer | Stopped · Kept the first finding | stopped, closed |

The states in PRODUCT.md stay distinct in the fact that follows the word. Waiting for a device, a lost connection and a usage limit are **Paused** and name the cause, unless the user can fix it now, which makes them **Needs you**. A requested stop reads "Working · Stopping…" until it is confirmed. A failure with nothing to show is never **Ready**: it is **Needs you** with a recovery action, or **Stopped · Couldn't finish**.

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
- **Open:** sources beside the claims they support, the window and timezone, and each worker on one line. Tapping the line opens its thread, where a reply goes to that worker. Only **Stop** stays inline.
- **No echo.** A question appears once on screen. The pill hides while its card is visible.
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

**Before D1:** merge or close every open PR that edits the three files D1 splits.

| PR | Edits | What this plan does with it |
| --- | --- | --- |
| [#2](https://github.com/nrempel/blot/pull/2) corrections and reminder routines | all three | Keep. D7 merges its routine with the others. |
| [#3](https://github.com/nrempel/blot/pull/3) private GitHub | all three | Keep. D8 moves its settings. |
| [#13](https://github.com/nrempel/blot/pull/13) GitHub investigation | Blot, Store | Keep. D5 restyles its card. |
| [#14](https://github.com/nrempel/blot/pull/14) proactive updates | all three | Keep the scheduling and deep links. D7 replaces its settings screen. |
| [#16](https://github.com/nrempel/blot/pull/16) macOS CI | Channels | Merge first. It builds every later PR. |
| [#18](https://github.com/nrempel/blot/pull/18) App Intents | all three | Keep. D3 points it at the one list. |
| [#22](https://github.com/nrempel/blot/pull/22) Live Activity and widget | Blot, Channels | Keep. D3 points it at the one list. |

[#19](https://github.com/nrempel/blot/pull/19) and [#21](https://github.com/nrempel/blot/pull/21) do not touch the three files, but both edit shared project or model files, so land them first too.

### Who owns which file after D1

`Blot.swift` (2,716 lines), `Channels.swift` (2,699) and `Store.swift` (4,719) are why parallel work collides. D1 splits them so that each file has one owner.

| Owner | Files |
| --- | --- |
| D2 | `Ink.swift`, new `InkStyle.swift` |
| D3 | `Conversation.swift`, `Sidebar.swift`, `Attention.swift`, `Store+Attention.swift`; from open PRs, `IntentRouting.swift`, `Intents.swift`, `LiveSurface.swift`, `LiveActivityBridge.swift`, `Widgets/` |
| D4 | `ChannelPage.swift`, `NewChannel.swift`, `ChannelBrief.swift`, `WorkHistory.swift`, `CalendarImport.swift`, `Brief.swift`, `Store+Brief.swift` |
| D5 | `Assignment.swift`, `WorkerThread.swift`, `Results.swift`, new `WorkStatus.swift`; from #13, `Investigation.swift` |
| D6 | `Composer.swift`, `ComposerTarget.swift`, `Sources.swift`, `DocumentImport.swift`, `ShareReview.swift`, `Store+Draft.swift` |
| D7 | `Reminders.swift`, `Checks.swift`, `Store+Checks.swift`, `FollowUp.swift` (the follow-up editor, moved out of `ChannelBrief.swift`); from open PRs, `Routine.swift`, `ProactiveUpdates.swift`, `ProactiveSettings.swift` |
| D8 | `Settings.swift`, `Consent.swift`, `AccountNotices.swift`, `Browser.swift`, `Store+Account.swift`; from #3, `GitHubSettings.swift`, `GitHubConnection.swift` |
| D9 | `Specialists.swift`, `BrowserLab.swift`, the guide and README screenshots |
| Frozen until D9 | `Blot.swift`, `Router.swift`, `Store.swift`, `Workspace.swift`, `Storage.swift`, `Documentation.swift`, `ShareInbox.swift`, the account and model files (`Account`, `Identity`, `Inference`, `Protocol`, `Session`), the Xcode project, `scripts/test.sh` |

A stream that needs a frozen file asks in its PR and keeps the edit to a few lines. Each stream adds tests in its own `Tests/<Name>Checks.swift` and `BlotUITests/<Name>Tests.swift`, which D1 creates and registers. D1 also moves each existing UI test into the file of the stream that will change it. Everyone appends to `docs/progress.md`; keep both sections when it conflicts.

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
- Use a [buildable folder](https://developer.apple.com/documentation/xcode-release-notes/xcode-16-release-notes) in the project, and derive the portable file list in `scripts/test.sh` from files that import no Apple UI framework. Adding a file then touches neither.
- Add the surface budget to `Tests/Project.py`, set to the numbers at that commit. Each later PR may only lower it.

**Status:** in progress. See [what is verified](progress.md#split-the-large-files-and-add-a-router). The camera keeps one `.fullScreenCover`, because it has to fill the screen. Check views live in `Reminders.swift` so that `Checks.swift` stays portable.

| Stream | Portable tests | UI tests |
| --- | --- | --- |
| D2 | `InkChecks.swift` | `InkTests.swift` |
| D3 | `AttentionChecks.swift` | `AttentionTests.swift` |
| D4 | `ChannelPageChecks.swift` | `ChannelPageTests.swift` |
| D5 | `EvidenceCardChecks.swift` | `EvidenceCardTests.swift` |
| D6 | `ComposerChecks.swift` | `ComposerTests.swift` |
| D7 | `RoutineChecks.swift` | `RoutineTests.swift` |
| D8 | `SettingsChecks.swift` | `SettingsTests.swift` |
| D9 | `CutChecks.swift` | `CutTests.swift` |

The UI test files extend `BlotUITests`, so every test keeps its identifier.

*Accept:* the tour captures match before and after; every saved workspace still opens; `Blot.swift` is under 200 lines and no moved view file exceeds 1,300. *Tests:* all existing portable and UI tests pass with their bodies unmodified, plus a router test for the busy-navigation rule.

### D2. Ink and glass: the visual system

- Add the type, ink and motion tokens, `inkHaptic`, a glass modifier with an opaque fallback, and a `BrushLine`.
- Build the seal press, drying beads, count drop, receipt stamp and nap as views with previews. The other streams place them.
- Remove the haptic from copying.

*Accept:* every component renders in light, dark, largest text, Reduce Motion, Reduce Transparency and Increase Contrast; no timer runs at rest. *Tests:* a debug gallery behind `--ink-gallery` with UI captures; a portable test that beads are still when the last confirmation is old.

#### Kit

`Blot/Ink/` provides the system type scale, ink colors, optional motion, haptics and regular glass with a solid accessibility fallback. Use `InkStatus.resolve` for status rows, `InkWorkingIndicator` for confirmation freshness, and `BrushLine` for the reading boundary. The seal, count drop, receipt and nap are opt-in moments. Existing screens (including copy feedback) are unchanged.

Launch a Debug build with `--ink-gallery` or open the SwiftUI previews to inspect the kit without starting a workspace. The gallery also accepts `--gallery-dark`, `--gallery-large-text`, `--gallery-reduce-motion`, `--gallery-reduce-transparency` and `--gallery-increase-contrast` for isolated visual checks.

### D3. One list: sidebar, return and conversation frame

- Build `Attention` with the two groups and the rules above. Upcoming items leave Needs you.
- Replace the sidebar sheet with `NavigationSplitView`. Remove the custom edge drag, the filter switch, the Working and Scheduled sections, Catch Up and the return band and sheet.
- Add the pill, the count drop and the brush line. Hide the pill while its card is visible. Simplify first launch and the empty channel. Show up to three starters in an empty General after sign-in, with **Read a document** first until web search is verified. Show jump to latest only when the end is off screen. Inset lists so search never covers a row. *Audit 4, 10, 12, 14.*

*Accept:* `--tour --brief-tour` shows **Needs you** with one item, not three; a blocked task is reachable in two taps from any channel; draft and reading position survive the round trip; relaunch opens the last conversation; no starter shows before sign-in or after the first finished answer. *Tests:* each item kind lands in the right group; reading never clears a decision; muted and archived rules; update `testReturnToGroupedUpdates`, `testReturnReviewAtLargestTextSize` and the sidebar steps of `testDomainBrief`.

### D4. Channel page: one page for what a channel is

- Merge `Details` and `ChannelBrief` into the pushed page with the sections above. Keep `BriefItem` kinds in storage and stop asking the user to choose one.
- New channel asks for the responsibility first. A role written by the user is used in that channel's replies by default. Existing private entries stay private.
- One results list replaces Work and results, Channel files, Saved checks and Saved drafts. An opened result shows the answer first, with **Copy**, **Share** and one menu.
- Follow-up rows open D7's `FollowUp.swift` through the router, so neither stream edits the other's files. *Audit 2, 3, 6, 8.*

*Accept:* create a channel from one sentence and a name, with the role in use and disclosed; no nested sheets; every stored entry is still reachable, editable and deletable; four channel settings remain. *Tests:* migration keeps `shared` as saved; the new default applies only to new roles; update `testPrivateRoleSurvivesChannelCreation`, `testSwitchUnsentDraftsAfterRelaunch` and the brief and history steps of `testDomainBrief`.

### D5. Evidence card: one card, five words

- Map stored phases to the five words in a portable `WorkStatus`, with a fact and an age.
- Rebuild the card with finding, sources, couldn't check and one next step. Collapse the action rows into one menu. A worker row opens its thread and only **Stop** stays inline. Show at most one suggestion after an answer. *Audit 13.*
- The worker thread uses the same card and status, and its jump arrow follows the same rule as the conversation's.

*Accept:* an ordinary answer has no card; a partial result names what is missing without expanding; Stop shows *Stopping* until confirmed; VoiceOver reads assignment, status, age and action in that order. *Tests:* every phase maps to one word; a claim with no source has no link style; old confirmations show their age; update the assignment steps of `testScreenshotTour` and `testCombinedAnswers`.

### D6. Composer: send means send

- One line above the field, by the stated priority, with **Using ChatGPT plan · Manage usage** last. A starter fills the draft and never sends. Remove the Send key's other meanings. Keep an unmistakable **Stop** request local, as today. If two tasks could match, ask which one. No plan request is used.
- A recognized instruction (a role change, schedule, reminder or format) posts as the user's message, and Blot answers with an inline proposal labelled "On this iPhone". It uses no plan request. D7 supplies the routine card; until then the existing review opens from the proposal.
- Replace the **+** menu with one add sheet, and the shared-item review with the same sheet. A pasted GitHub link goes straight to the list of changes, with the date range on that screen and the destination named on the button that starts the read. *Audit 7, 11.*

*Accept:* the arrow's icon never changes except for a local Stop, and its label still names the reply target; never more than one line above the field at any text size; draft, attachment and reply target survive relaunch; no local instruction reaches OpenAI without a tap. *Tests:* priority order; each recognized phrase produces a proposal and no request; keep `testComposerTargetAndDraftContinuity` passing; update `testDraftSurvivesChannelSwitchAndRelaunch`, `testPublicReviewTour` and `testSelectByTitleBeforeAttaching`.

### D7. The chief: routines, receipts and change-only alerts

- One `Routine` covers return checks, weekly checks, the docs watch and result reminders. Migrate saved records and keep their permissions exactly.
- One **Remind me** sheet with what, when and repeat replaces both reminder forms. Say "Opens Blot. Doesn't run by itself." once. *Audit 1, 15.*
- Inline proposal card with **Start**, **Change time** and **Try once**. Receipts for every run. Honest wording from the table in section 3.
- One alert choice per channel. Remove quiet hours and per-type switches, and move anyone who had enabled an alert to the nearest choice without widening it.

*Accept:* "Do this every Friday, only bother me if something changed" becomes a routine in two taps after a result; an unchanged check makes a receipt and no alert; a failed check never reads as no change; denying notifications loses nothing. *Tests:* migration, no widened permission, one alert per assignment, alert wording carries no content, deep link to a resolved item explains the outcome.

### D8. Settings and consent

- One Settings screen from the sidebar: ChatGPT account, model, **Using ChatGPT plan · Manage usage**, connections, privacy, about. Remove these from the channel and the menu.
- One consent sheet design: what is sent, to whom, who pays, one primary button and **Not now**. The ChatGPT plan sheet also covers web search, once available, and its button is **Continue with ChatGPT**. GitHub keeps its own consent, with **Continue**.
- Supply account and limit notices for the composer's one line, with a reset time only when one is known. D6 places them.
- Give the locked Keychain state a **Try again** button. *Audit 9, 15.*

*Accept:* Settings fits one screen at the default text size; cancelling consent preserves the draft; identity never implies plan access; nothing provider-specific leaves the account layer. *Tests:* consent cancellation, ineligible and paused states, two accounts; keep `testAuthenticationSessionLoopbackDenial` and `testSignedOutHandoff` passing.

### D9. Cut and polish

- Remove the features listed below with their UI, tests and docs. Keep decoding their stored data so no history is lost. *Audit 5.*
- Move the private browser experiment out of the app's main files.
- Rewrite [the guide](guide.md) to match, aiming for a third of its present length. Refresh the tour and README screenshots.
- Walk the [experience review](experience-review.md) at the smallest phone, largest text, dark mode, VoiceOver and both Liquid Glass extremes.

*Accept:* the "After" budget is met and enforced; an old archive with every removed feature opens without loss; no screen has two prominent buttons; every row in the audit's per-screen table is resolved or has a written reason. *Tests:* an archive fixture containing each removed type; the full local tour.

## 5. Delete or demote

**Delete** removes the interface and the code that creates new records. Existing records stay readable. **Demote** keeps the capability one level deeper.

| Feature | Decision | Why |
| --- | --- | --- |
| Catch Up across channels | Delete | The one list replaces it |
| Plan my day, conflict finder, follow-up spacing | Delete | A planner inside an assistant. Ask the question instead. Calendar import stays. |
| Plan together for follow-ups | Delete | Same |
| Independent review and Weigh both answers | Delete | Doubles plan use for a power-user idea. Asking "check that" does it in words. |
| Compare answers, compare saved pages | Delete | Version comparison is a different product |
| Format example review, Keep this outline | Demote | Format is a remembered preference. "Use last Friday's format" attaches that exact report through **Earlier answer**, named and dated, with no separate review screen. |
| Select several follow-ups from an answer | Delete | One suggestion per answer |
| Reuse a brief, and brief export and import as JSON | Delete | Writing a sentence is quicker than managing templates |
| Move a conversation to a new channel | Demote | In an exchange's menu, with the choice of related messages behind it. |
| Saved specialists | Demote | PRODUCT.md defers them until routing is reliable. The sidebar row appears only once one exists. No new ones until then. |
| Multiple saved drafts | Demote | One automatic parked draft when a prepared draft needs the space. Existing ones appear in Results. |
| OpenAI Docs search and watch | Demote | A source in + and an ordinary routine, not its own feature |
| Title filters and quiet nonmatching checks | Demote | Part of a routine's "what counts as news" |
| Model picker | Demote | Settings only. The model used is under **How this was made**. |
| Read aloud | Demote | In the answer's menu, and it stays for accessibility |
| Quiet hours, three alert switches (proposed in #14) | Do not ship | One alert choice, and Focus |
| Private browser experiment | Demote | Developer-only, out of the main files, until [delegation](../ARCHITECTURE.md#leaving-the-app) is proven |

## Where this plan differs from the audit

All 15 of its simplifications are assigned to a workstream above. Five go further than the audit proposed.

| Audit proposal | This plan | Why |
| --- | --- | --- |
| 2. A **Privacy & context** sub-screen | A collapsed **Channel options** group | One level less, with fewer switches in it |
| 3. Keep **…** for account and model | Remove **…** | Both are set once and belong in Settings |
| 5. One-line prompt for **Weigh both answers** | Delete the feature | Asking in words does the same job |
| 6. Rename the brief to **Channel notes** | No separate brief to name | It is part of the channel page |
| 12. Make **Needs you** a filter chip | Show the items | A filter still hides the question |

## What this changes in stated rules

This plan changes three rules in PRODUCT.md, updated in the same PR:

1. **Needs you** is a list of the actual questions at the top of the sidebar, not a filter.
2. **Since you left** joins that list, with a small pill in the channel, instead of a summary in the conversation.
3. Work states are shown with five words. Every state PRODUCT.md lists stays distinguishable in the fact beside the word.

AGENTS.md is unchanged. Separately, [the guide](guide.md) says a channel role starts private. When D4 lands, a newly written role is used in that channel's replies by default, and that PR must update the guide.

Blot stays OpenAI-only. No workstream adds a provider, moves provider logic out of its layer or shows an integration that does not work.

## Deciding later

- Living documents — answers promoted with **Keep this updated** — live on the channel page under Results without adding a tab; see [living documents](living-documents.md).
- Voice, writes and remote workers get no placeholder in the interface. When proven, they join the composer, the evidence card and the routine.
- Widgets, Live Activities and shortcuts read the same one list. A Live Activity shows the age of its last confirmed status and ends when local work stops.
- The plan is a design judgment from research and a simulator walk. Before D9 ships, watch five people return to a blocked task and a finished one, and ask: "Is it still working? What does it need? Do you believe the answer?"
