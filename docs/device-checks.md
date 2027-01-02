# Release checks on an iPhone

Use a signed Debug build with a clean container and an eligible test account. Disable the tour and screen recording. Use fictional text and public data. Record only the revision, OS version, pass/fail, error category and any limitation. Never copy the callback URL, account identifiers, response bodies, private logs or Keychain contents into an issue.

Work through the groups in order. Each group keeps one setup, so you change accounts, installs and hosts as rarely as possible. The estimates are hands-on time for a first pass, not including builds. Record each result in [the results table](#results) as you go: **Pass**, **Fail**, **Blocked**, **Deferred** or **Not run**. A simulator result never counts as an iPhone result.

| Group | Setup | Estimate |
| --- | --- | --- |
| [1](#group-1-sign-in-and-plan-access) | Sign in and plan access | 90–120 minutes |
| [2](#group-2-signed-out-on-device-features) | Signed out, on-device features | 3–4 hours |
| [3](#group-3-signed-out-public-sources) | Signed out, public sources | 2–3 hours, plus returns later |
| [4](#group-4-signed-in-answers-and-workers) | Signed in, answers and workers | 3–4 hours |
| [5](#group-5-signed-in-history-reuse-and-reminders) | Signed in, history, reuse and reminders | 2–3 hours, plus reminder waits |
| [6](#group-6-leaving-blot-during-a-response) | Leaving Blot during a response | 60–90 minutes |
| [7](#group-7-private-host-and-paired-browser) | Private host and paired browser | 3–4 hours, plus scheduled reads |

## Group 1: Sign in and plan access

Estimate: 90–120 minutes. Run [the Milestone 1 sign-in runbook](verify-sign-in.md) first. It covers the Mac Simulator and then this iPhone in one order, and points back to the checks below. You need a private Mac with Xcode 26 or later, a signed Debug build on the iPhone and an eligible ChatGPT account. Steps 4 to 6 of **Before sending** also need a second account or workspace and a second device; mark them **Not run** if you don't have them. The group ends signed out with revocation confirmed.

### Sign-in without a phone

On Linux or macOS, run `scripts/test.sh --live-identity` for a public configuration check. It compares Blot’s issuer and endpoints with [OpenAI discovery](https://auth.openai.com/.well-known/openid-configuration), checks the advertised PKCE and ID token signing methods and reads the public signing-key list through the same loader as sign-in. That final GET can retry once after a short outage. It never opens an authorization URL, registers a client, presents a login, exchanges a code or uses a plan.

You can try the real browser flow before arranging a signed device build. Use a private Mac with Xcode 26+, Python 3.10+ and an available iPhone simulator running iOS 26 or later. From the repository root, run the following command.

```sh
python3 scripts/sign-in.py
```

The launcher builds Release and installs it in a simulator named **Blot Sign-In**. It creates that simulator on first use from an installed iPhone device type. It reuses the same simulator and its data on subsequent runs. If Simulator is already open, select **Blot Sign-In** from its Window menu. You can also run the Blot scheme in Xcode with all tour and test arguments removed.

1. Enter a fictional draft. Verify there’s one **Continue with ChatGPT** action and no Send arrow. Dismiss the keyboard using the button beside the draft. Check the draft remains and no account prompt opens. Focus the field again, choose **Continue with ChatGPT** and cancel once. Check that the draft remains. Repeat with VoiceOver and large text. In a signed-out worker thread, check the keyboard button leaves the worker reply intact and no control announces Send.
2. Try again and complete sign-in in the presented browser. Keep the app open. [OpenAI’s sign-in flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) returns to a listener on `127.0.0.1` using that attempt’s port. Keep the browser and app together. Never copy the callback, credentials or codes into a terminal or chat.
3. Check the plan permission separately. If you decline and OpenAI returns an identity alone, expect **Enable ChatGPT plan** and no model requests. If you grant access, check that the model list loads and the draft stays unsent. Stop here to test access without spending a model request.
4. Quit Blot and reopen it from the simulator Home Screen. Check the account, model availability and draft again. Optionally send a fictional question to test streaming on your plan.
5. Sign out in Blot and close the browser session. The simulator can retain browser data and local history. Remove the dedicated simulator in Xcode once you no longer need its data.

This is an interactive test. Keep recording off and use the reporting precautions above. No live grant has been verified in Simulator yet. The automated Safari refusal test uses only a local redirect. A successful Simulator run still leaves real-device suspension, Keychain protection and browser handoff to verify on iPhone.

#### Verify just the connection

Quit Blot in **Blot Sign-In** before launching the check. Start signed out for a fresh grant, or use **ChatGPT accounts** to authorize another workspace. Switching workspaces interrupts local tasks. For an existing session, use the session check below to observe model loading on relaunch.

```sh
python3 scripts/sign-in.py --verify-connection
```

Choose **Continue with ChatGPT** and approve plan access in the browser. No question is needed. The command exits successfully when Blot reports `plan-connected`. It leaves Blot open. Control-C or a 15-minute timeout without this milestone leaves the connection unverified. A restored model list, identity alone or a separate manual retry cannot pass this check. A successful check does not establish remaining usage or streaming.

#### Observe a private session

For local verification with fixed milestone names, quit the app on **Blot Sign-In** and run this instead of the ordinary launcher.

```sh
python3 scripts/sign-in.py --verify-session
```

Keep the terminal open and do the sign-in steps yourself. First enter a fictional draft and continue to Safari. Close Safari without signing in. Check for both `browser-closed` and `cancelled-draft` and verify you can open the consent prompt again. Cancelling the consent prompt alone does not exercise Safari. Use one account and one request at a time. The launcher observes only this process for up to 15 minutes. Control-C ends observation and leaves the app open. It never enters credentials, sends a prompt or signs out for you.

| Observed milestone | What it establishes |
| --- | --- |
| `browser-closed` | The sign-in sheet’s dismissal handler ran. This can happen after cancellation or a callback. |
| `cancelled-draft` | A cancelled sign-in from the conversation preserved the nonempty draft and recipient in memory and in the saved workspace. |
| `callback` | The open browser attempt returned a matching authorization callback. Exchange and identity verification still have to succeed. |
| `identity-only` | Blot verified and saved the identity without permission to use a plan. |
| `plan-granted` | Sign-in saved a verified registration with the required plan scope. |
| `models-unavailable` | A network, catalog or server failure left the model list unavailable for a connected account. No failure details are collected. |
| `models-loaded` | Blot loaded a usable model list. This can also happen on a subsequent launch with a saved session. |
| `plan-connected` | Blot loaded eligible models for the same workspace directly after a new plan grant. |
| `text-delta` | At least one streamed text fragment arrived. |
| `answer-complete` | A response reached the completion event with text. |
| `clock-round-trip` | The model requested the local UTC clock and the request sequence returned a completed answer. |
| `two-tool-round-trip` | One worker received text through completion after two successive device calls and two follow-up requests. |
| `pair-responding` | In the same assignment, both workers had received a response start while both were still running in Blot. |
| `pair-restored` | The saved assignment matched the in-memory assignment with two finished, nonempty answers and both start receipts. |
| `steering-restored` | Both workers had started responding and were still running when one received a correction. The revised attempt and unchanged sibling both finished with text and the saved assignment matched in memory and on disk. |
| `answer-restored` | After the response started and finished, the simulator saved and reread the identical worker from the original channel in the same workspace. |
| `revision-restored` | The restored worker had more than one instruction. |
| `evidence-restored` | The restored worker included public repository evidence. |
| `investigation-restored` | The saved answer matched at least one reviewed GitHub reference with no unmatched named IDs. The repository, coverage and evidence matched the request, and the other channel’s existing draft survived the switch and readback. |
| `session-renewed` | A normal refresh completed and the replacement session was saved. |
| `revocation-confirmed` | The revocation request succeeded and Blot cleared the pending credential. |

To check the clock, optionally send “Use the device clock tool to tell me the UTC date and time.” This can consume two requests on your plan. A model may answer without the tool. Check for the clock receipt in the thread and the round-trip milestone. To observe restoration, quit Blot, stop observation and run the same command again. Renewal only happens when due. Never change the system clock or edit Keychain to force a refresh.

For an optional two-check test, use one worker and a fresh observation. Ask it to read the UTC clock, then use the calculator to compute how many minutes remain until 18:00 UTC tomorrow. Open **Review before sending**, enable **Allow a second device check**, cancel and reopen. Verify it starts off again. Enable it and send only if you accept up to three plan requests. Check for **two-tool-round-trip**. Verify both receipts, their order, the actual time and arithmetic and the final text. Confirm the receipts survive relaunch and remain legible with VoiceOver and large text. If the model skips a tool, leave this check unverified.

To check concurrent replies, use a fresh observation and one fictional request with **Add independent review**. Both requests can consume plan usage. Watch for **pair-responding**, switch channels, and return to check **pair-restored**. A fast first reply may finish before the second starts. In that case only restoration is verified. The markers describe the app’s observations, not server execution timing. They are independent and contain no identifiers, so use a single pair per observation. Inspect both answers.

For active steering, start a fresh observation. Add an independent review to one fictional request long enough to keep both workers active. Leave an unrelated draft in the channel and open one worker thread. As soon as **pair-responding** appears, correct only that worker while both are responding. The correction can consume another plan request. Check for **steering-restored** after both finish. A late reply to a finished task, a retry or a replacement of the sibling cannot establish this result. Read the revised answer to confirm it followed the correction. Compare the sibling with its original instructions. Relaunch and check the channel draft, both answers and the start time under **Interrupted by your correction** if partial text arrived. The marker alone cannot establish the quality of the responses or a successful relaunch.

To exercise recovery, ask a short question, wait for **answer-restored**, then reply directly to that answer with a correction. Look for **revision-restored**. Separately attach a complete public commit selection to a new request and check for **evidence-restored**. Review the actual citations and correction yourself. These checks read back the saved answer inside Blot during the same launch. Quit and relaunch to verify the visible history and both drafts separately.

For one connected investigation, leave a plain unsent draft in Travel before opening Studio. Review a small public commit selection with a pull request. Ask “What changed here? Cite commit IDs and PR numbers. What can’t you tell from these titles?” Switch back to Travel before the answer finishes. Leave the draft untouched. Check for **investigation-restored**. If the answer finished first, record the switch as unverified. Open Studio’s worker thread, expand the repository name and compare the **Cited** labels with the answer and the original selection. Repeated IDs count once. Verify VoiceOver reads each label and long titles wrap at accessibility sizes. Check the claims against the sources and confirm the limitations are accurate. Quit and reopen to recheck both channels. This observation only checks local ID matches, the request selection and the saved state. It cannot establish which sources the model used or whether its reasoning is sound.

Milestones are independent observations, printed once per launch. They can come from different requests and may appear together. A missing marker is inconclusive. Keep terminal output private. The launcher only checks for known filenames in a fresh temporary folder, then removes them on normal exit or Control-C. The simulator retains normal app data.

For a timing check, leave Safari open beyond five minutes without returning a callback. Verify a timeout and the original unsent draft. In a separate attempt, return just before the deadline with a slow connection. Once Blot accepts the matching callback, the browser timer must no longer interrupt token exchange or identity verification. Those requests still have network timeouts. Confirm a single completion and no duplicate browser presentation.

### Check the signed-out browser handoff

For an isolated check of the real authorization URL, manually run [Signed-out ChatGPT handoff](https://github.com/nrempel/blot/actions/workflows/sign-in.yml) on main. Reserve this for sign-in changes that need a native browser. The workflow creates a new iPhone simulator, uses the Release configuration with Swift optimization disabled for this UI check and runs only the signed-out test. The private launcher still builds optimized Release. It checks consent cancellation and draft restoration, then opens OpenAI through the app and looks for a login prompt. It must also dismiss Safari, recover the draft and reopen consent. It never types into Safari, supplies an account, accepts a grant or sends a model request. There is no artifact upload.

A successful result establishes that the login screen was recognizable from that runner. A challenge or an inaccessible web view can prevent detection. Neither outcome proves the callback, exchange, identity verification or plan access. Use the private interactive check above for those steps.

### Before sending

1. Draft a question, open **Continue with ChatGPT**, cancel the explanation, then cancel the browser on a second attempt. Repeat with a swipe to dismiss. Check that the sign-in button works immediately after each cancellation and the draft survives a force quit. Start offline. If Safari reports an initial load failure, expect a connection message after the sheet closes. Restore connectivity and try again.
2. Complete sign-in. Verify the browser returns to the foreground app on the exact IPv4 loopback port. If Safari or a suspended app cannot finish the callback, record the OS and the step and stop the live test. Do not substitute a custom scheme or pasted code.
3. Decline plan usage. Confirm there are no model requests. Explicitly enable it later and check the plan disclosure and account-specific model picker. Verify reauthorization binds to the same account and workspace.
4. Choose **ChatGPT accounts** from the menu. Start a second registration, cancel, and check the first workspace. Finish with another account or workspace. Verify independent drafts, differently numbered entries even for matching emails, no cross-account search and a freshly loaded model catalog. When observing the second sign-in, expect `plan-connected` only after that workspace loads its own catalog. If access was previously refused, check that a successful catalog read clears the access pause. An active usage limit must remain paused. Switch back while work is active. Verify the interruption and check that late output never reaches the new account. Sign out, then reauthorize the same registration.
5. Sign out a saved, inactive account by its number. Confirm the current stream continues. Relaunch, verify the other registration is signed out and return to its original history through a fresh authorization.
6. Repeat sign-in on a second device and verify a separate host registration. Sign out on one and confirm independence.
7. On a fresh registration, interrupt connectivity after the browser returns, first during exchange and separately while loading verification keys. Check that the draft remains and no account appears as enabled. Restore connectivity and sign in again without restarting Blot. Verify the retry reuses the issued registration once and needs a fresh browser authorization. Keep codes and callback URLs out of logs.

### Plan acknowledgement and model choice

On first plan approval, verify the usage message appears after model loading. Dismiss with **Got it**, open **… → Manage usage** and confirm it opens ChatGPT usage settings. Select a second listed model, leave a draft and relaunch. Verify the selection survives and the draft is unsent. Switch workspaces, acknowledge the other plan once and check the two choices remain independent. Return to the first account and check the welcome stays dismissed. With a saved model missing from a fresh list, verify Send stays unavailable in the conversation and worker thread until you select another listed model. If the catalog returns empty, verify the old choices disappear. Reload when access returns and verify the previous choice and unsent draft if that model is still listed. Check VoiceOver announces the current choice and the usage link.

### Optional cited search check

After testing a normal streamed answer, quit Blot in the private simulator and run `python3 scripts/sign-in.py --verify-web-search`. This enables a menu action for this launch only. It sends nothing automatically.

1. Type a public question in a clean draft, such as “Start with 🌍 Café. When was the latest stable Swift release? Cite swift.org.” Choose **Search the web…** from the plus menu. Check the account, model and exact text. Cancel and verify the draft remains.
2. Confirm once if you agree to use your plan. Check link placement after the emoji, open the citations, compare the claims to the source and verify the saved answer after relaunch. Check that copied text includes the URLs.
3. Write a separate draft in the channel and open the search thread. Ask about one citation. Before sending, inspect **Messages in this request**. Verify that it contains the question, the displayed answer excerpt and your reply. Turn off **Include previous response** and check that the answer and its links disappear from the outgoing messages. Cancel and confirm both drafts remain.
4. Send a reviewed reply and verify the original citations are still available. Reply again after relaunch. Confirm other messages, the channel brief and writing preference stay out. Replies use ordinary inference. Start another search explicitly for fresh information.
5. On a restricted account, expect a visible failure with no invented sources or automatic retry.

## Group 2: Signed out, on-device features

Estimate: 3–4 hours. Delete Blot, install the signed Debug build again and stay signed out. Use a build with matching App Group entitlements for sharing. Allow notifications, and point calendar checks at a disposable test calendar. No plan usage is needed. If a step needs a finished answer, mark it **Deferred** and finish it after signing in for Group 4.

### A role of your own

Create a channel directly from **Channels**. Try a duplicate name, then a new name with a role. Check the seal against the sidebar. Clear the role after enabling **Use in replies** and retype it. Verify sharing starts off again. Check the private status on reopening, enable the role in the brief and verify its new status. Try a name alone and a 601-character role at accessibility sizes with Reduce Motion on. Verify VoiceOver skips the seal.

Save a decision from a request and get a separate answer that repeats its wording. Leave an unrelated draft in the composer. Edit the decision and expand **Exclude from recent context**. Verify the source and earlier wording labels at large type. With VoiceOver inspect both messages and select them. Cancel, reopen and check nothing changed. Repeat and save. Relaunch and use **Review before sending** to check that the revised decision and unrelated messages appear, the two excluded exchanges do not, and the draft survives. Check both transcripts remain readable. Restore one in **Review recent context**. Test **Forget** with and without an exclusion. In a role change involving two responsibilities, switching the replacement target must clear selections.

Save a shared responsibility, a private note and two shared follow-ups. Complete one. Search for its wording in the brief and check the completed label at accessibility sizes. With VoiceOver, open **Brief sharing**. Check that the private note is absent, the finished entry appears under **Only if reopened** and the active one appears under **In replies**. Cancel **Turn off for all entries**, then confirm it. Relaunch, reopen the completed item and verify sharing stays off. Check the original dates, alerts, draft and another channel’s settings.

1. Describe a responsibility in your own words, including a decision to respect and when to ask first. Move the draft to a new channel with a neutral name. Make it the role and leave **Use in replies** off. Check that it stays local after relaunch.
2. Enable it for replies. Ask for a plan that conflicts with the saved decision. Check whether Blot notices, asks before proceeding and makes no claims of background work. Repeat in another channel without sharing any context. No details from the first channel should appear.
3. Add a due follow-up. Verify **Prepare** gives you an editable question and leaves an existing draft intact. Mark the item done and check that the prompt disappears from **Needs you**. Remove the role, start a fresh task with recent context off and verify the request excludes it.

### Saved drafts

1. Run `testSwitchUnsentDraftsAfterRelaunch` on the next native interaction pass. Also try a long multi-paragraph draft, right-to-left text and two drafts starting with the same words. Check expansion, swapping, and cancelling deletion at large text sizes and with VoiceOver.
2. With an unsent message in General, prepare a follow-up or open a scheduled request. Verify the save action names the existing draft, the new composer has only the requested instructions, and the earlier text is in **+ → Saved drafts**. Switch channels and confirm the text stays private.
3. Set aside a prepared draft. Change its deadline in the brief. Open the saved draft and check that Blot requires a review. Cancel, reopen and compare the original and current dates. Try a worker reply or an attachment and confirm neither can be moved into saved drafts.

### Save a draft with an alert

Before signing in, type a plain draft and use **+ → Make follow-up**. Cancel and confirm the original draft survives. Repeat with “Remind me to call tomorrow at noon”. Review the detected date. Check large text, VoiceOver and the keyboard. Turn on **Alert me when due**. Deny permission and reopen the app. Expect one saved item, no sent request, no notification and an empty composer. With permission enabled, repeat with a new item due in two minutes. Verify the notification hides the text and opens the right item. Complete a repeating follow-up and check that the new occurrence has no alert.

### Reuse a brief

Open [Second look](examples/second-look.json) from Files. Verify the two entries initially have no selections. Choose one and create a channel. Confirm nothing is enabled for replies, no alert is scheduled and the original draft is intact. Enable the copied role explicitly. Reopen Blot and check both channels. Save one private entry to Files and inspect the JSON. Test cancellation, a file-provider error, a malformed entry and a duplicate destination name. Check the longest supported entry with large text and VoiceOver.

### Repeating follow-ups

Set a monthly follow-up on the 31st and a weekly follow-up before a daylight saving change. Check the preview and time zone. Change the device time zone and verify the original schedule survives relaunch. Complete one from Needs you and the other from the channel brief. Each should have one completed entry and one open successor. Check the new alert is off, no Calendar event was added, and only the active entry appears in enabled context. Set Repeat to Never, complete the last entry and check that no further date appears.

Repeat with **Alert on future dates** enabled. Leave another draft open and complete a late repeating follow-up from Needs you. Check **Reminders** for one alert on the first future occurrence in the original channel. Verify the alert opens that exact follow-up after relaunch. Turn off the future preference, confirm the existing alert stays in place, then complete it and confirm no new alert appears. Deny permission in another run and verify the new entry survives with an explanation.

### Alerts during editing

Schedule an alert on a follow-up. Edit its due date while the alert is delivered and tap the banner before saving. Confirm the editor stays open, then save. The old tap should report an unavailable item. Check the new date in the brief, add a new alert, relaunch, and confirm tapping the new notification opens the correct entry. Repeat with completion and reopening. A completed entry should be identified as complete until reopened, after which its old notification should no longer navigate.

### Plan the next day

Give a channel an overdue item, two items due within 24 hours and one later item. Check the counts in the empty conversation and again after sending a question. Open the brief and verify the groups and dates with VoiceOver and at accessibility text sizes. Mark the overdue item complete and verify the summary changes. In **Plan together**, select the later item manually, then select and deselect due items. Confirm the later item stays selected. Clear it and select due items again. Leave the picker open while another item crosses the 24-hour boundary. Verify the original choices stay fixed, then prepare a draft and check the dates and text. Nothing should send automatically.

### Update a prepared draft

Prepare a plan for two follow-ups, edit the text and switch to a worker reply. Reschedule one selected item in the brief and complete the other from Needs you. Reopen Blot and check that the worker reply is unchanged. Return to the channel draft. Expect a review action in place of Send. Compare both versions with VoiceOver, cancel, and verify that your wording remains. Replace the draft and verify only the open item appears, with its new date. Delete that item and keep your wording. The next send should still require a deliberate tap.

### Plan my day

Set a deadline and a Calendar copy in one channel, with another conflicting item in a second channel. Try “What’s due here?” in each, including the first conversation. Verify only local items appear and only local conflicts affect moves. Check the same list from **Review all** in a channel without messages and from the follow-up summary above a conversation. Confirm **Plan these follow-ups** leads to the local planner, a lone item still opens its brief, and there is no mark-as-read action without updates. Verify VoiceOver reads the scope and that the destination wraps at large sizes. Leave a draft in both channels. Save one and prepare a local plan, relaunch and verify the other stays intact. Repeat from the first conversation with “Plan my day” and confirm the workspace list still includes both channels.

With a single due item, open the planner from Needs you and from the first conversation. Verify the item starts unselected. Check the singular attachment name and review the question with and without **Time only**. Move an overdue follow-up past a meeting and a deadline. Confirm only that item moves and any existing alert is cleared. Let a proposed time pass before confirming and check the stale move is rejected. Verify no move is offered for an overdue Calendar copy, a repeat or an item already handed to Calendar.

Choose **Move and alert me** for an item from another channel. Deny permission and confirm the original deadline is unchanged. Allow alerts in Settings and repeat. Verify a single reminder at the new time in the original channel, including after relaunch. Check that the notification contains no title, resolves to the moved item when tapped and leaves other drafts intact. In a separate run, let the proposed minute pass during the permission prompt. The move should be rejected.

Start with two overlapping fixed meetings. Add two later one-time follow-ups inside a meeting and an overdue follow-up in another channel. Give each an alert. Confirm **Space out follow-ups** shows distinct times with no choices selected. Use VoiceOver at accessibility sizes to review the original and new times and the warning about clearing alerts. Cancel once, then move just two items. Verify both changes after relaunch, only the two old alerts are gone, and the other item, Calendar, drafts and sharing choices are unchanged. Repeat with a suggestion that expires before confirmation and check nothing moves.

Put a daily follow-up with future alerts inside a copied meeting. Check that **Move this one to…** and the group review both show the next regular date. Deny alert permission and confirm nothing moves. Move without an alert, relaunch in another time zone and complete it before the next date. Verify one successor at the original local hour in the original zone with its own alert. Repeat with no available slot before the next date. Expect no suggestion for that item and no other move into the next occurrence’s minute.

Put a one-time follow-up inside a copied meeting in another channel. Before tapping Needs you, verify Channels shows the conflict with no title. Check that typing a search hides the shortcut. Open the planner, select the follow-up, then review **Move to…** with VoiceOver. Cancel once. Choose **Move without alert** after checking the channel, old and new dates, zone and alert warning. Verify the planner stays open when the last conflict disappears, the item moves and deselects, other selections survive, and Calendar is unchanged. Verify the old notification disappears, a draft in the other channel survives relaunch and no network request occurs.

Select a Calendar copy. Check that **Time only** starts on and that VoiceOver identifies its item. Change the switch without deselecting the row. With it on, verify the title and source disappear from review and the time range remains. Try a mix of titles and private times. Relaunch with the draft saved. Review the outgoing context with a shared brief, recent conversation and writing preference present. Verify all three stay out of the request and remain available for ordinary questions.

With two or more overdue or upcoming follow-ups across active, unmuted channels, open **Channels → Needs you → Plan my day**. Check VoiceOver labels, the selected trait, largest text sizes and the review button with long titles. Try two items in the same minute, a nested meeting, a follow-up during a meeting and two back-to-back meetings. Check the row shows only the conflict count and time. Verify the first conflict appears together above overdue items, each entry appears once and in-progress meetings stay out of Overdue. Let the first conflict pass while a row is selected. Verify the next group moves up and the selection stays with its original item. Check both sides of each overlap and no warning for adjacent meetings alone. Check both offsets across a clock change. Leave one overlapping private title unselected and verify its details stay out of the attachment. Verify changing a copied start warns before removing its end. Nothing starts selected. Verify that the review leaves out channel names, shows the zone and includes only the chosen items. Change selection, cancel, then try again with a draft in General. Verify no replacement occurs. With General empty, copy the plan, relaunch, edit the question and remove the attachment. Verify no message, Calendar edit or reminder change occurred.

### Review in Calendar

Use an isolated test calendar without other members or invitees. Start with calendar access unset and do not use **From Calendar**. Create a future follow-up. Tap the calendar-plus button and check the proposed title, start, time zone and 30-minute duration. Verify no Full Access prompt. Cancel and confirm no event exists. Repeat, choose a test calendar, change the title and duration, then tap Add. Check exactly one event, the unchanged Blot follow-up and the saved status after relaunch. Edit and complete the follow-up. Verify Calendar stays unchanged.

On another item terminate Blot while the editor is open. Verify **Save unconfirmed** survives relaunch. Check Calendar before reporting the outcome. Exercise both recovery choices on separate test items. Neither should create an event. Repeat with Calendar access denied and then with full access. Check VoiceOver labels, maximum Dynamic Type, an imported event without an add button, and an unrelated unsent draft.

### Review text from a photo

In a channel with an unsent draft, choose **+ → Text from photo**. Cancel once. Confirm the draft is unchanged. Retry with a rotated image, an iCloud screenshot and a blank photo. Check loading, retry, a narrow screen with the keyboard open, VoiceOver and accessibility sizes. Edit an amount and delete a private line. Verify Attach keeps the draft, the preview contains only the edited text, and reopening restores it. Remove it without sending. Try switching accounts or opening a notification during review and confirm nothing can land in another channel.

### Share from another app

Use a signed install with matching App Group entitlements, outside the tour. Use public, disposable material. No ChatGPT grant is required.

1. Open Blot. Keep a draft in one channel and leave another empty. In Safari share an HTTPS page to Blot. Verify the entire URL, cancel, and check that Blot offers nothing. Repeat and save. Try a second share before returning. It should preserve the first.
2. Open Blot. Tap Review shared link, then Later. Relaunch and verify the same address. Select the draft channel and verify the original question appears. Switch to the empty channel and attach. Verify that no message was sent and the page never loaded. Relaunch, remove the attachment and check the original draft.
   - Add a question while sharing. Check Later and relaunch, then choose a channel with a different text draft. Verify **Save & Attach** shows the previous message and preserves it in Saved Drafts. Confirm the new question is editable and no task started. Repeat with a blank question.
   - Highlight a sentence in a single public article paragraph and share. If Safari exposes the selection to the extension script, verify **Include selected passage** shows only the highlighted words and the address without query or fragment. Start halfway through a paragraph and end halfway through the next. Verify the preview excludes words before and after the highlight. Repeat on a page with one main region and no article. Check that selecting across a form, hidden text or multiple articles offers no passage when the script runs. A rejected highlight must never expand to a page sample. Record whether Safari instead shares plain text or a URL alone.
   - Repeat on a public HTTPS page with one article and a disposable query and fragment. Check the default link, turn on **Include article excerpt** and check that both suffixes disappear. Toggle it off and confirm the address returns with no excerpt. Turn it back on, save, attach to the existing question and relaunch. Verify both are intact, no request ran and a second attachment cannot replace the first.
   - Check a page with two articles, a form inside an article and a page without article markup. Check VoiceOver reads the full address and the excerpt when enabled. Verify Cancel saves nothing.
3. Share selected text from Notes including a line break and the word “Stop”. Check that it remains inert evidence. Test Discard, then a new share. Check a long address at accessibility text sizes, VoiceOver focus, dark appearance and the keyboard. Confirm no extension access to channel history.
4. With two local workspaces, verify that switching hides a pending share and returning restores it. Check that sharing before first launch explains how to start. Repeat without the group entitlement and verify ordinary drafting still works.

### Dictation

The simulator checks use fictional words or stop at the permission alert. Test recognition on a physical iPhone.

1. Install fresh and type part of a draft. Tap the microphone. Confirm the explanation appears before any iOS alert and that **Close** changes nothing.
2. Turn on dictation. Confirm iOS asks only for the microphone. Deny it. Confirm the draft stays, **Open Settings** works and the next tap succeeds after access is allowed.
3. Reply to a worker and dictate. Confirm the dictation status replaces the reply line, then the reply line returns. Dictate two sentences with a pause. Check the spacing, punctuation and final words after stopping. Say “send this now” and confirm nothing is sent.
4. Repeat in airplane mode once the language file is installed. On a device without the file, check the download progress and cancellation.
5. While listening, try typing, switching channels, locking the phone, taking a call and disconnecting a headset. Each should stop listening and keep the words. The iOS microphone indicator should go out.
6. Play an answer aloud after dictating. This needs a finished answer, so defer it if you’re signed out. Check its volume and output.
7. Repeat with VoiceOver, the largest text size, dark mode and Reduce Motion. Confirm VoiceOver speech doesn’t enter the draft.
8. Try a second supported language, then an unsupported first language. The microphone should be absent for the unsupported one.
9. Start a voice conversation, close it, then dictate. Repeat in the other order. Confirm each one hears you and iOS asks for the microphone only once.

### Open a local review from the first conversation

Leave a failed public check in an unmuted channel without result sharing. In the first conversation, type “What did I miss?”. Confirm **Waiting for you** opens the missed dates in the right channel and the original message survives. No summary action should appear. Add a blocked worker, an overdue follow-up and a pending source review. Check **Show all** and the order at accessibility sizes. With one shared answer available, confirm that only the answer can be selected. Mute the failed channel and repeat.

Before signing in, type “Plan my day” and “Catch me up” separately. Verify the sun and quotation mark actions with VoiceOver and large text. Check the empty states and the ink character with Reduce Motion. Add a follow-up for the next hour from the planner. Verify the first item opens the selection list and you can add another without leaving the planner. Choose **Use chat** and confirm no message sends. Editing the text should restore the shortcut. With attachments or a longer sentence, verify normal chat remains available.

Repeat with two due follow-ups and two unread shared results. Verify nothing starts selected. Cancel and check the text. Open a source thread and return. Prepare each type of draft and relaunch. Confirm only selected material appears, Calendar copies start with Time only, other channels retain their drafts and the shortcut does not accumulate in Saved Drafts. Check that a reminder tap waits until the review closes.

### Local behavior

Tap the ink character with and without Reduce Motion. Expect a wink or a hop respectively, light feedback when enabled and no effect on the draft. With Reduce Transparency on, scroll long text under both composers and verify contrast. Test the largest text size with a long channel name. Check that VoiceOver announces the channel once, skips decorative stamps and names the actual worker state.

Test a small iPhone, dark mode, accessibility text sizes, Reduce Motion and VoiceOver. Check that titles wrap, the keyboard leaves the last action reachable, reply targets are announced and streaming does not interrupt reading. Schedule one reminder, deny permission once, then allow it in Settings. Check generic notification content while locked and exact navigation after relaunch. Change to a weekly reminder. Verify the weekday, time zone, next delivery and removal after relaunch. Open **Reminders** under the channel title, verify ordering and time zones, edit a reminder, let a one-time reminder fire with the list open, then remove a weekly one. Confirm the list refreshes when returning from notification settings. Switch accounts before tapping a reminder and check that no content crosses workspaces. Verify clearing its channel and opening a stale notification. No reminder should dispatch a request.

## Group 3: Signed out, public sources

Estimate: 2–3 hours, plus returns later. Keep the same install, still signed out and online. Some checks ask you to come back the next day or the next week. Start them here, carry on with later groups and fill in the result when you return.

### Public documentation without an account

Open two saved files in one channel using **Compare with another file**. Check VoiceOver identifies A, B, the first difference and the preview at accessibility sizes. Try a PDF selection and recognized photo text. Enable both copies and verify that exceeding 32 KB leaves the existing draft untouched. Prepare only the first difference. Confirm your draft survives relaunch with the reviewed text, no extra message and no recent history in the send preview. Also try **Ask about changes** on a changed OpenAI Docs check. Verify both read times, the URL, excerpt numbers and that preparing a draft leaves the check paused.

With a private draft and no account, open a public OpenAI Docs page. Cancel **Watch this text…** once. Choose **When I open this channel** and verify the title menu’s **OpenAI Docs check** shows the same numbered excerpt. In a second channel choose **When I open Blot** for another excerpt. Leave a draft in a third channel. Reopen there before the next eligible visit and verify no read. Return there after 24 hours and verify only the second watch checked. A changed excerpt should open directly from **Ready for review** with the correct title and both copies. Mute the channel and confirm the update disappears. Return to the first channel. Check the last attempt and compare the stored text. For differences, use VoiceOver and accessibility sizes to review both copies before attaching. Check the draft and attachment after relaunch, then stop and confirm the attachment survives. Verify no model request, automatic send or lock screen notice. Use the portable tests for shifted sections, a failed check, pending-review pauses and stopping during a read.

In a signed-out channel, enter a draft, open **+ → OpenAI Docs** and check that the search is blank. Search for “streaming responses”. Stop once, retry, then select a result. Check the URL and read time. Verify long pages show an excerpt warning. Go to a later excerpt, filter by a phrase from it, and check the original excerpt number. Type a nonexistent term, verify Attach disappears and clear the field. Check both arrows with VoiceOver and large text. Return to the list, then cancel. The draft should be unchanged. Repeat and attach a later excerpt. Relaunch and verify the original draft, linked source, excerpt number and identical text without neighboring excerpts. Remove it. Check offline errors and make sure an earlier preview cannot replace a current file. No model request should be made.

On a page with at least five excerpts, keep excerpt 3 and then excerpt 1. Filter to a term with no matches. Check **Review (2)** still opens both in page order and VoiceOver reads their original numbers. Remove excerpt 1, go back and add it again. Check that a fifth excerpt or text over 32 KB leaves the previous selection intact. Attach only 1 and 3, reopen Blot and verify that excerpt 2 is absent and the source link and incomplete coverage remain visible. Check that cancelling a new selection leaves the draft intact.

### Public read across a channel switch

Use a normal build with no tour arguments. A public read requires no account.

In a channel named Studio with a saved public repository and no pending review, type “What changed in Studio since Friday?” Verify that VoiceOver announces **Review public changes** and that tapping it shows the public repository and exact local dates. Cancel and verify the draft survives. Try **Skip check** and verify the ordinary composer action returns. Edit the question and review again. Verify **Edit source or dates** opens the full picker. Repeat while signed out and choose **Save question and check**. Open a different channel and type a draft. Confirm the result appears under **Ready for review** or **Needs you** after relaunch. Open it and check that the question is available, the second draft survives and no OpenAI call took place. Repeat with a different channel name in the question, a reply and an attached file. None should replace the ordinary send action.

After reviewing a complete period, ask “What changed since my last review?” Check the one-second overlap, then wait before confirming and verify the displayed end time stays fixed. Verify **Edit source or dates** offers continuation for the same repository. Repeat with a gap between reviews. Check the sheet explains where it stops. If another review changes the boundary before confirmation, expect a fresh review prompt before any request. Verify a repeated commit is marked and the question survives relaunch without sending.

With a saved public question and two active workers, type “Only include checkout changes.” Open **Review correction…** and verify **Where should this go?** offers the source and both workers. Expand the source using VoiceOver and check the combined text at large type. Update the saved question, verify neither worker restarts and confirm the question survives relaunch. Repeat and choose a worker instead. Only that worker should change. Repeat with **Review as new question** and cancel the send review. Check the draft remains and neither source question appears in the reviewed input. Let a read fail while the picker is open and check that choosing its stale question saves and sends nothing.

With a paired browser question and a public check in the same channel, verify **Review correction…** shows each source and combined question at large text sizes. Check VoiceOver distinguishes the two update actions. Update the browser question and verify the GitHub draft remains unchanged.

With a saved question, type “Only include checkout changes.” Tap the review icon in place of Send. Cancel once and check both drafts. Try **Keep separate** and verify the composer returns without sending. Edit the text and check **Review correction…** returns. Reopen and let the check finish during review. Confirm the combined question and switch channels. Relaunch and check the combined text in the review. With some matching titles, verify the shortcut waits for a tap and the attachment marks partial coverage. With no matches, verify the selection stays unchanged. Keep the other channel’s draft intact.

1. Start a question with a public GitHub project link. Open the suggested review and pick a start day. Choose **Check in channel**. Check the compact status, Stop and the VoiceOver reading order at a large text size.
2. Refine the question and switch channels while the read runs. Start another draft. Expand **Channels → Working** while the request is active. Check the original channel name, public repository and current step. Verify VoiceOver reads these together. Tap during completion and verify only the original channel opens. Repeat after replacing the read and confirm a stale tap cannot open the replacement. Verify that the result never opens itself over the second draft.
3. Return to the original channel and review the check. Check the exact dates, commit count and number of linked pull request lookups. Deselect a commit, remove a lookup and attach. Inspect **Review before sending** with a connected test account. Verify the reviewed subset and the revised question. Cancel the send.
4. Repeat while taking Blot out of the foreground during the read. Verify the interrupted status after relaunch, no automatic retry and access to any completed lookups. While offline, confirm a failed read is distinguishable from a successful empty window.
5. With a controlled response, include one reviewed commit, a reviewed PR and an unreviewed PR. Verify the first two open the correct GitHub pages. The unreviewed PR should stay plain text with a warning after streaming finishes. Check the warning in the channel, thread and saved version with VoiceOver and large text. Verify that a different version with only reviewed references has no warning and the exported text is unchanged.

### Review a question while another draft is open

1. Start with a known public source. Paste two different public GitHub links into a plain draft ending in “since Friday”. Confirm neither repository is selected. Pick one and check the local dates. Cancel and compare “yesterday” with “since yesterday”. Confirm no read before approval.
2. Choose **Save question and check**, start another question and switch channels. Return after the read. Verify both drafts in **Attach to**, select a subset of commits and attach to the saved question. Confirm the newer text is in Saved drafts. Check that no model call started.
3. Repeat with a new attachment in the composer. Confirm Blot cannot silently transfer it to the older question. Try deleting the saved question before review and verify it cannot reappear. Repeat with a narrow device, accessibility text sizes and VoiceOver.

### Check a public source on return

While signed out, run **Check in channel** and open a complete list. Deselect one title and verify **Mark as reviewed** disappears. Select all, cancel confirmation, then confirm. Reopen Blot and find the titles and links under **Saved checks**. Verify drafts stayed unchanged, no turn appeared and return checks remain off. Repeat with an interrupted and a partial commit list. Neither should offer this action.

1. Finish a complete public GitHub review. Choose **Check when I return** under the channel title and confirm it starts off. Turn it on, leave an unsent draft and switch channels.
2. Return and change channels again while the check runs. Confirm an unchanged result goes to **Saved checks** quietly. A new result stays in the original channel until reviewed. Neither case should attach data, notify the lock screen or send a message.
3. Reopen Blot within 24 hours and verify the attempt time stays the same. Check Dynamic Type and VoiceOver for the dates and permission. On separate runs try disabling during a read, disconnecting, archiving and returning offline. Confirm queued work stops and the next complete review still includes any missed dates.

4. After another complete review, turn on **Also when another channel is open**. Leave an unsent message in a different channel and reopen Blot when the source is due. Verify that the message stays visible, new commits appear only in the source channel, and an unchanged result stays quiet. Find the new commit count under **Ready for review**. Check VoiceOver and large text. Tap it, confirm the repository and dates, then close without attaching anything. Verify both drafts survive relaunch and the row clears after review. Repeat with the additional switch off. Confirm disabling this permission leaves the original 24-hour limit intact.

5. Type “pause until Monday” in a plain draft with automatic checks enabled. Cancel and check the text remains. Confirm on the second attempt, reopen the workspace and check the local date under the channel title. Verify the channel stays quiet while paused. Type “run it now” and cancel once. Verify the draft remains. Confirm the public commit read on the second attempt. Check that only commit history loads, the results await review and the pause is unchanged. Dismiss the results. Resume and confirm the previous daily limit still applies. Try “stop these reports” and verify earlier saved results remain. No model request should run.

### Check a weekly public source

With no automatic checks, finish a public review and type “Check every Friday at 9 AM”. Review and cancel. Verify no network request, saved permission or reminder. Try **Use chat instead** and check that the draft stays unsent. After a single complete GitHub answer, try “Do this every Friday. Only bother me if something changed.” Expand the last answer. Check **Switch to reminder** returns to the bell. Edit the wording, reopen the weekly check, and confirm. Relaunch and verify only this channel has permission, no notification prompt appeared and no model request was sent. Check that the first eligible visit files an unchanged result quietly and preserves a new draft. Repeat with partial coverage or an unrelated latest answer. The conditional phrase should offer only a reminder.

Set up a weekly check from an answer with a correction. Revise the answer again, then check **Original instructions** under **Check when I return**. After the next check finds new commits, leave a plain text draft and open the review. Confirm **Current draft** is selected. Choose **Original instructions**, verify VoiceOver reads the earlier corrections without the later one, choose a subset and attach. Relaunch and verify the evidence and editable instructions in the composer, the previous text in Saved drafts and no additional model request. Repeat after stopping the schedule or removing the original message. The link must no longer resolve.

Start with an approved daily return check. Under **Frequency**, choose **Weekly** with a time a few minutes ahead. Check that Back preserves the previous schedule and Save keeps the unsent draft and existing permissions. Review the weekday, time zone and next opportunity in large text and with VoiceOver. Check that an early visit makes no request. Leave Blot closed until after the time, then return and verify a single read, its original channel and the following week’s time. Account for the 24-hour minimum if the last check was recent.

Type “Check every Friday at noon in America/New_York”. Cancel, then confirm and relaunch. Check the weekly schedule in New York time and the next opportunity in device time. Pause across a due date and verify the first eligible check includes missed dates. Try “Check daily” and confirm that alerts, the daily minimum and saved history remain intact. Verify “Do this every Friday” on a completed answer still offers a reminder only.

### Verify a public change alert

Enable cross-channel return checks and choose **Alert me to changes**. Deny notification permission once and verify alerts remain off. Allow notifications, enter a phrase from a known upcoming change and enable matching alerts. Leave a private draft in another channel. After a complete matching read, check that a single generic notification appears with no source, phrase or channel name. Open it with a mix of new matches, unrelated changes and a previously reviewed match. Check that new matches appear first in source order and only those rows announce Included. Verify **Select all** includes every row. Cancel and reopen from the channel. Verify the original order, all rows selected, the other draft intact and nothing attached or sent. Repeat with no phrase. Only new rows should start selected from the alert.

Repeat after relaunch, while a confirmation is presented and after reviewing the result elsewhere. A stale tap must never open a replacement check. Unchanged, partial, already reviewed and nonmatching lists should stay quiet. Mute and unmute the channel and verify alerts stay off.

With a title filter, verify **Save nonmatching checks quietly** starts off. Enable it and check a period containing only unrelated changes. Verify the links in **Saved checks**, no unread badge and no notification. Reopen, confirm the next eligible automatic window starts at the prior end with a one-second overlap, then check a period with a mix of titles. Choose **Select only alert matches**, check VoiceOver announces the selection and restore all titles before cancelling. Verify the manual review still covers the earlier dates and no commits entered a draft. Incomplete results and redacted new titles must remain available for review.

Enable **Also alert for failed or partial checks**. Leave a draft in another channel and return offline when the check is due. Verify a single generic failure banner. Tap it, check the source and dates, then retry with connectivity restored. An old tap must no longer open the retry. Try a partial read with a nonmatching phrase and check that the banner identifies partial results without exposing the source or error. Confirm the review covers the missed dates and all available rows start selected for a partial check. Disable problem alerts with system notifications denied. The saved title filter should remain. Confirm alerts stay quiet on the source channel and that muting removes both choices.

### Verify a background public read

After a complete review, enable both return options and confirm **Check in the background** starts off. Enable it before opening the source channel again. Switch apps, leave the iPhone unlocked and let iOS decide when to deliver Background App Refresh. For a controlled check use Apple’s [background task testing guidance](https://developer.apple.com/documentation/backgroundtasks/starting-and-terminating-tasks-during-development). Record a simulated wake separately from natural delivery.

Check for **Last attempt in background** and inspect the saved dates or review. Verify that returning within 24 hours does not duplicate the request. Repeat with a different active account, a locked phone, expiration during a read and a disabled parent permission. Confirm an interrupted attempt leaves the prior coverage intact. Verify the background launch makes no ChatGPT requests. Never publish credentials, private sources or request logs.

### Review continuity

In the same channel, finish two public commit reviews for the same repository with a gap between them. Open Public GitHub and verify **Review missed period** names the missing interval. Preview it, cancel and reopen. Confirm the gap is still offered. Exclude one commit or interrupt the answer and confirm the start stays put. Complete the whole interval, reopen and check **Since last complete review** picks up at the end of the later review.

Try a busy repository. On a partial result, check the date range under **Preview earlier half**. Stop the read or go offline and verify the current selection stays intact. Retry and confirm a successful preview replaces the selection only inside the sheet. Cancel and confirm the original draft and attachments survive. No preview should send a model request.

### Catch up on a busy public source

Save a question with a check spanning more than 40 public commits. Open the partial result in **Needs you**. Use **Preview earlier half** until complete. Deselect one title and verify **Mark reviewed and continue** disappears. Select all, read both ranges with VoiceOver and cancel. Reopen the original partial result, repeat and confirm. Switch channels. Check that **Saved checks** contains the earlier period and the pending result ends on the original end date. Test disconnection during the new read. After relaunch retry that range only. Check that the saved question and newer composer text survive.

### Review a complete list and attach a subset

Open a complete weekly check with new and previously reviewed IDs. Choose **Original instructions** with another draft present. Select only new commits. Check the count and try **Mark all reviewed and attach selection**. Cancel and confirm the preview stays open. Use the usual attach action and verify no review was saved. Repeat on a fresh check and confirm the combined action. Relaunch before sending. Verify the original wording, previous draft in Saved drafts, partial coverage, selected IDs only and all titles in Saved checks. The next review should start at the last continuous boundary. Check a partial commit list has no combined action. Repeat with VoiceOver and large text.

## Group 4: Signed in, answers and workers

Estimate: 3–4 hours. Sign in again with the eligible account and grant plan usage. Group 1 ended signed out. Use fictional prompts. Every check here uses plan requests. If Blot pauses for a usage limit, stop, record it under step 8 of the sign-in runbook and continue another day.

### Foreground work

- Stream an answer long enough to fill the screen. In both the conversation and worker thread, check that new lines stay visible at the bottom. Scroll back while text arrives. The content you are reading should stay in place. Tap **Jump to latest**, then repeat with VoiceOver on and Reduce Motion enabled. Check keyboard opening and dismissal, very large text, expanding evidence, sending from review with the keyboard closed and switching to a channel with more messages.
- Interrupt an ordinary reply after several lines, before any tool call. With connectivity restored and an empty thread composer, choose **Continue from here**. Check the proposed instruction, ending, model and context with large type and VoiceOver. Cancel and relaunch. Verify nothing restarted. Type a correction and verify the shortcut gives way to your own draft. Clear it, reopen the review and choose **Send and continue**. Verify a single new request, the original partial answer, the separate follow-up, and the unchanged channel draft after relaunch. Check the answer for repetition and missing steps. In a separate run use **Other options → Review retry** and verify the partial text stays out.
- After two interruptions and two explicit continuations of one task, open **Work and results**. Verify the finished version shows only the last part. Enable **Include earlier parts** using VoiceOver and large text, then check all three parts in order and both break labels in the preview and a local text file. Verify prompts, a sibling answer and source titles stay out with source sharing off. Switch versions and back to verify the toggle resets. Check that **Reuse instructions** and **Edit copy** omit automatic continuation instructions while preserving your own corrections.
- Interrupt a stream after the start event but before any words. Verify the thread shows the observed start time and the retry sheet acknowledges that OpenAI started responding. Interrupt again before any response. Delivery should remain uncertain. Retry explicitly and check the old receipt is in the earlier attempt only.

- If a live response ends with a length limit, check that partial text survives reopening, the thread explains the limit and the same request has no retry button. Confirm a sibling can finish and the account remains usable. Use the controlled stream checks for uncommon failures. Do not intentionally exhaust a plan.
- Delay account access and stop a correction while it waits. Verify the saved instruction, **Stopped before sending to OpenAI** and zero model requests for that correction. Reopen and check the retry review. Repeat while the result of a local calculation waits for access. Verify only the original request opened, the calculation stayed on the phone and a second worker finished. Interrupt once after a request opens but before the first response event and confirm Blot reports uncertain delivery.
- In a private test build, delay account access without logging credentials. Turn off **Use in replies** for an included role while a question waits. Confirm the thread explains the hold, the role stays local and reopening **Review retry** shows the updated context. Cancel the review and verify no repeat. Repeat after a local calculation while the follow-up waits. Check that the receipt distinguishes the original request from the result kept on the phone.
- Reply to a plain answer longer than 6,000 characters. Choose **End** and expand **Review text**. Check the omission notice and final sentence with VoiceOver and large text. Cancel, reopen and verify **Beginning** is selected. During streaming, refresh twice past the limit and check that only an explicit refresh advances the ending. On a comparison, changing the part alone must leave **Include previous response** off. Retry after an interruption and verify the complete original remains readable.
- Ask for a long answer with a text attachment. Reply while it streams and leave the saved material review open. Exclude recent messages, then tap **Include newer text**. Inspect **Answer text included** or **Review text** for a long answer. Wait for completion and confirm the included text stays fixed, the exclusion stays selected and the sheet explains that sending starts a new response. Cancel once and verify both the draft and the original answer. Repeat while another task finishes. Confirm the other task stays out of the request. Check with VoiceOver and accessibility text sizes.
- Ask for a streamed explanation. Confirm incremental text appears and successful completion requires the terminal event. Stop reception halfway and confirm the partial answer survives switching channels. Edit a copy without sending. Verify the original remains intact.
- For two completed answers longer than 6,000 characters, choose **Weigh both answers**. Leave the first on **Beginning** and choose **End** for the second. Check the omission notice and final words with VoiceOver at large type. Cancel and reopen to confirm the choices reset. Prepare the mixed selection, relaunch and verify each excerpt in **Review before sending**. Repeat with **Earlier answer** and a single long answer in recent history. Check its opening and prompt stay out of automatic history when the ending is attached. Test a shared answer after its grant is withdrawn.
- Ask for an independent review with a short text attachment. Redirect one worker. Check that **Weigh both answers** appears only after both workers finish. Keep another plain draft in the composer. Review both excerpts with VoiceOver and large text. Expand the follow-up under the correct answer. Inspect the original attachment, enable it and cancel. Reopen and check it defaults off. Enable it again, edit the question and tap **Save draft and prepare**. Relaunch before sending. Check the two linked answers, the saved draft and the original threads. Check the send preview includes the source once and omits the separate follow-up. Remove the attachment and confirm both answers remain. Remove one answer and check **Review before sending** omits both original threads from recent messages. Revise the remaining linked answer and confirm the old link cannot send.
- Ask “Use the calculator to add 12.50 and 7.50, work out 8.25% tax and give me the total.” For a multi-step call, check that VoiceOver reads the step number, operands and result for each equation. Confirm 20, 1.65 and 21.65, one receipt after relaunch and only one follow-up request. Record whether the model actually used the tool. A correct answer alone does not verify a tool round trip.
- Ask “Use the calculator to compare 18, 2 and 4. How far above the median is the average, in percent?” Check the original values on both lines, the median of 4 and average of 8, then a 100% increase from 4 to 8. Record missing or incorrect steps separately from the final answer.
- Ask “Use the calculator to divide 1 by 3.” If called, expect **Calculated on this iPhone**, **1 ÷ 3 ≈ 0.3333333333**, a rounding label and the follow-up status. Verify that the clock milestone stays absent on a fresh install. Terminate immediately after the equation is saved and before the next response begins. Verify delivery remains unconfirmed. Repeat just after the follow-up starts, before any answer text. Confirm the thread preserves the equation and separate start times without claiming completion. Check the retry review, cancel it and verify no third request appears. No equation means the model did not demonstrate tool use.
- Ask Blot to use its UTC clock and give the current time. Expand the assignment. Check the UTC reading and follow-up completion, then reopen the thread after relaunch. With local breakpoints, confirm one validated function call followed by its matching output and one completed response. A plausible answer alone cannot establish tool use.
- Choose an independent review. Correct only one worker while both run. Ask an unrelated question. Verify three independent requests and an unchanged second worker. Try lock, termination, a dropped network and a long reply while reading history.
- Revisit after token expiry with two requests. Verify one refresh, an atomic replacement and restart with the replacement grant. Revoke in ChatGPT. Confirm inference stops on a terminal refresh error. Check a limited account without intentionally consuming a full allowance. No paid fallback.
- On a disposable test account, pause locally at the line after a successful refresh and before replacement storage. Never inspect or print token values. Terminate the app. Reopen it and confirm the account list says **Sign in again**, the draft remains intact and Blot makes no further refresh request until reauthorization. Check the same registration and history after signing in. On a separate pass choose sign-out instead. Confirm the local session clears and Blot warns that remote revocation is unconfirmed. Disconnect the disposable registration in ChatGPT Settings.
- If OpenAI reports `subscription_sharing_user_not_eligible`, check that new requests pause across this workspace after relaunch. Confirm **Check access** offers **Choose account** without prompting for consent again. Verify the rejected task has no retry action. If eligibility changes, check models explicitly. The draft and previous task should stay untouched.
- With a saved grant and an unsent fictional draft, reopen offline. Check that no plan welcome appears before a usable model is selected. If the grant still works locally, expect an inline connection notice and **Reload ChatGPT models**. Restore connectivity and try again. With a slow connection, cancel the model check and retry. Verify both the channel and worker draft survive, the keyboard remains usable at large type, and VoiceOver distinguishes cancelling discovery from stopping an assignment. Check for **models-unavailable** on failure and **models-loaded** on success during private observation. Cancelling alone should produce neither. Never share diagnostics in a public report.
- If the model list or a response returns a usage or availability pause with a Retry-After time, compare the channel and thread notices at large type and with VoiceOver. Check **Manage usage** for a usage limit. Type a draft, relaunch and check both the wait and draft. The end of the wait should restore the manual control without sending or starting a model check. Confirm **Resume requests** keeps the original task blocked and the next draft unsent. Do not provoke a live limit.
- If renewal returns a temporary delay with a valid Retry-After, verify the original held request and the local retry time in both composers. Type a new question, change channels and open a worker reply. Check both drafts after relaunch. Verify Stop remains available, the deadline passes without a request and no blocked task restarts. If needed, reload models explicitly. Check the time at large type and with VoiceOver. Do not induce throttling on a live account.
- If ChatGPT returns an unclassified HTTP 401 or subscription_sharing_invalid_user, confirm the account remains visible and sending pauses after relaunch. Cancel **Check access** and verify the draft remains. Confirm the check and verify only the catalog is requested, with credential renewal if needed. Check that a second failure keeps sending paused and a successful lookup leaves the task untouched.
- After a task stops for sign-in or plan permission, reopen the app. Verify that restoring access in its original workspace sends nothing automatically. With a model ready, choose **Review retry**, read any partial text, turn off recent exchanges and inspect the updated message list. Cancel, then explicitly retry just that worker. Verify the partial answer remains in local history and the other worker stays unchanged.
- Include public commits for a known project. Compare dates and links against the default branch. Try nonexistent and rate-limited sources. Disconnect during retrieval and confirm no further data is sent. Read-only investigation must never cause a write.

### Keep a specialist

Finish a direct reply while another worker runs. Save a specialist with one edited instruction. Verify the other worker continues, the saved profile starts with no transcript, and the sidebar groups it under the correct channel. Check long names and multiline roles in dark mode, at accessibility text sizes and with VoiceOver. Confirm the ink mark never interrupts the spoken name.

Keep a general draft with a file and a separate specialist draft. Relaunch, cancel a send, then review again after changing models. Confirm the right account, model and destination. Send once from another channel. Verify both general drafts survive and the new thread opens. Rename during streaming and reply in the old thread with its original instructions. Archive and restore the channel, then remove the profile and verify prior results remain.

### Move a conversation

In General, ask three plain questions. Set a reminder on the first, exclude the third from context and leave an unsent draft. Open the third answer’s details and choose **Move to new channel**. Expand the first question, include it and cancel. Verify all three are still present. Repeat and confirm. Check the two answers in order, the context exclusion, cross-channel sharing off and the reminder opening its original request in the new channel. Return to General and verify the second question and draft remain. Repeat with VoiceOver and large text. Verify a linked answer stays in its original channel.

### Domain briefs

- In Finance, type “Remind me to check my renewal tomorrow at noon” and use **Keep in brief**. Inspect the suggested time, cancel, then save. Set a generic alert. Change the due time and check that the old alert is gone. Prepare while a draft already exists and confirm it remains unchanged.
- In Design, send a fictional request mentioning an upcoming critique. Check the proposed date and dismiss the suggestion. Verify that Finance details are absent. Save a design decision, enable it in replies, then disable it. Inspect outgoing context with a local breakpoint.
- In the Design brief choose **From Calendar**. Test denial and recovery. Use two isolated test calendars with distinct events. Check only timed upcoming events on the selected calendar appear. Cancel review. Select three events, remove one, review and save. Verify only the two chosen titles, starts and ends survive relaunch, with sharing off. Use Plan together to make an editable draft from both. Confirm no automatic send. Change only one end time during review. Verify the entire batch is rejected. Repeat with permission revoked while the picker is in the background. Verify stale selections cannot be saved and that no Calendar events changed.

### Search across channels

Put a blocked task, an upcoming follow-up and a ready source review in one channel. Expect **Needs you · 2** and **Ready for review · 1**. Turn on the filter and search by the reason shown for the block. Open the thread and return. The block must stay pending. Resolve it, confirm the follow-up leads the preview, then complete the follow-up. Verify the remaining switch reads **Ready for review · 1**. Check both counts at large text sizes and with VoiceOver.

Leave drafts in two channels. Enable result selection for one with a long finished answer. With **Needs you** off, search for a phrase near the end of the answer. Verify a short highlighted excerpt and the channel name at large text sizes, in dark mode and with VoiceOver. Change the query quickly and verify only current matches open. Return to both drafts and confirm neither changed. Reading the result should leave other pending decisions intact.

Mute, archive and revoke selection separately. Each should hide answers from that channel. Confirm a private draft, file body and superseded version never appear as answer matches. Check the existing combined answers UI test for cross-channel navigation with a selected result in the original draft.

### Catch Up

Enable **Allow result selection** in two channels. Start a request in each and switch to a third before completion. Write a draft. Verify that **Channels → Catch Up** lists the two finished answers and that **Open thread** goes to the selected source. Check a muted channel, an archived channel and a channel with result selection off. Keep a blocked task visible in **Needs you**.

Select both results in reverse order. Check their numbers and excerpts at accessibility sizes and with VoiceOver. Prepare a draft in General, relaunch and check the attachments, numbering and third channel’s draft. Repeat with General occupied. Disable sharing on one source after preparing a draft and verify that sending fails until you remove or replace the affected answer.

### Catch up in a private channel

Return to a channel with two updates and a due follow-up. Confirm both counts, the blocked task first and then the overdue reminder after opening that task. Minimize the summary. Open and close the keyboard. Check that the counts return without acknowledging anything. Tap them and verify the original details. Repeat with an incoming answer and a deadline crossing into overdue while minimized. Check that the details return after typing. Inspect at large sizes on a small screen, with Reduce Transparency, Reduce Motion and VoiceOver. Check that a single update without follow-ups still opens directly and can be dismissed separately.

Leave a plain draft while two replies finish in a channel with result selection off. Return and open **Since you left → Catch up on these answers**. Check that nothing starts selected. Let another reply finish. Confirm only the original answers are offered. Select them in reverse order, check VoiceOver numbering, prepare and relaunch. Verify the saved draft, ordered links, original channel and all unread updates. Check that the channel still contributes no answers to **Channels → Catch Up**.

Try **What did I miss?** in a secondary channel. Check only its own pending decisions and results appear. In the first conversation check **Catch me up here** separately from **Catch me up**. Cancel and **Use chat** must leave the question intact. Check empty, muted, large text and interrupted work states.

### One result alert

Return to a channel with two results from the same request, one blocked request, an overdue follow-up and a second one due tomorrow morning. Tap the summary. Check that the decision comes first and both answers share a heading. Open the second follow-up and confirm the brief scrolls to it. Dismiss the brief and open one worker. Back should return to the expanded assignment, with the sibling still unread. Repeat with VoiceOver and the largest Dynamic Type size. Check that **Done** leaves the updates intact. Let another task finish in a different thread while the list is open. **Mark these updates as read** must preserve newer arrivals and leave decisions and follow-ups in Needs you.

Use a sufficiently long request with independent review. Expand it, choose **Alert me in other channels** and choose **When all finish** before granting permission. Switch to another channel in Blot and keep the app open. Expect one generic banner after the last task ends, even for a pair of workers. Check a blocked response and a successful response separately. Leave a draft in the second channel. Tap the banner. If one worker is blocked, expect its thread, even when the primary worker succeeded. Otherwise check that a partial result takes priority over a complete answer. When both succeed, expect the primary answer. Go back and check that the assignment is expanded, the sibling update remains in **Since you left** and the draft in the other channel is intact.

Repeat with **Only if needed**. Let one worker get blocked while the other is still streaming. Check that one banner opens the blocked thread immediately and that the sibling keeps streaming. Let the sibling finish and verify there is no second banner. Repeat with a partial answer, then with two successful answers. Two successes should stay quiet.

Repeat after a cold launch. Before tapping a delivered alert, revise its lead worker or close the empty blocked request. The tap should now open the expanded assignment. Check that it never sends another request or marks a replacement reply as read.

Repeat with permission denied, by returning to the original channel before completion, cancelling the alert, muting results, modifying a worker and backgrounding the app. Check that no result banner appears in these cases. Verify a scheduled reminder for the same request survives the result alert and that deleting the request clears both. Test tapping while a saved answer’s follow-up sheet or file exporter is open. Dismissing the sheet should consume the latest pending tap once.

### Return from the channel list

Leave a draft in a channel with a blocked worker and a due follow-up. From another channel open Channels. Check that VoiceOver names the thread and channel on the status button. Open it and return without resolving the question. Check the shortcut still opens the same thread. Resolve it, reopen Channels and use the clock to open the exact follow-up. Tap the channel name separately and verify the draft. Repeat at accessibility sizes.

With a returned browser page, check that a single review action opens that page. Add an earlier follow-up and verify both the clock and saved page actions work independently. Change a worker attempt during dismissal and check the old shortcut cannot open the replacement.

### Review while work continues

Start a long answer with a text attachment while another question is still running. Reply to the attached task and expand **Messages in this request**. Check the visible messages, enabled brief entries, writing preference, saved file and selected model. Let both answers progress. Verify the preview remains fixed, cancel and check the draft. Open the sheet again to see the updated text. Confirm once and check that later text is retained in the previous version in Work and results. Interrupt the correction and relaunch. Expand **Text that arrived after review** in the original thread. Check that this extra text stays out of **Messages in this request** during retry, including when you choose **End**. Cancel without sending. Repeat with a paused comparison and confirm each selected answer remains a separate opt-in.

### Choose between similar tasks

Start an independent review and a second assignment with the same first sentence. Add a correction to one worker and leave an unsent reply on another. Use **+ → Reply to running task…** and check that the full requests, latest correction, distinct task numbers and source are readable at large text sizes. Check VoiceOver reads the action and assignment together. Cancel by swiping down and verify the draft. Choose a worker with a saved file and confirm that its review appears after the picker closes. Cancel and check the targeted reply remains. Finish a task while the reply picker is open. Choose **Finished · Move draft to thread**. Confirm the thread opens on the completed answer, the correction is unsent and other tasks continue. Go back, terminate Blot and check the thread draft after relaunch. Repeat with a replaced attempt and a partial result. The move should be unavailable in each case.

With recent messages enabled, open the task picker while two plain questions are running. Let one finish. Verify **Review with new answers** appears without moving VoiceOver focus away from the other task. Open the review, finish the second task and expand recent messages. Only the first of these two answers should appear. Cancel and check that the original draft remains unsent.

With an unsent reply already in the thread, choose **Review both drafts**. Confirm VoiceOver reads the task number, prompt and both messages in order. Go back and cancel, then verify each draft remains in place. Repeat and choose **Combine in thread**. Check the thread opens with the full reply followed by a blank line and the channel text. Neither worker should restart. Verify the cleared channel composer and unsent combined reply after relaunch. Let the worker finish during review and confirm you can still combine without restarting it.

Run a chat worker and a public GitHub check in the same channel. Type “stop that” and verify the chooser lists the repository and dates separately from the chat prompt. Check VoiceOver and large text. Stop the public check during pull request lookup. Verify the chat continues, the saved question remains and commits are available after relaunch. Repeat with a completed or replaced check while the chooser stays open. Its row should disable without redirecting the stop to the worker.

Preview a list of at least eight public commits. Exclude the first one. Open **Check linked pull requests** and **Check next 5**. Verify the confirmation omits the excluded ID. Cancel, then confirm. Check the counter and Stop with VoiceOver and large text. Stop midway and verify completed rows remain. Check again and verify the list skips completed IDs. Take the phone offline during a lookup. Confirm the group stops, later commits remain unchecked and successful lookups still open. Verify the selected evidence before sending.

Start a manual channel check with more than 20 commits in the selected dates. Stop during the second page or put the app in the background. Reopen the saved check and confirm that the first page is still available as partial evidence. Deselect one commit and verify **Load next page of commits** disappears. Select all, cancel once, then approve the second page. Confirm VoiceOver reads the repository, dates and possible gaps. Verify only page two loads, no pull request or model request starts and the draft survives. Check that a second interruption still preserves the first page and a successful recovery keeps the partial coverage warning.

Open a channel check with several commits. Deselect one commit, remove one linked lookup and add another. Tap **Save for later**. Open a different channel, relaunch and reopen the original check. Verify the saved choices, original draft and original dates. Nothing should be attached, sent or marked reviewed. Deselect everything and save again. Verify all rows remain unchecked on reopening. Cancel an edit and verify it is discarded. Check that opening a matching alert never reselects an excluded commit. Test the bookmark label and hint in VoiceOver and the toolbar at accessibility sizes.

After stopping during pull request lookup, reopen the saved check. Review the completed count. Deselect a commit and verify **Resume pull request checks** disappears. Select all again and verify the confirmation names the repository and only outstanding IDs. Cancel and check that the selection stays intact. Choose **Continue in channel**, switch channels and reopen after completion. Check the original question, unrelated draft and previously loaded pull requests. Repeat with VoiceOver and large text. A completed lookup with zero linked pull requests should count as checked.

With a pending paired browser read, use **Open browser controls**. Verify the same job opens and no stop request is sent. Dismiss the controls and confirm the stop command has cleared. Repeat with a read-only ticket, an expired grant and a scheduled job. Check for reconnection or local instructions. Request a stop only with an active grant and verify a lost response leaves the stop unconfirmed.

Finish a task in the stop picker and confirm its row becomes unavailable. Type “stop the review” with one worker left and cancel the choice. Confirm the worker continues.

With a private test workspace, terminate Blot as soon as the task chooser appears. Relaunch and verify the correction is still addressed to Blot. Repeat after selecting a task with an attachment, while the reply review is open. The correction should return addressed to that task. Verify no review choices or automatic send survive. In a separate run, type a reply in the thread while a different draft is in the channel. Terminate on the review screen and check both drafts.

### Reply to a comparison

Compare two answers from different channels. Reply to the comparison. Check the previous response and both numbered answers start off. Turn on the previous response, check **Messages in this request**, then select the second excerpt and cancel. Reopen and confirm all three are off. Disable sharing in the first source channel. Return and check that Answer 1 is unavailable and Answer 2 still has its original label. Review the second excerpt, select it and send the reply. Check that the other draft stays unchanged. On the next reply, send without selecting an excerpt. Earlier conversation text may still quote the sources.

While two answers are streaming, steer one comparison with **Only include totals**. Open **Review newer text** while the previous response is selected. Confirm that switch resets and the numbered choices stay unchanged. Leave the response off and send. Verify late text remains in local history, the other worker finishes normally and only the selected excerpts are sent.

#### Retry a comparison reply

Interrupt the correction after text arrives. Relaunch and open the same task. Leave a separate draft in the channel. Choose **Review retry** and verify that the previous response and numbered excerpts all start off. Expand the partial answer and check that it stays out of **Messages in this request**. Select only the second excerpt. Cancel, reopen and verify the choices reset. Confirm once. Check that the first excerpt remains unavailable, the draft survives and the interrupted text appears only under **Earlier attempt**.

Repeat with both sources unavailable. Check the warning about quotations and compare **Review text** to the message preview with **Include previous response** on and off. Test VoiceOver and accessibility text sizes. Verify that a retry of the original comparison still requires all source excerpts.

## Group 5: Signed in, history, reuse and reminders

Estimate: 2–3 hours, plus reminder waits. Stay signed in and reuse the answers from Group 4. Keep notifications allowed.

### Find a passage in an earlier answer

Open a finished result and tap **Compare answers**. Search for another finished report in this channel. Check VoiceOver and accessibility sizes for the two version labels, a single insertion, a deletion, repeated lines and a changed paragraph. Expand each answer, go back and choose an earlier version of the same worker. Confirm a long report shows the first-difference label. Compare identical text. Verify neither the current draft nor exported answer includes the comparison and other channels never appear.

Use a long answer and two revisions that repeat one phrase near the end. Search for it in **Work and results**. Check that each matching version appears once, the excerpt shows the phrase at large text sizes and VoiceOver announces the version. Open the earlier finished answer and choose **Make a follow-up**. Verify the filter, clear it to recover every passage, then choose the second of two identical lines. Cancel and check that no draft changed.

Choose **Select several**. Use VoiceOver to select identical passages and another passage under a different search. Check selection announcements, order and the eight-item limit at large text sizes. Review, edit a line and date, go back and add a passage. Verify retained edits, distinct suggested times around an imported event and the warning for a manually repeated time. Cancel and confirm no changes. Repeat and save. Relaunch and verify the private entries in the original channel, their source links, the unchanged draft and absence of new alerts or Calendar events.

Search for a saved pull request title. Expand **Review sources**. Check the destination and return to Blot. Save the answer with source inclusion off and compare its plain text with the original answer. Repeat with inclusion on and verify the links.

### Reuse instructions from an earlier version

Finish a request, correct it twice and leave an unrelated plain draft. Open **Work and results** under the channel title, select the middle version and tap **Reuse instructions**. Verify the version number, sample answer and corrections through that version. Close without saving and check the old draft. Repeat, edit the new instructions, then save the old draft and prepare the new one. Relaunch and check both drafts, prior versions and the absence of new requests. Verify that no answer text, attachment or other worker’s instructions were copied. Try a second channel, an archived channel, a partial version and an attachment already in the composer. Check VoiceOver and accessibility text sizes. For an attached repository, confirm **Review fresh commits** requires reviewing dates before a new read.

### Reuse a report outline

Open two different finished versions of a report with Markdown headings. Choose **Keep this outline** on the earlier version. Confirm the editor shows the earlier titles in order, the correct channel, no report paragraphs and **Use in replies** off. Edit a heading and save. Reopen the channel brief, check the wording, enable the entry and inspect **Review before sending**. Verify another channel stays unaffected. Forget the procedure and confirm the original report remains readable.

### Reuse the format of a saved version

Choose an earlier finished version of a revised answer under **Work and results**. Set a weekly reminder. Revise the answer again and open the reminder. Verify the original version and instructions. Check **Use this format** starts off. Turn it on and expand **Text to include** with VoiceOver and accessibility text. Prepare a draft with another plain draft already open. Reopen Blot, check the saved draft and review the example above the composer. Confirm the request preview omits the rest of the original assignment and retains unrelated eligible history. Remove the example and verify normal history returns. Nothing should send during these steps.

### Find an example by weekday

In a channel with several completed answers from the same day last week, type “Use last Friday’s format for this week’s report” with the appropriate weekday. Check the resolved date, channel and zone. Compare two revisions by time and preview their excerpts using VoiceOver and accessibility sizes. Cancel once. Try a day with no matching answer. Choose **Continue without an example** and verify nothing sends. Restore the original phrase, attach a version, reopen Blot and check both the draft and the example. Check removal returns the ordinary composer action.

### Remember a correction in one channel

Follow a finished answer with “Only show changes customers can see. Put the screenshots first.” Check that the shortcut appears after the revised answer finishes. Choose **Just this time** and check that the existing preference is unchanged. Expand the request, choose **Keep as writing preference**, edit the text and replace the rule. Check the channel name, saved wording and Undo with VoiceOver and large text. Expand and collapse the result, then undo. Verify the original rule and its source after relaunch.

Save again from a worker thread. Check the next request preview in that channel and another one. Only the first should include the new rule. Verify a question, a running correction and a time-only plan never prompt to save. Change the preference separately and confirm that an older Undo cannot overwrite it.

### Repeating a report by hand

After a correction, type “Do this every day at 09:30 in America/New_York”. Check VoiceOver reads **Review daily reminder**. Check the preview, local time and correction. Cancel and verify the draft remains. Confirm, relaunch and edit in Reminders. Daily should have no weekday field. Switch to Weekly and back, verify only one pending alert and open it after revising the answer. Expect the original instructions and no model call. Check an existing weekly alert still opens with its original weekday.

After a correction, type “Do this every Friday. Only bother me if something changed.” Verify that the composer announces **Review weekly reminder**. Check the sample, 9 AM suggestion, time zone and disclosure that every week gets an alert. Cancel and deny permission in separate attempts. The draft should survive both. Try again, change the time and confirm. Check that only the matching draft clears and no request is sent. Repeat with an existing alert and verify the replacement time. Attach a file or address one worker directly and confirm Send retains its ordinary meaning.

With the phone set to Los Angeles, try “Do this every Friday at 00:15 in UTC”. Verify a Friday picker in GMT and a Thursday local preview, including the correct date. Edit the time and check both update. Save, relaunch and verify the same instant under **Reminders**. Repeat with “at noon” and no zone. Check the picker uses local noon. “At 5” alone should leave the composer on Send.

In **Work and results**, choose an earlier finished version and tap **Remind me about this version**. Confirm the version, answer and instructions at large text sizes and with VoiceOver. Update its time under **Reminders**, add a later correction and relaunch. Tap the notification. Check the original answer and instructions appear without the later correction. Confirm the lock screen contains no prompt or answer. Replace the reminder from a different version and verify there is still only one pending alert. Repeat with the Friday shortcut.

1. Set a weekly reminder on a finished report with a correction. Tap its notification. Check that **Revisit request** shows the result and both instructions. For independent reviews, choose a thread and confirm each keeps its own edits. Open the original request without starting a job.
2. With a draft underway, verify you can read the result without replacing the existing draft. With an empty composer, edit the instructions and choose **Use as draft**. Relaunch and check the text. No file, linked answer, source selection or search permission should carry over.
3. Repeat for a complete public GitHub review. Choose **Review fresh commits**. Verify the dates cover the earliest missed period. Confirm no read begins until **Preview commits**. When only previously reviewed IDs return, save the quiet check and look under the channel title for **Saved checks**. Verify no model usage, no extra message and no draft loss.
4. With network access off, save a failed check. Confirm the next preview still includes that period. Test a partial read the same way. Disconnect the source and return through the reminder. The sheet should offer only a draft. Remove the weekly alert in **Reminders**.

### Returning from a reminder

Tap a reminder while editing a brief entry from an assignment. Finish or cancel the edit. Confirm the original change survives if saved and only then does the reminder open its destination. Repeat with an attachment review and a sign-in sheet. Declining a review must never send the message. A completed or deleted follow-up should leave the current thread visible. A reminder in another workspace should leave that workspace closed. Try a reminder for an archived channel and confirm it opens the intended item without starting work.

### Read aloud

Check a short answer and a long multilingual reply, including a second worker. Verify only the selected finished answer plays. Check pause, resume, progress, replay, Stop, swipe dismissal, an unavailable voice, VoiceOver, large text, dark mode and Reduce Motion. Confirm audio stops on device lock, app switching, interruptions and headphone removal. It should stay silent until tapped again. Check that no microphone request, network request to OpenAI or saved audio file appears.

## Group 6: Leaving Blot during a response

Estimate: 60–90 minutes. Stay signed in. Keep the iPhone on power with Background App Refresh on. These checks lock the phone or go to the Home Screen mid-response.

### Finish one open response

On a private Mac use `python3 scripts/sign-in.py --verify-continuation`. For a signed Debug build on an iPhone, use the launch argument `--verify-continuation`. The simulator alone cannot prove actual iOS scheduling. Use a test account with a plan grant. These requests use the account’s allowance.

1. Start a long text response with independent review. Open one worker thread after text starts. Choose **Try to finish if I leave** and confirm **Allow once** or **Just this reply** if the review has also started. Check that declining or turning it off leaves the foreground stream running.
2. With permission active, switch to another app. Return after a few seconds. The independent worker should pause. If the selected response finished, check its text and status. Otherwise it can continue in the foreground until your next exit. Check the separate drafts and the earlier instruction.
3. Repeat with a response long enough to exceed the system allowance, then separately with a locked phone and with force quit. On relaunch, verify completed text or the last checkpoint and a paused request. Check that no new request starts. Ordinary suspension, denial and cancellation can all occur.
4. Verify that steering, stopping, changing accounts or deleting the assignment ends the permission. Confirm no device-clock operation or automatic second request starts while away. Test without the flag to verify that all open streams pause.

#### Keep two open replies together

With the same private flag, start a request with **Add independent review** and wait for both replies to start. Open either thread, choose **Try to finish if I leave → Both replies** and check that both threads let you revoke the same permission. No alert toggle should appear while both replies are pending. Start an unrelated request, then leave Blot. The unrelated request should pause.

Check both completion orders. If iOS allows enough time, review both results in the original channel. If time expires after one finishes, check its complete answer and the saved partial text of the other after relaunch. If ChatGPT asks for the clock or calculator while away, check that the blocked reply names the tool after relaunch. Verify no tool ran, no result went back to OpenAI and the other reply could still finish. Open **Review retry** and cancel. A retry starts a fresh request and may use the plan again. Stop either worker before leaving and check that extra time is off for both. If one reply finishes while the confirmation is open, approving the stale pair must fail. A new attempt needs fresh consent.

#### Prepare a waiting device result

With a blocked clock or calculator request from the previous check, relaunch and tap **Open thread**. Leave a reply and confirm Blot never overwrites it. Clear it. Choose **Read clock and draft reply** or **Calculate and draft reply**. Verify the UTC time is from this tap or check each equation. Check VoiceOver reads the receipt and the draft. No model request should start. Return to the channel and check the sibling answer and unrelated draft. Quit and reopen again. The result and reply should survive together, with no second tool action. Edit or discard the reply. To continue, send it explicitly and verify a new response in this worker only. Repeat with a closed or replaced task and verify the pending action disappears.

#### Optional alert while away

With extra time active, confirm **Alert me if it finishes while I’m away** starts off. Turn it on and grant notification access. Leave Blot before the response finishes. If iOS allows enough time for a result, expect one generic alert with no channel name or message text. Tap it and verify the saved worker thread opens with the other worker paused. Check that a blocked response requests attention without disclosing its contents.

Repeat with the switch off, with permission denied, after muting the channel and after returning before completion. Check for no banner. Stop the response while the authorization request is outstanding and verify that a late grant cannot enable a later response. Check that expiration ends extra time once and causes no automatic retry. Use VoiceOver and large text to check both controls.

## Group 7: Private host and paired browser

Estimate: 3–4 hours, plus scheduled reads. Do these last. Pairing the private Mac host with the Debug build is the largest setup change. Stay signed in.

### Review a saved page

1. In a channel with a draft, choose **+ → Attach from Files** and open a finished public [browser snapshot](../Host/README.md). Check the unverified source, timestamp, truncation label and selectable text with VoiceOver and large text.
2. Tap **Later** and verify the draft is unchanged. Start typing. The review shortcut should leave the composer and remain available under **+**. Switch channels and relaunch. Verify the page appears only in the original channel.
3. Attach a plain text file. In **+ → Review saved page**, verify that Attach is unavailable and explains why. Cancel a discard. Confirm both copies remain.
4. Remove the text file. Attach the saved page and check its contents from the composer. No message should have been sent. Reopen the app and remove the attachment. Import it again and discard the preview. Verify the original file still exists.

### Scan a private invitation

Use a private terminal with [QR output](../Host/README.md#scan-an-invitation). Disable recording on both devices. Confirm the camera prompt appears only on **Scan invitation**. Deny once, check manual entry, then allow access in Settings. Scan a QR code with a normal URL and confirm no browser or network request starts. With two invitations visible, tap the second code. Check the computer, job and expiry with large text and VoiceOver. Cancel and verify the code still works. Connect and confirm no browser job starts before page approval. Try a reused code, an expired invitation and a different job when reconnecting. Confirm a scan for the wrong saved job leaves the correct invitation usable. Check that no camera prompt appears in ordinary chats.

### Return to a different channel during a private browser read

In a Debug browser job with **Choose a screen**, keep Blot in front and let the screen expire without handing it back. Confirm that the controls disappear, the channel stops offering screen selection and only the original job is checked. Take the host offline before another expiry. Verify the job remains reserved without a result or an automatic handback. Check that turning off saved access after recovery cancels the pending status check.

Confirm two future reads in different channels, with the second due first. Relaunch and expand **Scheduled reads**. Check time order, Dynamic Type and VoiceOver. Only the channel, public domain and local time with zone should appear. Open one and verify the original draft. Keep the computer offline and check the due row shows **Awaiting confirmation** before it moves to **Needs you**. Confirm the read never counts as running without a host update.

During a confirmed browser read, expand **Working**. Check the domain and confirmation time. A scheduled read, unconfirmed start, screen waiting for input or pending stop must stay out of the running count. Leave the host offline. After 90 seconds without a confirmation, check the next sidebar refresh shows recovery in Needs you. A tap on the original read must never start a replacement job.

With the [Debug private browser](../Host/README.md#pair-a-debug-iphone-over-private-https), approve one public read with **Reconnect after closing**. Switch to a second channel, leave a draft and terminate Blot. Reopen before the key expires while the original host listener is running. Expect the second channel and draft to stay selected. Open Channels and look for the globe on the first channel. Review the returned page without attaching it. No model request should occur.

Repeat with reconnection off and confirm there is no automatic retrieval. A saved key from the older, channel-only flow should wait for its original channel. Try an archived channel and an account switch. Neither should trigger a new check of the inaccessible job. A restarted listener requires a fresh code for the same ID. Verify that archived, completed and expired jobs do not get started again.

#### An uncertain browser result

Lose the connection after submitting a read. Reopen after 90 seconds and find **Browser start unconfirmed** in **Needs you**. With a previously running job, verify the hostname and last confirmed time. Switch accounts and confirm the entry stays in the original workspace. Reconnect to the same ID and verify that a current status clears the stale prompt without resubmission.

Interrupt the connection after asking Blot to stop. **Browser stop unconfirmed** should survive relaunch even when the last screen was waiting for you. Check status from a new invitation. A completed page still goes to review. A confirmed stop clears the prompt. Separately stop the host outside Blot and confirm the unexpected interruption stays visible until dismissed. Check large text and VoiceOver for each status.

Interrupt the connection during **Hand back this screen**. Relaunch and check that **Browser handback unconfirmed** replaces the prompt to choose a screen. Reconnect to the original job. A fresh paused response should restore controls only with an active control grant. Check that a completed read preserves the chosen image, a second draft stays selected and relaunch sends no handback command. Try VoiceOver at the largest text size.

### Temporary browser disconnect

In a private Debug build, fill the eight status slots with unexpired reads. Try a ninth read with **Reconnect after closing** and **Save question with this read**. Verify a storage warning, no host submission, the untouched question and all eight earlier keys after relaunch. Let one job finish, then try again with a valid invitation. Verify the saved question and the new result after reopening.

Start two page reads in separate channels. Interrupt the network briefly during status checks and bring it back while both grants are valid. Check **Reconnecting…** at large sizes and with VoiceOver. Verify the original results reach the right channels without a new invitation. Repeat with a longer outage. After two automatic retries, check the original job manually. Confirm no repeat start, stop or handback. Expired access must require a fresh invitation.

### Independent scheduled read

Use [an independent invitation](../Host/README.md#close-the-terminal-before-a-scheduled-read). Check the time, computer, page, continuing access disclosure and button with VoiceOver and large text. Schedule for five minutes ahead, confirm the receipt, close the pairing terminal and quit Blot. Verify one public fetch after the due time. Reopen Blot and reconnect to the same ID for review. Verify no message or automatic attachment. Repeat with a second job and use the computer’s stop command before the due time. Confirm zero fetches for that ID. With a standard invitation, confirm closing the terminal with Control-C still cancels pending reads.

Schedule an independent read far enough ahead to restart your private test computer. Restart before dispatch and restore Docker. Reconnect using the same job ID. Check **Scheduled read paused**, Needs You and the preserved draft, including after relaunch. Follow [computer recovery](../Host/README.md#recover-a-scheduled-read-after-restarting-the-computer). Check status again before the deadline. Confirm the warning clears and the original time remains. Verify one fetch and a single reviewable result.

Run the private host with `--independent --allow-return`. Pick a time beyond the ten-minute pairing window and enable **Reconnect after closing**. Check the displayed expiration, schedule once, switch channels, type a draft and terminate Blot. Keep the pairing terminal open. After the read, reopen Blot in the other channel. Verify the original channel receives the result without a code, the draft stays put and no stop or start is possible with the saved key. Repeat without opting in and verify the phone needs a new invitation after ten minutes. Closing the listener should end network access and leave the independent read intact.

For the [background option](../Host/README.md#leave-results-available-after-closing-the-terminal), schedule two independent reads with recovery. Type `keep` before confirming the second and verify the computer waits. After both are confirmed, type `keep` again and wait for confirmation. Close the terminal and Blot before either read starts. Check both results arrive on relaunch without typing another code. Repeat and end background access to the first job from the computer before relaunch. Confirm only the second result arrives and the first job still has its evidence on the computer.

Keep Blot open across handoff. Reopen the independent job before the original pairing expires. Verify that checking controls resolves to **Read-only access** with instructions for stopping on the computer. With a second reservation, leave the sheet open and tap Stop just after the listener changes. A direct read-only refusal must leave the read scheduled and clear the stop warning. A dropped reply must retain **Stop unconfirmed** across a status refresh and relaunch. Neither case should dispatch a second stop.

For another opted-in independent read, terminate Blot and close the pairing terminal before the read. After evidence arrives, [reopen the read-only window](../Host/README.md#reopen-a-read-only-window) before the original deadline and relaunch Blot. Confirm the original key works without a code, the correct channel receives the result and the expiration stays fixed. Repeat after forgetting the key and verify the phone needs fresh pairing.

For two simultaneous independent reads use two `--page` arguments and separate channels. Close Blot and the listener before the chosen time. Confirm both job directories contain finished evidence before requesting status. Release both test containers, then reconnect with two `--resume` arguments. Review in reverse order and verify each page, draft and channel. Neither review should start another read.

### One scheduled browser read

With the [private host](../Host/README.md#schedule-one-public-read), pair once without the scheduling flag. Verify there is no time picker. Pair with the flag and schedule one public page for a few minutes ahead. Check VoiceOver, large text and time zone. Close Blot before the read and confirm no page has been fetched yet. Return after the chosen time. Open **Needs you** and tap the scheduled read. Check the timestamp and review the page before attaching. Close the review and confirm the row persists across relaunch. Keep the page for comparison and verify the row clears. Repeat with result muting enabled and check the ready row stays hidden. The original draft and other channels should stay untouched.

Schedule another read a few minutes ahead with recovery. Reopen Blot while the phone is offline. After the quick retries, verify the job shows when Blot will check again. In the details, verify **Check now** is available. Reconnect the phone before the due time and stay in a different channel with Blot open. Confirm the receipt arrives in the original channel without another submission. Repeat with the phone offline through the first due check. Restore access within three seconds. Verify the same result arrives once and the draft in the other channel survives. Repeat with **Check now** before the due time. Check that the original schedule remains intact.

Repeat with a time beyond the ten-minute credential lifetime. Reconnect with the same job ID after expiry. Stop before the chosen time and verify there is no fetch. On another job suspend the computer until more than a minute past the due time. Confirm the missed read is visible in **Needs you** after checking the job. Tap it to open the original channel, then reopen Needs you. The item should remain until explicitly dismissed. Verify the draft survives, no replacement starts and a stop confirmed after your request in Blot stays out of the list. With result muting enabled, a returned page should have a review button without replacing the channel preview with a page summary.

Add `--allow-return` to the scheduling command. Choose a time over ten minutes away. Enable **Reconnect after closing** and confirm the displayed deadline is one hour after that time. Keep the host awake. Switch channels, type a draft and terminate Blot. Reopen after ten minutes, before the read. Check that only status access remains. Relaunch after the scheduled time and verify the page returns to its own channel without another code or an automatic send. Check the other draft. Repeat with recovery off, with Keychain unavailable and with a saved key past its deadline. Confirm each requires fresh access. Try local cancellation with the job ID while the listener remains open.

Save a short page for comparison. Schedule the same address and enable **Keep matching reads quiet**. Confirm no extra prompt appears for a newer matching result. The globe still opens both captures. Check the channel label with VoiceOver. Confirm the draft preview and any unrelated decisions survive. Forget the saved copy and confirm the incoming page returns to **Needs you**. Repeat with the option off, a changed title, a truncated result and a missed read. Check the setting is absent for a different page and resets on a new reservation.

### Compare two page copies

Keep a finished snapshot for comparison. Relaunch with a draft and import a second copy of the same address. Verify both dates and the first difference with VoiceOver and large text. Try matching truncated excerpts, an older timestamp and a different URL. Check that only matching addresses show comparisons. Cancel replacement and verify the first stays under the channel title. Attach the second copy and check the first stays out of the request. Forget the comparison and verify the attached copy remains.

On a paired Debug device, keep a comparison copy and save a question with the next read of that page. After a change, open **Ask about changes** with a new plain draft in the composer. Verify the original question appears. Switch to **General comparison**, then back to **Saved question**. Check VoiceOver reads the selection and the question. Prepare and relaunch. Verify the newer draft is saved and both copies remain accessible. Repeat with **General comparison** and check the saved question remains linked to the read.

Repeat with two different snapshots and a plain draft. Choose **Ask about changes**. Inspect the first difference and both reported times. Check that a title-only change omits body text. Choose **All captured text** and verify the 32 KB limit. Go back without preparing and check the old draft. Repeat with **Save draft and prepare**, then relaunch. Verify the old draft, unsent question, exact attachment and both originals. Check that no viewport data or job IDs entered the attachment. Discard the incoming page and remove the saved comparison. Verify the draft copy still opens and can be removed. Check VoiceOver and accessibility text sizes on the review and preparation buttons.

Choose **Around a phrase** with repeated words far apart in both copies. Select different occurrences with VoiceOver, check the match numbers, and confirm only the chosen excerpts appear. Change the phrase and check that both counters reset. Test one missing match on a truncated copy, no matches in either, and literal punctuation. Check keyboard dismissal and large text. Prepare, relaunch and verify the attachment and original copies. No new host or model request should occur.

After an authorized send, search for the source address in **Work and results** and **Channel files**. Check the comparison disclosure matches the text that was sent. Confirm the export omits the additional source link by default. Include it and verify the export adds the URL and an unverified label without appending any attachment text.

### Choose a screen while a second job runs

Use the [private inspection setup](../Host/README.md#choose-a-screen) with two approved pages. Keep a draft in each channel. Enable screen selection and reconnect on the long page only. With VoiceOver and large text, read the nearby text, move down once and enlarge the image. Verify the second job finishes independently. Relaunch and confirm saved access permits viewing only. Pair again for the original job with inspection enabled and hand back the same screen before expiry. Verify the final image, original URL and unchanged draft. Check that **Page text** starts at the beginning. Choose **Excerpt** and compare the words with the nearby text from the last screen. Check **Later** and relaunch. Expect both options again with page text selected. Choose **Excerpt**, attach it and reopen the draft. Only the excerpt and source details should appear in the outgoing text preview. The image remains available locally. Confirm no request was sent and the second draft is intact. Repeat with a timeout and confirm no attachment, replacement read or message.

### Return to a private browser question (Debug)

Share a direct English Wikipedia article link and a question from Safari. Keep only the link as the attachment. Use a Wikipedia invitation and confirm **From this draft** offers the exact address. Tap the link and verify that no read starts until you explicitly approve. When the page returns, choose **Later**, relaunch and open the page review. Verify **Replace link** keeps the question and adds the reviewed page. Check another address, an article excerpt and a link with a query. None should be replaceable. Repeat with two standalone article links in a plain question. Check VoiceOver distinguishes them and that the computer receives only the approved address.

Schedule a read with a saved question and let the host miss the deadline. Check status, relaunch and open the item in Catch Up. Cancel **Reopen saved question**. Both the notice and your current text should remain. Choose **Save draft and open**, then relaunch. Confirm the original question is editable, the other draft remains in Saved Drafts, the notice is gone and no host request was made during recovery. Repeat after deleting the question and verify the shortcut disappears.

Follow the [private pairing instructions](../Host/README.md#pair-a-debug-iphone-over-private-https). Start with a plain draft and turn on **Save question with this read** and **Reconnect after closing**. Schedule a supported page, write a second draft, switch channels and reopen after the read. Verify that the selected channel and its composer stay put. In **Needs you**, review the original question and page address. With VoiceOver and large text, distinguish **Attach to saved question** from **Attach**. Choose the former and verify the original draft and reviewed page appear together, the second draft is saved and nothing sends. Repeat after deleting the saved question and check the shortcut disappears.

## Results

Copy this table into your private notes, or fill it in on a branch. Use the same revision for a whole group where you can. Notes hold only the error category, the limitation and which step failed. Never paste account identifiers, callback URLs, response text or logs.

| # | Group | Check | Result | Date | Revision | iPhone model and iOS | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 1 | [Sign-in without a phone](#sign-in-without-a-phone) | | | | | |
| 2 | 1 | [Verify just the connection](#verify-just-the-connection) | | | | | |
| 3 | 1 | [Observe a private session](#observe-a-private-session) | | | | | |
| 4 | 1 | [Check the signed-out browser handoff](#check-the-signed-out-browser-handoff) | | | | | |
| 5 | 1 | [Before sending](#before-sending) | | | | | |
| 6 | 1 | [Plan acknowledgement and model choice](#plan-acknowledgement-and-model-choice) | | | | | |
| 7 | 1 | [Optional cited search check](#optional-cited-search-check) | | | | | |
| 8 | 2 | [A role of your own](#a-role-of-your-own) | | | | | |
| 9 | 2 | [Saved drafts](#saved-drafts) | | | | | |
| 10 | 2 | [Save a draft with an alert](#save-a-draft-with-an-alert) | | | | | |
| 11 | 2 | [Reuse a brief](#reuse-a-brief) | | | | | |
| 12 | 2 | [Repeating follow-ups](#repeating-follow-ups) | | | | | |
| 13 | 2 | [Alerts during editing](#alerts-during-editing) | | | | | |
| 14 | 2 | [Plan the next day](#plan-the-next-day) | | | | | |
| 15 | 2 | [Update a prepared draft](#update-a-prepared-draft) | | | | | |
| 16 | 2 | [Plan my day](#plan-my-day) | | | | | |
| 17 | 2 | [Review in Calendar](#review-in-calendar) | | | | | |
| 18 | 2 | [Review text from a photo](#review-text-from-a-photo) | | | | | |
| 19 | 2 | [Share from another app](#share-from-another-app) | | | | | |
| 20 | 2 | [Dictation](#dictation) | | | | | |
| 21 | 2 | [Open a local review from the first conversation](#open-a-local-review-from-the-first-conversation) | | | | | |
| 22 | 2 | [Local behavior](#local-behavior) | | | | | |
| 23 | 3 | [Public documentation without an account](#public-documentation-without-an-account) | | | | | |
| 24 | 3 | [Public read across a channel switch](#public-read-across-a-channel-switch) | | | | | |
| 25 | 3 | [Review a question while another draft is open](#review-a-question-while-another-draft-is-open) | | | | | |
| 26 | 3 | [Check a public source on return](#check-a-public-source-on-return) | | | | | |
| 27 | 3 | [Check a weekly public source](#check-a-weekly-public-source) | | | | | |
| 28 | 3 | [Verify a public change alert](#verify-a-public-change-alert) | | | | | |
| 29 | 3 | [Verify a background public read](#verify-a-background-public-read) | | | | | |
| 30 | 3 | [Review continuity](#review-continuity) | | | | | |
| 31 | 3 | [Catch up on a busy public source](#catch-up-on-a-busy-public-source) | | | | | |
| 32 | 3 | [Review a complete list and attach a subset](#review-a-complete-list-and-attach-a-subset) | | | | | |
| 33 | 4 | [Foreground work](#foreground-work) | | | | | |
| 34 | 4 | [Keep a specialist](#keep-a-specialist) | | | | | |
| 35 | 4 | [Move a conversation](#move-a-conversation) | | | | | |
| 36 | 4 | [Domain briefs](#domain-briefs) | | | | | |
| 37 | 4 | [Search across channels](#search-across-channels) | | | | | |
| 38 | 4 | [Catch Up](#catch-up) | | | | | |
| 39 | 4 | [Catch up in a private channel](#catch-up-in-a-private-channel) | | | | | |
| 40 | 4 | [One result alert](#one-result-alert) | | | | | |
| 41 | 4 | [Return from the channel list](#return-from-the-channel-list) | | | | | |
| 42 | 4 | [Review while work continues](#review-while-work-continues) | | | | | |
| 43 | 4 | [Choose between similar tasks](#choose-between-similar-tasks) | | | | | |
| 44 | 4 | [Reply to a comparison](#reply-to-a-comparison) | | | | | |
| 45 | 4 | [Retry a comparison reply](#retry-a-comparison-reply) | | | | | |
| 46 | 5 | [Find a passage in an earlier answer](#find-a-passage-in-an-earlier-answer) | | | | | |
| 47 | 5 | [Reuse instructions from an earlier version](#reuse-instructions-from-an-earlier-version) | | | | | |
| 48 | 5 | [Reuse a report outline](#reuse-a-report-outline) | | | | | |
| 49 | 5 | [Reuse the format of a saved version](#reuse-the-format-of-a-saved-version) | | | | | |
| 50 | 5 | [Find an example by weekday](#find-an-example-by-weekday) | | | | | |
| 51 | 5 | [Remember a correction in one channel](#remember-a-correction-in-one-channel) | | | | | |
| 52 | 5 | [Repeating a report by hand](#repeating-a-report-by-hand) | | | | | |
| 53 | 5 | [Returning from a reminder](#returning-from-a-reminder) | | | | | |
| 54 | 5 | [Read aloud](#read-aloud) | | | | | |
| 55 | 6 | [Finish one open response](#finish-one-open-response) | | | | | |
| 56 | 6 | [Keep two open replies together](#keep-two-open-replies-together) | | | | | |
| 57 | 6 | [Prepare a waiting device result](#prepare-a-waiting-device-result) | | | | | |
| 58 | 6 | [Optional alert while away](#optional-alert-while-away) | | | | | |
| 59 | 7 | [Review a saved page](#review-a-saved-page) | | | | | |
| 60 | 7 | [Scan a private invitation](#scan-a-private-invitation) | | | | | |
| 61 | 7 | [Return to a different channel during a private browser read](#return-to-a-different-channel-during-a-private-browser-read) | | | | | |
| 62 | 7 | [An uncertain browser result](#an-uncertain-browser-result) | | | | | |
| 63 | 7 | [Temporary browser disconnect](#temporary-browser-disconnect) | | | | | |
| 64 | 7 | [Independent scheduled read](#independent-scheduled-read) | | | | | |
| 65 | 7 | [One scheduled browser read](#one-scheduled-browser-read) | | | | | |
| 66 | 7 | [Compare two page copies](#compare-two-page-copies) | | | | | |
| 67 | 7 | [Choose a screen while a second job runs](#choose-a-screen-while-a-second-job-runs) | | | | | |
| 68 | 7 | [Return to a private browser question (Debug)](#return-to-a-private-browser-question-debug) | | | | | |

## Optional iCloud sync

Needs a build with an [iCloud container](sync.md#enable-sync-in-your-own-build) and two devices on one Apple Account. Follow [the sync walkthrough](sync.md#verify-on-devices). Confirm it is off after install, that turning it off keeps history, and that neither device gains the other’s ChatGPT sign-in.
