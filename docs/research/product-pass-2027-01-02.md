# Product experience pass, 2 January 2027

**Simulator-only.** Every observation and screenshot here comes from a Debug build of `ba9d8e6c30b65edccae831af3b87ef93ba498ab4` (`origin/main`) on an iPhone 17 Simulator (iOS 27.0, Xcode 26.6), driven by hand. Nothing here is a device result. No app code was changed.

How each state was reached:

| State | How | Visible label |
| --- | --- | --- |
| Signed out, consent sheet, OpenAI sign-in page | Real app, no arguments. No credentials were entered. | none |
| Signed in, personal channels ("Lisbon trip", "Home") | `--fake-responses` with a local stand-in server and a fixed `BLOT_UI_TEST` folder | `Test server` |
| Workers, sources, Needs you, populated sidebar | `--tour` | `· Tour`, `FICTIONAL TOUR` |
| Approval | `--tour --write-tour` | `· Tour`, "Demo only" |
| API-key mode | A real restricted test key typed into the app's own "Use a computer" sheet. The check passed. No computer task, background task or scheduled job was started, so nothing remote was created. The key was then deleted in the app. Screens that showed the real organisation and project are described, not pictured. | `Test server` |

Not judged, and why:

- **Quality of a real first answer.** No live ChatGPT sign-in existed on this machine. All answers are stand-in text.
- **A question in Needs you.** The only question flow found is inside a running computer task, which would have needed a remote session. Only the approval was exercised.
- **Settings after a key is saved.** In test-server mode Settings shows "API key management isn't available here", so "Always keep going" and "Remove key" were read in `Blot/Settings.swift`, not seen.
- **Spoken VoiceOver.** Labels were read from the accessibility tree. VoiceOver itself was not run.
- **Scheduled jobs and background connectors.** No surface for either appeared in any state reached.

All screenshots are in `docs/research/product-pass/` (402 × 874 JPEG, synthetic content only).

## Verdict

Blot has the bones of the best app in its class and the skin of a developer tool. The first screen, the conversation, the sidebar, Settings root, relaunch restore, dark mode and the honesty of every consent and receipt are already better than most assistants. But a person who opens it for a Lisbon trip or the household bills meets GitHub before their calendar, "OpenAI Docs" in the attach sheet, an "OAuth client ID" message on their channel's connection page, a "Routine" that never repeats, an alerts choice that would not change, and a "Use a computer" sheet that asks them to tick `api.agents.write`. Almost all of this is wording, ordering and hiding, not missing capability. The product does the hard things well and then shows too much of how. The fix is to lead every surface with the person's life, push every developer noun one level down, and cut the number of choices on five screens by half.

## Findings

Each finding lists the screen, the screenshot, what is wrong, and the smallest change. File names are where the quoted copy lives today.

### P0: breaks the "personal assistant, simple" promise

**P0-1. A personal channel's Connection page leads with GitHub twice and ends with build instructions.**
Screen: channel page › Channel options › Connection. Screenshot: `product-pass/26-channel-connection-top.jpg`.
Order seen in a "Lisbon trip" channel: "Public GitHub" (Review public commits), "GitHub" (Connect GitHub), "Connections · Microsoft 365: Not configured in this build. This build has no Microsoft app registration… follow Self-install in the README and add your own client ID", the same for Google Calendar, and last "Calendar and Reminders" with two Off rows that cannot be tapped. A person with no GitHub account sees two GitHub sections, two developer error messages, and the only two things they want are dead rows at the bottom.
Change: reorder and hide.
1. "Calendar and Reminders" first, with real toggles (or a "Turn on" button that asks for permission).
2. "Accounts" second: Google Calendar, Microsoft 365, GitHub as three equal rows, each "Connect".
3. A provider that is not configured in this build is not shown at all in Release; in Debug show one footnote, "Google and Microsoft need a client ID in this build. See README."
4. Remove the "Public GitHub" section from this page (see P0-2).
Smallest diff: reorder the sections in `Blot/ChannelPage.swift`; in `Blot/GoogleDevice.swift` and `Blot/MicrosoftDevice.swift` return no row instead of "Not configured in this build" outside Debug. Rename the row "Connection" to "Connections".

