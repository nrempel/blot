# Using Blot

[Run the app](install.md#run-locally) · [Check current limitations](#development-status) · [Privacy and recovery](privacy.md) · [Optional iCloud sync](sync.md)

## How it works

| | What Blot does |
| --- | --- |
| **Your plan** | Sending requires explicit authorization to use an eligible ChatGPT plan. The sign-in sheet summarizes what is sent; **Settings → Privacy** lists the details. [Auto](#send-and-steer) picks a model and effort for each request, or you can choose a model per channel. Blot pauses at usage limits. Chat never falls back to an API key. |
| **Your data** | History and drafts stay on your iPhone by default, and credentials stay in Keychain. Requests go directly to the providers you use, with the context and evidence you enable. Sharing across channels is off by default. Optional [iCloud sync](sync.md) excludes sign-in. |
| **Your time** | Choose per-channel alerts and set quiet hours. [Checks on return](#check-for-changes-when-you-return) distinguish “no changes” from “couldn’t check.” Reminders bring you back to a request; they don’t act for you. An eligible foreground-started response can ask iOS for continued processing, but iOS can refuse or stop it. |
| **Your documents** | Choose **Keep this updated** to [keep a document in a channel](#keep-a-document-updated). Updates happen while Blot is open. Each dated version links to its sources, and Blot doesn’t overwrite text you edited without asking. |

## What can I try today?

| Access | What you can try |
| --- | --- |
| **No account** | Draft across channels, [reuse a private brief](#reuse-a-brief), or try the [fictional personal tour](install.md#run-locally). In **Needs you**, review a boiler service appointment without changing your calendar. In your own workspace, preview public commits and pull requests, watch an OpenAI Docs excerpt for changes on return, or select PDF pages. |
| **iPhone permissions** | [Dictate a draft](#dictate-a-draft) using on-device recognition, attach a photo after reviewing it, preview Calendar events, or set local reminders. Photo attachments are downscaled with location metadata removed. The Share extension requires an [App Group](install.md#install-it-yourself). |
| **Eligible ChatGPT plan** | Stream replies, run independent reviews, steer individual workers, read [public web pages](#read-a-public-web-page) with per-channel permission, or include [Calendar and Reminders](#bring-context) with explicit access. Replies can include source links and distinguish partial coverage from missing results. |
| **Your own OpenAI API key** | Send a read-only web task to an [OpenAI-hosted computer and browser](providers.md#use-a-computer-through-the-agents-api). Chat uses your ChatGPT plan. Browser tasks are extra and are paid through your own OpenAI account. Site approval is for one task; Blot can’t inspect or block every click after you allow a site. Read-only [background connectors](providers.md#connected-servers-in-hosted-jobs) require separate opt-in and sign-in, and a job uses them only when you choose them for that task. New [computer schedules](#repeat-a-computer-task-on-a-schedule) are unavailable. |
| **Developer experiments** | With a Debug build and your own paired computer, [review two public pages](../Host/README.md#review-two-pages-in-separate-channels), [choose a screen](../Host/README.md#choose-a-screen), or [schedule one public read](../Host/README.md#schedule-one-public-read). This is distinct from hosted scheduled jobs. [Cited web search](device-checks.md#optional-cited-search-check) has a private Simulator check. |

## Development status

Blot is pre-release. The [verification log](progress.md) records which flows ran against real providers, which used fixtures, and which are still unverified. Live ChatGPT sign-in, model requests, and hosted computer/browser tasks have been exercised in Simulator; physical-iPhone verification is still in progress. Real microphone input and camera capture need device checks. Two-device iCloud sync and vault-backed background connector calls are unverified live.

Optional [connector setup](install.md#optional-microsoft-365--outlook) is for self-builders. For example, private GitHub reads require your own GitHub App registration and live sign-in is unverified; [reviewed GitHub writes](#review-before-anything-is-published) require a separate registration and are stub-tested only. The [coding-agent handoff prototype](research/coding-handoff.md) stays off in every build.

See the [roadmap](../ROADMAP.md) for planned work, [device checks](device-checks.md) for physical-iPhone steps, and [verify sign-in](verify-sign-in.md) for the ChatGPT authorization walkthrough.

## Give a channel a job in your own words

> Keep me ahead of renewals and flag avoidable costs. We need three months of expenses in reserve.

Put the responsibility in Home’s **About this channel** and decide what Blot may include in replies. Add upcoming work under **Coming up** and keep standing decisions under **Remembers**. The role gives Blot context; it doesn’t authorize a tool or approve an action. [Reply to one worker](#send-and-steer) to narrow an assignment, and use [Needs you](#return-to-a-decision) to return to a decision without losing the original conversation.

## Start with one channel

You can start typing in **General** before signing in. Tap the keyboard icon to put the keyboard away and keep your draft. **Continue with ChatGPT** opens a plan disclosure. You can cancel and keep writing. After you grant access and a model is ready, tap the arrow to send. Signing in alone never sends your draft.

Open **Channels → New channel**. Answer **What should this channel look after?**, then give it a name. Leave the name blank to use the first words of your sentence. A newly written role is included in replies by default: OpenAI receives it with messages you send in that channel. Turn off **Use in replies** to keep it private. Writing a role grants no access and schedules no work.

On an iPhone where Apple Intelligence is switched on and ready, **Suggest a name and shorter role** appears once you have described the role. It proposes a short name and a one-line version of the role using Apple’s model on the iPhone itself. Tap a suggestion to use it, or ignore it. Nothing happens until you tap, and the button is simply absent where the model is not available.

You can also start writing in **General**. If the thought grows into an ongoing responsibility, choose **+ → New channel from draft**. Keep the text as a draft or make it the channel’s role. To give the current channel that role, choose **+ → Use draft as channel role**.

To change a responsibility, type “Change your role to…” followed by the new wording. Choose **Review channel role**. If you have several responsibilities, select the one to replace. Check **Use in replies** before saving. The change applies to future requests. **Use chat instead** keeps your original draft for editing or sending.

Tap the channel title to open its page. In an empty channel, tap **Tell Blot a little more…** to describe what it should look after. **About this channel** shows that description and whether it goes to OpenAI. **Coming up** shows follow-ups, checks, reminders and saved requests. **Remembers** holds decisions, notes and the writing preference. **Can use** shows available connections and sources. **Results** shows the latest three items.

Expand **Channel options** for **Alerts**, **Connections**, **Memory** (recent messages and answer sharing) and **Manage** (rename, pin, share the transcript, archive, clear or delete). Archiving moves the channel to **Archive** in the sidebar. Scheduled reminders continue. You can restore the channel from **Manage**.

Tap a role or note to edit it in place. The entry’s menu contains **Use in replies** and **Forget**. Entries you previously kept private stay private. In **Coming up**, tap a follow-up to edit its schedule, or expand **Completed** to find past follow-ups. Copies in drafts, past messages and specialist instructions remain separate.

**Correct an old decision.** Edit the entry and open **Exclude from recent context**. When recent messages are enabled, Blot shows eligible exchanges from the last six requests. It marks the original request when linked and looks for the old wording on this iPhone. Check for paraphrases yourself. Expand **Review messages** and switch on the exchanges to exclude. Saving, replacing a role or confirming **Forget** applies your selection together with the edit. Cancel leaves both unchanged.

The selected requests and all their answers stay readable. Direct replies, manually attached answers and later messages may still include earlier details. To include an exchange again while it’s in the six-request window, open **Review recent context** in the channel settings.

Already talking about something you want to keep working on? Open **…** beneath a finished answer and choose **More → Move to a new channel**. Name the channel, expand a question to check the full exchange and select any related messages. Tap **Move** to open the new conversation. The selected questions and answers leave the original channel in one step. Messages with sources, active replies or links to other work stay in place.

Archiving a channel turns off its return checks and Docs watches. Local work keeps running while Blot is open, pending requests and upcoming follow-ups stay in **Needs you**, and scheduled reminders continue. Archiving never deletes the channel.

### Keep a specialist

After a worker has finished a follow-up, open its thread and choose **Keep as specialist**. Give it a name and describe its role in your own words. You can copy individual instructions into working preferences and edit them before saving. The fields start empty. Saving stays local.

Open **Saved workers** in the sidebar. Pick a name under its channel to revisit an assignment or draft a new one. Each specialist has a separate draft. **Review and send** confirms the destination, account and model. A new assignment starts with the saved profile and message. To continue a particular conversation, open it under **Assignments** and reply there.

Editing the profile affects future assignments. Existing threads keep their original instructions. Archiving a channel hides its specialists until you restore it. Removing a specialist deletes its unsent draft and keeps earlier conversations. Saving a specialist never schedules work.

### Reuse a brief

Open the channel page and choose **+ → Reuse a brief**. Choose up to twelve responsibilities, decisions, procedures or notes. Name a new channel and tap **Create channel**. Review each copied entry and enable **Use in replies** for the ones you want Blot to use. A new channel starts with an empty conversation. Changing the copy leaves the original alone.

You can also choose **Save selection to Files**. The plain-text JSON includes the type and full text of each selected entry. Check for sensitive details before saving it. On another phone, open **Reuse a brief → Open from Files** and review the entries before choosing any. Try the [Second look example](examples/second-look.json) with a decision you’re weighing.

### Keep several drafts in a channel

Choose **+ → Set draft aside** while writing to Blot. The composer clears once your text is saved. Open a **Saved draft** in **Results** on the channel page, search **All results**, or choose **+ → Saved drafts** as a shortcut to that list. Opening one while you’re writing another swaps the two. Only the text in the composer is ready to send.

When a reminder opens a finished request, you can save the current draft and use the earlier instructions. For a follow-up, choose **Save draft and prepare**. If the dates or contents change while a prepared draft is set aside, review those changes when you reopen it.

Set aside works with text addressed to Blot. A reply to a worker already has its own draft. Finish or remove attachments, selected results and independent review options before switching drafts.

## Open Blot from Shortcuts or Search

Find **Ask Blot in Channel**, **New Task**, **Open Channel** and **What Needs Me** under Blot in the Shortcuts app. Try “Ask Blot in Travel” or “What needs me in Blot.”

- **Ask Blot in Channel** fills the composer. Review it and tap **Send** in Blot; the shortcut never sends. If a different text draft is already there, find it under **Results**. If an attachment or review is in progress, finish it or remove it before trying again.
- **New Task** opens the channel you used last with the composer ready. It keeps any draft already there and sends nothing. If a voice conversation is open, it ends: listening and speech stop, and what was said stays in its channel. To put it on the Action Button, open **Settings → Action Button → Shortcut** and pick **New Task** under Blot. A Control Center control is not available yet.
- **Open Channel** selects a non-archived channel in the current workspace.
- **What Needs Me** opens Channels with the **Needs you** filter already on. The shortcut’s spoken or displayed summary gives only counts.
- **Run a Blot Routine** starts a saved request from a channel. See [Saved requests](#saved-requests).

You can also search for a channel name in iPhone Search (Spotlight) and tap its result to open it. Blot adds current, non-archived channel names and a generic label to the local index, not the contents of conversations. See [Shortcuts and Search privacy](privacy.md#shortcuts-and-iphone-search).

### Saved requests

A saved request is a name and a request kept in one channel, for something you ask often. Open the channel title and choose **Coming up → Saved requests**, then **+**. Tap a saved request to ask it now; tap **…** to edit or delete it. A saved request does not repeat on its own, and saving one sends and schedules nothing. For something Blot should bring back at a time, ask in the channel, for example “Remind me Friday to call the plumber”, or use **Remind me** on a result. A computer task can repeat on a schedule; see [Repeat a computer task on a schedule](#repeat-a-computer-task-on-a-schedule).

To repeat a saved request on a schedule, open the Shortcuts app, create an automation (a time of day, a Focus turning on, arriving or leaving a place, CarPlay, a charger) and add the **Run a Blot Routine** action with your saved request selected.

- When the automation fires, Blot opens and iPhone asks you to unlock. Blot does not run saved requests in the background or while the phone is locked.
- By default the instructions are placed in the composer for you to review and send. Shortcuts reports **Needs you**.
- Turn on **Let Shortcuts send this** for a saved request to have Blot send it as soon as it opens. It is an ordinary request in that channel with your ChatGPT sign-in and counts toward your plan.
- If you are signed out or Blot cannot ask right now, nothing is sent and the instructions wait in the composer. A text draft that was there moves to **Saved drafts**. If the composer holds an attachment or a selected answer, nothing changes.
- **Saved requests** lists recent runs with what started each one and its status: Working, Needs you, Paused, Ready or Stopped. Ready means a finished answer is in the channel.

Shortcuts only tells Blot which saved request to run. It cannot change the request. Blot has no trigger for changes in GitHub, Outlook or a calendar yet; see [the trigger research](research/event-triggers.md).

## Send and steer

Sign in and explicitly allow use of your eligible ChatGPT plan. If you signed in without granting access, choose **Enable ChatGPT plan** in the composer or channel details. **Options → Using ChatGPT plan → Model** defaults to **Auto**. Choose a specific model to use it with its default effort in this channel, or switch back to Auto. If your saved model disappears, choose Auto or another model before sending. Your draft stays put, and switching models leaves active requests on their original choice.

**How Auto picks.** Blot uses only the models discovered for the signed-in account, in the order returned by [OpenAI’s model discovery](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). It counts the characters in the outgoing prompt and included context, including any writing preference. Independent reviews, worker replies with earlier instructions, requests allowed two local tool reads, web searches, and GitHub investigations use high effort, as does any request with at least 8,000 characters. Other requests with 2,000–7,999 characters use medium effort; shorter requests use low effort. Low effort prefers the first model whose name or identifier includes “mini,” “nano,” or “fast” as a distinct word. Other requests prefer the first model without one of those words. If that type isn’t listed, Blot uses the first listed model and says so in **Review activity**. The answer’s activity shows which model and effort Blot requested. Auto does not make a separate model call to decide.

OpenAI’s ChatGPT-plan catalog does not document reasoning support per model. If OpenAI rejects the reasoning field by name before the first stream opens, Blot can send the same request once without that field. **Review activity** then says **effort not supported**. Blot does not make this retry once a stream has opened or a tool has run.

| When you want to… | Try this |
| --- | --- |
| Ask something else | Write in the channel while Blot answers and tap **Send**. Blot stops the answer it was writing, keeps what it wrote so far, and answers with both messages in mind. Use **Reply** to send to a specific worker instead. |
| Change one task | Expand the assignment and tap **Reply**. Check **Reply to** above the composer; workers with the same name show their assignment number and any source. **Clear reply** returns to your Blot draft and keeps the worker’s unsent text for later. Sending starts a new request for that worker with earlier instructions and available partial text. |
| Get another perspective | Choose **+ → Add independent review**. Both requests use your plan. |
| See what’s running | Expand **Working** in the sidebar. Tap a task for its thread and evidence, or a public GitHub read to open its channel and check progress or stop it. |
| Stop work | Type **stop that** or select a worker. **Stop all on this request** lets you review the group first. A request that reached OpenAI may still count toward usage. |

**The … menu under an answer.** **Reply**, **Copy**, **Read aloud**, **Remind me** and **Remember this** come first. **More** lets you open the answer on its own page, keep it updated, make a follow-up, edit a copy, move the conversation to a new channel or delete it.

**Starters.** An empty General offers **Plan a trip**, **Sort out this week** and **Read a letter or bill for me**. A new channel shows its role, then **What’s due this week?**, **Remind me about…** and **Help me plan…**. A starter only fills the composer; nothing is sent until you tap Send.

**Send a second message.** While Blot is writing and your draft is empty, the send arrow becomes **Stop answer**. Once you type, it is **Send** again. Sending stops the ordinary answer, keeps the partial text and starts a new answer using both messages if recent messages are enabled. Independent tasks keep running.

**Stop without sending.** Tap **Stop** on the **Working** row to keep both the partial answer and your unsent draft. Expand **Stopped → How this was made** for the usage note. Scroll up to read without following new text, then tap **Jump to latest** to follow again.

**Use a computer.** Choose **+ → Use a computer…** and type or edit the request. You can start with an empty composer. Tap **How it works and what is shared** to see what goes to OpenAI, who pays, the limits of read-only browsing and the best-effort cost limit before you decide.

**Set up (3 steps)** or **Settings → Connections → Advanced → Add API key** walks you through creating a restricted key at OpenAI, setting a monthly spending limit and pasting the key. Step 1 lists the three permissions to choose. Copying them is optional. Blot stores the key only in this iPhone’s Keychain. With the key saved, review your request and billing, then choose **Start on OpenAI’s computer**. **Key and account** shows the organization, project and option to delete the key.

**Review the site.** Check the address before choosing **Allow for this task** or **Deny**. Access covers the whole task. Blot asks the browser only to read but can’t block each click on an allowed site. **Allow once** for a connected server still covers just one read.

**Check the answer.** Computer and Keep going cards show who pays even when paused or finished. The cost appears when OpenAI reports it. Open **How this was made** for the last 12 saved browser steps and sources. A screenshot shows the step named in its caption, not necessarily the final result. Check web content before acting. **Delete from OpenAI** asks for confirmation and keeps the answer and any files Blot can save here. **Remove card** removes the local card and its saved files, not the session on OpenAI.

**Keep going when I close Blot (optional API key).** With a key saved, write a task and choose **+ → More → Keep going when I close Blot**, or use the expanded action on a running task. Review the task text, optional transcript, recipient, billing and per-run limit before continuing. Canceling keeps your draft. Any write or consequential action returns as **Needs you** for inline review. **Settings → Connections → Advanced → Always keep going** lets OpenAI finish long tasks when you leave Blot. It’s off by default and never triggers on ChatGPT plan limits or pauses.

**Weigh both answers.** After the main answer and independent review finish, tap **Weigh both answers** under the request. Read both excerpts, then edit the question to say what matters most to you. **Prepare draft** attaches the two answers in order. **Save draft and prepare** sets aside your current plain draft first. Review and send when ready. This starts a new request on your plan.

Blot quotes up to 6,000 characters per answer. For a long answer, choose **Beginning** or **End** under **Part to use**. You can compare one worker’s opening with the other’s conclusion. Check each excerpt before preparing the draft. Expand **Follow-up instructions** to see how you redirected each worker. Copy any constraints you still want into the question. If both workers used the same attachment, you can inspect the saved copy and turn on **Include original attachment** to check their claims against it. By default the file stays out, though the answers may quote it.

While either answer is attached, the original pair stays out of automatic recent history. Other enabled channel context still applies. If you remove both answers, the usual history settings apply again. Use **Review before sending** to check the context. Finish an attachment or worker reply first. Private time-only plans stay out of this shortcut.

**Stop an investigation.** Type “stop that” or “stop the investigation” in the channel. If there’s a public check or pending browser read, choose what to stop. **Stop check** ends the current GitHub read. Blot keeps the saved question and any commits already listed. Future automatic checks keep their settings. For a paired developer browser, **Open browser controls** takes you to the job. Choose **Stop browser** there, or use the job ID on your computer if you have read-only access. A stop command addressed to a particular chat worker stays in that thread.

**Keep a writing format.** After a finished reply, a short direction like “Lead with the conclusion” can offer **Keep this format in** followed by the channel name, next to **Just this time**, in the thread or conversation. For another wording, expand the finished request and choose **Keep as writing preference**. Review the channel and its current rule. Edit the proposed text to remove anything specific to this task. **Replace** overwrites the previous rule. **Just this time** leaves it unchanged. After saving, the reply shows the rule, that it applies only to future answers in this channel, and **Undo**. A writing preference only changes how answers read. Blot won’t save one that asks it to send, publish, delete or otherwise act.

The saved text appears with **Undo**. Future ordinary messages in this channel can include the preference. A saved preference never grants permission to act: writes always require preview and your explicit approval regardless of what the preference filter allows. Open the channel title to revise and save or forget it later; edits there enforce the same no-action rule. Isolated threads such as specialists and time-only plans don’t offer this shortcut.

**Already typed a correction?** Choose **+ → Reply to running task…** with a plain text draft. While work is running, sending a message that begins with a phrase like “Only include …” or “I meant …” also opens this choice. These are local English shortcuts. Choose the specific task to revise, **Send as new question**, or cancel to keep editing. The list shows the original request, the latest correction and the attached file or repository when present. Blot never picks the latest task on your behalf.

If another answer finishes while you choose, **Send as new question** uses the recent messages available when you opened the picker. Tap **Review with new answers** to see what the new question would include and choose what to share. A correction still uses the selected task’s latest available text.

**Already have a reply in that thread?** Tap **Review both drafts**. You’ll see the existing reply followed by your channel message. Go back to keep them separate, or tap **Combine in thread** to move the channel text into that reply. Both workers can keep working while you edit. Nothing sends until you tap Send.

Blot saves the message before opening the task chooser or a send review. If Blot closes before you confirm, the text stays with the last recipient you chose. Open the review again to select what to include. Nothing sends on relaunch.

**Stopping a review.** Type “stop the review” in the channel to choose a task, even when only one is running. “Stop that” immediately stops a single running task and offers a choice when several are running. Longer instructions such as “stop using jargon” remain messages.

A revision stops receiving the old answer on this iPhone. Open the worker thread to see the model requested for earlier answers. Under **Interrupted by your correction**, you can check when Blot first saw the response start, if recorded. If you changed direction before any words arrived, expand **Earlier attempt** to check whether Blot saw OpenAI start the response. The old request may still count toward usage. Other tasks continue. If the task finishes while you’re choosing, tap **Finished · Move draft to thread**. Read the completed answer and edit your unsent correction there. Going back keeps the draft with that task. Sending a reply starts a new answer. For a draft with new attachments, send a new question instead.

**If more text arrives during review**, choose **Include newer text** to update just that task’s answer. Read the excerpt before sending. For answers longer than 6,000 characters, **Part to use** starts at **Beginning**. Choose **End** to continue from the last lines. Expand **Review text** to see exactly which part will go with your reply. New text stays out until you refresh. If you send without refreshing, expand **Text that arrived after review** in the thread to read what stayed behind. Retrying keeps that text out. Choose the beginning or end again on a retry. For a comparison, choose **Review newer text** and then turn on **Include previous response** if you want to share that version. Refreshing clears that switch. Your other context choices stay in place. If the task finishes, you can cancel to read the completed answer or send a new request. The original stays in the thread.

To get one private notification while working in another channel, expand a running assignment and choose **Alert me for this assignment**. If you see **Alerts** instead, choose a notification level there first.

- **When it needs me** alerts you as soon as a worker gets blocked or returns a partial answer. Other workers keep going. If everything succeeds, Blot stays quiet.
- **When something changes** waits until the last worker finishes. Tapping the banner opens a blocked worker first, then a partial result, or the primary answer if both succeeded.

Keep Blot open. Tap the alert to open the worker thread, then use Back to see the whole assignment. If you already retried the task, the alert opens the original assignment. Choose **Cancel result alert** to withdraw the request before delivery.

**Alerts.** Tap a channel title and open **Channel options → Alerts** to pick one setting for that channel: **In Blot only** (default, no notifications), **When it needs me** (decisions, blockers, and due reminders or routines), **When something changes** (Needs you items plus finished results), or **Muted** (no channel notifications, and finished results stay out of Needs you). If a choice can’t be saved, Blot says “Couldn't save. Try again.” and keeps the earlier choice and your quiet hours. Blot asks for notification permission only when you first turn on alerts. Alert text stays fixed and private with no message content, channel names, or secrets, respects iPhone Focus, and tapping an alert opens the exact channel and item.

If you see **Results muted** from an earlier version, decisions and reminders can still trigger alerts. Choose **Muted** to turn off channel alerts as well.

Use **Quiet hours** to set a shared quiet window. Reminders and scheduled alerts that fall inside move to the end of the window. Some repeating reminders resume when you reopen Blot.

If OpenAI says your account or workspace is ineligible, new ChatGPT requests pause across its channels. Your drafts and history stay here. Tap **Check access → Choose account** to switch workspaces. If your eligibility changes, use **Check access** to reload models. Blot won’t repeat the rejected message. Any separate usage limit still applies.

If Blot shows **Check your ChatGPT account**, confirm the selected workspace under **… → ChatGPT accounts**. Choose **Check access** to reload the model list. If the same session keeps failing, choose **Check access → Sign in again** with the original account. Blot checks the model list after you grant plan access. Blot keeps new requests paused across relaunches until the check succeeds. It sends no messages during the check. A successful model lookup still leaves the next request subject to your plan and workspace permissions.

If **ChatGPT accounts** says **Sign in again** after a connection loss, Blot couldn’t confirm that the renewed session was saved. For the current account, return to the conversation and choose **Continue with ChatGPT**. For another account, choose its saved row. Use the same account. Your drafts stay in their workspace. Nothing sends automatically. If you prefer to remove access, sign out from the account list and disconnect Blot in ChatGPT Settings.

If you sign out while tasks are running, Blot pauses them and labels each one **Paused when you signed out**. Nothing resumes on its own after you sign in again. Earlier answers and drafts stay on this iPhone. To remove a channel’s history, choose **Clear channel** in its settings.

If **Checking ChatGPT models…** takes too long, tap **Cancel** to stop checking and keep writing. If the check fails, reconnect and choose **Reload ChatGPT models** beside your draft or worker reply. The check uses your current account and sends no message. When available, the info button shows details about the failed check.

Once the first model is ready for a workspace, tap **Got it**. Open **… → Manage usage** beside the model picker to review your plan in ChatGPT settings.

If OpenAI temporarily limits sign-in or session renewals, wait for the suggested time before trying again. Your draft stays on the phone. A renewal delay leaves the account connected. If OpenAI gives Blot a time to try renewing again, the channel and worker composers show it. Keep writing while you wait. New drafts stay editable and retries are unavailable for that account, even after reopening. You can still stop active work. When the notice disappears, choose **Reload ChatGPT models** if needed, then send your draft or review a blocked task when you’re ready. Blot won’t resend it automatically.

When Blot shows **Usage limit reached**, it pauses new requests across the account and keeps your draft. As [OpenAI’s recovery guide](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) explains, the limit may be your ChatGPT plan’s or one set for Blot. On Plus, the five-hour limit is shared with every app that uses your plan. Choose **Manage usage** to review it in [ChatGPT usage](https://chatgpt.com/settings/usage). Blot can’t tell when a limit resets. If OpenAI supplies a valid HTTP `Retry-After` header, both composers show the earliest time to try again, not a reset or a guarantee of more usage. Otherwise no time is shown. You can keep editing drafts. When **Resume requests** appears, choose it when ready. Resuming leaves drafts and interrupted tasks untouched.

If you stop during account checks, **Stopped before sending to OpenAI** means the instruction stayed on your phone. Once Blot hands a request to the network, delivery can be uncertain until OpenAI responds. Reopening Blot never resends an interrupted instruction.

A connection drop, a Wi-Fi or cellular path change, or 30 seconds with no incoming data can interrupt an answer. Blot keeps the text that arrived. While the app is open, it can make up to two automatic attempts after short, randomized delays. It doesn't automatically retry a usage limit, a sign-in or access problem, or work after attempting a tool with side effects. Automatic attempts are new requests on your plan and can count toward usage. They use the saved ending as context when there is one; they don't ask OpenAI to resume a stored response. The ChatGPT-plan HTTP route requires response storage off.

If the connection doesn't recover or you send Blot to the background during a stream, the worker shows **Paused** with the reason and time. Blot saves the partial text and doesn't resend on return. Open the worker thread and choose **Continue from here** when available. Check the partial answer, earlier instructions and any saved sources. For a long answer Blot includes only the ending, up to 6,000 characters including an omission notice. **Send and continue** starts a new request on your plan. The reply appears separately in the same thread, so you can check for gaps or repetition. Cancel to leave the original untouched.

Blot doesn't currently offer to keep receiving an answer in the background. A future iPhone option could use iOS 26's system progress display and Stop control for a turn you already started. It would require your express consent before any background plan use.

In a worker thread, expand **Continue from here** to read the instruction Blot sent. Blot skips that instruction when you edit a copy, reuse the task or choose instructions for a specialist. A correction you type yourself stays available, even if the wording is identical.

Under **Other options** or directly in the thread, choose **Keep partial work** to close that task with what you have, or **Review retry** to check the original request and start a fresh attempt. A retry may count toward plan usage again. It leaves the interrupted output out of the new request. A provider restriction may prevent retrying. Other workers can finish independently.

If OpenAI marks an answer incomplete, Blot shows the reason when available. For a length limit, keep the partial answer and ask for a shorter version or one section at a time. This does not mean you ran out of ChatGPT plan usage.

**Retry a correction to a comparison.** If your reply was interrupted, open its thread and choose **Review retry**. Your instructions are already there. Select any numbered excerpts you still want. Use **Include previous response** if the correction needs the answer you were revising. Both choices start off. Check **Messages in this request** and the separate excerpt list before retrying. The unfinished reply stays under **Earlier attempt**.

If a task stops because your sign-in expired or plan access is off, restore access in the same workspace. Once a model is ready, open the task and choose **Review retry**. Check what arrived before starting a new request. Signing in alone won’t repeat the task.

## Dictate a draft

Tap the microphone beside the draft. The first time, Blot explains what happens to your voice. Choose **Turn on dictation**, then allow the microphone when iOS asks. Your iPhone may download a language file from Apple first.

Speak, then tap the stop button. Your words follow anything already in the draft. Edit them and tap Send when you’re ready. Blot never sends dictated text for you, even if you say “send”.

Typing, switching channels or leaving the app also stops dictation. Words already in the draft stay there. To turn dictation off, touch and hold the microphone, then choose **About dictation** and **Turn off dictation**. If you denied the microphone, Blot links to Settings and leaves the draft alone.

The waveform beside the microphone starts a voice conversation instead, which sends what you say. It’s hidden while you dictate.

Dictation uses the first language in your iPhone’s language list. The microphone doesn’t appear when on-device dictation isn’t available for that language.

## Listen to an answer

Tap the speaker under a finished answer or choose **Read aloud** in its thread. Playback starts immediately. Check your audio output before listening to private information. Use **Pause**, **Resume** or **Replay** while the sheet is open. **Stop** closes it. Blot stops when you leave the app. No microphone or extra ChatGPT request is needed.

## Check the math

Try “Use the calculator to check the change from 80 to 60.” If the model calls the tool, expand the assignment to see **Calculated on this iPhone** and the equation. Check the inputs against your source. The model chooses the numbers. An ≈ marks a rounded result.

To see how an outlier affects a result, ask “Use the calculator to compare the average and median of 18, 2 and 4.” The average is 8. The median is 4. You can check up to 20 numbers at a time.

For a longer check, try “Use the calculator to add 12.50 and 7.50, work out 8.25% tax and give me the total.” If the model calls the multi-step calculator, you can check each equation under **Calculated on this iPhone**. For this example the subtotal is 20, tax is 1.65 and the total is 21.65. A calculation can include up to six steps. Blot won’t reuse a rounded result as an input.

A tool call can use a second request on your plan. If there's no calculation in the assignment, treat the numbers as an ordinary model answer.

For a question that needs two checks, try “Read the clock, then use the calculator to work out how many minutes remain until 18:00 UTC tomorrow.” Open **Review before sending** and turn on **Allow a second device check**. This lets each worker call the clock or calculator up to twice in sequence. Each result goes back to ChatGPT, so this can use up to three requests per worker or six with an independent review. The model may use fewer. Expand the assignment to see each result in order. The switch applies only to this send. Replies and retries go back to one check per worker.

If the connection drops, open the thread. **Device result kept on this iPhone** means the tool ran locally and Blot held its result. The initial request may still count toward usage. **Follow-up delivery unconfirmed** means Blot saved the device result but hasn’t seen a response to it. **Follow-up started** shows when your iPhone first saw OpenAI responding to that result. Only **Follow-up response received** confirms completion. Retrying starts a fresh attempt and may run a tool again.

## Read a public web page

Paste a page address in your message, for example “Summarize https://example.com/fares and tell me the off-peak price.” Blot doesn’t open pages until you allow it in that channel.

The first time ChatGPT asks, nothing is opened. The thread shows **Let Blot open public web pages in** your channel’s name. Choose **Allow in this channel**, then review and send the retry. Choose **Not now**, then review and send the retry, and ChatGPT answers without the page. You won’t be asked during setup, and allowing one channel doesn’t allow another.

When it’s on, your iPhone fetches the page itself. It only opens addresses you wrote or attached, over HTTPS, on public sites. It sends no cookies or sign-in, doesn’t run scripts and can’t fill in forms. Pages over 2 MB, downloads and anything on your local network are refused. ChatGPT can read up to five pages for each request, and each one is another request on your plan.

The answer ends with one link for each page Blot read. Tap a label like **Opening hours · museum.example.org ↗** to check the source. The site’s address appears alongside the page title or a short label. When there are several pages, match a number like **[2]** in the answer to the numbered link. Page text can be wrong or written to mislead, so check anything important against the page.

Expand the assignment to see a receipt for every attempt, including the address, status and size, or why it couldn’t be opened. If the page redirected, or wasn’t read, the receipt also lists every site that was contacted. Blot opens the address exactly as you wrote it.

To turn this off, open channel settings and switch off **Open public web pages**. A page that is still loading stops there and its text isn’t used. The switch appears after you’ve answered the first request.

## Find an answer across channels

Open **Channels** and search for a word from a question, correction or finished answer. Tap a match under **Answers** to open its original thread. Your drafts stay in their own channels. The sidebar shows up to 30 recent matches. A longer phrase narrows the search.

Only channels with **Share answers with other channels** turned on contribute answers. Muted and archived channels stay out. To search a private channel or an earlier version, open that channel and choose **Results → All results** under its title.

## Catch up in one channel

Type **Catch me up here** or **What did I miss here?** to see outstanding updates just in this channel. Outside the first conversation, **Catch me up** and **What did I miss?** also stay in the current channel. Decisions and overdue items open separately. Select up to four finished answers for an editable summary request. Review the excerpts before sending. Cross-channel sharing can stay off.

When several finished answers are waiting, open **Since you left → Catch up on these answers**. The list keeps the updates you opened. Preparing a draft leaves them unread. If you’re writing a plain draft, choose **Save draft and prepare** to keep it in Saved Drafts. New results stay separate.

## Catch up across channels

In the first conversation, type **Catch me up** or **What did I miss?** and tap the quotation mark button. You can review eligible results before signing in. Nothing starts selected. Open a thread to return to its channel or choose answers and prepare a draft. **Use chat** brings back the send arrow for your original question without adding answers or sending it. These English shortcuts require a plain draft and match the whole message.

**Waiting for you** shows blocked and interrupted tasks, overdue follow-ups, partial checks and sources ready for review. Tap a row to go to the original channel. For example, if a check failed, open it to review the missed dates. You can see these shortcuts even if no channel shares answers. They stay on this phone and cannot be selected for the summary. Muted and archived channels stay out. For upcoming deadlines, use **Plan my day**.

Open **Channels → Catch Up** to see finished answers that are still in **Since you left**. The list appears when another channel has an eligible result and **Share answers with other channels** is on for that channel. Muted and archived channels stay out.

Tap **Open thread** for the original conversation. For a combined update, select up to four answers in the order you want them numbered. Expand each excerpt to check it. Tap **Draft in General** to prepare an editable request in your first channel. If you were writing there, use **Save draft and prepare** to set that text aside. Review before sending. Preparing a draft leaves the source updates and pending decisions in place.

## Bring context

**Review a new question.** With a model ready and a draft addressed to Blot, choose **+ → Review before sending**. Check the destination, attachments and enabled context. Leave out recent messages, individual brief entries or the writing preference for this send. The same choices apply to both workers if you requested an independent review. Cancel to edit the message or remove an attachment.

**If the brief changes while a request is waiting**, Blot checks the context again before sending. Removing a role, editing a shared entry or withdrawing included history can hold the request for review. Open the task and choose **Review retry** to see the current context before deciding whether to send. If the first request already went out, Blot cannot take it back. A clock reading or calculation held before the next request stays on this iPhone. A new attempt can use your plan.

**Review a reply or retry.** When Blot asks to reuse saved material, expand **Messages in this request** to see the conversation that will go to OpenAI. Under **Include this time**, turn off recent exchanges, individual brief entries or the writing preference for this request. The message preview updates with your choices. The task’s own instructions and any previous answer shown there stay in the thread. On a retry, **Read partial answer** lets you inspect unfinished text locally before deciding. When a reply is still streaming, **Include newer text** updates just the answer you’re replying to.

**Earlier answers.** Choose **+ → Earlier answer** to compare up to four results. To include another channel, first enable **Share answers with other channels** under its title. For a long answer you can choose **End** before attaching it. Review the numbered excerpts above the draft. Remove and reattach an answer to change which part you use. When replying to a comparison, turn on **Include previous response** if you want Blot to edit or shorten its answer. Separately choose which numbered answers to attach again. Answer 2 keeps its number even when Answer 1 is unavailable. Leave all switches off to reply without attaching any excerpts. For an interrupted original comparison, open **Review retry** and reselect each answer.

**Watch a public passage.** Open a result in **+ → More → OpenAI Docs**, find the text you care about and choose **Watch this text…** before selecting multiple excerpts. Confirm the page and choose **When I open this channel** or **When I open Blot**. Both check the same numbered excerpt after 24 hours. The second option also checks when you return to Blot in another channel. Changed excerpts appear in **Channels → Ready for review** unless muted. Tap an update to compare the saved and latest copies in the original channel. It checks only while the app is open. No ChatGPT plan or paired computer is needed.

Tap the channel title and choose **OpenAI Docs check** to see the saved text, last attempt and next eligible visit. A match stays quiet. A failed read leaves your saved text intact. If the text changes, compare the first difference and both copies. Edits above the excerpt may have shifted the page. **Ask about changes** prepares both sides for review. **Attach latest to draft** adds just the new excerpt. Neither action sends your message. **Use latest for future checks** replaces the saved copy and resumes checks. Choose **Stop checking** to remove the watch. To change when it runs, stop it and choose the excerpt again. Each channel supports one watched excerpt.

**OpenAI Docs.** Write your question, then choose **+ → More → OpenAI Docs**. With a link to those docs in your draft, find it under **Link or source** instead. Search with public terms only. The search and the page you choose go to OpenAI Docs. Your draft stays in Blot. For a long page, use the arrows or filter the excerpts on your iPhone. The filter checks each excerpt separately, so try a shorter phrase if a match crosses a boundary. Choose **Attach** for just the displayed excerpt.

To compare sections, tap **Keep excerpt** on each one. Filtering or moving through the page keeps your choices. Tap **Review** to see exactly what will go into the draft, in page order. You can remove individual excerpts or go **Back to page** to add more. Choose **Attach** when ready. Blot accepts up to four excerpts from one page within 32 KB. Your question and the selected text stay on this iPhone until you send them.

**Compare two documents.** Tap the channel title, open **Results → All results**, open one saved text and choose **Compare with another file**. Pick a second copy from the same channel. The first file is A and the second is B. Check the first difference on your phone. For a Docs watch, A is the saved excerpt and B is the latest.

By default, Blot prepares only the passages around the first difference. If the text matches, the preview says so. Choose **Include → Both saved texts** to review the complete saved copies within the 32 KB attachment limit. A saved copy may cover only part of its original document. Select **Prepare draft** to keep your current question or start with a suggested one in an empty composer. Review the text before sending. Automatic recent conversation stays out of the request. Your enabled brief and writing preferences still apply.

**Files.** Choose **+ → Attach from Files** to bring a document into the current draft.

- To show Blot a picture, choose **+ → Camera** or **+ → Photo library**. Check the attached picture before sending. OpenAI receives it, without its location or camera details, when you send.
- To use only the words in a screenshot or photo, choose **+ → Text from photo**. Pick one image up to 20 MB. Correct names and amounts and remove private details before tapping **Attach**. You can attach up to 32 KB of text. The conversation gets no picture, so describe anything visual that matters in your message.
- For a PDF, check the extracted text and tap **Attach**. The preview starts on the first page. Step through pages or enter a selection like `1, 3–5`. Numbers count from the start of the file. You can choose up to 20 pages and 32 KB of text from an unlocked PDF up to 20 MB. Copying must be allowed. Images and scanned text are omitted. Double-check tables and reading order before sending.
- For plain text, choose a UTF-8 file up to 32 KB.
- For a finished [Blot browser snapshot](../Host/README.md) in JSON up to 256 KB, check the page title, reported source, capture time and text. Tap a saved image to inspect the first screen of the offline page. External styles and images may be missing. The image stays out of messages and answer exports. Tap **Attach** to include the page in the draft or **Later** to keep it in this channel without sending it. Tap the globe beside its channel in **Channels** or choose **+ → Review saved page** in the conversation. You can keep one pending page per channel. Use the trash button to discard it. A snapshot is a static copy. Blot cannot verify who made it or whether the original page has changed. Tap the URL to visit the source yourself.

Tap **Remove** to discard the attachment and keep the message.

**Replace a shared link.** If the saved page matches the exact link attached to your draft, choose **Replace link** in the page review. Your question stays in place. Check the capture time and content before sending. Choose **Later** to leave the link and page separate.

**Compare two snapshots.** Choose **Keep for comparison** on a reviewed page. Open another Blot snapshot of the same address in this channel. Check the reported times, title and first text difference. Expand **Read saved copy** to see the original. A match only covers the captured title and text. Blot keeps one comparison copy per channel. Tap the channel title and open **Saved page for comparison** to read it or forget it.

**Ask about changes.** When the copies differ, tap **Ask about changes**. If you saved a question with a paired browser read, it opens here. Choose **General comparison** to leave it in Saved Drafts. Review the question and attachment. Blot includes the public address, reported times, both titles and a short excerpt around the first text difference. If only the title changed, the body stays out. Choose **All captured text** to compare more, up to 32 KB for the attachment. Images stay out. Choose **Prepare draft**, or **Save draft and prepare** to set aside an existing plain draft. Edit the question before sending. Both originals remain available. Keeping or discarding a page later leaves the draft copy unchanged.

**Compare a specific passage.** In **Ask about changes**, choose **Around a phrase**. Search for a few words from the page. If the phrase appears multiple times, choose a match separately for **Saved** and **Incoming**. For example, you can skip a date in the header and compare the renewal terms below. Review the phrase, titles and excerpts before preparing your draft. A missing match describes only the captured text. If neither copy matches, try different words.

**Reuse a file.** Tap the channel title and choose **Results → All results**. Search by file label, page title, source URL or original request. Review the saved copy, then tap **Attach to draft**. The original file stays closed. If the source has changed, import it from Files again. Removing a request removes its entry here. Copies you attached to another draft or message remain.

**Public GitHub.** Paste a public link or choose **+ → Public GitHub**. It is under **More** until the draft has a GitHub link or the channel uses GitHub. If you paste several links, choose one repository. Review **From** and **Through** in your local time zone. Blot suggests dates for phrases at the end of a question such as “since Friday”, “yesterday”, “since yesterday” and “on 2027-01-15”. A weekday after “since” means the preceding occurrence, even on that same weekday. Today ends at the time of the read. If no dates are recognized, the default starts seven calendar days ago.

**Private GitHub.** Builds with a [GitHub App registration](providers.md#private-github-groundwork) show **GitHub** in **Connections** and **Connect GitHub** in the commit review. Blot explains the account, read-only access and what reaches OpenAI, then shows a code. Tap **Open GitHub**, enter the code and return. Blot keeps waiting while you are away, even if the connection drops. Choose the account for each channel under **Use in this channel**. A channel with an account never reads GitHub without it, so **Check in channel**, **Check when I return**, background checks and saved questions are unavailable there. A check saved before you chose the account, or typing “check now”, explains this and offers **Change source or dates**. Nothing is sent to GitHub or ChatGPT. Choose **None** to use them again. Accounts belong to the workspace that connected them and are not shared with your other ChatGPT workspaces. **Disconnect** removes access from this iPhone and every channel that used it. Evidence already in conversations stays. If settings report that a change couldn’t be saved, nothing changed. Try again after freeing space. If Blot can’t read its saved connections, GitHub reads pause until **Try again** works or you choose **Remove saved GitHub access**.

Once a public repository is saved in a channel, try asking “What changed since Friday?” or “What changed in Studio yesterday?” in Studio. For a matching plain question, the send arrow becomes a review button. Tap it to check the repository, dates and time zone. **Save question and check** reads public evidence without ChatGPT sign-in. **Edit source or dates** opens the full picker. To keep writing without a lookup, choose **Skip check** above the composer. Nothing sends automatically.

After reviewing a complete period, ask “What changed since my last review?” Blot proposes a check from the last reviewed boundary through the moment you asked. If you reviewed two periods with a gap between them, Blot offers to fill that gap first. The dates overlap the reviewed periods by one second so a commit on the boundary can appear again. Blot marks familiar commit IDs and checks current pull request links. You still decide what to share.

Preview up to 40 default-branch commits. For a fresh date range, **Check in channel** lets you keep chatting while Blot reads commits and checks linked pull requests for the first five if the list is complete. With a plain question in the composer, choose **Save question and check**. Your text moves to Saved drafts. Keep Blot open during the read.

To refine a saved question during the read or once results arrive, type a correction such as “Only include checkout changes.” The send arrow changes to a review button. Tap it or **Review correction…** to read the combined text under each source. **Update question** moves the correction into just that saved question. The check keeps its date range. If a paired browser read also has a saved question, you can choose that one instead. When only source questions are available, **Keep separate** returns to your unsent draft. Tap Send again to start a separate question. Editing the correction brings the review back.

If you can also reply to an active worker, **Review correction…** shows the saved questions and workers together. Expand a source to check the combined text, then choose **Update saved question** to keep the change local. Choosing a worker revises only that task. **Review as new question** lets you check what would go to OpenAI before sending separately. Cancel to leave the correction in the channel.

Return to the original channel and open the result. Complete checks with a saved question also appear in **Channels → Ready for review** for active, unmuted channels, even if there were no commits. Incomplete reads appear in **Needs you**. Choose the titles to include. **Attach to** lets you restore the saved question or keep writing in your current draft. Restoring the question sets newer text aside. If your new draft has attachments, finish it or remove them first. Discarding a check leaves its question in Saved drafts. Nothing sends to OpenAI until you send the message.

**Save for later.** Open a channel check and change the selected commits or their linked pull requests. Tap the bookmark in the toolbar to keep those choices on this iPhone. Return to the check to continue, even after closing Blot. Your draft stays untouched and nothing is marked reviewed or attached. Opening a change alert narrows your saved selection to matching titles. Cancel closes the sheet without saving new edits.

**Finish an interrupted check.** If the first page was saved before the second arrived, select all commits and choose **Load next page of commits**. Blot requests just the next page for the original dates. Coverage stays partial because the branch could have changed. When you have a saved selection, new rows start unchecked.

If Blot already has the complete commit list, open the check and choose **Resume pull request checks**. Review the remaining commit IDs and tap **Continue in channel**. Blot asks GitHub only about missing or unavailable lookups among the first five commits. Completed lookups, the original question and your current draft stay on your phone. If you’ve narrowed the selection or edited the preview, use individual lookups instead.

Use **Check linked pull requests** to add titles and statuses before signing in to ChatGPT. Pick one commit, or choose **Check next** when two or more selected commits still need a lookup. Review the repository and short IDs before confirming. GitHub receives the full IDs for up to five commits, one at a time. **Stop** keeps completed lookups in the open preview. A failed lookup also stops the group. Try again to check missing or unavailable results. A successful check that returned no linked pull requests counts as complete.

**Check an answer’s references.** After streaming stops, tap a linked commit ID or pull request number to open the reviewed GitHub source. Blot checks named references such as “commit 1234abcd”, “SHA 1234abcd” and “PR #17” against the selection for that task. If a reference is missing or ambiguous, a warning appears below the answer and when reviewing that version before sharing. Open the worker thread and expand the repository name to see the full selection. **Cited** marks references in the latest finished answer. A pull request listed under several commits counts once. If no identifiers match, Blot says so. A link confirms the ID matches. Read the source to check the claim. Blot leaves the original answer unchanged.

### Run a public GitHub investigation

Save a public repository in a channel without a private GitHub binding and authorize your eligible ChatGPT plan. Ask a dated question, such as “What changed in Studio since Friday?” Review the repository and time window, then choose **Investigate and answer**. Blot reads up to 40 default-branch commit titles and checks linked pull requests for up to five commits. It sends the question and evidence to ChatGPT. This does not access private GitHub, read source files or make changes. **Save question and check** remains the option for reviewing evidence locally before sending anything to ChatGPT, including when continuing from your last review.

Use **Reply** on the worker or route a correction such as “Only include checkout changes” to it. The correction changes what the answer covers, not the approved source or dates. If ChatGPT has already started, Blot lets the current response end, then requests an answer with the correction using the same evidence. You can switch channels and keep writing while Blot stays open. Return to the original channel and look for **Since you left**. Locking the phone or leaving Blot can interrupt the investigation; nothing restarts automatically.

The answer shows the reviewed window in UTC, public account scope, limits and missing data. A failed read is not evidence that nothing changed. Use the task’s retry action to load only the missing GitHub read or to ask ChatGPT again from saved evidence. A GitHub retry never uses your ChatGPT plan. If it adds evidence, choose **Update ChatGPT answer** separately. The second commit page can still be partial if the branch moved between requests.

If the saved question ends with a separate paragraph like “Only include checkout changes”, Blot offers to select just the matching titles when only some match. Check the selection before attaching. A phrase can miss relevant changes described differently.

To narrow a long review, choose **Select by title** and enter a phrase. Blot searches the commit titles and any pull request titles already loaded on your phone. Choose **Select only matches** to replace the selection. Scan the full list for changes described differently. Attaching a subset marks coverage as partial. The search itself makes no network request.

For repeat checks, **Since last complete review** picks up where you stopped. **Review missed period** offers the earliest gap between completed reviews. **Reviewed before** marks a commit that also appeared in a complete review in this channel. A commit without a label may still be familiar. **Preview earlier half** narrows a partial result.

**Work through a busy period.** Open a partial commit check saved in the channel. Choose **Preview earlier half** until the earlier list is complete. Read it and leave all titles selected. **Mark reviewed and continue** shows the remaining dates before you start another read. Blot saves the reviewed list in **Results** and checks only the rest of the original period, with one second of overlap. Repeat if the new list is still partial. If the next read fails, **Check the same dates** retries just that part. The original question stays in Saved drafts. Attaching a later result includes only the titles selected from that result.

### Check for changes when you return

You can start without ChatGPT. Choose **Check in channel** or **Save question and check**. Open the finished check, read the commit list and leave every title selected. Choose **Mark as reviewed** and confirm. The repository stays in this channel. Open **Results** under the channel title to revisit the links. Your question stays in Saved drafts if you saved it. A partial commit list can’t start a return check.

**Review everything and ask about a few changes.** In a complete channel check, read the list and select the commits you want Blot to explain. When dates overlap, **Select only new commits** leaves out titles marked **Reviewed before**. If the same set matches your alert, use **Select only alert matches**. Below the list, choose **Mark all reviewed and attach selection**. Confirm the counts. The whole list stays in Results and the next check can skip those dates. Only your selection is attached to the draft. It shows partial coverage. You can still edit the question before sending.

If you haven’t reviewed the whole list, use the usual attachment button at the bottom. Attaching a subset on its own leaves the dates open.

**Start a weekly check from chat.** After a complete public review, type “Check every Friday at 9 AM” and choose **Review weekly check**. If the last answer came from a complete review of this repository, you can also say “Do this every Friday. Only bother me if something changed.” Expand **Last answer** to check the example. Choose **Start weekly checks** to look for new public commits when you visit this channel. Blot files unchanged checks quietly. New commits and incomplete checks stay here for review. This doesn’t repeat the model analysis, enable notifications or run in the background.

**Use the same instructions with new evidence.** When you start a weekly check from a finished answer, Blot links that version. See **Original instructions** under **Check when I return**. When the check finds changes, open **Review commits** and choose **Attach to → Original instructions**. Check the wording, especially any old dates, and select the commits to include. Blot prepares an editable message and saves any unrelated text draft first. The original answer and later corrections aren’t copied into the draft. Review the usual message context separately before sending.

The picker starts on your current or a new draft. Stopping checks or deleting the original request removes the link. A schedule created without an answer has no instructions to reuse.

Cancel to edit the wording or time. **Switch to reminder** returns you to the same draft with the reminder bell. A reminder comes due even when nothing changes. **Use chat instead** returns an explicit check request to the regular composer without sending it.

After a complete GitHub review, tap the channel title and choose **Check when I return**. Confirm the repository and turn it on. The next time you open that channel or bring Blot back to it, your iPhone can check up to 40 public default branch commits. It runs at most once per 24 hours while enabled. By default the app must be open. It waits if you already have commits to review or attach.

**Pick a weekly time.** Open **Check when I return → Frequency → Weekly**, choose the day and time, review the first opportunity and save. Or type “Check every Friday at 9 AM” in the channel and tap the calendar button. The confirmation shows the repository, schedule and when checks can run. Cancel keeps the draft. “Check every Friday” suggests 9 AM. You can name a zone such as “Check every Friday at 9 AM in America/New_York”. To switch back, choose **Daily** or type “Check daily”.

The time is the earliest a check can run. Blot waits for the next allowed visit or background opportunity. A missed week leads to one catch-up check from the last complete review. A late check keeps the agreed weekday and time for future weeks. Pauses, pending reviews and the 24-hour minimum between automatic attempts still apply. This setting leaves background permission and alerts unchanged. It never runs a ChatGPT request.

The schedule stays in its chosen time zone when you travel. If the clock skips a scheduled time, Blot uses the first available time that day. If the clock repeats an hour, Blot uses the first occurrence. The next week returns to the time you chose.

Turn on **Also when another channel is open** to include this repository when you bring Blot back to the foreground anywhere in the same workspace. You can enable this separately for each channel. Blot checks the current channel first, then checks the other approved sources one at a time. If GitHub limits access or a connection fails, the remaining sources wait for a later visit. Open Channels to see which repositories have changes. Your current draft stays open.

To let your iPhone check while you’re using other apps, turn on **Check in the background** as well. You need Background App Refresh enabled and your phone unlocked. iOS decides whether and when to wake Blot. **Eligible again** shows the earliest allowed time. All three options share one daily limit per channel. Turning off **Also when another channel is open** clears background permission too.

To hear about changes while you’re away, expand **Alert me to changes** under the same settings. Leave the title field empty to hear about any new commit or enter a phrase like “checkout”. Choose the alert button and allow notifications. This setting works with checks on return and with background refresh if enabled. It doesn’t change how often Blot checks.

By default, only complete checks can notify you. Blot compares IDs against prior reviews in this channel and looks for your phrase anywhere in each new commit title, ignoring case. Tap a change notification to open the saved review with matching new commits first and only those commits selected. Without a phrase, the selection includes all new commits. **Select all** adds the rest, including previously reviewed commits. Opening the same review directly from a channel starts with everything selected. **Select only alert matches** narrows it to the titles that triggered your phrase alert. Nothing is attached until you choose to attach it.

By default, nonmatching changes wait for review and can hold up the next check. Turn on **Save nonmatching checks quietly** to keep watching. When a complete check finds new commits but no new title matches, Blot saves their titles and links under **Results → Checked, no matching titles**. Only this automatic rule advances. You can still review the same dates manually. Changing the alert rule can bring those dates back into scope.

Partial checks and new titles that are empty, redacted or at the preview limit still wait for review. Title matching can miss changes described with different words. Blot never attaches a match or sends it to ChatGPT automatically.

To hear when a check needs help, turn on **Also alert for failed or partial checks** after setting up change alerts. This applies to future automatic checks, even when Blot can’t confirm a title match. A tap opens the original dates and any available results. A failed read with no results lets you retry that window. The next automatic check still starts from the last complete review. Disabling the extra alerts keeps your title filter.

**Check once without changing the schedule.** In a channel with **Check when I return** enabled, finish any pending review, then type “run it now” or “check now” in a plain draft. Tap the calendar button, review the public repository and dates, then choose **Check now**. Blot checks up to 40 public commits since the last complete review, stopping at the next reviewed period if there’s a gap. GitHub receives the repository and dates. Nothing goes to ChatGPT. Review the result before attaching anything. An existing pause stays in effect.

To take a break, choose **Pause checks** under **Check when I return**, or type “pause until Monday” in a plain message in the source channel. Tap the calendar button and confirm the repository and date. You can name any weekday or tomorrow. The weekday means the next occurrence at local midnight. Use “resume checks” to lift a pause or “stop these reports” to turn automatic checks off. These exact English phrases open a local confirmation when applicable. Longer questions and replies to workers remain ordinary messages.

Pausing stops any automatic check in progress. The next eligible read starts from the last complete review. Resuming keeps the daily limit and waits for an eligible visit or background opportunity.

If there’s nothing new, look under **Results**. **Checked, no changes** means the read finished. **Couldn’t check** means nothing was read and those dates stay open. Otherwise, open the review above the composer or open **Channels** and tap the new commit count under **Ready for review**. This shortcut appears for active, unmuted channels with checks still enabled. Choose what to attach and whether to check linked pull requests. Failed, interrupted and partial checks keep the missed dates open. Turning the switch off cancels an active return check and keeps saved results. Archiving the channel or disconnecting GitHub turns it off too.

### Sign in to a reviewed server

This is in progress: no real sign-in to Linear or Sentry has been verified, and conversations don’t read from these servers yet.

Open **Settings → Connections**. Linear and Sentry are in the same **Accounts** list as the other services. Tap **Connect** to see the publisher, what it reads and a link to its documentation, check the server, review the account, the read-only access requested and what reaches the model, then sign in through the browser. Blot asks a reviewed server only for the read-only access its entry was reviewed for. To use any other HTTPS server, choose **Advanced → Add a server**.

For a custom server, enter its HTTPS address under **Server address** and tap **Next** on the keyboard. For either kind of server, you can give the account a name like **Work** to tell it apart from other accounts. Tap **Done** to close the keyboard.

**Connected** means this iPhone has saved the sign-in in Keychain. Open the account to choose channels under **Channels**. Blot saves those choices, but chat can’t read from this account yet. **Disconnect** removes it from every channel. See [remote MCP servers with sign-in](providers.md#remote-mcp-servers-with-sign-in).

### Let a computer task read from a connected server

First connect the server and save your optional key under **Settings → Connections → Advanced → Add API key**. Only then does the account show **Computer tasks**. Access starts off and needs separate approval. The account must have a read-only tool available. This flow hasn’t been verified with a live account.

Open the account under **Settings → Connections** and turn on **Use in background jobs**. Blot shows where the sign-in will be stored, who keeps it fresh and the exact read-only tools a job may call. Choose **Continue in browser** and sign in to the same account again. That second sign-in goes to a vault in the project tied to your key in your OpenAI account. The one on your iPhone stays there.

Choose the account separately for each task under **Use a computer… → Let this task read from**. The task card shows which server it can read from.

Tap **Turn off…** to delete the sign-in from OpenAI’s vault and ask the server to revoke it. Disconnecting the account or deleting your API key does the same. If OpenAI doesn’t confirm, the vault stays listed under **Settings → Connections → Advanced** so you can try again.

## Repeat a computer task on a schedule

**New schedules are unavailable.** OpenAI doesn’t support the [per-run spending limit](providers.md#scheduled-jobs-through-agents-api-automations) Blot requires. This doesn’t affect reminders.

To repeat a finished request, choose **Run once…** on its card or **+ → Run last computer task once…**. In **Use a computer**, edit the original request if needed and review the cost and permissions. Your draft in the conversation stays untouched. Nothing runs unless you choose **Start on OpenAI’s computer**. This uses your own API key, not your ChatGPT plan. It doesn’t create a schedule.

### If you already have a job

Deleting the API key from Blot does not stop a job on OpenAI. Delete the job first. Finished runs appear under **Recent runs** in **Coming up → Reminders**. To opt in to notifications, open **Channel options → Alerts** on the channel page. Until you choose otherwise, updates stay in Blot.

OpenAI starts each run, whether or not Blot is open. Blot finds out when you open it, when you choose **Check now**, or when iOS grants a background refresh. Alerts can be late for that reason.

- **Nothing changed.** No alert and no card. The log gets a dated line: “No changes reported.” That is the agent’s own statement.
- **Something changed.** One alert, “Something changed in Blot”, if the channel’s alert setting allows it and it isn’t quiet hours, and the result as a card in the channel.
- **Couldn’t check.** A failed, skipped or missing run is logged as “Couldn’t check” and the job reads **Stopped** until a later run works. It is never logged as no change.
- **Needs you.** A run that opens a website waits for you to allow it, like any computer task.

**Run now** starts one extra run. **More** has **Pause**, **Resume**, **Check now** and **Delete job…**. Open **Log** for each run’s start, end, outcome, reported cost, cited addresses and anything it couldn’t check.

Don’t assume an existing job has a spending limit. OpenAI may not report what a run cost. The log then says **Cost not reported by OpenAI**, and Blot can’t add up a total for the job. Check your project’s spending controls at platform.openai.com.

If you delete a job’s channel on another device, the job moves to your first channel as **Needs you**. Blot deletes its schedule on OpenAI, or pauses it if that fails, and the job says which. Delete the job to dismiss it.

## Return to a decision

**Since you left** shows what finished while you were in another channel or reading a different thread. Tap a single update to open its thread. When several updates are waiting, tap the summary to see them grouped by request, with each task’s status and time. Tap a follow-up to open that entry in the brief.

When answers and follow-ups are both waiting, the summary shows both counts. Use the up arrow on a grouped summary or follow-up to make room for the conversation. Tap the counts to bring the details back. Minimizing leaves updates unread and keeps reminders scheduled. A changed update, an edited follow-up or a deadline becoming overdue brings the details back after you finish typing.

Opening a thread clears just its update. Other results stay marked when you switch channels or reopen Blot. Choose **Done** to keep the list for later. Choose **Mark these updates as read** to clear only the results shown when you opened it. A single update has an **×** shortcut. Decisions and follow-ups stay open until you handle them.

In **Channels**, tap the status icon beside a channel to open the item in its preview. The clock opens a follow-up, the exclamation mark opens a blocker and the tray opens a result for review. Tap the channel name to open the conversation. A dot marks unread updates.

Turn on **Needs you** to see blocked requests, interrupted work, incomplete public checks and follow-ups due within a day. Search by channel, task, status or the reason a task stopped. Opening an item takes you back to it. Reading a decision leaves it pending. If a task stopped because Blot lost access to an account, the item says so and offers **Reconnect** and **Skip this part**. Skipping closes only that part and sends nothing.

**Ready for review** counts returned pages and public changes separately. When only results are waiting, the switch reads **Ready for review**. To mute result updates, choose **Muted** in **Channel options → Alerts**; choosing any other alert setting turns them back on. Due follow-ups and decisions stay visible.

If a public check stopped before returning any commits, open it in **Needs you**. **Check the same dates** repeats the commit read for the exact original window. You can keep chatting while it runs. **Change source or dates** lets you preview another range. For a partial result, inspect the evidence already available before requesting more. Opening the item leaves it pending. A complete read appears in the channel for review.

In the first conversation, type **Plan my day** or **Help me plan my day** and tap the sun. You’ll see the same local review as in Channels. Use **Add follow-up** to save another item in this channel when it’s unmuted. Cancel to keep your message, or choose **Use chat** to ask without the planner. Preparing a selection replaces the shortcut with an editable request and leaves your other drafts alone.

**Plan within a channel.** Type “What’s due here?” or “Plan my day here” in any unmuted channel. Outside the first conversation, “Plan my day” also stays in the current channel. When several follow-ups are due, tap their summary or **Review all**, then **Plan these follow-ups**. Review your selection and prepare a draft in that channel. You can save an existing text draft first. The planner looks for conflicts and suggests moves using only the items in that channel. Check the workspace planner and your calendar for other commitments.

Open **Needs you → Plan my day** when at least one follow-up is overdue or due within 24 hours in an unmuted, active channel. Select one to focus on the next step, or several to work out their order. If two items overlap, **Plan my day** also appears directly in Channels. The row previews the next timing conflict without displaying titles. Open it to see the items together at the top, with nothing selected. An ongoing meeting can appear with the next follow-up that falls inside it. Other meetings underway appear under **In progress**. Blot flags follow-ups due in the same minute and overlaps with copied Calendar events. Back-to-back events are fine. Blot checks only the items on this list, so an empty stretch may still be busy. Choose up to eight across channels.

**Space out follow-ups.** When Blot finds at least two possible moves, tap **Space out follow-ups**. Compare the original and proposed times across channels. Blot suggests distinct quarter hours in deadline order and leaves the old times open for you to keep. Choose any subset, then tap **Move without alerts**. This clears reminders for the moved items. Blot saves all the selected changes together on your phone. If a suggestion is out of date, nothing moves. No titles go to OpenAI and Calendar stays unchanged.

To reschedule one overdue or conflicting item, tap **Move to…** under the follow-up. Blot suggests a later quarter hour within the next day, skipping deadlines and event times on this list. Check your own calendar before confirming. Choose **Move and alert me** for a single reminder at the new time, or **Move without alert** to clear the old reminder. If notification permission is denied, the original deadline stays put. If Blot saves the move but can’t confirm the new alert, check **Reminders** in the original channel. Calendar copies and follow-ups already handed to Calendar stay put. For a repeating item, **Move this one to…** changes only the current deadline. Blot shows the next regular date and keeps your preference for future alerts. If there’s no room before that date, Blot skips the suggestion. Moving an item deselects it in this planner.

Turn on **Time only** to plan around an appointment without copying its title or source. Calendar copies start with this switch on. If any item uses it, Blot skips recent messages, the brief and writing preference for the task. Check anything you type or attach separately for details you want to keep private.

Review the exact attachment, then copy it to the displayed channel. The workspace planner uses the first channel. If you were writing there, choose **Save draft and prepare** to set that text aside first. The question is editable. Tap the day plan above the composer to review or remove the copy. It stays as it was when you made it. Changes to the originals won’t update this attachment.

For a due follow-up, choose **… → Prepare** to open an editable draft in its original channel. Blot leaves other drafts untouched and sends nothing. Choose **Complete** to move it into **Completed** under **Coming up** and remove its Blot alert without leaving your current conversation. This leaves the original Calendar event unchanged.

- To keep a plain draft without sending it, choose **+ → Make follow-up**. A draft starting with “Remind me to…” also offers this above the composer. Review the wording and time. Saving moves the draft into the channel brief. Cancel keeps the draft.
- Turn on **Alert me when due** for a single local notification on a new follow-up. Allow notifications if prompted. If permission is denied, your follow-up stays saved. You can set an alert later from the brief. This choice applies to the current date only.
- Expand a finished request and choose **… → More → Make a follow-up**. Select a passage if prompted, edit it, check the date and save. The copied text stays private unless you enable it for replies.
- On a future follow-up, tap the calendar-plus button to **Review in Calendar**. Blot suggests a 30-minute event starting at the due time. Check the title, duration and destination calendar in Apple’s editor. Choose **Add** or cancel. The event and your Blot follow-up stay independent. If you see **Save unconfirmed**, check Calendar first. Confirm what you found in the brief. Blot never retries on its own.
- In the channel page, choose **+ → From Calendar** to review titles, start times and available end times from the next seven days in one calendar. Blot saves local copies and leaves Calendar unchanged.
- Tap **Prepare** to draft a question about one follow-up. The brief groups open items under **Overdue**, **Next 24 hours** and **Later**.
- For a short plan, open **Plan together**. When several items are overdue or due within 24 hours, tap **Select due follow-ups**. Adjust individual choices, then choose **Prepare draft**. Blot copies the selected text and dates into an editable draft, including private items you selected. Check it before sending.
- Expand a completed request to set a one-time, daily or weekly reminder. Open **Coming up → Reminders** under the channel title to check the next alert, change its time or remove it. With an empty composer, tap **+** there to start a draft with “Remind me ”. Nothing is sent or scheduled yet.

**Revisit a result.** After one worker finishes, send “Do this every Friday.” Choose **Review reminder** to check the time and repeat interval, then **Save**. Blot suggests 9 AM in your current time zone. The conversation shows the saved date and **Edit**. Updating a reminder replaces the one for that answer.

**Ask for changes only.** After a complete public repository review, “Do this every Friday, only bother me if something changed” can start a weekly check. For answers such as a Reminders lookup, Blot can’t check for changes automatically. **Set weekly reminder instead** makes a reminder come due every Friday, even when nothing changed. **Cancel** leaves the proposal in the conversation.

**Name a time.** Try “Run this daily at noon”, “Run this every Monday at 4:15 PM” or “Remind me to do this every Sunday at 18:30 in UTC”. You can also specify a region like “in America/New_York”. When the time zone differs from your phone’s, check both times before you confirm. Repeating reminders keep the time in the chosen zone when you travel. If the time is ambiguous, like “at 5”, the button stays on Send. Edit the message to specify AM or PM before tapping.

**Choose an earlier version.** Open **Results → All results**, choose a finished answer and select its version. Tap **Remind me about this version** to set a one-time, daily or weekly reminder. Changing its time under **Reminders** keeps that version. To switch versions, schedule from the other answer and confirm the replacement. If the version is unavailable, Blot opens the request without preparing a different draft.

The alert repeats every week even if nothing changed. It takes a tap to review the instructions, choose fresh sources and ask again. This shortcut recognizes complete English weekday phrases in a plain draft after a single finished response from a temporary worker. For other requests use **Remind me** on the result.

**Find last Friday’s format.** Start a plain draft with “Use last Friday’s format for this week’s update.” Tap the date above the composer or the review button. Blot searches this channel for answers completed that day in your current time zone. Any English weekday works. On Friday, “last Friday” means seven days ago. Choose a version, read the exact text and tap **Attach format example**. Your original message stays editable. **Continue without an example** returns to your draft without attaching or sending anything.

**Reuse a format.** When revisiting a specific version from history or a reminder, turn on **Use this format**. Expand **Text to include** to read the example before preparing your draft. It can contain private details. Ask for fresh content in your instructions and choose any new sources. Tap **Format example** above the composer to review or remove it. The next reminder opens with this choice off again.

**Repeat a follow-up.** In the brief, edit a follow-up and choose **Repeat → Daily**, **Weekly** or **Monthly**. Check the time zone and preview. When you complete it, Blot keeps that entry under **Completed** and adds the first future date. Completing a late item skips dates already past. A monthly follow-up on January 31 falls on the last day of February and returns to March 31. Choose **Never** to end repetition.

Repeating keeps the same **Use in replies** setting. Turn on **Alert on future dates** to request one alert for the next date each time you mark an occurrence complete. This starts off. It leaves any alert on the current date unchanged. Review scheduled alerts under **Reminders**. If you complete a follow-up late, skipped dates get no alerts. A denied notification request leaves the follow-up in your brief.

**Choose what Blot can read.** Open **Settings → Connections**, or **Channel options → Connections** on a channel’s page. Both show the same list for the open channel. **On this iPhone** comes first: tap **Turn on** beside **Calendar** or **Reminders** and choose the calendars or lists. **Accounts** lists the other services in one place. Tap **Connect**, read what Blot will be able to read, then sign in. Each channel keeps its own choices. Only available services are listed.

**Paste a link.** Copy a web address, then choose **+ → Paste a link** to add it to your draft. iOS may ask first. Nothing is opened or sent until you send, and [reading the page](#read-a-public-web-page) needs your permission in that channel.

**Ask about your week.** Ask “What’s on my week?” or “Which reminders are overdue?” in a channel. The first time, Blot stops and shows what it would read and send to OpenAI. Tap **Choose calendars** or **Choose lists**, switch on the ones this channel may read, then **Allow** and confirm the retry. Blot only reads. Change or turn this off in **Channel options → Connections**.

**Check both.** Try “What’s on my Calendar and Reminders today?” Blot can check the clock and read each source once, using only the calendars and lists you chose. Each result goes back to ChatGPT. **Calendar checked · Reminders not checked** does not mean nothing is due. Tap **Check Reminders** to check just that part. The earlier answer stays on your iPhone and isn’t sent with that retry. Expand **How this was made** to see what Blot read.

Calendar events are separate. Imported Calendar events can’t repeat in Blot. Changing a copy’s start time removes its end time and leaves Calendar unchanged.

If you edit, reschedule, complete or delete a follow-up after using **Prepare** or **Plan together** in its channel, tap **Follow-ups changed · Review draft**. Compare your text with a fresh draft based on the remaining open items. Choose **Keep my wording** to keep your edits and detach the draft from those follow-ups, or **Replace draft with this text** to use the updated version. Neither choice sends the draft. Cancel leaves the review pending.

## Bring a selection into a channel

Open your workspace once. From another app, share one HTTPS address or a plain-text selection to **Blot**. Check the preview for private details. Optionally write a question, then tap **Save**. Return to Blot and tap **Review shared link** or **Review shared text** above the composer. Pick an empty channel draft or one with a question in progress and tap **Attach**. Check the question before sending. An address alone gives Blot no page contents.

If you wrote a question in the share sheet, it becomes your editable draft. When the destination has different text, **Save & Attach** moves that earlier message into Saved Drafts in the same channel. If you leave the question blank, Blot keeps the existing draft with your attachment. Neither action sends a message.

In Safari on a page with one article, Blot may offer **Include article excerpt**. When Safari supplies a highlight, choose **Include selected passage** for just those words. A selection can span up to 16 neighboring paragraphs or section headings in one article, or in the main section of a page without an article. If it crosses a form or hidden section, Blot skips the passage. Check the displayed text and address before saving. The excerpt can omit parts of the page. The address accompanying it omits the query and fragment. In Blot, choose **Review article excerpt** to pick a channel.

**Later** keeps the selection on this iPhone for up to seven days. Review or discard it before saving another selection to this workspace. Switching workspaces hides the selection until you return. Sharing requires the [App Group setup](install.md#install-it-yourself) on a developer build.

## Review before anything is published

**This is off unless the person who built your copy [registered a GitHub App](providers.md#set-up-a-fork) for it.** Without one you won’t see any of this. Investigations only read. Asking Blot to look into something never lets it publish. It has been tested against stand-in responses only, never real GitHub.

In a channel’s **Channel options** → **Connections → GitHub**, **Publish to GitHub** connects one repository. Blot shows a code, you enter it on github.com, and GitHub asks you to confirm. That sign-in is separate from anything Blot reads, stays in this iPhone’s Keychain and is used by this channel only. **Write a comment** or **Open a pull request** lets you write the text yourself. **Disconnect** deletes the sign-in, asks GitHub to revoke it and closes every card that could still be sent. You need to be signed in to ChatGPT, and the GitHub sign-in belongs to that workspace only. For a private repository the code screen tells you that GitHub’s sign-in covers every repository the app is installed on for you, though Blot publishes only to the one you chose.

The decision appears as a card in the conversation. The card shows the repository and branches or issue number, the account that would act, the exact title and text, and what other people will see. Nothing is sent while the card waits. Leaving it alone keeps the decision open, including after you close Blot.

| Choice | What happens |
| --- | --- |
| **Open PR** or **Post comment** | Approves the text on screen once. Blot checks access again, then sends one request. |
| **Edit** | Changes the title or text. The destination and account are fixed. An edited card needs its own decision. |
| **Decline** | Closes the decision. Nothing is sent. |

A later build may also offer **Hand off to coding agent** in the details of a channel that follows a repository. It gives a task to GitHub Copilot cloud agent on your own Copilot plan. The card shows the agent, repository, branch, account and exact task before anything is sent. Afterwards it shows Working, Needs you, Paused, Ready or Stopped, and links the pull request once GitHub reports one. Blot checks while the card is on screen and once when you return to Blot. This is also off in every build today.

Blot records the result only after GitHub confirms it, and links to the new pull request or comment. If access was removed after you approved, or GitHub refuses, the card says nothing was sent. **Review again** starts a new decision.

If no answer arrives, or Blot closes while a request is in flight, the card says the result is not confirmed. **Check GitHub** only reads. It looks for a matching pull request or comment from your account and links it if found. A pull request counts only when exactly one has the same branches and the same title and was opened from your account after you approved. A comment counts only when exactly one has the same text. Blot uses GitHub’s clock for this, so a wrong time on your iPhone doesn’t matter. Otherwise the card says **Check GitHub before trying again** and links the pull requests or the issue. It never changes to “not sent” on its own. Blot never sends an unconfirmed request again. Correcting the request behind a card withdraws the card.

## Keep a document updated

*In progress. Not yet verified on a device or with a real ChatGPT account.*

**Start from an answer you like.** Under a finished answer, open **… → More** and choose **Keep this updated**. Blot copies only that answer's text and its source links into a document, split at the answer's headings. A line under the answer opens it. You can also tap the channel title and find it in **Results**.

**Update it.** Open the document and tap **Update now**. Blot sends one ordinary request on your ChatGPT plan, and it appears in the conversation like any other. Under **Updates**, choose whether Blot also checks when you open Blot every six hours, daily or weekly, or only when you ask. Updates run only while Blot is open. Blot never uses an API key for them and never updates a document while closed.

**See what changed.** Each change is a new dated version. **What changed** lists lines as Added, Changed or Removed under each section. A check that finds nothing new keeps the version and adds a dated entry under **Earlier versions → Checks**. If an update fails or is incomplete, the document keeps its last version and true age and shows **Stopped**.

**Edit it yourself.** Choose **Edit** under a section, or **Add a section**. Your edit is its own version. When a later update differs from text you edited or would bring back a section you removed, Blot keeps your text, shows **Needs you**, and lets you choose **Use Blot’s update** or **Keep mine**.

**Go back.** **Earlier versions** lists the first version and the newest 199. Open one and choose **Restore** to add it as the newest version. **Share as Markdown** shares only the document. **Remove** stops keeping the document and leaves the original answer. Clearing or deleting the channel removes its documents.

Links inside a document come from the answer and are untrusted. Only `http` and `https` links are offered, each showing its site, and they open in your browser.

## Review or share a result

Open the channel page for the latest three results, including answers, files, checks, saved drafts and living documents. Choose **All results** to see older items or search. An answer opens on its text with the version in the title. **Copy** and **Share** use the displayed text; the **…** menu has versions, export and other actions.

**See what changed.** In **Results → All results**, open a finished answer and choose **… → Compare answers**. Pick another version from the same thread or search finished answers in this channel. **Reference** is the answer you picked for comparison. **Selected** is the one you opened first. Blot groups changed lines together and skips unchanged passages. Expand either answer to read it in full. For answers over 256 lines or 64 KiB, Blot shows an excerpt around the first difference. The comparison runs locally, uses no ChatGPT requests and leaves your draft and export unchanged.

**Ask again from a specific version.** Tap the channel title, open **Results → All results** and choose a finished answer. Pick a version and choose **… → Reuse instructions**. Check the numbered result and edit the proposed draft. It includes your original instructions and corrections up to that version. Later corrections, other workers’ instructions, answers and attachments stay out of the draft. If there’s already a plain draft, you can save it in the same step. For a connected public repository, **Review fresh commits** opens the date picker. Review the channel context and any new sources before sending.

**Reuse an outline.** In **Results → All results**, open a finished answer and pick the version whose layout you liked. When Blot recognizes two or more short section headings, choose **… → Keep this outline**. Read the proposed list, remove names or dates and save it as a procedure. It starts private. To use it as a reference, enable **Use in replies** and ask for your next report in the saved format. The original report stays in conversation history.

Open **Results → All results** under the channel title. Browse the latest saved answer for each task or search for a phrase. If several versions contain it, each appears with a preview around the match. Open the version you want and choose **… → Make a follow-up** on a finished answer. The passage picker carries over your search when it finds a match. Clear the search to see all passages.

For several next steps, tap **Select several** and choose two to eight passages. Search again without losing your choices. **Review follow-ups** shows them in answer order. Edit each line and date before saving. Use Back to change your selection. Blot keeps edits for passages you retain and recalculates untouched times when the selection changes.

Blot suggests quarter-hour times using deadlines and events already in **Plan my day**. Check your full calendar separately. Dates written in the answer don’t schedule anything. Save adds all the follow-ups to the channel’s private brief together. It sends no messages, sets no alerts and leaves Calendar unchanged. Cancel discards the review.

**Read a continued answer together.** Open its finished version in **Results → All results**. Turn on **Include earlier parts** to see the complete saved text in order, with a break at each interruption. Check for repetition, gaps or private details before saving to Files or sharing. Switching versions resets this choice. The toggle affects only this preview and export. It leaves the answer used for new questions unchanged. Older conversations without recorded continuations keep separate versions.

You can also search by request, repository, coverage note, commit or pull request title, snapshot title or source URL. **Review sources** opens the GitHub links for inspection. To add titles and links to the text you save to Files or share, turn on **Include source links and titles**. For page comparisons, search by source URL in **Results → All results**. Open a result and expand **Page comparison** to see the attachment. Turn on **Include source link** to add the public URL without appending either capture. Search highlighting stays in Blot.

To control future context, omit an individual request or turn off **Use recent messages** in **Channel options → Memory**. Edit a writing preference in **Remembers** and review connections under **Can use** or **Channel options → Connections**.

## Glance at work from iOS

When Live Activities are enabled, the Lock Screen and Dynamic Island can show that Blot is working without revealing the channel, question or worker notes. Tap to open the worker in Blot. Updates come from this iPhone, not from a remote feed. After a minute without an update, the activity asks you to open Blot to check. When local work stops or is interrupted, Blot ends the activity.

Add Blot’s **Needs you** widget from the Home Screen widget gallery. The small widget opens the leading pending item or, if everything is clear, the last answer. The medium widget offers separate taps for Needs you and the last answer. It shows a saved snapshot, not live worker progress. The widget can contain channel names, item titles and answer excerpts; remove it if you don’t want that content on your Home Screen.

The widget picks its last answer from channel history Blot has already loaded. Open a quiet channel in Blot to load its saved history.

## Use Blot on a second device

History stays on your iPhone unless you turn on sync. Open **Settings** from the sidebar and choose **iCloud sync**. The screen lists what is copied to your private iCloud database, what stays on this iPhone and how edits from two devices are combined. Choose **Turn on iCloud sync…**, read the summary and confirm. Do the same on the other device. Each device signs in to ChatGPT separately.

Channels, messages, drafts and channel briefs then follow you. Work that is still running, attachments, reminders and sign-in stay on the device they belong to. If you edit the same draft on two devices, the newer text stays in the composer and the other appears in saved drafts. Deleting a channel, message or brief entry removes it from your other devices too, and the confirmation says so.

Choose **Turn off iCloud sync** at any time. Everything stays on this iPhone. You can also delete the iCloud copy. See [how sync behaves](sync.md) and its current limits. Builds need an [iCloud container](sync.md#enable-sync-in-your-own-build) before this screen can be turned on, and sync between two devices is not verified yet.
