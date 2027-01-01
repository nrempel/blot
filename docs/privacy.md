# What leaves the phone

## Optional simulator web search

The [private simulator check](device-checks.md) sends the approved question to OpenAI without channel history, the brief, preferences or attachments. OpenAI may send derived queries to search providers. Use public questions only. Opening a source visits that site. The question and cited result stay in local history and are excluded from automatic channel context. An explicit reply can share the result with OpenAI. Copying or sharing the plain answer includes source URLs.

## Briefs and Calendar

Saved responsibilities, decisions, procedures, notes and follow-ups belong to one channel on this iPhone. Up to 12 active entries can have **Use in replies** enabled. These entries go to OpenAI on each request in that channel, including worker replies, separately from the recent history setting. Completion, forgetting or disabling that option stops future automatic inclusion. A request or response can separately contain the same text. Removing a request unlinks its saved entries. Clear the channel to remove both.

**Plan my day** in **Needs you** lets you make a one-time copy of selected follow-ups across channels. Muted and archived channels are excluded. Nothing is selected by default. Review includes the chosen titles, times, time zone and whether each came from Calendar or an answer. The attachment omits channel names, original messages, account details, reminder IDs and Calendar metadata beyond the selected title, start and available end time. Overlap warnings stay local. Ordinary brief sharing, Prepare and Plan together omit end times. Titles can still contain sensitive information.

Copying explicitly includes the selected text even if **Use in replies** is off. This leaves result selection permissions unchanged. The dated attachment is independent of its sources and stays in the first channel if you edit or forget the originals. Sending includes the attachment, your question and the destination’s usual enabled context. An answer can quote it.

**Plan together** copies the selected open follow-ups and their due dates into a draft in the current channel, including any you explicitly select with **Use in replies** off. Check the draft before sending. This leaves your standing choices and reminders unchanged. Other enabled brief entries and recent context follow their usual settings. A prepared draft is a separate copy. Editing or forgetting a follow-up later does not erase text already in a draft or conversation.

Selecting **Prepare** copies the follow-up into a draft even if automatic inclusion is off. Review it before sending. Choosing **Keep in brief** instead of Send saves text locally. Suggestions about a date in a sent request use on-device recognition. A suggestion creates no alert and doesn’t invoke another model.

**Review in Calendar** hands a future follow-up’s text and proposed start and end times to Apple’s event editor. This works independently of importing events. No Calendar access request or model request is needed. Review sensitive text and choose the destination carefully. A shared calendar may expose the event to others. Only you can add it in the editor. Blot records a local handoff identifier and status. It does not read back the event, your edits, attendees or the chosen account. The status stays out of model context. Editing or forgetting the follow-up leaves Calendar unchanged.

If Blot closes before receiving a result, the follow-up shows **Save unconfirmed**. Check Calendar before clearing the warning. The choice **I found it** records your confirmation separately from an editor-reported save. **I checked and it’s missing** makes the editor available again without opening it.

**From Calendar** asks for iOS Full Access when you choose to browse. The system permission includes writes and covers all calendars. Blot lists available calendars and reads events for just the one selected, over seven days. Import never writes to Calendar. You select one or more events, then review the destination and the exact titles, start times and available end times. Blot checks the selection against the same calendar again before saving all of the follow-ups together. Each copy starts with Use in replies off. Calendar names, accounts, notes, guests, links and locations are excluded from the copy. Check the title for sensitive text. Saved copies don’t stay in sync. Revoke the app permission in Settings under Privacy & Security → Calendars. Forget the item separately to erase the copy.

## ChatGPT

A verified sign-in without plan permission shows **Plan usage off**. Blot retains the verified identity hint and, if supplied, a refresh token only for sign-out in the device Keychain. It discards the access token. No catalog or inference request is available until you explicitly enable the plan. Declining in the browser before token exchange leaves the existing account unchanged.

Blot saves the current workspace before opening OpenAI in Safari over the app. If the save fails, sign-in waits for you to try again. Blot starts a short-lived HTTP listener on 127.0.0.1 for the documented callback. It checks that the browser request names the exact local address and port for this attempt, validates the returned state, exchanges the authorization code with PKCE and verifies the signed identity and plan scopes. A separate device-only Keychain item holds each registration and its session. Registrations share an installation host identifier. Concurrent workers share a single rotation. Only OpenAI receives these credentials.

