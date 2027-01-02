<p align="center">
  <img src="Design/Blot.svg" width="80" height="80" alt="">
</p>

<h1 align="center">Blot</h1>

<p align="center">
  <strong>A personal AI assistant for iPhone, organized by channel.</strong><br>
  Give each channel a role. Delegate a task. Keep talking.
</p>

<p align="center">
  <a href="#run-locally">Try the demo</a> ·
  <a href="docs/guide.md">User guide</a> ·
  <a href="#development-status">Project status</a> ·
  <a href="#contribute">Contribute</a> ·
  <a href="https://nrempel.github.io/blot/">Website</a> (after Pages is enabled)
</p>

![Blot on iPhone. Start a conversation, narrow a checkout investigation to iOS, and find a blocked task and an upcoming decision in Needs you.](docs/screenshots/ink.jpg)

<p align="center">
  <em>Native SwiftUI · iOS 26+ · Open source under the <a href="LICENSE">MIT License</a></em>
</p>

## Give a channel a job in your own words

> Keep me ahead of renewals and flag avoidable costs. We need three months of expenses in reserve.

Put the responsibility and the decision in the channel brief. Choose which entries Blot should use in replies. When the lease renewal comes up, tap **Prepare** to start a draft, or **Plan together** to weigh it against other commitments.

<p align="center">
  <a href="docs/screenshots/brief.jpg"><img src="docs/screenshots/brief.jpg" width="520" alt="A channel brief with a lease decision, a private note and a reserve rule. Another channel opens on a review due in one hour."></a>
</p>

## Keep talking while work is underway