**P0-2. "Public GitHub" and "OpenAI Docs" are the only entries under "Link or source" in the + sheet.**
Screen: composer › +. Screenshots: `product-pass/40-plus-sheet-top.jpg`, `product-pass/28-public-github-sheet.jpg`, `product-pass/42-openai-docs.jpg`.
The attach sheet every user opens has a section whose whole content is a commit reviewer ("GitHub link or owner/project", "first five commits") and a developer documentation search. There is no "Paste a link", no Calendar, no Photo library (only Camera). This single section tells a non-developer the app is not for them.
Change: "Link or source" becomes:
- Paste a link
- Calendar (when allowed)
- Earlier answer
"Public GitHub" and "OpenAI Docs" appear only when the channel has GitHub connected or the draft contains a github.com or OpenAI docs link; otherwise they live under More › "Developer sources". Add "Photo library" next to Camera.
Smallest diff: in `Blot/Composer.swift` move the two buttons into the existing "More" group behind one condition; no feature is removed.

**P0-3. The alerts choice would not change.**
Screen: channel page › Channel options › Change alerts. Screenshots: `product-pass/23-alerts.jpg`, `product-pass/25-alerts-stuck-quiet-hours.jpg`, `product-pass/59-alerts-dead-end-home.jpg`.
Choosing "When it needs me" raised the iOS notification prompt. After Allow the tick stayed on "In Blot only" and the footer became "This channel changed. Review alert settings again." Tapping again did nothing, in two channels, and the Quiet hours switch I had turned on was off on return. Seen in test-server mode only; it may be specific to that mode and is unverified with a real sign-in or on a device. If it reproduces there, a person can never turn alerts on.
Change: verify on a real sign-in first. Whatever the cause, the failure copy must say what to do: "Couldn't save. Try again." with the row still tappable. Keep Quiet hours when the alert choice fails.
Smallest diff: in `Blot/Store+Proactive.swift`, distinguish "the channel really changed" from "the save was refused" and use the new copy for the second.

**P0-4. "Use a computer" is a three-screen wall that asks a normal person to tick API scopes.**
Screen: + › Use a computer…. Screenshot: `product-pass/74-computer-key-setup.jpg`.
Before the key field: three dense paragraphs ("OpenAI's Agents API", "Blot has no server and pays for nothing", "a few hundred thousand tokens"), then "Choose Restricted and allow only api.agents.read, api.agents.write and api.responses.write", then "Set a monthly hard spend limit on the key, and on its project under Limits". It is honest and complete, and it is where a non-technical person stops. After a key is saved the same sheet shows the raw project identifier, puts "Delete key from this iPhone" above the primary button, and "Start on OpenAI's computer" is below the fold.
Change: two lines first, everything else behind one disclosure.

> **Let Blot use a browser for this**
> Blot can open websites on a computer run by OpenAI and read them for you. It only reads: it never buys, submits or posts.
> This is paid separately from ChatGPT, through your own OpenAI account. Each task stops at about $5.
> [Set up (3 steps)]   [Not now]
> ▸ How it works and what is shared

The three steps become one screen each with one action: "Open OpenAI and create a key", "Set a monthly limit", "Paste the key". The scope names move to a "Copy the three permissions" button. With a key saved, the sheet is: the request, one line "Billed to your OpenAI account, up to about $5", the primary button at the top, and "Key and account" as a row that opens the organisation, project and delete.
Smallest diff: in `Blot/ComputerCard.swift` wrap the three paragraphs and the account rows in `DisclosureGroup`s and move the primary button above them.

