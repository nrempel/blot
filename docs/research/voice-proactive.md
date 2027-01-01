# Voice-First and Proactive Assistants: User Research for Blot

*Research date: January 2027. Scope: ChatGPT Advanced Voice Mode (AVM), Gemini Live, Grok Voice, Siri / Apple Intelligence, Alexa+, Pi (Inflection), Sesame (Maya / Miles), and proactive assistants (ChatGPT Pulse, Gemini Scheduled Actions & Background Tasks, Google Now, and iOS Notification Summaries).*

## Purpose and Scope

Blot's product contract ([PRODUCT.md](../../PRODUCT.md)) is **"Give it a task. Keep talking."** — a local-first, open-source iPhone assistant that keeps work and approvals inline in persistent channels with a simple, monochrome ink interface and no bottom tabs. Voice and proactive updates are explicitly gated for Milestone 4 (*Continuity*), once ordinary chat, connected read-only investigations, and remote delegation are reliable ([AGENTS.md](../../AGENTS.md)).

This report synthesizes user feedback across press reviews, Hacker News, Reddit snapshots, developer forums, and HCI studies on what people actually **like** and **dislike** about voice-first and proactive assistants, what separates welcome proactivity from spam, and how Blot can ship voice and notifications without sacrificing simplicity or trust.

---

## Top Things Users Like

### 1. Low-latency turn-taking and instant barge-in (when it works)

Being able to interrupt an assistant mid-sentence without waiting for a long monologue is repeatedly cited as the biggest leap over legacy assistants like Siri and Alexa.

