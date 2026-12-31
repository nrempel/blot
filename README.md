# Blot

**Give it a task. Keep talking.**

Blot is an open-source personal assistant for iPhone. Give each channel any role in your own words. Tell Blot what to look after, what success means and when to ask you. Start in General and create channels as you go.

Already typing? Choose **+ → New channel from draft** to move your unsent text into its own channel. Keep it as a draft or make it the role. For the current channel, choose **+ → Use draft as channel role**. Enable **Use in replies** to apply it when you send a request here. Open **… → Channel brief** to review responsibilities, decisions and follow-ups. Follow-ups surface a day ahead. **Prepare** puts an editable question in the composer. When several follow-ups are open, choose **Plan together** and select the ones you want Blot to prioritize.

Ask a new question while an answer streams, or expand an assignment and choose **Reply** to revise just that answer. Tap the task name to open its full thread, evidence and earlier answers. Blot keeps your channel draft and each worker’s unsent reply separately.

![Blot welcomes a question, takes a targeted reply and highlights two decisions](docs/screenshots/ink.jpg)

*Fictional iPhone simulator screens at [acac454](https://github.com/nrempel/blot/tree/acac4548eb8aae9dbf2a8cd3a34d71b9a58d9411).* [Channels and comparison](docs/screenshots/channels.jpg) · [Worker thread](docs/screenshots/thread.jpg) · [GitHub review](docs/screenshots/review.jpg) · [Channel brief](docs/screenshots/brief.jpg) · [Needs you and answer review](docs/screenshots/results.jpg) · [Test evidence](docs/progress.md)

## Development status

Early native SwiftUI build for iOS 26+. Local conversations, drafts, reply targets and interruption recovery work independently of authentication. ChatGPT authorization and inference are implemented against OpenAI’s open-source preview. **Physical iPhone sign-in and live inference remain unverified.** See [verification notes](docs/progress.md), [provider compatibility](docs/providers.md) and [device checks](docs/device-checks.md).

- Choose **+ → Add independent review** for two concurrent requests under one assignment. The second worker checks assumptions and risks independently. Expand the row to steer or stop one worker. **Stop all on this request** lets you review the group before stopping the remaining workers. Other requests keep going. Both requests use your plan.
- No developer API key, Blot server or paid fallback. Sending requires explicit permission to use your eligible ChatGPT plan. If you signed in without granting it, choose **Enable ChatGPT plan** from the composer or channel details. The account’s first listed model is the default. Choose a different one in the conversation menu.
- If plan usage is limited, Blot pauses new requests across that account’s channels. Check [ChatGPT usage](https://chatgpt.com/settings/usage), then choose **Resume requests** when ready. Resume leaves drafts and interrupted tasks untouched.
- Paste a public GitHub link or tap **+ → Public GitHub**. Review the suggested start date, preview default-branch commits and choose which titles to include. Use **Check linked pull requests** to include the reviewed titles and statuses for a selected commit. Use **Since last complete review** to pick up where you stopped. If two complete reviews leave a gap, **Review missed period** offers the earliest gap first. **Preview earlier half** can narrow a partial read. You can read public changes before signing in. Blot also accepts UTF-8 text files up to 32 KB.
- In the sidebar, expand **Working** to jump straight to a running worker in any channel. **Needs you** brings together interrupted tasks, blocked requests and follow-ups due within a day. Select an item to open it. Mute routine result updates under the channel title.
- Open **Work and results** under a channel title to search earlier versions, repository names and coverage notes, or save a reviewed answer to Files. You can include source titles and links.
- Open **Channel brief → From Calendar** to preview the next seven days in one calendar. Review selected titles and start times before saving local follow-ups. Blot never changes Calendar.
- Expand a completed answer for a one-time or weekly reminder. Under the channel title, **Reminders** shows the next alert and time zone for each scheduled item. Tap an entry to change or remove it. Only a tap on a notification returns you to the task. No agent runs on a timer.
- Choose **+ → Earlier answer** to compare up to four results. Cross-channel selection is off by default. Enable it under each source channel title. Tap the attached answers above your draft to review the numbered excerpts, add another or remove one. To retry an interrupted comparison, open **Review retry** and reselect each answer.
- Work runs in the foreground. Type **stop that** to stop the current task or choose one if several are running. Stop closes local reception. A request that already reached OpenAI may still count toward usage. Replying starts a new request with earlier instructions and available partial text. No unattended execution.
- History stays on this device. Open the channel title to review connections, review recent context, change writing preferences, share text or clear the channel. You can omit individual requests from future context or turn automatic history off for that channel. [Data handling and recovery](docs/privacy.md)

## Run locally

Open [Blot.xcodeproj](Blot.xcodeproj) with Xcode 26 or newer. Select the shared **Blot** scheme and an iPhone simulator. Press **Command-R** for the ordinary app. No third-party packages are required. To run on a physical iPhone, select your development team and a unique bundle identifier.

For a fictional walkthrough, add the Debug launch argument `--tour`. This mode uses memory-only data and skips ChatGPT and GitHub. Remove the argument to return to the ordinary app.

## Contribute

Portable checks run on Linux for pull requests and main. They cover request construction, streaming, local storage, recovery, channel behavior, export and Xcode project membership. Native UI and system permissions still need Xcode. No sign-in, paid requests or live provider calls are needed for the default suite.

1. Read [AGENTS.md](AGENTS.md), the [product walkthrough](PRODUCT.md), [architecture](ARCHITECTURE.md) and [ink design notes](Design/README.md).
2. Run `scripts/test.sh` with Swift 6 and Python 3.10+ on Linux or macOS for portable behavior checks and Swift parsing. Use `scripts/test.sh --live` to also read public GitHub commits and check the newest commit’s pull requests anonymously. Add `--live-association` to check a known public Swift project pull request.
3. Build locally in Xcode and run affected tests from the Test navigator. For a full [simulator tour](docs/tours.md), press **Command-U** and inspect the thirteen attachments. Use synthetic data only.
4. Include reproduction steps, checks performed and remaining device or provider gaps in pull requests. Report security issues privately via GitHub when available. Never attach credentials, raw session data or private conversations.

[MIT License](LICENSE)