**P0-5. A "Routine" does not repeat.**
Screen: channel page › Routines. Screenshots: `product-pass/29-routines-empty.jpg`, `product-pass/30-new-routine.jpg`, `product-pass/33-routine-receipt.jpg`.
The form suggests the name "Morning summary" and has no "when". The footer admits "Saving a routine schedules nothing" and sends the person to build an iOS Shortcuts automation. Tapping a saved routine opens the editor, not a run. The word promises "every morning"; the feature is a saved prompt.
Change, smallest first: rename the surface to what it is and make the row run it.
- Title "Saved requests". Empty state: "Save something you ask often, like 'What's on this week?'. Tap it to ask again."
- Row tap runs; a trailing "…" edits.
- One row at the bottom: "Run it on a schedule ▸" that explains Shortcuts in three steps.
Keep the name "Routines" only for the day a time can be chosen in Blot.
Smallest diff: copy and row action in `Blot/RoutineViews.swift`.

**P0-6. The only approval a person can see is a GitHub pull request.**
Screen: `--tour --write-tour`. Screenshots: `product-pass/71-write-tour.jpg`, `product-pass/72-approval-receipt.jpg`.
The card's structure is the best thing in the app (see "Must not be lost"). Its content is `example-studio/checkout`, `fix/trial-label`, `Checkout.swift +6 −14`. The same is true of the main tour: "Why are fewer people starting trials?", "Reading iOS changes", "Analytics access expired". Every demonstration of Blot doing real work is a software company.
Change: make the default tour a household. Channel "Home": "Is the boiler service booked?" with workers "Calendar check" and "Email check"; Needs you: "Add 'Boiler service, Tue 9:00' to Family calendar?" with rows Calendar, When, Title, Effect, and buttons "Add event", "Edit", "Decline". Keep the pull-request tour behind `--write-tour`.
Smallest diff: fixture strings in the tour state in `Blot/Store.swift`; no view changes.

### P1: clearly confusing

**P1-1. Two buttons named "Channels" sit side by side, and one did nothing.**
Screen: conversation toolbar. Screenshot: `product-pass/05-after-signin-general.jpg`.
A back chevron and an ink drop are adjacent. Both are labelled "Channels" to VoiceOver. The chevron opened the sidebar; the ink drop did nothing on repeated taps in several sessions (Simulator).
Change: one control. Keep the ink drop with its count and remove the chevron, or keep the system chevron and move the count onto it.
Smallest diff: `Blot/Conversation.swift`, the `.topBarLeading` item.

**P1-2. The answer menu has eleven items.**
Screen: answer › "…". Screenshot: `product-pass/10-answer-actions.jpg`.
Open thread, Reply to…, Copy, Read aloud, Edit copy, Make a follow-up, Keep this updated, Keep in brief, Move to new channel, Remind me to revisit, Delete request. It runs off the screen. "Make a follow-up", "Keep this updated" and "Remind me to revisit" overlap; "thread", "brief", "request" and "Edit copy" are internal words.
Change: five items and a submenu.
- Reply
- Copy
- Read aloud
- Remind me
- Remember this
- More ▸ Keep this updated, Edit a copy, Move to a new channel, Delete
Smallest diff: group the rest in a `Menu("More")` in `Blot/Assignment.swift`.

**P1-3. "Options" holds one item that repeats the title tap.**
Screen: conversation › "…". Screenshot: `product-pass/11-options-menu.jpg`.
The menu contains only "Channel page", which is what tapping the channel name already does.
Change: remove the button. The toolbar becomes: sidebar, channel name.
Smallest diff: delete the `.topBarTrailing` item in `Blot/Conversation.swift`.

