# Blot Privacy Policy

**Draft — pending maintainer review. This is not the published App Store privacy policy.**

Blot is a free, open-source iPhone assistant. This policy covers the iPhone app and its Share extension, not the separate developer experiments in the repository.

Blot has no account of its own and no Blot server. It does not run ads, collect analytics or track you. The maintainers do not receive your conversations or app usage. Blot contacts the services below to provide the features you use.

## OpenAI and ChatGPT

You can draft and browse local conversations without signing in. To get an AI answer, sign in with your own ChatGPT account and explicitly allow Blot to use your eligible plan. You enter your password on OpenAI’s page, not in Blot. Signing in does not send a draft or message.

At sign-in, Blot sends OpenAI a randomly generated identifier for this installation. ChatGPT accounts used in that installation share it. It is not an advertising identifier. OpenAI returns account information, such as your email and account ID, and sign-in credentials. Blot keeps the saved account information and credentials in your iPhone’s Keychain and sends them only to OpenAI when needed for account access. Keychain access requires an unlocked device, and these records do not sync to other devices. After you authorize plan use, Blot contacts OpenAI to find the models available to your account.

When you send a message, Blot sends it directly to OpenAI under your authorized account to generate an answer. Depending on the request and your settings, this may include recent messages and answers from the current channel, the thread you reply to, saved notes you’ve enabled for replies, a writing preference, and evidence you’ve chosen to include. Evidence can include excerpts from earlier answers, files, photos, Calendar, OpenAI Docs or GitHub. OpenAI can also ask Blot for the current time or a calculation. The time includes your phone’s local time, UTC offset and time zone, which can indicate your region. Blot runs those checks on your phone and returns their results to OpenAI. Use **Review before sending** to check the context and leave out optional information. Blot does not automatically share content across channels.

## Optional computer tasks on your OpenAI API account

This is off unless you choose **Use a computer** and add an API key from your own OpenAI API organization. Blot stores that key only in your iPhone’s Keychain. It is not synced and Blot’s developers never receive it. Chat does not use it.

When you start a computer task, Blot sends your request directly to OpenAI’s Agents API under your API account. OpenAI runs a web browser on its computer and bills your API account. Blot also sends your decisions about which websites the browser may open, answers you type and, if you choose to sign in to a site, the sign-in details you enter. Blot does not keep those sign-in details. Results, screenshots and files you download are saved on your iPhone. OpenAI keeps the session on your API account until it is deleted or expires. Stopping a task in Blot asks OpenAI to delete it. Deleting the key from Blot does not stop tasks already running. Websites the hosted browser visits receive requests from OpenAI’s computer, not from your iPhone.

If you turn on **Use in background jobs** for a server you connected, Blot asks you to sign in to that server again and sends that sign-in to a credential vault in your own OpenAI API project. OpenAI stores and refreshes it and uses it to read from that server during computer tasks you choose. Turning it off deletes the vault. Blot’s developers never receive it.

If you choose to repeat a computer task on a schedule, Blot saves that schedule with OpenAI under your API account: your request, the time, the time zone and the last result to compare against. OpenAI then starts and bills each run without Blot being open, until you pause or delete the job in Blot or in your API account. Blot keeps a dated log of the runs on your iPhone.

## Public OpenAI Docs and GitHub reads

- **OpenAI Docs.** Tapping **Search** sends your search terms to OpenAI’s public documentation service. Opening a result inside the picker or enabling a check for changes sends the public page address when Blot reads it. These reads include app and protocol information, not your ChatGPT account, Blot’s random device ID, or your drafts and history. They do not use an AI model. Searches of your own channels stay on your phone.
- **Public GitHub.** When you check a public repository, GitHub receives the repository name, the dates for a commit check, any commit IDs needed to look up related pull requests, and your IP address. Blot sends no GitHub credentials, ChatGPT account details, Blot identifier or question text for these reads. Repeat checks are off until you enable them. A separate option allows checks when iOS grants background time. You can turn checks off in the channel or disconnect the repository. Results go to OpenAI only if you include them in a message or its context.