- **WIRED** ([ChatGPT Advanced Voice Mode First Impressions](https://www.wired.com/story/chatgpt-advanced-voice-mode-first-impressions/)): *"Within the very first hour of speaking with it, I learned that I love interrupting ChatGPT."* and *"low-latency conversations click in a way that Apple’s Siri or Amazon’s Alexa never have for me"*.
- **Ars Technica** ([ChatGPT Advanced Voice Mode impresses testers](https://arstechnica.com/information-technology/2024/07/when-counting-quickly-openais-new-voice-mode-stops-to-catch-its-breath/)): Notes that AVM *"allows them to have real-time conversations with ChatGPT, including the ability to interrupt the AI mid-sentence almost instantly."*
- **Useful AI** ([Gemini Live 1 Reviews](https://usefulai.com/models/gemini-live-1/reviews)): Developer review by Alec Bell (ThunderPhone) notes: *"When a caller actually cut in, though, Live 1 stopped almost at once, while Duplex took over a second and sometimes kept going."*

### 2. Hands-free and eyes-free delegation while walking, driving, or doing physical tasks

Users value voice most when their hands or eyes are genuinely occupied—commuting, walking, cooking, or fixing something—especially when the assistant can keep working after the screen turns off.

- **Android Police** ([Gemini Live background tasks](https://www.androidpolice.com/gemini-live-background-tasks/)): *"With the screen locked, the phone stayed silent until the work was done. Then a standard notification popped up on the lock screen."* and *"Give it the tedious research and scheduling lookups, and you can keep walking while the work gets done in the cloud."*
- **Hacker News** ([Grok voice discussion](https://news.ycombinator.com/item?id=49274602)): User `nomilk` called Grok voice *"incredibly useful for brainstorming on walks and helping conceptualise and get the verbiage for expressing ideas"*; `modeless` added: *"Just yesterday in the car I got it to locate and read and explain a recent academic paper"*.
- **Reddit (`r/alexa` snapshot)** ([Alexa+ upgrade thread](https://reddit.sentinel-team.org/posts/1szchvk/snapshots/2026-05-01T08%3A05%3A42.858462Z)): On natural-language smart-home commands without memorized keywords: *"All She has to do now is say 'heat up the living room' or 'Alexa, im cold' and Alexa can work out what to do."*

### 3. Natural prosody, latency masking, and forgiving mid-sentence self-correction

Voice feels dramatically better when the assistant handles human imperfection—pauses, self-corrections, and brief filler cues while thinking—instead of demanding crisp command syntax.

- **Hacker News** ([Sesame voice chat](https://news.ycombinator.com/item?id=43900093)): *"It has delays, but fills them very naturally with normal human speech nuances like 'hmmm', 'uhhh', 'hold on while I look that up' etc."*
- **Six Colors** ([Apple Intelligence .1 Review](https://sixcolors.com/post/2024/10/apple-intelligence-1-review-a-small-start-of-something-big/)): *"If you stumble over your words, or you realize you’ve made a mistake and hasten to correct it, Siri will now be far more forgiving."* Also praises persistence: *"one actual advantage of the new design is that you can continue to use your device while the Siri interface is active"*.
- **WIRED** ([I Lived With Alexa+ for a Week](https://www.wired.com/story/alexa-plus-hands-on/)): *"the new, more natural-sounding voice is a relief after years of Alexa's robotic tones."*

### 4. Warm, curious pacing for reflection and brainstorming (when chosen)

Pi (Inflection) and Sesame earned devoted followings not for raw tool-calling power, but for conversational restraint—asking curious questions rather than lecturing.

- **AI Companion Guides** ([30-Day Test of Pi](https://aicompanionguides.com/blog/30-days-with-pi-starting-empathy-experiment/)): *"Pi's voice made me take my earbuds out and check if someone was actually calling me. It has pauses. Real breathing."* and *"Pi did something different. It asked questions first. Not interrogation-style questions, but curious ones"*.
- **TechRadar** ([Pi review](https://www.techradar.com/computing/artificial-intelligence/pi-is-a-friendlier-cosier-alternative-to-chatgpt-whether-thats-a-good-thing-depends-on-you)): *"Sometimes it doesn’t feel like using a chatbot at all. It feels like texting a friend."*

### 5. High-signal, time-bound proactive cards and intent-based routines

Users genuinely love proactive updates when they save a recurring chore, surface logistics right before they are needed, or nudge forward an active project—without pushing noisy alerts.

- **Ars Technica** ([Google Now's predictive cards](https://arstechnica.com/gadgets/2018/07/google-resurrects-google-nows-predictive-cards-sticks-them-in-the-assistant/)): *"Google Now would even do really smart things like tell you when to leave for an appointment based on the live traffic conditions between you and the appointment location."*
- **Matthew Becher (Substack)** ([Mini Review: ChatGPT Pulse](https://matthewbecher.substack.com/p/mini-review-chatgpt-pulse)): *"the bite-sized daily prompting helped me inch forward on these projects without any of them feeling too overwhelming or preoccupying."*
- **Hacker News** ([ChatGPT Pulse thread](https://news.ycombinator.com/item?id=45375477)): User `taf2`: *"It has actually for many days for me been a better hacker news, in that I was able to get insights into technical topics i've been focused on"*.
- **Android Police** ([Gemini Scheduled Actions](https://www.androidpolice.com/gemini-scheduled-actions-is-best-automation-tool-on-android/)): *"Gemini Scheduled Actions delivers an intent-first architecture in which the Large Language Model acts as a layer between your request and the system’s execution."*

---

## Top Things Users Dislike (and When Voice Fails)

### 1. Hair-trigger interruptions, broken turn-taking, and echo self-interruption

The single most frequent practical complaint about live voice modes is that they cut the user off during natural thinking pauses, derail on backchannels ("yeah", "got it"), or interrupt themselves via speaker bleed.

- **OpenAI Developer Community** ([Feature Request: Advanced Voice Mode Keeps interrupting me](https://community.openai.com/t/feature-request-advanced-voice-mode-keeps-interrupting-me/962909)): *"even if I pause talking for one second, Using the new advance mode, it tends to interrupt me."* and *"The thing I liked about the previous version before advance mode, which really helped, was being able to press down the voice activation button without being interrupted."*
- **Useful AI** ([Gemini Live 1 Reviews](https://usefulai.com/models/gemini-live-1/reviews)): YouTube creator The Solo Engineer: *"After yeah, it dropped the rest of its sentence and jumped ahead. After got it, the same thing."* Alec Bell: *"Duplex does one thing well: it never talked into a caller's mid-sentence pause, which Live 1 did half the time."*
- **Hacker News** ([Updates to Advanced Voice Mode](https://news.ycombinator.com/item?id=44212413)): User `transcriptase` reported *"Advanced voice mode stuttering because it hears its own voice and thinks it’s me interrupting"*; `rpozarickij` added: *"I wish they added an option to disable voice interruptions so that it could be interrupted only by touch."*
- **Hacker News** ([Sesame CSM thread](https://news.ycombinator.com/item?id=43227881)): Sesame co-founder Brendan Iribe (`brendaniribe`) candidly admitted: *"It’s still too eager and often inappropriate in its tone, prosody and pacing. The timing of when it responds is wrong more often than right."*

### 2. The "intelligence drop" and regressions in voice models

Users repeatedly report that voice modes feel noticeably dumber than the flagship text models—ignoring custom instructions, dropping multi-part questions, or hallucinating spoken numbers that contradict the written transcript.

- **Hacker News** ([Low-latency voice AI thread](https://news.ycombinator.com/item?id=48015213)): *"their voice mode is completely unusable for a different reason: the model feels incredibly dumb to interact with"*.
- **Hacker News** ([Grok voice regression](https://news.ycombinator.com/item?id=49274602)): *"it seems so have lost about 40 IQ points recently, and if the question is multi-part, it often answers just one part"*.
- **Useful AI** ([Gemini Live 1 Reviews](https://usefulai.com/models/gemini-live-1/reviews)): *"Still, Live 1's audio did not always match its text. On a member ID, its transcript was exact while its spoken audio added an extra zero."*

### 3. Latency regressions and overly chatty / upsell-heavy responses

Adding an LLM to a previously fast command assistant breaks muscle memory when simple requests suddenly take 4–5 seconds or come wrapped in unsolicited follow-ups.

- **Reddit (`r/alexa` snapshot)** ([r/alexa Apr 2026](https://reddit.sentinel-team.org/subreddits/alexa/snapshots/2026-04-15T01%3A16%3A39.526825Z)): User `Imaginary_Belt4976`: *"the latency. its killing me. she was nearly always able to answer near instantly in the past. now , particularly if i havent used it in a while, im waiting 4-5 seconds for a reply."* User `tomplace`: *"after 3 weeks with the slow response, inconsistent response and broken up speak of Alexa plus we exited and went back to Alexa."*
- **Reddit (`r/alexa` snapshot)** ([Sonos Alexa less chatty?](https://reddit.sentinel-team.org/subreddits/alexa/snapshots/2026-04-15T01%3A16%3A39.526825Z)): User `TheVoicesOfBrian`: *"I'm so sick of getting a minute of BS after I ask for the freaking weather."*
- **TechRadar** ([Pi review](https://www.techradar.com/computing/artificial-intelligence/pi-is-a-friendlier-cosier-alternative-to-chatgpt-whether-thats-a-good-thing-depends-on-you)): Even well-crafted warmth splits the audience: *"For some users, that warmth is refreshing. For others, it might be off-putting."*

### 4. Uncanny valley, fake intimacy, and unannounced cross-session memory

Hyper-realistic vocal affect crosses from impressive to unsettling when the assistant acts overly familiar or recalls prior sessions without disclosing how memory is scoped.

- **The Verge** ([OpenAI’s new voice mode threw me into the uncanny valley](https://www.theverge.com/2024/8/15/24220378/openai-advanced-voice-mode-uncanny-valley)): *"After messing around with it, I felt equal parts amazed and uncomfortable."*
- **Ars Technica** ([Sesame voice demo](https://arstechnica.com/ai/2025/03/users-report-emotional-bonds-with-startlingly-realistic-ai-voice-demo/)): Quoting a tester: *"I tried the demo, and it was genuinely startling how human it felt"* and *"I’m almost a bit worried I will start feeling emotionally attached to a voice assistant with this level of human-like sound."*
- **Hacker News** ([Sesame CSM thread](https://news.ycombinator.com/item?id=43227881)): User `monroewalker`: *"What isn't mentioned though is that they include past conversations in the context for the model on future interactions. It was pretty surprising to be greeted with something like 'welcome back'"*.

### 5. Hallucinated notification summaries and loss of context

Compressing alerts with a small LLM without full thread context can invert meaning—turning a convenience feature into a misinformation hazard that erodes trust in the entire product.

- **BBC News** ([Apple urged to withdraw 'out of control' AI news alerts](https://www.bbc.com/news/articles/cge93de21n0o)): BBC statement after Apple Intelligence falsely summarized a BBC alert as saying Luigi Mangione had shot himself: *"These AI summarisations by Apple do not reflect – and in some cases completely contradict – the original BBC content"*. Reporters Without Borders (Vincent Berthier) on Apple's plan to add an AI label: *"It just transfers the responsibility to users, who - in an already confusing information landscape - will be expected to check if information is true or not"*.
- **Ars Technica** ([Apple Intelligence notification summaries are honestly pretty bad](https://arstechnica.com/apple/2024/11/apple-intelligence-notification-summaries-are-honestly-pretty-bad/)): *"as it’s currently implemented, I believe the feature is fundamentally flawed."* and *"Apple Intelligence only works on missed notifications, so it will try to summarize all of the subsequent texts without the context from the first one."*
- **The Verge** ([Apple AI notification summaries](https://www.theverge.com/2024/11/12/24289939/apple-intelligence-ai-notification-summaries-awkward-funny-bad)): Notes summaries worked for structured home events (*"Garage changed status multiple times; recently closed"*) but missed the point on messy human messages, adding: *"Notifications are an awful, constant intrusion that my attention-deficient brain loathes anyway"*.

### 6. Privacy fears: forced cloud audio, unintended recordings, and broad inbox access

Voice and proactive assistants trigger acute privacy backlash whenever local controls are removed, accidental wake-ups are reviewed by humans, or proactive feeds demand always-on access to email and calendars.

- **Ars Technica** ([Amazon ends Echo local processing](https://arstechnica.com/gadgets/2025/03/everything-you-say-to-your-echo-will-be-sent-to-amazon-starting-on-march-28/)) & **The Verge** ([Amazon discontinues 'Do Not Send Voice Recordings'](https://www.theverge.com/news/630049/amazon-echo-discontinues-do-not-send-voice-recording-setting)): *"Starting on March 28, recordings of every command spoken to the Alexa living in Echo speakers and smart displays will automatically be sent to Amazon and processed in the cloud."*
- **The Record** ([Apple $95M Siri privacy settlement](https://therecord.media/apple-to-pay-95-million-siri-lawsuit)) & **9to5Mac** ([Siri privacy statement](https://9to5mac.com/2025/01/06/siri-privacy-listening-targeted-advertising/)): *"Apple has agreed to pay $95 million to settle a proposed class-action lawsuit asserting that it violated users’ privacy by allowing its voice-activated Siri feature to record device owners' conversations"* including where *"Apple contractors 'regularly' listened to the recordings, including 'where there has been no utterance of a wake phrase [\"Hey Siri\"] or other device interaction'"*.
- **Hacker News** ([ChatGPT Pulse thread](https://news.ycombinator.com/item?id=45375477)): User `jwr`: *"I don't understand how anyone would entrust OpenAI with private data about their entire life."* and *"This sort of thing might arguably be useful, but only with local data processing."* Another commenter drew a clear line: *"But I won't give it constant access to email, messages, calendar, notes, or anything else."*

### 7. Proactive fatigue: repetition, engagement-bait feeds, and push-notification hate

When proactive features optimize for daily app opens rather than user-defined utility, they quickly become spam—repeating stale topics or degrading into ad-filled feeds (the Google Now → Discover cautionary tale).

- **Matthew Becher (Substack)** ([Mini Review: ChatGPT Pulse](https://matthewbecher.substack.com/p/mini-review-chatgpt-pulse)): *"Eventually, it started repeating itself and returning to the same conversations, so I had to actively prompt it to share different things"*.
- **Novtech** ([Connecting ChatGPT Pulse to my Gmail](https://www.thenovtech.com/p/connecting-chatgpt-pulse-to-my-gmail)): *"What I wouldn’t like is push notifications. I hate those."* and on engagement mechanics: *"this is yet another thing to get your foot in ChatGPT, a foot in a service, a foot in a social network, a grip, an addiction"*.
- **MickMel** ([Swipe right on Android](https://www.mickmel.com/swipe-right-on-android-to-see-why-google-is-heading-the-wrong-way/)) & **Ars Technica** ([Google Now](https://arstechnica.com/gadgets/2018/07/google-resurrects-google-nows-predictive-cards-sticks-them-in-the-assistant/)): *"Google has the 'Discover' area full of ads and click-bait, which pays the bills much better than my flight info and package delivery."*

### 8. Structural failure modes: when voice is the wrong modality

Even with perfect speech models, empirical UX research shows voice fails systematically in four everyday contexts:

1. **Noisy and public spaces (accuracy + social privacy):** In an ACM study of mobile voice assistants ([Blind Leading the Sighted, ACM TOCHI](https://dl.acm.org/doi/fullHtml/10.1145/3368426)), *"Ten participants indicated that mobile VAPAs were prone to misunderstanding or misinterpreting spoken commands, especially in high-noise, public environments."* and *"Seven participants indicated a preference not to interact with mobile-based VAPAs in certain public settings, because of concerns about inadvertently disclosing private information, drawing undue attention, or discomfort that strangers may overhear their phone activities."*
2. **Driving with screen-dependent feedback and short timeouts:** In an ACM CHIIR controlled driving study ([Hands-free but not Eyes-free, CHIIR 2020](https://doi.org/10.1145/3343413.3377962)), *"Participants were distracted by Siri due to its over-reliance on visual feedback as well as frequent time-outs by Siri when waiting for a response from a driver occupied with the road environment."* — concluding *"While interacting with Siri may be hands-free, it does not provide an eyes-free"* experience.
3. **Dense lists, visual scanning, exact identifiers, and multi-item entry:** Nielsen Norman Group ([Voice Interfaces: Assessing the Potential](https://www.nngroup.com/articles/voice-interfaces-assessing-the-potential/); [Voice Interaction UX](https://www.nngroup.com/articles/voice-interaction-ux/)) notes: *"It's much easier to pick out the desired item from a list when the list is displayed on a monitor than when it's read aloud"* and *"Supporting recognition over recall is also severely constrained in a voice-only interface"*. As seen in Gemini Live 1's spoken member-ID bug ([Useful AI](https://usefulai.com/models/gemini-live-1/reviews)), exact digits, URLs, diffs, and code must be shown visually, never trusted to audio alone.
4. **Long-form brain dumps and editing:** Users who think out loud need push-to-talk or editable dictation rather than a conversational partner that cuts them off ([OpenAI Community](https://community.openai.com/t/feature-request-advanced-voice-mode-keeps-interrupting-me/962909)).

---

## Patterns for Proactive Updates That Users Welcome

Across Google Now, ChatGPT Pulse, Gemini Scheduled Actions / Background Tasks, and Apple Home summaries, proactive updates succeed when they share five properties:

1. **Pull-first, push-rarely:** Quietly land inside the relevant workspace or morning view so users pull them on their schedule, reserving lock-screen push notifications for time-sensitive logistics or explicit blockers (matching both Google Now's swipeable cards and user preference against Pulse push alerts).
2. **Change-triggered and bounded, never filler:** Notify only when something materially changed or a user-requested task finished (e.g., Gemini Live staying silent while the screen is locked until the errand finishes, or Apple Home collapsing multiple door events into one current state). Never invent daily cards to fill a quota.
3. **Explicit user intent and visible schedule:** Natural-language recurring tasks (like Gemini Scheduled Actions) beat opaque algorithmic guessing because the user knows *why* an update appeared, *which* source it checked, and *how* to pause or edit it.
4. **Evidence-linked and verifiable at a glance:** Structured, factual summaries (flight time, current garage state, finished document link) build trust; compressed paraphrases of ambiguous human chatter or breaking news break trust.
5. **Action-gated before side effects:** Background work can research, cross-reference, and draft autonomously, then pause cleanly for a single tap before sending an email, editing a shared artifact, or spending money (validated in Gemini Live Background Tasks).

---

## Anti-Patterns to Avoid

| Anti-Pattern | Real-World Failure | Why Users Reject It |
| --- | --- | --- |
| **Algorithmic engagement feeds** | Google Now → Google Discover; Pulse perceived as a "morning cigarette" | Optimizes for retention/ads instead of utility; erodes trust. |
| **Default-on AI paraphrasing of high-stakes alerts** | Apple Intelligence BBC / NYT headline hallucinations | Transfers fact-checking burden onto users at the worst moment (lock screen). |
| **Voice-only "dumber" model tier** | ChatGPT AVM & Grok voice regressions | Forces users to repeat context or abandon voice for anything non-trivial. |
| **Forced auto-VAD with no hold-to-talk** | ChatGPT AVM interrupting 1-second pauses; Gemini Live derailing on "yeah" | Makes thinking aloud or neurodivergent brain-dumps stressful and unusable. |
| **Chatty post-answer upsells** | Alexa's "By the way…" / "minute of BS after asking the weather" | Destroys speed and makes routine queries exhausting. |
| **Silent privacy regressions** | Amazon removing Echo "Do Not Send Voice Recordings"; Siri contractor grading | Permanently damages brand trust, even for users who never opted in. |
| **Unannounced cross-context memory** | Sesame greeting returning testers with "welcome back" without disclosure | Feels surveillance-like rather than helpful; leaks private channel context. |
| **Per-worker notification spam** | Multiple alerts for one multi-step errand | Triggers immediate notification fatigue and OS-level muting. |

---

## Prioritized Recommendations for Blot

These recommendations honor Blot's core design rule—**do everything and make it amazing, but reveal it through a beautiful, simple interface**—while staying strictly aligned with [PRODUCT.md](../../PRODUCT.md), [AGENTS.md](../../AGENTS.md), and [ARCHITECTURE.md](../../ARCHITECTURE.md) (single composer, no bottom tabs, inline cards, local-first privacy, and capability-gated rollout).

### P0 — Ship First (Foundational, Zero UI Bloat)

1. **Keep two distinct, ultra-simple speech paths inside the existing single composer: Dictate (editable text) vs. Talk (live voice).**
   - [PRODUCT.md](../../PRODUCT.md) already calls for distinguishing dictating editable text from starting a live voice conversation. Make **Dictate** (on-device Apple `Speech` / native dictation into the draft box) the default, always-available path for noisy rooms, public spaces, exact edits, and long brain dumps where users cannot afford interruptions.
   - Gate **Talk** behind explicit capability consent and a single understated ink control in the composer—no separate "Voice" tab.

2. **Default live voice to "Hold to finish" or explicit turn-control, with touch-to-interrupt on speakerphone.**
   - Directly prevents the #1 complaint in ChatGPT AVM and Gemini Live (cutting users off during 1-second pauses and speaker-echo self-interruption).
   - Provide a simple, single-line voice mode toggle inside the active voice sheet: **Auto turn-taking** vs. **Tap/Hold to send** (or "Wait until I tap Done"), and automatically prefer touch-to-interrupt when iPhone is on built-in speakerphone instead of headphones.

3. **Pair spoken answers with Blot's existing inline evidence cards—never rely on audio for exact data.**
   - When voice is active, keep the spoken reply short, calm, and scannable (no "By the way…" upsells, no forced follow-up questions), while rendering lists, numbers, diffs, links, and approval previews in the channel transcript underneath.
   - Solves NN/G's visual-scanning limitation, Gemini Live's spoken-digit mismatch, and gives users a permanent, verifiable record in the same channel.

4. **Make proactive updates pull-first by default; reserve push notifications strictly for requested completions and `Needs you` decisions.**
   - Matches [PRODUCT.md](../../PRODUCT.md) ("Default to quiet updates in the originating channel... Reserve interruptions for requested results, decisions and time-sensitive blockers") and avoids Pulse's push-notification backlash.
   - Bundle related worker completions into **one** notification per assignment—never one push per worker—and keep lock-screen previews opaque/private by default (per [ARCHITECTURE.md](../../ARCHITECTURE.md)).

### P1 — High-Leverage Differentiators

5. **Never summarize away uncertainty or paraphrase high-stakes facts without source links.**
   - Learn directly from Apple Intelligence's BBC headline debacle: Blot's notification previews and **Since you left** summaries should use deterministic, structured phrasing for state changes (*"Studio check finished · 2 changes found"* or *"Needs you: Approve PR in Studio?"*) rather than free-form LLM compression of raw alerts.
   - Always distinguish **"Checked, no changes"** from **"Couldn't check"** so a silent failure never looks like good news.

6. **Keep one assistant intelligence across text and voice—hand off complex work to background workers instead of dumbing down the answer.**
   - Users hate when voice mode feels "40 IQ points dumber" or forgets channel context. In Blot, speaking in a channel should use that channel's authorized context and spawn the same background workers as typing.
   - When a spoken request needs real work (e.g., checking GitHub commits), Blot should give a brief spoken acknowledgment (*"Checking Studio—I'll leave the result in the channel"*) and let the user lock their phone and keep walking, mirroring what users loved in Gemini Live's background tasks.

7. **Make routines conversational, quiet, and inspectable in one place under the channel title—never an algorithmic "Pulse" feed.**
   - Follow the [PRODUCT.md](../../PRODUCT.md) pattern (*"Do this every Friday. Only bother me if something changed."*) rather than building a daily card feed that invents filler to drive engagement.
   - Every routine shows its exact schedule, timezone, source account, and a one-tap **Pause** under the channel title, with a quiet run log so users never wonder what ran or why they were pinged.

### P2 — Trust & Polish Guardrails

8. **Preserve strict local-first audio and channel-scoped memory boundaries.**
   - Never add an always-listening wake word; require an explicit tap, hardware Action Button, or Siri Shortcut to open the mic.
   - Clearly state before first voice use what audio leaves the device (on-device dictation vs. cloud voice model) and honor Private channel isolation so voice sessions and proactive summaries never leak private-channel facts across channels—avoiding both Amazon/Siri privacy backlash and Sesame's unannounced "welcome back" surprise.

---

## Uncertainty and Evidence Notes

- **Rapidly evolving products:** ChatGPT Advanced Voice Mode, Gemini Live (including Background Tasks launched December 2026), Grok Voice, Alexa+, and ChatGPT Pulse all shipped major behavior changes between 2024 and late 2026. Specific model regressions (e.g., Grok voice terseness in late 2026 or Gemini Live 1's spoken-digit drift in December 2026) may be patched over time, though the underlying UX tensions (turn-taking vs. pause tolerance, speed vs. intelligence, proactivity vs. spam) have persisted across generations.
- **Third-party Reddit snapshots:** Direct `reddit.com` access was unavailable in some searches; Reddit user quotes cited above from `reddit.sentinel-team.org` are archived snapshots of public `r/alexa` posts (dated April–May 2026). Their sentiment aligns with contemporaneous press reviews (WIRED, TechRadar, Ars Technica), but original Reddit thread links could not be live-verified.
- **Apple Intelligence & Siri roadmap:** Apple disabled AI notification summaries for news apps in early 2025 following the BBC/RSF complaints; later iOS iterations may revise this behavior, so the recommendation focuses on the structural lesson (avoid free-form LLM compression of high-stakes alerts).
- **OpenAI voice API / Sign in with ChatGPT eligibility:** Per [AGENTS.md](../../AGENTS.md), whether Blot can use a user's ChatGPT subscription for realtime voice audio (vs. on-device speech-to-text + standard Responses streaming) is **unverified** and must be checked against OpenAI's official Sign in with ChatGPT limitations before implementation.