**P1-4. Channel options shows up to twelve rows and a global setting.**
Screen: channel page › Channel options. Screenshot: `product-pass/22-channel-options.jpg`.
Alerts (switch) and Change alerts (row) are two controls for one idea, and the switch is on while the row says "In Blot only". Then: Use recent messages, Share answers with other channels, Connection, Rename, Pin, Archive, Share transcript, Clear channel, Delete channel, then "Your devices: iCloud sync, Off, Off. Everything stays on this iPhone."
Change: four rows.
- Alerts: In Blot only ▸ (one row; the switch goes)
- Connections ▸
- Memory ▸ (Use recent messages, Share answers with other channels)
- Manage ▸ (Rename, Pin, Share transcript, Archive, Clear, Delete)
Move iCloud sync to Settings.
Smallest diff: `Blot/ChannelPage.swift`; the sync row already has its own view in `Blot/SyncSettings.swift`.

**P1-5. A second message cannot be sent while an ordinary answer is being written.**
Screen: conversation, answer streaming. Screenshot: `product-pass/38-draft-while-working.jpg`.
Send turns into Stop. The draft is kept, which is good, but it can only be sent after the answer ends. In a worker thread the second message is accepted at once (`product-pass/66-worker-redirected-ready.jpg`). The product contract puts "the second message during active work" first.
Change: when the draft is not empty, show Send; Stop moves onto the "Working" row, where workers already have it. Sending stops the current answer and continues with both messages.
Smallest diff: the `key` choice in `Blot/Composer.swift`: prefer send when the draft has text.

**P1-6. A Needs-you item with no way forward.**
Screen: `--tour`, sidebar › Needs you › "Analytics access expired". Screenshot: `product-pass/70-needs-you-access-expired.jpg`.
The thread shows "Needs you · Analytics access expired" and one grey pill, "Close request". Nothing says what to do, and the only action abandons the work. The pill looks disabled.
Change: one sentence and two buttons.

> Blot lost access to Analytics, so this part stopped. Reconnect and it will carry on from here.
> [Reconnect]   [Skip this part]

Smallest diff: `Blot/WorkerThread.swift`, add the sentence and a primary button that opens the connection.

**P1-7. Settings › Connections is GitHub, "Your servers" and an API key.**
Screen: Settings › Connections. Screenshots: `product-pass/48-settings-connections.jpg`, `product-pass/49-your-servers.jpg`.
GitHub is the first and only named service. "Your servers" opens a page that says "Blot doesn't use these servers in conversations yet." Calendar, Reminders, Google and Microsoft are not here at all; they exist only on each channel's page. For a person without GitHub the screen has nothing for them.
Change:
- "On this iPhone": Calendar, Reminders
- "Accounts": Google, Microsoft, GitHub (equal rows)
- "Advanced ▸": Your own connector (was "Your servers"), OpenAI API key
Smallest diff: section order and one `NavigationLink("Advanced")` in `Blot/Settings.swift`.

**P1-8. The two-account story is told in three places with three vocabularies.**
Screens: sign-in consent, Use a computer, Keep going. Screenshots: `product-pass/02-plan-consent.jpg`, `product-pass/74-computer-key-setup.jpg`.
"Your eligible ChatGPT plan. No separate API charges." / "billed to your own OpenAI API account, separately from your ChatGPT plan" / "API project", "Your API key, billed per use". Each is true. Together a person cannot tell that there are exactly two things. It is not understandable in one read.
Change: one sentence, used everywhere, word for word:

> Chat uses your ChatGPT plan. Browser tasks are extra and are paid through your own OpenAI account.

Replace "No separate API charges" on the sign-in sheet with "Nothing extra to pay." Replace "API project" with "OpenAI account".
Smallest diff: copy in `Blot/Store+Account.swift`, `Blot/ComputerCard.swift`, `Blot/BackgroundConsent.swift`, `Blot/Settings.swift`.

**P1-9. The sign-in sheet lists things the person has never seen.**
Screen: first launch › Continue with ChatGPT. Screenshot: `product-pass/02-plan-consent.jpg`.
"your message, recent channel exchanges, writing preferences, shared brief entries and selected evidence". On first launch there are no channels, briefs or evidence.
Change:

> **What is sent**
> What you write, and the parts of earlier conversation Blot needs to answer. Nothing is sent until you send a message.

Keep the full list in Settings › Privacy.
Smallest diff: copy in `Blot/Store+Account.swift`.

**P1-10. Three names for alerts, three meanings of "look after".**
Screens: channel page, Reminders. Screenshots: `product-pass/21-role-saved.jpg`, `product-pass/34-reminders-empty.jpg`.
"Alerts", "Change alerts" and "Channel alerts" are one setting. "What should this channel look after?" is the role; "Looking after" is the heading over Reminders and Routines; the grey card "Tell Blot a little more about what you'd like it to look after." stays after a role is saved and cannot be tapped.
Change: "Alerts" everywhere. Heading "Role" becomes "About this channel"; "Looking after" becomes "Coming up". Hide the grey card once a role exists; before that, make it the button that opens the editor.
Smallest diff: copy in `Blot/ChannelPage.swift` and `Blot/Reminders.swift`.

**P1-11. Empty states lead with what is not there.**
Screens: new channel, Reminders. Screenshots: `product-pass/54-home-empty.jpg`, `product-pass/34-reminders-empty.jpg`.
A new "Home" channel says "Nothing scheduled. I'll use this role when you write here." General gets three starters; a personal channel gets none. Reminders says "Use Remind me on a follow-up or a completed request" and has no way to add one.
Change: Home: the role, then three starters: "What's due this week?", "Remind me about…", "Help me plan…". Reminders: "Nothing to remember yet. Ask Blot: 'Remind me Friday to call the plumber.'" with a "+" that puts "Remind me " in the composer.
Smallest diff: `Blot/Conversation.swift` (reuse the General starters view), `Blot/Reminders.swift`.

**P1-12. First-screen starters are generic.**
Screen: General after sign-in. Screenshot: `product-pass/05-after-signin-general.jpg`.
"Read a document", "Think something through", "Make a plan" could be any chatbot.
Change: "Plan a trip", "Sort out this week", "Read a letter or bill for me".
Smallest diff: three strings in `Blot/Conversation.swift`.

**P1-13. Archive warns in internal words.**
Screen: Channel options › Archive. Screenshot: `product-pass/60-archive-confirm.jpg`.
"Return checks and Docs watches turn off. Local work and scheduled reminders continue."
Change: "This channel moves to Archive in the sidebar. Reminders keep working. You can bring it back any time."
Smallest diff: one string in `Blot/ChannelPage.swift`.

**P1-14. "Keep going when I close Blot" is offered, then refused.**
Screen: + with an empty draft and a key saved. Screenshot: `product-pass/73-plus-sheet-with-key.jpg`.
Tapping it shows an alert, "Write a task first." Other draft-only entries are correctly hidden when the draft is empty.
Change: hide it with the rest.
Smallest diff: the same draft condition in `Blot/Composer.swift`.

### P2: polish

