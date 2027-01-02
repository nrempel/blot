# Blot live product experience pass — 2027-01-02 (Simulator-only)

[Round two: schedules, handoff and personal tasks](product-pass-live-r2-2027-01-02.md)

> **Environment:** Simulator-only (`Blot Sign-In`, iOS 27.0 Simulator, Xcode 26.6), built from `origin/main` at `68b8a68` (`Scheduled jobs on Agents API automations with the person's own API key (#74)`). Live ChatGPT sign-in was preserved across reinstall (`session-renewed`, `models-loaded`); no credentials were entered or logged. Live OpenAI Agents API checks used a personal spend-limited test key entered only via secret reference and deleted from Blot's Keychain at the end. No physical iPhone was used; Simulator-only results are not device-verified.

This pass complements [docs/research/product-pass-2027-01-02.md](product-pass-2027-01-02.md) by judging the live flows that the first pass could not reach: real ChatGPT answers, stopping mid-stream, adding and using an OpenAI API key, running a real hosted computer task end to end, saved-key Settings, reviewed Connections, and Alerts with a real sign-in.

## Verdict

Blot's underlying architecture is genuinely impressive: a real hosted computer task (`Read example.com title`) ran on OpenAI's cloud, returned the right answer, reported its exact cost (`~$0.22`), and deleted cleanly from OpenAI when asked. Alerts (`When it needs me`) also saved cleanly with a real sign-in, unlike the first pass's test-server run.

From a non-technical person's perspective, however, **live use still feels fragile and developer-heavy**:

1. **You cannot send a second message while Blot is answering.** Live `gpt-6.3-astra` answers take ~10–14 seconds to first word and stream slowly (~1–2 words every few seconds). While streaming, the composer replaces **Send** with **Stop**, blocking follow-up messages mid-work.
2. **Stopping a normal answer looks like a crash.** Tapping **Stop** prints `Couldn't check · <truncated prompt>-: Stopped receiving on this iPhone. Usage may still count.` directly below the partial answer, repeating the status line twice.
3. **Hosted computer answers scream "untrusted" and leak raw Markdown.** A completed `Ready` card labels both the answer and its receipt `untrusted` (`Answer · untrusted`, `How this was made · untrusted`) and renders `**"Example Domain"**` as literal asterisks.
4. **Settings can push a blank white screen**, and **Connections** still leads with `GitHub` and `Linear` / `Sentry` (already flagged in the first pass) before anything personal.

## Top ten

1. **P0 — Keep Send available while Blot is answering** (`08-first-answer-streaming.jpg`): do not replace **Send** with **Stop** when the composer has text; keep **Stop** on the active card so a person can send a second message mid-work.
2. **P0 — Fix blank Settings push** (`07-settings-blank.jpg`): tapping the Settings gear from Channels can push an empty white `Settings` view with no rows until relaunch.
3. **P0 — Remove `Couldn't check` from user-initiated Stop** (`09-stopped-answer.jpg`): stopping a normal answer should show a calm one-line `Stopped` note, not `Couldn't check · <truncated prompt>-:` with duplicated text.
4. **P1 — Replace `untrusted` on hosted computer cards with plain-English source attribution** (`10-computer-working.jpg`, `11-computer-ready.jpg`): say `From the web` / `Check before acting` instead of stamping `untrusted` twice on a completed answer.
5. **P1 — Render Markdown in hosted computer answers** (`11-computer-ready.jpg`): `The page title is **"Example Domain"**.` renders raw `**` asterisks instead of bold text.
6. **P1 — Surface cost on the collapsed computer card and make Delete confirmation visible above the composer** (`11-computer-ready.jpg`, `12-computer-receipt-cost.jpg`): show `About $0.22` next to `Ready`, and scroll or present a sheet when tapping `Delete from OpenAI` instead of hiding the inline confirmation behind the composer.
7. **P1 — Let `Use a computer…` and `Repeat a computer task…` open their sheets even when the composer is empty** (`06-add-sheet-with-key.jpg`): replace the dead-end `Write a task first.` alert with an editable task field inside the sheet.
8. **P1 — Move `Start on OpenAI's computer` above the fold and trim the 3-paragraph legal wall** (Use a computer setup): put the primary start action in a fixed bottom bar and summarize who pays + read-only limit in 3 short bullets.
9. **P2 — Fix empty-channel copy (`Nothing scheduled`)** (New personal channel): a brand-new `Lisbon trip` channel says `Nothing scheduled. Write a message to get started.` even when the person never asked to schedule anything.
10. **P2 — Reorder Connections for personal life, not software engineering** (`01-settings-connections.jpg`, `02-reviewed-servers.jpg`, *also covered by first pass*): lead with personal tools (Calendar, Reminders, Email) instead of `GitHub`, `Linear`, and `Sentry`.