If a first sign-in code expires, the connection drops or the sign-in service is temporarily unavailable during exchange or identity verification, Blot can keep the public registration ID in memory for your next sign-in on the same installation and account slot. It starts a fresh browser request when you choose to try again. It never replays the code or saves unverified tokens. A temporary server outage during renewal leaves the saved session in Keychain. A confirmed unusable refresh token clears that session and requires signing in again.

Use **ChatGPT accounts** in the conversation menu to add a registration or return to a saved one. Account numbers distinguish registrations even when email addresses match. Blot repeats authorization for the selected workspace before switching. A retained identity hint may go only to the OpenAI authorization endpoint. Blot keeps each account’s history and model catalog separate and stops foreground tasks when you switch. The last active local slot is saved in app preferences. The sign-out button beside another saved account can end that session without switching to it. Signing out leaves local history visible on this iPhone, so use the device lock and clear sensitive history before sharing the device.

An optional independent review sends two requests with distinct instructions and the same supplied material. Each worker receives only its own targeted corrections. Public GitHub reads and independent review are separate modes.

**Text from photo** uses the system picker for a single image without requesting library access. Photos may download the selected item from iCloud. Apple Vision recognizes text on the device. Blot saves only the text you attach. Sending includes that reviewed text as untrusted evidence. Blot excludes the image, its metadata and the original recognition result from conversation storage and model requests.

PDFKit extracts text from your selected PDF pages on-device. Check the preview for hidden text, incorrect reading order and sensitive details. Blot saves only the selected text and page numbers when you attach. The original PDF, its filename and other pages stay out of the request. Removing a draft attachment leaves the original file in Files.

A text attachment is copied into the draft (up to 32 KB). Review the preview and remove any sensitive content before sending. A targeted reply asks you to review the saved file before sending its text again. Dismissing the review leaves the draft in place. New questions do not automatically attach the original file, but previous answers may quote it.

Sign-in does not send a draft. Model discovery happens after authorization and at launch for a saved session. When sending, the selected model receives the prompt, channel writing preference and completed exchanges from up to six preceding turns in the same channel by default. Replies also include the worker instructions and latest available answer excerpt. The model may ask for the UTC time or supply numbers for one calculation. Blot checks that the app is in the foreground and the grant is still valid. It saves the clock reading or equation with its instruction before sending the result to OpenAI in a second inference round. The calculator has no access to other data on your phone. The assignment and thread show whether that response completed.

Requests set `store: false`. This is a protocol setting, not a guarantee of zero provider retention. Review the terms for your ChatGPT workspace before sending sensitive data.

## OpenAI Docs

**+ → OpenAI Docs** starts with a blank search. Only tapping **Search** sends the terms to the public documentation server. Tapping a result asks the server for that page. Both actions include protocol and client information. Keep sensitive details out of searches. The server receives no ChatGPT token, drafts, channel history or attachments. Opening a link in the browser visits the site separately.

**Attach** saves the page title, URL, read time, excerpt and truncation status in the current draft. You can remove it before sending. Sending includes the excerpt, URL and coverage with your message. The text is treated as untrusted evidence. No documentation read uses a model request.

## GitHub

**Check when I return** is off by default. After a complete review, you can authorize repeat public reads of that repository for this channel. Opening the channel or returning to it in the foreground can send the repository name and time window to GitHub, at most once every 24 hours while enabled. A separate **Also when another channel is open** switch permits the same read when Blot opens elsewhere in the same workspace. It starts off, including for existing permissions.

**Check in the background** is an additional opt-in for that public repository. When iOS gives Blot time and the iPhone is unlocked, it can send the same public request over the available network, including cellular. Blot considers only the current local workspace and checks its local identity against the Keychain. Each wake can read one due repository. All automatic checks of that channel share the same 24-hour limit. Turning off either parent permission clears background access. The check uses no GitHub credentials, requests no linked pull requests and sends no messages. Blot saves the attempt time on this iPhone. A complete check with no new commit IDs advances the date. New results wait for review. Disable it under the channel title to stop future checks. Ending access does not remove earlier results.

When continuing a complete review, **Save check** records the public repository, time range, save time and outcome on this iPhone. This action leaves your draft intact and makes no model request. You can find the record under the channel title in **Saved checks**. Disconnect keeps records. Clearing or deleting the channel removes them.

