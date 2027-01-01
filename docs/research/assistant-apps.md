# Leading AI Assistant iPhone Apps: Mobile UX Research

Research for **Blot** (`nrempel/blot`), an open-source, MIT-licensed iPhone assistant (*"Give it a task. Keep talking."*). This report examines what iPhone users **like** and **dislike** across the leading general AI assistant apps—**ChatGPT**, **Claude**, and **Gemini**, plus **Perplexity** briefly—with emphasis on mobile-specific UX, interface complexity, and feature bloat. Recommendations are grounded in Blot's design contract in [PRODUCT.md](../../PRODUCT.md) and [AGENTS.md](../../AGENTS.md): deliver deep capability through a calm, simple interface with no bottom tabs, no settings maze, and no setup tax.

---

## Methodology & Uncertainties

- **Sources:** iOS App Store user reviews, Reddit (including aggregated subreddit sentiment), Hacker News, OpenAI and Google support forums, YouTube UI breakdowns, and Apple/mobile tech press (MacStories, The Verge, WIRED, Macworld, MacRumors, 9to5Mac, 9to5Google, Android Authority, Android Police, Digital Trends, TechRadar, App Reviews Tech, ProdApps).
- **Date context:** Sources span 2024 through January 1, 2027, capturing late-2026 mobile redesigns (ChatGPT's mobile UI overhaul and Dots, Claude's Personal Widgets and Remote Control, Gemini's December 2026 background tasks and CarPlay Live, and Perplexity's December 2026 GUI/credit changes).
- **Uncertainties marked explicitly:**
  - *Staggered rollouts:* Mobile UI experiments (such as ChatGPT's bottom-bar redesign and model-slider variants) and region-gated features (such as Gemini background tasks) vary by account, plan, and country; some complaints reflect specific rollout cohorts rather than every iPhone user.
  - *Fast-moving quotas & pricing:* Model names, rolling 5-hour/weekly caps, and tier prices ($20 → $100 → $200–$500/mo) change frequently and are sometimes undocumented or silently adjusted under load.
  - *Review aggregators:* Where review-corpus counts are cited (e.g., ProdApps, TrustMeBro, Problems), those counts reflect each aggregator's sampled App Store or Reddit corpus rather than all store reviews globally.

---

## Mobile UX Comparison Table

| Dimension | ChatGPT (iOS) | Claude (iOS) | Gemini (iOS) | Perplexity (iOS) |
| --- | --- | --- | --- | --- |
| **Conversation list & organization** | Sidebar + **Projects** (folders with files & instructions). Late-2026 mobile redesign mixed Project chats into main history and buried Projects behind extra taps unless pinned. | Sidebar + **Projects** (chats, files, instructions) and **Artifacts**. Clean hierarchy, though desktop-to-mobile sync bugs are reported. | Flat chat list + **Gems** (custom personas). No true project folders; Gem chats dump into the general history list. | Library + **Spaces** (instructions, URLs, files). Users report chat-history search removals and harder-to-reach projects after late-2026 GUI rebuild. |
| **Memory** | Cross-chat memory on paid/eligible plans, but frequently criticized as disconnected from Tasks, ignored despite reminders, or lost when archiving threads. | Cross-chat memory on all plans (incl. Free) plus Incognito chats. Users report it sometimes ignores stored memory or persists opaque refusal memories. | Weak persistent memory in Gemini Live and **zero cross-chat recall inside custom Gems**; long-chat context drop-offs reported on iOS. | Minimal persistent memory; live web search inside a Space can wipe Space custom instructions. |
| **Voice mode** | **Benchmark naturalness** (~0.9s latency, interruption handling, background frontier-model delegation in GPT-Live). Some dislike overly chummy/changed voices. | Exists on all plans with push-to-talk and voice styles, but slower (~2.1s latency), poor interruption handling, and unreliable dictation that drops long narrations. | **Gemini Live** (~1.1s latency, ~0.8s live camera, 70+ languages, free tier, CarPlay). Criticized for silent 30–60s mic dropouts and weaker reasoning than text Pro. | **Actionable iOS voice assistant** using native EventKit, MapKit, Mail, and MusicKit; works on older iPhones and continues in background. No live camera vision. |
| **Tasks & scheduled tasks** | **Scheduled Tasks** (incl. change-only web monitoring) praised when context-aware, but capped (e.g., 10 active tasks historically), disconnected from Memory, and hard to view as one list. | Scheduled tasks exist (can feed Personal Widgets), though mobile task management is secondary to chat/Artifacts. | **Scheduled Actions** rolled out to iOS/Android/web; **Gemini Agent** background errands added Dec 2026 for personal Google accounts (region-gated). | Limited; relies on native iOS Reminders via EventKit rather than a full recurring task engine. |
| **Notifications** | Push/email for Scheduled Tasks, but **no reliable completion notifications** documented for Deep Research or Agent runs; alerts easy to miss. | Basic notifications; users mainly complain about session disconnects rather than notification noise. | Push notifications for Deep Research completion and locked-screen background task completion / 1-tap approval prompts. | Standard alerts; users complain more about in-app promotional/news clutter than push alerts. |
| **Agents & long-running work on mobile** | Deep Research, Codex/Work, Dots. Background execution inconsistent between normal chats (breaks on app switch) and Deep Research; Work vs Chat UI confusion. | **Claude Code Remote Control** on iOS widely called clunky/buggy (disconnects on tab switch, Stop button fails to halt, raw XML leaks). | Dec 2026 **Agent Compute Engine** runs multistep Gmail/Calendar/Docs/web errands while screen is locked, pausing for 1-tap approval on sends/purchases. | Comet / Computer Mode exists, but burns credits fast and adds heavy UI bloat. |
| **Model pickers** | **Major pain point:** opaque routing ("how hard to think" slider vs model choice), silent rerouting, inconsistent controls across chats/Projects. | Simpler picker (Sonnet/Opus/etc.), though some models cost extra credits and all surfaces share one tight quota pool. | Simpler Flash/Pro/Deep Research selector, but Gemini Live silently downgrades to a faster Flash model even for paid Pro users. | Multi-model switching praised by power users, though undermined by credit surprises. |
| **Settings sprawl & feature bloat** | **High bloat:** bottom nav bar, Dots, Work/Codex split, buried New Chat (`…`), deep Settings → General → Intelligence paths. | **Lowest visual bloat:** calm, readable UI, though Artifacts/Projects/Connectors/Personal Widgets are growing quickly. | Moderate bloat on iOS (clean chat window, but fragmented across Gems, Extensions, Activity panel, and Workspace gating). | **Rising bloat:** intrusive News/Discover tab, shopping/finance/Comet browser surfaces crowding out minimal search. |
| **Share sheet** | Supported for sharing text/images/files into ChatGPT. | Supported via **"Ask Claude" App Intent** directly from the iOS Share menu. | Share extension supports photos, files, and webpage URLs into a prompt. | Supported for sharing URLs/text into search threads. |
| **Widgets** | Home Screen, Lock Screen, and Control Center quick-launch widgets (no Tasks widget). | Clean minimal Home Screen widget + **"Analyze Photo"** Control Center control + **Personal Widgets** (Dec 2026: custom interactive WidgetKit widgets built via natural language). | **6 Lock Screen / Control Center widgets** (type, Live, dictate, camera, Photos, Files); Home Screen widgets historically lagged. | Quick-launch Lock Screen / Home Screen widgets. |
| **Live Activities & Dynamic Island** | Dynamic Island support during active voice/sessions on Pro iPhones (third-party apps like AI Island & Nomo even popped up to fill the gap for usage/session Live Activities). | **No native Dynamic Island / Live Activities** reported for chats or agent runs. | **Strongest native Live Activity:** Gemini Live appears in both Dynamic Island and Lock Screen with playback/mic controls while using other apps. | Background voice continuity; no prominent Dynamic Island task-progress Live Activity. |
| **Siri & Shortcuts** | **Best Siri tie-in** (official Apple Intelligence Siri fallback) + Action Button + Shortcuts actions. Siri handoff still feels clunky/truncated. | **Strong App Intents:** "Ask Claude" works in Spotlight, Siri, Share Sheet, and composable multi-step Shortcuts. | **Weak Shortcuts:** old-school open-app actions (type/dictate/Live) with **no customizable parameters**; cannot run iOS device actions (alarms/SMS). | Action Button + Siri-like native EventKit/MapKit/MusicKit actions inside its own voice mode; limited by Apple's private Siri APIs. |
| **Speed & reliability** | Fast everyday replies, but ~1% of sampled reviews cite lag, freezes (e.g., model-selector bug), auth failures, and history loading caps. | Fast text streaming on good days, but iOS app draws sharp complaints for **"unknown errors," code-block freezes**, and desktop/mobile sync failures. | Very fast camera (~0.8s) and Live responses, but iOS users report duplicate new-chat creation bugs, photo-editing failures, and unreliable basic commands. | Fast cited web answers, though users report occasional dead citation links and UI regressions. |
| **Paywalls & usage limits** | Free/Go cap out fast; Plus ($20/mo) hits walls on Codex/Deep Research; steep jump to Pro ($100/$200/$500/mo). Paywall is the most negative store theme (67.6% negative). | **#1 complaint:** tight rolling 5-hour + weekly caps shared across chat, desktop, and Claude Code; steep jump from Pro ($20) to Max ($100) and Ultra ($200). | **Most generous free tier** (Live, camera, basic queries free); AI Pro $19.99/mo + Ultra tier. Background tasks still count against 5-hour/weekly compute caps. | **High backlash** in late 2026 over $20 Pro subscribers hitting extra credit paywalls and aggressive $200 Max upsells. |

---

## Deep Dive by App: Top Likes & Dislikes

### 1. ChatGPT (iPhone)

#### What Users Like

1. **Natural Voice Mode & Background Frontier Delegation**
   - Users consistently rank ChatGPT's voice interaction as the closest thing to a natural phone call, especially once GPT-Live added background delegation to frontier text models so voice sessions stopped feeling "stuck in the past."
   - [Tech WebX (May 2026)](https://techwebx.com/chatgpt-vs-claude-vs-gemini-which-mobile-ai-app-is-actually-worth-it/): *"Average response latency of 0.9 seconds on a strong LTE connection, and the voice genuinely handles interruptions, laughs, and tonal shifts. It feels like a phone call, not a voice command."*
   - [Hacker News — GPT-Live discussion (July 2026)](https://news.ycombinator.com/item?id=48834405): *"The best feature is that it can delegate questions out to GPT-5.5 in the background, so you're no longer restricted to a voice model that's several years behind the frontier."*

2. **Projects & All-in-One Multimodal Breadth**
   - Users value having one polished iOS app that handles chat, image generation, file analysis, voice, and dedicated Project spaces with shared instructions and files.
   - [WIRED (March 2025)](https://www.wired.com/story/how-to-use-chatgpt-projects/): *"It gives you the ability to put your discussions with ChatGPT in separate spaces, like folders in a filing cabinet, complete with uploaded documents, web searches, custom instructions, and whatever else you've added."*
   - [App Reviews Tech (October 2026)](https://www.app-reviews.tech/reviews/chatgpt/): *"ChatGPT is the AI assistant we’d hand to most people who want one app for chat, writing help, images, voice and light coding. The clients are polished, the tool set is the widest of the big assistants..."*

3. **Deep iOS Quick-Access (Action Button, Control Center, Lock Screen, Siri Fallback)**
   - iPhone users appreciate launching ChatGPT without hunting for an icon—via the Action Button, Control Center, Lock Screen, Dynamic Island, Shortcuts, or Apple Intelligence's Siri extension.
   - [Macworld (February 2026)](https://www.macworld.com/article/3026151/chatgpt-is-your-iphones-secret-superpower.html): *"On iOS and iPadOS, you can add ChatGPT controls to the Control Center and Lock Screen, letting you quickly initiate a new session from different parts of the system; on newer iPhones, you can also have the Action button launch a ChatGPT instance."*
   - [Apple Support — Use Siri with ChatGPT](https://support.apple.com/guide/iphone/use-siri-to-get-answers-from-chatgpt-iph0193a9d54/ios): *"With Apple Intelligence, Siri can tap into ChatGPT. After you set up the extension, Siri can use it to get the information you’re looking for."*

4. **Context-Aware Scheduled Tasks & Change-Only Monitoring**
   - When Scheduled Tasks work, users love that alerts carry live context (like weather or a fresh recipe) and stay quiet until something actually changes.
   - [Android Authority (June 2026)](https://www.androidauthority.com/chatgpt-scheduled-tasks-hands-on-3682039/): *"The smartest automation was the one that didn't notify me until something actually changed."*
   - [The Verge (February 2025)](https://www.theverge.com/openai/619352/chatgpt-tasks-operator-productivity): *"ChatGPT doesn’t just remind me to make overnight oats every third night — it offers me a new recipe I haven’t tried yet."*

#### What Users Dislike

1. **Interface Complexity, Feature Bloat & Disruptive Mobile Redesigns**
   - ChatGPT's biggest UX backlash centers on feature creep—layering Projects, Dots, Work/Codex modes, and a bottom navigation bar onto one app, while burying basic actions like "New chat" inside a `…` menu and removing the toggle to revert.
   - [Android Authority (December 2026)](https://www.androidauthority.com/chatgpt-mobile-redesign-user-complaints-3743460/): *"OpenAI removed the dedicated New chat button from the top-right corner and moved it into the three-dot menu... Those who rely on Projects to organize their conversations say their project-specific chats now also appear in their regular chat history, with no apparent way to exclude them."* (In their reader poll, 70% chose *"I hate it, and I've switched back to the old design."*)
   - [GeekerMag (December 2026)](https://geekermag.com/chatgpt-new-mobile-ui-issues-fixes/): *"Users on Reddit and the OpenAI Developer Community have complained about missing model selection controls, disappearing features, unexpected model switching, and unnecessary navigation steps."*
   - [SimilarLabs (February 2026)](https://similarlabs.com/blog/chatgpt-vs-claude-vs-gemini): *"Feature bloat is creeping in — new users can feel overwhelmed by the sheer number of options."*
   - [Hacker News — ChatGPT Work (July 2026)](https://news.ycombinator.com/item?id=48849059): *"Also, when you toggle btween ChatGPT Work and ChatGPT Codex, nothing changes. This is super confusing."*

2. **Opaque Model Pickers, Silent Rerouting & Settings Sprawl**
   - Switching models or reasoning effort has turned into a maze across the composer, `+` menu, and `Settings → General → Intelligence`, compounded by silent rerouting that breaks user trust.
   - [ProdApps — 8,813 ChatGPT Reviews Analysis (late 2026)](https://productivity-apps.com/apps/chatgpt/advisor): *"Reviewers describe the model ignoring explicit instructions, memory not being used even when told to, and being rerouted to another model after picking one."* Including a 1-star store review: *"Can no longer pick a model even with a paid subscription 🙄 😒 and get constantly rerouted to gpt5 over just using a single emoji,its ridiculous."*
   - [OpenAI Developer Community (January 2027)](https://community.openai.com/t/ios-bug-instant-is-inconsistently-available-across-existing-chats-and-restoring-it-can-freeze-the-app/1452683): *"I am experiencing inconsistent model and reasoning controls across existing regular ChatGPT conversations in different Projects on the same account... However, the app can then freeze."*
   - [Learn With Darin (May 2026)](https://learn.techwithdarin.com/compare/chatgpt-vs-claude-vs-gemini/): *"Model routing is opaque. The picker is now as much a 'how hard to think' dial as a model choice, and Free and Go get a smaller model than paid plans."*

3. **Disjointed Tasks, Leaky Memory & Missing Background Completion Alerts**
   - Tasks and Memory do not talk to each other, archiving appears to wipe working context, normal generations break if you leave the app, and long agent/Deep Research runs lack dependable completion notifications.
   - [The Verge (February 2025)](https://www.theverge.com/openai/619352/chatgpt-tasks-operator-productivity): *"Some things I added as tasks appear to have gone to ChatGPT’s memory feature instead, which has absolutely no connection whatsoever to the Tasks feature... It makes no sense."*
   - [OpenAI Developer Community (December 2026)](https://community.openai.com/t/customer-complaint-give-users-control-over-chatgpt-s-interface-and-make-it-easier-to-live-with/1450624): *"In my experience, when I archive a conversation, the AI seemingly forgets everything we’ve discussed."*
   - [Hacker News (April 2025)](https://news.ycombinator.com/item?id=43710864): *"It's maddening that you can't switch away from the app while it generates output."* (See also [TidyChats (November 2026)](https://tidychats.com/blog/chatgpt-notification-when-answer-ready) noting OpenAI's Deep Research and Agent help docs still omit completion notifications.)

4. **Surprise Paywalls, Upgrade Pressure & Steep Tier Jumps**
   - Paywall placement is the single most negative large theme in ChatGPT's store reviews, driven by unannounced caps and a 5x–25x price cliff from Plus ($20) to Pro ($100–$500/mo).
   - [ProdApps (late 2026)](https://productivity-apps.com/apps/chatgpt/advisor): *"The paywall theme is 108 mentions, 67.6% negative, 2.48★ average, the most negative of the large themes. Reviewers describe daily message and voice-mode limits arriving without warning..."* And a Dec 2026 1-star review: *"Restrictive usage limits, unnecessary changes and constant pressure to upgrade make the paid subscription poor value for money."*
   - [App Reviews Tech (October 2026)](https://www.app-reviews.tech/reviews/chatgpt/): *"Plus still hits usage walls on Codex, deep research and heavy agent days. Pro starts at $100 a month and climbs to $200 or $500."*

---

### 2. Claude (iPhone)

#### What Users Like

1. **Calm, Uncluttered Interface & Legible Typography**
   - Among all major AI apps, Claude earns the highest praise for restraint: clean typography, warm neutral palette, and an interface that stays out of the conversation's way.
   - [ProdApps (November 2026)](https://productivity-apps.com/apps/claude): *"Claude looks clean and simple. The app is easy to read and not cluttered, so you can focus on your chat."*
   - [ScreensDesign UI Breakdown](https://screensdesign.com/showcase/claude-by-anthropic): *"The interface is focused and uncluttered, prioritizing the conversation. The typography is legible, and there are minimal distracting UI elements."*
   - [App Breakdown #53 — YouTube (March 2026)](https://www.youtube.com/watch?v=7zb1UY141Es): *"It feels both light, clean, and friendly somehow... all these things matter a lot when you're speaking with an AI because directly or indirectly they're going to affect how you perceive the answers..."*

2. **Projects, Artifacts & Best-in-Class Writing / Long-Document Handling**
   - Users love Projects for keeping files, instructions, and threads together without losing the brief, alongside Artifacts for interactive previews and superior writing quality.
   - [App Reviews Tech (October 2026)](https://www.app-reviews.tech/reviews/claude/): *"Paste a report, attach a file, or drop reference material into a Project, and Claude keeps the thread without losing the brief."*
   - [Tech WebX (May 2026)](https://techwebx.com/chatgpt-vs-claude-vs-gemini-which-mobile-ai-app-is-actually-worth-it/): *"Claude writes like it read everything. ChatGPT writes like it wants to please you. Gemini writes like it’s being helpful at scale."*
   - [SimilarLabs (February 2026)](https://similarlabs.com/blog/chatgpt-vs-claude-vs-gemini): *"The Artifacts panel (for code, documents, and visualizations) is a standout feature that neither competitor has matched."*

3. **Native iOS App Intents, Share Menu & Custom Personal Widgets**
   - Anthropic earned strong praise from Apple power users for composable "Ask Claude" App Intents (Spotlight, Siri, Share Sheet, Shortcuts) and December 2026's natural-language **Personal Widgets** rendered natively in WidgetKit.
   - [MacStories (December 2026)](https://www.macstories.net/ios/a-closer-look-at-claudes-personal-widgets-for-ios/): *"The ability to create good-looking, functional, personal widgets with natural language is precisely what I wanted from my ideal 'widget design playground'."*
   - [Claude Help Center (December 2026)](https://support.claude.com/en/articles/10263469-use-claude-app-intents-shortcuts-and-widgets-on-ios): *"The 'Ask Claude' intent is a standalone feature that lets you interact with Claude directly from: Spotlight search, Siri, The Share menu, Any app that supports iOS intents."*

#### What Users Dislike

1. **Harsh Rolling 5-Hour & Weekly Usage Caps Shared Across Surfaces**
   - Usage limits are overwhelmingly Claude's #1 mobile complaint, pulling its trailing iOS App Store rating far below its lifetime average because chat, desktop, and Claude Code drain one shared pool—even on paid Pro ($20/mo).
   - [ProdApps — 10,707 Claude Reviews (November 2026)](https://productivity-apps.com/apps/claude): *"On iOS it holds 4.7 across 289,553 ratings, but the last 100 reviews there sit far lower at 3.12... Usage limits are still a top subject in recent reviews: a short session, a break, and you come back to find you are out of messages."*
   - [App Reviews Tech (October 2026)](https://www.app-reviews.tech/reviews/claude/): *"Pro caps are real, they reset on a rolling five-hour window with weekly limits on top, and chat, desktop and Claude Code share one pool. Hit them often and you are looking at Max at $100 or $200 a month."*
   - [Apple App Store iOS review](https://apps.apple.com/ie/app/claude-by-anthropic/id6473753684?platform=iphone&see-all=reviews): *"I sent one message in a reasonably long chat and my session was gone. Furthermore, my tokens were consumed by a script that Claude was trying to run that failed three times."*

2. **iOS App Stability Bugs, Sync Gaps & Fragile Mobile Agent Sessions**
   - Power users report frequent "unknown errors," freezes on code-heavy threads, desktop-to-iPhone sync failures, and a frustrating Claude Code Remote Control mobile experience where Stop doesn't stop and switching tabs disconnects the session.
   - [Hacker News (early 2026)](https://news.ycombinator.com/item?id=46523800): *"Claude’s iOS app ‘unknown errors’ constantly. I have to copy messages for fear of losing them."* / *"Also it completely freezes on my iPhone with sufficient code highlighting."*
   - [Hacker News — Claude Code Remote Control (early 2026)](https://news.ycombinator.com/item?id=47148454): *"You can't interrupt Claude (you press stop and he keeps going!)... It disconnects if you switch to other parts of Claude... Everytime you navigate away from Code you need to wait for your session to reappear."*
   - [Apple App Store iOS review](https://apps.apple.com/ie/app/claude-by-anthropic/id6473753684?platform=iphone&see-all=reviews): *"stuff I have on the desktop does not display on my mobile app."*

3. **Second-Class Voice Mode & Unreliable Dictation**
   - Voice and dictation lag significantly behind ChatGPT and Gemini, with noticeable latency, weak interruption handling, and lost spoken input.
   - [Tech WebX (May 2026)](https://techwebx.com/chatgpt-vs-claude-vs-gemini-which-mobile-ai-app-is-actually-worth-it/): *"Latency averages around 2.1 seconds, and it doesn’t handle mid-sentence interruptions well... Claude’s voice mode feels like it was added because it had to be, not because it was built from the ground up for that interaction style."*
   - [Apple App Store iOS review](https://apps.apple.com/ie/app/claude-by-anthropic/id6473753684?platform=iphone&see-all=reviews): *"The text to voice is so unreliable that after speaking for minutes- 9/10 times half the narration is lost. This never happens with ChatGPT."*

4. **Opaque Memory Behavior & Account/ID Lockouts**
   - Users report memory that is inconsistent—or worse, silently records refusals—alongside sudden age/ID verification lockouts even for paying customers.
   - [ProdApps (November 2026)](https://productivity-apps.com/apps/claude): *"people flagged as possibly under 18 get locked out until they pass an age check, others are asked for a government ID and selfie... Memory is on every plan now, though it doesn’t always use what it has stored."*
   - [Hacker News (December 2026)](https://news.ycombinator.com/item?id=51104148): *"It then saved a memory to make sure I didn’t try to get around its final determination against me by starting another chat, and as far as I can tell it’s not possible to remove the memory."*

---

### 3. Gemini (iPhone)

#### What Users Like

1. **Gemini Live, Fast Live Camera, Dynamic Island / Live Activities & CarPlay**
   - Gemini stands out on iPhone for live multimodal speed (pointing the camera at physical objects), native Dynamic Island + Lock Screen Live Activity controls during Live sessions, CarPlay support, and generous free-tier access.
   - [MacRumors (November 2024)](https://www.macrumors.com/2024/11/14/google-releases-gemini-ai-app-iphone/): *"When engaged in a conversation, Gemini Live appears in both the Dynamic Island and Lock Screen, letting you control your AI interactions without returning to the main app."* (See also [9to5Mac (November 2026)](https://9to5mac.com/guides/carplay/) on Gemini Live arriving on Apple CarPlay.)
   - [Tech WebX (May 2026)](https://techwebx.com/chatgpt-vs-claude-vs-gemini-which-mobile-ai-app-is-actually-worth-it/): *"Live camera response averages 0.8 seconds. Point at a restaurant menu, a math problem, a foreign language sign — Gemini answers before you’ve fully processed that you asked."*
   - [TrustMeBro — 235 Reddit Mentions of Gemini Live](https://www.trustmebro.reviews/p/gemini-live-1f353edf): *"The standout feature for many is the multimodal integration, where the AI uses the camera to guide users through complex physical tasks... Available on the free tier without the strict usage limits of competitors."*

2. **Background Multistep Errands Across Google Apps with Explicit Approval Gates**
   - Google's December 2026 background-task upgrade and Deep Research prove how compelling "brief it once and lock your phone" feels on mobile—especially when consequential writes pause for 1-tap approval.
   - [Android Police (December 2026)](https://www.androidpolice.com/gemini-live-background-tasks/): *"After the screen goes dark, Gemini keeps working on the request... With the screen locked, the phone stayed silent until the work was done... Gemini is designed to ask before it sends an email, edits a shared document, or updates a calendar invite."*
   - [TechRadar (February 2025)](https://www.techradar.com/computing/artificial-intelligence/google-gemini-adds-its-personal-ai-researcher-to-your-iphone-if-you-have-the-right-subscription): *"You don’t have to babysit it, though. Gemini will send you a notification when the work is done, and you can check your chat history later to review the results."*

3. **Rich Lock Screen / Control Center Widgets & Low-Friction Entry**
   - Six dedicated Lock Screen and Control Center controls let iPhone users jump directly into text, voice, Live, camera, Photos, or Files faster than Siri's multi-step handoff.
   - [MacStories (March 2025)](https://www.macstories.net/news/gemini-for-ios-gets-lock-screen-widgets-control-center-integration-basic-shortcuts-actions/): *"Gemini for iOS now offers a collection of Lock Screen widgets that also appear as controls in iOS 18’s Control Center... notably, Gemini now also has a share extension that lets you add the same media types – plus URLs from webpages – to a prompt from anywhere on iOS."*
   - [Digital Trends (March 2025)](https://www.digitaltrends.com/phones/google-gemini-app-update-iphone-siri-chatgpt-features-experience/): *"With the latest app update, I can access Gemini from the Lock Screen, and in a total of six formats through dedicated widgets... I directly land in the Gemini app, where the answer is already being compiled and read out to me."*

#### What Users Dislike

1. **No Project Folders & Impersonal, Memory-Less Gems**
   - Users trying to do ongoing work hit a wall: Gemini lacks true Project folders, Gem conversations get dumped into the main chat list, and custom Gems forget prior sessions entirely.
   - [Apple App Store iPad/iOS review (December 2025)](https://apps.apple.com/ua/app/google-gemini/id6477489729?platform=ipad&see-all=reviews): *"Add project folders like in OpenAI, for which you can set prompt instructions, and I’ll switch to Gemini. Yes, you have Gems, but responses from Gems are saved to the general list of dialogs, which is inconvenient. Also, the name 'Gem bots' is off-putting, because you perceive the answers as impersonal."*
   - [Google Gemini Apps Community (December 2025)](https://support.google.com/gemini/thread/395274261/custom-gems-have-no-memory?hl=en): *"when I go to start a new chat with said Gem.. it’s like the first time we’ve ever spoken. The custom stuff is still there, but there’s zero recall of any prior instances."*

2. **Silent Voice Dropouts, Context Loss & Live-vs-Pro Intelligence Gap**
   - iPhone reviewers complain that Gemini's voice mic stops listening silently after short pauses, threads accidentally spawn duplicate chats, and Live mode uses a noticeably weaker model without persistent memory.
   - [Apple App Store iOS review](https://apps.apple.com/ua/app/google-gemini/id6477489729?platform=iphone&see-all=reviews): *"Gemini stops listening if I pause for just 30-60 seconds... Even worse, sometimes it stops silently while I’m not looking at the screen, so I can keep talking without realizing that nothing is being recorded... Reliable memory and reliable voice input are much more important than adding more features."*
   - [TrustMeBro — Reddit synthesis](https://www.trustmebro.reviews/p/gemini-live-1f353edf): *"Recurring frustrations center on the perceived intelligence gap between the Live mode and the standard Pro models... Technical gripes include the lack of persistent memory, meaning it forgets names or preferences between sessions, and the absence of custom instructions."*

3. **Barebones iOS Shortcuts, Missing Device Actions & Account/Region Gating**
   - On iOS, Gemini's Shortcuts lack input/output parameters, it cannot trigger basic iPhone actions (alarms, SMS), and its best background agent features exclude Workspace/school accounts and major regions (EEA, UK, Switzerland).
   - [MacStories (March 2025)](https://www.macstories.net/news/gemini-for-ios-gets-lock-screen-widgets-control-center-integration-basic-shortcuts-actions/): *"The Shortcuts integration is a little less exciting since Google implemented old-school actions that do not support customizable parameters... I would have preferred to see the ability to pass text or images from Shortcuts directly to Gemini."*
   - [Android Police (December 2026)](https://www.androidpolice.com/gemini-live-background-tasks/): *"However, background tasks aren't available in the European Economic Area, the UK, Switzerland, and Nigeria. You need a personal Google account; it doesn't work with a business or school account."* (See also [Google Gemini App Store listing](https://apps.apple.com/us/app/google-gemini/id6477489729): *"does not currently support iOS device actions like setting alarms or sending SMS directly."*)

---

### 4. Perplexity (iPhone — Brief)

#### What Users Like

1. **Actionable Native iOS Voice Assistant (EventKit, MapKit, Mail, MusicKit) & Cited Speed**
   - Perplexity proved that any third-party iOS app can beat Siri at everyday phone tasks simply by wiring LLMs to standard Apple frameworks—even on older iPhones without Apple Intelligence—while keeping voice running in the background.
   - [MacStories (April 2025)](https://www.macstories.net/stories/what-siri-isnt-perplexitys-voice-assistant-and-the-potential-of-llms-integrated-with-ios/): *"Perplexity’s iOS voice assistant isn’t using any 'secret' tricks or hidden APIs: they’re simply integrating with existing frameworks and APIs that any third-party iOS developer can already work with. They’re leveraging EventKit... MapKit... Mail’s native compose sheet... MusicKit..."*
   - [The Verge (April 2025)](https://www.theverge.com/news/654946/perplexity-ai-mobile-assistant-ios-iphone): *"You can even navigate away from the app and continue to speak to Perplexity... unlike Apple Intelligence, Perplexity’s assistant can do these things on older devices, like my iPhone 13 mini."*

#### What Users Dislike

1. **Feature Bloat, Intrusive News/Product Push & Ruined Minimalism**
   - Users who originally chose Perplexity for focused, minimal research complain that the mobile UI has been crowded with News feeds, shopping/finance surfaces, and browser tools.
   - [Apple App Store iOS review](https://apps.apple.com/hu/app/perplexity-ai-search-chat/id1668000334?platform=iphone&see-all=reviews): *"I just can't get over the intrusive 'news' section in the upper right corner. This is completely against the minimalist design of the app."*
   - [Truvora (July 2026)](https://truvora.ai/reviews/perplexity): *"The UI has too much bloat now with Chrome Browser and other heavy tools taking up screen space."* (And a Dec 2026 App Store review via [Problems](https://problems.fru.dev/problems/perplexity-issues): *"Do not like the December GUI rebuild. News hidden, other services pushed in your face. Harder to get to projects by default."*)

2. **Bait-and-Switch Credit Paywalls & Workflow Regressions**
   - Paid Pro subscribers report sudden credit walls, aggressive $200 Max upsells, removed chat-history search, and Space instructions getting wiped during web search.
   - [Problems — Perplexity App Store reviews (December 2026)](https://problems.fru.dev/problems/perplexity-issues): *"You pay $20 a month and then all of a sudden it says oh you have to buy more credits if you want to keep using this."* / *"I used to be able to search through my own chat history in the app and they recently took that away..."*
   - [Truvora (July 2026)](https://truvora.ai/reviews/perplexity): *"Sudden limit cuts destroyed user trust. Pushing people to the $200 Max tier feels aggressive."* / *"Triggering a live web search inside a Space completely wipes your custom instructions out of the system memory."*

---

## Cross-App Patterns People Love

1. **Calm, conversation-first craft (Claude's superpower).** Users notice and trust restrained typography, generous spacing, and zero visual clutter—design directly shapes how intelligent and trustworthy an assistant feels on a phone screen.
2. **One-tap mobile entry from anywhere on iOS.** Lock Screen widgets, Control Center controls, Action Button bindings, Share Sheet extensions, and composable App Intents beat hunting for an app icon every time.
3. **"Brief once, lock the phone, get one clean result."** Background cloud execution (Gemini's Agent Compute Engine, Deep Research) paired with **change-only notifications** (ChatGPT's web monitoring) and **1-tap write approvals** is the mobile agent pattern users actually want.
4. **Native iOS framework actions without waiting for Apple.** Perplexity proved that wiring standard Apple APIs (EventKit, MapKit, Mail, MusicKit) turns a chatbot into an everyday iPhone utility on *any* iPhone, not just Apple Intelligence hardware.
5. **Scoped workspaces that remember the brief.** Users strongly prefer grouped spaces with shared files and rules (ChatGPT/Claude Projects) over flat, endless chat histories—provided they stay easy to reach and don't pollute the main list.
6. **Dynamic Island / Live Activities for live sessions.** Seeing an active voice session or background status on the Lock Screen and Dynamic Island lets people multitask without losing confidence that the assistant is still working.

---

## Cross-App Frustrations Blot Can Beat

1. **Interface bloat & "mode sprawl."** ChatGPT's bottom tabs, Dots, Work/Codex split, and buried New Chat—plus Perplexity's intrusive News/browser push—show how fast mobile assistants become exhausting when every new capability gets its own tab or mode.
2. **Model-picker anxiety & silent rerouting.** Users hate deciphering 6+ reasoning levels, buried intelligence menus, and discovering they were silently downgraded to a weaker model (ChatGPT's routing complaints, Gemini Live's Flash downgrade).
3. **Fragile mobile backgrounding & broken Stop buttons.** Switching apps killing normal generation (ChatGPT), switching tabs disconnecting remote sessions or ignoring Stop (Claude Code Remote Control), and missing completion alerts break the core mobile promise of multitasking.
4. **Disconnected silos (Tasks vs. Memory vs. Archive vs. Bots).** ChatGPT Tasks don't know about ChatGPT Memory; archiving forgets context; Gemini's Gems feel like impersonal bots with zero memory; Perplexity Spaces lose instructions on search.
5. **Silent voice/dictation failures.** Losing 3 minutes of dictation (Claude) or silently stopping recording after a pause while the user keeps talking (Gemini) destroys trust in hands-free mobile use.
6. **Surprise usage cliffs & hostile paywalls.** Rolling 5-hour caps with no clear reset indicator, failed tool loops burning user quota, and aggressive $100–$500 upsells dominate 1-star reviews across ChatGPT, Claude, and Perplexity—so much so that third-party apps (like *AI Island* and *Nomo*) exist solely to track limits in Live Activities.
7. **Lost drafts & lost scroll position.** "Unknown errors" forcing users to copy messages before sending (Claude) and messy navigation state on return make mobile feel brittle compared to native iOS messaging apps.

---

## Prioritized Recommendations for Blot (Simplicity First)

Blot's core advantage—articulated in [PRODUCT.md](../../PRODUCT.md) and [AGENTS.md](../../AGENTS.md)—is **one calm personal assistant across persistent channels, no bottom tabs, no setup wizard, and inline expandable work**. Every recommendation below delivers flagship capability *without* adding tabs, modes, or settings clutter.

| Priority | Recommendation | What It Beats | How to Keep It Simple in Blot |
| --- | --- | --- | --- |
| **P0** | **1. Nail indestructible mobile state: zero lost drafts, real Stop, and seamless app-switch recovery** | Claude's "unknown errors" & broken Stop; ChatGPT killing streams on app switch. | Persist every draft, scroll position, pending approval, and remote worker ID locally. Show real confirmed state (*Working / Needs you / Waiting for device / Stopping*), never fake spinners. A user should always be able to type, switch channels, lock the phone, and return without losing a character. |
| **P0** | **2. Keep one assistant & channels—never add bottom tabs, "bot" personas, or mode toggles** | ChatGPT's Dec 2026 bottom-bar/Dots/Work backlash; Gemini's impersonal "Gem bots"; Perplexity's News bloat. | Keep [PRODUCT.md](../../PRODUCT.md)'s sidebar-only channel switcher and full-width transcript. Let a channel hold its own responsibilities, files, remembered facts, and routines—revealed behind the **channel title**, never as extra tabs or separate apps. Keep **Saved workers** hidden until the user explicitly promotes one. |
| **P0** | **3. Hide model-picker sprawl behind transparent defaults + honest limit handling** | ChatGPT's opaque routing & buried 5-level reasoning sliders; Claude/Perplexity surprise quota walls. | Default to the best eligible model automatically with **no model picker on the main composer**. If the user hits a plan limit, pause cleanly, save unfinished work, show the reset time when known, and never silently downgrade or fall back to paid inference. |
| **P1** | **4. Unify Memory, Preferences, and Routines inline—with visible receipts and one-tap Undo** | ChatGPT's disconnected Tasks vs. Memory & archive amnesia; Claude's unremovable refusal memories; Gemini's memory-less Gems. | Keep corrections conversational (*"Keep this format in Studio · Just this time"*) and routines conversational (*"Do this every Friday. Only bother me if something changed"*). Store preferences, facts, and routines under the channel title with source links, inspect/forget controls, and **change-only notifications** by default. Archiving hides a channel from Recents without wiping its memory or silently killing routines. |
| **P1** | **5. Use Live Activities & Dynamic Island for active remote workers and pending approvals** | Missing completion alerts in ChatGPT Deep Research; needing to keep the app open to babysit agents; third-party limit trackers. | When a user leaves an active remote worker or locks their phone, surface a single compact **Live Activity / Dynamic Island** pill showing the active assignment state (e.g., *Checking Studio · 1 of 2* or *Needs you*) and deep-link straight to the inline card or 1-tap approval sheet. Keep lock-screen text privacy-safe by default. |
| **P1** | **6. Ship iOS-native quick entry: Share Extension (draft-only), Lock Screen/Control Center widgets, Action Button & composable App Intents** | Gemini's parameter-less Shortcuts; Siri's clunky truncated handoffs; friction of finding an app icon. | Follow Claude's composable `Ask Blot` App Intent model (Spotlight, Siri, Shortcuts with text/file input) and Gemini's Lock Screen/Control Center quick triggers. Make the **Share Extension** open an editable draft in the chosen channel—never auto-dispatching—matching [PRODUCT.md](../../PRODUCT.md). |
| **P2** | **7. Wire native Apple frameworks (EventKit, MapKit, Mail) before chasing dozens of cloud connectors** | Gemini's inability to do iOS device actions; slow cloud-only setup checklists. | Follow Perplexity's proven playbook—and [AGENTS.md](../../AGENTS.md)'s *"Prefer Apple frameworks for native capabilities"*—so Blot can read/create Reminders and Calendar events, preview Maps, and prefill Mail natively on *any* iPhone with explicit per-action consent and zero server infrastructure. |
| **P2** | **8. Treat dictation and live voice as two distinct, rock-solid flows** | Claude losing 9/10 long dictations; Gemini silently stopping recording after a pause; ChatGPT's overly chummy voice personas. | Separate **reliable dictation into editable composer text** (preserved locally if interrupted, with clear active/paused audio feedback) from **hands-free live voice** that delegates heavy work to the same channel workers rather than a dumber side-model. Keep tone calm and concise by default. |
| **P2** | **9. Turn inline assignment cards into calm "Since you left" digests & 1-tap approval receipts** | Noisy per-step notifications; ambiguous write approvals; losing track of what finished while away. | Bundle related background completions into one quiet channel update and a concise **Since you left** summary on return. Prioritize **Needs you** decisions above unread results in the sidebar (no separate Inbox tab), and turn every approved/declined write into a permanent inline receipt with exact destination, account, and diff. |
| **P3** | **10. Keep Settings flat and progressive—reveal power only when earned** | ChatGPT's multi-layer `Settings → General → Intelligence` sprawl; onboarding connection checklists. | Keep onboarding to sign-in + immediate chat. Introduce Connections inline only when a task asks for them (*"Connect GitHub · Later"*). Keep channel-scoped preferences under the channel title so global Settings stays a single short screen (Account, Connections, Privacy/Sync, Notifications). |
