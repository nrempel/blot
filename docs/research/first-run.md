# First run: a cited answer in under a minute

Research date: January 1, 2027. This proposes what a new user sees between opening Blot and getting one good answer, and when Blot offers anything more. It refines [First launch](../design.md#first-launch) in the design plan. Nothing here is built, and every time target is an assumption until someone measures it.

## The short version

1. **One screen, then the answer.** No tour, profile questions, connection list or permission request. Blot adds one consent sheet and one confirmation, both around the ChatGPT sign-in.
2. **Let people write first.** ChatGPT, Gemini and Perplexity let people skip sign-in. Blot can't, because every answer uses the person's own plan. Blot can still keep their question ready while they sign in.
3. **Show starters after sign-in, not before.** Three at most. They take the place of the sign-in button and disappear after the first finished answer.
4. **Offer one thing at a time, and only after an answer.** A channel, a routine, a connection and an API key each wait for the moment that needs them.
5. **Two things block the goal today.** Cited web search is limited to a private Simulator check, and the sign-in browser may not reuse a ChatGPT session from Safari. Resolve both before promising "under a minute".

## What other apps do

First-launch details come mainly from App Flow Library, which records a fresh install on one iPhone 14 with iOS 27.2. Each recording is one account on one day, so a rollout or region could differ. Prices in the recordings are from India's store. We did not install these apps.

| App | First launch and sign-in | Permissions | First task | For Blot |
| --- | --- | --- | --- | --- |
| **ChatGPT** | Apple, Google or email, with a small **Skip**. Skip opens "What's on your mind?" with the keyboard up. ([recorded Dec 21, 2026](https://appflows.scienceofapps.com/apps/chatgpt/~screens/)) | After sign-up, a screen explains notifications before the iOS prompt. That is before the first signed-in chat. | A guest's trip question was answered after about eight seconds of work. Signed-in users get tappable starters. | Copy the ready keyboard. Don't copy the early notification request. |
| **Claude** | Sign-in comes first: [Google, Apple or email](https://support.claude.com/en/articles/13189465-log-in-to-your-claude-account) (Dec 16, 2026). One capture then shows [terms, name, a training choice and plans](https://www.superduperui.com/apps/claude/flows/claude-sign-up-1) before chat (undated, seen Jan 1, 2027). | Calendar, location and reminders are [requested when a question needs them](https://support.claude.com/en/articles/11869619-use-claude-with-ios-apps) (Dec 1, 2026). | The person types into an empty chat. | Copy the permission timing. Avoid the setup pages. |
| **Gemini** | Google says [some features work without signing in](https://support.google.com/gemini/answer/14554984?co=GENIE.Platform%3DiOS&hl=en) (seen Jan 1, 2027). The recorded phone already had a Google account, so Gemini greeted it by name, then offered nine interests and a Gmail, Calendar and Drive connection. ([recorded Dec 29, 2026](https://appflows.scienceofapps.com/apps/gemini/~screens/)) | The notification prompt appears on the home screen before any question. | A weekend plan with a live map, then two follow-ups. | Avoid asking about interests, connections and alerts before giving anything back. |
| **Perplexity** | Account page with a small **Skip**. Signing up starts a chat about your job, intended use and apps. ([recorded Dec 27, 2026](https://appflows.scienceofapps.com/apps/perplexity/~screens/)) | Not asked in the recorded setup. Microphone access follows a tap on voice. Notification access follows **Turn on**. | Short source tags follow each claim. The end shows a source count and three follow-ups. | The best model here for a first answer, with a source beside each claim, and for asking only after a tap. |
| **Duet** | Requires a paid Claude plan. Anthropic's setup is [sign in, connect tools, turn on notifications, check what it knows](https://academy.claude.com/tutorials/use-claude-duet) (seen Jan 1, 2027). | One guide shows [notifications allowed before the first chat](https://techpp.com/2026/12/11/how-to-use-claude-duet-guide/) (Dec 11, 2026). | A reviewer who imported a Claude account was [still asked to describe their work](https://www.nocode.mba/articles/claude-duet-review) (Nov 11, 2026). | Connected data makes it useful, but it is a lot to ask first. Blot should earn each connection. |
| **Grok Bot** | Requires an eligible plan. New users can take [a tour, choose a first Bot and wait while a shared computer is set up](https://docs.grok.com/grok-bot/mobile) (Dec 16, 2026). | The docs suggest notifications for results, questions and approvals. | Its help suggests [summarizing one document, citing each section](https://grok.com/help/grok-bot/onboarding) (seen Jan 1, 2027). | Copy the document task. Never make anyone create or name a worker. |
| **Arc Search** | Suggests becoming the default browser, with **Skip**. It then opens [with search ready for typing](https://gigazine.net/gsc_news/en/20240130-arc-search-review/) (Jan 30, 2024). | That default-browser request is the only one in the review. | **Browse for Me** [reads at least six pages and builds one](https://techcrunch.com/2024/01/28/arcs-new-iphone-browser-wants-to-be-your-search-companion/) (Jan 28, 2024). | Open ready to type. These reviews are old, so treat them as history. |
| **Things** | [No account unless you sync](https://tech.yahoo.com/apps/articles/things-3-162912513.html) (May 12, 2025). | None described in these sources. | A [tutorial project offered on first launch](https://culturedcode.com/things/support/articles/2803553/) can be recreated from Settings (seen Jan 1, 2027). | Teach inside the real product, and make help easy to find again. |
| **Bear** | Opens on notes with [no welcome page or sign-up](https://appflows.scienceofapps.com/apps/bear/~screens/) (recorded Dec 27, 2026). | None in the recorded opening. | Four ordinary notes serve as the introduction. | The closest match for Blot's tone. The first screen is the app. |

**App Store screenshots.** We viewed the first three or four US iPhone screenshots for all nine apps on January 1, 2027. [ChatGPT](https://apps.apple.com/us/app/chatgpt/id6448311069), [Gemini](https://apps.apple.com/us/app/google-gemini/id6477489729) and [Perplexity](https://apps.apple.com/us/app/perplexity-ask-anything/id1668000334) show a request and its result within those images. [Duet](https://apps.apple.com/us/app/claude-duet-by-anthropic/id6803276000) and [Grok Bot](https://apps.apple.com/us/app/grok-bot/id6794501026) lead with a morning summary and a drafted action. None of the nine shows a permission prompt. These are marketing images, so they show what each maker promises, not what happens first.

### Guidance behind the recommendations

- Apple says to [delay sign-in for as long as possible](https://developer.apple.com/design/human-interface-guidelines/managing-accounts) and [postpone nonessential setup](https://developer.apple.com/design/human-interface-guidelines/onboarding).
- Apple says to [ask for access when people use the feature that needs it](https://developer.apple.com/design/human-interface-guidelines/privacy). A custom screen shown before a system alert should have one button and no way out, unless it is needed for legal consent.
- In a test with 70 people, those who skipped app tutorials succeeded [about as often as those who read them (94% and 91%)](https://www.nngroup.com/articles/mobile-tutorials/) and rated the tasks easier (Nielsen Norman Group, Mar 8, 2020).
- Blot's [simplicity audit](simplicity-audit.md) counted seven controls on first launch. The design plan allows five.

## Recommended flow

| Step | The person | Blot | Blot taps |
| --- | --- | --- | --- |
| 1. Open | Sees "What's on your *mind?*", **Continue with ChatGPT** and the composer | Opens General. Asks for nothing. | 0 |
| 2. Write, or don't | Types a question, pastes text or attaches a file | Saves the draft on the iPhone. Shows "Your draft stays here." | 0 |
| 3. Continue | Taps **Continue with ChatGPT**, or the arrow while signed out | Opens the consent sheet. The arrow never sends from here. | 1 |
| 4. Agree | Reads a short sheet and taps **Continue with ChatGPT** | Opens OpenAI's page in the sign-in browser | 1 |
| 5. Sign in | Signs in and approves plan use. OpenAI also lets them name the app. | Waits for the callback, checks identity and plan permission, loads models | OpenAI's |
| 6. Confirm | Taps **Got it** | Shows OpenAI's required first-time message once per account | 1 |
| 7. Ask | Taps the arrow on the waiting draft, or picks a starter and then taps the arrow | Sends only now | 1 or 2 |
| 8. Read | Sees text arrive, with sources beside the claims | Shows an ordinary answer with no card and no setup offer | 0 |
| 9. Continue | Replies, or taps one suggested next question | Hides starters for good. Later offers follow [the order below](#after-the-first-answer). | 0 |

With a draft waiting, this takes four taps in Blot plus OpenAI's own steps. Step 7 costs a tap, but it keeps a promise Blot already makes: signing in never sends a draft.

### A time budget to test

| Part | Target |
| --- | --- |
| Open to keyboard ready | 2 seconds |
| Write a short question | 12 seconds |
| Read and accept the sheet | 6 seconds |
| OpenAI sign-in, already signed in | 15 seconds |
| **Got it** and the arrow | 4 seconds |
| Arrow to first words | 6 seconds |
| First words to a finished, cited answer | 15 seconds |
| **Total** | **60 seconds** |

Someone who needs a password, a code or a new ChatGPT account will take longer. Report their time separately, and never describe the whole flow as "under a minute" for everyone.

## Three wireframes

Each is 40 characters wide, for an iPhone 17-sized screen in portrait. Sizes and spacing come from the [ink tokens](../design.md#ink-type-scale), not from these drawings.

### 1. First open, with a draft

```text
┌──────────────────────────────────────┐
│ 9:41                                 │
│ ☰              General               │
│                                      │
│                                      │
│                                      │
│   ( ink companion, leaning in )      │
│                                      │
│   What's on your                     │
│   mind?                              │
│                                      │
│  ┌────────────────────────────────┐  │
│  │     Continue with ChatGPT      │  │
│  └────────────────────────────────┘  │
│   Your draft stays here.             │
│                                      │
│                                      │
│  ┌────────────────────────────────┐  │
│  │ What's the best time of year   │  │
│  │ to visit Kyoto?                │  │
│  │ +                            ↑ │  │
│  └────────────────────────────────┘  │
│  q  w  e  r  t  y  u  i  o  p        │
│   a  s  d  f  g  h  j  k  l          │
│  ⇧  z  x  c  v  b  n  m  ⌫           │
│  123        space         return     │
└──────────────────────────────────────┘
```

The caption appears only when there is a draft. Without one, the keyboard stays down and the composer reads "Ask anything".

### 2. Signed in, with no draft

```text
┌──────────────────────────────────────┐
│ 9:41                                 │
│ ☰              General               │
│                                      │
│                                      │
│                                      │
│   ( ink companion )                  │
│                                      │
│   What's on your                     │
│   mind?                              │
│                                      │
│   Read a document                    │
│   You choose one PDF or text file    │
│   ────────────────────────────────   │
│   Make sense of this                 │
│   Paste something confusing          │
│   ────────────────────────────────   │
│   Look at my week                    │
│   Asks for your calendar first       │
│                                      │
│                                      │
│                                      │
│   Using ChatGPT plan · Manage usage  │
│  ┌────────────────────────────────┐  │
│  │ Ask anything                   │  │
│  │ +                            ↑ │  │
│  └────────────────────────────────┘  │
│                                      │
└──────────────────────────────────────┘
```

This is the order until web search is verified. **Look at my week** appears only once Calendar reading works. When web search is verified, **Find something out** takes first place and **Make sense of this** drops out.

A starter fills the composer. It never sends. Starters hide at the first typed letter, and do not return after the first finished answer.

### 3. The first answer

```text
┌──────────────────────────────────────┐
│ 9:41                                 │
│ ☰              General               │
│                                      │
│         What's the best time of year │
│                     to visit Kyoto?  │
│                                      │
│  Late March to May and October to    │
│  November are the usual picks for    │
│  mild weather.  tourism site ↗       │
│                                      │
│  Cherry blossom and autumn weeks     │
│  are the busiest.  city guide ↗      │
│                                      │
│  I didn't check hotel prices.        │
│                                      │
│  2 sources · searched just now   ⋯   │
│                                      │
│  ┌────────────────────────────────┐  │
│  │ Compare April and November     │  │
│  └────────────────────────────────┘  │
│                                      │
│                                      │
│  ┌────────────────────────────────┐  │
│  │ Reply                          │  │
│  │ +                            ↑ │  │
│  └────────────────────────────────┘  │
└──────────────────────────────────────┘
```

The text and sources are fictional. Real source links must name the site and open the page. OpenAI requires web citations to be [prominent and clickable](https://developers.openai.com/api/docs/guides/tools-web-search).

## Sign in with ChatGPT

### What OpenAI requires, and where Blot stands

Checked on January 1, 2027 against the [sign-in guide](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [UX guidelines](https://developers.openai.com/siwc/ui-ux-guidelines) and [error guide](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery). "Today" is main at [0c7df51](https://github.com/nrempel/blot/tree/0c7df51). "Keep" means the current behavior should survive the redesign.

| OpenAI's rule | Today | Proposal |
| --- | --- | --- |
| The button that starts sign-in reads **Continue with ChatGPT** and follows OpenAI's branding | The first button does. It opens an alert whose **Continue** starts the browser. | Use **Continue with ChatGPT** on the sheet too, because that button starts sign-in. |
| Show a welcome message only after the first sign-in with plan use. Say that eligible requests use the plan and that usage is managed in ChatGPT settings. | Done, once per account, with **Got it** | Keep. Shorten the text. It points to **Manage usage** in the conversation menu, which the redesign removes. |
| While requests use the plan, show **Using ChatGPT plan** near the composer or model selector, with **Manage usage** | In the **…** menu, beside the model | Move it to Settings beside the model. Also show it above an empty composer, so a new user sees it once without hunting. |
| A valid sign-in does not prove plan permission. Check the granted scopes. | Done. Blot shows **Enable ChatGPT plan**. | Keep. Identity alone never enables sending. |
| At a limit, **Manage usage** is the main action. Don't guess a reset time. | Done | Keep. |
| Don't force consent on ordinary sign-ins | Done | Keep. |

OpenAI does not ask for a sheet before sign-in. Blot needs one for its own promise of explicit plan consent. Apple also requires apps to [say when personal data goes to third-party AI and get permission first](https://developer.apple.com/news/?id=ey6d8onl) (Nov 13, 2025), which matters if Blot ships on the App Store. This is a reading of public rules, not legal advice.

The preview limits also shape the first task. Web search depends on the model, account and workspace. Background requests, hosted connectors, file search and the Files upload API are unavailable. Blot must extract text on the iPhone and must not suggest that a first answer continues after the app closes.

### The consent step

One sheet, shown before the browser opens:

> **Use your ChatGPT plan?**
>
> Blot sends OpenAI your message, recent messages in this channel, and anything you attach or save for replies. OpenAI may search the web, and search words can go to other providers. Usage counts toward your ChatGPT plan.
>
> Signing in won't send your draft.
>
> **Continue with ChatGPT**
>
> Not now

- Include the web sentence only in a build where web search works.
- A **What's shared** link may open the full list. It must include the channel's role and writing preferences, which the sheet calls "save for replies".
- **Not now** and closing the browser both return to the same draft, with the cursor where it was.
- Don't add plan prices, a comparison or a pre-ticked choice.

After the first successful sign-in with plan use:

> **You're using your ChatGPT plan**
>
> Eligible requests in Blot use your ChatGPT plan. Manage usage in ChatGPT settings.
>
> **Got it**

### When sign-in doesn't finish

| What happened | Copy | Action |
| --- | --- | --- |
| Browser closed | Sign-in didn't finish. Your draft is saved. | **Continue with ChatGPT** |
| Signed in, plan declined | You're signed in, but plan use is off. Your draft is saved. | **Enable ChatGPT plan** |
| Plan or workspace not eligible | This ChatGPT account can't be used with Blot. Your draft is saved. | **Use another account** |
| Service unavailable | OpenAI isn't available right now. Your draft is saved. | **Try again** |
| Usage limit | You've reached a usage limit. Your draft is saved. | **Manage usage** |

Each appears as the composer's one line, not an alert. An API key is never offered as a way around these for chat.

### Test whether Safari's session carries over

Blot opens sign-in in [`SFSafariViewController`](../../Blot/Browser.swift). Since iOS 11 that view [no longer shares cookies with Safari](https://developer.okta.com/blog/2022/01/13/mobile-sso/) (Okta, Jan 13, 2022). A person already signed in to ChatGPT in Safari may therefore need to sign in again, which could use up the whole minute.

OpenAI's [native app guide](https://developers.openai.com/siwc/native-mobile) uses `ASWebAuthenticationSession`, which [can share Safari's session cookie](https://auth0.github.io/Auth0.swift/documentation/auth0/useragents/) after an extra iOS prompt. That guide expects an HTTPS callback, while Blot's open-source flow requires `127.0.0.1`. Whether an authentication session can work with Blot's local listener is unproven. Time both on a real iPhone before changing anything.

## Starter tasks

Show only starters that work on this build, account and model. If one is unavailable, show fewer. Never show it greyed out.

| Starter | Text placed in the composer | Needs | Ready today? |
| --- | --- | --- | --- |
| **Read a document** | After the person picks a file: "Give me the five main points and every date. Say which page each came from." | Plan. No iOS permission, because the person picks the file. | Mostly. PDF text keeps page numbers. Say "section" for plain text. |
| **Find something out** | "What's the best time of year to visit **Kyoto**? Show your sources." The place is selected, ready to replace. | Plan, web search | No. Search is [limited to a private Simulator check](../device-checks.md). |
| **Look at my week** | "What's on my calendar this week? Point out clashes and busy days." | Plan, full Calendar access | Not as one step. Main copies chosen events into a brief. [PR #48](https://github.com/nrempel/blot/pull/48) proposes reading them when asked. |
| **Make sense of this** (fallback) | "Explain this in plain words and tell me what I need to do:" followed by the person's pasted text | Plan | Yes |

- Lead with **Read a document** until web search is verified: its page references are the only citations a new user can check today. After that, lead with **Find something out**, which gives the clearest proof that an answer can be checked.
- For a PDF, the person also chooses pages, and Blot caps attached text at 32 KB. Offer the first pages that fit, and say what was left out before sending.
- Choose examples with a stable answer that is easy to check. Avoid health, money, politics and breaking news.
- Put nothing in these prompts that implies Blot already knows the person.

## Permissions

| Permission | Ask when | Before the iOS alert | If denied |
| --- | --- | --- | --- |
| Files, photos | Never. The system picker shares only what is chosen. | Nothing | Not applicable |
| Calendar | The person taps **Look at my week**, or agrees when a question needs it | Nothing extra. The starter already says "Asks for your calendar first". | "Calendar is off. Paste your plans, or turn it on in Settings." |
| Reminders | A question needs the person's reminders | Same pattern | "Reminders is off. Paste the list, or turn it on in Settings." |
| Notifications | The person sets a reminder, or picks an alert choice for a channel | Nothing. Their choice is the explanation. | "You'll still see it in Blot." |
| Microphone, speech | The person taps the microphone, if dictation ships | Nothing | "Microphone is off. You can keep typing." |
| Camera, location, contacts, tracking | Never during first run. No starter needs them. | | |

**Calendar needs two separate yeses.** iOS grants access to read the calendar. Sending events to OpenAI is a different decision. Ask iOS first, then let the person pick calendars beside this line:

> Blot sends event titles, times and places from these calendars to OpenAI when you ask about your schedule.
>
> **Use these calendars** · **Not now**

Putting a card with **Not now** before the iOS alert risks breaking Apple's one-button guidance. iOS has [no read-only Calendar access](https://developer.apple.com/documentation/eventkit/accessing-the-event-store), so the system text should say what Blot won't do:

> Blot reads event titles, times and places from calendars you choose, and sends what your question needs to OpenAI. It never changes your calendar.

That text is accurate only once Blot reads events on request. Keep the current wording until then.

Apple's example of good notification timing is [after a person schedules their first task](https://developer.apple.com/documentation/usernotifications/asking-permission-to-use-notifications), not at first launch.

## After the first answer

The first answer carries one suggested next question and nothing else. After that, show at most one offer under an answer. If several apply, use the first in this list.

| Order | Offer | Trigger | Copy |
| --- | --- | --- | --- |
| 1 | **Connection** | The question can't be answered without it | "I need read access to your GitHub project to check that." **Connect GitHub** · **Later** |
| 2 | **Routine** | The person asks for something repeated, or says "keep an eye on" | "Do this every Friday at 9?" **Start** · **Change time** · **Try once** |
| 3 | **Channel** | The third finished exchange that directly continues one answer, or the person describes an ongoing job | "Keep this going in its own channel?" **Make a channel** · **Not now** |
| 4 | **Next question** | Nothing above applies | One specific question |

An optional **API key** is never a suggestion. It appears only when someone asks for work that must continue with Blot closed, and only once that feature works:

> This needs a computer that keeps running when Blot is closed. That uses an OpenAI API key, billed separately from your ChatGPT plan.
>
> **Add API key** · **Do what you can here**

**Make a channel** opens the normal new-channel screen with the exchange selected and a draft role from the person's own words: "What should this channel look after?" Say once: "This doesn't connect anything or start a schedule."

- Detect these triggers on the iPhone. Don't spend a plan request deciding what to offer.
- A dismissed offer does not return for that conversation. After two dismissed channel offers, stop offering and leave **Make a channel** in the message menu.
- A routine must say what it really does. Today that is "Reminds you. Needs a tap to run."
- Don't use badges, progress rings, "complete your setup" or a count of features left to try.

## Judging it

Blot [collects no analytics](../privacy-policy.md), and this should not change that. Measure with observed sessions, consenting testers' screen recordings, and timings printed by a Debug build. Use fictional or public questions, and never record the sign-in page.

| Measure | How | First target |
| --- | --- | --- |
| Time to first cited answer, already signed in to ChatGPT | First frame to a finished answer with at least one working source | Median under 60 seconds |
| The same, excluding OpenAI's pages | Subtract browser open to callback | Median under 45 seconds |
| Reached a finished answer without help | 8 people who have never used Blot, each with an eligible plan | 7 of 8 |
| Sign-ins that return to an intact draft | Success, cancel, decline and failure, repeated in tests | Every time |
| The first answer's claims match its sources | A reviewer opens each link | Every cited claim |
| Understands consent | Ask: "Who gets your message? What does it use up? Has anything been sent?" | 7 of 8 get all three |
| Permission prompts before the first answer | Count, unless they chose the Calendar starter | 0 |
| Controls on first launch | The design plan's count | 5 or fewer |
| Finds channels later | After a week, ask them to keep a topic separate | 6 of 8, without help |
| Offers feel welcome | Dismissed offers in a one-week diary | Fewer than half dismissed |

With eight people these results show problems, not percentages. The numbers are starting points for a decision, and none comes from a benchmark.

Two comparisons are worth running: starters before or after sign-in, and a starter that fills the composer or sends at once. Keep the simpler version unless the other clearly helps more people finish.

## Folding this into the redesign

D3, D6 and D8 carry most of this. Owners follow [the file table](../design.md#who-owns-which-file-after-d1).

| Stream | Add | Done when |
| --- | --- | --- |
| **D3** One list | First launch as in wireframe 1. Starters replace the sign-in button once models load. Remove **Give Blot a role**. | Five controls at most on first launch. A relaunch after the first finished answer shows no starters. |
| **D6** Composer | Starters and the signed-out arrow use the normal draft. The plan label is the lowest-priority line, shown only in an empty conversation. Sign-in problems use the same line. | Cancel, decline, failure and relaunch all keep the draft, files and cursor. No starter sends. |
| **D8** Settings and consent | The sheet and welcome copy above, and the plan label beside the model in Settings. | No text mentions the removed **…** menu. The button that opens the browser reads **Continue with ChatGPT**. |
| **D4** Channel page | **Make a channel** opens New channel with the exchange selected and the role drafted. | Nothing moves until the person confirms. |
| **D5** Evidence card | Sources beside claims, and one offer in the order above. | The first answer never shows a setup offer. |
| **D7** The chief | Notification timing and honest routine wording. | No alert request before an alert choice. |
| **D9** Cut and polish | Update the guide and run the eight-person test. | Results are recorded, including misses. |

The sign-in alerts live in files frozen until D9. D1 should move them to `Consent.swift` so D8 can change them.

### Changes made to the design plan

Approved on January 1, 2027 and applied to [design.md](../design.md):

1. First launch stays "nothing else", but a signed-in, empty General shows up to three starters. **Read a document** leads until web search is verified.
2. The sheet's button is **Continue with ChatGPT**, not **Continue**.
3. The plan sheet also covers web search once it is available, so a first web question doesn't open a second sheet.
4. The composer line gains a lowest-priority plan label, also shown in Settings.

Two other documents need a check when the API key ships. The [sign-in runbook](../verify-sign-in.md) says Blot never asks for one, and README.md says there isn't one. [PR #49](https://github.com/nrempel/blot/pull/49) proposes the wider wording change.

### Order of work

1. Time sign-in on a real iPhone, with and without a ChatGPT session in Safari.
2. Verify web search on an eligible account, including citations, failure and latency.
3. Ship D8's copy, D6's draft handling and D3's first screen with whichever starters work.
4. Add Calendar after its permission prompt passes on a device. It [did not appear in two attempts](../progress.md#prepare-for-testflight-and-app-store-review) on an iOS 27.0 Simulator.
5. Run the eight-person test before adding anything else to first run.

## What remains unverified

- No competing app was installed. Claude's setup pages come from undated captures, and Duet's from one guide and one review.
- Things and Arc Search evidence is older than their current versions.
- Blot's sign-in time, web search speed and citation quality on a real iPhone are unknown.
- Whether OpenAI's page shows every new user the naming step described in its guide.
- Whether people notice **Using ChatGPT plan** above the composer, or find it in the way.
- All copy is untested. Check it at the largest text size and with VoiceOver.