“No new commits” applies to default branch commits returned for the displayed dates. It requires complete pagination and either no rows or only commit IDs already reviewed in that channel. It says nothing about changes to existing pull requests. Partial or failed checks never advance the next start date.

Pasting a GitHub URL suggests the owner and repository locally. Blot also suggests a saved repository for some questions about changes. Check the suggested start day before tapping **Preview commits**. The start is local midnight, and the result shows the exact UTC window. Preview sends the repository name and dates to api.github.com without account credentials. The phone reads up to two pages of 20 commits from the default branch. Links open GitHub separately.

Opening a failed or interrupted public check in **Needs you** reads only local state. **Check the same dates** makes a new public commit request for that repository and the original time window. It does not repeat pull request lookups, attach the result or send a model request. Only a check with no saved rows can be retried this way.

**Check in channel** starts a separate read for the displayed project and start date. The iPhone saves the check locally and reads the same commit pages. If coverage is complete, it sends the first five returned commit IDs, one at a time, to [GitHub’s public pull request endpoint](https://docs.github.com/en/rest/commits/commits#list-pull-requests-associated-with-a-commit). It stops on a lookup error. The channel retains what came back, including titles you have yet to review. Stopping during lookups keeps completed reads. Leaving Blot interrupts the check. Relaunch never restarts it. Discard the check with the close button, disconnect the source or clear the channel to remove that preview.

Keep typing or switch channels while it runs. Sending a message before attaching the preview sends no evidence from the check. Review the date range, lookup count and selected titles when you return. Only the selected rows and their included lookups enter the draft when you attach them.

**Mark as reviewed** saves the project, dates and complete list of commit IDs, titles, dates and links in the channel on this iPhone. It discards linked pull request details, even when a lookup was incomplete. It sends nothing and leaves return checks off unless previously enabled. Disconnecting stops checks and keeps history. A later review of the same project can label overlapping commit IDs as reviewed, including when you choose to send those commits.

**Check linked pull requests** sends one chosen commit ID and the project name to GitHub. For each lookup Blot keeps up to ten public pull request numbers, statuses and first-line titles, with links built on the phone. It discards descriptions, authors and branch details. The selected titles, numbers, statuses and any coverage warning go to OpenAI on send. **Remove lookup** leaves that information out. Excluding a commit also excludes its lookup.

**Attach selection** saves the reviewed lookup information and the chosen commit IDs, dates, links and first lines (up to 160 characters), the repository and the coverage window. Deselect sensitive titles even though some credential patterns are filtered. No model call happens at this stage. On send, OpenAI receives the short IDs, dates and titles, the repository, and the coverage window. A targeted revision asks you to confirm the saved evidence again, including after disconnection. It never refreshes that evidence automatically. Start a new preview to refresh the data. Ordinary follow-ups can see earlier completed answers, which may quote commit titles.

For a fresh preview of the same public project, **Since last complete review** uses the end of continuous coverage from completed checks in this channel. If a later check skipped a period, **Review missed period** offers the gap first. It starts one second earlier so a change at the exact boundary can appear again. An empty result can count when the request finishes. Skipped titles, partial coverage and interrupted checks never advance the time. Older snapshots without exact timestamps cannot supply a starting point. You can always pick a date instead. No background reads occur.

When you continue a review, Blot compares full commit IDs on the phone against complete reviews for this repository in the current channel. It skips conversations excluded from context. **Reviewed before** is saved with each matching commit you attach. Sending includes that label with the selected short ID. The comparison adds no earlier titles or answers. The label records what was known at preview time.

Disconnect cancels active source workers and removes the repository binding. Prior evidence and answers remain and can be used in follow-ups. Clear the channel to remove that history. Blot cannot delete external commits, provider records or shared exports.

## Brief copies and files

**Reuse a brief** starts with nothing selected. Copying entries creates an independent channel with new local identifiers and **Use in replies** off. No account authorization, connections, check permissions, reminders, result sharing, original request links, drafts or messages are transferred. Calendar copies, follow-ups and quoted answers are excluded from this workflow.

**Save selection to Files** writes the selected types and text to a plain-text JSON file, including any private text you selected. The file provider you choose can synchronize it. Blot does not encrypt, track or delete exported copies. Import reads one file of up to 64 KB for review. Anyone can edit the file, so inspect the text before using it as a role. Deleting the file leaves copies in Blot intact and deleting a channel leaves exported files intact.

## Storage and interruption

**Move to new channel** relocates complete, independent questions and answers within this workspace. It preserves message IDs, dates, exclusions from reply context and the channel’s recent history and mute settings. Request reminders still point to the same messages. Sharing starts off. Drafts, permissions, roles and other brief entries stay in the original channel. An answer may quote earlier messages or private notes. Expand the exchange to review it before moving. Moving it cannot change copies already sent or shared.

The versioned workspace lives under Application Support with complete file protection and backup exclusion. Changes coalesce briefly while typing or streaming. Sending checkpoints first. If the index is unreadable or missing while pages remain, Blot holds back account loading and the composer. Unlock the device and choose **Try again**. Recovery requires an existing readable archive. Keep Blot installed to preserve its files. Relaunch marks unfinished work interrupted. No automatic retries, scheduled model work, iCloud sync, third-party analytics or push notifications.

Signing out stops local jobs and immediately disables the session. Only the token needed to revoke access stays in Keychain until the revocation attempts finish. If iOS closes the app, opening that registration resumes cleanup. Blot retains the verified registration to support reauthorization of the same account. If upstream revocation cannot be confirmed, disconnect the application in ChatGPT settings. Sign-out leaves the transcript on the phone. To erase a single assignment, expand it and choose **Delete request**. The phone removes the original request, revisions, worker drafts, evidence and local reminder. Blot stops local work for that request and active tasks directly linked to it. Unsent references become unavailable. Separately saved preferences remain and can be forgotten from the channel title. Other answers and exports may still contain quotations. Deletion cannot recall information already sent to a service.

To erase an entire local conversation, open the channel title and choose **Clear channel**.

## Result alerts

**Alert me to changes** is a separate, persistent choice for one channel with automatic public checks enabled across the workspace. The optional title phrase stays in the protected workspace. Blot compares it locally and sends neither the rule nor the phrase to GitHub or OpenAI. After a complete matching check outside the open channel, iOS can display “New changes are ready to review in Blot.” The notification contains random identifiers for the check and alert rule. It contains no titles, repository, channel or account details.

Muting the channel, archiving it, disconnecting the repository or turning off cross-channel checks removes the rule. Unmuting leaves alerts off. Disabling background refresh alone still permits alerts from checks on return. Blot validates a tap against the pending review and current workspace. Opening the alert does not attach results or start a model request.

Blot stays quiet by default. **Alert me in other channels** asks for permission to show a single local notification about the current assignment. It uses random identifiers for the request and the specific attempt, plus a generic message. The system receives no channel name, request or answer text. Blot checks the active account and current request before opening the matching thread. Blot sends no remote push.

The choice lasts for the current attempts while Blot stays open. Changing the request, stopping a selected task, muting results, signing out or leaving the app cancels it. Blot stays quiet if you are in the originating channel when the last task finishes. The alert is separate from any scheduled reminder.

## Local reminders

A repeating brief entry advances only when you mark the current one complete. Blot stores its schedule, original wall time and time zone locally. The next entry keeps the text, any original request link, quoted-answer label and **Use in replies** choice. Only the active occurrence can be included as automatic brief context. Completing a follow-up removes its alert. By default the next occurrence has no alert. With **Alert on future dates** enabled, completion first saves the new entry, then requests one generic local notification at that entry’s due time. Blot checks the new entry and workspace again after the request. It never schedules an indefinite series or retries automatically after a lost response. Check **Reminders** for the current schedule. Changing the future preference leaves the current alert alone. No Calendar event or model call is created.

The weekly reminder shortcut recognizes a small set of English phrases locally. When the composer shows the bell, tapping it opens a proposal. The sample answer and corrections stay on the device. Confirming creates or updates a reminder for that request. Only a successful schedule clears the matching draft.

After work stops, expand the result and choose **Remind me to revisit**. Choose a one-time alert or a weekday and time in the displayed time zone. Confirm to request iOS notification permission. Weekly reminders repeat until removed. One local notification per assignment can be changed or removed there. **Reminders** under the channel title reads pending notification dates from iOS and matches opaque identifiers to local requests and open follow-ups in that channel. Opening the list does not request permission. An upcoming date shows the schedule, not a guarantee of delivery. A scheduled alert contains a random identifier and generic text. Changing a follow-up deadline or reopening a completed item invalidates the previous alert target. Tapping opens that assignment in the active workspace. A reminder from another account cannot switch accounts. No inference, GitHub read or periodic check happens on the timer. Archiving preserves reminders. Clearing or deleting a channel removes its pending and delivered reminders.

On a completed request, a scheduled reminder offers an editable copy of your instructions and corrections. If you have multiple results, choose one thread. **Use as draft** leaves earlier answers, files and source selections behind. The new request follows current channel context settings, so earlier messages may still appear in **Review before sending**. No previous permission carries forward. A draft already in progress stays intact.

## Saved workers

Each specialist belongs to one channel. Only the name, role and preferences you save carry forward. Check any instructions you copy into preferences for private details. A new assignment sends those fields as user input with your message to OpenAI under the selected plan. It excludes channel history, writing preferences, the shared brief and the general draft and its attachments. The profile grants no permissions. Normal tool checks still apply.

Each assignment retains the profile it started with, even after edits or removal. Replies and retries use that copy and the thread’s own context. Specialist answers stay out of automatic recent context. You can explicitly select an answer to share elsewhere.

## Recent context

**+ → Review before sending** lets you withhold recent messages, individual enabled brief entries or the writing preference from a new question. Changes affect this send only, including its second worker if selected. They leave the standing settings alone. Follow-up replies, retries and later questions use the channel settings again. The message and answer are still saved in the channel and can become part of recent history. Check attachments and messages for copies of omitted text.

Open the channel title and choose **Review recent context** to inspect the instructions and answer excerpts available for a new question. Exclude an exchange to leave it out of automatic history without deleting the transcript. The six-request window stays fixed when you exclude something. Each included answer is limited to its first 6,000 characters. For replies and retries, automatic history is limited to requests in that preview that precede the selected task. An older task outside the preview gets no automatic history. Other answers may still quote earlier material.

For replies that reuse a file or GitHub snapshot and for retries, expand **Messages in this request** on the review sheet. The sheet also lists enabled brief entries and the writing preference when present. Blot uses the context available when you opened the sheet. Text that streams in later stays in local history and is excluded from this send. If you withdraw an included entry, exclude a message or replace a referenced answer, the old review cannot authorize the changed request. Cancel and open the review again to include newer context.

Turn off **Include recent messages** to leave all earlier exchanges out of new questions. This setting survives clearing the channel. An explicit reply still sends its own thread. Manually selected results, attachments and writing preferences have separate controls. Changes cannot remove information already sent. Blot rechecks the selected context before another inference round.

## Earlier answers

Use **+ → Earlier answer** to search completed answers locally. By default this search stays in the destination channel. To make another channel available, open its title and turn on **Allow result selection**. The picker can then show its requests and finished answers. This setting is separate from storage location. All history stays local until you send or share.

Searching in **Channels** matches channel names and, for channels with **Allow result selection**, requests, corrections and current finished answers. Muting or archiving a channel hides its answer matches. Channel names remain searchable. The search runs in memory on the phone. It creates no separate index and sends no query. Opening a result rechecks access and opens the original thread without copying it.

**Channels → Catch Up** uses the same permission to list outstanding finished results from other channels. Muting or archiving hides them from this list. Those actions leave existing selections valid. Turn off **Allow result selection** to revoke access. Preparing a summary saves only an editable question and references in the first channel. It sends nothing. The first channel’s normal context settings apply when you send.

Review each answer before attaching it. The draft keeps references to up to four specific revisions. The first 6,000 characters of each selected answer are quoted in order in the next request, with a truncation notice when applicable. Open the selection above the composer to check numbering after a removal. Blot sends the numbers and excerpts. Source channel names stay local unless they appear in the text itself. Selecting an answer does not attach the original prompt, source files, credentials, or other messages from the source channel. Answers can contain quotations from those materials. For a correction to a comparison, the worker’s previous response and each numbered excerpt start off. You can include up to 6,000 characters of the response separately. Refreshing its text during the review turns that switch off again. Choose any available excerpts to include again for this reply only. Their numbers stay the same even if other answers are unavailable. Blot checks each selected version and its current sharing permission before sending and again before a tool follow-up. No switch selection survives closing the review. Earlier messages and the worker’s own response may still quote those excerpts.

When retrying a **reply** to a comparison, Blot asks again which numbered excerpts to include. Unavailable versions stay off. The previous response is a separate local copy and may quote sources that are no longer shared. It starts off too. Review up to 6,000 characters before including it. Your own instructions and any enabled channel context can contain quoted text. The unfinished output stays in local attempt history. The new choices apply only to this request.

For an interrupted **original comparison**, **Review retry** shows the original numbered excerpts. All switches start off. Select each excerpt and confirm once to start a new request for that worker. Blot checks the exact revisions and current grants again. These selections expire when you leave the review. To replace or omit an answer, use **Edit copy** and choose sources again.

Revision, removal or withdrawal of permission invalidates a pending selection and blocks the entire send until you review and remove or replace that answer. Restoring permission requires a fresh selection. Withdrawing permission stops local reception of dependent work in other channels. Already sent requests cannot be recalled. Clear the destination channel separately to erase its responses.

## Writing preferences

After a targeted correction, expand the assignment to review the latest instruction as a possible writing preference. It is only saved when you choose **Save**. This replaces the prior preference for that channel and links to the original assignment. Use **Undo** there or edit or forget the preference under the channel title. The preference is passed as user context. Forgetting it does not delete the correction or earlier answers from history.

## Reviewing results

**Keep this outline** suggests short Markdown headings from a selected finished version on this iPhone. Titles can contain private information. Review the exact wording. The brief stores the edited text and a local request link. Saving starts with **Use in replies** off. Enabling it sends this entry as quoted background with future requests in this channel. It grants no permissions. The original conversation may still be included separately as recent history.

**Work and results** searches the current channel on this device. Select a version to see the exact text for Files or the system share sheet. Unfinished output carries a status label. Instructions, attachments, the channel brief and other answers are excluded from this export, though an answer may quote them. Turning on sources adds the evidence window, titles, links and pull request statuses. Review for sensitive content. Any saved or shared copies are outside Blot’s control. **Share transcript** is a separate action that includes channel prompts and current answers.

## Request details

Each failed model request can show its own HTTP status, response category, recognized error code, supported parameter name and validated request ID in the worker thread. These details stay in memory. A new attempt clears just that worker’s details. Erasing a request clears its details. Interrupting the workspace clears them all. A catalog error can show similar details in an alert. Blot does not append arbitrary server messages, request IDs or diagnostic bodies to chat history. Keep support information out of public issues.

## Compare public snapshots

**Keep for comparison** retains a separate local copy of one snapshot per channel, including its reported address, title, time, text and any viewport. Keeping a page clears the pending review and leaves the composer untouched. Only the same channel and address can show a comparison. No fetch, model request or ongoing permission is involved. Choosing **Attach** on a later review includes only that incoming page. Replace the saved copy explicitly or open **Saved page for comparison** under the channel title to forget it. Clearing the channel also removes this copy. Previously attached copies, exports and originals elsewhere remain.

**Ask about changes** makes a separate text attachment from both copies. Review the address, timestamps, truncation warnings, titles and excerpts before preparing the draft. The default includes only the first text difference if present. Including all captured text is optional. No images, pairing secrets or job identifiers are copied into the attachment. Preparing the draft never contacts the host, the source or OpenAI. Sending shares the reviewed text with OpenAI. Forgetting or replacing either original leaves the draft or sent copy intact. Search can match the comparison URL. Opting into a source link on export adds the URL and a label. The answer itself may already quote page content.

## Private browser experiment

With [screen selection](../Host/README.md#choose-a-screen) enabled on both devices, the computer sends a timestamped image and nearby text from the saved public page. Blot stores the latest confirmed screen in the original channel. Scrolling or handing back sends the job ID, screen revision and chosen command over the private connection. A saved read key can retrieve this screen but cannot control the browser. Handing back keeps the selected image with the result on both devices. It does not send anything to OpenAI.

An operator can separately enable [one scheduled public read](../Host/README.md#schedule-one-public-read). Choosing **Schedule one read** sends the page and requested time to the paired computer. That host records the reservation, then fetches at the approved time while the scheduling process stays open. The host can do this after Blot closes and access expires. Signing out, clearing a channel and removing saved access leave the host job in place. Keep its ID or stop it first. Reconnecting grants status and stop access only. No repeating read, model request or automatic attachment is authorized.

Only a Debug iPhone launched for [private pairing](../Host/README.md#pair-a-debug-iphone-over-private-https) offers this route. Pairing sends the eight-digit code to the computer name you enter over HTTPS. Check the exact name on your own terminal. Access expires within ten minutes. The control grant stays in memory. If you enable **Reconnect after closing** before a read, Blot stores a separate read-only key and the job details in this device’s unlocked Keychain. Blot can retrieve status and the result when you reopen the app in any channel of that workspace. The page stays in the originating channel. Older keys limited to that channel still require opening it. Archived channels skip automatic checks. The key cannot start or stop a job. It expires with the original invitation, even if the app closes. Blot keeps at most eight of these records. It requests removal on confirmed completion or channel deletion and removes expired records on subsequent access. Closing the listener immediately invalidates its keys. For an invitation to choose a Wikipedia article, typing and choosing the title stay local. Starting a read sends the approved page address and random job ID. The host fetches the article from English Wikipedia, which can learn the requested title. The saved job includes the computer name for reconnection. The host sees your network address and keeps the source and result locally. The public site sees a request from that host. No ChatGPT login, channel name, draft or account ID goes to the computer. Stop ends active browser work when confirmed. Ending the connection alone leaves any accepted job on the host. Review snapshots as untrusted data before attaching.

## Imported browser snapshots

Opening a supported JSON snapshot copies its reported source URL, capture time, page title, visible text and truncation flag into a local preview in the selected channel. **Later** keeps that copy for review. Unattached previews stay out of messages, including independent reviews. Tap **Attach** to add the preview to the draft, or use the trash button to delete the local preview. A file can be edited, so treat those claims as unverified. Importing does not fetch the URL. Opening the source link contacts that site. Sending includes those text fields in the request to OpenAI. If the snapshot also includes a timestamped browser image, Blot keeps it locally for inspection and omits it from model requests and exported answers. The host job ID, original filename and unrelated JSON fields stay out of that request. As with other attachments, answers may quote the content. Including source links and titles in an exported answer adds the snapshot citation without appending the page body. Deleting the attachment or request does not delete the file in Files or the host’s copy.

## Read aloud

Choosing **Read aloud** passes the finished answer text to Apple’s [speech synthesizer](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/). Blot uses the answer language to request an available voice. It does not request Personal Voice access, record audio, use the microphone or send another model request. Spoken text may include private material quoted in the answer. Check the selected audio output before starting.

## Interrupted responses

When OpenAI starts a response, Blot can save the time this iPhone observed it. The retry review distinguishes confirmed starts from uncertain delivery. The observation stores no provider response ID and cannot establish usage, completion or whether a remote request stopped. Retrying starts a new request and can count against your plan again.

## Sharing into Blot

The [Share extension](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/Share.html) previews a single plain-text selection or HTTPS address up to 32 KB. Saving writes the selection, its kind, random identifiers and creation time to a backup-excluded App Group directory with complete file protection. The app publishes the last workspace’s opaque home identifier there. Channel names, conversation archives, account details and Keychain grants stay outside the group. Check the preview for sensitive text or private query parameters.

When you choose Blot in Safari, [Safari runs a local script](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionScenarios.html) to prepare the preview. On HTTPS pages with one article, it looks at the first 128 paragraphs and section headings and passes up to 8,000 UTF-16 units of text to the extension in memory. It skips forms, editable areas and common hidden elements. This filter cannot detect private information or guarantee that every word was visible. Even signed-in pages can contain sensitive text.

The default saves only the full link, which may contain private parameters. Turn on **Include article excerpt** to save the displayed text with the page address stripped of query and fragment. Review the remaining path as well. It may identify a private document. Blot treats the excerpt as partial, unverified evidence. The address can lead to different content. Cancel to save nothing.

One item can wait per workspace. Later leaves it there. Discard removes it. After seven days it expires and is removed when that workspace next checks the inbox. Attach saves a copy in the channel draft before clearing the waiting item. It follows normal draft retention from then on. Saving and attaching make no network requests. Sending a request with that attachment includes the full selection in model context.


## Saved drafts

Setting a draft aside stores its text, save time and any follow-up references in the local channel. Saved drafts stay outside model input and cross-channel results. Opening a draft puts it back into the composer without sending. The same words may already exist in earlier messages or enabled brief entries. Removing a follow-up leaves its copied text in saved drafts and flags the change. Delete individual copies in **Saved drafts** or clear the channel to remove them all.


**Save question and check** links the public read to one saved draft by a random local identifier. GitHub receives no draft text or draft identifier. Opening or deleting the saved draft separately breaks that link. A retry of the same dates can reuse the link while that exact draft remains saved. Attaching evidence and restoring a question does not submit it. Switching the public repository disables any return checks for the earlier one.
