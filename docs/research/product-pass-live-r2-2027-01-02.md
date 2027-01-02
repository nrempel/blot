# Blot as a personal assistant — live round two, 2027-01-02

**Simulator only.** Same signed-in iOS 27 Simulator, Xcode 26.6, `1283758d`. Release for hosted tasks; also tested Debug for chat after stalls. Sign-in survived reinstall. Not evidence of physical iPhone performance or notification delivery. [Round one](product-pass-live-2027-01-02.md).

## Verdict

I could leave Blot and come back to an answer. I couldn't leave it a standing order. And when I tried to tell it about a food restriction mid-plan, I could type it but not send it. These matter more than adding another integration.

## Ranked findings

### P0 · Schedule creation fails after the person has done everything right

[Completed task](product-pass-live-r2/result.jpg) → [Do this every…](product-pass-live-r2/repeat.jpg) → [refusal](product-pass-live-r2/refusal.jpg). I typed a title check, ran Use a computer, got the correct Example Domain title, then tapped the **new** card with an empty composer. It worked: unlike starting from Add, no second draft needed. The earlier empty-draft finding does not apply here.

* **Repeat this request** is reassuring. Keep the actual request visible. Merge Time, Repeat and the duplicate summary into **Every day at 9:00 AM · Edit** with local time zone and next date.
* **What happens** buries the decision below four paragraphs. Put **Runs on OpenAI even when Blot is closed. Your API account pays per run.** above **Stop requested at about $5 per run, not guaranteed. Up to 3 runs a day. Cost may be unavailable.** Link the project budget control. Keep site permission explicit: **Read only. New sites wait for your OK.**
* The alert paragraph promises changes or requests for help, subject to channel settings, quiet hours and delayed checks. It also says starting may turn on notifications. Show the effective setting before confirmation: **Notify me: Changes and requests for help · Edit** and **Alerts may be late. Check this chat for each dated result.** Don't silently override an explicit choice.
* **Start** is offscreen. Pin **Schedule daily · paid**. After **Starting…**, the sheet stayed open with `unknown_parameter` in a faint footer below the button. Another attempt during lag surfaced “That result can’t be repeated. Run it once more first.” Don't suggest buying another run for a configuration error. Fix the request contract without dropping the spend limit; show **Not scheduled. OpenAI rejected the settings. No job was created.** above the button, details collapsed.

OpenAI listed **zero automations**. No schedule existed to run or delete. Run now, dated hosted receipt, actual alert copy and tap destination **not verified**. The setup text above is not an observed alert.

### P0 · A correction typed during work looks sent only in my head

[Add](product-pass-live-r2/add.jpg) → [two workers](product-pass-live-r2/workers.jpg) → [one stopped](product-pass-live-r2/stopped.jpg) → [thread](product-pass-live-r2/thread.jpg) → [redirect](product-pass-live-r2/redirect.jpg) → [evidence](product-pass-live-r2/evidence.jpg).

I opted into **Add independent review** for a picnic: food, games and a wet-weather alternative. Two requests, not automatic decomposition. Both began planning the same party. The review even assumed ages. Label it **Check my plan · second opinion** and ask the reviewer for omissions only. Keep the proposed quantities, cooler and allergy checks; collapse the packing list.

The composer held a nut restriction but offered only Stop (round one, now reproduced with two workers). Keep **Send** beside a draft and Stop on each worker. Pin the worker rows above expanding answers; they moved under my finger. Stopping just the reviewer worked but produced “Couldn't check”. Use **Stopped by you · partial answer kept**. I opened Main answer during work, typed a narrower instruction and saw the original reach Ready before the follow-up ran. It returned exactly five words about diced watermelon. This proves targeted follow-up, **not** an in-flight rewrite. How this was made exposed model, effort and time, not a source for the picnic advice.

### P0 · The biggest wait comes before Blot acknowledges Send

[Money, home and health](product-pass-live-r2/personal.jpg) · [Trip and family](product-pass-live-r2/family.jpg). Five fictional, deliberately short follow-ups in the same Main answer thread on the ChatGPT plan, Debug, high effort shown in evidence. Wall time from tapping Send to the first sampled visible answer text, not a network benchmark. Frames roughly 1.4 s apart; rounded up to the nearest second of observation. Not five cold starts.

| Task | First words by | What I would actually use |
| --- | ---: | --- |
| Split an $84 bill three ways with 15% tip | 20 s | $32.20 each. Correct, number first, one line. Keep the arithmetic in evidence. |
| Fridge odor | 17 s | One practical sentence: discard spoiled food, wash, then baking soda. No shopping list. |
| Stiff shoulders at a desk | 19 s | Gentle cross-body stretch, 20 seconds per side. Calm, no diagnosis. Add “stop if it hurts.” |
| Indoor Lisbon outing | 17 s | Oceanário plus animals the kids might like. Cut “fantastic”; offer directions, not unverified hours. |
| Quiet game for twins in the car | 17 s | Silent copying game and a turn swap. Warm, short, playable immediately if they can see each other. |

The draft often looked untouched for 13–14 seconds. I nearly sent twice. Working appeared around 14–15 seconds, then the answers came quickly. Blot intermittently consumed a full CPU core; samples concentrated in SwiftUI layout and AttributeGraph. Stalls also affected Release and persisted after restarting the Simulator. This does **not** isolate the cause or predict device latency. Move the message into the transcript immediately, acknowledge with **Sending…**, guard duplicate taps and keep typing responsive. The short answers sound like an assistant; **Ready · Finding available** sounds like an audit. Use **Answered** for ordinary chat.

### P0 · “Only bother me if something changed” becomes an unconditional reminder