---

## P0 findings

### P0-1. Composer replaces Send with Stop while Blot is answering, blocking a second message mid-work
- **Screen:** Conversation (`Lisbon trip`) while streaming a live ChatGPT answer
- **Screenshot:** `docs/research/product-pass-live/08-first-answer-streaming.jpg`
- **What is wrong:** Live ChatGPT streaming takes ~10–14 seconds to first word and streams slowly. While the answer is in progress, the composer's right-hand button switches to a black square **Stop** button even when the person has typed a follow-up draft. There is no way to send a second message without stopping the first answer.
- **Exact copy or layout change:** Keep the composer's right-hand button as **Send** whenever the draft is non-empty (matching D6's "Send always sends" contract). Keep **Stop** on the active `Working` card header (and only show **Stop** in the composer when the draft is empty).

### P0-2. Opening Settings from Channels can push a blank white screen
- **Screen:** Settings
- **Screenshot:** `docs/research/product-pass-live/07-settings-blank.jpg`
- **What is wrong:** Navigating back from a channel to Channels and tapping the Settings gear pushed a `Settings` screen with a back button and title, but completely blank white content below. Tapping back and re-entering Settings stayed blank until the app was terminated and relaunched.
- **Exact copy or layout change:** Ensure `Settings` always renders its `List` sections deterministically on push (avoiding a stale or double-pushed `Router` destination that mounts an empty view).

### P0-3. Stopping a normal answer prints `Couldn't check` and duplicates the stop notice
- **Screen:** Conversation (`Lisbon trip`) after tapping Stop mid-stream
- **Screenshot:** `docs/research/product-pass-live/09-stopped-answer.jpg`
- **What is wrong:** Stopping a normal personal-assistant answer shows `Stopped · Stopped receiving on this iPhone. Usage may still count. · just now` in the header, and then immediately below the partial text prints: `Couldn't check · <truncated prompt>-: Stopped receiving on this iPhone. Usage may still count.` A non-technical person reads `Couldn't check` as an error, not a cancellation they just requested.
- **Exact copy or layout change:** Remove the `Couldn't check · <prompt>:` error block for user-initiated stops. Keep a single calm status line in the header: `Stopped` (with `Usage may still count` inside `How this was made` or a quiet one-line footer).

---

## P1 findings

### P1-1. Hosted computer cards stamp `untrusted` twice on a completed answer
- **Screen:** Conversation (`Lisbon trip`) — hosted computer card (`Working` and `Ready`)
- **Screenshots:** `docs/research/product-pass-live/10-computer-working.jpg`, `docs/research/product-pass-live/11-computer-ready.jpg`
- **What is wrong:** Both while running (`How this was made · untrusted`) and when finished (`Answer · untrusted` and `How this was made · untrusted`), the word `untrusted` appears prominently on the card. To a non-technical person, `untrusted` sounds like a malware warning or a broken answer rather than "content read from external websites".
- **Exact copy or layout change:** Replace `Answer · untrusted` with `Answer · from the web` and `How this was made · untrusted` with `How this was made`. Keep the honest safety note inside the expanded receipt (`Blot asked it only to read; check before acting on web content.`).

### P1-2. Hosted computer answers render raw Markdown asterisks
- **Screen:** Conversation (`Lisbon trip`) — completed hosted computer card
- **Screenshot:** `docs/research/product-pass-live/11-computer-ready.jpg`
- **What is wrong:** The completed answer displays `The page title is **"Example Domain"**.` with literal `**` characters instead of bold text.
- **Exact copy or layout change:** Render hosted computer answers through the same Markdown text renderer used for normal ChatGPT answers.

