# Event triggers without a Blot server

*Status: research and decision document. One piece is implemented: the **Run a Blot Routine** App Intent (see [Implemented now](#implemented-now)). Hosted polling and connector change checks are not implemented.*
*Checked date: **2027-01-01**. Builds on [triggers-skills-coding.md](triggers-skills-coding.md), which holds the wider survey and the full source index.*

An event trigger is "when X happens, do Y". Blot has no server, so nothing of Blot's can receive a webhook or send a push. This document asks which triggers still work, what each costs, and which to build first.

## Evidence labels

- **Verified:** read in official documentation on the checked date, linked inline.
- **Inference:** a design choice that follows from verified constraints and Blot's product contract.
- **Unverified:** documented or designed behavior that has not been exercised on a physical iPhone or a real provider account.

## Summary

| Trigger path | Needs | Runs while the phone is locked or off | Latency | State |
| --- | --- | --- | --- | --- |
| Shortcuts personal automation → **Run a Blot Routine** | Nothing beyond Blot and Shortcuts | No. Blot opens and asks for unlock | Seconds after unlock | Implemented, device behavior unverified |
| Scheduled hosted job that polls (Agents API automation) | The person's own OpenAI API key, and a vault credential for private data | Yes | The cron interval | Deferred until scheduled jobs land |
| Connector change check with a cursor, on the phone | A connected account | No. Only when Blot is open or iOS grants a background refresh | Opportunistic | Deferred. GitHub commit checks already exist |
| Provider webhooks and push (Graph subscriptions, Gmail watch, GitHub webhooks) | A public HTTPS receiver | n/a | Real time | Declined: needs a server |

## 1. Apple-side triggers handing off to Blot

### What Shortcuts can trigger on

- **Verified:** iPhone personal automations can start on Time of Day, Alarm, Sleep, Arrive, Leave, CarPlay, Email, Message, Transaction, App, Apple Watch Workout, NFC, Wi-Fi, Bluetooth, Sound Recognition, Airplane Mode, Low Power Mode, Battery Level, Charger and Focus modes such as Do Not Disturb ([Add automations to Shortcuts](https://support.apple.com/guide/shortcuts/add-automations-apdfbdbd7123/ios), [Intro to automations](https://support.apple.com/guide/shortcuts/intro-to-automation-shortcuts-apd690170742/ios)).
- **Verified:** there is no Shortcuts trigger for a calendar event changing, a GitHub event or an arbitrary webhook. The Email trigger watches accounts set up in Apple Mail, not mail read only in the Gmail or Outlook apps.
- **Verified:** automations are local to the device. They reach other devices through iCloud switched off.
- **Verified:** an automation can be set to run without asking, and Shortcuts has a per-shortcut setting for running when locked.

So the Apple side covers **time**, **Focus**, **location** and **device state** well, and covers mail and messages only for Apple Mail and Messages. It does not cover changes inside GitHub, Outlook or a calendar.

### What an App Intent may do when triggered

- **Verified:** `supportedModes` decides whether an intent runs in the foreground or background, and replaces `openAppWhenRun`, which is deprecated from iOS 26 ([supportedModes](https://developer.apple.com/documentation/appintents/appintent/supportedmodes), [openAppWhenRun](https://developer.apple.com/documentation/appintents/appintent/openappwhenrun)).
- **Verified:** by default an intent may run while the device is locked. `authenticationPolicy` can require local device authentication or an unlocked device first ([authenticationPolicy](https://developer.apple.com/documentation/appintents/appintent/authenticationpolicy), [IntentAuthenticationPolicy](https://developer.apple.com/documentation/appintents/intentauthenticationpolicy)).

**Inference, and the choice made:** Run a Blot Routine runs in the foreground and requires local device authentication, like Blot's other three intents. Reasons:

1. Blot's history and ChatGPT tokens are protected data and are unreadable while the device is locked. A locked run could not load the channel or sign the request.
2. An ordinary request is a stream the phone holds open. iOS does not promise a suspended app the time to finish one, so a background run could silently stop part way. A run the person can see is honest about that.
3. A routine spends the person's ChatGPT plan. It should not be possible to spend it from a locked phone.

The cost is that a time or location automation does not finish unattended: the phone shows Blot and waits for Face ID or the passcode. Unattended work belongs to the hosted path in section 2.

### Sending without a tap

**Inference:** sending a saved routine is a model request, not a write to another service, so it does not need the write review. It still acts for the person, so it is opt in **per routine**. Until **Let Shortcuts send this** is on, a Shortcuts run only fills the composer and reports Needs you. The instructions are the text the person saved in Blot. Shortcuts passes only which routine to run, so a shortcut, a shared automation or trigger content such as a message body cannot inject instructions.

### Unverified on a device

- Whether each trigger type (time, arrive, leave, Focus) reliably brings Blot to the foreground from the lock screen, and what the person sees if they do not unlock.
- How Shortcuts presents the returned line for an automation that runs without asking.
- Siri phrase recognition for "Run a Blot routine".

## 2. Polling from scheduled hosted jobs

- **Verified:** the OpenAI Agents API creates automations that start a new session, or continue one, on a cron expression with a time zone or at a single time. Invocations can be listed per automation ([Scheduled automations](https://developers.openai.com/api/docs/guides/agents-api/sessions/automations)).
- **Verified:** schedules are time based only. There is no "on provider event" automation, and session webhooks go to a public HTTPS endpoint, which Blot does not have.
- **Verified:** vaults hold write-only credentials outside the prompt and attach to a session, with OAuth refresh handled by OpenAI ([Vaults](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults)).

**Inference:** "when X happens" becomes "every N minutes, check whether X happened, and only then do Y". This is the only path that works while the phone is off. It has three costs that must be shown before it is turned on:

- It uses the person's own OpenAI API key and is billed per run whether or not anything changed. It is never reached from ordinary chat and never a fallback for it.
- A private source needs a credential placed in an OpenAI vault. That is a second, explicit consent, separate from the on-device connection, because the token leaves the Keychain.
- The phone learns the result only when Blot next opens or iOS grants a background refresh. Blot cannot be pushed.

The check itself should be a cursor request (section 3) made before any model work, so a quiet interval costs one cheap request and no tokens where the hosted tools allow it. Whatever the job read is untrusted content, and a hosted job may only read. Anything it wants to write comes back to the channel as a proposal for inline review.

**Deferred** until scheduled jobs land on the Agents API route.

## 3. Connector change checks with cursors

A cursor lets a check ask "what changed since last time" instead of reading everything. Each is stored per provider account and per channel binding, never in a prompt.

| Source | Cursor | Verified behavior | Handling Blot needs |
| --- | --- | --- | --- |
| GitHub REST | `ETag` with `If-None-Match`, or `Last-Modified` with `If-Modified-Since` | A `304 Not Modified` does not count against the primary rate limit. The notifications endpoint returns `X-Poll-Interval`, which clients must obey ([best practices](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api), [notifications](https://docs.github.com/en/rest/activity/notifications)) | Store the validator per URL. Treat `304` as "no change", not as empty. Back off on `403`/`429` and `Retry-After`. Follow pagination before saving the new cursor |
| Outlook mail and calendar (Microsoft Graph) | `@odata.deltaLink` | Page with `@odata.nextLink` until a `@odata.deltaLink` arrives, then use it for the next round. Removed items are reported. A `410 Gone` means the token is no longer valid and a full sync is required ([delta query](https://learn.microsoft.com/en-us/graph/delta-query-overview)) | Save the delta link only after the last page. On `410` resync and report a partial check, never "nothing changed". A calendar view delta is bound to its date window |
| Google Calendar | `nextSyncToken` passed as `syncToken` | Incremental sync returns changed and deleted entries. An invalid token returns `410`, and the client must clear its store and sync in full ([sync guide](https://developers.google.com/workspace/calendar/api/guides/sync)) | Same as Graph. The query must match the one that produced the token |
| Apple Calendar on the phone (EventKit) | None. The store posts a change notification while the app runs | **Unverified here:** not re-read this session | Compare a saved window of event identifiers and dates on foreground |

**Inference:**

- On the phone these checks run when Blot is open, on return, or in a `BGAppRefreshTask` that iOS schedules at its own discretion. They are "catch up when you return", never real time. Blot's existing GitHub commit check on return already works this way.
- A cursor is saved only after the whole page set is read and the result is stored, so an interrupted check repeats rather than skips. A repeated delivery must not start the routine twice: key each start on provider, account, item ID and change tag.
- A lost cursor, a rate limit, a revoked grant or a missing page produces **Needs you** with the missed range, never Ready.
- Only IDs, titles and times needed to decide "did it change" are kept. Bodies are fetched when the routine runs and are untrusted.

## 4. What needs a server, and is declined

**Verified** in [triggers-skills-coding.md](triggers-skills-coding.md): Microsoft Graph change notifications, Gmail `watch` and GitHub webhooks all deliver to a public HTTPS endpoint, Event Hub or Pub/Sub topic. Waking an iPhone needs an APNs provider with Blot's signing key. Both are servers Blot would operate and both would hold or route user data. Declined for v1.

## 5. Recommended first set

1. **Now: Run a Blot Routine from Shortcuts.** Time of day, Focus, arrive or leave, CarPlay, charger. No account, key or server. Implemented below.
2. **Next, after scheduled jobs land: a schedule on a routine.** The same saved routine gains "run on a schedule on a hosted computer", gated on the API key, with cost stated and a list of invocations in the channel.
3. **Then: "when my repository changes" on the hosted schedule.** GitHub conditional requests for public repositories first, because they need no vault credential and a quiet check is nearly free.
4. **Then: Outlook and Calendar delta checks** on return and on the hosted schedule, once the Microsoft 365 and calendar connectors are merged and a vault consent screen exists.
5. **Not planned:** webhook relay, push server, mail triggers for accounts outside Apple Mail.

The order follows one rule: every step reuses the saved routine and the run record from step 1, and adds exactly one new capability with its own consent.

## Implemented now

- A channel keeps **routines**: a name and instructions, saved under the channel title → **Routines**. Saving schedules nothing.
- **Run a Blot Routine** appears in Shortcuts with a routine picker that lists routines by channel. It can be the action of any personal automation.
- A run opens Blot, requires unlock, and then:
  - if the routine allows it and Blot can ask, sends the instructions as an ordinary request in that channel through Sign in with ChatGPT. Shortcuts hears "Started … Blot is working.";
  - otherwise leaves the instructions in the composer, moving any text draft to Saved drafts, and reports Needs you with the reason;
  - if the composer holds an attachment or selected answer, changes nothing and reports Needs you.
- Every run leaves a **record** in the channel's Routines screen: what started it, when, and a status read from the saved work. The statuses are Working, Needs you, Paused, Ready and Stopped. Ready requires a finished answer. A failed, stopped or missing request is never Ready.
- The record stores the routine's name, time, outcome and the request it started. It holds no instructions, answers or credentials.
- The intent refuses in the Debug tour and test workspaces, so fixtures are never started from Shortcuts.

Not included: any schedule, any polling, any background or locked execution, passing trigger content into a routine, and imported routines.

## Open questions

- Should a routine be allowed to take one piece of Shortcuts input (for example the text of a message)? It would be untrusted content and would need to be shown as quoted material, not instructions.
- Should a Shortcuts run that waits for unlock expire after a while instead of starting when Blot is next opened?
- Where does the vault consent for hosted polling live, and how is a vault credential revoked when the on-device connection is disconnected?