- **Talk with Blot.** Tap the waveform in a channel to start a voice conversation on iOS 26. When on-device speech recognition is available, only text goes to your ChatGPT plan and both turns stay in the channel. Speak to interrupt a reply. Approvals still require an on-screen tap.
- **Get a second opinion.** Add an independent review to run two requests side by side. The composer shows which worker will get your reply. Clear that target to return to your Blot draft without losing the reply.
- **[Keep a specialist](docs/guide.md#keep-a-specialist).** When a follow-up gets the approach just right, save the instructions you want to use again. Give the next task a fresh thread.
- **Bring the evidence.** Review public GitHub changes without signing in. Ask for a private alert when a new commit title matches a phrase. Capture a photo with the camera (downscaled with location metadata removed), choose pages from a PDF, attach a text file, or compare selected excerpts from earlier answers. You choose what goes into the next message.
- **Pick up loose ends.** Open **Needs you** for decisions and upcoming follow-ups. Turn a passage from a finished answer into a follow-up. For a repeating responsibility, completing it adds the next date. [Set aside a draft](docs/guide.md#keep-several-drafts-in-a-channel) when something else needs attention.
- **[Jump in from iPhone Search or Shortcuts](docs/guide.md#open-blot-from-shortcuts-or-search).** Open a channel, prepare a draft to review and send yourself, or go straight to **Needs you**.

<details>
<summary><strong>See more screenshots</strong> · Channels, worker threads, evidence and results</summary>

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

**Blot is in early development.** You can try the interface without an account. The ChatGPT integration uses OpenAI’s open-source preview. Sign-in on a physical iPhone and live inference still need end-to-end verification.

| | How it works |
| --- | --- |
| **Your plan** | Sending requires permission to use your eligible ChatGPT plan. Blot pauses at usage limits. There’s no developer API key or paid fallback. |
| **Your data** | History and drafts stay on your iPhone. Credentials live in Keychain. Requests go directly to OpenAI with the context you enable. You can [sign in to a remote MCP server](docs/providers.md#remote-mcp-servers-with-sign-in) from the phone. Its tools are read-only and not yet used in conversations. Sharing across channels is off by default. |
| **Your time** | AI work runs in the foreground. Opt into daily or weekly [public GitHub checks](docs/guide.md#check-for-changes-when-you-return) on return or when iOS allows background refresh. Reminders open a request and wait for you. |

<details>
<summary><strong>What can I try today?</strong></summary>

| Access | What you can try |
| --- | --- |
| **No account** | Draft across channels, [reuse a private brief](docs/guide.md#reuse-a-brief), preview public commits and pull requests, watch an OpenAI Docs excerpt for changes when you return, or select pages from a PDF. |
| **iPhone permissions** | Take a camera photo to review and attach to a draft, preview selected Calendar events, review an event in Apple’s editor or set local reminders. The Share extension needs an App Group. |
| **Eligible ChatGPT plan** | The app implements streaming answers, parallel reviews, steering, source attachments and local calculations. Live authorization and model behavior still need an eligible account walkthrough. |
| **Developer experiments** | [Review two public pages](Host/README.md#review-two-pages-in-separate-channels) in separate channels, [choose a screen](Host/README.md#choose-a-screen) or [schedule one public read](Host/README.md#schedule-one-public-read) on your computer with a Debug build. [Cited web search](docs/device-checks.md#optional-cited-search-check) is gated to a private simulator check. |

Blot doesn’t provision a hosted computer, run scheduled investigations while closed, control a signed-in browser or change anything in a connected service. The [review before publishing](docs/guide.md#review-before-anything-is-published) is built and tested against stubbed responses only. It stays off until a separate write-capable connection exists. See the [product direction](PRODUCT.md) for the longer-term experience and the [delegation decision document](docs/delegation.md) for the options under consideration.

</details>

[Privacy policy (draft)](docs/privacy-policy.md) · [Privacy and recovery](docs/privacy.md) · [Security](docs/security.md) · [Provider support](docs/providers.md) · [Verification log](docs/progress.md) · [Device checks](docs/device-checks.md) · [Release checklist](docs/release.md) · [Verify sign-in](docs/verify-sign-in.md)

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

To run on a physical iPhone, follow [Install it yourself](#install-it-yourself).

## Install it yourself

You need a Mac with **Xcode 26 or newer**, an **iPhone running iOS 26 or newer** with [Developer Mode](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device) enabled, and an Apple Account. A paid Apple Developer Program membership is optional.

1. In **Xcode → Settings → Accounts**, add your Apple Account. Find your 10-character Team ID in your [Apple developer membership details](https://developer.apple.com/account/) or in Xcode: the Team menu in **Signing & Capabilities** shows the Personal Team ID when you hover over the team. If you open the project to look it up, don’t save a team selection to the project.
2. Clone and create your local settings file:

   ```sh
   git clone https://github.com/nrempel/blot.git
   cd blot
   cp Config/Local.xcconfig.example Config/Local.xcconfig
   ```

3. Edit `Config/Local.xcconfig`. Set `DEVELOPMENT_TEAM` to your Team ID and `BLOT_BUNDLE_ID` to a unique reverse-DNS identifier you control, such as `org.yourname.blot`. That identifier is also the prefix for the `.share` and `.uitests` bundle IDs. Blot derives `group.<bundle ID>` for the App Group and reserves `iCloud.<bundle ID>` for future sync.
   - **Free Apple Account (Personal Team):** Uncomment `BLOT_FREE_TEAM = YES`. This drops App Group signing requirements from Blot and its Share extension. Chat and local drafts are available; opening the Share extension displays **Not available in this build**. Apple’s [Personal Team provisioning profiles](https://developer.apple.com/support/compare-memberships/) expire after 7 days; rebuild and reinstall from Xcode when they expire. Apple’s [iOS capability table](https://developer.apple.com/help/account/reference/supported-capabilities-ios/) lists App Groups for Apple Developer accounts, but not iCloud/CloudKit or push notifications. This build mode opts out of App Groups rather than relying on Personal Team provisioning for shared storage.
   - **Paid Apple Developer Program:** To enable sharing, leave the switch commented out and [register the App Group](https://developer.apple.com/help/account/identifiers/register-an-app-group/) named `group.<bundle ID>`. [Associate it](https://developer.apple.com/help/account/identifiers/enable-app-capabilities#enable-app-groups) with both the app and the `.share` extension’s App IDs, and let Xcode refresh provisioning. Paid membership removes the Personal Team’s 7-day limit and offers additional capabilities; this checkout does not include widgets, iCloud sync or remote push.
4. Run `scripts/doctor.sh` and fix anything it reports. Open `Blot.xcodeproj`, connect and unlock your iPhone, select it in the **Blot** scheme, and press **⌘R**. Accept the pairing, Developer Mode or developer certificate trust prompts if iOS asks. Leave demo launch arguments off for your own workspace.

In Blot, sign in with **your own ChatGPT account** and explicitly authorize use of an eligible plan. No API key or Blot server is required. The OpenAI integration is in preview; see [Verify ChatGPT sign-in](docs/verify-sign-in.md) for current verification and limitations.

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

## Contribute

Read the [contributing guide](CONTRIBUTING.md) for setup, the `--tour` demo, `scripts/test.sh`, `scripts/benchmark.sh`, swift-format and what a pull request needs. It summarizes the [contributor instructions](AGENTS.md), [product walkthrough](PRODUCT.md), [architecture](ARCHITECTURE.md) and [design notes](Design/README.md).

Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md). Report vulnerabilities privately as described in the [security policy](SECURITY.md). Use the [issue templates](https://github.com/nrempel/blot/issues/new/choose) for bugs and feature ideas. Keep credentials and real conversations out of issues, screenshots and logs.