### P1-3. Cost is hidden inside a collapsed disclosure, and `Delete from OpenAI` confirmation opens behind the composer
- **Screen:** Conversation (`Lisbon trip`) — completed hosted computer card
- **Screenshots:** `docs/research/product-pass-live/11-computer-ready.jpg`, `docs/research/product-pass-live/12-computer-receipt-cost.jpg`
- **What is wrong:**
  1. `OpenAI reports about $0.22 spent.` only appears after expanding `How this was made · untrusted`. On the collapsed card, a person who was just warned "each task stops at about $5" has no idea what the task actually cost.
  2. Tapping `Delete from OpenAI` expands an inline confirmation (`Stop and delete OpenAI's session`) **below the fold, hidden behind the composer**, and calls it `Stop and delete OpenAI's session` even when the task is already `Ready`.
  3. Placing `Delete from OpenAI` right next to `Remove card` makes it unclear whether `Remove card` leaves the session on OpenAI.
- **Exact copy or layout change:** Show `About $0.22` in the collapsed card subtitle (`Runs on OpenAI's computer · about $0.22`). Present `Delete from OpenAI` as a native confirmation dialog (`Delete this task from OpenAI?` / `Delete from OpenAI` / `Cancel`), and rename `Remove card` to `Hide from chat` (or explain `Keeps OpenAI's session` if not yet deleted).

### P1-4. `Use a computer…` and `Repeat a computer task…` show a dead-end `Write a task first.` alert when the composer is empty
- **Screen:** Composer `+` Add sheet
- **Screenshot:** `docs/research/product-pass-live/06-add-sheet-with-key.jpg`
- **What is wrong:** When a person opens `+` to start a computer task or a repeating task without typing in the composer first, Blot dismisses the sheet and pops a terse alert: `Blot / Write a task first. / OK`. That forces them to guess that they must type in the main chat box before opening `+`.
- **Exact copy or layout change:** Open the `Use a computer` or `Repeat a computer task` sheet directly with an editable `What should it do?` text field focused at the top, pre-filled with the composer draft if one exists.

### P1-5. `Use a computer` setup buries `Start on OpenAI's computer` below three dense paragraphs and technical IDs
- **Screen:** `Use a computer` setup sheet (scrolled; not attached to avoid exposing Organization/Project IDs)
- **What is wrong:** Before starting a simple read-only task, the person must scroll past ~150 words of dense prose (`OpenAI's Agents API`, `a few hundred thousand tokens`, `best-effort basis`) plus `Organization` and `Project` identifiers just to find the `Start on OpenAI's computer` button.
- **Exact copy or layout change:** Pin `Start on OpenAI's computer` in a bottom bar. Replace the three paragraphs with three short bullets: `Billed to your OpenAI API account (capped around $5 per task)`, `Read-only by default — never allow sites where a stray click matters`, and `Ordinary chat still uses your ChatGPT plan`. Tuck `Organization` and `Project` under a `Details` disclosure.

### P1-6. `Add API key` setup still reads like developer documentation
- **Screen:** Settings → Connections → `Add API key`
- **Screenshot:** `docs/research/product-pass-live/03-add-api-key.jpg`
- **What is wrong:** A non-technical person sees `OpenAI API key (optional)` and developer phrasing (`OpenAI API project`, `platform.openai.com`, `spend limit`) without a plain-English "why would I want this?" sentence at the top, and the `Pro/Business credits` pointer is easy to miss. (*Partially covered by first pass.*)
- **Exact copy or layout change:** Lead with one plain sentence: `Optional: lets Blot use a web browser in OpenAI's cloud or run scheduled checks while Blot is closed. Ordinary chat doesn't need this.` Keep the existing privacy guarantee (`Stays on this iPhone only`) right below.

---

## P2 findings

### P2-1. Brand-new personal channel says `Nothing scheduled.`
- **Screen:** Empty conversation (`Lisbon trip`)
- **Screenshot:** Captured during live pass (see `08-first-answer-streaming.jpg` immediately after first message)
- **What is wrong:** Creating a brand-new channel named `Lisbon trip` greets the user with `Nothing scheduled. Write a message to get started.` A person who just wants to plan a family trip wonders why Blot is talking about a schedule.
- **Exact copy or layout change:** Change the empty-channel state to `Ask Blot anything about Lisbon trip.` (or `Write a message to get started.`).