| # | Screen | Screenshot | What is wrong | Change |
| --- | --- | --- | --- | --- |
| P2-1 | First launch | `product-pass/01-first-launch.jpg` | Beautiful, but nothing says what Blot is or that it is free. | One line under the headline: "A personal assistant for your life. Free, and it uses your ChatGPT plan." |
| P2-2 | Composer with a draft | `product-pass/36-composer-draft.jpg` | +, dictate, voice and send share the text's row, so eleven words wrap to three narrow lines. | With text present, hide dictate and voice; text takes the width. |
| P2-3 | + button | `product-pass/40-plus-sheet-top.jpg` | VoiceOver name is "Connections and context"; the sheet is titled "Add" and starts with Photo. | Label "Add". |
| P2-4 | + › More | `product-pass/40-plus-sheet-top.jpg` | "Set draft aside", "Make follow-up", "Use draft as channel role", "Add independent review", "Review before sending": six power tools, internal names. | Keep "Save for later" and "Get a second opinion"; move the rest to the channel page. |
| P2-5 | New channel | `product-pass/53-new-channel-home-filled.jpg` | "Use in replies" switch is unexplained; footer "This grants no access and schedules nothing." reads as legal text. | Remove the switch (on by default, editable later). Footer: "Blot reads this each time you write here." |
| P2-6 | Channel page › + | `product-pass/18-channel-add-menu.jpg` | "Add role", "Add writing preference", "Reuse a brief". | "Describe this channel", "How I like answers written", "Copy notes from another channel". |
| P2-7 | Worker status | `product-pass/66-worker-redirected-ready.jpg` | "Ready · Finding available": two words for one state; "Finding" is analyst language. | "Done". |
| P2-8 | Worker thread | `product-pass/68-how-made-empty.jpg` | "How this was made" opens to nothing (tour). Also shown, in the past tense, on work still running. | Hide the row when it has no content. |
| P2-9 | Sidebar | `product-pass/13-sidebar-first.jpg`, `product-pass/69-tour-sidebar.jpg` | Title "Channels" above a section also called "Channels" that holds only General. | Drop the section header for General. |
| P2-10 | Routine receipt | `product-pass/33-routine-receipt.jpg` | "The answer is in the channel." is not tappable; the person backs out two levels. | Make the row open the answer. |
| P2-11 | Quiet hours | `product-pass/25-alerts-stuck-quiet-hours.jpg` | "Some repeats resume when you reopen Blot." | "Reminders due in quiet hours arrive when they end." |
| P2-12 | Privacy | `product-pass/50-privacy.jpg` | Short, which is right, but names GitHub alone, says "Keychain", "shared brief entries", "model provider", and has nothing on the API key or deleting data. | "Your sign-ins stay on this iPhone. Blot has no server." Add one line on the optional key and one on Clear/Delete. |
| P2-13 | Archived channel | `product-pass/62-archive-shown.jpg` | Opens like any channel, with a live composer and no sign it is archived. | A quiet "Archived · Restore" bar above the composer. |
| P2-14 | Conversation, largest text | `product-pass/80-ax5-conversation.jpg` | The `Test server` pill overlaps the "Blot" name. Test-only pill, but check that no real status pill uses that position. | Give the pill its own row. |
| P2-15 | Conversation | `product-pass/72-approval-receipt.jpg` | "Jump to latest" arrow sits on top of the next bubble, and appears in an empty conversation when the keyboard opens. | Show only when more than a screen from the end. |
| P2-16 | Sidebar, VoiceOver | `product-pass/13-sidebar-first.jpg` | The Settings gear did not appear in the accessibility tree in three snapshots, although the code labels it "Settings". Unverified; may be the Simulator bridge. | Check with VoiceOver on a device. |
| P2-17 | Key saved | not pictured (real account) | Raw `proj_…` identifier shown as "Project" / "API project". | Show the organisation name only; identifier behind "Details". |

## Journey notes

