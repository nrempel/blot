<p align="center">
  <img src="Design/Blot.svg" width="80" height="80" alt="">
</p>

<h1 align="center">Blot</h1>

<p align="center">
  <strong>A personal AI assistant for iPhone, organized by channel.</strong><br>
  Give each channel a role. Delegate a task. Keep talking.
</p>

<p align="center">
  <a href="https://github.com/nrempel/blot/tree/blot-conversation">Development build</a> ·
  <a href="#try-it-in-xcode">Try the demo</a> ·
  <a href="https://github.com/nrempel/blot/blob/blot-conversation/docs/guide.md">User guide</a> ·
  <a href="LICENSE">MIT License</a>
</p>

![Blot on iPhone. Start a conversation, narrow an investigation to iOS, and find a blocked task and an upcoming decision in Needs you.](docs/screenshots/ink.jpg)

<p align="center">
  <em>Fictional iPhone simulator screens from the <a href="https://github.com/nrempel/blot/tree/acac4548eb8aae9dbf2a8cd3a34d71b9a58d9411">SwiftUI development build</a>.</em>
</p>

## Give a channel a job in your own words

> Keep me ahead of renewals and flag avoidable costs. We need three months of expenses in reserve.

Put the responsibility and the decision in the channel brief. Choose which entries Blot should use in replies. When the lease renewal comes up, tap **Prepare** to start a draft, or **Plan together** to weigh it against other commitments.

<p align="center">
  <a href="docs/screenshots/brief.jpg"><img src="docs/screenshots/brief.jpg" width="520" alt="A channel brief with a lease decision, a private note and a reserve rule. Another channel opens on a review due in one hour."></a>
</p>

## Keep talking while work is underway

- **Get a second opinion.** Add an independent review to run two requests side by side. Reply to one worker without losing your draft for the channel.
- **Bring the evidence.** Preview public GitHub changes, attach a text file, or compare selected excerpts from earlier answers. You choose what goes into your next message.
- **Pick up loose ends.** Open **Needs you** for decisions and upcoming follow-ups. Turn a passage from an answer into a private follow-up, or set a reminder to revisit a request.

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

## Try it in Xcode

**Blot is in early development.** The default branch contains the original interface prototype. The screenshots and features above come from [blot-conversation](https://github.com/nrempel/blot/tree/blot-conversation). To explore that build, use Xcode 26 or newer and an iOS 26+ simulator.

```sh
git clone --branch blot-conversation https://github.com/nrempel/blot.git
cd blot
open Blot.xcodeproj
```

1. Select the **Blot** scheme and an iPhone simulator.
2. Open **Product → Scheme → Edit Scheme → Run → Arguments**. Add `--tour` under **Arguments Passed On Launch**.
3. Press **⌘R**. The fictional demo runs in memory without a sign-in or live provider calls. Disable `--tour` to return to your own workspace.

## Development status

The development build stores history locally and credentials in Keychain. Sending requires explicit permission to use your eligible ChatGPT plan. Device sign-in and live inference still need end-to-end verification. Local work pauses in the background. Scheduled reminders never start a worker automatically.

[Privacy and recovery](https://github.com/nrempel/blot/blob/blot-conversation/docs/privacy.md) · [Provider support](https://github.com/nrempel/blot/blob/blot-conversation/docs/providers.md) · [Verification log](https://github.com/nrempel/blot/blob/blot-conversation/docs/progress.md)

## Contribute

Read the [product walkthrough](PRODUCT.md), [architecture notes](ARCHITECTURE.md) and [contributor instructions](AGENTS.md). Include reproduction steps and checks with proposed changes. Report security issues privately through GitHub when available. Keep credentials and real conversations out of issues, screenshots and logs.