### P2-2. Settings → Connections leads with GitHub and developer-only reviewed servers (`Linear`, `Sentry`)
- **Screen:** Settings → Connections & `Your servers`
- **Screenshots:** `docs/research/product-pass-live/01-settings-connections.jpg`, `docs/research/product-pass-live/02-reviewed-servers.jpg`
- **What is wrong:** *Already covered by `docs/research/product-pass-2027-01-02.md`.* Confirmed live: `Connections` opens with `GitHub` at the very top, and `Your servers` offers only `Linear` and `Sentry`. For a personal assistant app, there is nothing here a non-technical person recognizes.
- **Exact copy or layout change:** Move `GitHub` and developer MCP servers into an `Advanced / Developer` section below personal connections (Calendar, Reminders, Email).

### P2-3. Saved-key Settings (`Always keep going`) uses iOS lifecycle jargon
- **Screen:** Settings → Connections (with API key saved)
- **Screenshot:** `docs/research/product-pass-live/04-settings-key-saved.jpg`
- **What is wrong:** `Always keep going` explains: `When iOS is about to stop a task you left running, finish it on OpenAI with your API key. Billed to your key, capped per run.` Mentioning `iOS is about to stop a task` sounds technical and slightly alarming.
- **Exact copy or layout change:** `When you leave Blot during a long task, finish it on OpenAI using your API key (capped per run).`

---

## Already excellent: do not lose

- **Real-time cost reporting (`0.22`) and honest read-only disclosure (`12-computer-receipt-cost.jpg`):** Telling the person `OpenAI reports about $0.22 spent.` and listing the exact browser steps (`Checking example.com`, `Checking page access`, `Connecting to example.com`) builds huge trust.
- **Clean remote deletion with explicit confirmation (`Stopped. OpenAI's session is deleted. Partial results kept.`):** Deleting the hosted task actually deleted the session on OpenAI (verified `0` sessions via API) while honestly keeping the local partial result.
- **Saved-key `Remove key` flow (`04-settings-key-saved.jpg`):** Tapping `Remove key` shows a clear inline explanation (`This disconnects Blot. Revoke the key at platform.openai.com to disable it everywhere.`) and cleanly removes the key from Keychain without touching the ChatGPT sign-in.
- **Alerts with real sign-in (`05-alerts-saved.jpg`):** Unlike the first pass's test-server run, selecting `When it needs me` saved cleanly with a live ChatGPT sign-in, with clear quiet-hours controls (`10:00 PM` to `8:00 AM`).
- **ChatGPT plan vs. API key separation:** Entering and deleting the OpenAI API key never disturbed the existing ChatGPT sign-in or ordinary chat.

---

## Cleanup & spend confirmation

- **Live Agents API spend:** `~$0.22` (one short read-only `Read example.com title` task).
- **Remote OpenAI cleanup verified via API (`2027-01-02`):**
  - `GET /v1/agents/sessions` → `200`, `count = 0`
  - `GET /v1/agents/automations` → `200`, `count = 0`
  - `GET /v1/agents/vaults` → `404` (none created)
- **Local Keychain cleanup verified in UI:** Removed API key via Settings → Connections → `Remove key` → `Delete key`; confirmed `Add API key` returned.
- **ChatGPT sign-in preserved:** `Blot Sign-In` remains signed in with the existing ChatGPT session intact.

## Not judged / Simulator-only boundaries

- **Spoken VoiceOver:** iOS Simulator does not provide spoken VoiceOver audio output; accessibility structure was previously audited via `AccessibilityTests` (2/2 passing on `e81c64e`).
- **Live scheduled-job creation & `Run now`:** Blocked during this pass by the `Write a task first.` empty-composer guard and scroll-target friction on `Do this every…`; no remote automation was created (verified `count = 0`).
- **Live `Keep going when I close Blot` background handoff & notification-tap routing:** Simulator cannot reliably trigger real iOS background task expiration or APNs-like identifier-matched notification taps; physical iPhone testing is still required.
- **Calendar & Reminders first-time OS permission prompts:** `Blot Sign-In` already granted Calendar and Reminders permissions in an earlier live pass (`ca8fa25`), so first-time iOS system prompts were not re-triggered to avoid erasing the signed-in Simulator.
