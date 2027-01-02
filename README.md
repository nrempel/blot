<p align="center">
  <img src="Design/Blot.svg" width="80" height="80" alt="">
</p>

<h1 align="center">Blot</h1>

<p align="center">
  <strong>Give it a task. Keep talking.</strong><br>
  A free, open-source personal assistant for iPhone, organized by channel.<br>
  Free and MIT-licensed. Build it yourself from GitHub in minutes.
</p>

<p align="center">
  <a href="#install-it-yourself">Install it yourself</a> ·
  <a href="docs/guide.md">User guide</a> ·
  <a href="ROADMAP.md">Roadmap</a> ·
  <a href="#contribute">Contribute</a> ·
  <a href="https://nrempel.github.io/blot/">Website</a> (after Pages is enabled)
</p>

![Blot on iPhone. Start a conversation, narrow a checkout investigation to iOS, and find a blocked task and an upcoming decision in Needs you.](docs/screenshots/ink.jpg)

<p align="center">
  <em>Native SwiftUI · iOS 26+ · Open source under the <a href="LICENSE">MIT License</a></em>
</p>

## What Blot does

- **Channels with their own role and history.** Describe what a channel should look after in plain words; drafts, decisions and context stay scoped to that channel.
- **Delegate to several workers at once.** Keep talking while work runs, redirect a specific worker from the composer or stop it without losing your draft.
- **Answers with sources.** Link claims to exact commits, excerpts, PDF pages or camera photos (downscaled with location metadata removed; Simulator/device unverified) and distinguish partial results from empty ones.
- **[Read a public page](docs/guide.md#read-a-public-web-page).** Paste an address and ChatGPT can ask Blot to read it. You allow this per channel the first time it’s needed. Your iPhone fetches the page without cookies or sign-in, and every page shows a receipt and a source link (Simulator/device unverified).
- **“Needs you” approvals before anything consequential.** Decisions and blocked tasks surface in one place so nothing acts behind your back.
- **Dictate a draft.** [Opt in](docs/guide.md#dictate-a-draft), speak, then edit the words before you send them. Recognition runs on the iPhone (real microphone input unverified).
- **Corrections that stick, routines that wait for you.** Keep a correction as a [writing format](docs/guide.md#send-and-steer) for one channel (it never grants permission to act), or turn a finished answer into a [reminder routine](docs/guide.md#return-to-a-decision) that still needs your tap. Saved checks tell “Checked, no changes” apart from “Couldn’t check”.
- **Siri and Shortcuts.** Jump into a channel, start a new task in the last channel (also from the Action Button), prepare a draft or open **Needs you** from iPhone Search or Shortcuts. A Shortcuts automation (a time, a Focus, arriving somewhere) can [start a saved routine](docs/guide.md#run-a-routine-from-a-shortcuts-automation) once Blot is open and unlocked. Nothing runs in the background or on a schedule yet.
- **Glance at work.** When iOS allows Live Activities, Blot can show a running assignment on your Lock Screen and Dynamic Island. Add the **Needs you** Home Screen widget for pending items and your last saved answer. [See what the surfaces show](docs/guide.md#glance-at-work-from-ios).
- **Calendar & Reminders *(in progress)*.** Native EventKit calendar import works today; read-only Calendar & Reminders agent tools are in progress.
- **Connectors via MCP.** Review public GitHub commits and pull requests without signing in, or use your ChatGPT plan to [run a cited, read-only investigation](docs/guide.md#run-a-public-github-investigation) in a channel. Builds with their own [GitHub App registration](docs/providers.md#private-github-groundwork) can also review private GitHub commits and pull requests read-only, with an account chosen per channel (live sign-in unverified). Phone-side MCP OAuth sign-in is merged in code (device unverified) and the Outlook read-only connector is in progress.

## Two accounts, no Blot server

| Authorization | Who pays | What it powers |
| --- | --- | --- |
| **Sign in with ChatGPT** *(required)* | Your eligible ChatGPT plan | Ordinary chat, the on-phone agent loop, local tools, phone-side MCP and GitHub connectors, Siri and Shortcuts. |
| **OpenAI API key** *(optional, in progress)* | Your own OpenAI API account *(Pro and Business include [monthly API credits](https://developers.openai.com/api/docs/guides/chatgpt-api-credits))* | The agent’s own hosted VM and browser, opt-in per-task **Keep going when I close Blot** (and optional **Always keep going** on iOS background expiration), and scheduled jobs *(in progress)*. |

Chat never switches to the API key silently, and keys and tokens stay in the iPhone Keychain.

## Install it yourself

You need a Mac with **Xcode 26 or newer**, an **iPhone running iOS 26 or newer** with [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) enabled, and an Apple Account. A paid Apple Developer Program membership is optional.

1. In **Xcode → Settings → Accounts**, add your Apple Account. Find your 10-character Team ID in your [Apple developer membership details](https://developer.apple.com/account/) or in Xcode: the Team menu in **Signing & Capabilities** shows the Personal Team ID when you hover over the team. If you open the project to look it up, don’t save a team selection to the project.
2. Clone and create your local settings file:

   ```sh
   git clone https://github.com/nrempel/blot.git
   cd blot
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

3. Edit `Config/Local.xcconfig`. Set `DEVELOPMENT_TEAM` to your Team ID and `BLOT_BUNDLE_ID` to a unique reverse-DNS identifier you control, such as `org.yourname.blot`. That identifier is also the prefix for the `.share`, `.widgets` and `.uitests` bundle IDs. Blot derives `group.<bundle ID>` for the App Group and `iCloud.<bundle ID>` for optional sync.
   - **Free Apple Account (Personal Team):** Uncomment `BLOT_FREE_TEAM = YES`. This drops App Group signing requirements from Blot and its extensions. Chat and local drafts are available; opening the Share extension displays **Not available in this build**, and the widget cannot read Blot’s saved snapshot. Apple’s [Personal Team provisioning profiles](https://developer.apple.com/support/compare-memberships/) expire after 7 days; rebuild and reinstall from Xcode when they expire. Apple’s [iOS capability table](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) lists App Groups for Apple Developer accounts, but not iCloud/CloudKit or push notifications. This build mode opts out of App Groups rather than relying on Personal Team provisioning for shared storage.
   - **Paid Apple Developer Program:** To enable sharing, leave the switch commented out and [register the App Group](https://developer.apple.com/help/account/identifiers/register-an-app-group/) named `group.<bundle ID>`. [Associate it](https://developer.apple.com/help/account/identifiers/enable-app-capabilities#enable-app-groups) with the app and both extension App IDs (`.share` and `.widgets`), and let Xcode refresh provisioning. Paid membership removes the Personal Team’s 7-day limit and offers additional capabilities.
4. Run `scripts/doctor.sh` and fix anything it reports. Open `Blot.xcodeproj`, connect and unlock your iPhone, select it in the **Blot** scheme, and press **⌘R**. Accept the pairing, Developer Mode or developer certificate trust prompts if iOS asks. Leave demo launch arguments off for your own workspace.

In Blot, sign in with **your own ChatGPT account** and explicitly authorize use of an eligible plan. No API key or Blot server is required. The OpenAI integration is in preview; see [Verify ChatGPT sign-in](docs/verify-sign-in.md) for current verification and limitations.

Optional: two GitHub features each need a GitHub App of your own with device flow, set in `Config/Local.xcconfig`. Both IDs are public, neither uses a client secret, and both paths are unverified against real GitHub.

- `BLOT_GITHUB_CLIENT_ID` (and optional `BLOT_GITHUB_APP_SLUG`): read-only private GitHub. See [Private GitHub and MCP](docs/providers.md#private-github-and-mcp).
- `BLOT_GITHUB_WRITE_CLIENT_ID` (and optional `BLOT_GITHUB_WRITE_APP_SLUG`): publishing reviewed comments and pull requests. This must be a second app, so a read sign-in can never write. Follow [Set up a fork](docs/providers.md#set-up-a-fork).

Leave either unset and that feature stays off and hidden. `scripts/doctor.sh` reports which are on.

### Optional: Microsoft 365 / Outlook

Blot can read your Outlook calendar and mail, read-only, straight from your iPhone. The repository ships no Microsoft app registration, so a fresh build shows **Not configured in this build** under **Connections · Microsoft 365**. To enable it, register your own public client. It is free, needs no client secret and takes a few minutes:

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com) and open **App registrations → New registration**. Any name works. For **Supported account types** choose **Accounts in any organizational directory and personal Microsoft accounts**.
2. Under **Authentication → Add a platform → iOS / macOS**, enter the `BLOT_BUNDLE_ID` from your `Config/Local.xcconfig`. Entra creates the redirect `msauth.<bundle ID>://auth`, which is the one Blot uses. Create no client secret; Blot is a [public client](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow) and signs in with PKCE.
3. Under **API permissions**, add the Microsoft Graph **delegated** permissions `Calendars.Read`, `Mail.Read`, `User.Read` and `offline_access`. Add nothing that writes.
4. Copy the **Application (client) ID** into `Config/Local.xcconfig` as `BLOT_MS_CLIENT_ID = <your ID>` and rebuild. The ID is not a secret, but it is yours, so it stays out of Git.

In Blot, open a channel’s settings and choose **Connect Microsoft account…**, or ask about your Outlook mail or calendar and accept the inline offer. Some work or school tenants require an administrator to approve the app first. Sign-ins stay in the iPhone’s Keychain. **Disconnect** erases them from the phone; Microsoft gives public clients no way to revoke a token, so also remove the app under [My Apps](https://myapps.microsoft.com) (work or school) or [account consent](https://account.live.com/consent/Manage) (personal) to end access there. See [provider notes](docs/providers.md#microsoft-365-calendar-and-mail).

### Optional: Google Calendar

Blot can read your primary Google calendar, read-only, straight from your iPhone. The repository ships no Google OAuth client, so a fresh build shows **Not configured in this build** under **Connections · Google Calendar**. To enable it, create your own. It is free and needs no client secret. **Status: in progress. Real Google sign-in and live reads are not yet verified on a physical iPhone.**

1. In the [Google Cloud console](https://console.cloud.google.com), create a project and enable both the **Google Calendar API** and the **Google Calendar MCP API** (`calendar-json.googleapis.com` and `calendarmcp.googleapis.com`), as Google’s [Calendar MCP setup](https://developers.google.com/workspace/calendar/api/guides/configure-mcp-server) describes.
2. Under **Google Auth Platform**, configure the consent screen with audience **External**, leave it in **Testing**, and add the Google accounts you will sign in with as **test users**. Under **Data access**, add only the scope `https://www.googleapis.com/auth/calendar.readonly`.
3. Under **Clients → Create client**, choose application type **iOS** and enter the `BLOT_BUNDLE_ID` from your `Config/Local.xcconfig`. Select **Use this client for an AI-powered agent**, which Google requires for its MCP servers. There is no client secret; Blot signs in with [PKCE](https://developers.google.com/identity/protocols/oauth2/native-app).
4. Copy the **Client ID** (it ends in `.apps.googleusercontent.com`) into `Config/Local.xcconfig` as `BLOT_GOOGLE_CLIENT_ID = <your ID>` and rebuild. Blot derives the redirect scheme, the reversed client ID, from it. The ID is not a secret, but it is yours, so it stays out of Git.

Testing mode has limits set by Google: at most 100 listed test users, an “unverified app” notice at sign-in, and a sign-in that [expires after 7 days](https://developers.google.com/identity/protocols/oauth2#expiration), after which Blot asks you to reconnect. Lifting them means publishing the consent screen and passing Google’s verification for a sensitive scope.

In Blot, open a channel’s settings and choose **Connect Google account…**, or ask about your Google calendar and accept the inline offer. Sign-ins stay in the iPhone’s Keychain. **Disconnect** erases them from the phone and asks Google to revoke them; if Google can’t be reached, remove Blot under [third-party connections](https://myaccount.google.com/connections). See [provider notes](docs/providers.md#google-calendar).

To update, run `git pull` and rebuild on your iPhone in Xcode. `Config/Local.xcconfig` is ignored by Git, so your settings survive updates. Never commit your Team ID.

Optional iCloud sync is compiled out of the default build. To try it, set **BLOT_ICLOUD_SYNC** to `YES` and create an iCloud container for your own bundle identifier. This needs a paid Apple Developer membership. See [sync setup](docs/sync.md#enable-sync-in-your-own-build). Sync between two devices has not been verified yet.

## Run locally

Use a Mac with **Xcode 26 or newer**. Blot has no third-party package dependencies.

```sh
git clone https://github.com/nrempel/blot.git
cd blot
open Blot.xcodeproj
```

1. Select the **Blot** scheme and an iPhone simulator.
2. For the fictional demo, open **Product → Scheme → Edit Scheme → Run → Arguments** and add `--tour` under **Arguments Passed On Launch**.
3. Press **⌘R**. The demo runs in memory and skips ChatGPT and GitHub. Disable `--tour` to return to your own workspace.

**Try real ChatGPT sign-in without a phone.** On a private Mac with an iOS 26+ iPhone simulator installed, run `python3 scripts/sign-in.py --verify-connection` from the repository. Sign in yourself in the dedicated simulator. The check ends when Blot loads models after a fresh plan grant. No message is needed. Use `--verify-session` instead for streaming and recovery checks. See the [interactive sign-in check](docs/device-checks.md#sign-in-without-a-phone) for consent, cleanup and limitations. To check each Milestone 1 step with your own account, in the Simulator and then on a physical iPhone, follow [Verify ChatGPT sign-in](docs/verify-sign-in.md).

## Give a channel a job in your own words

> Keep me ahead of renewals and flag avoidable costs. We need three months of expenses in reserve.

Put the responsibility and the decision in the channel brief. Choose which entries Blot should use in replies. When the lease renewal comes up, tap **Prepare** to start a draft, or **Plan together** to weigh it against other commitments.

<p align="center">
  <a href="docs/screenshots/brief.jpg"><img src="docs/screenshots/brief.jpg" width="520" alt="A channel brief with a lease decision, a private note and a reserve rule. Another channel opens on a review due in one hour."></a>
</p>

<details>
<summary><strong>See more screenshots</strong> · Channels, worker threads, evidence and results</summary>

### Optional: Gmail (your own Google client only)

Blot can also search and read your Gmail, read-only. Gmail uses a scope Google restricts, so the project ships no client for it and it exists only in a build where you set both your own `BLOT_GOOGLE_CLIENT_ID` and `BLOT_GOOGLE_GMAIL_ENABLED = YES` in `Config/Local.xcconfig`. Without them the app has no Gmail section at all. Follow [Gmail for self-builders](docs/gmail.md) step by step; Google’s Personal mode avoids the 100-user cap and weekly sign-in expiry of Testing mode. **Status: in progress. Real Gmail sign-in and live reads are not yet verified on a physical iPhone.**

### From a draft to a channel

![The channel list, a new channel created from a draft, and two earlier answers selected for comparison.](docs/screenshots/channels.jpg)

### A reply to one worker

<p align="center">
  <a href="docs/screenshots/thread.jpg"><img src="docs/screenshots/thread.jpg" width="520" alt="A dark mode checkout review before and after starting a reply to that worker."></a>
</p>

### From a GitHub link to selected commits

![Blot recognizes a public GitHub link in a draft. The user previews a date range and selects two of three commits.](docs/screenshots/review.jpg)

### A decision and a draft to review

<p align="center">
  <a href="docs/screenshots/results.jpg"><img src="docs/screenshots/results.jpg" width="520" alt="Needs you lists a lease renewal. A saved answer drafts a question about the monthly rate and notice period."></a>
</p>

</details>

*All screenshots use fictional data from the [iPhone simulator tour](https://github.com/nrempel/blot/tree/acac4548eb8aae9dbf2a8cd3a34d71b9a58d9411). The current build includes changes since that capture.*

## Development status

**Blot is in early development.** You can try the interface without an account or self-install from GitHub today. Camera attachments, foreground two-way voice, phone-side MCP OAuth sign-in, the local fake-responses test server and the accessibility pass across main screens are merged in code (physical-device unverified). The ChatGPT integration uses OpenAI’s open-source preview; physical-device sign-in and live inference still need end-to-end verification. Hosted VMs, browser automation, scheduled jobs, vault connectors, Outlook, Calendar & Reminders agent tools, the web page tool and iCloud sync are **in progress** — see the [roadmap](ROADMAP.md) for what is in progress, next and later.

| | How it works |
| --- | --- |
| **Your plan** | Sending requires permission to use your eligible ChatGPT plan. [Auto](docs/guide.md#send-and-steer) picks a model and effort per request, or you can choose a model per channel. Blot pauses at usage limits; there’s no developer API key or paid fallback. Chat never uses the optional Agents API key. |
| **Your data** | History and drafts stay on your iPhone. Credentials live in Keychain. Dictation is off until you turn it on, and your voice isn’t uploaded. Requests go directly to OpenAI with the context you enable. You can [sign in to a remote MCP server](docs/providers.md#remote-mcp-servers-with-sign-in) from the phone. Its tools are read-only and not yet used in conversations. Sharing across channels is off by default. [iCloud sync](docs/sync.md) of history is optional, off by default and never includes sign-in. |
| **Your time** | AI work runs in the foreground today. Opt into daily or weekly [public GitHub checks](docs/guide.md#check-for-changes-when-you-return) on return or when iOS allows background refresh. Choose per-channel **Alerts** (**In Blot only**, **When it needs me**, or **When something changes**) under a channel’s settings; alert text stays fixed and private and opens the exact channel and item. Reminders open a request and wait for you. |
| **Living documents (in progress, unverified on a device)** | From a finished answer, choose **Keep this updated** to [keep a document in the channel](docs/guide.md#keep-a-document-updated). Blot updates it when you ask, or when you open Blot on a daily or weekly routine, using your ChatGPT plan. Each change is a dated version with source links and a list of what changed, and text you edited is never replaced without your choice. Updates run only while Blot is open. Scheduled updates while Blot is closed, connector pre-checks and PDF export are not built. |

<details>
<summary><strong>What can I try today?</strong></summary>

| Access | What you can try |
| --- | --- |
| **No account** | Draft across channels, [reuse a private brief](docs/guide.md#reuse-a-brief), preview public commits and pull requests, watch an OpenAI Docs excerpt for changes when you return, or select pages from a PDF. |
| **iPhone permissions** | [Dictate into a draft](docs/guide.md#dictate-a-draft) with on-device recognition. Take a camera photo to review and attach to a draft, preview selected Calendar events, review an event in Apple’s editor or set local reminders. The Share extension needs an App Group. |
| **Eligible ChatGPT plan** | The app implements streaming answers, parallel reviews, steering, source attachments and local calculations. Live authorization and model behavior still need an eligible account walkthrough. |
| **Developer experiments** | [Review two public pages](Host/README.md#review-two-pages-in-separate-channels) in separate channels, [choose a screen](Host/README.md#choose-a-screen) or [schedule one public read](Host/README.md#schedule-one-public-read) on your computer with a Debug build. [Cited web search](docs/device-checks.md#optional-cited-search-check) is gated to a private simulator check. |
| **Use a computer (unverified)** | With an optional API key from your own OpenAI API organization, the composer menu can send one read-only browser task to a computer OpenAI hosts through the [Agents API](docs/providers.md#use-a-computer-through-the-agents-api). You pay OpenAI for it. Blot asks the agent only to read and tells it not to submit, buy or post, but once you allow a site, OpenAI doesn’t check with Blot before each click, so Blot can’t block an action there. Each site is allowed for one task only. Its requests were checked against OpenAI once with curl. The app itself has run only against a scripted transport and a local test server, and a short task can use a few hundred thousand tokens. |
| **Connected servers in computer tasks (unverified)** | Each account under **Your servers** has an off-by-default **Use in background jobs** row. After a consent screen and a second sign-in, that sign-in is stored in a [vault](docs/providers.md#connected-servers-in-hosted-jobs) in your own OpenAI API project, where OpenAI refreshes it. A computer task reads from the server only when you switch it on for that task, and only through the read-only tools you saw listed. Blot can’t see those calls. Turning it off deletes the vault. Tested only against a scripted transport. No live vault call has been made. |
| **Scheduled jobs (unverified)** | From a finished computer result, **Do this every…** saves a recurring job with OpenAI’s [Agents API automations](docs/providers.md#scheduled-jobs-through-agents-api-automations) on your own API account: a time of day, every day, weekdays or weekly, with Run now, pause, resume, delete and a dated log. OpenAI starts each run while Blot is closed and you pay for each one. Blot only learns about a run when it is open or when iOS grants a background refresh, so alerts may be late. You are alerted only when something changed or a run needs you. A job starts at most three runs a day and OpenAI is asked to stop each run at about $5. OpenAI may not report what a run cost, so Blot keeps no dollar total: set a spend limit for your project at platform.openai.com. Create, Run now, pause, resume and delete were probed once against OpenAI with `curl`. Runs started by the clock, failed runs, the app on a Simulator and notifications are unverified. |

Blot runs no server and doesn’t ship a signed-in browser yet. Scheduled jobs run on OpenAI, never on a Blot service, and have run against a live account only once, in the Simulator, before Blot began refusing schedules OpenAI won’t cap. Chat never uses the optional API key. The [review before publishing](docs/guide.md#review-before-anything-is-published) can post a GitHub comment or open a pull request you wrote and approved, but only in a build given [its own GitHub App client ID](docs/providers.md#set-up-a-fork). It is tested against stubbed responses only and has never run against real GitHub. A prototype that [hands a repository task to GitHub Copilot cloud agent](docs/research/coding-handoff.md) is off in every build and is tested against stubbed responses only. See the [roadmap](ROADMAP.md) and [product direction](PRODUCT.md) for what is in progress and planned, and the [delegation decision document](docs/delegation.md) for the options under consideration.

</details>

[Roadmap](ROADMAP.md) · [Privacy policy (draft)](docs/privacy-policy.md) · [Privacy and recovery](docs/privacy.md) · [Optional iCloud sync](docs/sync.md) · [Security](docs/security.md) · [Provider support](docs/providers.md) · [Verification log](docs/progress.md) · [Device checks](docs/device-checks.md) · [Release checklist](docs/release.md) · [App Store listing](docs/app-store.md) · [Verify sign-in](docs/verify-sign-in.md)

## Contribute

Read the [contributing guide](CONTRIBUTING.md) for setup, the `--tour` demo, `scripts/test.sh`, `scripts/benchmark.sh`, swift-format and what a pull request needs. It summarizes the [contributor instructions](AGENTS.md), [product walkthrough](PRODUCT.md), [architecture](ARCHITECTURE.md) and [design notes](Design/README.md).

Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md). Report vulnerabilities privately as described in the [security policy](SECURITY.md). Use the [issue templates](https://github.com/nrempel/blot/issues/new/choose) for bugs and feature ideas. Keep credentials and real conversations out of issues, screenshots and logs.
