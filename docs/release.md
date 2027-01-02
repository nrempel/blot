# Release checklist

This page prepares Blot for TestFlight and the App Store. The text to paste into App Store Connect is in [App Store listing](app-store.md). Nothing here runs automatically, and no workflow in this repository signs, uploads or submits a build. Leave Xcode Cloud disabled. Apple and OpenAI sources were reviewed on 2027-01-01. Check them again before you submit.

## Before App Store review

These items are still open. Internal TestFlight testing can start once sign-in works on a device.

- [ ] **Verify sign-in on an iPhone.** Complete the [sign-in runbook](verify-sign-in.md). Sign-in and live answers have not been verified on a physical iPhone.
- [ ] **Publish and link the privacy policy.** A [draft](privacy-policy.md) exists and needs maintainer review (rendered at `site/privacy.html`). Enable GitHub Pages (**Settings → Pages → Source: GitHub Actions** — GitHub Pages allows only one source) so `.github/workflows/pages.yml` publishes the static site (`https://nrempel.github.io/blot/`), the privacy policy (`https://nrempel.github.io/blot/privacy.html`), and `docs/oauth/client-metadata.json` at `https://nrempel.github.io/blot/oauth/client-metadata.json` when present; `.nojekyll` is included and leaves room for a future `site/.well-known/` OAuth client metadata file (do not commit credentials). Once reviewed, remove the draft notice and add the final privacy policy URL in App Store Connect and in the app as required by [Guideline 5.1.1](https://developer.apple.com/app-store/review/guidelines/#5.1.1). Blot has no in-app link yet. The [Sign in with ChatGPT terms](https://openai.com/policies/sign-in-with-chatgpt-terms/) require showing users a privacy notice before their data is processed.
- [ ] **Prepare a review account.** See [the review notes](#app-review-notes).
- [ ] **Set the version.** It is 0.1 today. Apple expects betas to stay in TestFlight.

## What the build declares

| Item | Value | Reason |
| --- | --- | --- |
| Tracking | No, with no tracking domains | Blot has no ads, analytics or third-party SDKs. |
| Required-reason API | User defaults, `CA92.1` | Blot stores the selected workspace and a dismissed notice for its own use. |
| Collected data | Other User Content, Photos or Videos, Device ID, Search History | See [the privacy answers](#app-privacy-answers). |
| `ITSAppUsesNonExemptEncryption` | `false` | See [export compliance](#export-compliance). |

The Share extension uses no required-reason API, so it has no manifest of its own. `Tests/Project.py` checks these values and searches the source for common undeclared APIs. Its search is not exhaustive, so also read Xcode's privacy report for the archive.

### Permission text

| Permission | Build | Status |
| --- | --- | --- |
| Calendar, full access | All | Explains what is shown, what is copied and that importing never changes the calendar. The same text covers the read-only `calendar_events` tool, which asks only after the person allows Calendar on the inline card in a channel. |
| Reminders, full access | All | Explains that titles, due dates and completion are read from chosen lists when asked in a channel, and that Blot never changes reminders. Requested only from the inline card, never at onboarding. |
| Camera | All | Asked when the person chooses **Camera** to attach a photo to a draft. Explains that the photo is shrunk, loses its location data and goes to OpenAI only on send. The Debug text also covers scanning a private browser invitation, which Release builds do not contain. |
| Notifications | All | iOS supplies the prompt. No usage text exists for it. |
| Photos | None needed | The system picker shares only the chosen photo. Blot never saves to the library. |
| Local network | None needed | Sign-in listens on `127.0.0.1` only, which needs no permission. The private browser experiment that reaches a computer is Debug-only. |
| Adding a calendar event | None needed | Apple's event editor handles it. |
| Microphone | All | Asked after turning on dictation or tapping the composer waveform, whichever comes first. Explains that recognition happens on this iPhone and no audio is saved. |
| Speech recognition | None needed | Dictation and voice conversations use Apple's on-device transcribers, which work without it. Don't add `SFSpeechRecognizer` without revisiting this. |
| Location, contacts | Not used | Read aloud plays audio and never records. |

The microphone text is in `Blot/Info.plist`, which both build configurations use. Audio never leaves the iPhone, so the manifest lists no audio data. Recognized text that is sent is already covered by **Other User Content**.

If you add a permission, update this table, the build settings for both configurations and [privacy](privacy.md).

### Export compliance

Blot uses HTTPS through URLSession, Keychain, file protection, SHA-256 for the sign-in challenge and RSA signature checks. Apple's operating system provides all of it, and Blot contains no cryptography of its own. The key answers the encryption question for each upload. The person submitting remains responsible for the answer. Review it again if you add a cryptography library or an encryption feature. Optional iCloud sync is off in the default build (`BLOT_ICLOUD_SYNC=NO`). A build that turns it on stores content in CloudKit encrypted fields, which Apple also provides; review the export answer, the privacy answers below and [sync](sync.md) before shipping such a build. See [Apple's overview](https://developer.apple.com/help/app-store-connect/manage-app-information/overview-of-export-compliance).

## App privacy answers

Apple counts data as collected when the developer or a partner can read it for longer than the request takes. Blot has no server, and the maintainer receives nothing. OpenAI receives each request, and its [API data policy](https://developers.openai.com/api/docs/guides/your-data) describes abuse-monitoring logs kept for up to 30 days by default. Confirm which retention terms apply to ChatGPT plan requests. Until then, these answers treat OpenAI's retention as collection.

In App Store Connect, answer **Yes, we collect data from this app**. Then enter:

| Data type | Purpose | Linked to the user | Tracking | What it covers |
| --- | --- | --- | --- | --- |
| User Content → Other User Content | App Functionality | Yes | No | Messages, enabled history and brief entries, selected answers, document text, calendar titles and, once allowed in a channel, event titles, times and locations and reminder titles and due dates sent to OpenAI |
| User Content → Photos or Videos | App Functionality | Yes | No | A photo taken with **Camera** or chosen from **Photo library** and attached to a message, downscaled with its metadata removed, sent to OpenAI on send |
| Identifiers → Device ID | App Functionality | Yes | No | A random ID made by Blot and sent to OpenAI at sign-in. Accounts on the same iPhone share it. |
| Search History → Search History | App Functionality | No | No | Terms typed in OpenAI Docs search. They go to OpenAI without an account or identifier. |

Leave the other types unselected, for these reasons:

- **Name, email and user ID.** OpenAI returns these to the iPhone at sign-in. Blot keeps them in Keychain and sends them only back to OpenAI.
- **Text from photo.** Text is read from a chosen library photo on the iPhone. That image is not sent. **Camera** and **Photo library** pictures are declared above.
- **Other searches.** Searches in channels and results stay on the iPhone, so they add nothing to Search History.
- **Usage data and diagnostics.** Blot sends none. Crash reports that people share with Apple are Apple's collection.
- **Public GitHub reads.** GitHub receives a repository name, dates and the IP address, with no Blot account or identifier.

Keep these answers the same as `Blot/PrivacyInfo.xcprivacy`. Update both when a feature sends something new.

## App Review notes

Adapt this text for the **Notes** field. Replace the bracketed parts in App Store Connect only. Never commit review credentials.

> Blot is a free, open-source assistant for iPhone. It has no in-app purchases, ads or Blot account.
>
> SIGN-IN. Blot is a client for the user's own ChatGPT account. Tap Continue with ChatGPT, read the disclosure and tap Continue. OpenAI's sign-in page opens in the iOS sign-in sheet (ASWebAuthenticationSession). Blot never sees the password. After approval, the page returns to a temporary listener on 127.0.0.1 inside the app. Tokens stay in this iPhone's Keychain.
>
> AI DATA SHARING. Before sign-in, Blot names OpenAI and lists what it receives: the message, recent answers and requests in the channel, its writing preference, enabled brief entries and selected evidence. Signing in sends no message.
>
> PLAN USE. Requests use the eligible ChatGPT plan that the user authorizes. Blot sells no access and links to no purchase. At a usage limit it pauses and keeps the draft.
>
> REVIEW ACCOUNT. [Email and password in the sign-in fields. State that the account has an eligible plan and explain any verification step.]
>
> WITHOUT AN ACCOUNT. Blot shows only its sign-in screen until the user signs in.
>
> SIGN OUT. Tap the channel title to open the channel page, and tap Sign out. Blot removes its access and asks OpenAI to revoke the token. Clear channel, or Delete channel for channels other than General, erases local history.
>
> BACKGROUND. Background refresh is used only for public GitHub checks that the user turns on. No AI request runs in the background.
>
> CALENDAR. Full access is requested only after the user chooses From Calendar and then Choose calendar, or taps Choose calendars on the card shown when the assistant asks to read events in a channel. Blot never writes to the calendar.
>
> REMINDERS. Full access is requested only after the user taps Choose lists on the card shown when the assistant asks to read reminders in a channel. It is off for every channel until then and can be turned off in channel details. Blot never writes to Reminders.

Questions to prepare for:

- **Login services (4.8).** Blot relies on the exception for a client of a specific third-party service. Apple decides whether it applies.
- **Account deletion (5.1.1).** Blot creates no account of its own. ChatGPT accounts are managed with OpenAI.
- **Demo access (2.1).** `--tour` exists only in Debug builds, so a reviewer cannot use it. Apple requires a working review account, or its prior approval for a built-in demo mode.
- **Branding.** Don't suggest that OpenAI sponsors or endorses Blot in the name, icon, screenshots or description.

## Ship to TestFlight

Run from a clean `main` checkout on a trusted Mac with an Xcode version
[Apple currently accepts](https://developer.apple.com/news/upcoming-requirements/).
Keep Xcode Cloud disabled and never provide signing credentials to PR runners.
Fork maintainers need their own paid Apple Developer team, app and `.share`
bundle IDs, App Group associated with both IDs, and App Store Connect app record.
See [Install it yourself](install.md#install-it-yourself) for the identifiers.

In your local environment, set `DEVELOPMENT_TEAM` to your Apple Team ID and
`BLOT_BUNDLE_ID` to your app's bundle ID. Supply an App Store Connect **team**
API key with permission to sign, upload and manage TestFlight: set
`ASC_API_KEY_ID`, `ASC_ISSUER_ID` and either `ASC_API_KEY_PATH` (path to a
private `.p8` file) or `ASC_API_KEY_P8_BASE64` via your secret manager.
Keep the key out of the repository and shell history.

```sh
scripts/testflight.sh --wait --group Team --notes 'What changed and what to try.'
```

The script uses automatic signing and a UTC build number. `--group` and
`--notes` imply `--wait`; omit all three to stop after upload. Use your own
existing internal beta group name. Add `--no-upload` to archive without
exporting or calling the TestFlight API; the temporary key and archive are
removed on exit. `ALLOW_BRANCH=1` permits a deliberate build of another
revision but still requires a clean tree. Run at most once per UTC minute to
avoid reusing a build number. If a step fails after upload, check the printed
build number in App Store Connect before uploading again.

## Manual TestFlight steps

The maintainer runs these steps by hand on a trusted Mac.
To install from source on your own iPhone without TestFlight, see [Install it yourself](install.md#install-it-yourself).

1. Start from a clean checkout of `main` with passing checks. Use an Xcode version that [Apple currently accepts](https://developer.apple.com/news/upcoming-requirements/).
2. Register the bundle ID, the `.share` extension ID and the App Group described in [Install it yourself](install.md#install-it-yourself). Forks use their own `BLOT_BUNDLE_ID`.
3. Create the app record in App Store Connect. Don't connect Xcode Cloud.
4. Set `DEVELOPMENT_TEAM` and `BLOT_BUNDLE_ID` in `Config/Local.xcconfig`. Leave `BLOT_FREE_TEAM` off. Run `scripts/doctor.sh`. Don't commit the team ID.
5. Set the same version and a new, higher build number on both targets.
6. Run `scripts/test.sh`. Install a Release build on an iPhone and repeat the [device checks](device-checks.md) that affect this release.
7. Select **Any iOS Device**, then **Product → Archive**. In Organizer, Control-click the archive and choose **Generate Privacy Report**. Compare it with the answers above.
8. Choose **Validate App** and fix any problems.
9. Choose **Distribute App → TestFlight Internal Only**. This uploads the build and prevents it from going to external testers or the App Store.
10. Wait for processing. Confirm App Store Connect does not ask about encryption. Add internal testers, install through TestFlight, and check sign-in, relaunch, sharing and a reminder.

External testing needs a separate upload without the internal-only option, test information and beta review. Use the review notes above.

## Screenshot checklist

App Store Connect accepts one to ten screenshots per size. Apple currently requires the medium Dynamic Island iPhone size, and accepts the large size too. Check the [current sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications) on the day. Blot is iPhone only, so it needs no iPad set.

- [ ] Use a simulator of the required size, in English, at the default text size.
- [ ] Set a clean status bar with `xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3`.
- [ ] Launch the Debug app with `--tour`. Add `--brief-tour` or `--comparison-tour` for those screens. Everything shown is fictional.
- [ ] Save with `xcrun simctl io booted screenshot NAME.png`. Confirm the size and that the image has no transparency.
- [ ] Show only features that work in the Release build. Leave out the private browser, cited web search and other Debug or simulator features.
- [ ] Check for real names, accounts, notifications, clipped text and placeholder text.

Suggested order:

- [ ] A conversation in General with work underway
- [ ] A reply to one worker
- [ ] The channel list
- [ ] A channel brief with **Use in replies** choices
- [ ] **Needs you** with a decision and a follow-up
- [ ] Commits selected from a public repository
- [ ] One of these screens in dark mode

The listing text, keywords, URLs, age rating answers, privacy answers by recipient, TestFlight text and the shot list mapped to the UI test tour are in [App Store listing](app-store.md).

For the GitHub repository's social preview image (**Settings → General → Social preview**), upload `Design/social-preview.png` (1280×640, generated from `Design/Blot.svg`).
