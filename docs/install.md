# Install Blot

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

In Blot, sign in with **your own ChatGPT account** and explicitly authorize use of an eligible plan. No API key or Blot server is required. The OpenAI integration is in preview; see [Verify ChatGPT sign-in](verify-sign-in.md) for current verification and limitations.

Optional: two GitHub features each need a GitHub App of your own with device flow, set in `Config/Local.xcconfig`. Both IDs are public, neither uses a client secret, and both paths are unverified against real GitHub.

- `BLOT_GITHUB_CLIENT_ID` (and optional `BLOT_GITHUB_APP_SLUG`): read-only private GitHub. See [Private GitHub and MCP](providers.md#private-github-and-mcp).
- `BLOT_GITHUB_WRITE_CLIENT_ID` (and optional `BLOT_GITHUB_WRITE_APP_SLUG`): publishing reviewed comments and pull requests. This must be a second app, so a read sign-in can never write. Follow [Set up a fork](providers.md#set-up-a-fork).

Leave either unset and that feature stays off and hidden. `scripts/doctor.sh` reports which are on.

### Optional: Microsoft 365 / Outlook

Blot can read your Outlook calendar and mail, read-only, straight from your iPhone. The repository ships no Microsoft app registration, so a fresh build leaves Microsoft 365 out of **Connections**; a Debug build says so in a footnote. To enable it, register your own public client. It is free, needs no client secret and takes a few minutes:

1. Sign in to the [Microsoft Entra admin center](https://entra.microsoft.com) and open **App registrations → New registration**. Any name works. For **Supported account types** choose **Accounts in any organizational directory and personal Microsoft accounts**.
2. Under **Authentication → Add a platform → iOS / macOS**, enter the `BLOT_BUNDLE_ID` from your `Config/Local.xcconfig`. Entra creates the redirect `msauth.<bundle ID>://auth`, which is the one Blot uses. Create no client secret; Blot is a [public client](https://learn.microsoft.com/en-us/entra/identity-platform/v2-oauth2-auth-code-flow) and signs in with PKCE.
3. Under **API permissions**, add the Microsoft Graph **delegated** permissions `Calendars.Read`, `Mail.Read`, `User.Read` and `offline_access`. Add nothing that writes.
4. Copy the **Application (client) ID** into `Config/Local.xcconfig` as `BLOT_MS_CLIENT_ID = <your ID>` and rebuild. The ID is not a secret, but it is yours, so it stays out of Git.

In Blot, open **Settings → Connections** or a channel’s **Channel options → Connections** and tap **Microsoft 365**, or ask about your Outlook mail or calendar and accept the inline offer. Some work or school tenants require an administrator to approve the app first. Sign-ins stay in the iPhone’s Keychain. **Disconnect** erases them from the phone; Microsoft gives public clients no way to revoke a token, so also remove the app under [My Apps](https://myapps.microsoft.com) (work or school) or [account consent](https://account.live.com/consent/Manage) (personal) to end access there. See [provider notes](providers.md#microsoft-365-calendar-and-mail).

### Optional: Google Calendar

Blot can read your primary Google calendar, read-only, straight from your iPhone. The repository ships no Google OAuth client, so a fresh build leaves Google Calendar out of **Connections**; a Debug build says so in a footnote. To enable it, create your own. It is free and needs no client secret. **Real Google sign-in and live reads are not yet verified on a physical iPhone.**

1. In the [Google Cloud console](https://console.cloud.google.com), create a project and enable both the **Google Calendar API** and the **Google Calendar MCP API** (`calendar-json.googleapis.com` and `calendarmcp.googleapis.com`), as Google’s [Calendar MCP setup](https://developers.google.com/workspace/calendar/api/guides/configure-mcp-server) describes.
2. Under **Google Auth Platform**, configure the consent screen with audience **External**, leave it in **Testing**, and add the Google accounts you will sign in with as **test users**. Under **Data access**, add only the scope `https://www.googleapis.com/auth/calendar.readonly`.
3. Under **Clients → Create client**, choose application type **iOS** and enter the `BLOT_BUNDLE_ID` from your `Config/Local.xcconfig`. Select **Use this client for an AI-powered agent**, which Google requires for its MCP servers. There is no client secret; Blot signs in with [PKCE](https://developers.google.com/identity/protocols/oauth2/native-app).
4. Copy the **Client ID** (it ends in `.apps.googleusercontent.com`) into `Config/Local.xcconfig` as `BLOT_GOOGLE_CLIENT_ID = <your ID>` and rebuild. Blot derives the redirect scheme, the reversed client ID, from it. The ID is not a secret, but it is yours, so it stays out of Git.

Testing mode has limits set by Google: at most 100 listed test users, an “unverified app” notice at sign-in, and a sign-in that [expires after 7 days](https://developers.google.com/identity/protocols/oauth2#expiration), after which Blot asks you to reconnect. Lifting them means publishing the consent screen and passing Google’s verification for a sensitive scope.

In Blot, open **Settings → Connections** or a channel’s **Channel options → Connections** and tap **Google Calendar**, or ask about your Google calendar and accept the inline offer. Sign-ins stay in the iPhone’s Keychain. **Disconnect** erases them from the phone and asks Google to revoke them; if Google can’t be reached, remove Blot under [third-party connections](https://myaccount.google.com/connections). See [provider notes](providers.md#google-calendar).

### Optional: Gmail (your own Google client only)

Blot can also search and read your Gmail, read-only. Gmail uses a scope Google restricts, so the project ships no client for it and it exists only in a build where you set both your own `BLOT_GOOGLE_CLIENT_ID` and `BLOT_GOOGLE_GMAIL_ENABLED = YES` in `Config/Local.xcconfig`. Without them the app has no Gmail section at all. Follow [Gmail for self-builders](gmail.md) step by step; Google’s Personal mode avoids the 100-user cap and weekly sign-in expiry of Testing mode. **Real Gmail sign-in and live reads are not yet verified.**

### Optional: iCloud sync

Optional iCloud sync is compiled out of the default build. To try it, set **BLOT_ICLOUD_SYNC** to `YES` and create an iCloud container for your own bundle identifier. This needs a paid Apple Developer membership. See [sync setup](sync.md#enable-sync-in-your-own-build). Sync between two devices has not been verified yet.

## Update your build

To update, run `git pull` and rebuild on your iPhone in Xcode. `Config/Local.xcconfig` is ignored by Git, so your settings survive updates. Never commit your Team ID.

## Run locally

Use a Mac with **Xcode 26 or newer**. Blot has no third-party package dependencies.

```sh
git clone https://github.com/nrempel/blot.git
cd blot
open Blot.xcodeproj
```

1. Select the **Blot** scheme and an iPhone simulator.
2. For the fictional demo, open **Product → Scheme → Edit Scheme → Run → Arguments** and add `--personal-tour` under **Arguments Passed On Launch**. Add `--dark-tour` for dark mode, or use `--tour` instead to see the original developer demo.
3. Press **⌘R**. The demo runs in memory and skips ChatGPT and GitHub. Open **Home** to review a fictional calendar event: **Add event**, **Edit** or **Decline**. Nothing is added to any calendar. Remove the demo arguments to return to your own workspace.

### Check sign-in in Simulator

**Try real ChatGPT sign-in without a phone.** On a private Mac with an iOS 26+ iPhone simulator installed, run `python3 scripts/sign-in.py --verify-connection` from the repository. Sign in yourself in the dedicated simulator. The check ends when Blot loads models after a fresh plan grant. No message is needed. Use `--verify-session` instead for streaming and recovery checks. See the [interactive sign-in check](device-checks.md#sign-in-without-a-phone) for consent, cleanup and limitations. To check each Milestone 1 step with your own account, in the Simulator and then on a physical iPhone, follow [Verify ChatGPT sign-in](verify-sign-in.md).


See the [user guide](guide.md) for everyday use and the [verification log](progress.md) for tested flows.