1. **First launch.** One mark, one headline, one button (`01`). Cancelling the OpenAI page returns cleanly (`04`). After sign-in the composer is ready and it is obvious what to do (`05`). The consent sheet is the only stumble (P1-9). Real answer quality not judged.
2. **Personal channel.** Creation is one screen and fast (`53`). The channel page is calm when collapsed (`21`, `17`). "Memory" is not a word on the page; it is split into Role, notes, "writing preference" and "brief" in the + menu (P2-6), and into "Use recent messages" under options.
3. **Task, second message, stop.** Workers group under the request with their own Stop (`64`); a worker's composer names its target, "Message Checkout review", and takes a second message at once (`66`). Ordinary answers do not (P1-5). Sources are compact and dated (`67`). "I couldn't verify whether trial starts fell" is exactly the right honesty.
4. **Needs you.** The approval is clear on every choice (`71`, `72`). The access-expired item is a dead end (P1-6). Question not exercised.
5. **Routines and Remind me.** P0-5, P0-3, P1-11. The receipt itself is clear: "Ready · Started from Routines · The answer is in the channel." (`33`).
6. **+ sheet.** Thirteen entries with a draft. Noise for this person: Public GitHub, OpenAI Docs, Add independent review, Review before sending, Use draft as channel role. Needs explaining: Earlier answer, Set draft aside, Make follow-up. Missing: Photo library, Paste a link.
7. **Settings.** Six rows at the root (`46`): excellent. Everything developer-shaped is one level down in Connections (P1-7). The API key is honest and too heavy (P0-4, P1-8).
8. **Connections.** GitHub is special: its own two sections on each channel's page, first in Settings, first in the + sheet (P0-1, P0-2, P1-7).
9. **Sidebar, archive, relaunch.** With a fixed test folder, relaunch reopened the "Home" channel with its answer and the unsent draft "Also the boiler service" (`57`). Archive is reversible through "Show archive" (`61`, `62`). Needs you sits above everything (`69`).
10. **Dark mode and largest text.** Dark mode is clean on all three screens (`76`, `77`, `78`). At the largest size the channel page and sidebar reflow without clipping (`79`, `81`); the conversation has one test-only overlap (P2-14).

## Top ten, in order

1. Put Calendar and Reminders first and GitHub last, as one account among three, on the channel Connection page and in Settings › Connections; never show "not configured in this build" text in Release. (P0-1, P1-7)
2. Move "Public GitHub" and "OpenAI Docs" out of the + sheet's main list; add "Paste a link" and "Photo library". (P0-2)
3. Confirm the alerts choice on a real sign-in and make it save, with a failure message that says what to do. (P0-3)
4. Rewrite "Use a computer" as two lines, one button and one disclosure; primary action on top; scopes behind "Copy the three permissions". (P0-4)
5. Make Routines honest: rename to "Saved requests", tap to run, scheduling explained in one row. (P0-5)
6. Replace the software-company tour with a household one, including a calendar approval. (P0-6)
7. One sidebar button in the toolbar, and remove the one-item "Options" menu. (P1-1, P1-3)
8. Cut the answer menu from eleven items to five plus More; cut Channel options from twelve rows to four. (P1-2, P1-4)
9. Let a second message be sent while an answer is being written. (P1-5)
10. One sentence for the two accounts, used everywhere, and a plain-words sign-in sheet. (P1-8, P1-9)

## Already excellent: do not lose

- **The first screen.** One mark, "What's on your *mind?*", one button. No carousel, no feature list.
- **Opening straight into a conversation** with the composer ready and no setup.
- **The approval card's shape:** "Needs your decision. Nothing has been sent.", what, where, as whom, the exact text, the effect in one sentence, a primary button named for the action ("Open PR", not "Approve"), Edit and Decline, then an honest receipt. Keep the shape; change the example.
- **Honesty everywhere:** "I couldn't verify whether trial starts fell", "Demo only. Nothing was created on GitHub", "Saving a routine schedules nothing", `Test server`, `FICTIONAL TOUR`. The app never claims more than it did.
- **The consent pattern** of What is sent / To whom / Who pays, repeated for sign-in and for background work.
- **Settings root:** six rows.
- **Relaunch restore** of channel, answer and unsent draft; drafts shown in the sidebar as "Draft · …".
- **Needs you at the top of the sidebar** and the count on the ink drop.
- **Workers grouped under the request,** each with its own Stop, and a composer that names who it is talking to.
- **Sources:** dated, compact, one tap.
- **Archive that is reversible** from a visible row.
- **Channel options collapsed by default,** and draft-only + entries hidden when the draft is empty.
- **Deleting the key:** an inline confirm that says it only disconnects Blot and where to revoke the key.
- **Dark mode, Dynamic Type reflow, the serif role text and the monochrome ink identity.**