## Microsoft 365 calendar and mail

This is optional and off until you connect a Microsoft account and choose it for a channel. You sign in on Microsoft’s own page; Blot never receives your password. Your Microsoft sign-in is stored only in your iPhone’s Keychain. It is not synced, not sent to OpenAI and not sent to any Blot server, because there is none.

When you ask about your Outlook mail or calendar in that channel, Blot requests read-only data from Microsoft Graph on your behalf: upcoming events in a date range, message subjects and previews that match a search, or the body of one message. Microsoft receives the request and your IP address. Blot sends the events or messages it read to OpenAI, under your ChatGPT account, so the AI can answer. Blot cannot send mail or change your mailbox or calendar.

Disconnecting in Blot erases the sign-in from your iPhone. Microsoft does not let apps of this kind revoke it remotely, so to end access at Microsoft remove Blot under [My Apps](https://myapps.microsoft.com) for work or school accounts or [account consent](https://account.live.com/consent/Manage) for personal accounts. See the [Microsoft Privacy Statement](https://privacy.microsoft.com/privacystatement).

## Google Calendar

This is optional and off until you connect a Google account and choose it for a channel. You sign in on Google’s own page; Blot never receives your password. Your Google sign-in is stored only in your iPhone’s Keychain. It is not synced, not sent to OpenAI and not sent to any Blot server, because there is none.

When you ask about your Google calendar in that channel, Blot requests read-only data from Google on your behalf: events on your primary calendar in a date range or events that match a search. Google receives the request and your IP address. Blot sends the event titles, times, places and organizers it read to OpenAI, under your ChatGPT account, so the AI can answer. Blot cannot create, change, answer or delete events. Blot’s use of information received from Google APIs is limited to showing it to you and answering your request.

Disconnecting in Blot erases the sign-in from your iPhone and asks Google to revoke it. You can also remove Blot under [third-party connections](https://myaccount.google.com/connections). See the [Google Privacy Policy](https://policies.google.com/privacy).

See the [OpenAI Privacy Policy](https://openai.com/policies/privacy-policy/) and the [GitHub General Privacy Statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement) for how each provider handles the data it receives. Opening a source link in the browser contacts that website separately.

## Gmail

Blot as distributed by the project cannot read Gmail. A person who builds Blot with their own Google OAuth client can turn on read-only Gmail for their own account. In such a build, when you ask about your mail in a channel you bound to the account, Blot requests messages from Google on your behalf and sends the sender, subject, date, snippet and, for a message it opens, the text to OpenAI under your ChatGPT account so the AI can answer. Blot cannot send, change or delete mail and does not read attachments. The sign-in is stored only in your iPhone’s Keychain. Blot’s use of information received from Google APIs is limited to showing it to you and answering your request. Disconnecting erases the sign-in and asks Google to revoke it.

## What stays on your iPhone

Blot keeps channel history, unsent drafts, saved notes, attachments, and reminders on your iPhone. The workspace uses iOS file protection, is excluded from device backups and does not sync unless you turn on optional iCloud sync. That setting is off by default and exists only in builds set up for iCloud. When on, it copies channels, messages, drafts and briefs to your private iCloud database through Apple; sign-in and connection credentials, attachments and reminders stay on the iPhone. Turning it off keeps your local history and can delete the iCloud copy. See [optional iCloud sync](sync.md). Channel names can appear in iPhone Search; Blot does not put message content in that index. Copies you export to Files or share with another app follow that destination’s privacy and storage settings.

- **Voice conversations.** When you tap the waveform beside the composer, Blot requests microphone access if needed and uses Apple’s on-device speech recognition and playback. Raw audio is not stored or sent off the phone; there is no cloud speech fallback. iOS may download recognition assets. Only recognized text, with normal authorized channel context, is sent to OpenAI under your ChatGPT plan. The transcript is ordinary channel history. You can revoke microphone access in iOS Settings.
- **Calendar.** If you choose to browse Calendar, iOS asks for Full Access. Blot lists calendars and reads events only from the calendar you select, for a seven-day period. Importing never changes your calendar. Blot copies only the selected titles and times, with automatic sharing off. To send a copy to OpenAI, include it in a message or enable it for replies. If you choose to add an event instead, Blot passes the proposed text and times to Apple’s event editor; you choose where to save it. You can turn off Calendar access in iOS Settings and delete imported copies separately in Blot.
- **Calendar and Reminders in a conversation.** These are off for every channel. If the assistant asks to read Calendar or Reminders to answer you, Blot stops and shows what would be read and sent to OpenAI. Only after you choose calendars or lists does iOS ask for Full Access. Blot then sends OpenAI the titles, times and locations of events from the calendars you chose, for the dates asked, or the titles, due dates and completion of reminders from the lists you chose. Each read is limited to 31 days and 50 items. Notes, guests and links are not sent. Blot never creates, changes or deletes events or reminders. You can turn this off for a channel in its details or in iOS Settings. What was already sent remains in the conversation and is handled by OpenAI under its terms.
- **Reminders and alerts.** These are optional local iOS notifications. Blot uses generic notification text and local identifiers, not your message or channel title. It sends no remote push notifications, and a reminder does not start an AI request. Remove reminders in Blot or turn off notifications in iOS Settings.
- **Share extension.** Saving a link or selected text, with an optional Safari article excerpt or question, puts it in protected storage shared by Blot and its extension on your phone. Saving or attaching it does not contact a server. You can discard a waiting item or remove it from a draft. A waiting item expires after seven days and is removed the next time Blot checks that inbox. If you send it with a message, the included link or text goes to OpenAI.
- **Dictation.** This is off until you turn it on, and iOS then asks for microphone access. Your iPhone turns your voice into draft text. Audio never leaves the phone, and Blot doesn’t save it. iOS may download a language file from Apple. OpenAI gets the text only if you send it. Turn dictation off in Blot, or turn off microphone access in iOS Settings.
- **Documents and photos.** Blot reads selected PDF pages or, with **Text from photo**, recognizes text from a library photo on your phone; when you send that evidence, OpenAI gets the reviewed text and any included page numbers, not the original PDF or library image. If you choose **Camera** or **Photo library**, you attach the picture itself. iOS asks for Camera access the first time; the photo picker shares only the picture you choose. Blot downscales it, removes EXIF and location metadata, optionally runs on-device text recognition, and attaches it to your draft to review before sending. OpenAI receives the downscaled photo and any recognized text only if you send that message. Attaching a text file copies the reviewed text into your draft.

## Withdrawing access and deleting data

You can decline plan access or stop future AI requests by signing out in Blot. Sign-out stops local AI work for that account, disables the local session and asks OpenAI to revoke its access. Blot keeps the account registration for reauthorization. If revocation cannot be confirmed, disconnect Blot in ChatGPT settings. Sign-out does not erase local conversations or delete your ChatGPT account.

Blot keeps local conversation history until you remove it. Use **Delete request** to remove one conversation item or **Clear channel** to erase a channel’s local content, including drafts and reminders. You can also delete channels other than General. Deleting the app from your iPhone removes its local workspace, but iOS can keep Keychain records after uninstalling. Sign out before deleting the app. Clearing or uninstalling does not delete separate exports, Calendar events or data already sent to OpenAI or GitHub. Use the providers’ privacy controls for data they hold and OpenAI’s account controls to manage or delete your ChatGPT account.

## Children

Blot is not directed to children under 13. To use ChatGPT through Blot, you must also meet [OpenAI’s age requirements](https://openai.com/policies/terms-of-use/). If you are a parent or guardian with a privacy concern, contact the maintainers without posting the child’s personal information.

## Changes and contact

If Blot’s privacy practices change, the updated policy will be posted with a new revision date. Check the current policy before using a new feature that shares data.

For general privacy questions, use the [Blot issue tracker](https://github.com/nrempel/blot/issues/new/choose). For a security concern, follow [Blot’s security policy](https://github.com/nrempel/blot/blob/main/SECURITY.md) to report it privately. Do not post credentials, account details, or private conversations in public issues.
