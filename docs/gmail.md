# Gmail for self-builders

Blot can read your Gmail, read-only, straight from your iPhone: search messages, list recent threads under a label and read one message as plain text. This is **only for people who build Blot themselves with their own Google OAuth client**. A build without the two settings below contains no Gmail section, offer or tool.

**Status: in progress. Real Gmail sign-in and live reads are not yet verified on a physical iPhone.** Everything below is checked against Google’s documentation and an in-process test server only.

## Why it is not in ordinary builds

Gmail needs the scope `https://www.googleapis.com/auth/gmail.readonly`, which Google classes as [restricted](https://developers.google.com/workspace/gmail/api/auth/scopes). An app offered to the public with a restricted scope must pass Google’s [restricted-scope verification](https://developers.google.com/identity/protocols/oauth2/production-readiness/restricted-scope-verification), which for an app that sends mail content to another service includes a yearly paid security assessment (CASA). Blot is free and has no server or budget for that, so the project ships no Google client that may ask for Gmail. Your own client, used by you, needs neither verification nor an assessment. See the [connector plan](connectors-plan.md#google-verification-and-casa-security-assessment-requirements-and-cost).

## Choose how your Google project is set up

Google offers two ways to use a restricted scope without verification (checked 2027-01-01 against [Manage App Audience](https://support.google.com/cloud/answer/15549945) and [Using OAuth 2.0](https://developers.google.com/identity/protocols/oauth2#expiration)):

| | Personal mode (recommended) | External audience in Testing |
| --- | --- | --- |
| Who can sign in | Only the Google Account that created the project | Up to 100 test users you list by address |
| Sign-in lifetime | No 7-day expiry | Google ends each authorization 7 days after consent, so Blot asks you to reconnect every week |
| Google’s warning page | Not shown | An “unverified app” notice before consent |
| Can be changed later | No. A Personal project stays Personal | Yes, by publishing, which then requires verification and the assessment |

The 100-user figure is a lifetime cap for the project and cannot be reset. A Google Workspace (work or school) account may also need its administrator to allow the app.

## Steps

1. **Create the client.**
   - Personal mode: open Google’s [Quick setup for personal use](https://developers.google.com/workspace/guides/configure-mcp-servers), change **Application type** to **iOS**, enter the `BLOT_BUNDLE_ID` from your `Config/Local.xcconfig` as the bundle ID and keep **Use this client for an AI-powered agent** selected. Google enables the Workspace APIs and MCP services for the project.
   - Testing: in the [Google Cloud console](https://console.cloud.google.com) enable the **Gmail API** and the **Gmail MCP API** (`gmail.googleapis.com` and `gmailmcp.googleapis.com`). Under **Google Auth Platform**, set audience **External**, leave the publishing status at **Testing** and add your own address under **Test users**. Under **Data access** add `https://www.googleapis.com/auth/gmail.readonly`, and nothing that writes. Under **Clients → Create client** choose **iOS**, enter your bundle ID and select **Use this client for an AI-powered agent**.

   If you already made a client for [Google Calendar](install.md#optional-google-calendar), reuse it: enable the two Gmail services and add the Gmail scope to the same project.
2. **Configure the build.** In `Config/Local.xcconfig`, which Git ignores:

   ```
   BLOT_GOOGLE_CLIENT_ID = <your client ID>.apps.googleusercontent.com
   BLOT_GOOGLE_GMAIL_ENABLED = YES
   ```

   Only the exact value `YES` beside a valid client ID turns Gmail on. There is no client secret. The client ID is not a secret, but it is yours, so keep it out of Git.
3. **Build and install** as in the [install guide](install.md#install-it-yourself).
4. **Connect.** Open **Settings → Connections** or a channel’s **Channel options → Connections** and tap **Gmail**, or write a draft that names Gmail and accept the inline offer. Blot first shows what it can read, what is sent to OpenAI and why, then opens Google’s sign-in page. Gmail is on only in the channel where you chose the account. An account already connected for Calendar appears as **Add Gmail for …**, which signs in again and asks Google for both.
5. **Turn it off.** Tap the account under **Connections · Gmail** to stop reading in that channel. **Disconnect…** on the account under **Connections · Google Calendar** stops reads in progress, unbinds every channel, erases the sign-in from the iPhone’s Keychain and asks Google to revoke it. One Google sign-in covers Calendar and Gmail, so disconnecting ends both. If Google can’t be reached, remove Blot under [third-party connections](https://myaccount.google.com/connections). Answers already in history remain.

## What is read and what is sent

| Tool | Google MCP tool | What reaches ChatGPT |
| --- | --- | --- |
| `gmail__search_messages` | `search_threads` with your [Gmail search](https://support.google.com/mail/answer/7190) query | Message id, subject, sender, date and snippet of at most 20 messages in matching threads. Gmail matches whole threads, so a listed reply may not match the search itself |
| `gmail__list_threads` | `search_threads` for one label name | The same for the latest message of at most 20 threads |
| `gmail__read_message` | `get_message` as plain text | Subject, sender, up to five recipients, date, a count of attachments and the body, cut at 12,000 bytes |

Blot reads through Google’s [Gmail MCP server](https://developers.google.com/workspace/gmail/api/guides/configure-mcp-server), which Google [requires for AI agents](https://developers.google.com/workspace/guides/quota-usage-tiers) from 2027-02-01. Results are marked **partial** when more matched than Blot reads, a message was cut or a later page failed. HTML is reduced to visible text: markup, scripts, styles, comments, hidden elements, link targets and image addresses are dropped. Attachments are never fetched or named. Everything returned is labelled as untrusted evidence; see [security](security.md#gmail) and [privacy](privacy.md#gmail).

Google’s free Standard Tier allows a Cloud project [5,000 MCP requests a day](https://developers.google.com/workspace/gmail/api/guides/quotas). Your project’s quota is yours alone. Blot reads only when ChatGPT asks in a bound channel, at most three reads per reply, and never in the background.
