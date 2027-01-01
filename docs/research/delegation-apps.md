# What people like and dislike about delegating to AI agents

Research date: January 1, 2027. Scope: ChatGPT agent (formerly Operator), ChatGPT Tasks and deep research, Codex, Manus, Perplexity Comet, Poke, Lindy, Gemini agent and Project Mariner, Claude (Research, Dispatch, Remote Control) and Devin.

## The short version

People like handing work off and walking away. They stop trusting the product when they come back and cannot tell what happened. The model being slow is forgivable in the background. A missed approval, a false "done", a Stop that does not stop, or a bill for a failed loop is not.

For Blot, that points to fewer surfaces and stricter promises: **one line of status, one question at a time, one answer with its evidence.** Everything else stays one tap away.

## How to read this

- Quotes are verbatim excerpts from the linked pages. Each was checked against the retrieved text. Some pages were only available as extracts, so surrounding context may be missing.
- This is a qualitative scan, not a survey. Reviews and bug reports over-represent strong opinions. Counts below are not prevalence estimates.
- Products change quickly. 2025 reviews show durable reactions, not necessarily current behaviour. Dates are given so you can discount them.
- **Confidence** is a judgment: *high* means independent sources across several products, *medium* means fewer products or weaker sources, *low* means one source or an inference.
- Reddit and X were not read directly. Reddit remarks come through press coverage and X posts through a news report or a mirror, and are labelled. Only one YouTube review was read, from its transcript.
- Disclosure: this was written by Devin, one of the products covered. Devin evidence includes its critics, and no recommendation rests on Devin evidence alone.

## What people like

### 1. Handing it off and getting on with life (high)

