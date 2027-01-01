# Competitive Research: Claude Duet (Anthropic)

*Research snapshot: January 1, 2027. Sources cover October 2026–January 2027 across the App Store, Google Play, Reddit (`r/ClaudeDuet`, `r/ClaudeAI`), Hacker News, X (via FeedbackBench), Product Hunt, YouTube reviews, press, and Anthropic's official documentation.*

## Disambiguation: Which "Duet"?

Several AI-related products have used the name **Duet**:

- **Claude Duet by Anthropic** *(primary focus below — closest to Blot)*: Anthropic's standalone proactive personal assistant app for iPhone, iPad, Android, macOS, and web, powered by Claude Opus 5.5. Launched in US research preview on October 21, 2026 and opened generally (153 countries, no waitlist) on December 10, 2026. Users routinely compare it head-to-head with **ChatGPT Dots** (OpenAI), **Grok Bot** (SpaceXSI/xAI), and **Meta Muse**.
- **Google Duet AI**: Google's 2023–2024 enterprise assistant for Workspace and Google Cloud. Rebranded to **Gemini for Workspace** / **Gemini** in [February 2024](https://www.androidauthority.com/google-duet-ai-gemini-for-workspace-3412096/) and no longer a standalone consumer personal assistant app.
- **Minor App Store apps**: **Cue Duet** ([App Store](https://apps.apple.com/ro/app/cue-duet/id6831545923)), an indie Apple Watch calendar/assistant app, and **Duet Guide: AI Agent Tips** ([App Store](https://apps.apple.com/us/app/duet-guide-ai-agent-tips/id6502289121)), an unofficial third-party prompt-helper app for Claude Duet. Neither competes directly with ChatGPT, Grok, or Blot.

## What Claude Duet Is

**Claude Duet** ([product page](https://claude.com/product/claude-duet), [App Store](https://apps.apple.com/us/app/claude-duet-by-anthropic/id6803276000), [Google Play](https://play.google.com/store/apps/details?id=com.anthropic.aibo)) is Anthropic's always-on, proactive personal assistant app for work, included with paid Claude plans (Pro, Max, Ultra, and Team; no free tier). It runs on its own cloud computer (with optional Chrome and local Claude Code Remote Control connections), inherits a user's existing Claude memory, skills, and connectors, and organizes work across a main thread, Slack-like **Channels** that share one memory, a **Tasks** tab, and a **Make** tab for living artifacts (docs, decks, dashboards, and morning briefs). Powered exclusively by Claude Opus 5.5, it checks connected apps every few hours, delivers a morning brief, offers real-time voice mode (including Apple CarPlay and voice editing of artifacts), and gates sensitive actions such as messaging, deleting, or paying via Stripe Link / Shop Pay behind out-of-model approval cards. As of late December 2026, it holds 4.9★ across 11K App Store ratings (#13 Productivity), 4.8★ across 27.9K Google Play reviews (1M+ downloads), and won [Product Hunt Launch of the Day and Week](https://www.producthunt.com/products/claude/awards) twice (October 22 and December 11, 2026, #1 with [431 upvotes](https://www.producthunt.com/leaderboard/daily/2026/12/11)), yet trails rivals in broader social sentiment ([FeedbackBench](https://www.feedbackbench.com/agents/duet.md): 7th of 13 overall, 4th in popularity, 12th in customer love across 38,139 posts; [Useful AI](https://usefulai.com/tools/claude-duet/reviews): 39% positive, 49% mixed, 12% negative across 41 independent reviews).

---

## Top Likes

### 1. Natural Voice Mode, CarPlay, and Full Call Transcripts
- **Strength / frequency**: **Very strong (top standout post-GA).** Ranked **1st of 7** on "Good voice conversations" on [FeedbackBench](https://www.feedbackbench.com/agents/duet.md) (5% of rated feedback, 2.2× category rate). Top weekly post on `r/ClaudeDuet` (403 points) per [Redlisten](https://redlisten.com/r/claudeduet). *(Note: voice mode improved sharply between Oct 2026 preview—when early reviewers called it weak—and Dec 2026 GA.)*
- **Sources**:
  - [Android Police](https://www.androidpolice.com/i-get-my-work-done-in-traffic-now-with-claude-duets-voice-mode/) (Dec 21, 2026): *"While driving, you can only use Duet's voice mode, and it's very seamless. It leans toward the uncanny valley with its pauses and filler words."*
  - [FeedbackBench / X](https://www.feedbackbench.com/agents/duet.md) (Dec 23, 2026): *"yesterday i worked on real stuff for an hour via duet voice mode while cleaning the kitchen. brain was cranking while body was moving. strangely felt so ... natural."* and *"calls with muse and claude duet are kept in the history as text, word for word, but with chatgpt dots, only a summary of the call contents remains."*
  - [Redlisten / r/ClaudeDuet](https://redlisten.com/r/claudeduet) (Dec 31, 2026): *"Duet on CarPlay is a game changer. It's everything I wanted Siri to be."*

### 2. Channels with Shared Memory (One Assistant, Separate Lanes)
- **Strength / frequency**: **Very strong.** Repeatedly singled out across blogs, HN, YouTube, and press as Duet's defining structural advantage over ChatGPT Dots (single thread) and Grok Bot (bot sprawl).
- **Sources**:
  - [Explainery](https://www.explainery.co/blog/duet-vs-dot-vs-grok-bot) (Dec 1, 2026): *"Here's why it's my favorite, and it comes down to one feature: channels... When I open a client's channel, Duet only has that client's work in its head. Nothing bleeds over."*
  - [Zen Aegis](https://zenaegis.com/claude-duet-review/) (Oct 30, 2026): *"If you take one thing from this Claude Duet review, make it channels, because this is where Duet does something nobody else does."*
  - [fig.blue](https://fig.blue/posts/duet-is-the-future/) (Oct 29, 2026): *"Access to Github repos is restricted per channel. I can add a few related repos to a specific channel, and not worry that the channel might commingle work from my other projects."*

### 3. Clean, Minimalist App Polish and Shared Task Visibility
- **Strength / frequency**: **Strong.** WIRED awarded Duet "Best Interface" across six agents ([Useful AI](https://usefulai.com/tools/claude-duet/reviews)), and both consumer and developer reviewers praise its calm visual polish and task/artifact surfaces.
- **Sources**:
  - [Useful AI / WIRED](https://usefulai.com/tools/claude-duet/reviews) (Reece Rogers, Oct 27, 2026): *"Despite Claude Duet scoring in the middle of the pack on most tests, its dedicated app was extremely user-friendly to navigate and follow up on ongoing tasks."*
  - [The Verge](https://www.theverge.com/ai-artificial-intelligence/1032518/claude-duet-ai-agent-hands-on) (Nov 13, 2026): *"Duet uses Claude’s characteristically cheery, minimalist design. The app is consumer-friendly and approachable."*
  - [Useful AI / Alex Finn](https://usefulai.com/tools/claude-duet/reviews) (Dec 4, 2026): *"Here's what I love about Claude Duet: it is built around a to-do list. It is built around tasks… Probably the most organized out of all of the agent apps out there."*

### 4. Proactive Cross-App Triage, Morning Briefs, and Executive-Function Support
- **Strength / frequency**: **Strong among users who connect full work context.** High praise from small-business owners, freelancers, and ADHD users on the App Store, Reddit, and XDA.
- **Sources**:
  - [XDA Developers](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/) (Dec 13, 2026): *"Not only did Duet recognize the clash several days in advance, but it also went through my calendar, identified an alternative time that worked for me, and prepared a rescheduling request that I could send with a single tap."*
  - [App Store](https://apps.apple.com/us/app/claude-duet-by-anthropic/id6803276000) (`cambridgecate`, Dec 18, 2026): *"the assistance with executive functioning tasks, remembering things, prioritizing, planning, to-do list, etc., is a lifesaver."*
  - [TrustMeBro / r/ClaudeAI](https://www.trustmebro.reviews/p/claude-duet-a976a5d5) (`u/R****t`, Nov 9, 2026): *"I had it find a year and a half’s worth of medical receipts in my inbox and Duet converted them to PDF and uploaded them to each specific claim on my FSA website. Took about 20 mins to do a task I'd been avoiding for months"*

### 5. Remote Delegation to Claude Code and Rapid Product Iteration
- **Strength / frequency**: **Moderate-to-strong (especially among technical users).** Ranked **1st of 7** on "Updates improve it, not break it" on [FeedbackBench](https://www.feedbackbench.com/agents/duet.md), with November's local Claude Code Remote Control integration repeatedly cited as a turning point.
- **Sources**:
  - [Useful AI / Riley Brown](https://usefulai.com/tools/claude-duet/reviews) (Dec 2, 2026): *"Not only is Claude Duet powered by Opus 5.5, as of yesterday, it can connect directly to Claude Code running on my computer and even spin up new Claude Code sessions… This is the coolest update to Claude in a very long time."*
  - [XDA Developers](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/) (Dec 13, 2026): *"Alongside being able to kick off new Claude Code sessions directly from Duet, I can also keep tabs on existing sessions, interact with them, and see which ones require my attention"*
  - [FeedbackBench / App Store](https://www.feedbackbench.com/agents/duet.md) (Dec 21, 2026): *"they send updates consistently to improve those things and i’m confident it will keep getting better."*

### 6. Snappy, Short Conversational Replies & Out-of-Model Safety Posture
- **Strength / frequency**: **Moderate.** Developers appreciate succinct responses (including lightweight emoji acknowledgments) and credential isolation (1Password / single-use encrypted forms, Stripe Link one-time cards).
- **Sources**:
  - [fig.blue](https://fig.blue/posts/duet-is-the-future/) (Oct 29, 2026): *"Duet clearly prioritizes getting a snappy response to the user even if background work is needed."*
  - [Useful AI / Nate Herk](https://usefulai.com/tools/claude-duet/reviews) (Dec 11, 2026): *"[On buying with Link,] it worked. I felt very safe. I felt in control. It was correct, but it wasn't fast."*
  - [Claude Safety, Privacy, and Security](https://claude.com/resources/articles/claude-duet-safety-privacy-and-security) (updated Dec 10, 2026): *"the approval card and the separate check sit outside the model, so nothing the agent reads can answer the card."*

---

## Top Dislikes

### 1. Extreme Token Burn, Forced Opus 5.5, and Shared Plan Limits
- **Strength / frequency**: **#1 user complaint across platforms.** Ranked **10th of 11** on "Price and value" on [FeedbackBench](https://www.feedbackbench.com/agents/duet.md) (17% of rated posts). Background check-ins consume the same Pro/Max quota as regular Claude and Claude Code, with no model picker or effort toggle. *(Uncertainty: a holiday promotion granting $500/week and $75/day in free Duet credits runs through January 9, 2027 per [Android Police](https://www.androidpolice.com/i-get-my-work-done-in-traffic-now-with-claude-duets-voice-mode/); post-promo churn risk is high but not yet measured.)*
- **Sources**:
  - [FeedbackBench / X](https://www.feedbackbench.com/agents/duet.md) (Dec 27, 2026): *"sent a simple "hi" on claude duet and that one reply cost $1.13 usd of credit lmfao no wonder anthropic is handing out $500/week in free credit just to test it."*
  - [Zen Aegis](https://zenaegis.com/claude-duet-review/) (Oct 30, 2026): *"even on Max, I hit my limit inside three days."*
  - [Useful AI / Nate Herk](https://usefulai.com/tools/claude-duet/reviews) (Dec 11, 2026): *"Spinning up everything that you're about to see in this video used a little over 50 bucks of [promotional] credit, which honestly is a little bit more than I expected"*
  - [Redlisten / r/ClaudeDuet](https://redlisten.com/r/claudeduet) (Dec 30, 2026): *"Am I the only one that's a bit reluctant to use the free credit on random routines? Because come 9 Jan I've just given myself a bunch of new ways to burn my weekly limit."*

### 2. Miscalibrated Proactivity ("Neurotic" Nagging, Wrong Timing, or Unasked Guessing)
- **Strength / frequency**: **Very strong.** Ranked **11th of 12** on "Working on its own" on [FeedbackBench](https://www.feedbackbench.com/agents/duet.md) (21% of rated feedback). Users report both over-nagging (bad timing, spammy suggestions, repeated alarms) and tone-deaf context.
- **Sources**:
  - [FeedbackBench / X](https://www.feedbackbench.com/agents/duet.md) (Dec 25, 2026): *"i was using claude duet, but it kept telling me every morning to work, so i fired it. i deleted it."*
  - [The Verge](https://www.theverge.com/ai-artificial-intelligence/1032518/claude-duet-ai-agent-hands-on) (Nov 13, 2026): *"This has often been helpful, though it sometimes felt like interacting with a slightly neurotic personal assistant."*
  - [Zen Aegis](https://zenaegis.com/claude-duet-review/) (Oct 30, 2026): *"Briefs are turned on right away, and check-ins are turned on right away, without me asking and without it getting to know how it can be a good chief of staff for me."*
  - [Useful AI / Nathaniel Whittemore](https://usefulai.com/tools/claude-duet/reviews) (Oct 26, 2026): *"Duet is so biased towards proactivity that I've found that it maybe overestimates how valuable that set of work is... It basically had a spasm about this thing, reminding me like four times"*

### 3. Weak Task Execution, Bot-Blocked Browser, and Missing Native Phone Integrations
- **Strength / frequency**: **Very strong.** Ranked **12th of 13** on "Getting tasks done" and **10th of 10** on "Connecting apps and devices" (12% of rated posts, 1.6× category rate) on [FeedbackBench](https://www.feedbackbench.com/agents/duet.md). Cloud VMs trip CAPTCHAs/bot walls even during user handoff, and iPhone native apps (Calendar, Reminders) aren't accessible.
- **Sources**:
  - [FeedbackBench / Play Store](https://www.feedbackbench.com/agents/duet.md) (Dec 26, 2026): *"blocked by most sites, can't complete w captcha, not enen when handing over to meas his vms are flagged. very limiting."*
  - [FeedbackBench / X](https://www.feedbackbench.com/agents/duet.md) (Dec 24, 2026): *"@claudeai when will claude duet get access to native apps like calendar, reminders on the iphone? claude has it but duet runs my day."*
  - [TrustMeBro / r/ClaudeAI](https://www.trustmebro.reviews/p/claude-duet-a976a5d5) (`u/B****x`, Oct 27, 2026): *"You cannot use it to manage any existing tasks and it struggles to read what they were doing or were connected to so it needs you to create a new task for every task you wanted it to help with...leading to task bloat"*

### 4. Confusing Navigation Between Channels, Tasks, Threads, and Separate Claude App
- **Strength / frequency**: **Strong.** While visuals are praised, the information architecture trips up users who aren't sure whether to use the main thread, a channel, a task thread, or the regular Claude app—and tool-call "Cards" can clutter chat.
- **Sources**:
  - [Useful AI / Casey Newton (Machine Gods / NPR)](https://usefulai.com/tools/claude-duet/reviews) (Dec 2, 2026): *"I'm never exactly sure where to put which queries… I always sort of feel like I'm using the product wrong, which is a hallmark of bad product design, which Duet is."*
  - [Useful AI / Riley Brown](https://usefulai.com/tools/claude-duet/reviews) (Oct 2026): *"It's pretty easy to get lost between channels, tasks, and threads. I think having three types of chat threads is a little bit confusing"*
  - [Hacker News](https://news.ycombinator.com/item?id=50186455) (`joshstrange`, Oct 2026): *"Don't throw your tool use in my face, I don't care, do the work and come back with solutions."*
  - [Google Play](https://play.google.com/store/apps/details?id=com.anthropic.aibo) (`F P`, Dec 28, 2026): *"It'd be great if Claude and Claude Duet could work together without any set up! I was quite surprised when Claude told me I'd have to copy/paste to & from Duet!"*

### 5. Slow Background Execution and Errand Babysitting
- **Strength / frequency**: **Strong.** Despite snappy short chat replies, multi-step tasks and browser errands frequently stall or take far longer than doing them manually.
- **Sources**:
  - [Useful AI / Casey Newton](https://usefulai.com/tools/claude-duet/reviews) (Dec 2, 2026): *"You spend 20 minutes babysitting a computer doing something that could take you 30 seconds."*
  - [Hacker News](https://news.ycombinator.com/item?id=50186037) (Oct 2026): *"The Duet agent is so slow that it's not actually particularly pleasant to use, even if it is smart."*
  - [App Store UAE](https://apps.apple.com/ae/app/claude-duet-by-anthropic/id6803276000) (`all gghbhik`, Dec 24, 2026): *"the disturbance and notifications can be less and the tasks are really slow to run"*

### 6. Over-Cautious Refusals ("I Can't" Instead of "I Need Approval")
- **Strength / frequency**: **Moderate-to-strong.** Safety conservatism causes friction when Duet refuses tasks outright (deletes, 2FA, beta codes, locked PDFs) rather than asking for scoped approval.
- **Sources**:
  - [Zen Aegis](https://zenaegis.com/claude-duet-review/) (Oct 30, 2026): *""I can't" and "I need approval" are very different answers, and the second one is what a good harness gives you."*
  - [Useful AI / Alex Finn](https://usefulai.com/tools/claude-duet/reviews) (Dec 4, 2026): *"Doesn't handle 2FA… Just can't handle anything secure or private or sensitive, which adds a ton of friction to getting work done"*
  - [FeedbackBench / Reddit](https://www.feedbackbench.com/agents/duet.md) (Dec 15, 2026): *"grokbot is significantly better for me so far. duet won’t even open a locked pdf it can’t “enter passwords”"*

### 7. Memory Gaps, Context Skipping, and Unverified Guessing
- **Strength / frequency**: **Moderate.** Users report Duet forgetting earlier explanations, failing to sync live memory with Claude Projects, or skipping connected knowledge bases to reply faster.
- **Sources**:
  - [TrustMeBro / r/ClaudeAI](https://www.trustmebro.reviews/p/claude-duet-a976a5d5) (`u/G****6`, Oct 28, 2026): *"it wants to be fast so it skips the context grab and just wings it. annoying when you've spent time setting up a knowledge base and it doesn't bother looking"*
  - [Redlisten / r/ClaudeDuet](https://redlisten.com/r/claudeduet) (Dec 31, 2026): *"My issue is that Duet doesn't share a current memory with Projects, and won't pass information back and forth between Duet and a Project unless prompted."*
  - [Hacker News](https://news.ycombinator.com/item?id=50186455) (`joshstrange`, Oct 2026): *"instead of asking or realizing it had incomplete data it tried to write reviews from scratch using my Obsidian notes."*

### 8. Trust / Privacy Skepticism, Geo-Locks, and Beta-Era Bugs
- **Strength / frequency**: **Moderate.** Technical users question cloud-only prompt-injection defenses ("lethal trifecta"), EEA/UK/Switzerland remain waitlisted as of Dec 26, 2026 ([Kylon](https://kylon.io/blog/claude-duet-vs-chatgpt-dots-vs-grok-bot)), and UI/runtime glitches persist (recent App Store written reviews average 3.5★ vs. 4.9★ overall ratings per [AppInsider](https://appinsider.io/apps/claude-duet-by-anthropic-6803276000)).
- **Sources**:
  - [Hacker News](https://news.ycombinator.com/item?id=50292727) (`andai` & `NikolaNovak`, Oct 29–30, 2026): *"The "lethal trifecta": To be useful, an agent needs internet access, untrusted inputs, and your private information."* / *"Those are being sold as hard limits but frequently they have classifiers and heuristics that essentially try to figure out which button on some third party website constitutes a "purchase" and triggers the harness limit."*
  - [GitHub (`anthropics/claude-code#121713`)](https://github.com/anthropics/claude-code/issues/121713) (Dec 31, 2026): *"clicking the close button does nothing and the popup stays open. From then on, clicking anywhere on that screen has no effect either."*
  - [fig.blue](https://fig.blue/posts/duet-is-the-future/) (Oct 29, 2026): *"Sometimes threads are running but not visible. I’ve seen delegated repo access fail to attach correctly"*

---

## Dimension-by-Dimension Summary

| Dimension | What Users Like | What Users Dislike |
| --- | --- | --- |
| **Onboarding** | Imports existing Claude memory, skills, and connectors; fast value once connected ([XDA](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/)). | Turns on briefs/check-ins before asking preferences ([Zen Aegis](https://zenaegis.com/claude-duet-review/)); still asks users to describe their work ([No Code MBA](https://www.nocode.mba/articles/claude-duet-review)); EEA/UK/Switzerland waitlisted ([Kylon](https://kylon.io/blog/claude-duet-vs-chatgpt-dots-vs-grok-bot)). |
| **Interface simplicity** | Minimalist visual polish; WIRED "Best Interface" ([Useful AI](https://usefulai.com/tools/claude-duet/reviews), [The Verge](https://www.theverge.com/ai-artificial-intelligence/1032518/claude-duet-ai-agent-hands-on)). | Three overlapping thread concepts (main, channels, tasks), noisy tool cards in chat, and split from main Claude app ([HN](https://news.ycombinator.com/item?id=50186455), [Google Play](https://play.google.com/store/apps/details?id=com.anthropic.aibo)). |
| **Core loop** | Channels isolate workstreams while sharing one memory; living artifacts in Make tab ([Explainery](https://www.explainery.co/blog/duet-vs-dot-vs-grok-bot), [XDA](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/)). | Weak task completion (12th/13 on [FeedbackBench](https://www.feedbackbench.com/agents/duet.md)); task bloat when revisiting existing items ([TrustMeBro](https://www.trustmebro.reviews/p/claude-duet-a976a5d5)). |
| **Memory & personalization** | Matches writing style; strong ADHD executive-function aid ([The Verge](https://www.theverge.com/ai-artificial-intelligence/1032518/claude-duet-ai-agent-hands-on), [App Store](https://apps.apple.com/us/app/claude-duet-by-anthropic/id6803276000)). | Forgets prior explanations ([FeedbackBench](https://www.feedbackbench.com/agents/duet.md)); poor sync with Claude Projects ([Redlisten](https://redlisten.com/r/claudeduet)); skips context grab to answer fast ([TrustMeBro](https://www.trustmebro.reviews/p/claude-duet-a976a5d5)). |
| **Proactivity & notifications** | Catches calendar clashes, missed follow-ups, and Slack time changes before you ask ([XDA](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/), [Android Police](https://www.androidpolice.com/i-get-my-work-done-in-traffic-now-with-claude-duets-voice-mode/)). | "Neurotic" nagging, repeated alarms, bad time/location awareness, and unasked morning nudges ([The Verge](https://www.theverge.com/ai-artificial-intelligence/1032518/claude-duet-ai-agent-hands-on), [FeedbackBench](https://www.feedbackbench.com/agents/duet.md)). |
| **Voice** | #1 rated natural voice mode, Apple CarPlay app, word-for-word call transcripts, voice artifact editing ([FeedbackBench](https://www.feedbackbench.com/agents/duet.md), [Claude Help](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet)). | No Android Auto app ([Android Police](https://www.androidpolice.com/i-get-my-work-done-in-traffic-now-with-claude-duets-voice-mode/)); anyone near the mic can trigger voice edits/deletes ([Claude Help](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet)). |
| **Delegation & tasks** | Background cloud computer; remote Claude Code control; real multi-step wins ([XDA](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/), [TrustMeBro](https://www.trustmebro.reviews/p/claude-duet-a976a5d5)). | Cloud VM blocked by CAPTCHAs/bot walls; no native iPhone Calendar/Reminders; overly strict refusals ([FeedbackBench](https://www.feedbackbench.com/agents/duet.md), [Useful AI](https://usefulai.com/tools/claude-duet/reviews)). |
| **Pricing & paywalls** | Included in Pro/Max/Ultra/Team; generous holiday promo credits through Jan 9, 2027 ([Android Police](https://www.androidpolice.com/i-get-my-work-done-in-traffic-now-with-claude-duets-voice-mode/)). | No free tier; forced Opus 5.5 burns shared plan limits fast; background runs silently drain quota ([Zen Aegis](https://zenaegis.com/claude-duet-review/), [FeedbackBench](https://www.feedbackbench.com/agents/duet.md)). |
| **Trust & privacy** | Out-of-model approval cards, 1Password/single-use credential encryption, Stripe Link one-time cards, browser VM isolation ([Anthropic](https://claude.com/resources/articles/claude-duet-safety-privacy-and-security)). | Cloud-only thinking; prompt-injection skepticism on HN; learned memory persists after disconnecting an app ([HN](https://news.ycombinator.com/item?id=50292727), [Anthropic](https://claude.com/resources/articles/claude-duet-safety-privacy-and-security)). |
| **Speed** | Fast, short conversational replies while background work runs ([fig.blue](https://fig.blue/posts/duet-is-the-future/)). | Background tasks and web errands feel painfully slow ([HN](https://news.ycombinator.com/item?id=50186037), [Useful AI](https://usefulai.com/tools/claude-duet/reviews)). |
| **Bugs** | High store ratings (4.9★ iOS / 4.8★ Play) and frequent, non-breaking updates (#1/7 on [FeedbackBench](https://www.feedbackbench.com/agents/duet.md)). | macOS Usage popup freeze ([GitHub #121713](https://github.com/anthropics/claude-code/issues/121713)), invisible running threads, repo-access race conditions ([fig.blue](https://fig.blue/posts/duet-is-the-future/)), frequent pausing ([Redlisten](https://redlisten.com/r/claudeduet)). |

---

## Design Patterns Worth Copying

1. **One assistant + Channels with scoped permissions**: Keeping a single assistant identity while letting channels isolate workstreams and repository/connector access solves context bleed without Grok Bot–style bot sprawl ([Explainery](https://www.explainery.co/blog/duet-vs-dot-vs-grok-bot), [fig.blue](https://fig.blue/posts/duet-is-the-future/)).
2. **Short conversational replies + quiet background execution**: Answering concisely in chat—and pushing long work off the main conversational path—makes the assistant feel fast and human ([fig.blue](https://fig.blue/posts/duet-is-the-future/)).
3. **Word-for-word transcripts for voice sessions**: Saving complete verbatim transcripts (not just lossy summaries like ChatGPT Dots) lets users search, verify, and continue voice work in text seamlessly ([FeedbackBench](https://www.feedbackbench.com/agents/duet.md)).
4. **Out-of-model approval cards & blind credential handoff**: Enforcing approvals and credential entry outside the LLM's context window—and hiding the screen during human browser takeover—is the right architectural bar for trust ([Anthropic](https://claude.com/resources/articles/claude-duet-safety-privacy-and-security)).
5. **Living, revisit-able deliverables**: Keeping finished briefs, reports, and dashboards as clean artifacts users can refresh on a routine and reference back in chat turns one-off answers into durable value ([XDA](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/), [No Code MBA](https://www.nocode.mba/articles/claude-duet-review)).
6. **Natural "propose the routine after the first win" flow**: Offering to turn a one-time useful output (e.g., meeting prep) into a recurring schedule *after* the user approves the output feels helpful rather than presumptuous ([XDA](https://www.xda-developers.com/let-claude-duet-take-over-my-daily-routine-for-a-week/)).

---

## Anti-Patterns to Avoid

1. **Auto-enabling proactive briefs and background polling before consent**: Turning on check-ins on day one—while charging them against the user's shared quota—causes immediate resentment and "I fired it" churn ([Zen Aegis](https://zenaegis.com/claude-duet-review/), [FeedbackBench](https://www.feedbackbench.com/agents/duet.md)).
2. **Splitting work across three competing thread types (Main Chat vs. Channels vs. Tasks tab)**: Adding a separate top-level Tasks tab and Make tab alongside Channels makes users feel they are "using the product wrong" ([Useful AI / Casey Newton](https://usefulai.com/tools/claude-duet/reviews), [Riley Brown](https://usefulai.com/tools/claude-duet/reviews)).
3. **Dumping raw tool-call cards into the transcript**: Streaming noisy intermediate tool lookups into the conversation creates visual clutter without explaining *why* or delivering an answer ([HN](https://news.ycombinator.com/item?id=50186455)).
4. **Hidden model/cost burn with no effort control**: Forcing the most expensive model for every trivial "hi" or background poll—and silently draining the user's primary plan allowance—erodes trust fast ([FeedbackBench](https://www.feedbackbench.com/agents/duet.md), [Zen Aegis](https://zenaegis.com/claude-duet-review/)).
5. **Saying "I can't" instead of "I need approval" (or forging ahead with missing data)**: Refusing legitimate user-requested actions outright adds friction, while silently guessing when key context is missing produces embarrassing throwaway work ([Zen Aegis](https://zenaegis.com/claude-duet-review/), [HN](https://news.ycombinator.com/item?id=50186455)).
6. **Ignoring native iPhone capabilities in favor of cloud-only VMs**: Cloud browsers constantly trip CAPTCHAs and cannot touch on-device Apple Calendar or Reminders—leaving obvious everyday wins on the table ([FeedbackBench](https://www.feedbackbench.com/agents/duet.md)).

---

## Prioritized Recommendations for Blot (Simplicity-First)

These recommendations align directly with [`PRODUCT.md`](../../PRODUCT.md) and [`AGENTS.md`](../../AGENTS.md): keep Blot's monochrome ink UI, single composer, no bottom tabs, and inline expandable cards—while capturing Duet's best wins and sidestepping its biggest failures.

### P0 — Protect the Core Loop & Simplicity

1. **Keep everything inside Channels + one inline expandable card per assignment (never add a Tasks or Make tab).**
   Duet's biggest UX stumble is splitting user attention across Main Chat, Channels, Tasks, and Make tabs. Blot's existing `PRODUCT.md` architecture—one channel list in the sidebar, one compact expandable assignment row in the transcript, and finished reports under the channel title—is strictly simpler. Enforce it ruthlessly: collapse intermediate tool calls inside the expandable card so the transcript stays clean, answering HN's *"Don't throw your tool use in my face"* critique.

2. **Make proactivity strictly opt-in, earned after a visible win, and transparent about plan usage.**
   Never auto-enable morning briefs or background polling on onboarding. Follow `PRODUCT.md`'s *"Turn a result into a routine"* flow: propose a schedule *only* after delivering a useful result, clearly show the cadence and whether background checks count against the user's ChatGPT plan allowance, and default to quiet in-channel updates rather than push notifications.

3. **Distinguish "I need approval" from "I can't" and disclose missing context instead of guessing.**
   When Blot lacks access to a required source or hits a write action (send, delete, publish), present one crisp inline decision card (*Approve once / Edit / Decline* or *Connect / Work from pasted text*) rather than a dead-end refusal or a fabricated answer from partial notes.

### P1 — High-Leverage Differentiators Where Duet Struggles

4. **Ship native Apple-framework integrations (EventKit Calendar & Reminders) early.**
   Duet's cloud-only architecture leaves iPhone users begging for native Calendar and Reminders access. Because Blot is a native SwiftUI app (`AGENTS.md`: *"Prefer Apple frameworks for native capabilities"*), read-only EventKit integration gives Blot immediate, zero-CAPTCHA personal context with no extra accounts or cloud browser fragility—revealed simply when a user asks about their day.

5. **Protect the user's ChatGPT plan allowance with automatic right-sizing and clear visibility.**
   Duet's #1 dislike is burning through shared plan limits on trivial prompts and background polls with forced Opus 5.5. In Blot, avoid adding a cluttered model picker to the main composer; instead, route lightweight replies/checks to faster, lighter eligible models when available, show concise usage/limit status only when relevant (e.g., on routine setup or near limits), and pause cleanly without silent paid fallback (`AGENTS.md`).

6. **Keep replies short and snappy while background work stays visibly alive.**
   Pair Duet's best conversational habit—short, direct replies that don't wall-of-text simple questions—with Blot's explicit state model (*Working / Needs you / Connection lost*). Never block the composer while a worker runs, and never claim work is continuing unless execution is confirmed.

### P2 — Next-Wave Polish & Continuity

7. **When adding Voice (Milestone 4), preserve verbatim word-for-word transcripts in the channel and support hands-free / CarPlay continuity.**
   Voice is Duet's #1 loved feature (and its main advantage over ChatGPT Dots' lossy call summaries). Keep Blot's single composer distinction between dictating editable text and live voice, save full searchable transcripts inline in the active channel, and gate any voice-triggered destructive actions behind an explicit on-screen confirmation (avoiding Duet's "anyone near your mic can confirm a delete" hazard).

8. **Make channel-scoped memory and disconnect cleanup crystal clear.**
   Users love Duet's per-channel isolation but get tripped up when memories fail to sync or linger after disconnecting an app. Keep Blot's channel title sheet as the single calm place to inspect, correct, or forget channel memories and revoke connectors—explicitly stating what stays in local history vs. what is cleared.

---

## Uncertainties & Caveats

- **Promotional credit cliff (Jan 9, 2027)**: Anthropic's $500/week ($75/day) free Duet credit promo temporarily masks cost complaints in late-December 2026 reviews ([Android Police](https://www.androidpolice.com/i-get-my-work-done-in-traffic-now-with-claude-duets-voice-mode/), [FeedbackBench](https://www.feedbackbench.com/agents/duet.md)). True retention and price sensitivity after January 9, 2027 remain unverified.
- **Aggregator methodology**: [FeedbackBench](https://www.feedbackbench.com/agents/duet.md) uses LLM-assisted classification and notes that quoted excerpts *"may be translated or edited."* We paired its macro rankings with direct primary sources (App Store, Google Play, HN, press, and YouTube) to verify themes.
- **Rapid release cadence**: Claude Duet evolved significantly between its Oct 21, 2026 research preview (no browser takeover, weak voice, US waitlist) and its Dec 10, 2026 GA release (browser takeover, CarPlay/voice upgrades, 153 countries). Older preview critiques (e.g., lack of browser takeover or waitlist friction) are noted with dates where they have since changed.