[Inline proposal](product-pass-live-r2/proposal.jpg) → [Review proposal](product-pass-live-r2/weekly.jpg) → [after Save](product-pass-live-r2/saved.jpg) → [answer menu](product-pass-live-r2/menu.jpg) → [saved reminder](product-pass-live-r2/reopened.jpg).

After a real Reminders read, I sent the Friday/change-only instruction. **On this iPhone** and **Review proposal** gave no summary. **Remind me** correctly picked Friday 8 Jan 2027, 9 AM, Weekly. But What repeated a question containing “today” and “1 AM”; the date picker didn't show Friday. “Opens Blot. Doesn't run by itself.” is honest, but doesn't explain the lost condition.

Use **I can remind you every Friday, but I can’t check for changes here.** Offer **Set weekly reminder instead** and **Cancel**. Show **Fri 8 Jan · 9 AM · Weekly** and remove the duplicate truncated Version line. If a real check is available, offer **Start / Change time / Try once** beside the check, not the reminder.

Save returned to **Review proposal** with no dated receipt. I reopened **… → Remind me to revisit** on the original answer, verified the saved date and **Remove reminder**, then removed it. Replace the stale action with **Reminder set · Fri 8 Jan, 9 AM · Edit**. No trial or automatic run occurred. The three requested buttons were absent here; the only `RoutineProposalCard` call site I found was Weekly changes for public GitHub, not a personal reminder. A scheduled date is not a run receipt.

### P1 · Ready can mean half a question was answered

In Simulator Calendar I created a fictional [event](product-pass-live-r2/event.jpg) and [reminder](product-pass-live-r2/reminder.jpg) for Jan 2 using its two tabs. Same previously authorized channel; no new permission dialogs. [Combined answer](product-pass-live-r2/calendar.jpg): correct Moonlight puppet show, 1–2 AM, explicit inability to check reminders, yet **Ready**. [How this was made](product-pass-live-r2/calendar-source.jpg) showed a dated, one-event Calendar read. [Separate follow-up](product-pass-live-r2/read.jpg) correctly found Pack felt hats due at 1 AM, without my naming it. The bracketed suffix is an existing channel preference.

Keep the honest distinction between “not checked” and “nothing due”. Show **Calendar checked · Reminders not checked** and **Check Reminders** instead of making me retype. Remove the competing noon tracking suggestion until both parts are resolved.

### P1 · The payment label disappears when the answer arrives

[Working](product-pass-live-r2/handoff.jpg) → [after return](product-pass-live-r2/return.jpg) → [key removed](product-pass-live-r2/key.jpg). I used Add → More → Keep going when I close Blot with a draft, not expiry or Always keep going. **What is sent** showed just the snack request. Keep that preview and **Not now**. Hide project and organization identifiers under **Billing details** (consent image omitted for privacy). Replace **Continue** with **Run once on OpenAI · paid**. Keep the best-effort limit and read-only warning in view.

**Working · on OpenAI · your API key** was explicit, but **Using ChatGPT plan** immediately above the composer looks contradictory. Say **New messages use your plan**. I went Home and reopened Blot to three useful snacks. Ready dropped the payer, retained “untrusted” even for snacks, and offered an unrelated repeat action. Show **Ready · paid API task · View cost**; use **Web content** only where applicable. Rename the completed-task confirmation **Delete remote copy · keep answer** instead of **Stop and delete**. A prior deleted task said Ready and Stopped at once (round one overlap).

Both hosted sessions deleted through Blot. Direct OpenAI list checks after cleanup: **0 sessions, 0 automations, 0 vaults**. Removed the optional key; Add API key returned. Two short tasks, no schedule runs; no verified aggregate charge.

### P2 · The connector instruction points to a switch that isn't there yet

[Your servers](product-pass-live-r2/servers.jpg) → [Linear](product-pass-live-r2/linear.jpg). Linear and Sentry offered Connect. Linear showed the publisher, workspace reads, account label, server, sign-in host and read-only grant. No connected account, so no **Use in background jobs** control or second consent to test. Stop before third-party login. Replace **Your servers** with **Connected apps** and show **Connect first. Background access is off until you approve it separately.** Distinguish **Available for computer tasks** from **Not available in chat** (round one overlap).

### P2 · The source works but is printed twice

In a separate plan request I opened a real [National Park Service page](https://www.nps.gov/grca/). [Expanded answer](product-pass-live-r2/source.jpg): correct park and state, raw URL in parentheses, then **Opened pages: www.nps.gov**. Tapping the latter opened [the right park in Safari](product-pass-live-r2/park.jpg). Replace both with one underlined **Grand Canyon · National Park Service ↗**. Keep model and timestamps in evidence.

## Top ten, in order

1. Fix the rejected schedule request without weakening spend limits.
2. Acknowledge Send immediately and investigate sustained layout stalls.
3. Keep Send available for corrections during parallel work.
4. Require explicit acceptance before replacing change detection with reminders.
5. Label incomplete answers and offer a retry for the missing source.
6. Pin each worker’s controls and retire “Couldn't check” for intentional stops.
7. Replace stale proposals with the saved date, recurrence and Edit.
8. Pin the paid schedule action beside the effective alert and cost summary.
9. Preserve the payer and distinguish remote deletion from stopping live work.
10. Show one descriptive, tappable web source instead of two URLs.

## Already excellent: do not lose

* A completed computer task supplies the exact request without retyping.
* Manual handoff previews just the task and survives leaving the app.
* One worker can stop independently; a named thread keeps replies scoped.
* Short answers lead with the useful number or action. The link opened the correct page.
* Calendar evidence names the device, interval and data shared. Keep that detail one tap away.