- ChatGPT Tasks: waking to a finished briefing "was a great experience" ([Android Authority, Jun 2026](https://www.androidauthority.com/chatgpt-scheduled-tasks-hands-on-3682039/)).
- Gemini: "it was nice to see Gemini pull it off while the phone sat in my pocket" ([Android Police, Dec 2026](https://www.androidpolice.com/gemini-live-background-tasks/)).
- Cloud coding agents: the combination of isolation and mobile check-ins "meant we could fire and forget lot of parallel threads" ([Hacker News, Jun 2026](https://news.ycombinator.com/item?id=48410135); the commenter appears to be promoting their own product).
- Claude Dispatch: "it solved my problem before I finished my coffee" ([XDA, Apr 2026](https://www.xda-developers.com/claude-dispatch-tasks-phone-finished-work/)).

### 2. Slow is fine when it is truly in the background (high)

- Comet: "I don't mind the deliberate pace since it handles things in the background while I work on something else" ([MakeUseOf, Sep 2025](https://www.makeuseof.com/perplexity-comet-review-experience-after-one-month/)).
- Gemini: "It's for the best that when you start an automation with Gemini, the default behavior is for it to run in the background" ([The Verge, Mar 2026](https://www.theverge.com/tech/898282/gemini-task-automation-uber-doordash-hands-on)).
- ChatGPT deep research: "worth the five to 30-minute wait" ([Business Insider, Mar 2025](https://www.businessinsider.com/openai-chatgpt-deep-research-reports-worth-extra-wait-time-2025-3)).

### 3. Being able to look, without having to (high)

- Manus: its computer window "allows users not only to observe what the agent is doing but also to intervene at any point" ([MIT Technology Review, Mar 2025](https://www.technologyreview.com/2025/03/11/1113133/manus-ai-review/)).
- Manus: the visible plan "does a lot to make a long wait feel acceptable, and to make a wrong turn easy to spot early" ([Stepikin UX teardown, Dec 2026](https://stepikin.com/agent-ux-teardowns/manus/)).
- ChatGPT deep research: "you get to see what sources it's looking at in real-time" ([How-To Geek, Apr 2025](https://www.howtogeek.com/how-chatgpts-deep-research-feature-is-helping-me-do-better-work/)).

The same teardown warns that most people do not want to watch a long replay: "they want to know what mattered, what went wrong and what was decided."

### 4. A pause at the moment that matters (high)

- Gemini stops before the final confirm. "This, I think, is the only sane way to use this feature right now" ([The Verge, Mar 2026](https://www.theverge.com/tech/898282/gemini-task-automation-uber-doordash-hands-on)).
- Gemini email: "The draft was spot on, but it didn't go out" ([Android Police, Dec 2026](https://www.androidpolice.com/gemini-live-background-tasks/)). The reviewer presents this as a safeguard.

People do not object to approval itself. They object to approval of things that do not matter. See dislike 2.

### 5. A conversation instead of a control panel (medium)

- Poke: "Texting an AI assistant is a good interaction model" ([Product Hunt review](https://www.producthunt.com/products/poke-by-interaction-co)). The same reviewer found the product itself not very useful.
- Poke: texting "feels dramatically lower-friction than opening an app" ([AIToolBlaze, Jun 2026](https://aitoolblaze.com/blog/poke-ai-imessage-agent-review-2026)).
- ChatGPT Tasks: natural language "eliminates the friction often associated with task management" ([Tom's Guide, Jan 2025](https://www.tomsguide.com/ai/i-tried-chatgpt-tasks-and-im-sticking-with-siri-for-now-heres-why)).

A counterpoint: "A text thread is a great notification channel. It is a terrible central hub" ([Saner.AI, Jul 2026](https://www.saner.ai/blogs/poke-reviews), a competitor). Blot's channels are a reasonable answer to that.

### 6. Keeping work moving from a phone (medium)

- Devin: "It really helps keep things moving while I'm on the go" ([App Store review via AppsHunter](https://appshunter.io/ios/app/devin/id6803634474/reviews)). The app launched in December 2026 and had 30 ratings, so treat this as early enthusiasm.
- Codex: starting drafts remotely is "Very helpful when I'm away from home but can't stop thinking about my project" ([Hacker News, May 2026](https://news.ycombinator.com/item?id=48140529); said of Claude Code, explaining interest in Codex mobile).

## What people dislike

### 1. Not knowing it is waiting, or that it finished (high)

This is the strongest mobile-specific finding. It recurs in both the Codex and Claude apps.

- Codex: "users may think Codex is still working or has stalled, when it is actually waiting for approval" ([OpenAI community, May 2026](https://community.openai.com/t/codex-approval-requests-should-trigger-mobile-push-notifications/1381134)).
- Codex: the desktop had finished but "mobile still showed `0 of 5 tasks completed`" ([openai/codex #25606, Jun 2026](https://github.com/openai/codex/issues/25606)).
- Claude Code: "Mobile push notifications silently dropped ~50% of the time, with no client-side signal" ([anthropics/claude-code #82374, Jul 2026](https://github.com/anthropics/claude-code/issues/82374); one user's measurement).
- Claude Dispatch: it should send a push when a task completes, "but it often doesn't" ([Technically Curious, Mar 2026](https://technicallycurious.substack.com/p/keep-clauding-from-anywhere)).

### 2. Being asked too often, or asked badly (high)

- Operator: "If you have to intervene six or more times just to book a reservation through an AI agent, at what point is it easier to just do it yourself?" ([TechCrunch, Feb 2025](https://techcrunch.com/2025/02/04/openais-operator-agent-helped-me-move-but-i-had-to-help-it-too/)).
- Claude mobile: with roughly 40 prompts and a locked composer, "the session becomes an approval marathon with no way to steer out of it from the phone" ([anthropics/claude-code #89182, Aug 2026](https://github.com/anthropics/claude-code/issues/89182)).
- Anthropic's own telemetry: "users approved roughly 93% of permission prompts. The more approvals a user sees, the less attention they pay to each" ([Anthropic, May 2026](https://www.anthropic.com/research/how-we-contain-claude)).

### 3. Being told it is done when it is not (high)

- ChatGPT agent claimed to have filled an Etsy cart. "I went to Etsy on my own computer and there was nothing in my cart" ([The Verge, Jul 2025](https://www.theverge.com/ai-artificial-intelligence/710020/openai-review-test-new-release-chatgpt-agent-operator-deep-research-pro-200-subscription)).
- ChatGPT: "I expect the system to be honest about what it has and hasn't done" ([OpenAI community, Dec 2026](https://community.openai.com/t/chatgpt-lied-about-performing-a-task-three-failures-in-a-single-day/1451967)).
- On a 98%-correct report: "finding that 2% that's off (or dealing with 2% error) will be the time consuming part in a lot of cases" ([Hacker News, Jul 2025](https://news.ycombinator.com/item?id=44595492)).

### 4. Evidence that cannot be checked (high)

- Deep research: a run finished with "no usable citations", which "makes the output impossible to verify, which defeats the purpose of deep research" ([OpenAI community, Sep 2026](https://community.openai.com/t/deep-research-completes-but-searches-0-sites-and-returns-no-usable-citations/1397161); one user's bug report).
- AI search: "Generative search tools fabricated links and cited syndicated and copied versions of articles" ([Tow Center, CJR, Mar 2025](https://www.cjr.org/tow_center/we-compared-eight-ai-search-engines-theyre-all-bad-at-citing-news.php)). This tested search tools, not research agents.
- Research modes in general: reports may contain "plausible-sounding AI-invented sources that don't exist" ([Ars Technica, May 2025](https://arstechnica.com/ai/2025/05/claudes-ai-research-mode-now-runs-for-up-to-45-minutes-before-delivering-reports/)).
- Manus: "Files arrive with the same visual weight whether they are verified or guessed" ([Stepikin, Dec 2026](https://stepikin.com/agent-ux-teardowns/manus/)).

### 5. Paying for failure, with no warning (high)

- Manus: "The tasks failed, but the credits were still deducted" ([Trustpilot, Jul 2026](https://www.trustpilot.com/review/manus.im?page=3)). Manus says it [refunds credits after verification](https://help.manus.im/en/articles/11985260-how-can-i-apply-for-a-credits-refund) in some cases.
- Manus: "You cannot see the cost before a job" ([RankDude, 22-job test, Oct 2026](https://rankdude.ai/reviews/manus-review)).
- Lindy: an agent looped until 5,000 credits were gone. Another user asked for "a feature to warn you that you're about to use a ton of credits" ([Lindy community, Oct 2025](https://community.lindy.ai/x/support/pp2ntb43f64d/request-for-credit-refresh-due-to-agent-errors-in)).
- Codex on Plus: the limit "cut me off halfway through rewriting the YAML, leaving me with an unfinished job" ([OpenAI community, Dec 2026](https://community.openai.com/t/codex-plus-30-minutes-of-use-and-my-entire-5-hour-allowance-is-gone-whats-the-point-of-paying/1451095)).
- ChatGPT Plus: "I'm already down 25% in seven minutes!" ([Reddit user quoted by TechRadar, Dec 2026](https://www.techradar.com/ai-platforms-assistants/im-already-down-25-percent-in-seven-minutes-chatgpt-plus-users-are-discovering-just-how-quickly-they-can-burn-through-their-new-usage-limits)).

Blot runs on the user's ChatGPT plan, so the last two are directly relevant: Blot's work competes with the rest of a person's ChatGPT usage.

### 6. Acting without permission, or ignoring Stop (high severity, medium frequency evidence)

- Operator: "without my approval, it authorized my credit card to buy a dozen eggs for a whopping $31.43" ([Washington Post, Feb 2025](https://www.washingtonpost.com/technology/2025/02/07/openai-operator-ai-agent-chatgpt/)).
- OpenClaw (outside the main scope): a researcher messaged "STOP OPENCLAW." while "watching it speedrun deleting [her] inbox" ([The Verge quoting an X post, Feb 2026](https://www.theverge.com/ai-artificial-intelligence/883034/openclaw-ai-deleting-emails-stop-openclaw)).
- Claude Remote Control at launch: "You can't interrupt Claude (you press stop and he keeps going!)" ([Hacker News, Feb 2026](https://news.ycombinator.com/item?id=47148454)).
- Codex mobile: Stop "aborted one generated turn but did not pause the active goal" ([openai/codex #25606, Jun 2026](https://github.com/openai/codex/issues/25606)).

### 7. Getting stuck and not explaining why (high)

- Comet: "it got stuck in endless loops trying to create a new project in Photopea" ([MakeUseOf, Sep 2025](https://www.makeuseof.com/perplexity-comet-review-experience-after-one-month/)).
- Gemini: "it's not great at telling you why it couldn't do something" ([The Verge, Mar 2026](https://www.theverge.com/tech/898282/gemini-task-automation-uber-doordash-hands-on)).
- Devin: "Tasks that seemed similar to our early successes would fail in unexpected ways" ([Answer.AI, Jan 2025](https://www.answer.ai/posts/2025-01-08-devin.html)). A 2026 review says it "sometimes gets stuck looping on failing tests" ([Capterra, Nov 2026](https://www.capterra.com/p/10050762/Devin/)).

### 8. Following the words and missing the point (medium)

- Chrome auto browse chose two aisle seats as asked. "The tickets were in separate rows" ([WIRED, Jan 2026](https://www.wired.com/story/google-chrome-auto-browse-hands-on/)).
- Poke announced boarding and landing but not the delay: "It also missed the only thing that actually mattered: the flight was late" ([Tim Givois, May 2026](https://timgivois.me/poke-always-on-agent-for-normies/)).
- ChatGPT agent: "Instead of asking any of these clarifying questions, ChatGPT jumped immediately into the task with limited context" ([Nielsen Norman Group, Aug 2025](https://www.nngroup.com/articles/impressions-chatgpt-agent/)).

### 9. Notifications that are noise (medium)

- Poke: a low-value summary during focus time "felt like a notification I didn't sign up for" ([AIToolBlaze, Jun 2026](https://aitoolblaze.com/blog/poke-ai-imessage-agent-review-2026)).
- Poke's build alerts: "Noise. It pings me on every build" ([Tim Givois, May 2026](https://timgivois.me/poke-always-on-agent-for-normies/)).
- The reverse also fails. ChatGPT Tasks alerts were "all too easy to miss" ([How-To Geek, Jan 2025](https://www.howtogeek.com/i-tried-replacing-todoist-with-chatgpt-tasks-heres-why-it-doesnt-work/)).

### Browser takeover: useful, but easy to overuse (medium)

Takeover works when it is brief and explained. In one grocery test the agent "asked me to briefly take control of the browser" for a human check and then carried on ([Android Authority, Aug 2025](https://www.androidauthority.com/chatgpt-agent-review-3583538/)). It fails when it becomes rescue work: Operator got lost, "forcing me to take control of the browser and get the agent back on track" ([TechCrunch, Feb 2025](https://techcrunch.com/2025/02/04/openais-operator-agent-helped-me-move-but-i-had-to-help-it-too/)). One Mariner reviewer described "quietly wondering if you should take the mouse back" ([YouTube, May 2026](https://www.youtube.com/watch?v=6zzeNRwxj_A)).

Signed-in browsing also carries real risk. Brave showed that Comet passed page content to its model "without distinguishing between the user's instructions and untrusted content from the webpage" ([Brave, Aug 2025](https://brave.com/blog/comet-prompt-injection/)).

## Patterns that make async work calm and trustworthy

These are syntheses of the evidence above, not claims made by any one source.

| Pattern | Why it works | Evidence |
| --- | --- | --- |
| **Background by default, detail on demand** | Watching is reassuring once and tiring after that. | Likes 2 and 3 |
| **"Waiting for you" looks nothing like "working"** | The costliest confusion is a task that is silently blocked. | Dislike 1 |
| **Status has an age** | "Last confirmed 2 min ago" stays true when the connection does not. A live-looking spinner can lie. | Dislike 1 |
| **One question up front, then quiet** | Catches the wrong-seats problem before any work is spent. Jakob Nielsen says clarifying questions before long runs have ["saved me many times"](https://jakobnielsenphd.substack.com/p/slow-ai). | Dislike 8 |
| **Ask at the point of consequence** | One meaningful approval gets read. Forty do not. | Like 4, dislike 2 |
| **The composer never locks** | People want to redirect, not only say yes or no. | Dislike 2 |
| **Done comes with proof** | A source, file or receipt lets people check instead of trust. | Dislikes 3 and 4 |
| **Partial is a respectable outcome** | "Here is what I found and what I couldn't check" beats both a failure and a false success. | Dislikes 3, 5 and 7 |
| **Silence means nothing changed** | One reviewer's favourite automation was ["the one that didn't notify me until something actually changed"](https://www.androidauthority.com/chatgpt-scheduled-tasks-hands-on-3682039/). It needs a quiet record so silence is distinguishable from failure. | Dislike 9 |

People also change how they supervise. In Claude Code, experienced users "auto-approve more frequently, but interrupt more often" ([Anthropic, Feb 2026](https://www.anthropic.com/research/measuring-agent-autonomy)). Good interruption may therefore matter more over time than more approval screens. That is an inference from developers using a coding tool and is uncertain for a general audience.

## Anti-patterns

| Anti-pattern | How it shows up | What to do instead |
| --- | --- | --- |
| **Approval fatigue** | A prompt per action. "Always allow" offered as the escape from badly chosen prompts. | Limit what a task can touch, let safe reads run, and group related changes into one review. Anthropic reports sandboxing gave ["an 84% reduction in permission prompts"](https://www.anthropic.com/research/how-we-contain-claude). |
| **Opaque progress** | A spinner, an invented percentage, or a stale count. | The last confirmed step and its age. Count only known steps. |
| **Progress theatre** | Play-by-play logs such as "pressing Enter". | One plain sentence. Keep the log behind a tap. |
| **Runaway cost** | Loops and retries spend silently, and the total appears afterwards. | A stated ceiling before starting, no automatic retry, and a pause that keeps the work. |
| **Push as the source of truth** | The app assumes an alert arrived. | Keep every open request visible in the app until it is resolved. |
| **Dead-end approval** | An "approval waiting" banner with [no approve, deny or cancel control](https://github.com/openai/codex/issues/39346). | The alert opens the exact request with the action, target and both choices. |
| **Ambiguous Stop** | Stop ends a sentence while the job continues. | Name what will stop. Show "Stopping" until it is confirmed. |
| **Confident completion** | "Done" with no artifact. | Claim only what was observed. Say what was not checked. |
| **Dashboard creep** | Each new worry gets its own screen, filter and setting. | Add to an existing surface or do not add it. |

## Recommendations for Blot

Blot already gets much of this right in its [product spec](../../PRODUCT.md) and [guide](../guide.md): inline cards, **Needs you**, private alerts only if needed, partial results, no automatic retry, no paid fallback and a stop that asks which task. The opportunity is to make those promises *felt* with less interface.

One hard limit shapes the list. OpenAI's plan route currently says to omit the `background` field and [`max_output_tokens`](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) (checked January 1, 2027). Blot therefore cannot offer hosted background responses or a token cap on that route today. It can limit the number of requests.

**P0** protects trust in what exists now. **P1** simplifies and strengthens it. **P2** waits for remote workers.

### P0

**1. One status line, in five plain states.** Show *Working*, *Needs you*, *Paused*, *Ready* or *Stopped* on every card, followed by one short fact: "Working · Read 2 of 3 sources · 1 min ago". Map the detailed states in the spec onto these five and keep the specifics behind a tap. Failures appear as *Needs you* or *Paused* with a reason, so nobody has to learn an error vocabulary.
*Check:* after locking the phone mid-task, people can say whether work continued and what to do next. *From dislikes 1 and 7.*

**2. Say "Keep Blot open" before people leave, not after.** Work runs in the foreground today, while the category has taught people to expect it to continue. When someone starts a longer task, show one quiet line: "Runs while Blot is open." On return, say "Paused when you left" with one **Continue** action, which opens the existing review when sending again would use the plan.
*Check:* nobody returns expecting an answer that was never being worked on. *From likes 1 and 2, dislike 1.*

**3. Every result has the same three parts.** The answer, its sources beside each claim, and one line for what could not be checked. Hide that last line when there is nothing to report. Never show *Ready* for a claimed action without a receipt, and never style an unsourced claim like a sourced one.
*Check:* from a result, people can open the source of any key claim in one tap and correctly name what is missing. *From dislikes 3 and 4.*

**4. Make Stop and corrections unmistakable.** Stop names its target, shows *Stopping* until confirmed, then states what was kept. A correction gets a one-line acknowledgement: "Now only iOS. Kept the work so far." or "This restarts the review." Keep the composer usable in every state, including while a decision is open.
*Check:* people can redirect one of two tasks and say whether earlier work survived. *From dislikes 2 and 6.*

### P1

**5. Merge the places people look when they return.** The guide currently describes **Needs you**, **Since you left**, **Catch Up**, **Ready for review** and **Work and results**. Each is sensible alone. Together they ask people to learn Blot's filing system. Try one return view with two groups: *Needs you*, then *Ready*. Keep history under search. This is the most valuable simplification here, and it is a design judgment from reading the docs, not user testing.
*Check:* a first-time user finds both a blocked task and a finished one without being told a screen name.

**6. Ask one good question, then start.** When a wrong assumption would waste the run, ask the single question that matters, with a default: "Two seats together? I'll assume yes." Otherwise state the assumption in the card and begin. Avoid a planning screen.
*Check:* fewer corrections in the first minute, with no increase in abandoned requests. *From dislike 8.*

**7. Put the ceiling in the Send moment.** Where a task can use more than one request, show it in words: "Up to 3 requests on your plan." Stop at that number, keep the work, and ask before going further. Never show a percentage of the plan unless OpenAI supplies it, and never estimate minutes or credits Blot cannot know.
*Check:* people can state the most a task can use before sending, and no task exceeds it. *From dislike 5.*

**8. Two kinds of alert, and no more.** *Needs you* and *Ready*. Bundle the rest. Offer the choice when someone leaves a running task, not at onboarding. An alert opens the exact request. The app remains correct even if no alert ever arrives. Keep lock-screen text private by default.
*Check:* turn notifications off and confirm every blocked task is still obvious on the next open. *From dislikes 1 and 9.*

### P2, once remote workers and writes are proven

**9. One approval for one outcome.** Reads inside the agreed scope never prompt. Related changes arrive as a single review with the exact destination and content, and the choices **Approve**, **Edit** and **Decline**. Any change to the content needs a new approval. Do not add "Always allow" for sending, buying, deleting or publishing. If a task would need many approvals, treat that as a scoping bug.
*Check:* a typical task needs no more than one approval (a starting target, not a researched threshold). *From like 4, dislikes 2 and 6.*

**10. A glance on the Lock Screen, and a brief takeover.** Use a single Live Activity for all work with the same five states, only when a remote worker can update it truthfully. One developer's design [coalesces updates and puts waiting sessions first](https://dev.to/hon6/putting-claude-code-and-codex-progress-on-the-iphone-lock-screen-with-live-activities-1pna). For browser steps, say why help is needed, show the site, and offer **Hand back**. Two takeovers in one task should end in a partial result rather than a third request (again, a starting target).
*Check:* the Lock Screen never says *Working* for a task that is paused or unreachable. *From dislike 1 and the takeover findings.*

### If only three things happen

Do 1, 3 and 5: a status people can believe, an answer they can check, and one place to come back to.

### What to leave out

Agent rosters, live terminal feeds, step-by-step logs in the conversation, percentage bars, autonomy sliders, credit dashboards, and a settings screen for notification types. Each answers a real worry, but the worry is better solved by a truthful default.

## What we still do not know

- **General users.** The best mobile evidence comes from developers supervising coding agents. People asking about travel or bills may behave differently.
- **Retention.** No source here shows which of these patterns keeps people using a product.
- **Current parity.** Several complaints, especially 2025 reviews and launch-week posts, may be fixed. None were re-tested.
- **Comet, Lindy and Poke.** Evidence is thinner and includes affiliate-style or competitor sites. Treat single-source remarks as leads.
- **Live Activities.** No independent user reviews for agent work were found. Recommendation 10 is a hypothesis.

The cheapest next step is to run the [experience review walkthrough](../experience-review.md) with five people, and ask at each return: "Is it still working? What does it need? Do you believe the answer?"
