# Blot development log

## What works end to end?

Use the [product milestones](../PRODUCT.md#milestones-and-evidence) as the release criteria. A simulator build proves compilation. A controlled response stream exercises the client. Neither establishes live plan access.

| User goal | Evidence so far | Still to prove |
| --- | --- | --- |
| Give Blot a job from my phone | Local drafts survive relaunch. The [live Simulator baseline](#live-chatgpt-sign-in-and-agent-loop-on-simulator) verified the browser callback and plan consent. The follow-up bench run (`b5cb221`, iOS 27.0, Xcode 26.6) verified sign-in survival across rebuild/reinstall, session renewal, model discovery, a streamed answer and a local clock tool round trip (within 2s of `date -u`). | [Signed iPhone verification](verify-sign-in.md#part-b-physical-iphone) of the Safari IPv4 loopback callback, plan consent, model discovery, streaming, a tool result, Keychain persistence across force-quit/reboot and revocation. |
| Change direction without losing other work | [Two controlled streams](#preserve-model-and-delivery-history-when-steering) exercised a correction, sibling completion and interruption recovery. The live Simulator bench (`b5cb221`) verified mid-answer Stop via the pinned composer button (`Stopped locally`) and targeted **Reply** steering across two workers (`revision-restored`). | Review retry on a live plan, auto-resume after a mid-stream network drop (skipped on the remote Mac) and usage-limit recovery. |
| Get an answer I can check | [Anonymous GitHub reads](#keep-the-question-with-a-public-investigation) returned real commits and pull request associations. [The offline public investigation](#delegate-a-public-github-investigation) exercised the ChatGPT response stream, steering, citations and targeted recovery. A [signed-out review](#start-return-checks-without-a-model-response) saved real commits, preserved a draft and found later changes. The live Simulator bench (`b5cb221`) saw `GitHub allows more checks at 2:58 PM.` and `Use pasted changes instead` on the rate-limited shared IP. | Verify a live cited answer with working commit/PR links, no invented items and honest partial-vs-empty labeling. Private account connections remain separate. |
| Leave a responsibility with Blot | Channel briefs, local follow-ups and [public checks on return](#opt-in-return-checks) are implemented. A [private browser experiment](#recover-two-isolated-browsers-after-the-listener-process-exits) recovers isolated snapshots and supports [manual scrolling](#choose-a-screen-in-a-paused-browser). A [background refresh handler](#ask-ios-for-a-public-history-refresh) fetched real public commits on Linux. Two [independent public reads](#recover-two-results-without-the-original-containers) saved evidence after the Swift clients and host listener exited. | Verify on a real private network and iPhone. Interactive computers, signed-in browser handoff, unattended AI work, approved remote writes and private sync remain open. |
| Rely on the interface every day | [Reviewed captures](../README.md) and local state tests cover selected flows. | [Accessibility and continuity](device-checks.md#local-behavior) on device, plus one batched review of outstanding visual changes. |

The chronological engineering log follows. Use [device checks](device-checks.md) for the release walkthrough. Keep all account data and callback URLs out of reports.

## 2027-01-02 · Integrated Simulator pass after PR #159

**Not a clean pass.** Tested `63f268ddacc128a004cf99822871b412d89b30e5` on iPhone SE (3rd generation) and iPhone 17 Simulators, both iOS 26.5 (23F73). The selected UI tests used fictional tours and loopback provider fixtures. Both devices exercised default and AX5 text, light and dark appearances, and Increase Contrast and Reduce Motion in the Ink gallery. The Simulator build, portable suite and strict Swift formatting check passed.

| Simulator | UI results |
| --- | --- |
| iPhone SE (3rd generation) | 38 passed, 9 failed, 0 skipped |
| iPhone 17 | 45 passed, 2 failed, 0 skipped |

Both passed the signed-out consent and cancellation, second message while replying, Calendar and Reminders consent/retry, standard and AX5 write review, uncertain write recovery, saved requests, API-key setup/removal, hosted computer fixture, Connections directory and accessibility audit tests. The ordinary answer menu had five commands plus More with five commands on iPhone 17. Accessibility Inspector verified the SE assignment label's subject, state and action order; this was not an app-wide traversal audit.

- **SE AX5, Check access:** Cancel is below the native alert's initial viewport and appears after one swipe. The test passed with that swipe. Keep Cancel visible without scrolling, for example in a compact sheet with pinned dismissal.
- **SE AX5, Needs you:** `testReturnReviewAtLargestTextSize` failed at `AttentionTests.swift:138` in the integrated pass and an isolated rerun. The search keyboard covers the matching row; submitting search dismisses it and exposes the row. Test that path and improve result reachability with the keyboard open.
- **Stop:** A fixture stopped before the first answer text showed only “Stopped · just now.” The summary suppresses the stored reason for user-requested stops. Surface the reason and make reviewed retry easy to find when available. Separately, three SE Stop tests found the action unhittable after drafting a follow-up; the AX5 failure snapshot put the control well above the viewport.
- **Other test failures:** Both devices timed out waiting for the Design row before scrolling in `testDomainBrief`. The SE also failed two personal tours on channel-row existence, the proactive settings check on the Connections row, and the dark write review on an XCTest snapshot timeout. The iPhone 17 draft test saw truncated input before switching channels or relaunching; the SE test passed. These failures do not establish missing channels, a lost saved draft, or a write failure.

No physical-device behavior, live sign-in, billing, or background delivery was established. The moved Add menu, dictation and starter work was not changed. Full traversal order, menu budgets in other states, and all sheet-dismissal paths remain unverified.

### Focused follow-up

Tested changes based on `a2b4f704c1c2cb1ffee04faadb0e9202431ecda6` on both iOS 26.5 (23F73) Simulators using fictional tours and a loopback Responses server. At default and AX5 text and in dark mode, the active answer's Stop action stayed next to Send above the keyboard, stopped the intended answer and preserved the unsent draft. At AX5, **Check access?** showed **Cancel**, **Choose account** and **Check** without scrolling, and submitting the **Needs you** search dismissed the keyboard without clearing the results. Stopping before the first answer showed **Stopped · By you** and offered **Review retry** without resending.

| Simulator | Five requested UI tests | Stopped-turn and second-message fixtures |
| --- | --- | --- |
| iPhone SE (3rd generation) | 4 passed; the default composer test passed the Stop and draft checks but failed its subsequent assertion that the new assignment was immediately hittable after Send | Passed |
| iPhone 17 | All 5 passed | Passed |

The additional no-active-task Stop test expected stale alert copy and failed on the unchanged integrated-pass build as well. The focused verification does not establish a clean full product pass or verify live accounts or physical-device behavior.

## 2027-01-02 · Shell and Settings parity

**Simulator only.** Reviewed the channel header, usage-limit card, sidebar, Settings and avatar picker on iPhone SE (3rd generation) and iPhone 17 in light and dark mode, including maximum Dynamic Type. The shell tests checked pinned order, Connections navigation, and avatar selection and reset. A fictional limit without a reset showed no reset time; the provider-reset fixture showed the supplied time and kept Resume disabled.

The before/after captures are the `Before-*` and `Parity-*` XCTest attachments. The attachment named `Usage limit — provider reset` shows the timed wait. No provider account or physical device was used for these checks.

## 2027-01-02 · Sign-in at maximum text size

**Simulator only.** On an iPhone SE (3rd generation), iOS 26.5, the new signed-out test reproduced the clipped label on `78c145d` in light and dark mode. At maximum Dynamic Type the button grew from 239.5 to 327 pt wide, and all three lines cleared the rounded corners. The standard-size capsule measured 196.5 × 44 pt.

In each appearance, repeated short scrolls reached the recipient, plan terms and final line about separate browser billing. Both consent actions remained reachable. **Not now** returned to the gate and cancellation survived relaunch. The fixture stopped before browser sign-in. Physical iPhone behavior remains unverified.

## Personal gallery refresh on 9916d9b

Simulator only. Ran the light and dark personal tours and calendar approval tests on iPhone 17 with fictional data. Checked the conversation controls, sources, Needs you, Home’s Saved requests and the demo receipt at default text size. Physical iPhone and accessibility sizes remain unverified for this refresh.

## Delegate a public GitHub investigation

An authorized ChatGPT plan enables **Investigate and answer** for a dated question in a channel with a saved public repository. The bounded, foreground-only worker sends commit and linked pull request evidence through the existing ChatGPT response stream. The answer records the reviewed dates, public scope and coverage gaps, and links only to reviewed identifiers. The local evidence-only option still works without ChatGPT.

The portable suite exercises this flow with stubbed GitHub HTTP and a stubbed model stream. It covers a correction during the read, **Since you left**, an isolated Travel draft, citation matching, empty results and retries for the second commit page, missing pull request associations and model synthesis. A simulated connected adapter verifies that the public adapter cannot replace another scope on retry. The unsigned iPhone Simulator build and fictional `--tour --investigation-tour` check cover the return summary, cited partial answer and expanded evidence. Live ChatGPT inference, real private GitHub access and physical iPhone behavior remain unverified.

## Baseline c4f9f0a

Read AGENTS, README, PRODUCT, ARCHITECTURE, experience review and tours. Inspected all four [baseline captures](https://github.com/nrempel/blot/actions/runs/52924021517). Keep full-width native conversation. Replace the disabled composer, inert destinations and unrequested publication with concurrent work, explicit routing and evidence.

## Verification gates

- Checked the official [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), [inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and [preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) contracts. Physical iPhone, eligible account and real consent unavailable here. Test callback, denied scope, rotation, revocation, stream, tool and allowance on device before release.
- Verified [anonymous GitHub commits](https://docs.github.com/en/rest/commits/commits#list-commits) on the public project. Use a narrow direct public read, avoiding an OAuth registration or broader account permissions. Private accounts and MCP remain separate work.
- Linux workspace. Use Swift for portable tests and the existing GitHub simulator workflow for a batched visual review. Leave distribution and Xcode Cloud disabled.

## Continue a ChatGPT task after leaving Blot

On an iPhone running iOS 26, Send requests immediate continued processing for the same ChatGPT plan. There is no separate setting or finishing consent. iOS can refuse or stop the work; Blot preserves the existing local pause and recovery path.

Simulator only: `testSyntheticContinuedProcessing` sent “Reply with one word” to a fixture, pressed Home and showed the finished answer after returning. The fixture grants continuation in the app without using the OS scheduler or signing in. This does not verify task registration, system progress, expiration, or notification delivery on a physical iPhone; see [device checks](device-checks.md).

## Implementation through 34f0ef1

- Added local protected archive, channel switching, launch recovery, source evidence and cancellable foreground streams. One actor owns the ChatGPT registration. One reply generation owns each worker. Targeted revisions replace only that generation. Backgrounding cancels local work.
- Swift 6.1.2 on Linux passed scripts/test.sh. Compiled and invoked PublicHistory.fetch against nrempel/blot on 2026-12-31. Twelve commits returned for the preceding seven days, with the first link matching c4f9f0a. No model or user credentials used. No private GitHub or analytics connection.
- [First simulator batch](https://github.com/nrempel/blot/actions/runs/52934811897). Review the keyboard, routing, switcher and partial result. Follow-up changes handle revoked refresh grants, disabled plan access and limits.

## First visual review

34f0ef1 passed the iPhone tour. Inspected all four exports. First image showed a usable keyboard and unnecessarily dim send control. In the second the keyboard clipped the other worker. Channel state was distinguishable in the third. Fourth repeated the expired grant and crowded the bottom edge. Next batch includes targeted scrolling, clearer send contrast, compact result controls, a work index, attachment preview, independent parallel review and an isolated consent-cancellation/relaunch test.

## Second visual review

[dd4bdd7 simulator run](https://github.com/nrempel/blot/actions/runs/52935641982) passed the isolated draft/consent test and the tour. Inspected all four exports. Send contrast and routing visibility improved. Both workers fit above the keyboard. The blocked state appears once and the recovery action clears the composer. The restored result was too close to the leading edge. Move padding inside each scroll target in the next batch.

## Recovery and channel management

Added the work index, optional second review, protected text attachment preview, editable copies, channel archive and deletion, a native app icon and a [one-time local reminder](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app). The next simulator review uses dark appearance and walks through the reminder preview without permission or scheduling. See [device checks](device-checks.md) for the release protocol.

## Dark appearance and release status

[65b0766 simulator run](https://github.com/nrempel/blot/actions/runs/52936770839) passed both UI tests with zero failures on iPhone 17 Pro, iOS 26.4.1, Xcode 26.6. Reviewed every [dark capture](screenshots/dark.jpg) against the [light tour](screenshots/light.jpg). The result now has the expected leading margin. The send state, reply destination and both worker controls are visible above the keyboard. Secondary text and the top edge of the scrolled prompt deserve another check with increased contrast and larger text on a small device. Reminder preview and channel isolation passed after the final screenshot. These are fictional fixtures.

Portable checks passed with Swift 6.1.2 on Linux, including callback and stream error parsing, late-event rejection, archive integrity, permission denial, two-worker corrections, attachment isolation, partial GitHub pages and cancellation. The public Swift GitHub fetch returned 12 commits on the live seven-day check. OpenAI's public discovery metadata matched the configured issuer, authorization and token endpoints, signing keys and algorithm. No signed-in requests were made. No distribution or Xcode Cloud jobs ran.

### Resume here

1. Run the [device protocol](device-checks.md). First prove the foreground loopback return, refresh, live stream and UTC tool with explicit consent. Verify interruption, sign-out and upstream revocation. The simulator test cancels the local consent prompt before the real browser opens.
2. Test a public GitHub investigation end to end with a model. Register the [private GitHub App](providers.md#private-github-groundwork), then test device approval, denial, two accounts, refresh, revocation and organization policies with real accounts. The implementation supports a single ChatGPT registration, anonymous public commit titles and local files.
3. Check VoiceOver, accessibility sizes, Reduce Motion, lock and reminder delivery on hardware. Profile the whole-workspace JSON checkpoint approach with long transcripts before scaling history.
4. Remaining product work includes automatic source suggestions, authenticated connectors and account switching, cross-channel scope controls, durable specialist memory, a share extension, optional sync, voice and separately authorized remote execution. No writes, scheduled inference, browser control or background workers are enabled. The app is a development build.

## Long history checkpoints

Swift 6.1.2, optimized Linux build, 12 channels of 250 turns with 2 KB answers. Five whole-workspace checkpoints of a 7.1 MB history took 69–131 ms each. The new immutable 32-turn pages took 264 ms to publish initially, followed by 1.5–4.1 ms per draft checkpoint over four samples. These are local development measurements, not iPhone performance claims.

A serial writer now coalesces autosaves off the main thread. Explicit checkpoints wait for earlier writes before replacing the index. Migration reads the original single-file archive and replaces it only after staging all pages. Portable tests cover migration, corruption, orphan cleanup, a failed commit, stale writes and deletion. Long histories still load into memory on startup. Measure cold launch and memory on hardware.

## Public review before sign-in

Source suggestions come from explicit GitHub links and channel-bound repositories. Verify the proposed local day, then inspect the exact UTC window and individual commit titles. Only selected evidence is attached. Preview and exclusion work before sign-in. Updated Swift live check returned 12 commits without truncation for Dec 24–31 UTC, 2026. Private repository access and model synthesis remain unverified.

The offline inference suite now exercises the same request builder and stream loop used on iPhone, including model filtering, an empty-argument clock call, a second authenticated request with the matching output, terminal events and pre-stream failures. These tests use local fixtures. They do not prove login or provider acceptance.

## Explicit earlier answers

3db89c1 adds local search, one-time answer excerpts and links back to a specific revision. Result sharing starts disabled. Selection does not carry source instructions or credentials. Permission withdrawal, a revised answer or a stale reference prevent sending. Portable isolation and revocation tests passed. This UI landed after the public source tour was dispatched and needs native review at a later major milestone.

Hosted macOS runs should remain exceptional. Prefer scripts/test.sh (one debug compile, about 7 seconds on this Linux guest) and manual local Xcode checks when available. Run hosted screenshots only when necessary. Do not spend a run on individual styling changes.

## Source review simulator evidence

[14bb1bb](https://github.com/nrempel/blot/actions/runs/52939436659) ran on Xcode 26.6, iOS 26.4.1, iPhone 17 Pro. Three tests passed with no failures in 227 seconds of test time. The whole run took about ten minutes. All four [fictional captures](screenshots/sources.jpg) were inspected. The first-launch ink mark and suggested source work above the keyboard. The permission screen clearly separates preview from sending. The raw timestamps and bottom panel crowded the third commit. Local follow-up uses a date interval, groups the time and repository together, and moves disclosure into the scrolling list.

Since the hosted build, local checks cover the request loop, opt-in cross-channel selection, source-linked preferences, concurrent store cancellation, and stale Stop commands. Preference text is sent as user context. A stale Stop no longer cancels the replacement task. No further runner was dispatched for these changes. Recheck them on the next substantial native milestone. First unresolved release gate remains the real-device test in [device checks](device-checks.md).

## D2 ink gallery

The Debug-only gallery samples the additive ink kit without changing existing screens; its data is fictional. See [D2](design.md#d2-ink-and-glass-the-visual-system).

## First-run research

Documentation only. [The first-run proposal](research/first-run.md) compares how nine apps open, sign in, ask for permissions and reach a first task, then maps a flow to D3, D6 and D8. The four approved changes are in [the design plan](design.md#first-launch); none is built. Sources were read on 2027-01-01; no competing app was installed. Sign-in time and Safari session reuse on a real iPhone, and cited web search outside the private Simulator check, remain unverified.

## Account workspace separation

The account picker uses a distinct Keychain item and local archive per registration. New registrations reuse the installation host. Returning authorization validates the issuer, client and subject. A local random marker binds the registration to its history, so missing or mismatched credentials cannot silently unlock inference with a different identity. The original archive and primary Keychain key stay in place. A switch interrupts work only after the new account has been validated.

Local tests exercised the real store with two temporary archive roots and test account objects. They verified denied switching, a mismatched owner, draft restoration and late output after switching. The native account picker, actual Safari callbacks, Keychain enumeration, refresh and live plan access have not been exercised on a device. No additional Mac run for this change.

## Session reliability

A shared coordinator serializes renewal across account handles. A sign-out during rotation prevents callers from using the replacement and revokes it with bounded backoff. Browser callbacks check the current sign-in attempt again after suspension. Local tests exercised twenty concurrent callers, cancellation, expired grants, loss of plan scope, temporary failures, sign-out during rotation and unsuccessful revocation. These use isolated storage and transport closures. Apple Keychain and real issuer behavior still require [device checks](device-checks.md).

## Local stop commands

Standalone requests such as “stop that” are handled on the phone. A direct reply addresses one worker. Ambiguous requests offer a choice with assignment numbers, roles and prompt excerpts. Selection checks the current channel, task and generation before cancellation. The local store tests passed for ambiguous commands, old choices, scoped cancellation during suspension and ordinary sentences beginning with “stop”. Native dialog presentation awaits the next batched review.

## Draft destinations and correction order

Switching reply targets now parks each unsent message locally. Sending, stopping or clearing a worker reply returns to the channel draft. The most recent available prior answer stays beside its original instruction even if revisions were cancelled before any text arrived. Unknown positions in legacy archives are left unassigned. The local tests switched between two workers, serialized and restored their drafts, and verified request order after three corrections. The existing UI test now checks draft restoration on send. No hosted run requested.

## Direct worker threads

Tap a worker title in the expanded card to inspect the original request, attachments, evidence, prior revisions and latest result. The native thread composer uses the same stored reply as the channel. It can dispatch without borrowing another draft or file. Returning to the channel keeps the original card in place. The local tests cover independent task progress, stale selections, cancellation, interrupted earlier answers and a second draft with an attachment. Tests also caught and corrected a fixture assumption that the worker role was always first in the request.

The batched simulator tour now covers the thread before and after typing, returning to a different channel draft, and the four source screens. Physical-device plan consent and live tool verification remain open.

## Returning to a channel

Local checks cover persisted references to results completed in another channel, interruptions on relaunch, and priority for unresolved requests. The summary resolves live task IDs, so edits discard outdated entries and dismissal leaves the actual decision alone. This UI follows the worker thread batch and is pending a future native review.

## Plan usage recovery

Plan limits and temporary availability failures persist with the affected account. Model catalog loading cannot lift a pause. Only an explicit resume permits future sends. Blot never infers a reset time. Local tests forced a limit during a worker request, reopened the same workspace, verified draft retention and resumed without resending. A separate stream test paused between the clock request and result and confirmed no second model request. The [official recovery guide](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) links to [ChatGPT usage](https://chatgpt.com/settings/usage). Native presentation and a real account limit remain unverified.

## Weekly reminders

The [Apple calendar trigger](https://developer.apple.com/documentation/usernotifications/uncalendarnotificationtrigger) supports scheduled local alerts. Weekly reminders retain the chosen time zone and use a weekday and wall time. They have no authority to start model requests or read a service. Local calendar tests passed for one-time delivery components and a Friday morning across the Pacific daylight saving boundary. iOS delivery, editing and removal still require [device checks](device-checks.md).

## Inline public evidence

The live anonymous GitHub check returned 12 commits from the nrempel/blot default branch over the seven-day window ending 31 December 2026, with complete pagination. The test used no ChatGPT credentials. For finished text, Blot links a matching short or full commit ID only if exactly one selected commit matches and its destination agrees with the reviewed repository and full ID. Offline tests covered collisions, changed destinations, Unicode text and model-supplied Markdown. Live synthesis and native presentation are still pending.

## Worker thread simulator evidence

[9c9847d](https://github.com/nrempel/blot/actions/runs/52943071985) passed all three UI tests on Xcode 26.6, iPhone 17 Pro, iOS 26.4.1. The job took 10 minutes 15 seconds. Tests ran for 204 seconds. The first suite started over six minutes after the job began. The runner reported capacity constraints.

All six fictional images were inspected at phone size. The [worker thread](screenshots/thread.jpg) retains the request, scoped correction and answer above the open keyboard. Back restored the independent channel draft. The status “Finished 7 sec” was ambiguous. A local follow-up replaces elapsed time with a timestamp. The [source review](screenshots/review.jpg) shows all three titles above the attachment action after the earlier date and disclosure changes. General and the inline suggestion fit without clipping.

The return summary, persistent plan pauses, weekly reminder options, citation links, explicit coding keys and timestamp change came after this build. The local suite and strict Swift formatting checks cover the branch. Native review of those additions is deferred to a future substantial batch. A fictional tour cannot establish device authentication, notification delivery or entitlement to live inference.

## Selective local deletion

Deletion now saves a single replacement snapshot before cancelling affected work or clearing reminders. Tests covered failure during the save, deletion with a targeted reply active, parked drafts, linked work in another channel, late output and preservation of unrelated work across restart. A stale quote stays visibly unavailable until the user replaces or removes it. Clear and delete use the same path. Local tests passed. Native confirmation and reminder removal are pending device review.

## Associated pull requests

The public GitHub adapter now supports an optional association lookup for an explicitly selected commit. Each result can be removed before sending. Unknown IDs receive no inline link. Failure and pagination are distinct from a successful empty result. Anonymous live reads returned twelve Blot commits and no associated pull request for the newest, then verified that [swiftlang/swift commit 6228f66](https://github.com/swiftlang/swift/commit/6228f6664b2322eb531f7f50b416650618600585) is associated with merged PR 95757. Offline tests cover body and URL exclusion, redaction, removal, HTTP errors, persistence and partial coverage. This UI needs native review with the next substantial batch.

## Reusing a saved source

Targeted replies that would resend an attached file or GitHub evidence now show the saved material and destination before dispatch, including from the dedicated thread. One-time confirmation checks the registration, selected model, assignment generation, evidence and draft. Dismissal or backgrounding discards consent and leaves the draft. Local checks covered a changed message, account mismatch, interrupted review, duplicate confirmation and independent parent draft preservation. Device presentation remains unverified.

## File picker continuity

Each file selection is bound to a single operation. Navigation, retirement, deletion, dispatch and cancellation invalidate an unfinished import. File reads are bounded and check for an extra byte so an oversized file is rejected rather than silently shortened. A second import cannot replace an existing attachment. Temporary-file tests covered both sides of the 32 KB limit and a switch during a read. Security-scoped document provider access still needs an iPhone.

## Recent conversation context

Channels can omit prior exchanges or disable automatic history entirely. The local preview and the request builder use the same six-turn window. An exclusion never reaches further back to replace omitted content. Explicit replies keep their own instructions and prior answer. Authorization is checked again after token renewal and before tool follow-up. Local tests include old archive defaults, persistence, exclusion, revalidation and direct replies. Native visual verification is deferred to the next batch.

## Verifiable clock action

A validated local clock request now records the UTC reading against its original instruction before a second inference request. The expanded task and thread distinguish the local read from completion of the follow-up. A failed local save prevents the next request. The portable stream test compares the recorded instant with the exact submitted tool output. Store tests cover completed and interrupted receipts on relaunch. These tests use isolated responses. They do not prove model tool support on the user’s plan.

## Conversation hierarchy

Ordinary completed answers use a direct reply and copy row, with additional controls behind the ellipsis. Copy is explicit and local to this iPhone. Multi-worker results lead with the main answer, then preview the secondary finding with a link to its thread. Worker counts reflect actual local phases. Closing an empty request now records Closed, while keeping an interrupted answer records Partial result. The resolution checks the generation and saves before publishing. Local state tests passed. A future native batch should inspect the two presentation paths and larger text.

## Scoped retry

Interrupted local attempts can be reviewed and retried as a new request for one worker. The retry sheet explains uncertain prior delivery and plan usage. There is no automatic retry. An explicitly selected earlier answer must be selected anew. Tests covered cancellation, duplicate confirmation, partial output, clock receipt, worker identity, independent sibling completion, draft preservation and relaunch. Native presentation is pending the next batched review.

## Channel responsibilities and follow-ups

Added a per-account, per-channel brief for responsibilities, decisions, notes, procedures and dated commitments. A draft starting with “Remember”, “We decided”, “Look after”, “Remind me to” or “Keep track of” offers local capture before sending. Review detected dates. Saved requests link to their original. The earliest open item within 24 hours surfaces in conversation and Needs you. Prepare creates an editable draft and protects existing work. Optional iOS alerts open the owning channel brief. No provider monitoring, automatic inference or account access.

Local Swift tests cover draft preservation, timing, opt-in scope, context withdrawal during work, stale edits, completion, restart, reopening and erasure. The extended simulator tour exercises fictional Finance and Design channels. Native results pending.

## Local suggestions from conversation

After an ordinary request, Blot can suggest a follow-up for a single future date alongside an English commitment cue. Recognition uses the original prompt at submission time. Excluded inputs include attachments, selected answers and repository reviews. No alert, saved entry or new request follows without a user action. Portable tests inject dates to check ambiguity, past dates, negative cues, source deletion and adoption. Apple date detection and layout of the suggestion await native verification. Shared dates now use UTC without broadcasting the device time zone in unrelated requests.

## Calendar into a channel

Implemented a one-time EventKit import for an upcoming timed event. Choose a calendar and confirm one title and time before copying. Calendar access is separate from plan authorization. The copy is local by default, labeled and treated as untrusted if shared. Portable tests pass for time bounds, canceled and all-day exclusions, title handling and default privacy. EventKit permission and live reads remain unverified. The earlier simulator batch predates this change.

## A role in the user’s own words

The user clarified that domain names belong in examples and tests only. A free-form draft in any language can become a channel responsibility using the composer menu. Use in replies remains explicit. There is no role directory or name-based routing. Removed the English topic gate on possible dates. This supersedes the earlier cue requirement. Added a portable test with a French role unrelated to the channel name and a dated request with no English trigger words. The test verifies assembled input, not model behavior or Apple date recognition.

## Safer handoff into the brief

A new channel opens a free-form role editor directly. Draft capture keeps its original channel and text through the review. A notification points to the specific follow-up within a long brief. Restore rejects malformed entries, dangling links and ambiguous notification destinations. Added a duplicate-ID restore check. Portable suite and lint pass.

## Channel brief simulator review

[Batch 52947860769](https://github.com/nrempel/blot/actions/runs/52947860769) tested d660d59 on an iPhone 17 Pro simulator running iOS 26.4.1, Xcode 26.6. All four tests passed in 248 seconds. Total job time was 9 minutes 36 seconds. Inspected all eight images at phone width.

- The worker thread keeps the answer and recipient visible above the open keyboard. The signed-out composer, repository suggestion and source selection fit. The selection count matches the two checked rows.
- The [fictional brief and follow-up](screenshots/brief.jpg) show the saved decision, local note and due time with room to spare. The speech bubble alone did not clearly indicate sharing. A generic greeting competed with the upcoming commitment on an empty channel.
- Following review, label shared entries and lead an empty conversation with its urgent follow-up and a Prepare action. Portable checks cover no-send preparation, existing drafts, stale items and completion. Defer further screenshots to a substantial milestone.

Later commits including free-form draft roles, date suggestions, EventKit import and the visual adjustments have local checks only. The simulator used no real accounts. Physical-device authorization, streaming, notifications and real Calendar access are unverified.

## Finding the next decision

Needs you now lists each blocked or interrupted worker and every open follow-up through the next 24 hours. Includes archived channels and resolves IDs against the current workspace before navigation. The thread can close an empty request or keep partial work. Mute result updates suppresses future routine badges and summaries while preserving work, pending decisions and explicit reminders. Portable tests cover priority, archived work, multiple items, restoration, muting and changes between selection and opening. No new hosted tour for this change.

## Work and results

Search the current channel by request, follow-up or answer, including retained revisions and interrupted attempts. The review screen previews one plain-text version and optional citations before Files or sharing. Older archives keep unknown status where metadata was missing. The separate answer picker still only offers current finished answers and now orders them by update time. Tests cover revision order, preserved dates, interrupted status, source selection, local-only versions and decoding older metadata. Native review and Files remain pending.

## Local Safari callback check

Added an isolated Debug UI check that opens SFSafariViewController, follows an HTTP redirect on the iPhone IPv4 loopback listener, and expects a refused grant with the draft intact. No ChatGPT connection, credentials, authorization code or token exchange. Completion now waits for Safari dismissal before presenting a result. A repeated ready signal cannot replace a pending attempt. Portable checks pass. The local transport check is separate from the required physical iPhone sign-in.

## Fast checks without a Mac

The portable suite now reads the OpenStep project via Foundation and resolves actual source and resource membership. Verified the app and UI test targets, privacy manifest, asset catalog and Calendar usage descriptions on Linux. Manual Debug type checking also passed for portable sources. The new Linux workflow uses the offline test path on pull requests and main without Apple signing, provider credentials or live calls. Workflow execution remains unverified until a matching event.

## Parser property and fuzz checks

Added `Tests/PropertyChecks.swift`, a deterministic seeded pure-Swift property suite covering untrusted input parsers: SSE and Responses stream decoding (`StreamEvent.Reader`, `StreamCompletion`, `WebAnswer`, `Inference`, `LocalBrowserGrant`, `DeviceCall`/`Calculation`), `Protocol.swift` helpers (`Untrusted.visible`/`line`/`publicHost`, `BrowserRequest`, `Callback`, `Retry-After`, discovery), GitHub commit and pull request decoding, portable document/PDF/photo/snapshot import helpers, MCP connector JSON-RPC/SSE decoding and evidence sanitization, and `Workspace`/`Archive` JSON decoding. Exercises arbitrary bytes, invalid UTF-8, truncated JSON, huge numbers, deep nesting, split multi-byte UTF-8 across chunk boundaries, round-trips and hidden-Unicode invariants while keeping runtime under a few seconds. Fixed three bugs found by the suite: `StreamCompletion` now verifies the `data:` prefix and `response.completed` event type, `Connector` evidence sanitization now strips hidden Unicode tag characters via `Untrusted.visible`, and untrusted JSON entry points now reject deeply nested payloads via `Untrusted.withinDepth` before recursive Foundation decoders can overflow the stack on Apple ARM64 cooperative threads.

## Simulator build recovery

[Run 52950459585](https://github.com/nrempel/blot/actions/runs/52950459585) stopped in compilation at the channel settings form on 6111237. No UI tests ran. Split the view builder by purpose and moved work history above context controls. Start simulator boot alongside compilation, preserve named captures on late failures and check both artifact filters for double-digit steps. No change to Xcode Cloud dispatch or distribution.

## Connection recovery

Checked the official [error contract](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery). Distinguish invalid user context, unsupported routes, unsupported options and grant restrictions. Retain filtered diagnostics only for the latest model failure in memory. Portable transport tests cover structured errors, admission detail, streaming errors, parameter allowlisting and request ID validation. Native disclosure presentation remains unverified.

## Match OpenAI’s 2027 error, refresh and disclosure rules

Reread OpenAI’s [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [errors and recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery), [token reference](https://developers.openai.com/siwc/token-sharing-open-source/token-reference), [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [UX guidelines](https://developers.openai.com/siwc/ui-ux-guidelines) and [native mobile](https://developers.openai.com/siwc/native-mobile) pages against the [platform research](research/platform-2027.md). Most listed gaps were already closed in code. Changed: store `earliest_refresh_at` and never refresh before it; keep the ID token hint when a terminal refresh code ends the session; treat an HTTP 429 without the documented code as throttling instead of a usage limit; title the pause **Usage limit reached** and say the limit may be the plan’s or Blot’s and that the Plus five-hour limit is shared. Open-source clients keep the loopback flow. The [contract table](providers.md#openai-error-and-refresh-contract) records each mapping.

Portable tests cover all nine Responses codes before and during a stream, admission `detail` bodies, the six terminal refresh codes, `invalid_client` and the refresh floor. Synthetic `--tour --plan-limit-tour` and `--tour --plan-welcome-tour` arguments show the banner and confirmation in a Debug Simulator. Visual check: banner and confirmation in the iPhone 17 Simulator at default size in light mode and at the largest accessibility size in dark mode. The banner detail stops growing at the first accessibility size so it cannot cover the conversation, and **Manage usage** is now legible in dark mode. Unverified: the real format of `earliest_refresh_at` and any of these responses from OpenAI with a real account.

## Retry an expired first authorization

The [sign-in guide](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) distinguishes an invalid code grant from a revoked refresh token. On a rejected first code, keep only the issued public client ID in memory for the next sign-in on that installation and registration. Generate a new state, nonce and verifier. Never install credentials or label an identity from an unverified callback. Existing registrations keep their verified identity checks. Portable tests verify one-use recovery, no credential writes, slot separation and sign-out invalidation. Real code rejection and identity checks require device testing.

## Channel transition recovery

[Run 52950872361](https://github.com/nrempel/blot/actions/runs/52950872361) on b26d641 compiled. Four of five UI tests passed, including the local Safari denial redirect and draft restoration. Inspected all seven exported images. The keyboard leaves the worker reply legible, GitHub review shows the chosen count and disclosure, and the channel brief separates reminders from shared context. The next role was unavailable to the test after switching away from a prepared draft. No image of that state was exported, so the precise cause remains uncertain. Render the opening independently of lazy message rows, key it by channel, scroll partially obscured test rows into view and verify the role label, destination and returning draft. Preserve the named test image before asserting its content. Portable suite and strict format checks passed.

## Steering privacy

A targeted correction or retry used to look back six requests from the original task even if those exchanges were too old for Review recent context. Intersect that window with the current preview at dispatch. Keep the task's own instructions and earlier answer separate. The portable suite covers older retries, steering mid-history, exclusions, and a second job advancing the preview without disturbing an active stream. Strict formatting passed.

## Unavailable local storage

Use a read error to distinguish an absent workspace from an inaccessible one. If pages survive without an index, preserve them and stop startup. Show a retry screen instead of accepting unsavable drafts. Retry reads only the existing account archive and starts no inference. Portable checks exercise a missing index with three pages, corrupted data, unchanged bytes after failed saves and reopening a restored draft. Physical device file protection and the recovery screen still require Apple checks.

## Verified channel round trip

[Simulator run 52952808211](https://github.com/nrempel/blot/actions/runs/52952808211) at 50ef86d passed all five tests on iPhone 17 Pro, iOS 26.4.1, Xcode 26.6. Total job time 16m15s, UI tests 344s. The local Safari denial redirect preserved the draft. No real plan grant, exchange, paid request or device access was involved.

Inspected all ten named captures at phone size. In 01–02 the dark thread kept the reply target and last answer visible with the keyboard up. In 03–06 the inline suggestion stayed above the draft, review distinguished the public read from sending to OpenAI and the count matched the selections. In [07–08](screenshots/brief.jpg) the role and upcoming item belonged to the new channel, and the previous draft returned only after switching back. In [09–10](screenshots/results.jpg) the filter put blocked work ahead of follow-ups, and version review kept the export separate from the prompt. The timestamp wrapped awkwardly. A subsequent change shows just the time for today and numeric dates on other days. The updated timestamp, steering preview limit and storage recovery postdate this simulator build. Batch their native checks with the next milestone. Verify VoiceOver and accessibility sizes on device.

## Start a channel from a thought

Move a plain draft into a new named channel or keep it there as a free-form role. Inclusion in model requests is a separate, default-off choice. The store checks the exact source, draft, destination name and absence of attachments or targeting immediately before committing both channels. A failed checkpoint leaves the draft in place. Existing work stays with its original channel. Verified stale moves, duplicate names, prior connection isolation, role limits, opt-in and relaunch in portable tests. Extended the cancellation walkthrough for the next native batch. No additional runner requested.

## Compare earlier answers across channels

A request can now include up to four individually reviewed excerpts. The cap bounds additional input and fits the selection in a compact list. Numbering reflects attachment order. Source names and links remain local, and both independent workers receive the same selected excerpts. Recheck every grant before dispatch and after waiting for a token. A changed selection blocks sending without consuming the draft. Revoking the third source stopped both active workers in the portable suite, including late callbacks. Also verified ordered excerpts, excluded metadata, truncation, duplicate rejection, individual removal and relaunch. The updated native picker and live model citations await verification.

## Channel reminders

Added a management list for pending one-time and weekly local alerts, scoped to the selected channel. Resolve prompts only on the device. Recheck the target before requesting notification permission and after the system prompt. Revisit the system schedule after edits, foregrounding and the next trigger. Portable tests passed for chronological order, expiry, unknown and out-of-scope IDs, changed or completed follow-ups and daylight saving transitions. Actual scheduling, delivery and the list UI remain device checks. This does not authorize automatic work.

## Verify streamed answers before completion

Checked OpenAI’s [streaming guide](https://developers.openai.com/api/docs/guides/streaming-responses), [event reference](https://developers.openai.com/api/reference/resources/responses/streaming-events) and plan preview restrictions. A finished text part alone never completes a request. Compare visible deltas with the completed assistant message or refusal, append only an exact missing suffix and reject inconsistent output before executing a function. Keep partial text on failure. Portable tests passed for a normal clock exchange, missing final deltas, joined emoji, refusals, missing fields, divergent text and incomplete output. Live plan responses still need device validation.

## Ink and deployment

Apple lists [iOS 27](https://support.apple.com/en-us/100100) as current. Set the floor to iOS 26 in both configurations for the requested one-version lookback. Xcode 26 is the minimum, and [Apple's support table](https://developer.apple.com/xcode/system-requirements/) lists Xcode 27 for the newer SDK. The [design notes](../Design/README.md) cover the responsive ink character, channel stamps, state transitions and accessible alternatives. The portable suite checks target membership and deployment. Apple compilation, motion, glass contrast and device feedback remain separate checks.

## Channel creation and comparison review

[Run 52956660926](https://github.com/nrempel/blot/actions/runs/52956660926) at `5fc5528` passed six tests in a 15m27s job on iPhone 17 Pro, iOS 26.4.1. Inspected all twelve fictional captures. Creation explains what moves and shows the role switch off. Removing a numbered answer preserved the remaining selection and draft. Reply keyboard clearance looked good. The comparison sheet still looked like standard text despite the launch argument. Apply a SwiftUI accessibility size floor in the Debug comparison tour and review again alongside the new ink work. Safari exercised denial only.

## Keep a role distinct from notes

Encode shared background as individual typed entries with only the kind, text and optional UTC date. An embedded line in a note cannot add another entry. Calendar titles carry an explicit untrusted source label, including when preparing an editable draft. These labels guide the model. Permission checks stay in Blot. The portable suite covers multiline text, quoted field names, copied Calendar events, completed items and a user-defined role in French. Live model behavior is pending.

## Combined visual checks to keep open

Reviewed twelve relevant Apple design topics and linked them in the [design guide](../Design/README.md). After the ink build started, changed the welcome actions to bordered controls, moved glass to Jump to Latest, increased hit regions for removing attachments and replies, and limited composer growth at accessibility sizes. Portable checks and formatting passed. At the next combined review check those changes on a compact phone, especially with the keyboard up. Check Reduce Motion, Increase Contrast, Reduce Transparency, haptics and VoiceOver on device. Keep hosted tours exceptional.

## Ink simulator review

[Run 52959252085](https://github.com/nrempel/blot/actions/runs/52959252085) at `acac454` built with Xcode 26.6 on iPhone 17 Pro, iOS 26.4.1. The job took 18m23s. Five of six tests passed, including the ink tap, answer selection, denial callback, domain brief and worker thread. All thirteen fictional images exported and were inspected at phone size. No device authorization or model call took place.

- [01–02](screenshots/thread.jpg) leave the last answer and named destination visible with the keyboard open. [03–06](screenshots/review.jpg) show the smaller ink character looking toward the draft and a readable selection count. Check the muted placeholder over busy content on device.
- [07–08](screenshots/brief.jpg) separate the role from the next decision. [09–10](screenshots/results.jpg) keep the channel names beside the stamps and the answer version above the reviewed text. Saving and sharing are disabled in the tour.
- [11–13](screenshots/channels.jpg) show an unfocused name field, comparison at apparently standard size and a truncated date in the switcher. The creation test lost keyboard focus before typing Launch. Added default focus and a keyboard wait, moved the debug size override onto the presented picker and put relative time first in switcher previews. The unfiltered list scrolls behind the search field. Check reachability on a compact device.

Portable tests, formatting, diff and link checks passed after the edits. The focus fix, larger sheet text and post-capture material and layout changes await native verification. Reuse these images until a combined review is needed. No automatic rerun.

## Recover an interrupted comparison

Retry a single original comparison only after the user reselects every numbered excerpt. Recheck the ordered content, grants, request, account and model before dispatch. Revalidate permissions after waiting for access. Never carry the approval to another attempt. A correction still uses its own context without reattaching the original excerpts. Portable checks passed for omitted and extra selections, changed content, replaced grants, duplicate confirmation, saved partial output, unrelated draft preservation and relaunch. Check the new switches, disclosure groups and send button with VoiceOver during the next combined review. No hosted run.

## Repeat an investigation

Checked the [GitHub commit parameters](https://docs.github.com/en/rest/commits/commits#list-commits). Retain the actual second-resolution query window with each review, separate from the localized display range. Offer a manual continuation for the bound project with one second of overlap. Skip incomplete coverage and legacy snapshots without bounds. GitHub commit times can precede the time a commit reaches the default branch. A time range cannot guarantee detection of late pushes or rewritten history. Choose an earlier date to widen the check.

Portable tests covered the exact follow-up query, relaunch, incomplete and empty results, disconnection, other projects and future dates. The anonymous adapter returned 12 commits from nrempel/blot and verified merged Swift PR 95757. The new native toggle and date disclosure await visual review. No hosted run.

## Reminder navigation and local verification

Only a default notification tap requests navigation. Wait for the conversation’s editors, file selection, authentication and review sheets to close. Resolve the opaque ID against the active account before changing the visible thread. A completed, converted, removed or unavailable follow-up leaves the current channel in place. The portable suite checked archived items, draft preservation, completion, conversion to a note, deletion and account isolation. The assignment editors now present from the conversation. Check actual notification delivery, timing with sheets and navigation on device.

Optional live checks now run after the Swift fixtures. Verified an offline exit with status 1 and a short diagnostic, then a successful live run with both public GitHub checks. No secrets or crash report needed.

## Reach active workers from Channels

When workers are running, expand **Working** to find their requests together, including in archived channels. Each row carries its task status and routes to one worker. The number and time distinguish requests with identical wording. Tapping during completion still opens the finished result. A replacement generation or removed channel invalidates the route. The list is local, does not send context, and stays separate from Needs you. The portable suite passed for grouping, independent completion, stale routes, archived work, mute and relaunch. Check disclosure expansion, VoiceOver labels and Back navigation during the next combined native review.

## Stop one assignment

Added a group action only when multiple workers are running under the same request. Show the request and task names before stopping local reception. A finished sibling keeps its result. A new active attempt invalidates the confirmation, and unrelated work continues. Commit stopped state together, preserve partial text and fence late callbacks. Portable tests exercised four concurrent streams, a replacement, both stop paths, unrelated drafts and relaunch. Verify the dialog and the distinction between stopping one task and stopping the group on iPhone.

## Plan several follow-ups together

The brief offers **Plan together** when at least two follow-ups are open. The person chooses the entries to copy into a dated, editable question about priorities, conflicts and next steps. No automatic dispatch or change to standing permission. The store resolves exact entries again before writing a single durable draft. Portable checks passed for time zones, chronological order, untrusted Calendar text, missing, edited and completed entries, existing drafts, attachments, channel isolation and relaunch. The new selection view, glass action and long draft need a compact-phone and VoiceOver check. No hosted tour.

## Review multiple Calendar events

Choose events from a single calendar, review the destination, account, titles and times, and save them locally in one transaction. Re-read the selected calendar and verify access and the reviewed fields before saving. Match only title and start time. No persistent event identifier, background updates or permission to write events. The portable suite passed for changed, missing, duplicate and already-started events, exclusion, wrong destination, persistence and onward planning. EventKit prompts, revocation, app backgrounding, list selection and VoiceOver require native checks. No hosted run.

## Identity and plan permission

Rechecked OpenAI’s [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery), [sessions](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), [token](https://developers.openai.com/siwc/token-sharing-open-source/token-reference), [inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and [preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) references. A verified identity without plan scope stays visible with plan usage off. Reauthorization requires a tap. Browser refusal before exchange leaves the prior session alone. Tests cover omitted and reduced scope, disabled discovery, no inference, draft preservation, later grant and sign-out. Real consent, Keychain persistence and two-account switching still require an eligible account on a physical iPhone.

## Revocation across interruption

Before waiting for renewal or revocation, persist a disabled record with the secret restricted to revocation. A concurrent rotation can only replace that secret. Clean up after the bounded revocation attempts and warn on unconfirmed remote sign-out. On reopening the account, finish pending revocation without obtaining access. Portable checks covered termination and restoration of the pending record, concurrent callers, replacement handoff, backoff and offline cleanup. Device verification still needs Keychain locking and process termination during a real sign-out. If the process dies after remote rotation and before delivery of the replacement, only the previous secret is available locally. Check connected apps in ChatGPT to confirm removal.

## Sign out without opening another workspace

The account list offers a separate sign-out action for inactive saved sessions. Confirm the account number and label, then check the local owner and registration state again. This also supports removing an identity-only session without granting plan access. Disable account selection while refreshing the list or switching workspaces. Portable tests passed for active-slot refusal, changed owner with matching label and number, repeated confirmation and retained registration. The two-account UI and actual revocation remain device checks.

## Browser and token requests

The portable checks now exercise the app’s authorization URL, token grants and revocation requests with local responses. They check initial and returning registration, prompt and hint selection, a fresh state, nonce and verifier, exact loopback URI reuse, callback binding, form escaping, expiry, grant errors and the destination of the revocation secret. The full portable suite and Swift formatting passed. CryptoKit challenge generation, signature verification, browser handoff, Keychain and live provider behavior still need the [device checks](device-checks.md). No hosted tour was started.

## Superseded sign-in

The conversation and account picker share a single pending browser attempt through Sessions. Only its intended account can claim it, once. Starting a new attempt or signing out during verification prevents an older result from installing credentials. Local tests paused verification and exercised competing attempts, duplicate delivery, wrong slot, a different verified subject with the same email, an existing registration, sign-out and successful return to the original history. The full portable suite and formatting passed. These tests use controlled identity results. Safari and Apple signature verification remain device checks.

## Account switch recovery

When an exchange succeeds but local history cannot open, refresh the picker and reserve a new slot for adding an account. If the list cannot reload, hide stale actions until it can be read. Check plan access again after opening history and before stopping current work. Tests passed for an unreadable destination archive and loss of access during the owner check. Both leave the current draft, running worker and workspace selection intact. Inspect the saved list after a failed switch on iPhone.

## Catch up on missed public reviews

Join complete windows in time order for the same channel and repository. Offer the earliest gap before continuing to now, with one second of overlap at reviewed boundaries. Partial reads can be narrowed to the earlier half with another explicit tap. The full portable suite and formatting passed, including gap repair after relaunch, incomplete coverage, out-of-order reviews and the minimum split interval. No background access was added. Check the new labels, selection and cancellation on iPhone using the review continuity walkthrough.

## Source coverage in work history

Work and results shows a searchable summary for attached public GitHub reads. Inspect the review period above the text to share. A complete empty read, partial coverage and unknown legacy coverage have separate labels, independent of the answer status. Cancelled or failed previews stay transient. The full local suite and formatting passed. Anonymous live checks returned 12 commits from nrempel/blot and verified the merged swiftlang/swift pull request #95757. No model request or hosted tour ran. Check wrapping for long repository names at accessibility sizes in the next combined review.

## Follow up on an answer

Expand a request and use Keep in brief, or open a completed version in Work and results. Select a passage, review the text and date, and save a local follow-up. Saving rechecks the channel, request, worker, version and text. The copy cannot become a standing role. It stays private by default and remains marked as quoted material after editing or deleting its original request. Local checks passed for incomplete and changed answers, long Unicode passages, draft preservation, opt-in context, source removal and relaunch. Include the passage picker and editor in the next combined Dynamic Type and VoiceOver review.

## README and user guide

Inspected the six existing simulator composites from acac454. The README opens with the ink character, targeted reply and Needs you, then illustrates the channel brief and links to an expandable gallery. Moved detailed controls and recovery steps to the [user guide](guide.md). Rendered both documents locally as GitHub-flavored Markdown and checked image paths, alt text and section anchors. The project checks now cover HTML image and link paths as well as Markdown. No new hosted run.

## Follow-up alert identity

An edited deadline or reopened follow-up gets a fresh alert target. Its original brief link stays stable. Existing alerts keep working until that change. Completion can still explain that a task is done. A delayed tap cannot open the replacement schedule, even after the original date is restored. Recheck after iOS accepts a notification so deletion during scheduling cannot leave a repeating alert. The portable suite and Swift formatting passed for revision changes, archive restoration, reminder lists, opaque ID isolation and stale taps. Actual system delivery and removal still need iPhone testing.

## Nested reminder navigation

Assignment confirmation dialogs, preference edits and saved-answer follow-up and export screens defer notification navigation. The latest explicit tap is consumed once, after every presentation releases its own token. Local tests exercised multiple taps, duplicate dismissal and out-of-order release. Swift formatting and the portable suite passed. Verify the actual sheet lifecycle by tapping a reminder during a worker thread’s Make a follow-up flow on iPhone.

## One result alert across channels

Expanded active assignments offer one opt-in local alert. Checked Apple’s [notification request initializer](https://developer.apple.com/documentation/usernotifications/unnotificationrequest/init%28identifier%3Acontent%3Atrigger%3A%29) for immediate delivery. Wait for the selected attempts to end and save, check the current channel and mute state, then hand iOS a generic notification with a separate identifier from any reminder. The choice lives only in memory. The portable suite and formatting passed for denial, stale permission, grouped completion, blocked results, muting, interruption and relaunch. Actual presentation and notification delivery remain [device checks](device-checks.md).

## Review the context that will be sent

Saved-material replies and retries now preview the actual thread messages, enabled brief entries and writing preference. The request uses the context from the moment the sheet opened. Late text still appears in local revision history. Recheck included text and permissions at confirmation and when accessing a grant for each model round. The portable suite and Swift formatting passed, including new tests for concurrent output, context withdrawal, unreviewed additions, same-generation edits and draft preservation. The expanded sheet and live review during streaming remain device checks.

## Review a draft before sending

The composer’s optional review shows the account, model, message, attachments and enabled channel context. Exclude recent messages, the writing preference or individual brief entries for this send. Both independent workers use the same choices. The portable suite and strict formatting passed for cancellation, stale attachment or model, changed context, two concurrent workers, duplicate confirmation and restoration of normal defaults on the next question. Check Dynamic Type, VoiceOver and the Cancel path on iPhone.

## Main integration

The README, gallery, app, tests and guides now live together on main. The clone command uses the default branch. The only integration conflict was the README, resolved with local guide links and the full screenshot gallery. The simulator tour is manual. A separate, manually requested iOS build compiles the app and UI tests without simulator startup or capture. No distribution actions are configured in either workflow.

## Reuse ChatGPT sign-in from Safari

ChatGPT sign-in now uses the iOS web authentication sheet so the browser can reuse an existing Safari login after you accept the system prompt. The documented HTTP loopback callback and plan-consent checks are unchanged. The Simulator check uses a local refused grant, without contacting OpenAI. Safari login reuse on a physical iPhone remains unverified.

## Native build on main

Continue work directly on main. GitHub [portable checks](https://github.com/nrempel/blot/actions/runs/52968935659) and the [compile-only iOS build](https://github.com/nrempel/blot/actions/runs/52968944710) passed at 8e4997c. Xcode 26.6 compiled Blot and its UI test target for the simulator in about 98 seconds without starting a simulator. Xcode logged warnings about stripping signed XCTest binaries and two exit-code-zero copy diagnostics for XCUnit and XCTestSupport. The build step returned success and there were no Swift source errors. This does not exercise UI behavior, device sign-in or live model access. The project checks now guard against automatic macOS dispatch.

## Run unsigned macOS build, portable tests and strict lint on pull requests

Extended `.github/workflows/native.yml` to run on `pull_request` when build-relevant paths change (`Blot/**`, `Share/**`, `BlotShare/**`, `BlotUITests/**`, `Blot.xcodeproj/**`, `Tests/**`, `scripts/test.sh`, `.swift-format`, `.github/workflows/native.yml`) so docs-only PRs skip it, in addition to manual `workflow_dispatch` (while pushes to `main` keep spending only Linux minutes). Added `concurrency` cancellation, a 10-minute timeout, strict parallel `xcrun swift-format lint --strict` against `.swift-format`, and an Xcode + iOS Simulator SDK version-keyed module cache for the unsigned `xcodebuild build-for-testing` (`CODE_SIGNING_ALLOWED=NO`) step, followed by `scripts/test.sh` on macOS. Kept credentials and secrets out of the workflow and kept Xcode Cloud (`tour.yml`), `simulator.yml` and `sign-in.yml` manual-only. Updated `Tests/Project.py`, `CONTRIBUTING.md` and `docs/tours.md`.

Verified locally on Linux with `scripts/test.sh`, `Tests/Project.py` and `swift format lint --strict`. Verified end-to-end on GitHub Actions `macos-latest` and `ubuntu-24.04` on the pull request; cache-hit timing will be observable on subsequent PR runs with the same Xcode and SDK image. No simulator UI tour, Xcode Cloud run or device check.

## Review interrupted work

Replies that reuse saved material and single-task retries now share the draft review’s one-send controls. The message preview uses the same filtered history as the request. The unfinished answer is available separately for local reading. Strict formatting and scripts/test.sh passed, including a transport check for preserved attachments, filtered background, unchanged sibling output and local-only partial text. Check the disclosure and switches at accessibility sizes on the next combined review.

## Recovery after restoring access

New tasks blocked by a login or plan consent failure retain eligibility for manual review across relaunch. The existing access and model checks still apply. Unsupported requests stay blocked. Strict Swift formatting and the portable suite passed including injected login, consent and unsupported errors, owner changes during review, explicit confirmation and retention of partial text. The device checklist covers live revocation and reauthorization. Neither has been verified on a signed iPhone.

## Interactive sign-in without a physical phone

Added a [local Simulator check](device-checks.md#sign-in-without-a-phone) and a launcher for the Release app on a dedicated, reusable iPhone simulator. The launcher leaves sign-in and plan authorization to the person at the Mac. The offline suite passed on Linux, including simulator selection, callback handling, identity-only grants, plan consent and session recovery. The launcher rejected Linux as intended. Xcode launch, live browser approval, model discovery and inference remain unverified. No hosted Apple job or credentials used.

## ChatGPT browser returns and live preflight

The browser now ends a matching attempt on an incomplete registration, mismatched registration or provider error. Only access_denied shows the permission refusal. Unrelated or ambiguous state leaves the listener waiting. The portable suite and strict Swift formatting passed for successful first and returning callbacks, missing fields, repeated fields, redacted errors and unbound state. Safari behavior after this change still needs the interactive check.

From the Linux workspace, OpenAI’s public discovery document matched the configured issuer, authorization, token and verification endpoints and advertised the supported revocation endpoint. Compatible signing keys were available. A signed-out HTTP probe of the documented authorize endpoint with fresh registration parameters returned HTTP 530 (cf_route_error) before any login redirect. This probe ran outside Safari and cannot establish what happens in the app. No authorization code, account grant, token exchange or inference occurred. Continue with the [private interactive check](device-checks.md#sign-in-without-a-phone).

## Interrupted first sign-in

When connectivity fails during code exchange or identity verification, keep the issued public registration ID in memory for one fresh sign-in on the same host and account slot. Show the person how to reconnect. A verified account mismatch now points them back to the original registration. Strict Swift formatting and scripts/test.sh passed, including simulated connection loss, verification timeout, cancellation, invalid identity, a superseding attempt and rejection of code replay. These tests used no real tokens.

The earlier signed-out probe used a plain UUID for the host. A follow-up used Blot’s Swift authorization URL builder with the installation’s urn:uuid format and a fresh loopback listener. The same HTTP 530 cf_route_error occurred before a login redirect. This leaves live Safari consent and device recovery unverified.

## Check access without resending

Following OpenAI’s [admission and recovery guidance](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery), an unclassified HTTP 401 or subscription_sharing_invalid_user keeps the selected account and pauses new requests. The person can check the selected account and explicitly reload models. A successful model list clears the access pause without replaying anything. It cannot establish remaining allowance or guarantee Responses access. Confirmed terminal refresh errors still require sign-in.

Strict formatting and scripts/test.sh passed. Offline checks cover empty and detail-only 401 responses, structured identity errors, relaunch, unavailable and empty catalogs, duplicate checks, successful discovery, retained drafts and no inference during recovery. The new prompt and provider behavior still need interactive Apple verification. No hosted simulator run.

## Release browser handoff

The [first signed-out check](https://github.com/nrempel/blot/actions/runs/52971650131) at e976bfe built Release on a new simulator. Cancellation and draft restoration passed. After Continue, XCTest could not find a web view in the app within 35 seconds. The failure does not establish an OpenAI rejection. No user credentials, plan grant, model requests or screenshot tour.

The follow-up uses normal simulator signing, checks the Safari service and observes Safari’s initial load and redirect delegates through simulator-only flags. It filters the build stream to fixed milestones and error locations. No browser content, callback parameters or result bundles are exported. Local project and formatting checks passed.

## OpenAI login screen reached

[Signed-out Release run](https://github.com/nrempel/blot/actions/runs/52973371042) on bc4a796 restored the draft and recognized a login prompt on the live page. Safari delegate flags confirmed presentation, redirect and successful initial load. The Linux HTTP 530 did not prevent this simulator from reaching sign-in. The test failed after tapping Done while waiting for the web view to disappear. It never entered credentials, completed the callback, exchanged a code or issued a model request. [Portable checks](https://github.com/nrempel/blot/actions/runs/52973358473) passed.

Wired Safari’s Done delegate to SwiftUI sheet dismissal and changed the test to reopen consent from the restored draft. Swift parsing, strict formatting and project checks passed. Native verification of dismissal is pending. No screenshot tour. Keep OpenAI as the only model provider for now, with ownership of conversation state, permission checks and tool execution in Blot.

## Act on due follow-ups

Needs you now offers Prepare in the original channel and Complete without switching channels. Completion asks for confirmation before removing the Blot alert. Local tests cover stale edits and dates, occupied drafts, archived channels, Calendar quoting, reminder state, relaunch and no dispatch. Strict formatting and the portable suite passed. Verify the menu, confirmation, alert removal and large text on the next native review.

## Delegated computers

The delegation milestone now names the isolated workspace and browser explicitly. The iPhone-only experience is the target. A paired Mac remains optional. Checked the OpenAI [routes and limits](providers.md#an-isolated-computer-and-browser-for-a-worker). Blot has no live execution host yet. Browser takeover, unattended execution and artifact retrieval remain unverified.

## One browser task on OpenAI’s computer with the person’s own API key

Maintainer decision: hosted computer work uses OpenAI’s Agents API with an optional key from the person’s own API organization. Updated the product contract in `AGENTS.md`.

Added **Use a computer…** to the composer menu. The first use opens the only new screen, a setup sheet that says who pays, links to the key page, names the three permissions and asks for a spend limit. The key is checked with one list request and saved to Keychain on this device only. Starting saves the task as sent, then creates one `openai_hosted` session with the desktop and `computer_use`. The inline card reads **Runs on OpenAI’s computer · your API account** and shows Working, Needs you, Paused, Ready or Stopped. Origin requests, sign-in requests and questions appear on the card. Blot follows events while open and reconciles on launch, foreground and Background App Refresh. Stop cancels, keeps the partial result, saves files and deletes the session. Local notices for Needs you and Ready carry no content.

Checked with portable tests over a scripted transport (`Tests/ComputerChecks.swift`): one creation with an unknown outcome, recovery by request identifier after relaunch, malformed events, the approval round trip, key storage and deletion, no key in the archive or request bodies, and stop.

Checked on an iPhone simulator against `scripts/agents-test-server.py` with `--computer-test-server` (`testComputerTaskAgainstLocalTestServer`, which is skipped unless `BLOT_COMPUTER_TEST_SERVER` is set): setup sheet, key saved to the simulator Keychain, one origin request answered with Allow once, Ready with the test answer, and Ready again after relaunch. Every screen was labeled as the test server. This needs a signed simulator build, because an unsigned one cannot use Keychain. It proves nothing about OpenAI.

Live probe, 2027-01-01, run by a separate session with curl on Linux and a spend-limited key, sending Blot’s exact request bodies: the key check, create, lookup, list, events, items, turns, two origin approvals, cancel and delete worked and matched the parsers. It also showed five things the first version assumed wrongly, each now fixed with a test: an open stream carried only heartbeats for 45 seconds through an approval and completion (Blot now also reads the session every 5 to 30 seconds while a stream is open); cancel answers an empty `202` while the session is still `in_progress` (Blot stays Stopping until the turn ends and says the stop is not confirmed after ten reads, never Stopped); the same `Idempotency-Key` created two sessions; a read straight after an approval can still list the answered request (not shown again); and `spend_control.consumed` was `null` while one two-page task used about 268,000 tokens (the setup sheet now says a short task can use a few hundred thousand tokens; the 500-cent cap is unchanged). `scripts/agents-test-server.py` now copies these shapes and `Tests/AgentsTestServer.py` checks it.

After the file split (D1), the setup sheet is the router’s `Sheet.computer`, with no `.sheet` of its own, and Stop and Delete key ask inline in the card and the sheet instead of in confirmation dialogs, which keeps the surface budget unchanged. Deleting the key leaves Ready, Stopped and failed tasks as they are; a finished task whose session is not deleted yet keeps its status and says the key is needed to delete it. `testComputerTaskAgainstLocalTestServer` passed again on this layout against the test server. The inline Stop and Delete key questions were not looked at on a Simulator.

Still unverified: the app itself against OpenAI. No Simulator or iPhone run has used a real key, no sign-in handoff was reached, the artifacts list was empty so no file was downloaded, and no spend limit was hit. The simulator test against the changed test server (`testComputerTaskAgainstLocalTestServer`) was rerun and passed; it proves nothing about OpenAI. `scripts/agents-test-server.py` is a labelled local stand-in for simulator checks and proves nothing about OpenAI.

Follow-up to #63 and #113: a computer-task alert keeps #113’s single route (`ReminderTap.computerTask`, then `Workspace.reminderDestination`), which opens the channel that holds the task. What this adds is when the alert is posted. It now uses the shared fixed text ("A channel needs you." or "A result is ready in Blot.") and follows the Alerts choice of the channel that holds the task: In Blot only (the default) posts nothing, When it needs me posts only when the task needs you, and When something changes posts both. It is not posted during quiet hours, a channel on In Blot only does not trigger the notification permission prompt when a task starts, and a task’s earlier alert is cleared when its next one is not posted. An alert tap also waits while a routine editor is open, so unsaved text is kept. Covered by portable tests on the identifier, route, text, the three Alerts choices, quiet hours and the permission request; the tap and the posted alert were not tried on a Simulator or iPhone.

Applied the cheap parts of the hosted-browser UX research (`docs/research/agent-browser-ux.md`, 12 recommendations):

- 1: the task stays one card in the conversation. No Browser tab.
- 3: a running task on OpenAI says “Runs in OpenAI’s cloud while Blot is closed.” Test-server tasks never show it.
- 4: a site request offers **Allow once** and **Deny**, separate from any action approval. An allowed origin covers that task only. Nothing is remembered for the channel and there is no “always allow”, because an allowed site is one Blot can no longer police. The card says so: “Blot asks it only to read. Once you allow a site, OpenAI doesn’t check with Blot before each click.”
- 8 (part): Stop shows “Stopping…” until OpenAI answers the cancel and delete. The composer is never locked.
- 9 (part): a working card shows how long ago Blot last confirmed anything. A failed, blocked or answerless session settles as Stopped or Needs you, never Ready.
- 10 (part): the agent is told to end with a “Couldn’t check:” list. Blot shows it above the answer. It is the agent’s own account, not something Blot verified.
- 11 (part): each task carries a default limit of about $5 and pauses when OpenAI reports the limit. Reported cost sits under **How this was made**.

Skipped for follow-ups: 2 (peekable live view), 5 (a review card per consequential action; the API does not ask Blot before each action), 6 (takeover sheet with a live browser), 7 (list of saved remote sign-ins), the steering note in 8, automatic bot-block detection by host and a freshness threshold that changes state in 9, per-claim source links and timestamps in 10, an editable limit and a Continue button in 11, and 12 (per-channel Alerts choice for these notices).


Known limits: read-only browsing is an instruction, since OpenAI does not confirm each action inside an allowed origin. The key check proves read permission only. The project is not reported by any documented response. Scheduled jobs, vaults and self-hosted environments are seams only.

Visual checks still to do on a phone: the setup sheet at large Dynamic Type, the card in dark mode, a long origin, and the sign-in fields.

## Scheduled jobs on Agents API automations with the person’s own API key

Stacked on the hosted computer work above. It reuses that key storage, client, environment and card.

Added **Do this every…** to a finished computer result, and **Repeat a computer task…** to the composer menu once a channel has such a result. A job is offered only on a task that is Ready with an answer, so the first success always comes first. The one new sheet asks for a time of day and **Every day**, **Weekdays** or **Weekly**, shows the time zone, and says who pays, the limit and that alerts may be late. **Start** saves the job as sent, then creates one `periodic` automation with a `new_session` target. The job sits under the conversation with one of the five status words, its schedule, the next run and a dated log. **Run now**, **Pause**, **Resume**, **Check now** and **Delete job…** each make one request and are settled by reading OpenAI’s state.

How a run is judged:

- Each receipt records the scheduled time, when the run started, when OpenAI says it ended, the outcome, the cost when OpenAI reports one (otherwise “Cost not reported by OpenAI”, never $0), the addresses the answer cited and the agent’s “Couldn’t check” list.
- An unchanged run leaves a receipt, “No changes reported”, with no alert and no card. That needs a completed turn with a final answer, an explicit `Changed: no` line and no stated gap.
- A change posts the result as a card, marks the channel unread and sends one alert.
- A failed run, a failed or skipped delivery, a status Blot does not know and a scheduled time with no record are logged as “Couldn’t check”. The job then reads **Stopped**, never Ready.
- A run waiting on a site approval or a limit is **Needs you** or **Paused** and alerts once per cause.
- Alert text is fixed and shared with every routine: “Something changed in Blot.” or “A channel needs you.” One notification per job replaces the earlier one.
- Blot keeps no dollar total for a job, because OpenAI reported none. Every run’s target carries a spend limit of about $5 for OpenAI to apply, and a job starts at most three runs a day, counting **Run now**. The sheet says to set a project spend limit at platform.openai.com.

Jobs are reconciled on launch, on return to the foreground, on **Check now** and in Background App Refresh, which is requested for shortly after the next expected run. Instant push needs a webhook server, which Blot does not have, so alerts may be late. The sheet, the card, the guide and the README say so.

Checked with portable tests (`Tests/ScheduleChecks.swift`, run by `scripts/test.sh` on Linux):

- The cron expression, time zone and next run for daily, weekday and weekly schedules.
- No job before a first success, and no request without a key.
- One creation with a lost response, adopted by identifier and never sent twice. A refusal leaves no job.
- Run now with an unchanged, a changed and a failed run. The unchanged run produced a receipt, no alert and no card, and its session was deleted.
- Failed, skipped, unknown and missing runs never read as no change. A failure is never Ready.
- The limit in every run’s target. A `400` creates no job, is not sent again without the limit, and leaves the draft open.
- A channel deleted on another device: sync keeps its job in a surviving channel as Needs you, and Blot deletes the schedule, pauses it when deletion fails, and says it may still run when neither is confirmed.
- Three runs a day in the job’s time zone: failed runs count, skipped ones do not, the day’s scheduled run always holds one place whether or not Blot has seen it, Run now reads OpenAI’s log first, and a fourth Run now starts nothing.
- A run with no reported cost reads “Cost not reported by OpenAI”.
- **Stop tasks, then delete key** deletes schedules first, so a run found at that moment is stopped before the key goes.
- Pause, resume, a resume made elsewhere, key deletion, relaunch and delete.
- No key in request bodies or saved files, and alert text with no content.
- The same create, Run now three times, pause, resume and delete over real HTTP against `scripts/agents-test-server.py`, started by the test on a free port. The server follows the live shapes: create answers `201`, Run now answers `queued` with no session and a later list shows it delivered, lists carry `object`, `first_id`, `last_id` and `has_more`, a deleted session answers `agent.session.deleted` and `consumed` is null. Its manual runs follow a fixed script: no change, a change, a delivery failure.

Live probe (2027-01-01, by the maintainer’s session, not this one): `curl` on Linux with Blot’s exact request bodies at `69e2be8`, and one Run now.

- Create answered `201`. Get, list, Run now, invocations, pause, resume and delete worked. The expression and time zone were preserved.
- Run now answered `queued` with no `session_id`; a later invocations list showed `completed` with the session. Blot’s fixture had answered `completed` at once and now follows the live order.
- The session reported `spend_control: {limit: null, consumed: null}` and about 21,000 tokens, with no dollar figure. The dollar limit per job was removed for that reason.
- The run’s `Changed: no` was read as unchanged.

Unverified:

- Runs started by the clock and daylight saving time, failed and skipped runs, the target update after a changed result, vaults, the Simulator interface and notifications.
- `spend_control` inside a target. It is not in the documentation and was added after the probe. A later Simulator run at `171d29a` reported that OpenAI refused this field on the target. Blot never schedules runs without the limit, so while OpenAI refuses it no job can be created against OpenAI: the sheet says why and stays open.
- Token usage on receipts. The probe saw it, but this session did not see where OpenAI reports it, so Blot does not read it.
- Whether a restricted key with the three listed permissions may create automations. The probe’s run used Blot’s body with `web_search` beside `computer_use` and completed.
- Whether the agent reliably writes the `Changed:` line, and how often its “no” is wrong.
- Background App Refresh timing on a device.
- The interface. `testScheduledJobAgainstLocalTestServer` was written but not run, because this session had no Mac. Nothing was looked at on a simulator or a phone.

Decisions that differ from a plain reading of the brief, per the documentation (details in [providers](providers.md#scheduled-jobs-through-agents-api-automations)):

- OpenAI documents no spend limit on a schedule or on its new-session target, and reported no cost for a live run. Blot therefore keeps no dollar limit per job: it asks for a limit on each run and caps runs per day.
- OpenAI asks for approval of every website in every session. Scheduled runs therefore also get `web_search` and are told to prefer it. A run that opens the browser waits for the person.
- Change detection is the agent’s own statement, compared with the last result Blot showed, which is sent back as data.
- Blot deletes a finished run’s session from OpenAI after saving its result.

Also fixed a race in `Tests/ComputerChecks.swift` from the stacked branch: the check read a screenshot name before it was saved.

Not built: changing a saved job’s time, one-time jobs, a job that continues one session, and schedules the agent creates itself.

Visual checks still to do on a phone: the schedule sheet and the job card at large Dynamic Type and in dark mode, the log with a long address, the **More** menu in each held state, and a Ready card with three controls.

### Security review at 349163d

Fixed and covered by portable tests only; none of this has run against OpenAI.

- The previous result is a separate input message inside a per-call random boundary. A test sends a previous result containing `<<<`, `>>>` and the boundary itself.
- Blot lists the key’s schedules when the key is saved and when jobs are checked, and shows its own that this iPhone has no job for, with Delete. Nothing is deleted unasked. Unverified: the `name` and `metadata` fields on a live list beyond the earlier probe, and the Simulator UI for this card.
- Run now waits for an in-flight check and allows one start per job at a time, so the three-a-day limit reads a fresh log.
- Receipt links are shown only for public hosts.

### Fit with routines and channel alerts (D7)

Portable tests only.

- A scheduled job is one of its channel’s routines: the trigger is `remoteSchedule` with OpenAI’s automation ID and the runner is `openAIAgent`. `ComputerSchedule` stays as the saved record, the way a public check and a docs check keep theirs.
- Settled runs appear as routine receipts in the channel’s **Recent runs**. A failed, skipped or missed run is a failed receipt, never an unchanged one.
- Job alerts follow the channel’s alert setting and quiet hours, through the same `ComputerNotice.notification` plan as computer tasks (#105), with the shared fixed text. An alert due in quiet hours is not posted later; the run stays in the log and the channel is marked unread.
- Starting a job leaves channel alerts unchanged. The default is **In Blot only**.
- Unverified: the Simulator interface for any of this.

## Let a hosted job read from a connected server through an OpenAI vault

Stacked on the browser task above. Each account under **Your servers** has a **Background jobs** section with one row, **Use in background jobs**, off by default. It appears once an API key is connected. Opening it pushes a consent screen that names the server, the account, where the sign-in is stored, who refreshes it, the exact read-only tools a job may call, and what Blot cannot check. Then the browser opens for a second sign-in. That sign-in goes to a new [vault](https://developers.openai.com/api/docs/guides/agents-api/tools/vaults) in the person’s own OpenAI API project as one `mcp_oauth` credential (`static_bearer` when the server issues a token with no refresh and no expiry). Nothing is used until the person switches the server on for one task in the **Use a computer** sheet, which is also off by default. The session then carries `vault_ids` and one `mcp` tool with `allowed_tools`, `credential_id`, `connection_origin: "service"` and `required: true`. It never carries a token.

One deliberate difference from the brief, which said the login is copied. Blot signs in a second time instead of copying the tokens already on the iPhone. [MCP authorization](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization) has public clients’ refresh tokens rotated, so two holders of one refresh token would cancel each other the first time either refreshed. Two sign-ins also let **Turn off** revoke OpenAI’s copy without signing the iPhone out.

- **Create:** `POST /v1/vaults`, then `POST /v1/vaults/{id}/credentials`. The reply must name the same server and type or Blot removes it.
- **Update:** **Sign in again for background jobs** sends `POST /v1/vaults/{id}/credentials/{id}` with the new tokens when the type, token endpoint and client are unchanged, then revokes the sign-in it replaced. Otherwise the vault is deleted and made again.
- **Delete and revoke:** turning it off, disconnecting the account or deleting the API key sends `DELETE /v1/vaults/{id}`, then asks the server to revoke the sign-in Blot handed over (RFC 7009). If OpenAI does not confirm, the vault stays listed under **Your servers** with **Try removing again** and **Forget on this iPhone**, and a key deletion is refused.
- **Where a sign-in may go:** only to `https://api.openai.com/v1/vaults/…`. Any other endpoint, including the Debug test server, is refused before a request is built. The transport follows no redirects.
- **MCP approval requests** (`mcp_approval_request`) show the server, tool and arguments. **Allow once** is offered only for a tool on the list the person saw for a server chosen for that task.
- Also fixed two timing races in `Tests/ComputerChecks.swift` from the browser task (“step evidence” and “ready notice”), which failed some runs on Linux.

Checked with portable tests over a scripted transport and an in-memory authorization server (`Tests/VaultChecks.swift`): the exact create, update and delete requests; that the iPhone’s own tokens never appear in any request to OpenAI; that no token appears in the link, the task, the archive or the session request; refusal without a key, without tools, for another endpoint and for the test server; a refused, a lost and a wrongly bound credential; recovery of a vault whose creation reply was lost; removal without a key; replacement by a different kind of sign-in; per-task choice; a server turned off between the sheet and the start; key deletion; MCP approval parsing and replies; ownership that fails closed for an unknown organization, another project, another key and another local account slot; a lost creation reply with an empty lookup kept as a leftover and deleted on a later try; a disconnect during setup. `scripts/test.sh` and strict `swift format lint` passed on Linux. The unsigned iOS build and lint run on the pull request in GitHub Actions.

Unverified, all of it needing a real API key and a real server:

- Every live vault call, including whether `api.vaults.read` and `api.vaults.write` are the only extra permissions and whether attaching a vault to a session needs one of them.
- That OpenAI refreshes the `mcp_oauth` credential with `token_endpoint_auth: none` and a `resource` parameter, and that `allowed_tools`, `credential_id` and `required` behave as documented.
- Whether a given server keeps the iPhone’s sign-in valid after a second one for the same client. If one does not, the account will show **Sign in again**.
- When OpenAI sends an MCP approval request. The documentation defines its shape but not when it is raised. The `mcp` tool has no documented `require_approval` field, so none is sent and the default is unknown.
- Whether OpenAI reports a project for a key. Without one, a vault is used only with the very key that made it, so replacing the key leaves the old vault listed to forget.
- The new screens. They compile in CI but were never run in a simulator, because the local test server is refused on purpose and no live key was available. Still to check on a phone: the consent screen at large Dynamic Type and in dark mode, the **Background jobs** section states, the leftover rows and the per-task choices. The consent screen is pushed, turning off is confirmed inline and the choices are checkmark rows, so the PR adds no sheet, dialog or toggle to the [surface budget](design.md#the-count).

Known limits: OpenAI connects to the server itself, so Blot sees neither the calls nor the server’s own tool descriptions, and cannot recheck a tool’s inputs as it does on the phone. After OpenAI refreshes the sign-in, the server’s answer to a revocation covers only what Blot still holds. Deleting a vault does not stop a session that is already running. Other keys in the same OpenAI project can attach the vault. A hosted task that can both read a connected server and browse could be tricked by a page into repeating what it read, which is why the per-task switch is off by default.

## Detached public-page evidence on user-owned compute

Built the [developer browser host](../Host/README.md) on Linux with rootless Docker. Two local submit processes fetched approved HTML from IANA and Python.org and handed each snapshot to a separate unprivileged, networkless Chromium container. The live test verified both jobs finished after both clients exited, duplicate submission kept each container ID, each artifact matched its source, and results remained available after releasing the containers and snapshots. The portable suite and six offline host checks passed. Cancellation and uncertain submission were tested offline.

The builder could not validate the package index TLS chain inside Docker. Downloaded Python wheels with the host’s verified connection and installed them offline in the test image. The first run exposed an unreadable script for the non-root user, fixed by copying it read-only for all users in the image. The repository’s default online pip installation still needs a normal-network build check.

This is a narrow execution test. Containers share a host kernel. The phone is not paired. There is no autonomous agent, interactive browsing, private login, takeover, VM, or hosted service here. Keep the feature out of the app until the execution and permission boundaries have been verified.

## Browser evidence in a channel

Files can now attach a finished browser snapshot. The preview, worker thread and request reviews show the reported URL, time and limitations. Snapshot contents are unverified data. Work and results can find the page by title or URL. A saved answer can optionally include the citation. Import deliberately drops the job ID and unrelated fields.

The portable Swift reader opened both real local Chromium artifacts from the previous check, with 776 characters from IANA and 6,719 from Python.org. Strict formatting, scripts/test.sh and offline host tests passed, including stale or malformed results, unsupported destinations, old text attachments, local restoration and export privacy. Check Files selection, removal, link presentation, accessibility and review on the next native pass. This is a manual transfer. Phone pairing, remote dispatch and live plan inference remain unverified.

## Reconnect a local browser job from Swift

The channel can retain a job ID, exact public page, destination and workspace owner before dispatch. Matching evidence requires an explicit attachment step. A confirmed interruption or unavailable source frees the reservation without touching a draft. An uncertain response leaves the ID available for another check.

Ran the [localhost checks](../Host/README.md#test-swift-recovery-on-the-same-machine) with the real Swift store and rootless Chromium. After the submitter and first listener exited, a new process recovered the IANA result with a fresh grant. A late stop preserved the result. A separate early stop confirmed interruption and preserved the draft. Both containers were released. Strict Swift formatting, scripts/test.sh, permission and stop tests passed.

Only the test executable uses this transport. It exercises one static read on the same computer. The app still uses Files for import. Remote pairing, a user-facing host grant, interactive browser control and live ChatGPT authorization remain open.

## Select PDF evidence without another composer action

Files accepts PDFs alongside text and browser snapshots. A one-page document opens directly to its extracted text. Longer documents start on page one with a stepper and range entry. The draft gets the exact reviewed text and PDF page numbers. No PDF bytes, file path or original filename enter the archive or request. The same review appears in the assignment and on targeted follow-ups. Images, OCR and visual table analysis are outside this flow.

Offline checks cover page ordering, overlap, missing text, size limits, draft destination, cancellation, request content and archive restoration. The manual native build now also runs a PDFKit extraction check on macOS. Next device pass should check Files dismissal into preview, a long table, the numeric keyboard, VoiceOver page changes, large type and removing a selection without disturbing a draft.

## Keep the reply composer focused

The plus menu previously opened with every option unavailable during a targeted reply. It now yields that space to the message. Returning to Blot restores the menu. Group file, answer and GitHub sources together, with separate review and draft actions. Omit duplicate actions when a file, repository or independent reviewer is already attached. Check the menu at accessibility sizes and the reply transition with the keyboard open during the next combined review.

## Apple build follow-up

The [first PDF build](https://github.com/nrempel/blot/actions/runs/52978954735) compiled the app and UI tests. The macOS executable stopped on a previous test assuming a fixed Vancouver winter offset before reaching PDFKit. Compare the exact date against local Friday midnight with the selected calendar. Run the document check first. The SDK also flagged Safari’s nonisolated delegate callback. Move only dismissal to the main actor and keep the simulator diagnostics independent of UI state. The signed-in callback still requires a real account.

## Verify real PDF extraction and edited files

The [second native check](https://github.com/nrempel/blot/actions/runs/52979600365) compiled the updated composer and UI tests without the Safari warning. The generated four-page PDFKit check and local Friday check ran before the next failure at the 32 KB file boundary on macOS. Reusing a URL after a file shrank could leave stale size metadata. The reader now enforces the limit using bounded chunks and one extra byte. The test primes the metadata cache and checks both shrinking and growing. Use the optional checks-only input to verify macOS behavior without another Xcode build.

Reinspected the existing ink tour at phone size. With the keyboard open, sign-in and a suggested source already occupy much of the lower screen. Keep PDF page controls in the preview and avoid adding another toolbar. The existing captures predate the PDF and menu changes.

Both [macOS](https://github.com/nrempel/blot/actions/runs/52980255105) and [Linux](https://github.com/nrempel/blot/actions/runs/52980256733) passed at 749275d. Confirmed PDFKit extracted only the requested pages. The macOS rerun skipped iOS compilation as intended. No simulator, screenshot tour, account or distribution was involved.

## Steer after typing in the channel

A plain draft can now go to one running task from **+ → Reply to running task…**. Sending a correction that starts with a narrow local English cue, including “Only include …”, asks for a destination. Keep a separate question, cancellation and specific tasks as explicit choices. No model sees the message to make that choice. Existing source reviews still apply. A direct revision brings the assignment back into view. Collapsed assignments show the latest reply per worker and link back to its thread.

The portable store check controls two simultaneous responses. It exercises an unrelated question, partial output, duplicate actions, a late response after revision, task completion during the choice, a parked draft, edited message, changed owner, consent to reuse a file, interruption and restoration. This is deterministic client testing with no OpenAI account. Check the choice with long titles, cancellation, transition to file review, scroll position, large text and VoiceOver on the next combined native pass. Live signed-in steering still needs an eligible account and device.

## Interrupted answers and concurrent errors

Rechecked the [OpenAI plan recovery rules](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery), [preview limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) and [API error guidance](https://developers.openai.com/api/docs/guides/error-codes). A dropped body now retains the confirmed HTTP status. A broken stream preserves buffered text, and a provider retry refusal suppresses the retry action. Each worker can show its own redacted, in-memory diagnostics. A collapsed assignment offers retry review beside the option to keep partial text, with a last update time.

Strict formatting and scripts/test.sh passed. Throwing streams exercised truncated denials, terminal errors, malformed events, a dropped connection with pending text, and one close per request. The store check failed two controlled workers, retried one, checked the sibling and examined saved files for request IDs. No live account or model requests. Check the action layout and VoiceOver at large sizes in the next visual review.

## Temporary sign-in service failures

Rechecked the [authorization](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) and [returning session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) contracts. If the token or signing key endpoint returns HTTP 5xx, keep only the newly issued public client ID in memory for one fresh attempt. Never replay the code. A renewal outage preserves the previously saved session. A confirmed unusable refresh token still clears that session.

The offline suite passed token endpoint errors 500, 502, 503 and 504, interruption during identity verification, one-use registration retention, rejection of duplicate completion and renewal on the next account access. Endpoint failures were injected. The signed-out Safari check never performs a token exchange.

## Signed-out handoff follow-up

[Release handoff 52981763715](https://github.com/nrempel/blot/actions/runs/52981763715) at 55eacf4 compiled the app and restored the draft on a fresh simulator. Safari presented and reported an initial load. No redirect or recognizable login prompt was recorded this time. XCTest failed at line 340 looking for Done in Blot before it could tap. This does not verify or disprove the dismissal fix. No credentials were entered, no model ran and no screenshot tour was dispatched.

The next check will look for the prompt and native dismissal control in Blot and the foreground Safari service, excluding web and alert buttons. The log checker now requires all three milestones plus a passing test. Local Swift parsing, formatting and offline log checks passed. Reserve the native rerun for a combined sign-in change. Real grant verification still requires an interactive account.

## Picking up a busy channel

The return summary now keeps unseen results across channel switches and relaunch. Opening a worker thread acknowledges its own result. Other workers finishing while that thread is open can appear in the same channel’s summary. Each menu groups replies by request. Dismissing a snapshot checks the channel, turn, worker, generation and phase, preserving later attempts and unresolved decisions. A due follow-up shares the row and opens the matching brief item. Typing hides the row.

Linux scripts/test.sh and strict Swift formatting passed. Controlled concurrent streams exercised a sibling finishing while another thread was open, priority for a paused request, stale dismissal, switching with drafts and reopening from disk after reading one of two replies. No hosted simulator run. At the next combined visual review check the grouped menu with a due follow-up, direct navigation after reading one reply, VoiceOver, large text and keyboard transitions. SwiftUI parsing alone does not verify native layout.

## Open the thread behind a result alert

A local result notification now carries one random attempt ID alongside the existing request ID. Choose the blocked worker first, then a partial result, then the first successful worker covered by the alert. Recheck the active account, request and current attempt after editors close. Open the expanded request for an older notification, a replaced attempt or a closed task. Scheduled reminders keep their existing behavior.

Linux scripts/test.sh and strict Swift formatting passed. Controlled streams and a reopened local archive verified a blocked reviewer alongside a successful primary worker, untouched sibling updates, draft preservation, stale attempts, closed work and deferred taps. The notification delegate and navigation stack still need the native checks in [One result alert](device-checks.md#one-result-alert). No hosted tour or real notification was sent.

## Review a recovered browser result offline

The experimental client previously fetched evidence a second time at attachment. The store now persists the last confirmed step, local check-in time and validated preview in the original channel. Only that saved preview can be attached or discarded. Late replies cannot replace it. Occupied drafts stay untouched. The iPhone host connection remains gated.

Strict Swift formatting, scripts/test.sh and three localhost checks passed. A simulated lost submission acknowledgment exercised a new Swift process, a rejected duplicate submission, one status read and offline attachment. Added that check to portable CI. Two live rootless Docker runs read the public IANA example page. A late stop preserved the actual Chromium result. A fresh process attached it after both listeners closed, receiving only the job ID. A separate early stop confirmed interruption and preserved the draft. Both containers and source snapshots were released. These tests used temporary local archives without ChatGPT or iPhone pairing.

## Find a passage across versions

Work and results still shows one row per worker while browsing. A text search now returns each matching saved version with a contextual preview. Source searches include saved coverage, commit and pull request titles and links. The review screen can show GitHub evidence without adding it to the export. The passage picker filters the selected finished answer and preserves duplicate lines in order. Search terms stay in view state.

Revisited the saved 10-version capture from [the combined review](https://github.com/nrempel/blot/actions/runs/52959252085). Kept the version control and plain-text export preview in place. Linux scripts/test.sh and strict formatting passed, including multi-version matches, Unicode, attachment body exclusion, evidence metadata, repeated passages and unchanged exports. The updated SwiftUI still needs native verification. Check [search and passage selection](device-checks.md#find-a-passage-in-an-earlier-answer) in the next combined review. No hosted simulator run.

## Safari sign-in recovery

Use [Safari’s initial load result and dismissal events](https://developer.apple.com/documentation/safariservices/sfsafariviewcontrollerdelegate) to retire the active listener and close the sign-in sheet. A failed initial load now returns a connection message without waiting five minutes. Swipe dismissal cancels a pending attempt. Once the matching callback arrives, late browser events cannot interfere with the exchange.

Linux scripts/test.sh and strict formatting passed. The portable presentation tests exercised stale events, cancellation, load failure and both orders of dismissal and exchange completion. Native verification still requires the signed-out check and an interactive account for authorization.

## Identity through sign-out in one offline test

Rechecked OpenAI’s [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) and [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) contracts. The portable suite now connects callback validation, token decoding, registration storage, plan checks, model discovery and streaming in one test. Identity alone stops before catalog access. Reauthorization keeps the owner, a restored registration completes the UTC tool round trip and sign-out prevents further catalog access.

Linux scripts/test.sh and strict Swift formatting passed. The new test supplies fictional transport responses, identity verification and revocation. It serializes the registration in memory. It does not verify OpenAI credentials, signatures or the iOS Keychain.

## Signed-out Release observation on e344e76

[Run 52987055035](https://github.com/nrempel/blot/actions/runs/52987055035) used Xcode 26.6. The Release app compiled and the real draft survived relaunch. The signed-out test failed at BlotUITests.swift line 309 because no accessible Safari web view appeared during its initial wait. Only the controller creation marker was recorded. There was no confirmed initial load, failure, redirect, login prompt or dismissal. No credentials were supplied and no screenshot tour ran.

The test previously stopped looking in Blot after 20 seconds and checked the Safari service state only once before deciding whether to wait there. It now checks both trees during a shared one-minute window, distinguishes an inaccessible page from an initial load error and still requires a recognizable prompt and successful dismissal. Local parsing, lint and redacted log tests passed. This test change has not been run on a Mac. Budget the next native check with other changes. An interactive device remains necessary to prove authorization.

## Plan a busy day in a channel

Revisited 07-finance from [the saved simulator review](https://github.com/nrempel/blot/actions/runs/52959252085). Keep one conversation row and show how many follow-ups are overdue or due within 24 hours. The brief separates those groups from later dates. Plan together can select due items in one tap while preserving later manual choices. The selection only changes on a tap. Preparing a draft rechecks the selected records and sends nothing.

Linux scripts/test.sh, strict formatting and project checks passed. Covered exact time boundaries, overdue and completed items, agreement with Needs you, preserving a fixed selection as time advances, a later manual choice, and rejection after an edit. Native layout and VoiceOver remain on the [combined device checklist](device-checks.md#plan-the-next-day). No hosted simulator run.

## When follow-ups change before sending

Newly prepared drafts retain local selection IDs and a change flag. The brief and Needs you both flag a prepared draft when selected follow-ups change, close or disappear. The composer offers review before sending. A person can keep edited wording as an independent draft or explicitly replace it with a preview built from the remaining selected items. A stale review cannot overwrite later edits. No second copy of source text is persisted. Drafts prepared by earlier builds have no selection metadata and remain ordinary drafts.

Linux scripts/test.sh, strict formatting and project checks passed. Covered rescheduling, completion from Needs you, deletion, changes to unrelated records, cancellation by leaving the review unresolved, stale choices, relaunch and separate worker drafts. The [native review sheet check](device-checks.md#update-a-prepared-draft) remains queued for the next combined review. No Mac run.

## Repeat public reviews

A continued preview marks matching full commit IDs from complete reviews in this channel. Selected labels persist through drafts, appear with source links and accompany the current titles in model context. A duplicate within a single GitHub read marks that read partial so it cannot advance coverage. Short pages with a next link continue within the fixed two-page budget.

Linux scripts/test.sh and strict formatting passed. Covered duplicate and stable pages, foreign pagination URLs, partial coverage, shared short prefixes, exclusion from context, selection and relaunch. An anonymous live read of nrempel/blot returned 40 commits with partial coverage and no associated pulls for the first commit. Model interpretation remains unverified. At the next combined native review, inspect a boundary commit with large text and VoiceOver, deselect it and check that the disclosure updates. No Mac run.

## File selection and immediate relaunch

File selection stays bound to its original account and channel before and after reading. Cancelling Files leaves the draft alone without a read error. Attachment and removal now save the workspace before updating the composer. Removal also checks the channel and exact content.

Linux scripts/test.sh and strict formatting passed, including cancellation, switching accounts before or during a read and immediate archive restoration after attachment and removal. Include Files cancellation and immediate relaunch in the next native continuity review. No Mac run.

## Uncertain browser launch and late stop

A duplicate local submission must find a running browser or a finished receipt before confirming acceptance. Docker timeouts leave the same ID reserved. A stop after cleanup returns the terminal receipt. A failed fetch also has a terminal receipt, even though no browser started.

Six offline host tests and four loopback tests passed. Two real rootless Docker jobs read IANA. The first finished after the client exited, reconnected with a fresh grant and attached offline. The second stopped early and preserved the draft. After container and HTML cleanup, both late stops returned the same receipts as status. Local developer transport only.

## Two local browsers in one workspace

The developer Swift client can now submit two jobs concurrently from separate channels in the same saved workspace. Each job has its own localhost listener and temporary grant. Incoming results preserve the selected channel. The check closes the listeners, verifies that no grant was archived, releases both browsers and attaches the previews offline in reverse order. The portable workflow covers the same routing with controlled receipts.

The first live pair timed out on Docker startup. Verified that one container had never started, finished it manually with the original local snapshot and released both. Increased the Docker launch budget from 30 to 90 seconds and adjusted client deadlines. The next real rootless run read IANA and Python.org. Both containers overlapped, both finished after the Swift process exited and both drafts recovered the correct evidence. Five loopback checks, scripts/test.sh and strict formatting passed. This verifies local static Chromium recovery. Hosted execution, phone pairing, interactive control and remote isolation remain unverified. No Mac run.

## Review a browser page before attaching

A finished JSON snapshot from Files now opens in a separate review sheet. Later keeps one local preview per channel. It stays out of unrelated sends and independent reviews. A pending page cannot displace another attachment or a reserved job. The same review handles validated results from the local developer transport with exact account, channel, job and content checks. The app has no active remote transport.

Revisited the saved simulator captures 04, 06 and 07. Keep the shortcut out of the composer during typing and make it available through the existing + menu. Linux scripts/test.sh, strict formatting and five loopback tests passed. The Swift importer read both real Chromium results from the paired run, 776 characters from IANA and 6,495 from Python.org. Native sheet layout and VoiceOver remain on the [combined checklist](device-checks.md#review-a-saved-page). No hosted Mac run.

## Return to a page from Channels

A globe beside a channel opens its pending review. Channel search continues to match names only. The destination rechecks the exact preview, owner and channel after the sheet closes. Switching to the page never attaches or sends it. Check the globe alongside unread and blocked states with VoiceOver and large text during the next combined native review. The [portable workflow](https://github.com/nrempel/blot/actions/runs/52993538586) passed while the Linux workspace was offline.

## Channel files

Browse previous attachments under the channel title. Group matching inputs from parallel workers in one assignment. Search labels, source addresses, page titles and requests locally. Preview the saved text and attach it explicitly to a new draft without rereading the original file. Reject missing source turns, changed content, occupied drafts and other channels.

The portable workflow covers reuse, restoration and stale selections. Check native navigation, large text, VoiceOver and draft preservation with a PDF, a text attachment and a browser page during the combined visual review. After reconnection, local scripts/test.sh and strict Swift formatting passed.

## Choosing one worker during concurrent work

Revisited the saved simulator captures 01, 02 and 09. Replace the short action labels with a native task list showing the full assignment, distinct task numbers, latest correction and file or repository. Keep a separate new-question action. A worker with a parked reply cannot receive a replacement draft from the chooser. Named channel commands such as “stop the review” require selection even with one remaining task. The app still uses a narrow set of local English cues.

Linux scripts/test.sh, strict Swift formatting and project checks passed. Covered identical worker names, long shared prompts, latest instructions, sources, a single remaining task, longer sentences, concurrent replies and stale delivery. The [native picker checks](device-checks.md#choose-between-similar-tasks) remain queued, including the transition to saved material review. No hosted Mac run.

## Correct a comparison with selected evidence

A reply to a comparison can include any available original excerpts after explicit selection. The switches start off. Numbering remains tied to the original request. Unavailable answers remain visible by number, and a changed selected excerpt or grant invalidates the send. The confirmation lives in memory for that request. Retrying the original comparison still requires selecting every original excerpt. Previous responses can contain quotations.

Linux scripts/test.sh, strict formatting and project checks passed. The controlled inference check inspected the request for Answer 2 alone after Answer 1 became unavailable. It covered cancellation, revoked access, preserved drafts, no channel names, relaunch and a subsequent reply with no excerpts. Live model interpretation and [native review](device-checks.md#reply-to-a-comparison) remain unverified. No hosted simulator run.

## Recover access with a fresh sign-in

Rechecked OpenAI’s sign-in, session, token, error and inference references linked in [provider compatibility](providers.md). An unconfirmed access rejection can leave the saved account unable to load its models. Offer an explicit sign-in for that account alongside the existing catalog check. On successful authorization, require a usable catalog before clearing the access pause. Preserve other pauses and drafts. No automatic sign-in loop or task replay.

Linux scripts/test.sh, strict Swift formatting and project checks passed. Controlled tests covered a denied catalog, subsequent success, identity without plan consent, preserved limits, persistence and no repeated inference. Interactive verification remains outstanding.

## Private verification of cited web search

Rechecked the [plan and tool documentation](providers.md). The private simulator launcher now accepts an explicit web search flag. Review one question, account and model. The request excludes channel context and asks OpenAI for web search. Require a completed search action and usable inline links before saving. Keep URLs in plain copies, exclude the turn from automatic context and require fresh consent for another search.

Linux scripts/test.sh and strict formatting passed. Controlled responses exercised Unicode, invalid links, oversized answers, rejected requests, saved results and follow-up isolation. The new SwiftUI path, live entitlement, source fidelity and provider citation offsets remain unverified. Keep this off on phones. See [private checks](device-checks.md).

## Real login prompt reached on a signed-out simulator

[Release check 52995136114](https://github.com/nrempel/blot/actions/runs/52995136114) at 2c284cf on Xcode 26.6 restored the draft, loaded Safari through a redirect and recognized the OpenAI login page. The test found and tapped a native close control, then failed at BlotUITests.swift line 384 waiting for the sign-in button to become hittable. The run did not establish whether Safari called its delegate or whether SwiftUI finished closing the sheet. No screenshots, credentials, plan grant or inference.

Safari cancellation now releases the busy state immediately on Done. Swipe dismissal still cancels, and an accepted callback retains priority. Keep the native check strict and distinguish a missing button from one still covered. A simulator-only flag records whether the delegate fired. Verify dismissal and a second sign-in attempt in the next private session. Reaching the prompt alone does not justify another hosted run. The remaining high-value proof is an interactive plan grant, account catalog and streamed answer, then a cited investigation.

Strict Swift formatting and Linux scripts/test.sh passed, including immediate cancellation, swipe dismissal, stale events and both exchange completion orders. The updated UI has not run in Simulator.

## Browser delegation in the private simulator

Moved the one-page transport from the Swift test executable into the shared client. The [dedicated simulator launcher](../Host/README.md#delegate-from-a-private-iphone-simulator) gives Blot a ten-minute capability for one job. Review the public page and destination channel before starting. Check the same receipt or ask the host to stop. Reconnecting removes permission to submit. The existing local preview still requires explicit attachment. Physical phones have no localhost browser transport.

The initial paired run fetched both pages. Both containers overlapped and exited successfully but the Swift process lost its acknowledgement. Inspected the original IDs and released both after receipt validation. Isolated the browser timeout from the normal provider connection and changed the live check to reconcile both saved IDs after a missed acknowledgement. Linux scripts/test.sh, formatting, six transport checks and the private handoff test passed. The launcher test substitutes the simulator commands. Mac Docker, the actual simulator UI, physical pairing and hosted execution remain unverified.

The repeat live check with the shared Swift client confirmed both starts. Two independent rootless Chromium containers overlapped and both finished after Swift exited. Fresh sessions recovered each result. After releasing the containers, late stop preserved each receipt and offline attachment in reverse order preserved both channel drafts without a message. This proves the transport against the Linux host. It does not prove a general-purpose VM, open web navigation or interactive takeover.

## Return to a report from a scheduled reminder

A scheduled tap on a finished assignment now offers a local preview and editable instructions including the corrections to the chosen thread. Only an empty composer can receive the new draft. Files, previous answer selections, independent review, search access and tool permissions stay behind. A worker completion alert never triggers this flow, even if its attempt identifier is missing. Connected public GitHub reports can reopen the date review at the first uncovered period. No timer starts a read or model request.

A continuing public read can now save a local record under the channel title. A full response with no unseen commit IDs advances the next review without an OpenAI request. Failed and partial checks preserve the prior boundary. Records retain only the repository, dates, outcome and local ID. See [privacy](privacy.md) and [device checks](device-checks.md).

Linux scripts/test.sh and strict formatting passed. Covered edited instructions, occupied drafts, stale revisions, account changes, disconnect, hidden evidence, unknown commits, failed and partial reads, boundary duplicates and persistence through relaunch. A live anonymous nrempel/blot read returned 40 commits with partial coverage and checked the first commit’s associated pull requests. Empty and failed reads were controlled tests. The new reminder and check views still need native verification. No hosted Mac job or tour was started.

## Native build and public MCP verification

[Native checks 53000015875](https://github.com/nrempel/blot/actions/runs/53000015875) at 88a1bba passed the Xcode app and UI test build plus macOS portable and PDFKit checks. No simulator, screenshots, credentials or distribution. This covers compilation of the browser control, cancellation change, reminder return flow and web search preview. Real sign-in after dismissal and the new interfaces remain interactive checks.

Verified the [OpenAI Docs endpoint](providers.md#public-openai-docs), MCP handshake, tools listing, search and page fetch. The first live Swift check rejected the 2.3 MB streaming reference. With the response limit moved to 4 MiB the same query returned ten distinct pages and a correctly flagged partial excerpt of 8,000 bytes. The picker requires separate search, page selection and attachment. It uses no ChatGPT account. The source and excerpt stay visible in history after sending.

Linux scripts/test.sh, strict formatting and .build/check --live-docs passed. Controlled tests cover pagination, repeated cursors, missing tools, mismatched IDs, credentials in links, redirects, session replies, oversized responses, tool errors and archive round trips. The picker and iOS byte reader were added after the native build. Include them in the next batched review. Private connectors, general MCP discovery and live model synthesis remain unverified.

## Sign in to a remote MCP server from the phone

Channel details now has **Connections · Remote servers**. A person adds an HTTPS MCP server, reviews a consent card and signs in through the system sheet, with no Blot server and no secret. `Blot/ConnectorAuth.swift` implements [MCP authorization revision 2026-07-28](https://modelcontextprotocol.io/specification/2026-07-28/basic/authorization): protected resource and authorization server discovery, a Client ID Metadata Document or Dynamic Client Registration, PKCE S256, resource indicators, state and issuer checks, shared refresh with rotation and revocation on disconnect. Tokens sit in one Keychain item per server and account. Only tools annotated read-only or marked by the person are callable, and the model is not offered them yet. See the [provider notes](providers.md#remote-mcp-servers-with-sign-in).

Verified on macOS: `scripts/test.sh` with stub authorization and resource servers in `Tests/OAuthChecks.swift`, strict lint and an unsigned `build-for-testing`. The stubs cover the discovery chain, registration, PKCE, state and issuer mismatch, a token for another audience, rotation, twelve concurrent refreshes, a revoked grant asking for sign-in, two accounts and disconnect clearing the store.

Discovery alone, with no credentials or registration, also completed against the real Linear, Notion and Sentry servers.

After an independent security review, sign-in now: never requests a write or unclassifiable scope without a plain warning and a separate confirmation; requires the resource to equal the endpoint; binds reconnect to the same issuer and resource; revokes and discards a grant wider than requested; uses each attempt once; revokes tokens from a cancelled, unsaved or raced sign-in; refuses private and local hosts by name and by resolved address; parses `WWW-Authenticate` properly; keeps tokens out of view state; and gives each account its own tool namespace with marks bound to a schema fingerprint. Each finding has a stub test in `Tests/OAuthChecks.swift`. The resolved-address check uses Darwin name resolution and connection metrics and is unverified on a device.

Unverified: registration, sign-in and tokens with any real authorization server, the sign-in sheet, the Keychain store and the new screens on an iPhone or Simulator. The Client ID Metadata Document is not hosted, so that path is off. Visual checks to add: the consent card and the server screen at large Dynamic Type and in dark mode.

## Read-only MCP client and curated directory

Added `Blot/Connector.swift`: a Streamable HTTP MCP client behind a `ToolServer` protocol, allowlist permission filtering, bounded and labelled untrusted output, public-client authorization hooks and a curated directory that is off by default and invisible to ordinary chat. See the [provider notes](providers.md#connector-client-and-directory). Nothing in the app calls it yet, so there is no interface change and no visual check.

Local scripts/test.sh, strict Swift lint and parsing passed on Linux. A stub MCP server covered discovery across pages, write and duplicate tools, lying annotations, poisoned descriptions, argument validation, hostile and oversized output, secret redaction, session expiry, disconnect during a read, redirects, rate limits, refused and renewed tokens and two accounts. `.build/check --live-connector` discovered both OpenAI Docs tools and completed one anonymous search.

Unverified: the Xcode build with this file, any authenticated server, a real OAuth grant, refresh and revocation, and Keychain storage. GitHub, a Connections screen, saved settings and model-initiated calls are not wired.

## Microsoft 365 calendar and mail, read-only

Phase 1 of the [connector plan](connectors-plan.md). `Blot/Microsoft.swift` adds public-client sign-in with PKCE, per-account token storage and renewal, and three Graph reads behind the existing `Connector` and `ConnectorEvidence`. `Blot/MicrosoftDevice.swift` adds the Keychain vault, the system sign-in sheet, a **Connections · Microsoft 365** section in channel settings and an inline offer when a draft asks about Outlook mail or calendar. A channel reads only the account chosen for it. The client ID comes from `BLOT_MS_CLIENT_ID`, empty by default, so a fresh build shows **Not configured in this build**. See the [provider notes](providers.md#microsoft-365-calendar-and-mail).

Local scripts/test.sh, strict Swift lint and parsing passed on Linux. An in-process test server covered PKCE and state, forged and duplicate callbacks, a swapped verifier and nonce, two accounts, wrong-account reconnect, expiry with shared renewal and rotation, `invalid_grant`, throttled renewal, 401, 403, 404, 429 with `Retry-After`, the two-page cap, partial against empty, a next-page link leaving Graph, hostile mail text, rejected arguments, a failed Keychain write, disconnect during a read and a sign-in finishing after disconnect. A worker check covered the model round trip, per-channel binding, receipts and that no token or code reaches a request, the archive or a receipt.

Unverified: a real Entra registration, Microsoft’s sign-in sheet and consent, Keychain storage on a device, any live Graph read and the new screens at large type, in dark mode and with VoiceOver. Visual checks to batch: the settings section in all four states, the consent sheet, the inline offer above the keyboard and the disconnect dialog.

## Google Calendar, read-only (in progress)

Phase 2 of the [connector plan](connectors-plan.md), built on the Microsoft 365 work. `Blot/Google.swift` adds Google’s installed-app sign-in with PKCE and no client secret, per-account token storage, renewal and revocation, and two reads through Google’s Calendar MCP server behind the existing `Connector` and `ConnectorEvidence`. `Blot/GoogleDevice.swift` adds the Keychain vault, a **Connections · Google Calendar** section in channel settings, a consent sheet and an inline offer when a draft asks about a Google calendar. A channel reads only the account chosen for it, and a channel bound to both providers offers both sets of reads. The client ID comes from `BLOT_GOOGLE_CLIENT_ID`, empty by default, so a fresh build shows **Not configured in this build**. See the [provider notes](providers.md#google-calendar).

Checked against Google’s current documentation: the authorization, token and revocation endpoints, PKCE for iOS clients without a secret, the reversed-client-ID redirect, `calendar.readonly` as an accepted scope of the Calendar MCP server and a sensitive (not restricted) scope, the `/mcp/v1self` endpoint, the agent-client setting, and Testing-mode limits (100 test users, 7-day refresh tokens). Without credentials, the live server answered `initialize` and `tools/list` and refused `tools/call` with a bearer challenge; its `list_events` and `search_events` are marked read-only.

Local scripts/test.sh, strict Swift lint and parsing passed on Linux. An in-process test server covered empty and malformed client IDs, PKCE and state, forged, repeated and refused callbacks, a declined calendar permission, two accounts, workspace isolation, wrong-account reconnect, shared renewal, `invalid_grant`, throttled renewal, a failed Keychain write, revocation and unconfirmed revocation, local-day ranges across a clock change with an explicit time zone, the two-page cap, partial against empty, repeated and invalid page tokens, 401, 403, 429 and a failed later page, hostile event text, foreign links, rejected arguments, write tools never offered or called, a read Google relabels as writing, and unbinding during a read. A worker check covered the model round trip with both providers bound, receipts, disconnect mid-read and that no token or code reaches a request, the archive or a receipt.

Unverified: everything against real Google. No Google Cloud client was created, so Google’s sign-in sheet, the redirect, token issuance for the MCP endpoint with this scope, live result shapes, any approval Google may ask for, revocation, Keychain storage on a device and a live read are untested. Also unverified: the new screens at large type, in dark mode and with VoiceOver. Visual checks to batch: the settings section in its states, the consent sheet, the inline offer above the keyboard (alone and with the Microsoft offer) and the disconnect dialog.

## Gmail for self-builders, read-only (in progress)

**Real Gmail sign-in is unverified.** No Google Cloud client was created and no real account signed in, so Google’s sign-in sheet, a token for the Gmail MCP server, the live result shapes and any live read on an iPhone remain unproven. The interface says so in the Gmail section footer.

Gmail shares the Google Calendar sign-in, Keychain storage and revocation, and is built only when `Config/Local.xcconfig` sets both the builder’s own `BLOT_GOOGLE_CLIENT_ID` and `BLOT_GOOGLE_GMAIL_ENABLED = YES`. Any other build has no Gmail section, offer, consent or tool and never requests `gmail.readonly`. Three reads go through Google’s Gmail MCP server: search with Gmail syntax, recent threads under a label, and one message as plain text. Each channel is bound to an account for Gmail apart from Calendar, after a consent screen naming the account, scope, what is sent to OpenAI and the purpose. Setup is in [docs/gmail.md](gmail.md).

Checked against Google’s current documentation on 2027-01-01: `gmail.readonly` is restricted; Personal mode is limited to the project’s creator and has no user cap, 7-day expiry or unverified-app screen; Testing allows 100 listed test users and ends each authorization after 7 days; the Gmail MCP server’s `/mcp/v1self` endpoint offers `search_threads` and `get_message` as read-only tools with the fields used here; AI agents must use the MCP servers from 2027-02-01.

Local scripts/test.sh, strict Swift lint and parsing passed on Linux. An in-process test server covered the build flag, a build without it never asking for Gmail, scopes per consent screen, an unticked Gmail permission, adding Calendar to a Gmail account without losing either, a narrower sign-in refused, the two-page cap, partial against empty, a throttled first and later page, repeated and invalid page tokens, label listing, rejected arguments, write tools never offered or called, a read Google relabels as writing, HTML stripping, a cut body, attachments counted and not named, hostile subjects and bodies, redacted tokens, foreign links, a mismatched message, an expired token renewed once, a revoked grant, two accounts without fallback, workspace isolation, disconnect with revocation and unconfirmed revocation, and the toolbox stopping once the channel is unbound.

Visual checks still to do on a Mac: the Gmail section, offer bar and consent sheet at phone size in light, dark and large type; that none of them appear without the flag.

## Curated remote MCP directory research

Added [docs/research/mcp-directory.md](research/mcp-directory.md) (linked from [docs/connectors-plan.md](connectors-plan.md)) evaluating 24 official first-party remote Streamable HTTP MCP servers and summarizing the MCP `2026-07-28` authorization specification for an iOS public client, including Client ID Metadata Documents (CIMD) hosting on GitHub Pages, RFC 8707 resource indicators, and RFC 9207 issuer validation. Docs only; no code or connector was enabled.

Verified against primary vendor documentation and unauthenticated RFC 9728 / RFC 8414 metadata probes on 2027-01-01. Recommended first 10 entries: Microsoft Learn, Cloudflare Docs (anonymous Wave 1); Linear (`/readonly`), Notion, Vercel, Sentry, PostHog (CIMD public-client Wave 2); Atlassian Rovo, Google Calendar, and GitHub (`/x/repos/readonly` via Device Flow) (Wave 3). Slack, Asana V2, HubSpot, and Box require confidential client secrets (`none` omitted) and Figma restricts access to catalog-allowlisted clients.

Still unverified: every authenticated OAuth handshake, `ASWebAuthenticationSession` redirect handling, CIMD custom-domain trust acceptance, token refresh/revocation, and authenticated tool discovery on a physical iPhone.

## Delivery confirmation while steering

Checked OpenAI’s [Responses event reference](https://developers.openai.com/api/reference/resources/responses/streaming-events). A response start or in-progress event with an ID, a visible delta or validated completion confirms that OpenAI started responding. Save the local observation time once per attempt without storing the provider ID. Show a confirmed start separately from completion, usage and the success of any later device clock request. Revision and retry begin without that confirmation. A retry preserves it alongside the previous attempt.

The new controlled stream check ran the production request builder, grant checks and Responses parser through two concurrent tasks. Redirected the first after partial text, delivered stale output, finished the sibling, interrupted the replacement before its first word and reopened the archive. Verified the other channel’s draft and both outcomes. Linux scripts/test.sh passed. The test supplied the lines at the HTTP boundary without an account. This does not verify live inference.

## Reading while answers arrive

Reviewed the existing dark worker thread and keyboard captures alongside the light channel opening and brief. They show short answers and static content. They cannot establish scroll behavior during delivery. The previous lazy row appearance signal could hide Jump to latest while the end was still offscreen. Use SwiftUI [scroll geometry](https://developer.apple.com/documentation/swiftui/view/onscrollgeometrychange%28for%3Aof%3Aaction%3A%29) and [scroll phase](https://developer.apple.com/documentation/swiftui/view/onscrollphasechange%28_%3A%29) in both the thread and the parent. Keep the bottom padding inside the final scroll target. Suppress automatic following during interaction, while reading history, on assignment changes and with VoiceOver. The jump button respects Reduce Motion. A newly submitted request scrolls into view even after a review sheet closed the keyboard.

See [foreground checks](device-checks.md#foreground-work) for the remaining native interaction and accessibility review. No hosted tour was started.

Linux scripts/test.sh, Swift parsing and strict lint passed. The portable viewport tests cover output growth, final text, reading above the end, active scrolling, accessibility and assignment changes.

## Share from another app

Added an embedded Share extension and local channel review. Apple’s [extension guidance](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionScenarios.html) supports an App Group for the handoff. The extension completes back to the source app. Blot offers review on the next foreground, keeping destination selection inside the workspace. Draft insertion checkpoints the receipt and attachment together. A link is evidence of the address alone. No worker starts.

Pending [signed review](device-checks.md#share-from-another-app) includes real Safari and Notes representations, App Group provisioning, protection while locked, account switching, accessibility and long previews. Batch visual review with the next device pass. No screenshot tour.

Linux scripts/test.sh passed, including real directory handoff, cross-workspace and draft rejection, archive reload, interrupted cleanup, expiry and target membership.

At 6b60930 the [Xcode 26.6 build and macOS checks](https://github.com/nrempel/blot/actions/runs/53003268509) and [Linux checks](https://github.com/nrempel/blot/actions/runs/53003253233) passed. This includes building the app, extension and UI tests for a generic iPhone Simulator, plus running PDFKit checks. No UI tests executed. Followed up with checks for the extension activation rules and App Group entitlement, and replaced a directory enumerator flagged by Swift concurrency diagnostics in the archive privacy test.

## Browser evidence you can inspect

The local Chromium worker captures its first viewport after extracting the text. The host validates the bounded PNG envelope and Swift checks timing and dimensions. Apple platforms also decode the frame with ImageIO. Older text-only receipts still work. Review the image inline or at full size. Only source details and text enter model context. No control or sign-in is implied.

Built the image using the cached Playwright 1.62.0 wheels offline after the Docker build could not verify the Python package server certificate. Inspected real IANA and Python.org images. IANA’s article was legible. Python.org showed a script-free fallback with navigation, illustrating why the preview needs to distinguish this offline rendering from a live site. Both receipts imported through Swift. One CLI worker finished before the other submission client exited, so the strict continuation check failed. Released both workers and moved the timing assertion after cleanup.

Linux scripts/test.sh, strict Swift lint, local transport and simulator launcher checks passed. Native follow-up includes image sizing in the review sheet and assignment, VoiceOver reading order, large text, and full-size scrolling. No hosted tour.

A separate run of Host/live_client.py --pair confirmed two overlapping containers and both finishing after the Swift client exited. New clients retrieved the same receipts with fresh grants. Each image was present in the local archive. Both containers were released and the evidence attached offline in reverse order with separate drafts intact. This exercises the Swift store on Linux, without an iPhone or hosted computer service.

## Correct a task while its answer is still arriving

The saved-material review now notices when the target finishes. It offers **Include newer text** for that answer alone. Each update freezes the visible prefix, capped at 6,000 characters, and invalidates the previous send confirmation. The reviewed channel history, brief, model, source attachments and selected quotations keep their existing boundaries. Subsequent output stays in local history unless explicitly included. Sending after completion starts a new response and keeps the original in its thread.

Linux scripts/test.sh and strict Swift lint passed. A controlled transport check started with an empty answer, refreshed twice, rejected stale confirmations and another generation, and inspected the request. Unselected notes, a late sibling result and text after the last refresh stayed out. Reload restored the original answer and unrelated draft. The [device review](device-checks.md#foreground-work) still needs a live eligible account, VoiceOver and Dynamic Type. No hosted tour.

## Catch Up across channels

The Channels list offers Catch Up when other channels have outstanding finished answers with result selection enabled. Muted and archived channels stay out. Needs you stays separate. Open the original thread or choose up to four numbered answers and prepare an editable draft in the first channel. Preparation leaves the source decisions, updates and other drafts alone. No request runs until send.

Linux scripts/test.sh and strict lint passed. The checks cover private channels, partial and blocked work, stale selections, revoked grants, ordering, relaunch, occupied drafts and the contents of the model input. The [device checklist](device-checks.md#catch-up) covers navigation, accessibility and live work. No tour.

At 0ab3ea0 the [Xcode 26.6 build and Mac tests](https://github.com/nrempel/blot/actions/runs/53006916145) and [Linux checks](https://github.com/nrempel/blot/actions/runs/53006917251) passed. This compiled browser images, reply refresh and Catch Up together. Xcode reported an exit-code-zero copy diagnostic for the UI test runner’s XCTAutomationSupport.framework. No simulator ran. Reviewed the prior Channels and Earlier answers images for layout context only. The new screens still need interaction and visual review.

Live Swift checks returned ten distinct OpenAI documentation pages and an 8,000-byte partial excerpt. The public GitHub check returned 40 commits with incomplete coverage and verified the association with merged swiftlang/swift #95757. No private grants were involved.

## Private sign-in verification

Added [optional local observation](device-checks.md#observe-a-private-session) to the private Mac launcher. This observes a single simulator process and never types into the browser or sends a model request. Each marker is an empty file with a fixed name in a launch-specific directory. The launcher reads only presence and removes markers on exit. Callback, identity-only consent, stored plan grant, usable model list, streamed text, completed answer, a completed clock exchange, renewal and confirmed revocation have distinct checks. Both private launchers now use the built app’s bundle identifier.

Linux scripts/test.sh, strict lint and the private browser launcher test passed. These cover marker isolation and cleanup, custom bundle identifiers and offline protocol scenarios. No real plan authorization, model usage or revocation is claimed. The interactive observer still needs a private Mac and an eligible account.

## Signed-out Safari retest

[Run 53007652700](https://github.com/nrempel/blot/actions/runs/53007652700) at 1de32b2 on Xcode 26.6 reached the UI test more than 12 minutes into the 14-minute job. It restored the draft and presented the browser. Safari reported a successful initial load. The timeout cut off the test before it recorded prompt recognition or dismissal. This result is inconclusive. No credentials, model request or uploaded screenshots.

Keep the 14-minute budget and strict prompt, draft and dismissal criteria. The next manual check uses the Release conditions with incremental Swift compilation, optimization disabled and DWARF without dSYM generation. Only the hosted signed-out test changes. The speedup and native cancellation still need verification. No immediate rerun.

## Review a follow-up in Calendar

Future follow-ups can open Apple’s [EventKitUI editor](https://developer.apple.com/videos/play/wwdc2023/10052/) with the item title, due time and a suggested 30-minute duration. The person chooses the calendar and reviews edits in the system UI. No new permission request, direct write tool, automatic action or model request. Calendar imports stay separate. The app keeps a local receipt before presentation, distinguishes an editor save from manual confirmation and suppresses another handoff until an uncertain outcome is checked. No event identifier or user edits are read back.

Linux scripts/test.sh, project checks and strict Swift lint passed. Tests cover canceled and interrupted handoffs, stale items and callbacks, relaunch, unchanged model context, manual resolution and edits after a confirmed save. [Native editor checks](device-checks.md#review-in-calendar) remain pending with the private session observer in the next combined Xcode pass. No hosted runner or screenshot tour for this change.

## One open response during an app switch

Added a [private continuation check](device-checks.md#finish-one-open-response) using UIKit’s discretionary execution extension. Behind the explicit launch flag, one worker thread can ask for time to finish receiving an existing response. The request has already reached OpenAI. No Responses background field, new provider request, device tool or automatic retry is authorized. The other workers still pause. Permission ends on return, stop, replacement, interruption or expiry. An active extension ends if protected data is about to become unavailable. Default releases still pause on background.

Linux scripts/test.sh and strict lint passed. Controlled event streams exercise denied time, completion, an interrupted sibling, stale expiration, cancellation, a valid clock request refused while away, archive restoration and a revised attempt. Real scheduling and protected-data behavior on iPhone remain open. No time guarantee or remote execution claim.

At 4a21d02 the [Xcode 26.6 build and Mac tests](https://github.com/nrempel/blot/actions/runs/53011426831) and [Linux checks](https://github.com/nrempel/blot/actions/runs/53011427777) passed. Compiled the Calendar editor, simulator observer and UIKit execution extension together. Repeated the local Swift checks three times. No simulator was launched. Xcode again logged an exit-code-zero copy diagnostic and warned about EventKitUI’s nonisolated delegate. The follow-up moves only the outcome to the main actor. Swift parsing, lint and a strict Swift 6 type check against a stand-in nonisolated protocol passed. Confirm the warning is gone against the actual SDK in the next native batch.

## Bring an article to an unfinished question

Safari can offer an optional article excerpt through [Apple’s Share preprocessing interface](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/ExtensionScenarios.html). The default is the full link. Opting in shows bounded prose and a query-free, fragment-free address together. Blot labels this partial, untrusted evidence. Review now accepts ordinary unfinished questions and checks the draft again before attaching. No automatic send or page fetch. [Privacy details](privacy.md) cover local preprocessing and residual risks.

Linux scripts/test.sh and strict Swift lint passed, including resource membership, bounds, URL sanitization, stale draft refusal and relaunch with both the question and excerpt. The optional python3 Tests/article.py check passed with Playwright and Chromium on intercepted local HTML. It covers hidden text, forms, editable blocks, multiple articles, oversized text and HTTP. The actual Safari provider representations, signed App Group handoff, accessibility and native build remain for the [combined device check](device-checks.md#share-from-another-app). No hosted Mac run or screenshot tour.

## Recover browser results across channels

The private simulator flow now follows the reserved job while active, including after reopening with a fresh grant while another channel is selected. It checks only the approved ID and page. Each pass backs off and stops after nine reads or the first error. It never resubmits a job, repeats a stop, attaches a page or sends a message. A terminal failure stays with its channel. An unconfirmed stop is recorded before dispatch and clears when the host confirms an outcome.

The [local paired check](../Host/README.md#test-swift-recovery-on-the-same-machine) ran against the real IANA and Python.org pages in separate rootless Docker containers. Both containers overlapped and both finished after the submitting Swift process exited. A fresh Swift process followed the two jobs concurrently and saved the returned evidence. Both browsers were released. Offline review in reverse order preserved the original drafts. No provider login, model request or interactive browser was involved. This verifies the Linux Swift client and local host. Private simulator presentation, foreground transitions and signed iPhone pairing remain unverified. No screenshot tour.

After adding durable stop tracking, scripts/test.sh, strict Swift lint, seven localhost transport checks and the simulator handoff test passed. The lost-stop test restarted the client after a failed response, verified the pending marker offline and recovered a completed result with one status read and no duplicate command.

## Read public changes while the conversation stays open

Choose **Check in channel** from a fresh public GitHub review to leave the sheet and continue writing or switch channels. The iPhone records the exact project, window and check ID first. A complete commit list permits up to five sequential [public association reads](https://docs.github.com/en/rest/commits/commits#list-pull-requests-associated-with-a-commit). An incomplete commit read skips the batch. A failed lookup ends the batch and preserves earlier evidence. Interrupted reads never resume automatically. Stop, discard, disconnection and clearing a channel cancel remaining work. Review remains separate from attachment and sending. The worker sees which selected rows have unchecked pull requests.

Portable checks cover a second draft, unrelated send, relaunch, failure versus empty data, the lookup cap, a rate limit during the batch, interruption while reading linked pull requests and disconnect. A live anonymous week-long read of nrempel/blot reached the 40-commit cap. Blot correctly returned partial coverage without issuing association requests. A separate request confirmed merged swiftlang/swift #95757. [Native interaction checks](device-checks.md#public-read-across-a-channel-switch) remain pending. No signed ChatGPT session or private repository access was used.

The two-hour live check then recovered 19 commits and completed five association reads after a channel switch. A new Swift store restored the evidence and revised question. An unrelated submission omitted the pending evidence. Strict lint and the local suite passed.

At e0edbec the [Xcode 26.6 build and macOS checks](https://github.com/nrempel/blot/actions/runs/53014635122) and [Linux CI](https://github.com/nrempel/blot/actions/runs/53014636395) passed. This batch compiled the Calendar delegate fix, Safari article extension, browser recovery and public channel investigation. The earlier delegate warning was absent. Rechecked the existing GitHub review captures for the space above the keyboard and beneath the date picker. They predate the new controls. Check wrapping, the status row, Stop and the lookup count at large text sizes during the next combined visual review. No simulator launch or new screenshots.

## Plan the next day across channels

Added **Plan my day** inside Channels → Needs you for two or more eligible follow-ups. The list groups overdue items and the next 24 hours. It compares actual minutes on this iPhone to flag simultaneous deadlines without assuming event durations. No preselection, new Calendar read or model call. Archived and muted channels stay out. Choose two to eight items, inspect the dated attachment and copy it to the first channel’s empty draft. This deliberate copy works independently of automatic brief sharing. Sources stay untouched. The attachment includes quoted titles, source types, dates and time zone information. Channel names, identifiers and original conversations stay out. Changes to originals do not update the copy.

[Device review](device-checks.md#plan-my-day) is queued for the next combined native pass. Check long titles and destination names, VoiceOver, selection feedback, the repeated hour at a clock change, dark mode and scroll position after review. No hosted Mac run or screenshot tour for this change.

Linux scripts/test.sh and strict Swift lint passed. Tests cover muted and archived channels, changed selections, account changes, a full destination draft, quoted text, the eight-item cap, simultaneous deadlines, both 1 AM offsets at the New York fall transition, relaunch and the outgoing evidence text.

## Signed identity through the offline sign-in journey

Rechecked [OpenAI sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) and [plan limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations). Live public discovery matched the issuer, authorization, token, revocation and key URLs. All three published keys reported RSA, RS256 and signature use. The shared verifier now handles a single client audience encoded either as a string or an array and checks the authorized party when supplied.

The offline consent journey now signs temporary test ID tokens for each attempt and passes them through the shared verifier before saving the simulated session. Linux uses the system OpenSSL command for the signature operation. Apple builds retain Security.framework. Signed negative cases exercise issuer, audience, authorized party, nonce, expiration, empty subject and a modified payload. The test-only issuer uses a private temporary directory and no saved or real account. The restricted Linux shell blocked Swift’s subprocess monitor. The test script now diagnoses the missing local socket permission up front. Local signed-token checks and the browser transport suite passed with that permission.

Apple signature verification remains queued for the next combined native pass. This work does not establish a live user grant, Keychain rotation or physical iPhone callback. No hosted Mac job, simulator or screenshot tour ran.

## Inspectable arithmetic in any channel

Added a bounded decimal calculator to the same OpenAI function namespace as the clock. A worker can ask once per turn. The phone checks the foreground session and saves the equation before any follow-up. A thread shows the operands chosen by the model, the result, rounding and whether the answer came back. Older clock readings remain readable.

The local suite passed all six operations, malformed arguments, tiny and repeating quotients, legacy decoding and a controlled two-request stream through Store. The second request carried the saved equation and offered no more tools. Reloading before the second answer showed an unconfirmed result. Strict formatting and project checks passed. The eligible-plan check in [device checks](device-checks.md) still needs live verification.

## Narrow a public investigation by title

**Select by title** matches a literal phrase against sanitized commit titles and loaded pull request titles. It previews how many commits match. Applying it keeps all rows visible for manual corrections and marks any subset partial on attachment. Attach is hidden while choosing a phrase. No search term is sent to a service.

The offline suite, formatting and project checks passed. A fresh public channel check recovered 20 commits and five successful association reads after switching channels and reopening local state. The new UI test exercises attachment and reopening of a one-commit subset. Its simulator run and a large-type review are pending. The combined native build already underway predates this change.

## Combined Apple verification

[Xcode 26.6 at 3c31633](https://github.com/nrempel/blot/actions/runs/53018164677) built the app and UI tests for a generic simulator destination. The Mac log confirms disposable signed identity, issuer, audience, nonce, expiry and signature checks passed, along with PDFKit extraction and the calculator stream. No simulator was booted or screenshots taken. This leaves interactive ChatGPT authorization and plan use unverified. [Linux checks at 10839e4](https://github.com/nrempel/blot/actions/runs/53018652743) passed for the later title selector.

## Private computer pairing in development

A Debug iPhone with an explicit launch argument can request a ten-minute grant from a user-owned host. [Setup and limits](../Host/README.md#pair-a-debug-iphone-over-private-https) cover trusted HTTPS on private Tailscale, certificate transparency and release gating. Pairing alone starts nothing. Review the computer, page and destination in the channel. The saved job binds its ID to that computer, page, channel and workspace. A recovery invitation cannot start another job.

The Swift suite passed grant parsing, host binding, expiry, recovery-only restrictions and local persistence checks. A localhost test with a disposable certificate exercised code exhaustion, replay, origin and host checks. The live variant started a real rootless Chromium job on IANA’s Example Domains page, closed the listener and recovered the same ID, text and viewport over a fresh TLS connection. Loopback process and simulator launcher regressions passed. No real tailnet, signed phone, ChatGPT plan or live takeover was exercised. This remains a developer experiment restricted to three public pages.

## Confirmed recovery with the private HTTPS invitation format

[Xcode 26.6](https://github.com/nrempel/blot/actions/runs/53019642940) compiled the app and UI test targets at e74146d, including pairing and title selection. Mac checks and [Linux CI](https://github.com/nrempel/blot/actions/runs/53019634213) passed. No simulator or screenshot tour ran.

Extended the Linux live check to pass the exact HTTPS response bodies through private pipes. Three Swift processes saved the job before submission, recovered the real IANA page after listener replacement and attached it offline. The draft survived, no message was sent and neither grant secret appeared in the archive. The TLS client was Python with a temporary test CA. URLSession over a real tailnet and physical iPhone UI review remain open.

## One reference article chosen from a channel

The private browser developer flow now supports a one-article English Wikipedia invitation. The phone can select a title or direct link locally. Starting a read requires review of the exact HTTPS address. The serial listener binds the first valid address before submission and rejects a different page after a lost acknowledgement. Exact article links also work in the CLI, simulator launcher and snapshot importer. See [article selection](../Host/README.md#choose-one-article-on-the-phone) for title limits.

The full offline suite, strict formatting, project checks, seven loopback tests, simulator launcher and private TLS tests passed. A live rootless Chromium run recovered the **Design thinking** article, checked its text and viewport presence, and attached the saved evidence offline through three Swift processes. HTTPS used a local test certificate and Python transport. The new SwiftUI picker awaits a combined native build and device review. No unrestricted browsing, hosted compute or model access was added.

## Opt-in return checks

After a complete public repository review, the channel can check again on the next foreground visit. The permission is scoped to the workspace and source. Blot saves the attempt before the request, caps checks to once per 24 hours while enabled, requests commits only and leaves the composer alone. Complete reads with no unseen commit IDs quietly advance the existing review interval. Failed and partial reads leave that interval open. Disabling cancels an active automatic check. Disconnect or archive removes the permission.

The portable suite covered opting in, ignoring a foreign owner, archive and background suppression, restart, known boundary commits, failure and missed coverage, disabling and disconnect. A live public GitHub read from a test checkpoint returned 11 commits in the original channel after switching away, without automatic attachment, pull request lookup or send. The manual path recovered 21 commits and five associations. Strict formatting and project checks passed. Foreground transitions and permission layout still need native interaction checks. No unattended execution is implied.

## Read a finished answer aloud

A speaker beside a finished answer opens a foreground player. It uses Apple's [AVSpeechSynthesizer](https://developer.apple.com/documentation/avfaudio/avspeechsynthesizer/) with a language hint from the answer. No microphone, personal voice permission or extra model call. The sheet offers pause, resume, word progress and replay. Playback is tied to one channel, worker and generation. Leaving the app, dismissing, an interruption or losing an output device asks the synthesizer to stop.

The full local suite, strict lint and project checks passed. Tests reject streaming or partial answers, edited text, replacement generations and another channel. [Audio and accessibility checks](device-checks.md#read-aloud) remain manual.

## Dictate into a draft on the iPhone

Read-aloud already existed, so this adds only dictation. It is off until someone reads the explanation and turns it on. Blot then asks only for the microphone. Apple's on-device `DictationTranscriber` has no server fallback, and the microphone button stays hidden for an unsupported language. Words follow the existing draft. Typing, sending, changing destination, leaving the app or playing an answer stops dictation. The voice conversation button is hidden while dictating. Both features share microphone access, language file installation and audio conversion in `Blot/SpeechInput.swift`. While dictating, the status replaces every other line above the composer, including the reply target.

Verified locally:

- `scripts/test.sh`, strict Swift lint on the changed files and the unsigned Simulator build passed. Portable tests cover opt-in, denied access and recovery, late and revised words, draft edits, destination changes before and during listening, interruption and a dictated “send” staying unsent.
- On an iPhone 17 Simulator (iOS 26.5), the microphone alert appeared only after opting in and was the only alert. Denying it kept the draft. The fictional `--dictation-tour` showed one line above the composer and restored the reply target afterward. It also passed at the largest text size in dark mode. The synthetic voice conversation test still passes with the shared code, but it never opens the microphone. Inspected the screenshots, including the microphone and waveform side by side at the largest text size.
- In a separate Mac app that had never been granted speech recognition, Apple's transcriber returned the right words from a synthesized audio file. The app did not use Blot's microphone code.

Apple's transcriber did not start in the Simulator: it offered no audio format, with speech recognition authorized or not. Blot showed its error and kept the draft.

Still unverified: all real microphone input on an iPhone, including starting with only the microphone allowed, audio conversion, recognition quality, the language download inside Blot, calls and headset changes, voice conversations through the shared microphone code, switching between the two, read-aloud volume after dictating, and VoiceOver. Use the [dictation device checks](device-checks.md#dictation). No hosted tour.

## Talk in the current channel

The composer waveform opens a foreground voice conversation using iOS 26 SpeechTranscriber and on-device playback. Transcribed words use the normal streamed ChatGPT plan request and stay with the text reply in that channel. Drafts are untouched. Speech or the Interrupt button stops playback and an in-flight reply, keeping the question and any partial text available to follow-ups when Recent context is enabled. Approvals still require an on-screen tap.

Apple’s [play-and-record documentation](https://developer.apple.com/documentation/avfaudio/avaudiosession/category-swift.struct/playandrecord) permits active audio while locked with the `audio` background mode. Blot’s existing unlocked-only Keychain credentials and complete file protection are required to authorize and save a new turn. This first version pauses when backgrounded or locked instead of weakening those protections or claiming locked-screen support.

The portable checks cover sentence streaming, barge-in, pause and resume, and archive round trips. The debug Simulator-only `--tour --voice-tour` test injects synthetic text and does not exercise the microphone, acoustic echo cancellation, speech synthesis or live plan access. Check real turn timing, lock/unlock, calls, AirPods, denied access, offline recovery, VoiceOver and large text on an iPhone. CarPlay is follow-up work.

## Combined build and signed-out ChatGPT handoff

At db8756d [Linux CI](https://github.com/nrempel/blot/actions/runs/53022122797) and the [combined Xcode 26.6 build](https://github.com/nrempel/blot/actions/runs/53022121569) passed, including Mac checks. Xcode printed an exit-code-zero diagnostic copying XCTestCore.framework, and the build step succeeded. This covers the article picker, return settings and speech player at compile time. Rechecked existing phone-size captures of the thread, home, suggestion, selection, brief, channel landing and sidebar. The earlier thread has little horizontal room. Check long titles next to playback and export, accessibility sizes and the player on the next combined visual pass. No new screenshot tour.

The [signed-out handoff](https://github.com/nrempel/blot/actions/runs/53022889104) started its test at 19:22:26 UTC after more than 12 minutes. It reported draft restoration, browser presentation, the real login prompt and native controls. Safari reported presentation, redirect and initial load. The job timed out before dismissal was established. No credentials were entered and no live session or plan usage was tested.

The next manually requested run separates building from booting the fresh device. It caps the build step at eight minutes within the existing 14-minute job and runs the isolated test against the same build products. Workflow parsing, shell syntax and project checks passed. This timing change is unverified on macOS. No rerun scheduled.

## Recover missed investigations from Needs you

Failed, interrupted and partial GitHub reads appear in Needs you. Navigation rechecks the channel, job ID and stage. Opening a check does not dismiss it. Completed results remain separate from decisions. If no rows arrived, **Check the same dates** checkpoints a replacement before reading only public commits for the original interval. Saved evidence stays available for manual review. The **Since you left** heading and detail now follow the same item, with blocked work ahead of reminders and overdue items ahead of paused work.

The local suite, formatting and project checks passed. Tests cover stale and archived targets, rate limiting, exact repeat scope, retained drafts, replacement rejection, attention ordering and reminder priority. Exercise sidebar navigation with a keyboard open, a pending reply, a changed result and large text during the next combined native review.

## Reuse a channel brief

Select individual responsibilities, decisions, procedures or notes and start a private channel or save a small JSON file. [Sample brief](examples/second-look.json) exercises the import review. Local Swift suite passed for selected fields, excluded entries, invalid input, fresh IDs, private defaults and reopening. Swift parsing, strict formatting and project checks passed. Check Files cancellation, export and selection at accessibility sizes in the next combined device review. Transfers are manual and plaintext.

## Two private browser jobs on one computer

The [pairing experiment](../Host/README.md#review-two-pages-in-separate-channels) can issue two private invitations on one HTTPS listener. Each code authorizes a separate job, page and container. Debug controls keep the active status checks keyed to their respective channels. Requests on the listener are serialized, so a slow fetch can delay another request.

Ran the portable suite, project checks, Swift parsing and strict lint on changed files. All six private HTTPS tests including live Chromium passed. The test closed the original listener and used new codes to recover IANA and Python.org into a saved two-channel workspace, with separate viewports. Two further Swift processes attached them offline in reverse order and confirmed the original drafts. No grant persisted. A third job returned the Design thinking article. Seven loopback tests and the launcher check also passed. TLS used a temporary local certificate in Python. Check Debug controls, switching during a read, expiry and reconnection on an actual iPhone with Tailscale. Interactive control and a hosted VM remain unavailable.

The previous d6e4ad7 [combined build](https://github.com/nrempel/blot/actions/runs/53026390104) compiled the app and UI tests for missed checks and reusable briefs. The macOS suite including PDFKit passed. [Linux checks](https://github.com/nrempel/blot/actions/runs/53026391954) passed. No tour. This build predates the private pairing changes.

[Portable CI on 38553f9](https://github.com/nrempel/blot/actions/runs/53027054742) passed including invitation isolation and process recovery. Live containers ran separately on the development host.

## Retrieve a private result after closing Blot

Debug private pairing offers **Reconnect after closing** on the individual page review. The host creates a separate GET-only credential for the original job. The phone can keep it in a device-only Keychain item until the invitation expires. Reopening the original channel can check that job without repeating the browser start or requesting another code. The full grant remains in memory. Reconnecting for stop access still requires a new code.

Portable Swift tests passed for reduced credential serialization, owner and channel binding, expiry and refusal to start or stop. Six HTTPS tests passed including two independent public reads and an English Wikipedia snapshot. A fresh TLS connection could check the Wikipedia job with just the read key and could not stop it. The live tests use Python for TLS and disposable Swift clients for workspace recovery. They do not exercise iPhone Keychain. Follow [the private host instructions](../Host/README.md#pair-a-debug-iphone-over-private-https) on device with and without recovery enabled. Also check expiry, unavailable host, removal, and switching accounts while recovering.

## Read-only recovery across Swift process exits

The [portable run at e2d1683](https://github.com/nrempel/blot/actions/runs/53027858893) passed. Extended the recovery check afterwards. One Swift process writes only the serialized read ticket to a private pipe. The Python HTTPS client uses the key from that ticket to fetch the finished result, then passes only the ticket and response to a new Swift process. A third client attaches the saved page offline. The fixture in regular Linux checks asserts exactly one submission. A separate live run recovered the Design thinking article and its viewport, rejected stop with the read key and rejected that key after listener replacement. The pipe substitutes for Keychain only in tests.

## Keep several unsent thoughts in a channel

The [previous Xcode 26.6 build](https://github.com/nrempel/blot/actions/runs/53027857978) at e2d1683 passed including Mac checks. [Linux recovery tests](https://github.com/nrempel/blot/actions/runs/53028271540) passed on b7cb7a7.

**Set draft aside** saves local text. **Saved drafts** opens or swaps it in one durable update. Reminders, Needs you, Plan together, Plan my day and Catch Up offer to save an occupied text draft before preparing new work. Replies, attached evidence, stop commands and independent review choices stay in their original destinations. A prepared draft tracks changed follow-ups even when set aside. Cleared channels remove their saved drafts.

Portable tests, strict formatting, parsing and project checks passed including stale actions, channel and account isolation, relaunch, changed deadlines, empty selections and erasure. Added a [native relaunch check](device-checks.md#saved-drafts) for the next batch. Native interaction and visual review are pending. No tour.

## Recurring responsibilities

[Saved draft CI](https://github.com/nrempel/blot/actions/runs/53065350869) passed. Follow-ups can now repeat daily, weekly or monthly after explicit completion. The next date is calculated from the original wall time and time zone. A late completion advances to the first future occurrence. The completed entry stays in the brief. No Calendar write, notification or model call is scheduled.

Portable tests verify January 31 through February and March, daylight saving changes, stale completion, sharing, answer labels, separate alert identities, Calendar receipt isolation and stopping repetition. The suite caught reordering of one-time completions in Needs you. Restored the original path and reran successfully. Parsing, lint and project checks passed. Rechecked the existing General, channel brief, Needs you and sidebar captures at phone size. Kept the date hint compact and separated sharing status at accessibility sizes. New labels and [device behavior](device-checks.md#repeating-follow-ups) still need native review. No tour.

## Align tool requests with the one-call limit

Rechecked OpenAI’s [plan restrictions](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference), [function calling](https://developers.openai.com/api/docs/guides/function-calling) and [stateless reasoning](https://developers.openai.com/api/docs/guides/reasoning) guidance. The first request now explicitly disables parallel function calls within each worker. The local admission checks remain in place. A two-round stream fixture verified the flag, ordered replay of an opaque reasoning item, call and result, and no tools on the second request. Full portable suite and strict lint passed. This still needs a real plan grant for verification.

## Keep the question with a public investigation

**Save question and check** sets aside eligible text and reserves the public read together before traffic. The job stores only a link to that local draft. Review can restore the original question, set aside newer text, or attach to the current draft. A removed question stays removed. Attachment checks the account, composer, job and reviewed question before saving. Switching repositories leaves other active investigations alone and requires completing or stopping an existing source worker first.

The local suite passed including stale or deleted questions, attachment conflicts, other accounts, retry, switching channels and relaunch. A live anonymous read of nrempel/blot returned three commits and three successful association reads. A new Store restored the saved question and selected evidence without losing the newer draft or sending a message. The separate return check surfaced three commits. Verify the source picker on device with both drafts, a long question, a new attachment and large text. No tour.

## Confirm the source and both local dates

[Question handoff CI](https://github.com/nrempel/blot/actions/runs/53066936441) passed. When a new question links several public repositories, the preview offers those choices and leaves the repository blank. The two date pickers distinguish a specific day from a period continuing through today. Fresh preview and channel checks share one calendar-day conversion. The app labels the default window for unrecognized draft dates. Rechecked [GitHub commit parameters](https://docs.github.com/en/rest/commits/commits#list-commits) and bounded the picker’s request to the documented years.

The full portable suite, strict formatting, project checks and Swift parsing passed. Tests include local weekdays, yesterday versus since yesterday, invalid and conflicting dates, a URL path resembling a weekday and 23/25-hour days. [Native checks](device-checks.md#review-a-question-while-another-draft-is-open) remain batched with the question handoff. No new simulator capture.

## Review text from a screenshot or photo

[Investigation CI](https://github.com/nrempel/blot/actions/runs/53067291819) and the [combined iOS compile and macOS tests](https://github.com/nrempel/blot/actions/runs/53067487305) passed through 070d2f0. No screenshot tour.

Added a single [Photos picker](https://developer.apple.com/documentation/photosui/photospickeritem) import, bounded file read and orientation-aware thumbnail for [Vision](https://developer.apple.com/documentation/vision/recognizetextrequest). Review is editable before attachment. Only confirmed text enters the existing channel attachment flow. Context marks the text untrusted and warns that the image is unavailable. Added portable privacy and persistence checks plus a macOS Vision test using generated text. The [picker walkthrough](device-checks.md#review-text-from-a-photo) still needs iOS.

At 679c340 the local suite, strict formatting, [Linux CI](https://github.com/nrempel/blot/actions/runs/53068127605) and [Xcode 26.6 with macOS checks](https://github.com/nrempel/blot/actions/runs/53068126992) passed. Confirmed the Vision recognition assertion ran on macOS. The app and UI tests compiled without launching a simulator. No photo library, user data or model call was involved.

## Point the camera and ask

Verified against [OpenAI’s preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) that image inputs are supported for ChatGPT plan requests on `/v1/responses` when the selected model accepts them (inline `input_image` data URLs; the Files upload API is unsupported). Added **Camera** to the composer’s attach menu using the system camera (`UIImagePickerController`) with graceful permission-denial handling, no new screens, and no auto-send. Captured JPEGs are downscaled to at most 1568 px and 1 MB, stripped of APP1..APP15 (EXIF/GPS/XMP/IPTC) and COM metadata, optionally scanned for text on device with Vision, and attached as a `Passage` for review before sending. Updated `INFOPLIST_KEY_NSCameraUsageDescription` across Debug and Release to cover both camera capture and browser pairing honestly. Portable tests cover JPEG metadata stripping, dimension/byte limits, passage persistence, and `input_image` request serialization; macOS CI adds an `ImageIO` GPS/EXIF downscale check. Physical iPhone camera capture and live model image acceptance remain unverified.

## Keep a follow-up directly from the composer

Choose **Make follow-up** for a plain draft in any language. Review the text, due date and optional one-time alert together. Save persists the entry and consumes the reviewed draft before requesting permission. Denial leaves the entry available. Blot rechecks ownership, deadline and the saved entry around notification scheduling, clearing superseded requests.

Local suite, Swift parsing, strict formatting and project checks passed. Portable checks covered a French draft, denial, account change, late dates, rescheduling during submission and reopening. [Device review](device-checks.md#save-a-draft-with-an-alert) still needs native permission and delivery checks.

## Make plan use visible when selecting a model

[Follow-up CI](https://github.com/nrempel/blot/actions/runs/53069049111) passed. Rechecked OpenAI’s [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [preview limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) and [UI guidelines](https://developers.openai.com/siwc/ui-ux-guidelines). Acknowledging the plan welcome now applies to the selected local workspace. Kept the existing primary preference. A separate message waits for account loading and errors to clear. Manage usage sits alongside the model picker and is the primary limit action.

The portable suite, parsing and strict lint passed. Tested the existing primary preference, a second account and identity-only access. Verify welcome dismissal, switching and usage links with a real grant. No new tour.

## Preserve an explicit model choice

Save an explicit model selection in the local account workspace. Reconcile it with each fresh catalog. When a chosen model disappears, hold new requests in both composers and offer the listed alternatives. Existing workers retain their captured choice. First use still defaults to the first listed model.

Local suite and strict lint passed. Tested relaunch, removal, rejected invalid choices, no fallback dispatch, account isolation and changing the saved choice. The [native review](device-checks.md#plan-acknowledgement-and-model-choice) requires an eligible plan.

## Auto model and reasoning effort

Auto is the default for new channels. It uses the account’s discovered models and the local request kind and size to select effort. A manual model choice is saved per channel; existing workspace-wide choices carry over to existing channels. Review activity shows the requested model and effort and says when Auto used the discovered default. The limit banner distinguishes a Blot or plan limit without claiming a quota or reset time. See [the guide](guide.md#send-and-steer) and OpenAI’s [model discovery](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and [error recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery).

Portable verification covers routing, request payloads, missing models, local persistence, receipts, documented limit errors, and the one-time retry for an explicit pre-stream reasoning rejection. That retry removes only the reasoning field and records “effort not supported.” Live inference and the picker and receipt layout still need an eligible account and native visual review.

## Isolate Safari dismissal after reaching OpenAI

[Signed-out check at eefcce4](https://github.com/nrempel/blot/actions/runs/53069063275) restored the draft, presented Safari, loaded the real login page and tapped a control. XCTest failed at line 452 waiting for the sign-in button. Safari reported redirect and initial load but no Done callback. No credentials, plan grant, inference or screenshots. [Model preference CI](https://github.com/nrempel/blot/actions/runs/53069635238) passed separately.

The earlier query searched all buttons for Done before checking Close. [Apple documents Close](https://developer.apple.com/documentation/safariservices/sfsafariviewcontroller/dismissbuttonstyle-swift.property) as the default. Explicitly set that style and narrow the test to a unique Close button in a native bar, excluding page, alert and keyboard matches. The previous tap target remains unknown. Swift parsing, strict formatting and project checks passed.

## Preserve model and delivery history when steering

Record the selected model with each newly dispatched generation in the local checkpoint. A correction that replaces a response before the first words arrive now leaves an expandable attempt under its original instruction. Earlier partial answers keep their model and interruption label. Model selection describes the request, and the separate response-start time appears only after a provider event. Receipts stay out of model context.

The local suite, strict formatting and parsing passed. A controlled two-stream test changed the selected model before steering one worker, completed the sibling, interrupted the revision before its first words and verified model attribution, retry and another correction after reopening. Verify the history labels with a live account and large text. [Safari selector portable CI](https://github.com/nrempel/blot/actions/runs/53070506754) passed.

## Signed-out Release result at 3fc8f45

[Signed-out run](https://github.com/nrempel/blot/actions/runs/53070505880) compiled the plan and model changes. The test restored the draft and saw the browser. Safari reported initial load. XCTest did not recognize a login form or a matching native Close control and failed at line 445 before tapping. This does not establish why the earlier tap failed. Dismissal, live approval and plan usage remain unverified. No credentials, screenshots or distribution. Use the [private interactive check](device-checks.md#sign-in-without-a-phone) before spending more hosted time on this path.

[Worker history CI](https://github.com/nrempel/blot/actions/runs/53070878072) passed at a6f3015. The latest worker thread labels still need Xcode compilation and native review.

## Independent requests on one browser host

The private HTTPS listener bounds concurrent connections, claims invitations under a shared lock and serializes actions separately for each job. Added a simultaneous pairing test and a controlled slow fetch while another channel pairs, starts and stops. The live check now submits two approved pages concurrently before restarting the listener and recovering each result. Browser scope remains read-only.

The first local run exposed TLS disconnects on some rejected requests. Restored the server’s explicit shutdown on the wrapped socket. The cloud executor disconnected during retesting. Verify with Linux CI and the separate live Docker check.

## Recover two isolated browsers after the listener process exits

[Host concurrency CI](https://github.com/nrempel/blot/actions/runs/53072645025) passed. Once the workspace reconnected, verified the recovered edits matched 8d66804. All nine private HTTPS tests passed with real browser reads. Strengthened the paired test to launch the listener in a fresh Python process for each session and check that both Docker container IDs stay unchanged. A separate offline process test rejects old read and control grants and verifies a saved source failure without resubmission.

All 26 host checks passed on Linux including ten private HTTPS tests with live mode enabled. Rootless Docker 29.9.2 ran two concurrent isolated reads of IANA and Python.org. After Swift client exits and a full listener process restart, new invitations recovered both original jobs and their viewport images. Separate Swift processes attached them offline in reverse order. Also verified a live read of the Design thinking article. This exercises local TLS and public pages only. The Docker daemon stayed up. No real phone, tailnet, account, interactive browser control or model inference.

## Recover an approved page while another channel is open

[Listener restart CI](https://github.com/nrempel/blot/actions/runs/53073104789) passed. New **Reconnect after closing** grants in the private Debug build disclose read-only recovery on app return. Older tickets wait until the original channel opens. Each check validates the account, channel, job and ticket again. Archived channels stay out. A result appears under its originating channel without taking focus.

The full local suite, Swift parsing and strict formatting passed. All ten HTTPS checks passed including the two real containers and the Wikipedia read. The Swift reservation process saved a second channel with its own draft before exiting. A fresh process used the reduced credential to process the returned evidence for the first channel. The unrelated draft and selection survived. Python handled TLS, a private pipe stood in for Keychain and Swift verified the GET request. [iPhone checks](device-checks.md#return-to-a-different-channel-during-a-private-browser-read) remain open.

## Browser overlap and Apple verification

At 8a5c1f1 [Linux CI](https://github.com/nrempel/blot/actions/runs/53073570230) and [Xcode 26.6 with macOS tests](https://github.com/nrempel/blot/actions/runs/53073568771) passed. Confirmed steering and opt-in browser recovery ran on macOS. The app and UI tests compiled without launching a simulator. No screenshot tour.

A separate Linux run of `python3 Host/live_client.py --pair` used the Swift HTTP transport on loopback. Docker reported overlapping lifetimes for the two containers and both finish timestamps were after the submitting Swift process exited. A second process recovered both jobs with fresh grants. After release, late stop preserved each receipt. The two pages attached offline in reverse order. These are read-only browser jobs on user-owned compute, with no inference or interactive takeover.

## Check approved public sources on app return

A second switch in Return checks lets a completed public review continue when Blot returns to the foreground in another channel. Existing permissions remain limited to opening that channel. The foreground pass checks the selected channel first and visits the additional approved sources in sequence, following [GitHub’s API guidance](https://docs.github.com/en/rest/using-the-rest-api/best-practices-for-using-the-rest-api). A network failure, access limit or zero remaining quota stops the batch. Each permission and review window is checked again at dispatch. The 24-hour limit and saved through-date survive changes in scope. No timer, background service or model call.

Local suite, strict formatting, Swift parsing and project checks passed. Tests covered opening a different channel, revoking a queued grant, preserving drafts, archive isolation and pausing on HTTP 429. An anonymous read of nrempel/blot from a controlled review checkpoint surfaced 12 commits while another channel remained selected. A separate manual check returned 17 commits and five successful association reads. Nothing attached or sent automatically. [Device review](device-checks.md#check-a-public-source-on-return) remains open.

## Start return checks without a model response

A finished channel check can now become a personal review. Confirming the full list saves titles and links in Saved checks without adding a turn, restoring a question, retaining pull request details or granting repeat access. The same date and full-ID comparison logic handles personal and completed model reviews. Disconnecting stops continuation while retaining history.

Local suite, strict formatting, parsing and project checks passed. Tests cover relaunch, empty periods, incomplete commit lists, changed drafts and owners, forged links, duplicate confirmation, partial pull request coverage and disconnect. The anonymous Swift live check against nrempel/blot saved six real commits and found 12 later commits from another channel with no model response or attachment. A separate read recovered 18 commits and five association lookups across a channel switch. Native interaction and accessibility still need [device review](device-checks.md#check-a-public-source-on-return).

## Give an existing conversation its own channel

Move selected independent exchanges from a finished answer into a new private channel. Expand any candidate to read the full request and answer first. A single archive checkpoint keeps the original order, stable reminder IDs, context exclusions and channel history and mute choices. The operation rechecks owner, origin, selected content and dependencies before moving. Source evidence, parked replies, saved brief links and referenced messages stay in place.

The local suite passed with stale owner, edited answer, linked draft, dependent worker, duplicate confirmation, parked reply and archive reopen coverage. Swift parsing and strict lint passed. [Native interaction](device-checks.md#move-a-conversation) and reminder routing on device are pending. The earlier public review build predates this sheet.

## Read back a completed answer in private session checks

The [Xcode build at f6449d4](https://github.com/nrempel/blot/actions/runs/53075105546) compiled the app and UI tests and passed PDFKit and portable checks on macOS. [Linux checks for the conversation move](https://github.com/nrempel/blot/actions/runs/53075467494) passed separately. No simulator tour.

The private simulator launcher can now distinguish a completed OpenAI response from a finished answer Blot saved and read back. It compares the original channel, workspace owner, turn, worker generation and full worker value after the final checkpoint. Separate empty markers cover answers with corrections and repository evidence. The app does the comparison locally. The launcher sees only fixed event names. This is a same-launch archive check. Relaunch, live model behavior and citation quality still require the [private walkthrough](device-checks.md#observe-a-private-session).

The local suite and strict lint passed. With a disposable archive, a missing checkpoint, stale generation, modified answer and different workspace owner produced zero observations. The matching read produced exactly the three empty files. No live credentials or requests were used.

## Schedule one read on a private computer

The Debug private browser now offers a one-time read within 24 hours when the computer operator enables [scheduled reads](../Host/README.md#schedule-one-public-read). The phone confirms the time and destination. An explicit timed endpoint keeps older listeners from treating a schedule as an immediate read. The host serializes dispatch and stop, claims the job before fetching and records a missed read after a minute of lateness. The original host process must remain open. The listener and credentials still expire in ten minutes. Reconnecting grants no new launch authority. The Release phone build has no scheduled worker or browser service.

Swift tests, strict lint, parsing, project checks and ten offline host tests passed. Tests cover changed time, missing permissions, duplicate submission, uncertain launch, archive recovery, cancellation and lateness. A live localhost HTTPS run against rootless Docker retrieved IANA after the Swift reservation process and listener exited. The final attachment assertion initially expected a different scenario’s draft. After correcting that expectation, the live read and cancellation tests passed. The recovered artifact attached offline and its original draft survived relaunch. Other private HTTPS tests passed including independent jobs and Wikipedia recovery. The private test uses Python TLS with a disposable certificate and Swift request and archive code. A [real phone and tailnet](device-checks.md#one-scheduled-browser-read), long delay and native interaction remain unverified.

## Compare a returned page with a saved copy

Each channel can keep one browser snapshot on this iPhone for comparison. A later review of the same reported address shows both dates and the first difference in title or captured text. The channel preview distinguishes differing and matching excerpts. Comparison excludes images, live content and other channels. The original stays separate from the draft. Replacing or forgetting checks the saved copy again before committing.

Local Swift suite, strict lint, parsing and project checks passed. Tests covered identical and partial captures, a late Unicode difference, different addresses, stale replacement, other channels, relaunch, local removal and exclusion from ordinary context. [Native comparison review](device-checks.md#compare-two-page-copies) remains open. The Xcode run for scheduling predates this UI.

## Reduce SwiftUI type checking cost

[Linux checks for scheduling](https://github.com/nrempel/blot/actions/runs/53076540818) passed. [Xcode 26.6 at 88bf190](https://github.com/nrempel/blot/actions/runs/53076548764) timed out type-checking the channel details body at Channels.swift line 612. Extracted the warning strings and settings form, and split the browser details and scheduling controls out of the host view. Local parsing, lint and project checks passed. Native build needs verification including the comparison UI.

## Recover a reservation that never reached the computer

An operator can [cancel an unused browser job ID](../Host/README.md#cancel-a-missing-submission) after checking the original computer. The command checks host storage and Docker by both label and name, then competes with any delayed submission for the exclusive job directory. Only a successful reservation records a stopped receipt. A new invitation returns the receipt without another browser start.

Eleven offline host tests and eight local Swift transport tests passed. Tests cover a competing reservation, unavailable daemon, renamed container, late submission and Swift relaunch with the original draft. A disposable ID on rootless Docker accepted cancellation and refused both immediate and scheduled submission afterward. This does not recover lost host storage.

## Surface a missed read in the right channel

[Xcode 26.6 at 26bbffd](https://github.com/nrempel/blot/actions/runs/53076875927) compiled the app and UI tests after extracting settings and browser sections. The Mac suite including PDFKit passed. This covers moving conversations, scheduling reads and comparing pages. [Linux CI for missing-job recovery](https://github.com/nrempel/blot/actions/runs/53077057794) also passed. No simulator launch or screenshot tour.

The existing Channels capture showed separate space for an actionable preview and a status mark. Reused that row and the Needs you list for confirmed missed and unavailable reads. The saved job, channel and owner must still match. Stopped jobs stay out. Muted channels retain a manual page button without a page summary in the preview. The new notice is separate from the earlier native build. Check wrapping, VoiceOver, dismissal and navigation during the [next device pass](device-checks.md#one-scheduled-browser-read).

Local Swift tests, eleven offline host checks, formatting, parsing and project checks passed. The new cases cover wrong owner, wrong channel, stopped versus unavailable, stale navigation after dismissal, relaunch and muted previews.

## Reuse the section titles from one version of a report

In Work and results, **Keep this outline** proposes an editable procedure from two to ten short Markdown sections in the selected finished version. The proposal uses the existing brief editor with Use in replies off. Fenced examples and paragraphs stay out. Saving checks the source request, version, text and channel. Enabled entries remain quoted background. There is no change to tool permissions or the writing preference.

[Linux CI for browser notices](https://github.com/nrempel/blot/actions/runs/53077311634) passed. [On-device outline review](device-checks.md#reuse-a-report-outline) and live adherence to the requested format remain open.

Swift suite, strict lint, parsing and project checks passed. Tests cover older versus current answer versions, nested fence lengths, inline links, direction controls, stale content, disabled sharing and preservation of the existing preference.

## Choose a screen in a paused browser

A Debug private invitation can explicitly allow screen selection on a single immediate public read. The phone must opt in too. Networkless Chromium waits up to four minutes. Scroll commands are bound to one revision of one job. Handing back resumes text extraction with the selected image. The screen and short reading aid stay out of model inputs. The paired host still needs manual setup. This provides no signed-in interaction, hosted computer or AI browser control.

Verified the Swift client across process exits with local HTTPS, real public Wikipedia and IANA reads and two rootless Chromium containers. A sibling finished while the first was paused. The same container and screen survived listener restart. The host rejected a read key, sibling key and stale handback. The selected image survived completion and a separate Swift invocation attached the page. Inspected the public captures and adjusted the starting position to skip site navigation. Portable checks, strict formatting, offline host controls and local transport suites passed. Physical pairing and the native controls still need the [device check](device-checks.md#choose-a-screen-while-a-second-job-runs).

## Find a paused browser from another channel

A confirmed pause appears in **Needs you** with the public URL. Once the pause time passes, the item asks to check status until the host confirms an outcome. The route only opens its original channel. It grants no control and disappears for a different owner or a pending stop.

[Portable CI for the browser controls](https://github.com/nrempel/blot/actions/runs/53079066213) passed. Local scripts/test.sh and strict formatting passed with new checks for attention routing, expiry, wrong account, stop, read-only recovery, absent consent and attempts to combine inspection with scheduled work.

## Ask iOS for a public history refresh

The [native build](https://github.com/nrempel/blot/actions/runs/53079065383) passed at 7855c92 with the private browser controls. [Portable CI](https://github.com/nrempel/blot/actions/runs/53079251489) passed at 11e331b with paused-browser routing.

Added a separate opt-in for public GitHub reads via SwiftUI Background App Refresh. Existing permissions grant no background access. One wake considers one due repository in the current local workspace. It verifies the local owner, shares the 24-hour limit with return checks and records the attempt before fetching. Cancellation leaves dates open. Cold background launches skip foreground model discovery.

Linux scripts/test.sh passed, including default-off, wrong owner, unavailable device, oldest due channel, disabling the parent permission, interruption and relaunch. The live channel check used the refresh handler directly on Linux. It saved 12 real commits for the initial review and surfaced 14 in the following window with a different draft selected. The [device walkthrough](device-checks.md#verify-a-background-public-read) remains required for system wake, expiration and lock behavior.

## Pause the channel’s automatic checks

The app recognizes a small set of complete English phrases in plain channel drafts and confirms the repository and change before applying it locally. The settings menu can pause for one, seven or thirty days. Pauses cover both return and background checks. Resuming preserves the daily limit. Stopping retains earlier results.

Portable tests passed for the 47-hour spring weekend, same-weekday rollover, relaunch, no early foreground or background read, coverage since the last review, stale drafts, preserved daily limits and saved results after stopping.

## Alert only on a matching public change

The [native build](https://github.com/nrempel/blot/actions/runs/53080099344) at e608e2a verified the compiled app’s background refresh identifier, fetch mode and Calendar permission text. [Portable CI](https://github.com/nrempel/blot/actions/runs/53080444767) passed for the later pause controls.

A channel with cross-channel checks can separately opt into local alerts for new public commits, optionally filtered by a phrase in the title. Only a saved, complete automatic check qualifies. Failed and partial reads stay in Needs you. Reviewed commits and unmatched titles stay quiet. Taps validate the current workspace, check and alert rule before opening the existing review. The phrase and titles stay out of the notification.

The Linux live client saved 13 real commits and found 14 in a later window. It captured one notice locally and resolved it to the pending review. No system notification was sent. Remaining [iPhone checks](device-checks.md#verify-a-public-change-alert) include system delivery, navigation across a modal and lock-screen privacy. Include the alert disclosure, matching title label and pause controls in the next combined visual review.

The final portable suite also muted the channel during the notification settings check and confirmed delivery was suppressed. A second live pass saved 12 commits, returned 14 and resolved one captured notice. Strict Swift formatting and project checks passed.

## One optional alert for the next follow-up

A repeating follow-up can request an alert on each new due date. The preference starts off. Completion saves the completed entry and successor together, then uses the successor’s own ID to request one generic local notification. Denied permission keeps the saved date. Switching workspace during authorization or scheduling invalidates the in-flight attempt. No series of future alerts is queued.

Portable tests passed for completion from a different channel, stale completion, save before scheduling, denial, opt-out, relaunch and cleanup during account retirement. Strict Swift lint, parsing and project checks passed. [Portable alert CI](https://github.com/nrempel/blot/actions/runs/53081356250) passed for 60fcafb. Verify [actual follow-up delivery](device-checks.md#repeating-follow-ups) on iPhone and include the new repeat toggle in the next combined accessibility review.

## Keep a specialist within a channel

[Native CI](https://github.com/nrempel/blot/actions/runs/53081355487) passed for 60fcafb and [portable CI](https://github.com/nrempel/blot/actions/runs/53081793670) passed for the follow-up alert changes in 1419c9e.

A finished worker with a follow-up can now become a [saved specialist](guide.md#keep-a-specialist). Its profile starts blank and grants no access. Each assignment freezes the explicit instructions and uses the existing ChatGPT request path. New assignments exclude automatic history, brief, channel preferences and attachments. A specialist has its own local draft and a stable ink mark. Its threads stay available after profile removal.

The local suite passed with controlled inference, including inspected input, stale reviews, duplicate sends, changing accounts and models, edits while streaming, reply isolation, draft restoration, invalid archives and removal. Strict formatting, parsing and project checks passed. Live plan access remains unverified. Include the editor, sidebar, ink marks, review and original instructions in the next combined [device and accessibility review](device-checks.md#keep-a-specialist).

[Portable CI](https://github.com/nrempel/blot/actions/runs/53082800293) passed at 8b1ebaa. The [Xcode build](https://github.com/nrempel/blot/actions/runs/53082799070) timed out type-checking the repeat alert message in Channels. Extracted the copy into a string helper. The expanded local suite also passed with a removed specialist, relaunched workspace and interrupted follow-up. The retry preview and request matched the original input and kept channel context out.

[Portable recovery checks](https://github.com/nrempel/blot/actions/runs/53083060654) passed at f8d2f29. [Xcode](https://github.com/nrempel/blot/actions/runs/53083059385) then reported a type-check timeout in the specialist send confirmation. Moved both specialist alert messages to typed string helpers. The destination label uses the reviewed request snapshot.

## Surface uncertain browser jobs in Needs you

[Native build and macOS tests](https://github.com/nrempel/blot/actions/runs/53083312733) and [portable checks](https://github.com/nrempel/blot/actions/runs/53083313511) passed for 6303c05, including specialist recovery. Xcode logged a nonfatal XCTestSupport copy diagnostic. The UI tests compiled without running.

For the private browser experiment, Needs you now tracks unconfirmed stops immediately. A local 90-second grace period lets normal polling finish before flagging an unconfirmed start or stale status. A confirmed scheduled read waits until at least 90 seconds after its due time. These local checks never dispatch work. A new status invalidates stale navigation. Unexpected interruptions remain visible, while a confirmed user-requested stop clears the entry. Older interrupted receipts keep their existing behavior.

The portable suite, strict formatting, project checks, eight loopback tests and the simulator launcher test passed. Separate Swift processes exercised lost start and stop responses against a local listener with controlled failures. Recovery polled the saved ID once, preserved a page completed before the stop and avoided duplicate submissions.

All 13 private HTTPS tests passed with the live flag on Linux. Isolated Chromium jobs recovered in separate channels, a paused public snapshot survived listener restart while its sibling finished, and a deferred read ran after the Swift client and listener closed. The tests use temporary local TLS and public examples. They do not establish private networking on iPhone, hosted execution or signed-in browsing. Include the [new status labels and recovery paths](device-checks.md#an-uncertain-browser-result) in the next combined native build and device review.

## Ask to revisit a finished result every week

[Portable browser recovery CI](https://github.com/nrempel/blot/actions/runs/53084573801) passed for 3bac96e.

After a single finished temporary worker, a plain “Do this every Friday” draft changes the send action to a bell. The local review shows the sample, the user’s corrections, the repository if present and an editable 9 AM proposal. The change-only wording from the product example explicitly falls back to a weekly reminder that requires a tap. No automatic investigation is promised. The existing notification flow opens the original result with a chance to select fresh evidence. Only a successful schedule consumes the exact reviewed draft.

The local suite passed for the Friday daylight saving transition, ambiguous requests, direct replies, file context, stale owners, edited drafts, changed results and relaunch. Strict Swift formatting, parsing and project checks passed. Include the bell, sample and replacement disclosure in the next combined visual review. [Device checks](device-checks.md#repeating-a-report-by-hand) cover permission denial, actual notification delivery, VoiceOver and replacement.

## Exercise sign-in over HTTP loopback and check cancelled drafts

[Native CI](https://github.com/nrempel/blot/actions/runs/53085082448) and [portable CI](https://github.com/nrempel/blot/actions/runs/53085083002) passed for c3f7a23. Rechecked OpenAI’s [sign-in instructions](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) and [preview limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations). The callback remains HTTP on 127.0.0.1 with a per-attempt port and fixed path.

The controlled identity journey now follows actual HTTP redirects using URLSession and a disposable loopback listener. It exercises the same bounded request parser as the app, including matching the port, rejecting duplicate hosts and handling partial reads. A refusal leaves the registration untouched. Separate identity-only and plan approvals use test credentials, signed local tokens and controlled exchange and inference. The local suite, formatting and project checks passed.

Both sign-in entry points save pending edits before opening Safari. The [private simulator check](device-checks.md#observe-a-private-session) observes sheet dismissal and separately verifies an unchanged nonempty draft in memory and on disk after cancellation. Tests reject stale text, a changed owner and missing saved state. No account details or draft text leave the app through these markers.

The portable listener uses POSIX sockets. Safari, the app’s NWListener, Keychain access and real plan authorization still need private verification on Apple hardware. No hosted sign-in or screenshot tour was run.

## Find the original thread from Channels

[macOS checks](https://github.com/nrempel/blot/actions/runs/53086166558) and [Linux CI](https://github.com/nrempel/blot/actions/runs/53086166737) passed for the loopback changes at 15a32f8. The macOS run used checks only.

Sidebar search now includes requests, corrections and the latest finished answers in channels that allow result selection. Muted and archived channels contribute no answers. Search is local, cancellable and limited to 30 displayed matches. A tap rechecks the workspace, sharing grant, channel and result generation before opening the source thread. The original drafts and other outstanding decisions remain in place.

The portable suite passed with a match beyond 6,000 characters, accent-insensitive search, corrected requests, privacy exclusions, revision changes, stale routes, drafts and a blocked sibling. Formatting, parsing and project checks passed. Extended the existing combined answers UI test after its last capture. Run it with the next combined [device review](device-checks.md#search-across-channels) to check navigation, match emphasis and Dynamic Type. No new tour was launched.

## Retry a correction to a comparison

[Native build and macOS tests](https://github.com/nrempel/blot/actions/runs/53086715167) and [portable CI](https://github.com/nrempel/blot/actions/runs/53086715778) passed at 75a844c. The sidebar UI test compiled and awaits the combined simulator pass.

A correction to a comparison previously had no retry action. The user can now retry just the interrupted correction. The previous response may quote unavailable sources, so it starts off alongside the optional numbered excerpts. The review shows the exact text available to include. Retrying the initial comparison still requires every original excerpt. Retries remain explicit and subject to provider restrictions.

Portable tests inspected the input after an interruption and relaunch, fresh selection of only Answer 2, revoked access during review, an explicit previous response with no available excerpts, cancelled and duplicate confirmations, local attempt history and separate channel and thread drafts. Controlled responses, strict lint, parsing and project checks passed. Include [comparison reply recovery](device-checks.md#retry-a-comparison-reply) in the next combined native build and accessibility review. No live grant or simulator tour was used.

## See overlaps before planning the day

[Portable CI](https://github.com/nrempel/blot/actions/runs/53087754200) passed at 18f584d. From Calendar now shows and rechecks the [EventKit end date](https://developer.apple.com/documentation/eventkit/ekevent/enddate) when available. Plan my day flags overlapping events and follow-ups on the device before selection. Only selected ranges enter the reviewed day plan. Ordinary brief sharing and preparation keep their existing scope.

The local suite, strict formatting, parsing and project checks passed. Coverage includes nested meetings, adjacent meetings, the repeated hour, revalidation before import, persistence and editing a copy. Verify real EventKit access, overnight ranges, VoiceOver and large type in the next combined [device review](device-checks.md#plan-my-day). No new screenshot tour.

## Return to a finished read from Needs you

[Native build and macOS checks](https://github.com/nrempel/blot/actions/runs/53088300786) and [portable CI](https://github.com/nrempel/blot/actions/runs/53088302003) passed for 065899d.

Needs you now shows completed host reads and new commits from authorized automatic checks in active, unmuted channels. Tapping a row rechecks its destination and opens the local review. A page row can summarize a comparison with a previously kept copy. Manual imports, unchanged checks and ordinary successful one-off GitHub reads stay out. An alert phrase filters notifications only.

The local suite, strict formatting, parsing and project checks passed. Tests cover relaunch, revoked permission, changed owners, archived or muted channels, stale targets and separate drafts. A live public GitHub check read 20 commits, including seven on return. The captured notification and the Needs you row resolved to the same saved review. No model request or device notification was sent.

All 13 private HTTPS checks passed with the live flag on Linux. Two independent Chromium jobs recovered into separate channels and the Swift client resolved each review from Needs you in reverse order. A scheduled read ran after the client and listener closed. The private host remains a Debug experiment. Include [automatic checks](device-checks.md#check-a-public-source-on-return) and [scheduled reads](device-checks.md#one-scheduled-browser-read) in the next combined native build and accessibility walkthrough. SwiftUI navigation and real phone pairing remain unverified. No simulator tour ran.

[Portable CI at a83b1a5](https://github.com/nrempel/blot/actions/runs/53089549381) caught two older loopback assertions expecting an empty queue after recovery. The Swift client now requires exactly one ready row for the original ID, the same saved page after reopening and a cleared stop flag. All eight loopback tests and the rest of the offline CI sequence passed locally. The [host guide](../Host/README.md#test-swift-recovery-on-the-same-machine) now separates that sequence from the live checks.

## Ask about differences between public page captures

[Portable CI](https://github.com/nrempel/blot/actions/runs/53089883683) passed for 779d991. A separate calendar correction now directs the model to honor explicit end times and avoid assuming free time between selected items.

Ask about changes prepares an editable question and a reviewed text attachment in the original channel. The default quotes both titles and the first text difference. All captured text is optional. The attachment records the address, reported times, truncation and potential date reversal. It stays separate from both originals. No host request or automatic model call occurs.

The portable CI sequence passed locally, including browser transport tests, formatting, parsing and project checks. Cases include title-only changes, quoted text, large Unicode pages, omitted text, older or equal dates, cancellation by stale account or source, saving a plain draft and recovery after deleting both originals. Include the [comparison review](device-checks.md#compare-two-page-copies) and Needs you navigation in the combined native checks. A live model answer, device accessibility and visual walkthrough remain unverified. No screenshot tour ran.

## Find the source of a page comparison

[Portable CI](https://github.com/nrempel/blot/actions/runs/53090361191) passed at 61e1230. Comparison attachments now surface their public source address in Work and results and Channel files. A version’s detail shows the reviewed text and allows an opt-in URL citation. The portable tests confirm that searching the source does not index attachment bodies and the added citation contains no capture text. Unsupported addresses are refused. Local Swift, formatting, parsing and project checks passed. Include the source disclosure and export toggle in the next combined [native walkthrough](device-checks.md#compare-two-page-copies).

## Choose whether a correction includes the prior comparison

[Native build and macOS checks](https://github.com/nrempel/blot/actions/runs/53090360520) passed for 61e1230, including page questions and Needs you routing. [Portable CI](https://github.com/nrempel/blot/actions/runs/53090604799) passed for the citation follow-up at 3d7826b.

The previous response could quote sources that had since become unavailable. Corrections now start with that response off, just like retries. The user can include the visible text separately from numbered excerpts. Reviewing newer text clears the response switch. A late completion stays in local history.

The local Swift suite, strict formatting, parsing and project checks passed. Controlled concurrent streams verified that the earlier response, unselected excerpts, late output and sibling text stayed out of the correction while both local threads survived relaunch. Explicit inclusion and single-use retry consent also passed. Verify [live comparison review](device-checks.md#reply-to-a-comparison) in the next combined native and accessibility pass. No hosted tour or live ChatGPT grant was used.

## Keep the correction through an interrupted review

The task chooser, draft review and saved-material reply review now save the unsent draft before presentation. Closing the app while choosing keeps the original recipient. Once a task is selected, its draft returns in the right thread. The review itself and its permissions never reopen automatically. A failed save keeps the text in memory and prevents opening the review.

The full local suite passed, including immediate reads of the on-disk workspace without yielding for autosave, both channel and thread drafts, two paused workers, a failed write and recovery after storage became available. Strict formatting, parsing and project checks passed. Include [termination at the chooser and review](device-checks.md#choose-between-similar-tasks) in a future device pass. No hosted simulator run.

## Recover safely from a lost ChatGPT renewal

[Portable CI](https://github.com/nrempel/blot/actions/runs/53091402674) passed at 31d9356. Rechecked OpenAI’s [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) and [session guidance](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions). Refreshes share one task per account. Blot now records an in-progress rotation in the same protected registration before dispatch and clears it with the replacement. A lost reply, interrupted process or failed replacement write leaves the prior credentials unavailable for inference and renewal. This is a conservative local choice for ambiguous delivery. A confirmed offline start or temporary server outage preserves the grant for a later attempt.

The picker identifies accounts requiring a new sign-in. Signing out after a lost reply attempts revocation of the last saved token. A success response for an already-invalid token cannot establish that a missing replacement was revoked, so Blot reports unconfirmed remote cleanup. Stale sign-out confirmations cannot affect a later rotation or newly signed-in session.

Local Swift tests with fictional credentials covered 20 concurrent callers, cancellation, failed writes before and after refresh, interrupted registration reload, same-account reauthorization, scope loss, sign-out races, stale confirmation and outage recovery. Formatting, parsing and project checks passed. Verify real Keychain behavior, sign-in and [renewal on iPhone](device-checks.md#foreground-work) separately. No hosted sign-in or screenshot tour ran.

## Check a closing browser without repeating the command

[Native build and macOS tests](https://github.com/nrempel/blot/actions/runs/53092133934) and [portable CI](https://github.com/nrempel/blot/actions/runs/53092134919) passed at 1f66ab5.

A live browser returned 503 on the status request after confirming Finish. The HTTP response alone did not identify the underlying Docker error. Status collection now tolerates a truncated reply or failed status process during container exit by rechecking the container identity and exit state with bounded delays. It still fails if the browser remains running without a valid response. No commands are repeated. All 13 offline host job tests passed, including interrupted status and delayed exit.

## Retrieve a scheduled page after pairing expires

The private Debug browser now offers optional read-only recovery until one hour after a single scheduled read. Both the host and the phone have to opt in. The phone shows the deadline and requests an extended window only after saving the read key. All control and pairing still end after ten minutes. A second job has its own deadline. A channel can collect the result while another draft remains open. No model call or recurring work runs on the computer.

The complete local Swift suite, strict formatting, syntax and project checks passed. The rerun passed all 15 private HTTPS tests, including the interactive handback, plus eight loopback and one simulator launcher test. The scheduled test used a real public page, isolated Chromium and separate Swift processes. It advanced the listener clock past control expiry and passed the read key through a private pipe in place of Keychain. The normal fresh invitation path also passed. Check [Keychain, real timing and the interface](device-checks.md#one-scheduled-browser-read) on a paired iPhone. No hosted screenshot or sign-in run.

## Keep a matching scheduled read quiet

[Portable checks](https://github.com/nrempel/blot/actions/runs/53093567821) passed at 29fca51. The private browser now offers **Keep matching reads quiet** for one scheduled read when a comparison page is available. A newer copy with the same address, title and captured text stays in its channel and out of Needs you. The review button reports the match. No page is discarded. The comparison runs locally and ignores images. A missing baseline, incomplete text, a title at the host’s 300-scalar limit or a stale timestamp prevents suppression. No permission carries over to another job.

The [device walkthrough](device-checks.md#one-scheduled-browser-read) includes quiet results, VoiceOver, unrelated decisions and removing a comparison. No new screenshot or sign-in run.

The full local suite, strict formatting, syntax and project checks passed. Swift checks covered saving and reloading the scheduled job, retrieval while drafting elsewhere, preserving both drafts and the review, title and text differences, the title cutoff, partial and stale copies, other URLs, the default behavior and forgetting a baseline.

## Hear when an automatic check needs help

[Portable checks](https://github.com/nrempel/blot/actions/runs/53094147979) passed at 4bbcbc4. An existing public change alert can now also flag failed or partial automatic reads while the person is away from that channel. The extra choice defaults off. Notifications distinguish coverage problems from a verified match and omit the source, filter, error text and draft. A tap revalidates the workspace, check, permission and rule before opening the pending review. A retry clears the previous notification. Turning off problem alerts keeps the title filter even if system notification permission has since been denied.

Local Swift checks exercised a rate limit, a partial read with an unrelated title, relaunch, draft preservation, denied permission, stale taps and recovery over the original missed period. These used controlled responses and notification delivery. The full suite, strict formatting, parsing and project checks passed. Verify [notification delivery and accessibility](device-checks.md#verify-a-public-change-alert) on iPhone. No screenshot tour or signed-in run.

## Ask again from the version you liked

[Native build and macOS checks](https://github.com/nrempel/blot/actions/runs/53094623633) and [portable CI](https://github.com/nrempel/blot/actions/runs/53094615576) passed at 399a4ee. **Work and results** now offers **Reuse instructions** on a finished answer with a known instruction position. The preview shows that version’s answer and an editable draft through that correction. A plain draft can be saved in the same transaction. The original answer and old attachments are excluded from the draft. Ordinary channel context settings still apply when sending. Preparing a draft starts no work.

Local Swift checks passed for repeated instructions, a skipped position, two workers, stale answers, incomplete versions, an archived channel, a changed draft and reopening both drafts after saving. Strict formatting, parsing and project checks passed. Include the [history to draft walkthrough](device-checks.md#reuse-instructions-from-an-earlier-version) in the next device review. No hosted Mac or screenshot run for this change.

## Finish a correction after the answer arrives

[Portable CI](https://github.com/nrempel/blot/actions/runs/53095482117) passed at e02daae. If a worker finishes in the reply picker, **Finished · Move draft to thread** opens the completed answer with an editable, unsent reply. The move checks the original channel, worker generation, account and draft again and saves the new recipient before navigation. A prior Revise tap cannot trigger this move. Occupied threads, partial results and replacement attempts stay unavailable. The stop picker remains limited to running work.

The controlled concurrent stream test covered the late result, an occupied sibling, a duplicate tap and an immediate disk reload with both drafts and all completed answers intact. The local suite, strict formatting, parsing and project checks passed. [Check the picker](device-checks.md#choose-between-similar-tasks) with live streams, large text and VoiceOver on iPhone. No hosted simulator run.

## Preserve delivery evidence before the first words

[Portable CI](https://github.com/nrempel/blot/actions/runs/53095950617) passed at 2052cbb. Each response now checkpoints its first observed start before processing more stream events. Ordinary text still uses batched saves. A local clock or calculator result has a separate follow-up start time. A missing start leaves delivery uncertain. Only a valid terminal answer marks completion. Interrupted attempts retain their original receipts when the user explicitly retries.

The controlled HTTP stream checks reloaded the workspace immediately after the first event, before any words, and on each side of a calculator follow-up acknowledgement. Repeated events preserved both timestamps. A dropped second stream kept its equation and reported an incomplete follow-up without replay. Legacy receipts decoded and no provider response ID entered storage. The full local suite, formatting, parsing and project checks passed. [Real account and iPhone verification](device-checks.md#foreground-work) remains open, including timing on a large workspace. No hosted screenshot or sign-in run.

## Pair the private browser by scanning a job

[Portable CI](https://github.com/nrempel/blot/actions/runs/53096422329) passed at 9a9f70f. The private Debug host can now [show a QR invitation](../Host/README.md#scan-an-invitation). Checked Apple’s [VisionKit guide](https://developer.apple.com/documentation/visionkit/scanning-data-with-the-camera) and [scanner delegate](https://developer.apple.com/documentation/visionkit/datascannerviewcontrollerdelegate). The person taps one highlighted code, checks the computer and job, then connects. The fixed text format supplies no URL or bearer key. Resume checks the original job and computer before pairing. A scanned response must match the job and expiry. Manual pairing remains available.

The full local Swift suite, format, parse and project checks passed. Twelve private HTTPS tests passed including an independent ZXing decode of terminal output, Swift validation, one-time use and absence of any browser start. Five live browser tests were skipped. Fixtures used a temporary local certificate and fictional secrets. [Physical scanning, permission denial and private networking](device-checks.md#scan-a-private-invitation) remain open. No simulator or screenshot tour.

## Surface the next timing conflict

[Native checks](https://github.com/nrempel/blot/actions/runs/53096982067) and [portable CI](https://github.com/nrempel/blot/actions/runs/53096974695) passed on 84adffa. The expanded private HTTPS run passed all 17 tests including QR decoding and live Chromium reads of two public pages. Physical scanning and private networking on iPhone remain unverified.

Needs you previews the count and time of the next conflict in Plan my day. The planner groups only the first clash, separates ongoing meetings from overdue tasks and leaves all sharing decisions with the user. Point reminders use absolute minutes. Calendar durations use exact start and end times. The scan uses the existing sorted list of open commitments and requires no new permissions.

Local checks cover the repeated fall hour, same-minute reminders, nested meetings, advancing to a later conflict in a different channel and a follow-up exactly at a short meeting’s end. Queue [VoiceOver, large text and moving selections](device-checks.md#plan-my-day) for the next combined review. No hosted tour.

## Recover a lost browser handback

[Portable checks](https://github.com/nrempel/blot/actions/runs/53097992030) passed at 54acd23. In the private Debug browser, tapping **Hand back this screen** now saves the attempt before sending the command. Needs you shows an unconfirmed handback until the same job confirms a current pause, progress or a terminal outcome. A stale reply cannot restore the old controls. Reopening the app only checks status.

The local Swift suite, formatting and project checks passed. A controlled disconnect survived relaunch and a late status left the other channel’s draft intact. All 17 local HTTPS checks passed. The handback test used a real paused Chromium screen, checked stale and current replies in Swift, restarted the listener, finished a sibling job and recovered the selected viewport after the handback response was withheld from Swift. [Device checks](device-checks.md#an-uncertain-browser-result) remain open for private networking, VoiceOver and large text. No hosted tour or account session.

## Keep both drafts when steering a worker

[Portable CI](https://github.com/nrempel/blot/actions/runs/53098634422) passed on 2d7466f. In the reply picker, a thread with an existing draft now offers **Review both drafts**. Combining opens the thread with the channel message below the existing reply. The move saves both sides together and starts no request. The review is valid if the same attempt finishes. Changing either draft or replacing the attempt invalidates the review.

The full local suite, formatting and project checks passed. Two controlled streams stayed active during the move, a changed reply was preserved and the combined text survived relaunch. Queue [thread navigation, cancellation and VoiceOver](device-checks.md) for combined device review. Live steering on an eligible ChatGPT account remains open.

## Distinguish sign-in throttling from plan limits

[Native build and macOS tests](https://github.com/nrempel/blot/actions/runs/53099096270) and [portable checks](https://github.com/nrempel/blot/actions/runs/53099088994) passed on 9887e66. Rechecked OpenAI’s [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), [error recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) and [preview limits](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations). Blot now treats a generic HTTP 429 at the token or signing key endpoint as temporary throttling. Explicit usage limits still pause the account. The suggested wait is local guidance. No new plan capability is enabled.

The local suite, strict formatting and project checks passed. Controlled responses exercised initial exchange, key lookup, renewal, malformed timing headers, explicit limits and preservation of the session after throttling. The signing-key test rejected even a valid test key set returned with a 429. No real account, Keychain, signed device, hosted sign-in or screenshot tour was involved.

## Flag GitHub references outside the reviewed selection

[Portable checks](https://github.com/nrempel/blot/actions/runs/53100039459) passed on d236299. The channel, thread and saved answer review now flag named commit and PR references without a unique match in the task’s reviewed sources. Bare hexadecimal strings can still link to reviewed IDs but do not trigger warnings. The check stays local and leaves the answer and export unchanged. A match establishes the identifier only.

The full local suite with `--live-association` checked the real GitHub association between Swift commit 6228f666 and [PR 95757](https://github.com/swiftlang/swift/pull/95757). In sample answer text both linked and a fabricated PR stayed unlinked with a warning. Empty selections, duplicate references and ambiguous commit prefixes passed. Formatting, parsing and project checks passed. Queue [VoiceOver and saved-version review](device-checks.md) for the next batch. A live ChatGPT answer and device review remain unverified. No hosted tour.

## Keep a reminder tied to the reviewed answer

[Portable CI](https://github.com/nrempel/blot/actions/runs/53100616297) passed at fc7f7ce. The weekday shortcut and **Remind me about this version** now pin a finished answer. Editing the schedule preserves the version. The notification uses the existing [request identifier](https://developer.apple.com/documentation/usernotifications/unnotificationrequest/identifier) and a random version ID in [userInfo](https://developer.apple.com/documentation/usernotifications/unmutablenotificationcontent/userinfo). Tapping opens instructions through the selected answer. Earlier unversioned reminders keep their existing behavior. No model call or source lookup runs on the timer.

Local Swift checks covered two workers, a later correction, a saved draft, relaunch, missing and duplicate version IDs and deletion. Formatting, parsing and project checks passed. [Verify notification delivery, rescheduling and accessibility](device-checks.md#repeating-a-report-by-hand) on iPhone. No screenshot tour.

## Compare finished answers locally

[Portable CI](https://github.com/nrempel/blot/actions/runs/53101132629) passed on 3f2b40b. **Compare answers** in Work and results lets someone check a revision or another report in the same channel. Reference selection and line comparison run off the main actor. The comparison groups adjacent edits, omits unchanged passages and offers both original texts. Above 256 lines or 64 KiB, it labels the first difference as an excerpt. No model, attachment, draft or export changes are involved.

The local suite, formatting and project checks passed. Tests covered interrupted attempts, same-thread versions, a second assignment, channel isolation, deletion, matching text, repeated lines, emoji, blank lines and long inputs. Queue [navigation and accessibility checks](device-checks.md) for combined review. No screenshot tour.

## Finish one read after the pairing process exits

[Native checks](https://github.com/nrempel/blot/actions/runs/53101671639) and [portable CI](https://github.com/nrempel/blot/actions/runs/53101663704) passed on cd12f8c. The [private Debug host](../Host/README.md#close-the-terminal-before-a-scheduled-read) can offer an independent read. Both the invitation and phone request must specify that mode. The host passes one approved public reservation to a separate process and waits for readiness. The existing job lock and claim precede any public read. Control-C closes pairing. Stop by job ID. No system service is installed and restarting the computer ends the wait.

The full local Swift suite, 14 offline host checks, parsing, formatting and project checks passed. All 19 private HTTPS tests passed on Linux. The original listener process and Swift reservation client exited before the approved time with no dispatch claim. The independent process fetched the public IANA page and ran isolated Chromium. A fresh listener and Swift client recovered and attached the result to the original job. Tests also rejected mismatched modes, a duplicate start and a read-only start, and covered cancellation and a failed process launch. [Actual phone, private network and Mac process lifetime](device-checks.md#independent-scheduled-read) remain unverified. No model, hosted computer or screenshot tour was involved.

## Give a new channel a responsibility

[Portable CI](https://github.com/nrempel/blot/actions/runs/53102970520) passed on 3e35450. Reviewed the [existing channel captures](screenshots/channels.jpg) and traced the separate name-only alert in the source. New channel now previews its permanent ink seal and accepts an optional responsibility. Saving creates the channel and brief together. Roles default to private, and the opening screen distinguishes a local role from one used in replies. An enabled role takes precedence if both exist. Creating a role grants no access and starts no work.

Local Swift checks covered name collisions, duplicate identifiers, overlong and blank roles, draft isolation, opt-in, withdrawal and relaunch. All 14 offline host tests, project checks, parsing and formatting passed. Added a [UI test](../BlotUITests/BlotUITests.swift) for private creation and relaunch. Execution and [visual and accessibility checks](device-checks.md#a-role-of-your-own) remain queued for combined review. No new screenshot tour.

## Recover two results without the original containers

[Portable checks](https://github.com/nrempel/blot/actions/runs/53103633124) passed on 6325094. The independent host process now collects a validated receipt on its own. It polls the original container for up to two minutes after launch. Temporary Docker failures retry status only. Invalid output leaves no success receipt. If collection cannot finish, keep the container and check the original job.

All 17 offline job checks, project checks and 19 private HTTPS tests including QR and live Chromium passed on Linux. Two Swift clients reserved IANA and Python.org for the same time in different channels. Both clients and the listener exited before either claim. Both processes saved evidence including viewports without a status request from the phone. The test removed both exited containers and raw HTML files, then recovered the results in reverse order with fresh read keys. Swift restored each page to the correct channel and attached only on explicit request. These are isolated public snapshots. [Physical iPhone and private network verification](device-checks.md#independent-scheduled-read), interactive computers and unattended inference remain open. No Apple runner or screenshot tour used for this change.

## Recover a browser check after a short outage

[Portable CI](https://github.com/nrempel/blot/actions/runs/53104201344) passed on ff91228. The Debug browser watcher now has two extra status attempts per watch after a transient network failure or a JSON 503 without Retry-After. It checks cancellation, the original session, job, channel, owner and grant lifetime before trying again. Starts, stops and controls never use this retry path. The channel and detail sheet show reconnection progress.

The Swift suite, formatting, parsing, project checks and 17 offline job checks passed. Eight HTTP checks exercised the Swift client with a temporary outage during concurrent work, a conflicting receipt, persistent unavailability and a lost stop response. Only status was retried. Twelve offline private HTTPS checks and the simulator helper test passed. The seven optional live and QR checks were skipped in this run. [Actual phone network transitions and accessibility](device-checks.md#temporary-browser-disconnect) remain unverified. No screenshot tour.

## Run a public check once without resuming a schedule

[Portable CI](https://github.com/nrempel/blot/actions/runs/53104703395) and the [Xcode compile step](https://github.com/nrempel/blot/actions/runs/53104702760) passed on 5144249. A plain “run it now” draft in a channel with a configured return check and no pending review offers a local confirmation. Blot revalidates the permission, draft and prior coverage before saving one manual read and clearing that command together. The read includes only bounded public commits. The saved review boundary, pause and automatic cadence remain unchanged. See the [guide](guide.md) and [device checks](device-checks.md).

Local tests rejected stale drafts and changed history. A controlled check during a pause restored the correct dates and commits without any pull lookups. The full suite with `--live-channel` saved ten live commits on nrempel/blot. A one-time check read nine later commits. After dismissing it, the return check surfaced the same nine commits in Needs you. Nothing attached or went to ChatGPT. Formatting, parsing and project checks passed. The new confirmation still needs Xcode and accessibility review in the next batch. No screenshot tour.

## Distinguish decisions from ready results

[Portable CI](https://github.com/nrempel/blot/actions/runs/53105287977) passed on 58f8d34. [Native build and macOS tests](https://github.com/nrempel/blot/actions/runs/53104702760) passed on 5144249. In the [existing capture](screenshots/results.jpg), the question that required a decision was secondary to the original request. The filter now leads blocked worker rows with the reason, lifts line limits at accessibility sizes and keeps the same reading order in the accessibility label. Search includes status and detail. Ready pages and complete source results get a separate count and section below pending work, including upcoming follow-ups.

The local suite, 17 offline host tests, strict formatting, parsing and project checks passed. Tests covered mixed counts, deadline priority, muted results, archived work and matching a blocked reason without matching unrelated drafts. The existing tour now checks the two spoken labels. [Device review](device-checks.md#search-across-channels), Xcode compilation and UI test execution are queued for the next batch. No new screenshot run.

## Explain an incomplete response without replaying it

[Portable CI](https://github.com/nrempel/blot/actions/runs/53106115157) passed on d5c0f3a. Checked the official [stream event](https://developers.openai.com/api/reference/resources/responses/streaming-events) and [response reason](https://developers.openai.com/api/reference/resources/responses/methods/create) references. Blot now distinguishes an explicit incomplete event from a network interruption. It maps length, message, filtering and time limits to fixed guidance. An explicit plan error wins. Otherwise Blot keeps streamed words and offers no identical retry. Unrecognized reason strings remain private.

The full local suite, 17 offline host tests, strict formatting and project checks passed. A controlled HTTP stream ended with buffered text and an unfinished tool call. No tool or replacement request ran. The other worker finished. Both answers survived reopening, the plan stayed available and keeping the partial answer cleared the pending decision. Tests covered unknown reasons and conflicting access errors. [Live plan behavior](device-checks.md#foreground-work) remains unverified. No screenshot tour.

## Hold a request when channel context is withdrawn

[Portable CI](https://github.com/nrempel/blot/actions/runs/53106617859) passed on c7823cf. Blot now serializes the body before checking the grant and channel context. A context change that blocks a request offers review against the current channel. Local receipts distinguish a withheld initial request, a tool stopped before execution and a device result held before the follow-up. Removing context cannot recall a request already sent.

The full local suite, 17 offline host tests, strict formatting, parsing and project checks passed. A controlled account and response stream withdrew a shared responsibility during access, before a requested clock reading and during access for the second request. The tests checked the exact HTTP opens, persisted delivery notices, absence of automatic retries and omission of the withdrawn role after explicit review. [Live account and iPhone checks](device-checks.md#foreground-work) remain open. No screenshot tour.

## Inspect and withdraw a channel’s brief

[Portable CI](https://github.com/nrempel/blot/actions/runs/53107127392) and the [unsigned Xcode build and Mac tests](https://github.com/nrempel/blot/actions/runs/53107126399) passed on d9e56bb. The channel brief now searches locally across active and completed entries. Brief sharing separates entries included today from those that could return on reopening. One confirmed change withdraws both groups. It leaves existing messages, alerts, copies and drafts in place.

Local tests checked accented text, completed entries, stale confirmation after edits, channel and owner mismatches, another channel’s shared note, preserved reminder identity, relaunch and the resulting model input. The full local suite including 17 offline host tests, strict formatting, parsing and project checks passed. [Device review](device-checks.md#local-behavior) and Xcode compilation of the new controls remain queued. No screenshot tour.

## Recover a lost waiting process without starting a second read

[Portable CI](https://github.com/nrempel/blot/actions/runs/53108069153) passed on be6d172. A scheduled read could appear healthy after its waiting process had exited. Newly confirmed independent jobs now have a process lock. A status check reports a lost waiter before dispatch. The Debug app keeps the ID and draft, surfaces the issue in Needs You and waits for confirmation. [Explicit recovery on the computer](../Host/README.md#recover-a-scheduled-read-after-restarting-the-computer) requires the original URL, time and job ID. Reconnecting never launches a worker.

The full Swift suite, 19 offline host tests, strict formatting, parsing and project checks passed. Tests exercised relaunch, a delayed acknowledgment, cancellation and rejection of changed, late, claimed and duplicate reservations. In a Linux localhost HTTPS run with Chromium, one waiting process was killed after confirmation and restored before dispatch while a sibling continued. Both archived evidence without a listener and returned it to separate Swift channels after container removal. The 19-test live and QR run passed. A separate HTTPS test checked the paused receipt after killing a process and verified a second submission was refused. A [real computer restart and private iPhone network](device-checks.md#independent-scheduled-read) remain unverified. Native build and visual review are queued. No screenshot tour.

## Distinguish a local stop from unknown delivery

[Portable CI](https://github.com/nrempel/blot/actions/runs/53108783124) and the [unsigned iOS build and Mac tests](https://github.com/nrempel/blot/actions/runs/53108792878) passed on 99a0d26. Initial instructions and device results now start with a durable local-only receipt. Immediately before opening each model request, Blot rechecks authorization, context and the active attempt. It must save the transition to uncertain delivery first. Stopping or steering while access is pending preserves what stayed on the phone. Once that transition is saved, delivery remains uncertain until a response event arrives.

Local Swift checks, 19 offline host tests, strict formatting, parsing and project checks passed. Controlled transport tests stopped both stages during account access, reopened the archive before and after stopping, replaced a pending instruction with a correction and verified a single HTTP open for the revised work. An unwritable archive prevented any HTTP open. The [live device check](device-checks.md#foreground-work) and a native build of this revision remain queued. No screenshot tour.

## Keep watching after a check finds no matching titles

[Portable CI](https://github.com/nrempel/blot/actions/runs/53109824511) passed on d3c3b05. A title alert could stay silent while a pending nonmatching review blocked the next automatic check. **Save nonmatching checks quietly** now lets a person opt into filing complete nonmatches locally. Only that alert rule advances. Manual review still covers those dates. Partial results and unclear titles stay open. Mixed reviews offer selection of just the matching commits, with no automatic attachment.

The controlled test saved an unrelated change, reopened the workspace and received the next day's match without changing either draft. The full suite with `--live-channel` reviewed nine real commits in nrempel/blot. An isolated copy with a nonmatching filter saved eight later commits quietly. An ordinary return check surfaced eight for review. Neither sent a model request. Strict formatting, parsing, project checks and 19 offline host tests passed. The [device checklist](device-checks.md#verify-a-public-change-alert) covers the new controls. Xcode and accessibility review remain queued. No screenshot tour.

## Pick up several updates without losing new arrivals

[Portable CI](https://github.com/nrempel/blot/actions/runs/53110566345) passed on 5e32d56. Reviewed the existing light conversation, channel and worker captures. Kept the single-update shortcut. Multiple results or a result alongside a due item now open a scrollable sheet grouped by request. Decisions lead, then overdue items, interrupted work, upcoming follow-ups and other results. Opening an update returns to its expanded assignment. Marking the displayed updates read leaves decisions in Needs you.

The local suite, 19 offline host tests, strict formatting, parsing and project checks passed. A controlled completion while the sheet was open stayed unread after acknowledging the old list and reopening the archive. Tests rejected stale worker generations, edited reminders and changed channels and owners. Added a native UI test for the blocked task and unread sibling. [Device checks](device-checks.md#local-behavior) remain for navigation, Dynamic Type, VoiceOver and new captures. The existing images do not show the new sheet. No screenshot tour.

## Keep a late browser return separate from token exchange

[Portable CI](https://github.com/nrempel/blot/actions/runs/53111408939) and the [unsigned iOS build and Mac checks](https://github.com/nrempel/blot/actions/runs/53111407360) passed on dab5d68. Rechecked OpenAI’s [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), [error](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) and [preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) guides. Blot now cancels the browser deadline when it accepts a matching callback. Stale listener events cannot interrupt a token exchange or identity verification. Network timeouts still apply.

On Linux, `scripts/test.sh --live-identity` passed. Two anonymous GETs confirmed the public issuer, endpoints, PKCE method, ID token signing method, revocation destination and compatible signing-key metadata. Controlled tests covered preparation, stale browser teardown, callback deadlines and completion on both sides of dismissal. The full local suite, 19 offline host tests, strict formatting, parsing and project checks passed. The [interactive check](device-checks.md#sign-in-without-a-phone) still needs a private session and an eligible account. A signed iPhone, Safari timing check and Xcode build of this change remain outstanding. No hosted tour or account access.

## Plan around a private appointment

[Portable CI](https://github.com/nrempel/blot/actions/runs/53112460720) passed on 48a4b4d. In Plan my day, a selected Calendar copy now starts with **Time only** on. Other follow-ups can also hide their title and source. The draft keeps the times and any known end. A plan containing a private time skips automatic channel history, shared brief and writing preference, and its turn stays out of later automatic history by default. Explicit additions remain visible to the model.

The local suite passed including 19 host tests. Checked mixed selections, missing entries, repeated clock hours and a restored draft through the production serializer with controlled HTTP. The outgoing body included the chosen public title and private interval while omitting the private title, history, preference and shared fact. Formatting, Swift parsing and project checks passed. Pending combined review covers the new switch at large type, VoiceOver, the saved attachment and the context preview. No hosted tour or live account.

## Resolve an overlap from Channels

[Portable CI](https://github.com/nrempel/blot/actions/runs/53113146412) passed on 2e15272. The first conflict now brings Plan my day into Channels with just a count and time. For a one-time follow-up, the phone suggests a later quarter hour outside listed events and occupied deadline minutes. Confirmation shows the original channel, dates, zone and reminder impact. Blot recomputes the proposal before committing and retires the old notification only after saving. No Calendar edits or model calls. This checks the local list only.

Local checks passed including a repeated clock hour, a later deadline in the same minute, contiguous events, a new conflict during confirmation, failed storage, switched identity, mute, relaunch and 19 host tests. Strict lint, Swift parsing and project checks passed. Pending device review covers switch and move button separation, large text, VoiceOver, removal of a real reminder and navigation when the final conflict disappears. No new captures.

## Follow public reads from Working

[Portable checks](https://github.com/nrempel/blot/actions/runs/53113749503) and the [unsigned iOS build and macOS suite](https://github.com/nrempel/blot/actions/runs/53113748874) passed on d4540af. Working now includes public GitHub reads and recently confirmed browser execution. Browser rows show the source domain and confirmation time. A reservation, a future schedule, a paused screen and an uncertain stop stay out of that count. After 90 seconds without a status, the next sidebar refresh routes a running job to recovery. Taps recheck the original job and workspace before opening the channel.

On Linux, `scripts/test.sh --live-channel` recovered 16 public commits and completed five association reads. Checked the active row across a channel change, completion, attachment and relaunch. Offline checks covered attempt replacement, profile changes, stale status, a pending stop and muted automatic reads. Strict lint, parsing, project checks and 19 offline host tests passed. `python3 Host/live_client.py --pair` ran two overlapping Chromium containers. Both finished after the Swift process exited. Swift recovered both jobs after listener replacement, then attached the pages offline in reverse order. The test released both containers and source snapshots. No ChatGPT plan use, phone pairing or screenshot tour. Pending combined review includes the read rows, VoiceOver ordering, large type and navigation during completion.

## Recheck a paused browser when its screen expires

[Portable checks](https://github.com/nrempel/blot/actions/runs/53114862984) passed on a0eed7c. The foreground browser watch can now wait for the approved screen deadline, then check the same job with GET. It checks the grant lifetime, original job, unchanged screen, app state and pending stop. The watch can wait for inspection once. Existing limits on transient status retries still apply. The phone can disable controls at expiry, but freeing the reservation requires a terminal response.

The first local expiry test lacked a host reservation and the listener correctly refused the read. With the test reservation present, the real Swift client made two status reads against controlled loopback receipts and restored the confirmed interruption after restart. No browser commands were sent. The Swift suite, 19 offline host tests, strict formatting, parsing and project checks passed. Nine loopback, 13 private HTTPS and one simulator harness test passed. Seven optional live or QR checks skipped. This was a short controlled deadline. Full four-minute device timing, SwiftUI compilation and visual review remain pending. No hosted tour.

## Ask a dated question about a saved public repository

[Portable CI](https://github.com/nrempel/blot/actions/runs/53115254750) passed on 9b32d27. The follow-up private host suite with `--live --qr` passed all 20 tests, including independent Chromium recovery, selected-screen handback after a listener restart and scheduled read access. This did not exercise a physical phone.

For a plain question such as “What changed in Studio since Friday?” in Studio, the composer now offers a bounded public read of the channel’s saved repository. The review shows the exact window, scope and destination. Check, edit or cancel. Skip check restores the usual composer action. Approval revalidates the question, channel, account and repository. Complete manual reads tied to a saved question appear under Ready for review, including empty results. Partial results stay in Needs you.

The offline suite and 19 host checks passed. Tests cover unrelated questions, missing or changed sources, attached files, duplicate submission, a switched owner, muted results and removed questions. During a live run GitHub started returning 401 across the app and CLI. The read now distinguishes denied access from an invalid name. After access recovered, `.build/check --live-question --live-channel` passed. A real public question restored 40 commits flagged as partial after switching channels and reopening the local workspace. The shorter check returned 16 commits with five successful pull request lookups and complete commit coverage. No ChatGPT request. Lint, parsing and project checks passed. Pending UI review includes the composer action, date layout, VoiceOver, Skip check and returning to a saved question. No tour.

## Refine a saved question while the evidence arrives

[Portable CI](https://github.com/nrempel/blot/actions/runs/53116161255) passed on 25e631c. An explicit correction can now be added to the saved question behind an in-progress or completed public read. The confirmation previews both texts. The original question ID survives progress updates. Approval rechecks the profile, original question, destination, incoming draft and check ID. This changes the local question only. For “Only include checkout changes”, the review can offer matching loaded titles. Only a tap changes the selection.

Local Swift checks, 19 host tests, formatting, Swift parsing and project checks passed. The live question check revised the draft before the read completed, switched channels, restored 40 public commits with partial coverage and attached the result locally to the combined question. The other draft survived. No account, inference or additional read for the correction. Pending combined UI review includes the correction prompt, long questions, title shortcut and VoiceOver. No tour.

## Continue from the end of a long response

The [unsigned iOS build](https://github.com/nrempel/blot/actions/runs/53116160633) passed on 25e631c and [portable checks](https://github.com/nrempel/blot/actions/runs/53116548008) passed on cc2bf84.

Replies to long answers now offer Beginning or End with an exact preview. The ending includes an omission notice within the 6,000-character limit. A live review holds its place until explicitly refreshed, including beyond that limit. Comparison consent remains separate. The original transcript survives interruption and retry.

The local Swift suite and 19 host checks passed along with lint, parsing and project checks. The transport fixture verified the serialized request, Unicode boundaries, stale replacement rejection, full local recovery and retry defaults. No live model request or tour. Pending combined device review includes the picker at accessibility sizes, streaming refresh and comparison consent.

## Keep a question with a private browser read

[Portable CI](https://github.com/nrempel/blot/actions/runs/53117301640) passed on 37a371b. Debug browser reads now offer to save a plain question at reservation time. Only the channel stores the link to Saved Drafts. The host and read ticket never receive the question. Review can restore it and attach the page in one local save while preserving a newer draft. Deleted and changed drafts fail closed. A failed read leaves the saved question available.

Local Swift, 19 host checks, formatting, parsing and project checks passed. The first live host suite passed 18 of 20 checks. Two tests mistakenly attached during recovery before the separate attachment step. After separating the steps, the affected offline and live Wikipedia checks passed, as did the extended scheduled Chromium test with simulated control expiry. Each checked local attachment after client exit, newer drafts in two channels and no automatic send. Device pairing, VoiceOver and accessibility sizes await a combined review. No tour or ChatGPT inference.

## Resume a capped investigation from the last complete portion

[Unsigned iOS build](https://github.com/nrempel/blot/actions/runs/53118182815) and [portable checks](https://github.com/nrempel/blot/actions/runs/53118183286) passed on 1faea16. The corrected live private host suite also passed all 20 checks together, including scheduled recovery and offline attachment.

After a capped channel check, a complete earlier preview can now be marked reviewed while checking the remaining dates. Approval saves the reviewed list and the new pending range atomically. The next read ends at the original boundary and overlaps by one second. No automatic pull lookups or model calls. The original question and newer draft survive. Return settings now show the automatic rule’s actual starting point and any later reviewed period.

Local Swift and 19 host checks, lint, parsing and project checks passed. Tests rejected stale ownership, duplicate submission, partial coverage and a shifted start. After a simulated connection failure, the relaunched client retried only the unfinished dates. On 2027-01-01 around 09:26 UTC, `.build/check --live-split` covered a busy six hours of nrempel/blot. GitHub returned 30 commits in the first half and 25 in the second, matching both local Git counts. This optional live test needs over 40 commits in the preceding six hours. Pending batched Apple review includes the confirmation, date labels, VoiceOver and interrupted continuation. No tour.

## Use the format of an earlier answer

[Portable checks](https://github.com/nrempel/blot/actions/runs/53119203059) passed on cbd37b0. Revisit a particular version from history or a reminder and opt into **Use this format**. Review up to 6,000 characters before preparing the draft. Only the original channel can resolve this version reference. Automatic history skips the source assignment while the sample is attached. Ordinary answer links still require the current generation. The model receives a formatting instruction, with no guarantee that it will ignore the facts in the example.

The local Swift suite including a serialized request fixture, 19 host checks, lint, parsing and project checks passed. Verified draft recovery, removal, deleted revision rejection, scope, truncation and exclusion of sibling work, newer corrections and prior files. No live inference. Pending combined native checks include the reminder path, Dynamic Type and VoiceOver. No tour.

## Find the report behind “Use last Friday’s format”

[Portable checks](https://github.com/nrempel/blot/actions/runs/53119843446) passed on 3c5b56b. The separate public identity check matched OpenAI discovery, PKCE, revocation and signing-key metadata without account access.

A plain message starting with “Use last Friday’s format” can now open a local review before sending. The app uses the prior occurrence of the named weekday in the current zone. It offers only finished versions with a recorded completion time from this channel. The review shows the answer, request, time and version. Attachment rechecks the original draft, workspace, date and excerpt. The original message remains editable. No lookup or attachment sends a model request.

Local Swift, 19 host checks, lint, parsing and project checks passed. Tests cover Sunday across a daylight-saving change, the same weekday a week earlier, start and end boundaries, an earlier revision, ambiguous choices, no matches, changes of draft, owner, day or channel, stale text and restoring a selected example. Pending native review includes the empty result, multiple choices, navigation, VoiceOver and large text. No tour.

## Apple compiler follow-up

[Portable checks](https://github.com/nrempel/blot/actions/runs/53120427627) passed on 63d2619. [Xcode 26.6](https://github.com/nrempel/blot/actions/runs/53120426278) timed out type-checking the concatenated confirmation text for the remaining date range in Sources.swift. Moved that message to a typed String helper and used verbatim Text. No permission or range changes.

## Merge-conflict-proof project file lists

Converted `Blot`, `Share` and `BlotUITests` to Xcode buildable folders (`objectVersion 77`), moved the portable source list to `scripts/portable-files.txt`, and sorted suite registration in `Tests/main.swift` one call per line with matching membership checks. Verified locally on macOS with `scripts/test.sh`, strict `swift-format lint`, unsigned `xcodebuild build-for-testing` and `--tour` launch in an iPhone Simulator; no app behavior changed.

## Self-install on iPhone

Local signing settings now derive the app and extension IDs and the App Group from one bundle ID. The Personal Team switch removes the App Group entitlement and makes the Share extension report that sharing is unavailable. Widgets, iCloud sync and remote push aren't implemented.

On macOS with Xcode 26.6, the doctor setup checks, portable suite, strict Swift lint, unsigned build-for-testing and free-team simulator build with a placeholder Team ID passed. The fictional chat rendered and its composer routing and draft-continuity UI test passed on an iPhone 17 simulator running iOS 26.5. Physical-device installation, signing, the system Share sheet and live ChatGPT remain unverified.

## Keep concurrent answers out of a correction

[Xcode 26.6](https://github.com/nrempel/blot/actions/runs/53120826092) and [portable checks](https://github.com/nrempel/blot/actions/runs/53120826922) passed on 471222a after the Sources.swift change.

The task picker now freezes automatic history and shared background when opened. A correction uses the selected worker’s latest text. If another eligible answer finishes, **Review with new answers** opens a fresh review for a new question. Withdrawing previously included context prevents dispatch before cancellation of an active worker.

Local Swift checks inspected outgoing messages for a new question, a correction and an explicit refresh followed by a second completion. Both withdrawal paths preserved the draft and kept the target running. All 19 host checks, lint, parsing and project checks passed. Pending native checks include VoiceOver focus, large text and the transition to review. No live inference or screenshot tour.

## Find work scheduled on a paired computer

[Portable checks](https://github.com/nrempel/blot/actions/runs/53121895762) passed on 06bf69e. In the developer browser flow, Channels now groups confirmed future reads under **Scheduled reads**, earliest first. The rows show the channel, public domain and local time with zone. A due read awaits confirmation before the existing stale-status check moves it to Needs you. Opening a row returns to the original channel, with the original job and account checked again.

Local Swift checks covered unconfirmed requests, relaunch, time order across channels, stop requests, account and archive changes, and the 90-second transition. All 19 host tests, Swift lint, parsing and project checks passed. Pending native checks include Dynamic Type, time zone, VoiceOver and tapping a row while a result arrives. No hosted tour or new remote permissions.

## Ask the original question about a page change

[Portable checks](https://github.com/nrempel/blot/actions/runs/53122349996) passed on 3c59a36. **Ask about changes** now opens with the question saved with the incoming browser read when available. Choosing **General comparison** leaves the saved question linked. Preparation verifies the original draft identity, both captures and the current composer before saving locally. Both pages remain available.

Local tests covered both choices through relaunch, identical text in unrelated drafts, edits during review, retention of the newer draft and the exact question and evidence in the model input. The Swift suite, 19 host tests, strict lint, parsing and project checks passed. No live model request. Pending device checks include the question menu, VoiceOver and large text with both copies present.

## Route a correction to the right investigation

The [unsigned iOS build and Mac tests](https://github.com/nrempel/blot/actions/runs/53122818625) and [portable checks](https://github.com/nrempel/blot/actions/runs/53122819838) passed on 26cad2c. Its signed-out live channel check recovered 18 commits and five association reads. Public OpenAI discovery and signing-key metadata matched.

A correction such as “Only include checkout changes” now opens a local review from the send control when an eligible GitHub or paired browser question exists. Each option shows the combined text and source. Updating one question preserves the read and the other drafts. **Keep separate** returns to the composer and the next send can still choose a running worker.

Local Swift and 19 host tests passed, including simultaneous questions, stale account and stop checks, relaunch and separate request isolation. The live public check restored the revised question with 40 commits and marked coverage partial. Lint, parsing and project checks passed. No live model or account access. Pending combined native checks include the review sheet, large text, VoiceOver labels, cancellation and a completion during review. No tour.

## Stop a read without stopping a parallel answer

[Portable checks](https://github.com/nrempel/blot/actions/runs/53123700315) passed on 859ba3a. Channel stop commands now offer active GitHub checks and pending browser jobs alongside chat workers. The chooser checks the account, channel, command and read identity again. GitHub stops retain commits already received and leave future checks enabled. A browser choice opens existing controls or pairing in the developer flow. A job ID remains available for computer-side recovery. Opening controls issues no remote stop.

Local Swift checks cancelled a suspended pull request lookup, recovered the commit and saved question after relaunch, and completed the concurrent chat without a browser stop. Edited commands and switched owners were rejected. The 19 host tests, lint, parsing and project checks passed. Pending native checks include dismissal into browser controls, expired credentials, large text and VoiceOver. No screenshot tour or signed-in model request.

## Resume only the remaining pull request lookups

[Portable checks](https://github.com/nrempel/blot/actions/runs/53124320625) passed on 243a0ce. A stopped manual investigation with a saved commit list or an unavailable lookup now offers **Resume pull request checks**. The confirmation identifies the outstanding commits from the first five. Continuing creates a fresh attempt with the original evidence and question. Completed lookups stay intact. Automatic checks, partial commit lists, narrowed selections and edited previews are excluded.

The offline suite and `scripts/test.sh --live-resume` each verified a single commit list read, one completed lookup, explicit interruption, workspace reload and four remaining lookups while another channel was open. Verified all five IDs in order, preserved drafts and no automatic attachment. The public test uses a fixed period in nrempel/blot. No account or model request. The 19 host tests, lint, parsing and project checks passed. Pending native review includes confirming, cancelling, deselection, large text and VoiceOver. No screenshot tour.

## Plan the day and catch up from the first conversation

The [iOS build and Mac checks](https://github.com/nrempel/blot/actions/runs/53125038988) and [portable checks](https://github.com/nrempel/blot/actions/runs/53125039910) passed on 5c7ad62.

In the first channel a standalone “Plan my day” or “Catch me up” opens the corresponding local review. Nothing starts selected. The existing selection and time-only controls still apply. **Use chat** restores ordinary sending for the same draft. Preparing replaces only the exact shortcut in the same account and channel. The empty planner can add a follow-up through the existing brief editor. The empty views use the ink character and respect Reduce Motion.

The local suite covered both paths, relaunch, matching, edited messages, other channels, muted results, account switching and private event text. All 19 host tests, lint, parsing and project checks passed. Pending combined native review includes the sun and quotation mark controls, empty states, returning from the brief editor, VoiceOver, Reduce Motion and large text. No model request or screenshot tour.

## Plan around one commitment and reschedule overdue work

[Portable checks](https://github.com/nrempel/blot/actions/runs/53126210359) passed on d760df6. **Plan my day** now accepts one to eight items, including a single private time block. A one-item draft asks for a next step and avoids guessing the purpose of a private block. The first conversation can add a follow-up from the planner even after the list appears.

Overdue one-time follow-ups now offer a local deadline suggestion. Confirmation rechecks the account, entry, due time and visible schedule. A changed or elapsed suggestion cannot move the deadline. Calendar copies, Calendar handoffs and repeats stay excluded. The original alert is cleared only after the new time saves.

The local suite passed including a single-item time-only request after relaunch, overlapping appointments, an occupied quarter hour, stale review and unrelated draft preservation. Strict lint, parsing, project checks and all 19 host checks passed. Pending combined native review covers the single row, adding a second item, accessibility sizes, VoiceOver and confirming the alert warning. No hosted tour.

## Keep a reminder when moving a deadline

[Portable checks](https://github.com/nrempel/blot/actions/runs/53126796275) passed on 7a35fb7. **Move and alert me** now checks permission before moving, revalidates the suggested time and requests one reminder for the saved deadline in its original channel. **Move without alert** retains the quiet path. A scheduling error after saving leaves the deadline in place with an explicit warning. A changed notification target is retired after an in-flight request.

The local Swift suite tested seven paths with controlled notification callbacks, including permission refusal, a schedule change, account retirement, elapsed time, an unconfirmed alert and replacement during delivery. It verified persistence before scheduling and rejected replay. All 19 host checks, strict lint, parsing and project checks passed. Device delivery, VoiceOver, large text and the permission prompt remain pending. No tour.

## Keep the browser handoff visible

[Portable checks](https://github.com/nrempel/blot/actions/runs/53127338137) and the [native build](https://github.com/nrempel/blot/actions/runs/53127336409) passed on 28f99b4, including the latest planner changes.

The private browser experiment now shows a pending start in the channel preview through relaunch. A local reservation awaits confirmation. A host acknowledgment says the request was accepted. Only a running receipt or confirmed handback can put the browser in Working. The detail view dates the last observation. An overdue schedule awaits confirmation, then moves to Needs you when stale. A receipt more than five seconds ahead of the local clock also prompts a status check. The short tolerance avoids false alarms when rendering a timestamp sampled just before the receipt arrived.

Pending combined device review covers switching channels during a slow submission, waiting past the scheduled time, and checking status at accessibility sizes. No new hosted tour or live private pairing.

The local suite passed for reservation and acceptance across relaunch, muted and archived previews, mismatched owners, draft preservation, the 90-second threshold, clock rollback and handback. All 19 host checks, strict lint, Swift parsing and project checks passed.

## Alert for one saved response while away

[Portable checks](https://github.com/nrempel/blot/actions/runs/53128469595) passed on 975543b. The private continuation check now offers a separate, default-off notification for the selected response. The user must first opt into [brief iOS execution time](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time). Only a saved result, partial answer or blocker for that generation can request the generic alert while away. Returning before completion, muting or losing the time grant retires the option. This grants no new tools or requests.

Controlled streams verified saved destinations during notification submission, a paused sibling, a blocked tool call, permission denial, a late grant after stopping, muting, returning and expiration. The local suite, 19 host checks, strict lint, parsing and project checks passed. [Device checks](device-checks.md#optional-alert-while-away) still require a private login, actual iOS time and notification delivery, plus VoiceOver and large text. No new native build or tour.

## Ask for a decision before a sibling finishes

[Portable checks](https://github.com/nrempel/blot/actions/runs/53128995277) passed on 7f0fefa. Expanded assignments offer two one-shot notification choices. **Only if needed** opens the first blocked worker or partial answer while a sibling continues. Success stays quiet. **When all finish** preserves the grouped result. Both choices apply to the reviewed attempts in this session while working in a different channel. The permission callback rechecks ownership, channel, mute, archive and attempt state. A stale or competing callback cannot replace an active choice.

The [device walkthrough](device-checks.md#one-result-alert) covers banner timing, sibling progress and quiet completion. Actual iOS delivery, VoiceOver and the alert layout still need private device review.

The local suite passed with controlled parallel responses, a blocked review before primary completion, partial-result routing, archive and current-channel suppression, draft preservation and no second alert. All 19 host checks, strict lint, parsing and project checks passed.

## Bind streamed answers to the response that started

[Portable checks](https://github.com/nrempel/blot/actions/runs/53129530571) and the [native build](https://github.com/nrempel/blot/actions/runs/53129530140) passed on ccd947e. Rechecked the [plan restrictions](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [streaming events](https://developers.openai.com/api/reference/resources/responses/streaming-events), [function calling](https://developers.openai.com/api/docs/guides/function-calling) and [stateless reasoning replay](https://developers.openai.com/api/docs/guides/reasoning) documentation.

Each HTTP stream now checks the response ID in memory before accepting a completion or passing a tool request to the device. Missing IDs after an identified start and changed IDs interrupt the stream. Streams with no ID throughout still require the existing content checks. A fresh HTTP request after a tool starts a new identity check. The app preserves partial text and rejects incomplete reasoning items, inconsistent completions and mismatched search evidence. A provider denial still takes priority so a limit pauses the plan.

The local suite, 19 host checks, strict lint, parsing and project checks passed. Controlled streams covered crossing IDs, missing IDs, a changed ID on a plan denial, a successful two-request tool exchange and interrupted text. Live public discovery and signing key metadata matched. OpenAI Docs MCP returned 10 distinct pages and a correctly marked 8,000-byte partial excerpt. No authenticated inference, device login or simulator tour.

## Choose evidence beyond the first excerpt

[Portable checks](https://github.com/nrempel/blot/actions/runs/53130635001) passed on 138330f. The OpenAI Docs picker now splits a selected page at character boundaries, preferring nearby line breaks. Filter on this iPhone or step through excerpts without any additional MCP request. The selected text, page link, read time and position survive attachment. Other excerpts and filter terms stay out of the archive and the model input. Filtering checks excerpts independently, so a phrase split across a boundary may need shortening.

Live OpenAI Docs MCP returned ten distinct pages for “streaming responses”. A local filter on the first result found the last of 287 excerpts. Controlled checks covered Unicode boundaries, empty content, an untrusted instruction in an excluded excerpt and a later selection after encoding and decoding. [Native review](device-checks.md) still needs the keyboard, large text, both arrows, VoiceOver and restoring the exact attachment after relaunch. No new native build or tour.

The first live run timed out in a separate cancellation test before it reached Docs. That test now waits for the pull request lookup to start before stopping it. The local suite, all 19 host checks and three consecutive repeat Swift runs passed, along with strict lint, Swift parsing and project checks.

## Preserve the search boundary across replies

[Portable checks](https://github.com/nrempel/blot/actions/runs/53131459413) passed on 27b3a31. The private cited search check already sent only the public question. Short replies could previously add unrelated recent messages, shared brief entries and writing preferences. Search threads now skip that automatic context on every generation, including retries. Every follow-up opens the message review. The previous answer can be removed from one outgoing request while its original links stay in the thread. Fresh search still requires separate consent.

Controlled streams verified the serialized request input against both reviews, including one with citations and one without the previous response. Cancellation, duplicate confirmation, relaunch and a separate channel draft were checked. The full local suite, all 19 host checks, lint, parsing and project checks passed. [Private search verification](device-checks.md#optional-cited-search-check) still needs an eligible account, live citation checks and native accessibility review. No tour.

## Change a channel responsibility from the composer

[Portable checks](https://github.com/nrempel/blot/actions/runs/53132001422) and the [native build](https://github.com/nrempel/blot/actions/runs/53132000180) passed on 4256454. Type “Change your role to…” or “Update your role to…” in a plain draft to review a local edit. The sheet shows the prior wording, requires a choice when multiple responsibilities exist and uses the selected role’s sharing setting until changed. The first role defaults to private. Replacing one preserves the others. Use chat instead leaves the message in the composer. No search, inference, connection or schedule starts on save.

The local suite checked creation, several roles, missing and stale targets, account and draft changes, attachments, duplicate confirmation, relaunch and ordinary request input after replacement. All 19 host tests, strict lint, Swift parsing and project checks passed. Pending combined review covers the signed-out composer, role selection at large type, VoiceOver, keyboard dismissal and Use chat instead. Recognition currently covers explicit English prefixes. Other wording can be edited in Channel brief. No hosted tour.

## Respect a renewal delay across workers and launches

[Portable checks](https://github.com/nrempel/blot/actions/runs/53132962692) passed on 25d8cae. Rechecked OpenAI’s [OAuth flow](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [account renewal](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) and [recovery codes](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery). After a generic HTTP 429 or server failure during refresh, a valid Retry-After deadline now survives with that account’s registration. Workers wait for a deliberate retry. The app never schedules a resend. The existing 1–3,600 second range now accepts a standard GMT date too. Explicit plan limits keep their separate pause.

The local suite exercised 429 and 503 responses, an immediate second attempt, reopening from serialized credentials, sign-out while delayed and later successful renewal. All 19 host checks, parsing, project checks and strict lint passed. Live discovery, PKCE, signing-key metadata and the revocation endpoint matched. Identity verification and rotation used disposable credentials. An eligible account and private iPhone still need to prove real consent, Keychain persistence and live plan requests. No hosted tour.

## Carry a question from the share sheet into a channel

[Portable checks](https://github.com/nrempel/blot/actions/runs/53133554325) passed on 4f55ae9. The share extension accepts a separate optional question. Attach restores it as editable draft text. Save & Attach keeps the reviewed previous draft in the same channel before switching. An empty question leaves existing wording alone. No channel list or history goes to the extension. Saving and attaching start no worker.

If Safari provides a nonempty highlight, the script offers a bounded selection from one visible article block. It skips unsupported selections instead of widening them to the article. Blocks containing hidden descendants are omitted. The extension still defaults to link only.

Local Swift checks passed for relaunch, changed and duplicate drafts, workspace isolation, an occupied inbox and a hostile article excerpt. All 19 host tests, lint, Swift parsing and project checks passed. Tests/article.py passed in Chromium with a local page, including hidden and editable content, an oversize selection and a Unicode selection. The [device checks](device-checks.md) still need Safari, App Group entitlements, large type and VoiceOver. No hosted tour.

## Keep the requested time when revisiting a result

[Native build](https://github.com/nrempel/blot/actions/runs/53134128056) and [portable checks](https://github.com/nrempel/blot/actions/runs/53134129352) passed on 36f6d52 including the share extension changes.

Weekly phrases now carry an explicit clock time and optional region or UTC into the existing version review. The review shows the next alert in both zones when they differ. A spring-forward gap must not permanently shift the time in the picker. The notification still opens the saved request for review. No model or network work is scheduled.

Local scripts/test.sh, Swift parsing, lint and project checks passed. Cases cover noon, midnight, AM/PM, 24-hour times, invalid input, mismatched zones and a missing Sunday wall time. Verify cross-day previews, delivery and VoiceOver in the next combined device review. No new hosted Mac run.

## Surface missed work when someone asks for a catch-up

[Portable checks](https://github.com/nrempel/blot/actions/runs/53134819893) passed on b6d9c85. Previously the first conversation could say “All caught up” during a failed check. Catch Up now puts local shortcuts to blocked and interrupted work, overdue follow-ups, partial evidence and ready reviews ahead of selectable answers. It uses the sidebar's validated destinations. No permission to select an answer is inferred from the presence of a shortcut. Only shared answers enable summary preparation.

Local scripts/test.sh passed including checks for a failed and interrupted read, changed targets, a pending browser page, overdue transitions, muted and archived channels and an empty summary selection. Lint, Swift parsing and project checks passed. Check ordering, live navigation, VoiceOver and the three-row expansion in the next combined Apple review. No hosted tour.

## Recover the question after the computer confirms a missed read

[Portable checks](https://github.com/nrempel/blot/actions/runs/53135325710) passed on aab28e4. A terminal browser failure now retains the ID of the saved question. The original channel can reopen it after review, moving an existing plain draft into Saved Drafts and clearing the notice in one local checkpoint. Removing the saved question also removes access from the notice. Reopening never reconnects, submits a replacement job or sends a message.

Local scripts/test.sh, lint, Swift parsing and project checks passed. Coverage includes relaunch, duplicate wording, a changed account, an attachment and edits after review. The private browser still requires a developer setup. Verify the notice and draft swap with VoiceOver and a real paired phone in the next device review.

## Pause an ineligible workspace without repeating sign-in

[Native build](https://github.com/nrempel/blot/actions/runs/53135898517) and [portable checks](https://github.com/nrempel/blot/actions/runs/53135890212) passed at 0e9f30c. All 20 private host tests passed locally with live Chromium and QR support, including recovery of two independent reads and a paused browser after listener restart.

Rechecked OpenAI’s [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), [preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) and [recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) guidance. An explicit workspace eligibility denial now prevents new requests and tool continuations across that workspace. A different channel cannot bypass it. Preserve credentials and offer account selection. Require an explicit model check after eligibility changes. Keep separate usage limits and never repeat the rejected message.

Local scripts/test.sh, strict lint, parsing and project checks passed. The new tests cover structured and generic 403 responses, switching channels during a request, relaunch, empty and rejected catalog checks, and an overlapping limit. The live public identity check matched discovery, PKCE, revocation and signing key metadata. The signed callback, account switch and real plan grant still need device verification. No hosted Apple run for this change.

## Space out follow-ups across the day

[Portable checks](https://github.com/nrempel/blot/actions/runs/53136846252) passed at 6b39d4f. Plan my day now offers later quarter hours for overdue deadlines and conflicts throughout the day, including those behind an earlier overlap between fixed events. Suggested times are distinct. Each proposal respects the original deadlines so the person can choose any subset.

Space out follow-ups starts with nothing selected. Recheck each reviewed move and save all changes in one local checkpoint before retiring the selected alerts. Individual moves still offer a new alert. No model call, Calendar change or new notification comes from a batch.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Verified later conflicts, two deadlines across channels, an intervening event and deadline seconds apart, stale selections, duplicate moves, save failure, relaunch and reminder IDs. Check the warning, partial selection and VoiceOver at large sizes during the next combined Apple review. No hosted Mac run.

## Verify a chain of calculations in a single worker call

[Portable checks](https://github.com/nrempel/blot/actions/runs/53137639456) passed on 13af959. Rechecked OpenAI’s [plan route](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference), [preview restrictions](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) and [function schemas](https://developers.openai.com/api/docs/guides/function-calling). A worker can now request up to six related decimal operations in one namespaced function. The receipt and tool response show the substituted equations in order. The two-request ceiling stays unchanged. No evaluator or external calculation service is involved.

Local scripts/test.sh, strict lint, parsing and project checks passed. A controlled stream verified the saved subtotal, tax and total before the second request. Invalid steps produced no receipt and no follow-up. Checks include old receipts, percentage results, forward references, input bounds, rounding and divide-by-zero. Verify model acceptance, actual tool choice and reading order with an eligible account and VoiceOver.

## Turn two completed answers into a decision draft

[Native build](https://github.com/nrempel/blot/actions/runs/53138261742) and [portable checks](https://github.com/nrempel/blot/actions/runs/53138255004) passed at e155d5d. After both workers finish, Weigh both answers shows the two numbered excerpts and an editable question. Preparing keeps both original threads intact, saves any current plain draft and attaches links to the exact answer versions in a single local checkpoint. Private time-only plans stay out of the shortcut.

Quoting either answer now excludes the original pair from automatic recent messages. This avoids duplicating both results and keeps a removed sibling out of the request while the other remains attached. Other eligible history stays available. Preparing starts no model request.

Local scripts/test.sh, lint, Swift parsing and project checks passed. Verified partial and stale results, a changed account, long excerpts, relaunch, ordered model input, removal of either quote and attachment isolation. Check the sheet with VoiceOver, keyboard and large text in the next combined visual review. No hosted Apple run.

## Save several next steps from one answer

[Portable checks](https://github.com/nrempel/blot/actions/runs/53139111724) passed at 4f70994. Select several keeps two to eight passage choices across searches. Review shows their original order and suggests separate deadlines around known planner items. Changing the selection preserves explicit edits on retained passages. Save rechecks the source version and channel and commits all private entries together without sending a request, setting alerts or editing Calendar.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Covered repeated text, selection changes, stale versions, account changes, calendar overlaps, invalid edits, storage failure, relaunch and source deletion. Include Back, search, VoiceOver, large text and the keyboard in the next combined Apple review. No new hosted tour.

## Recover an independent read beyond pairing expiry

[Portable checks](https://github.com/nrempel/blot/actions/runs/53140054852) passed on 5e2591e. A private computer can offer both independent scheduling and extended read-only recovery. When the person also enables Reconnect after closing, the original listener accepts a job-specific GET key until one hour after the chosen time. Closing the listener ends that access. The approved process can still archive the result for manual reconnection.

Local scripts/test.sh, strict lint and all 21 private HTTPS checks with live Chromium and QR passed. A Swift reservation client exited before dispatch. After evidence landed without polling, the listener clock advanced past control expiry. The saved key recovered the page in the original channel without disturbing the open draft. Stop, an expired control key and a read at the final deadline were denied. Separate tests covered two independent results after container removal and inspection handback after listener restart.

This used localhost TLS, a pipe in place of Keychain and public pages. Check the longer opt-in path over a private network with a real Debug iPhone. No automatic AI requests, fresh starts, hosted computer provisioning or release access.

## Reopen an independent result after the pairing process closes

[Native build](https://github.com/nrempel/blot/actions/runs/53141004846) and [portable checks](https://github.com/nrempel/blot/actions/runs/53141005579) passed on ccd5dd8. For opted-in independent reads the computer now saves a private verifier bound to the original machine name and confirmed reservation. The owner can reopen one or two remaining status windows with [--restore-return](../Host/README.md#reopen-a-read-only-window). Each expires at its original deadline. The separate listener has no pairing or control handlers. A failed verifier save leaves the accepted job and active window intact.

All 22 local HTTPS tests with live Chromium and QR passed. A fresh status-only process returned identical evidence using the original key and a new Swift client recovered it into the original channel. Two real reservations survived their pairing process ending. Checked independent expiry, swapped records, wrong machine, credentials and operations. Added a further test covering opt-out and failed persistence and reran the offline suite (15 passed, eight live or QR checks skipped). Nine loopback checks, the simulator transport test, project checks and Swift UI source parsing and lint passed.

The test used private pipes and local TLS. Check a real Tailscale device, Keychain recovery and the revised helper text in the next combined review. Restoring the listener requires a local command. It never restarts a waiting process or approves more work.

## Leave approved results available without an open pairing terminal

[Portable checks](https://github.com/nrempel/blot/actions/runs/53142270326) passed at 55c19c7. After one or two independent reservations with phone recovery, the operator can type [keep](../Host/README.md#leave-results-available-after-closing-the-terminal) to end pairing and leave only GET access on the same private port. It expires per job. Ending one window removes its verifier, leaves its work intact and preserves the other window. The detached listener exits when none remain. Swift now uses the reduced key for independent status checks even while the original control grant is in memory.

All 25 private HTTPS tests with live Chromium and QR, 19 job checks, nine loopback checks, the simulator transport test, scripts/test.sh and strict lint passed. The pairing listener closed before dispatch. A fresh Swift process retrieved the real result after the browser saved evidence without polling. Repeated the two-job revocation and live browser checks with the rebuilt client and verified container cleanup.

This is a local private-host experiment with manual approval and no service installation. Check device Keychain, Tailscale, transition during active polling and the updated help in the next combined device review. Stop controls require the computer after handoff even if a still-open phone shows its original control until expiry. No new Apple run.

## Refresh browser controls after handoff

[Portable checks](https://github.com/nrempel/blot/actions/runs/53143402530) passed at b469536. Opening an independent job checks its current access before showing Stop. The background listener marks its replies as status-only. Once observed, Blot hides Stop for that connection and directs the person to the computer. A fresh pairing can still have control. If the sheet stays open across handoff, the change becomes visible at the next status check or direct refusal.

A read-only refusal to the current DELETE clears its saved stop marker. A missing reply, unrelated status read or unmarked error cannot do so. A pending stop blocks duplicate requests. Local scripts/test.sh, strict lint, project validation and three targeted localhost HTTPS checks passed. Verified persisted state after refusal, unchanged drafts, separate pairing identity, and read-only headers during individual revocation. Check live sheet transitions and the timing of physical device handoff in the next Apple review. No hosted tour.

## Recover a dropped signing-key read without replaying the code

[Portable checks](https://github.com/nrempel/blot/actions/runs/53144025708) passed on 858eb06. Rechecked OpenAI’s [sign-in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [sessions](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) and [recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) guides. Kept the exact IPv4 loopback callback. Only the public key GET can repeat once during identity verification. Bounded delays, cancellation and certificate errors are covered in the [provider notes](providers.md).

Local scripts/test.sh --live-identity, strict lint and project checks passed. The controlled journey dropped a key read after the second of two code exchanges, recovered on the third total key read and continued to model discovery, streaming, tool output and sign-out. The public discovery and signing-key reads used no credentials. The live check now uses the production key loader. Safari cancellation, an eligible account grant, Keychain and live plan inference still require private Apple testing.

## Set a weekly opening time for approved public checks

[Native build](https://github.com/nrempel/blot/actions/runs/53144976289) and [portable checks](https://github.com/nrempel/blot/actions/runs/53144977767) passed on d0ed9c6. Channels with an approved public return check can choose Frequency or confirm “Check every Friday at noon”. Weekly eligibility keeps its selected time zone. A late check returns to the weekly clock, subject to the daily minimum and pauses. Missed periods use the original coverage boundary. The choice changes no background, source, notification or model permissions. Daily behavior remains the default.

Local scripts/test.sh and scripts/test.sh --live-channel passed. With controlled wake times the real public read saved nine baseline commits, made no early request and surfaced six later commits in the original channel without a model request. Verified next week's UTC target, a late read over the spring clock change, the repeated fall hour, stale approvals, daily reset and relaunch. Strict lint, Swift parsing and project checks passed. Check the picker, localized day and zone labels, Dynamic Type, VoiceOver and delivery timing in the next combined Apple review. iOS wake timing remains unverified. No hosted tour.

## Return to a reviewed answer each day

[Portable checks](https://github.com/nrempel/blot/actions/runs/53146146110) passed on a62942b. “Do this every day” and “Run this daily at noon” now open a reminder review for the completed answer and its corrections. Once, Daily and Weekly share one notification identifier per request. Daily uses [Apple’s repeating calendar trigger](https://developer.apple.com/documentation/usernotifications/uncalendarnotificationtrigger) without a weekday. Reopening a weekly alert preserves its day. Repeating alerts arrive even without changes. They grant no background source or model access.

Local scripts/test.sh, strict formatting, Swift parsing and project checks passed. Tests cover daily and weekly calendar fields, time zones, spring-forward gaps, ambiguous instructions and retained corrections. The next device review should check actual delivery, VoiceOver, replacing an existing alert, and version recovery after a later correction. No screenshot tour.

## Distinguish overlapping replies from two saved answers

[Portable checks](https://github.com/nrempel/blot/actions/runs/53146858961) passed for fcee186. In a private simulator observation, pair-responding requires two response starts in one assignment with both workers still running. Separately, pair-restored requires both completed answers and an exact readback of the turn. The launcher observes only empty files with fixed names. Test one pair per launch because the files carry no correlation identifiers. Neither marker establishes remote execution timing or a successful relaunch.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Missing starts, stale generations, an unfinished reply and a second answer absent from disk fail the corresponding checks. These tests use controlled workers. Real plan consent, live independent replies, targeted steering and relaunch still need a private walkthrough. No live grant or simulator run.

## Let two open replies share the same brief iOS allowance

[Native build](https://github.com/nrempel/blot/actions/runs/53146868051) passed on fcee186 and [portable checks](https://github.com/nrempel/blot/actions/runs/53147237068) passed on e49d682. Under the private continuation flag, choose one reply or explicitly include its independent review after both response starts. Either thread can revoke the permission. One shared UIKit allowance shrinks to the remaining attempt when the first finishes. No extra time is requested. Other work pauses. Alerts remain limited to a single reply. Ordinary builds still pause on leaving.

Rechecked the [plan exclusions](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) and [UIKit time limits](https://developer.apple.com/documentation/uikit/extending-your-app-s-background-execution-time). No background API field, additional model round or tool execution while away. Local scripts/test.sh, Swift parsing, strict lint and project checks passed. Controlled streams covered both completion orders, expiry after one answer, a stale second generation, stopping the review, preserved partial text, unrelated work and no implicit alert. Check both consent choices, expiration, screen lock and relaunch with live replies in the next private device review. No hosted simulator run.

## Explain a held device tool in the interrupted reply

[Portable checks](https://github.com/nrempel/blot/actions/runs/53148003676) passed for 44470c2. A request for a device clock or calculation received while away now explains why the tool did not run. The saved reply offers Review retry. This is a fresh plan request after approval. Blot does not save or replay the provider call ID or run tools while away.

Local scripts/test.sh, strict lint, Swift parsing and project validation passed. Controlled clock and calculator streams verified the saved explanation, no tool receipt, no second network round and completion of the unaffected reply. A live plan and device are still needed for the private continuation walkthrough.

## Keep a correction as the channel’s writing preference

[Portable checks](https://github.com/nrempel/blot/actions/runs/53148254722) passed on c4f0940. Short English writing directions can surface an optional shortcut after a finished reply. Expand an ordinary assignment to choose other wording. The editor shows the previous preference and channel, lets you revise the text, and requires confirmation before replacement. A saved rule shows its exact wording and Undo. No access, tool permission or source binding changes. The shortcut excludes isolated threads.

Local scripts/test.sh, strict lint, Swift parsing and project validation passed. Tested channel, account and generation mismatches, one-off instructions, write failure, restoring a prior source, relaunch and a newer edit before Undo. Check the sheet, keyboard, disclosure state, VoiceOver, expanded text and undo placement in the next combined visual review. No new captures.

## Retire a cancelled browser attempt in the session coordinator

[Portable checks](https://github.com/nrempel/blot/actions/runs/53148970438) passed at 52ce482. The listener previously closed on cancellation but the session actor retained the pending state until another authorization or sign-out. Ending the login now retires the matching pending state. A stale preparation also releases its state. An accepted callback finishes its exchange before normal teardown. Cleanup cannot retire another account, a newer attempt or an exchange in progress.

Local scripts/test.sh, strict Swift lint, parsing and project checks passed. Controlled tests rejected a cancelled callback before any exchange, repeated cleanup, wrong account and stale cancellation. The offline loopback denial also released the pending state before the rest of the journey. This does not resolve or explain the unverified native Safari Close tap. No hosted sign-in attempt or live plan use.

## Compare a chosen passage from two returned pages

[Native build](https://github.com/nrempel/blot/actions/runs/53148978677) passed at 52ce482 and [portable checks](https://github.com/nrempel/blot/actions/runs/53149344245) passed at 96947d6. Ask about changes now supports a literal, case-insensitive phrase search in both captured bodies. Pick a match separately in each copy. The preview includes the phrase, titles, source, times, match numbers, nearby text and any truncation warning. A missing match is scoped to the captured body. Preparing the question keeps both originals, makes no new request and preserves the 32 KB attachment limit.

Local scripts/test.sh, lint, parsing and project checks passed. Tests cover punctuation, Unicode, independent selections, absent text, cut-short copies and the exact restored draft. Host/live_client.py --pair ran against IANA and Python.org. Two distinct Chromium containers overlapped and both finished after the Swift process exited. Fresh grants recovered the same jobs, both viewports survived, and the two drafts received their own attachments offline in reverse order. This exercised local loopback on Linux. No hosted VM, iPhone pairing or plan grant was used. Check the phrase field, match steppers, keyboard and VoiceOver in the next combined native review.

## Keep checking through the host’s collection window

[Portable checks](https://github.com/nrempel/blot/actions/runs/53150108919) passed at d9f9cdc. A foreground browser watch used to spend about 47 seconds waiting between successful status reads. The independent host can collect results for 120 seconds. The watch now allows 134 seconds of waiting, with intervals growing to 15 seconds. A future due time does not consume the normal polling budget. No new access is granted. Errors still share the two-retry limit, and only the existing job’s status is requested.

Local scripts/test.sh, lint, parsing and project checks passed. BLOT_SLOW_READ=1 python3 Host/test_loopback.py passed all nine tests in 77 seconds. After the Swift process restarted, one controlled listener returned an outage, nine running responses and the finished receipt. The other returned immediately. The test confirmed exactly two starts, independent recovery, no extra checks of the finished sibling and both drafts attached offline in reverse order. Clock-driven checks also verified grant expiry, due-time waiting and terminal outcomes. Device scheduling remains unverified.

## Catch up where the work happened

[Portable checks](https://github.com/nrempel/blot/actions/runs/53150593437) passed on 8672b3c. “Catch me up here” scopes outstanding decisions and finished answers to the current channel. Outside the first conversation, “Catch me up” does the same. The original first-channel shortcut and sidebar keep their shared scope. Since you left offers a review of multiple finished answers tied to the exact updates shown. Choose up to four, review the excerpts and prepare a draft in place. Nothing sends, marks updates read or changes sharing permission.

Local scripts/test.sh, strict lint, parsing and project checks passed. Tests cover unshared channels, cross-channel rejection, a changed draft, switching channels, muting, later arrivals, acknowledgement and restoring private references and drafts. Check the sheet navigation, VoiceOver selection order and empty states in the next combined visual review. No screenshot tour.

## Continue a question from the last review

[Portable checks](https://github.com/nrempel/blot/actions/runs/53151368216) passed on 290008b. The [unsigned Xcode build](https://github.com/nrempel/blot/actions/runs/53151376083) compiled the app and UI tests at that revision without launching a simulator. “What changed since my last review?” now uses the saved public repository and the channel’s complete review history. The proposal holds the displayed dates fixed and explains when an earlier gap takes priority. Changes to the reviewed boundary invalidate the proposal before a request. The [commit list](https://docs.github.com/en/rest/commits/commits#list-commits) uses UTC seconds. Overlapping the boundary by one second can return a familiar commit, so the review checks IDs against the local history while fetching current public pull request links.

Local scripts/test.sh, strict lint, parsing and project checks passed. The opt-in --live-question run against nrempel/blot restored seven baseline commits and ten in the following window with complete coverage. The separate today query stopped at 40 and reported partial coverage. Fixtures verified a repeated ID, a gap, stale confirmations in both directions, relaunch and preservation of an unrelated draft. No account, model call, automatic grant or screenshot run. The confirmation and source editor still need a combined device review.

## Recover a scheduled browser read after an early outage

[Portable checks](https://github.com/nrempel/blot/actions/runs/53151892807) passed on cdfe820. The [Xcode build and macOS checks](https://github.com/nrempel/blot/actions/runs/53151376083) completed successfully on 290008b.

Previously, reopening Blot before a scheduled read during a brief network outage could exhaust the two quick retries and lose the check at the scheduled time. An active watch now keeps that one check for a future read within the grant. The details show the time and offer **Check now**. Only a transient status failure qualifies. Invalid responses, cancellation, TLS failures, immediate jobs and expired access get no extra attempt. The watch checks the original ID and cannot start the job.

Local scripts/test.sh, strict lint, parsing and all ten loopback tests passed. A controlled local listener failed three status reads and returned a fixture at the scheduled time on the fourth GET. No submission reached the listener. A second Swift process attached the result offline and restored the saved question, preserving the other channel’s draft. This exercises the status client with synthetic evidence. iPhone timing, VoiceOver and manual retry remain in the device checklist.

## Choose a saved question or a worker in one place

[Portable checks](https://github.com/nrempel/blot/actions/runs/53152949307) passed on 2edb988. Previously a correction in a channel with both a source question and a running worker offered only the sources first. Reaching the worker required keeping the correction separate and tapping Send again.

**Review correction** now brings the saved questions and running tasks together when both are available. Each source expands to the exact combined text. Updating it consumes the choice and rechecks that question, job, channel, account owner and draft. No request is issued. **Review as new question** opens the original send review with the picker’s frozen history. The existing choice to include later answers remains explicit. The source-only sheet still works without a ChatGPT account.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. A controlled streaming test used two active workers and two private questions. It rejected a pending stop and an obsolete picker, preserved the draft through relaunch, updated one question locally and opened a separate send review. Revising a worker excluded both private questions and ignored the superseded worker’s late answer. Confirm the disclosure labels, wrapping and navigation into send review in the next combined accessibility review. No live inference or screenshot tour.

## Turn a completed public review into a weekly check

[Portable checks](https://github.com/nrempel/blot/actions/runs/53153797110) and the [unsigned Xcode build and macOS checks](https://github.com/nrempel/blot/actions/runs/53153795190) passed on 59bba0f.

“Check every Friday” can now propose the first weekly check after a complete public review. “Do this every Friday. Only bother me if something changed.” offers that choice when a single finished answer has complete coverage of this repository. Review the sample, source, time zone, next opportunity and date boundary. Accepting saves only this channel’s return check and clears the reviewed command in one local save. This checks public commit IDs, leaves unchanged results in Saved checks and never repeats the AI analysis. Ordinary reminders remain available. Broader access, background work and alerts still require separate decisions.

Local scripts/test.sh, strict lint, parsing and project checks passed. A controlled clock covered early visits, daylight saving, stale answer, owner and time changes, duplicate confirmation, relaunch, preserving a newer draft and a quiet empty result. In the opt-in --live-question run an eight-commit public baseline on nrempel/blot supported a weekly proposal with a controlled setup time. The relaunched store checked the real endpoint on an eligible visit and received nine commits. A separate direct continuation returned nine as well. The broad today question correctly marked its 40 results partial. This exercises the schedule and transport without waiting a week. Check the new sheet, large text, VoiceOver and actual device timing at the next combined review. No new screenshot run.

## Reuse the approved instructions with a scheduled result

[Portable checks](https://github.com/nrempel/blot/actions/runs/53155102789) passed on a902823. A schedule started from a specific answer now keeps a local link to its channel, request, worker and version. Review the linked instructions under the schedule. When an automatic read returns changes, the attachment picker starts with the current or a new draft. **Original instructions** previews the original request and corrections through the approved answer. Attaching saves an unrelated draft and prepares a new editable request with the selected evidence. Later corrections and the sample answer stay out of the copied text. Ordinary message context still applies on send.

Local scripts/test.sh, lint, parsing and project checks passed. The controlled test covered a superseded answer, missing version, deletion, stopping, account change, edited draft, changed dates and relaunch. The optional --live-question check used a fixture answer and controlled setup time with one live public commit request to nrempel/blot. After a simulated later correction, the store restored the pinned instructions and one selected commit out of 17. The other draft survived. No model call, device scheduling or screenshot run. Review the picker, footer wrapping and VoiceOver labels with the weekly consent sheet in the next combined walkthrough.

## Plan the next day inside one channel

[Portable checks](https://github.com/nrempel/blot/actions/runs/53155911595) passed on 9c0cd91. “What’s due here?” and “Plan my day here” open a planner for just this channel. “Plan my day” does the same outside the first conversation. The first conversation and Channels retain the shared planner. A group of due follow-ups now opens a list with a planning action. The single-item shortcut still goes straight to the brief. The empty conversation offers **Review all** for multiple due items.

Nothing starts selected. The channel planner checks only local follow-ups and copied events when suggesting new times. That scope is checked again before applying moves or preparing the editable draft. The controlled suite verified conflicting local and unrelated calendars, stale and mixed moves, channel switching, muting, time-only copies, draft changes, local preparation and relaunch. Local scripts/test.sh, strict lint, parsing and project checks passed. Verify the follow-up list, large type, scope announcements, sheet navigation and existing draft confirmation in the next combined device walkthrough.

## ChatGPT model availability and sign-out

[Portable checks](https://github.com/nrempel/blot/actions/runs/53156677675) and the [unsigned iOS build](https://github.com/nrempel/blot/actions/runs/53156677006) passed on 8d8833e. Rechecked OpenAI’s [model catalog](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and [session guidance](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions).

Controlled responses verified hidden entries, provider order, duplicate choices and unusable catalogs. An empty list blocked submission without losing the draft or preference. A later valid list restored the choice. Ambiguous revocation responses cleared local access without claiming remote success. Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Public discovery and signing key metadata matched. The account grant, live catalog, first response and actual revocation still require private testing.

## Recover independent reads after automatic browser cleanup

[Portable checks](https://github.com/nrempel/blot/actions/runs/53158003263) passed on eb94672. The private host now records the launched container ID for scheduled work. The independent process checks the reservation, saved evidence, original browser identity and successful exit before removing that browser and raw HTML. Status checks share a lock with cleanup so they can read the saved result across removal. Failed or uncertain cleanup may leave files or containers on the computer.

All 20 offline host job tests passed. The localhost HTTPS suite passed in two configurations, 24 tests with real Chromium and 17 with the optional QR dependencies. Two independent public reads finished without clients, including one explicitly restored waiter. Both containers and raw pages were gone before the Swift client reconnected and recovered the evidence into separate channels. A separate read survived pairing closure and returned through the status-only listener. Local project checks passed. This used Linux Docker and the Swift test client. A private iPhone, Tailscale, machine restart and ChatGPT plan were outside this check.

## Open the item beside a channel

[Portable checks](https://github.com/nrempel/blot/actions/runs/53158881394) passed on 24aee6a. The status icon beside a channel now opens the item described in its preview through the existing Needs you route. A separate unread dot can appear alongside it. The channel name still opens the conversation. A saved page keeps its own action when a different item leads.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Portable tests cover preview text, action names, saved pages and stale destinations. Extended the grouped return simulator test to reopen a pending thread after reading it. The next combined walkthrough should verify interaction, large text and VoiceOver. No screenshot run for this change.

## Keep late output out of a correction retry

[Portable checks](https://github.com/nrempel/blot/actions/runs/53159294860) and the [unsigned iOS build](https://github.com/nrempel/blot/actions/runs/53159292771) passed on 270acfa. Previously, retrying a correction rebuilt its answer excerpt from the complete local version, including text that arrived after the review. New revisions record the reviewed UTF-8 length if more words arrived. Retry previews, beginning and ending excerpts and subsequent corrections without an intervening answer use that boundary. The thread retains the complete version and identifies the late text. Legacy revisions have no way to reconstruct a missing boundary.

Local scripts/test.sh, strict lint, parsing and project checks passed. Controlled requests covered the outgoing retry, explicit refresh, sibling isolation, restoration, a combining accent arriving after review, no visible answer and invalid lengths. Check the new disclosure and retry footer during the next combined native review. No live account or hosted simulator was used.

## Keep a complete local review and attach selected changes

[Portable checks](https://github.com/nrempel/blot/actions/runs/53160495215) passed on 7612952. A complete public channel check now offers **Mark all reviewed and attach selection** after the user chooses a subset. Confirmation saves the full list without pull request details and the partial draft together. Ordinary attachment leaves the review boundary alone. **Select only new commits** excludes known IDs when the check includes both known and new commits.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Controlled tests rejected changed titles, dates, drafts, archived channels, duplicate confirmation and incomplete lists. They also verified that a locally reviewed but unselected title stayed out of the request. With a controlled weekly setup and earlier answer, .build/check --live-question read 17 public commits from nrempel/blot. The Swift client restored the original instructions, kept the newer draft separate, saved all 17 commits locally and prepared one for the request after relaunch. A separate public read hit the 40-commit limit and remained partial. No live model call or simulator run. Verify confirmation and cancellation with VoiceOver in the next combined walkthrough.

## One sign-in action beside the first draft

[Portable checks](https://github.com/nrempel/blot/actions/runs/53161250608) passed on d8aff34. Reviewed the existing ink, channel and light captures. The signed-out conversation offered a prominent ChatGPT button and an arrow that opened the same prompt. A worker thread could announce Send for an access action. Both composers now reserve the arrow for messaging. While typing without access, the trailing control dismisses the keyboard. Stop and local reviews keep their own actions. The first invitation explains that signing in leaves the draft unsent.

Strict lint, Swift parsing, project checks and the existing portable executable passed. Added UI checks for keyboard dismissal, consent cancellation and a local stop command while signed out. Run those with the next combined simulator review. Inspect the keyboard transition in both appearances, large text, VoiceOver labels and plan recovery in a worker thread. No new captures or live consent attempted.

## Finish a waiting device step without repeating the first request

[Portable checks](https://github.com/nrempel/blot/actions/runs/53161984328) and the [unsigned iOS build](https://github.com/nrempel/blot/actions/runs/53161982770) passed on 3347eed. Under the private continuation flag, a completed clock or calculator request arriving while away now leaves a pending operation for the original worker. Blot retains only the operation and bounded numeric inputs or backward step references. Foreground preparation records the local receipt and editable thread reply together. The user can send that reply as a fresh message. No provider call identifier, opaque reasoning or automatic follow-up carries across termination.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Controlled streams covered a clock request and two-step calculation, sibling completion, relaunch, wrong owner, existing drafts, stale attempts, duplicate taps, retry and dismissal. The test inspected the new request after explicit send and verified no old function result was replayed. Malformed operations stay unavailable. Live plan behavior, VoiceOver, iPhone lock, system expiration and the new thread controls still need private review. Standard builds remain foreground-only.

## Check a comparison in one calculator call

[Portable checks](https://github.com/nrempel/blot/actions/runs/53163640553) passed on 2365927. Rechecked the [plan preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) and [function guide](https://developers.openai.com/api/docs/guides/function-calling). Blot keeps its one-function budget. A worker can now compare an arithmetic mean with a median and compute the percentage difference in the same worksheet. Both receipts preserve input order so a reader can check the original numbers.

Local scripts/test.sh, strict lint and project checks passed. Tests covered a linked comparison, negative and repeated values, the maximum input size, an even median with seven decimal places and rejection of rounded or oversized intermediate inputs. No hosted simulator run. Check the original operands, VoiceOver and actual model tool selection in the private walkthrough.

## Open a change alert on the evidence that triggered it

[Portable checks](https://github.com/nrempel/blot/actions/runs/53164422877) passed on 792151d. A notification for a complete public history check now opens with matching new changes first and only those selected. A rule without a phrase selects all new changes. A partial check keeps every available row in view and selected. Direct channel reviews retain their original order and selection. The notification never attaches, acknowledges or sends a result.

Local scripts/test.sh, Swift parsing, strict lint and project checks passed. Controlled tests covered a restored alert, mixed titles, previously reviewed matches, ordering, a narrowed attachment with partial coverage, a replacement rule, wrong owner and partial results. Verify notification delivery after relaunch on iPhone and review the selection, VoiceOver order, Select all and cancellation in the next private walkthrough.

## Proactive local alerts per channel

Added opt-in per-channel proactive local notifications (`Blot/ProactiveUpdates.swift`, `Blot/ProactiveSettings.swift`) reusing `ReminderDelegate`, `ReminderTap`, `ReminderNavigation`, `IntentCoordinator`, and `Needs you`. Aligned with `docs/design.md` D7: each channel has one **Alerts** choice (**In Blot only** by default, **When it needs me**, or **When something changes**), with no duplicate quiet-hours UI (relying on iPhone Focus and passive/active interruption levels). Scans use `Channel.liveTurns` so deferred lazy history is never loaded from disk. Notification payloads use opaque UUIDs and fixed private text carrying no content, and request iOS notification permission only on first opt-in.

Verified with `scripts/test.sh` (portable tests in `Tests/ProactiveChecks.swift` covering alert levels, turn-level bundling, deduplication, lazy history, privacy, interruption levels, permission gating, persistence, owner-scoped cancellation, and `IntentRouting` deep links), strict `swift-format lint`, and unsigned `xcodebuild build-for-testing` for iOS Simulator. Real local notification delivery on a locked physical iPhone, the system permission sheet, and tapping a delivered banner from the Lock Screen remain unverified until device testing.

## Verify a correction while both answers are arriving

[Portable checks](https://github.com/nrempel/blot/actions/runs/53165138152) and the [unsigned build and macOS tests](https://github.com/nrempel/blot/actions/runs/53165137803) passed on adc1344. A correction after partial text now retains the original response start time with the earlier model and answer. A private simulator session can observe steering-restored after a correction to one of two active replies. Blot compares the original sibling and replacement attempt with the same saved assignment. Local identifiers stay in memory for this check. The launcher sees only an empty marker.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Controlled checks covered a preserved channel draft, late correction, replacement of either attempt, different owner and channel, unfinished sibling, stale archive, and recovery of both answers and the response start time. A controlled stream also exercised the interrupted correction path. No live account or simulator run. Verify both answers and the timestamp after relaunch in the [private session walkthrough](device-checks.md#observe-a-private-session). Include the earlier response caption at accessibility sizes in the next combined review.

## Compare distant sections of one public document

[Portable checks](https://github.com/nrempel/blot/actions/runs/53166423120) passed on 61c7512. The public identity check also matched OpenAI discovery, PKCE, revocation and signing key metadata without credentials. In OpenAI Docs, keep up to four excerpts from a single read and review them in source order before attaching. Local filtering leaves those choices intact. Missing sections are excluded from the saved text and prepared message. Labels and text together must fit 32 KB.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. The live Docs check returned 10 pages. The Swift client fetched a page with 287 excerpts, saved the first and last together (15,930 bytes), reopened the local workspace and verified the prepared input. Controlled checks covered restored selections, Unicode boundaries, skipped sections, whitespace gaps, full text and size rejection. No model request or simulator run. Include selection, removal, large type and VoiceOver in the next combined walkthrough.

## Bring a passage across paragraphs from Safari

[Portable checks](https://github.com/nrempel/blot/actions/runs/53167174053) passed on c610a7e. Safari highlights can span adjacent paragraphs and headings in one article or, for explicit highlights only, a single main region on an article-free page. The script checks every intervening block, caps traversal at 64 siblings and 16 blocks, and passes only the browser selection to the existing opt-in preview. Rejected selections never fall back to a full article sample.

Node syntax, project checks and Tests/article.py passed on intercepted offline pages in Chromium and Playwright WebKit (use --webkit). Tests included partial endpoints, nested formatting, ambiguous regions, hidden and editable content, interrupted spans, size limits and Unicode. These checks exercise the script only. Verify the Safari extension bridge and signed App Group handoff on device.

## Start from the link already in a question

After 42dfe4d, a Debug Wikipedia invitation can offer up to four distinct supported links from a plain draft or a shared URL. Picking one fills the local field. The separate read action still requires approval. A reviewed page can replace a shared link with exactly the same address while preserving the question, including when reopened after the read. Other attachments stay untouched.

Local scripts/test.sh, strict Swift lint and project checks passed. Controlled cases covered duplicates, invalid destinations, thread drafts, a stale question, an unrelated attachment, a different address, a second tap and restoration. Host/test_private_phone.py Pairing.test_read_and_resume with --live recovered a real Design thinking page and viewport in isolated Chromium through local HTTPS. The Swift client reopened the reservation read-only and attached the result offline. This exercised transport and recovery, not the new UI, a signed iPhone, Tailscale or ChatGPT. Include the link choices and replacement in the private device walkthrough.

## Make room for conversation without clearing updates

[Portable checks](https://github.com/nrempel/blot/actions/runs/53168224388) and the [unsigned build and macOS tests](https://github.com/nrempel/blot/actions/runs/53168223208) passed on f2e41f0. Reviewed the existing light, brief and channel captures. The keyboard takes much of the smaller screen and an upcoming follow-up could hide the existence of unread answers. Mixed summaries now show both counts and the highest-priority detail. Minimize grouped updates or follow-ups to a [native glass button](https://developer.apple.com/documentation/swiftui/glassbuttonstyle). A changed result, follow-up or overdue count restores details. A single update still opens directly. The control changes no read state or schedule.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Tests covered replacement generations, edited follow-ups, minute boundaries and priority. Added minimize and reopen steps to testReturnToGroupedUpdates. No new captures or native build for this change. In the next combined review check compact width, a long follow-up, keyboard transitions, VoiceOver counts, Reduce Motion and Reduce Transparency in both appearances.

## Keep the next draft editable during a session renewal wait

[Portable checks](https://github.com/nrempel/blot/actions/runs/53169317171) passed on 1448992. Rechecked OpenAI’s [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) and [recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) guidance. When a registration has a saved renewal deadline, the channel and worker composers now display the time and hold new sends and retries. Previously the session stopped the network request after a new task had already replaced the draft. Local Stop remains available. Expiration changes the interface only.

Local scripts/test.sh, strict Swift lint, parsing and project checks passed. Controlled renewal checks covered HTTP 429 and 503 with a delay, the exact saved deadline, a withheld first request, an untouched next draft, blocked retry, restoration, timer expiry without inference and a fresh sign-in. No live throttling or simulator run. Include both wait notices and an editable draft at accessibility sizes in the next private session walkthrough.

## Check independent answers against the same source

[Portable checks](https://github.com/nrempel/blot/actions/runs/53170015101) passed on ef82393. Weigh both answers now shows each worker’s follow-up instructions locally. A shared saved attachment can be reviewed and included explicitly. A changed review invalidates preparation. Neither inspecting the attachment nor preparing the draft makes a model request.

Local scripts/test.sh, strict lint, Swift parsing and project checks passed. Checked omission, different and missing sources, stale instructions, relaunch with a previous draft, a single source copy before the ordered excerpts, and removal without losing either answer. Still to check on iPhone with VoiceOver and a live grant per the device walkthrough. No screenshot tour.

## Recover a scheduled read when the computer returns just after the due time

[Portable checks](https://github.com/nrempel/blot/actions/runs/53170772415) and the [unsigned build and macOS checks](https://github.com/nrempel/blot/actions/runs/53170771881) passed on 797d8a1. Reproduced a failure against the previous Swift client with a controlled local host that rejected the first five status reads. Early failures exhausted both retries before the read was due. Scheduled reads now allow two early status retries and two once due, bounded by the grant. Ordinary reads retain two retries.

Local scripts/test.sh, strict formatting and all ten loopback tests passed. Six status checks recovered one result after the outage. No submission occurred, the other channel kept its draft and a fresh process attached the matching saved question and page offline. No new tour. Verify private network transitions on iPhone.

## Keep every promised browser recovery window

The ninth saved read key could displace the first without warning. Saving now rejects a full set or a duplicate job and preserves the earlier keys. When **Reconnect after closing** is on, the app saves the key before reserving the read. A failed save keeps the draft and sends nothing. After storage, Blot checks the session, invitation, destination and draft again. If preparation fails it requests removal of the unused key. A lost response after dispatch still requires checking the original job.

The portable tests exercised capacity, storage failure, a changed question during storage and successful preparation. Two live Linux tests passed with temporary HTTPS and isolated Chromium. In test_keep_live the Swift client prepared the request through this path with a temporary in-memory key store. Pairing ended before the IANA read began. The background listener refused the control key and returned the saved result to the job’s read key. A fresh Swift process recovered the page and another attached it offline. In test_independent_live one interrupted waiter was restored before dispatch while its sibling stayed scheduled. Both IANA and Python.org results survived process exits and container cleanup. These are user-owned public reads in the Debug experiment. No signed-in browser or AI control. Device Keychain, private network and failure messaging remain on the iPhone checklist. No hosted tour.

Local scripts/test.sh, strict Swift formatting, project checks, 16 offline private HTTPS tests, ten loopback tests and the simulator launcher test passed. The offline command skipped nine optional cases. The two Chromium checks above ran separately.

## Check linked pull requests after narrowing an investigation

[Portable CI](https://github.com/nrempel/blot/actions/runs/53173239013) passed on 924689d. Rechecked GitHub’s [associated pull requests endpoint](https://docs.github.com/en/rest/commits/commits#list-pull-requests-associated-with-a-commit). In Review commits, Check next proposes up to five selected rows with missing or failed lookups. Confirmation lists the repository and short IDs. Stop retains completed lookups in the open preview. A failure stops the group. A failed individual refresh leaves a warning and the earlier result.

Local scripts/test.sh --live-association, Swift parsing, strict lint and project checks passed. The live check read a 15-minute window on swiftlang/swift, looked up selected commits 6228f666 and c43c5827, and restored the saved worker. Sample references linked to the two commits and merged PRs 95757 and 95783. A fabricated reference stayed unlinked. Controlled tests exercised HTTP 429, stale selection, skipped completed lookups and different model context for unchecked, failed and empty lookups. No inference, private GitHub account or screenshot tour. Check the confirmation, Stop and large text layout on iPhone.

## Respect a wait before resuming plan requests

[Portable CI](https://github.com/nrempel/blot/actions/runs/53174482210) and [Xcode and macOS checks](https://github.com/nrempel/blot/actions/runs/53174481526) passed on 7eeaf2d. A separate live public GitHub check resumed four lookups after interruption without repeating the first or reading the commit list again.

Rechecked OpenAI’s [recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) and [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions) guidance. Model catalog and Responses usage and availability pauses now honor bounded Retry-After values on HTTP 429 and 503. The later deadline wins across workers. The workspace stores the date alone. Both composers restore the manual control when due. There is no automatic resubmission or assumption of a quota reset.

Local scripts/test.sh, strict Swift lint, parsing and project checks passed. Controlled sibling failures with 120 and 60 second waits preserved both blocked workers, a new draft, the longer delay and the usage pause after reloading the account. Tested explicit resume after expiry with no replay, irrelevant statuses and malformed or excessive delays. No live throttling or simulator run. Include both notices at accessibility sizes in the combined review.

## Keep outdated exchanges out of a corrected brief

[Portable CI](https://github.com/nrempel/blot/actions/runs/53175793166) and the public OpenAI metadata check passed on 94829c8. Editing a brief entry or replacing a responsibility now offers the recent context for review. Blot marks a linked source and local wording matches. It never infers a paraphrase or selects an exchange automatically. Saving or forgetting the entry and excluding selected requests use one archive write. The selection is checked against the account, channel, entry, visible messages and response generations. Direct replies and explicit sharing remain separate.

Local scripts/test.sh, strict Swift lint, parsing and project checks passed. Tested a source, a second answer with old wording, a matching revision with a new generation, a changed account, disabled recent context, a pending request and a preserved draft. After reload, outgoing context included the new decision and unrelated answer without pulling in an older exchange. The original transcript remained readable. Manual checks for VoiceOver, large type and role switching are in the device walkthrough. No screenshot tour.

## Bound the conversation view’s type-checking work

[Portable checks](https://github.com/nrempel/blot/actions/runs/53176693709) passed on 8f0d65e. [Xcode 26.6](https://github.com/nrempel/blot/actions/runs/53176693003) timed out type-checking the large conversation modifier chain near the source review dismissal. Split the navigation, imports, source review, channel and planning sheets into separate opaque view properties and named both dismissal handlers. Preserved the ordering and bindings. Local Swift parsing, strict formatting and project checks passed. Recheck the unsigned build without a simulator.

## Move one occurrence around a conflict

[Portable checks](https://github.com/nrempel/blot/actions/runs/53177191205) and the [unsigned Xcode build](https://github.com/nrempel/blot/actions/runs/53177191198) passed on 63b6084. The planner now shows the next regular date before moving a repeating follow-up. Single and group moves keep the original schedule and future alert preference. A suggestion cannot reach or pass the next occurrence. Skipping an item leaves room for another follow-up without using a reserved date.

Local scripts/test.sh, strict formatting, parsing and project checks passed. Tested alert replacement, stale approval, relaunch, a preserved draft, the next date after completion and an overdue item too close to its next occurrence. Check both reviews with VoiceOver, a time zone change and actual notification permissions in the next device pass. No hosted Apple run for this change.

## Check a cited answer across channels

[Portable CI](https://github.com/nrempel/blot/actions/runs/53178591459) passed on a65488e. Expand a worker’s repository to see which reviewed commits and pull requests the latest finished answer references. Each linked URL counts once. Unmatched named IDs retain the inline warning. Matching an ID cannot verify a claim.

The private simulator launcher now observes a single investigation from a reviewed request to a saved answer while a different channel with a preexisting draft is selected. The original repository, coverage, rows, draft and saved worker must match. At least one reference must resolve and no named reference can be unmatched. Only an empty marker leaves the app. Local scripts/test.sh, strict formatting, Swift parsing and project checks passed. Controlled checks rejected missing or mixed references, changed rows, changed drafts and a missing channel switch. Live public OpenAI discovery and key metadata matched. A live GitHub read restored Swift PRs [95757](https://github.com/swiftlang/swift/pull/95757) and [95783](https://github.com/swiftlang/swift/pull/95783) and linked sample text. No live model response, private account or hosted Apple run. Check actual claims, large text, VoiceOver and relaunch in the [private walkthrough](device-checks.md#observe-a-private-session).

## Attach the passage found during browser handback

[Portable CI](https://github.com/nrempel/blot/actions/runs/53179544355) passed on 07b589c. In the paired Debug browser, the original channel retains the chosen screen across unconfirmed handback and a separate running acknowledgement. When Chromium returns the same image, capture time and offset, the review offers its short nearby excerpt alongside the default page text. Choosing the excerpt attaches only that passage and its source details. The frame stays out of model input. An excerpt cannot replace a saved comparison page.

Local scripts/test.sh, strict formatting, parsing and project checks passed. Tested stale reviews, missing and mismatched frames, invalid text, the default attachment and a restored acknowledgement. Ran Host/test_private_phone.py’s live inspection check with isolated Chromium jobs and local HTTPS. A second job finished during inspection, the original browser survived listener restart and the Swift client recovered its selected screen. A fresh client attached only the excerpt offline and reread it with both drafts intact. No model call, iPhone pairing or hosted Apple run. Check the text picker at large sizes, VoiceOver and Later in the next private walkthrough.

## Continue from the saved end of an interrupted answer

[Portable CI](https://github.com/nrempel/blot/actions/runs/53180554264) passed on 9ff74c4. Rechecked OpenAI’s [inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference), [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) and [recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery) guidance. Plan HTTP requests use streaming with storage off. No background flag, previous response ID or automatic reconnect. **Continue from here** opens a separate reply review with the last part of the saved answer. A confirmed reply preserves the interruption and answer in the thread. Device tools, quoted answers and web searches keep their existing review paths.

Local scripts/test.sh, strict Swift formatting, parsing and project checks passed. Controlled interruption with an independent worker still running proved that the reviewed ending matched the sent input, cancellation and relaunch sent nothing, a new draft prevented confirmation and duplicate approval produced just one request. Both results and the unrelated draft survived reload. Still check actual answer continuity, plan usage, VoiceOver and large text with a private account. Batch the planner, source review, browser excerpt and continuation for an unsigned Xcode compile without a screenshot tour.

### Recover a stalled or disconnected stream

Foreground answers now detect a 30-second byte timeout and iOS network path loss or interface changes. A transient interruption can trigger at most two delayed attempts with capped exponential backoff and jitter. A retry sends a new HTTP request with the partial ending as context when available. OpenAI’s [ChatGPT-plan preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) require `store: false` and omit `previous_response_id` on HTTP. The same docs describe continuation only within a single authenticated WebSocket connection, not after that connection is lost. Blot uses no WebSocket and does not rely on that mechanism. Already executed read-only tools are not rerun; an attempted tool with side effects disables automatic retry for the entire turn. Documented plan errors and pre-stream admission denials remain distinct from network loss. Exhaustion or backgrounding saves the partial text and shows a timestamped **Paused** state instead of a completed answer.

The iPhone app stays foreground-only by default because the ChatGPT-plan route excludes Responses `background`. As a follow-up, evaluate iOS 26’s [BGContinuedProcessingTask](https://developer.apple.com/documentation/backgroundtasks/bgcontinuedprocessingtask) for a turn the user already started, with system progress, Stop and express consent under [Sign in with ChatGPT Terms §3.1](https://openai.com/policies/sign-in-with-chatgpt-terms/). Verify network lifetime, cancellation and expiration on a physical iPhone before offering it. This change does not enable it.

## Review continued answers as one export

[Portable checks](https://github.com/nrempel/blot/actions/runs/53181448152) and the batched [unsigned Xcode 26.6 build](https://github.com/nrempel/blot/actions/runs/53181447092) passed on 5dd3fd9. A new continuation now marks the exact saved partial answer. In Work and results, a finished version can include the preceding parts in its Files or share preview, with visible breaks. Joining starts off and resets on version selection. It leaves model context unchanged. Keep generated continuation prompts visible in the thread but skip them for editing copies, reminders, reusable instructions, preference suggestions and specialist creation. Older archives have no link and retain their existing behavior.

Local scripts/test.sh, strict lint, Swift parsing, project checks and diff checks passed. Covered two successive interruptions, archive readback, a subsequent correction with identical wording, another generation, old unmarked answers and a separate draft and worker. Include the review toggle, version reset, long export preview and VoiceOver labels in the next batched device review. No Apple run for this change.

## Watch a selected public documentation excerpt on return

[Portable CI](https://github.com/nrempel/blot/actions/runs/53182758180) passed on 6a84dd1. Confirmed the [read-only OpenAI Docs server](https://developers.openai.com/learn/docs-mcp). A channel can check one selected excerpt on a foreground visit at most once every 24 hours. Checkpoint the attempt before I/O, preserve the baseline on failure and pause when the same numbered text or coverage changes. Show the first difference and both copies. A change in earlier text can shift the excerpt. Attaching, adopting the new baseline and stopping are separate local decisions. No inference, push or background permission.

Local scripts/test.sh, strict lint, parsing and project checks passed. Controlled checks covered a missing excerpt, wrong page, network failure, duplicate visits, a channel switch, archived state readback, stale consent, draft protection, accepting a change and stopping during a read. The live public MCP check returned ten pages and recorded matching text on a second fetch of the first page with the test clock advanced one day. The page spanned 287 excerpts. A real day on an iPhone, VoiceOver, large type, comparison navigation and actual provider changes remain unverified. No hosted Apple run.

## Review two saved texts before asking about changes

[Portable CI](https://github.com/nrempel/blot/actions/runs/53183820878) passed on 334e6da. Compare two files in a channel or a changed Docs excerpt against its baseline. Show the first difference locally, offer both saved texts within 32 KB and prepare a draft without sending it. Keep recent exchanges out of the preview and request so an old answer cannot silently reintroduce omitted text. Preserve explicitly enabled channel guidance.

Local scripts/test.sh, strict lint, parsing, project and diff checks passed. The live public OpenAI Docs check found ten pages and exercised the first and last of 287 excerpts from one page through draft restoration and request construction. Controlled checks covered changed sources, mismatched owner, size limits, draft preservation and context isolation. No live model request. Check both entry points, cancellation, return to the composer, large text and VoiceOver in the combined device review.

## Review evidence beside the latest answer

In the existing [thread capture](screenshots/ink.jpg) the evidence disclosure sits above the correction. Place it below the answer and expose GitHub coverage and matching citation counts while collapsed. Counts describe matching source links, not factual accuracy. Local parsing, strict lint, project and diff checks passed. Check the revised placement with keyboard up, large type, VoiceOver, missing citations and partial coverage on the next combined review. No new screenshot tour.

## Find watched changes from another channel

[Portable checks](https://github.com/nrempel/blot/actions/runs/53185359081) and the [unsigned Xcode 26.6 build](https://github.com/nrempel/blot/actions/runs/53185358246) passed on 54ac779, including PDFKit. No simulator launch. Public identity discovery matched. The live GitHub channel check recovered 14 commits and five association reads. A separate capped review correctly reported partial coverage.

New Docs watches can check when Blot returns to the foreground in any channel. Existing watches remain limited to visits to their channel. Recheck each permission before the read, stop the queue on failure and route changed excerpts through Ready for review. Only the public title and change notice appear there. Muting hides the update. No lock screen alerts, background requests or inference.

Local scripts/test.sh, strict lint, parsing, project and diff checks passed. The live public Docs server returned ten pages and the watched excerpt matched after advancing the test clock by a day with another channel selected. Reopening the archive confirmed the unrelated draft stayed selected. Controlled changes covered concurrent visits, failure, archived and muted channels, owner changes, stale updates and stopped checks. Verify the timing choices, review sheet, return to the original draft, VoiceOver and a real elapsed day in the next device review. No Apple run for this revision.

## Leave the computer after pairing

[Portable checks](https://github.com/nrempel/blot/actions/runs/53186482053) passed on 864fd18. The private Debug host now offers `--keep-after-pairing` with independent reads and return access. The operator can walk away after issuing invitations. At the end of the normal control window, join in-flight handlers and check each original job, deadline and status key against its saved reservation. Carry forward only phone-approved reads, even when a second invitation went unused or declined recovery. Access remains read-only and expires at the original time. Manual early handoff still requires every invitation.

Local private HTTPS suite passed 18 checks with nine optional live checks skipped. Two targeted live tests passed separately on Linux. Detached Chromium read IANA with pairing closed and the Swift client retrieved and attached the result using the original status key. In a second run, one waiting process was interrupted and explicitly restored. Two independent public reads returned text and screenshots after the clients exited and the containers were removed. A separate launcher check used local HTTPS and the real Docker image with a temporary home, substituted tailnet address and accelerated pairing clock. Project, Python compilation and diff checks passed. The ten-minute wait, private network and iPhone remain unverified. No hosted Apple run. This is a user-owned static browser experiment with no plan usage or signed-in browsing.

## Recover model discovery without losing the draft

[Portable checks](https://github.com/nrempel/blot/actions/runs/53187273265) passed on ff2d476. Reviewed OpenAI’s [model discovery guidance](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference). After sign-in a failed lookup could leave an old selection usable or present the plan welcome after dismissing an error. Clear the old list when checking, wait for a usable choice before welcoming and keep network or catalog failures beside the draft. A slow lookup can be cancelled and explicitly retried from either composer. This leaves consent, account access checks, limits and session renewal under their existing controls. Private simulator observation now distinguishes a failed lookup from a loaded catalog without collecting diagnostics.

Local scripts/test.sh, strict lint, Swift parsing, project and diff checks passed. Controlled tests covered an offline lookup after a prior success, a late cancelled response arriving after retry, duplicate reload, missing consent, diagnostic availability, unsent draft and archive restoration. Live public discovery and signing-key metadata matched. This did not authorize a plan or fetch a real account catalog. Check welcome timing, cancellation, keyboard layout, large text and VoiceOver in the next combined native review. No Apple run for this revision.

## Choose which part of a long answer to compare

[Portable checks](https://github.com/nrempel/blot/actions/runs/53188221290) passed on 1f50386. In Weigh both answers and Earlier answer, each long answer can contribute its beginning or end. Keep the 6,000-character limit including the omission notice and retain the choice on the revision reference. Resolve the same generation and permission on use. Exclude a selected ending’s original exchange from automatic history. Other exchanges may still quote it.

Local scripts/test.sh, strict lint, parsing, project and diff checks passed. Verified mixed ordering, a short answer, a Unicode ending, archived draft restoration, source revision, removal, single-source history exclusion and a rotated cross-channel sharing grant. Check VoiceOver labels for each answer number, large type and both review paths on the next batched visual pass. Live steering and model behavior remain private device checks.

## Allow two sequential device checks on one reviewed send

[Portable checks](https://github.com/nrempel/blot/actions/runs/53189123660) and the [unsigned iOS build](https://github.com/nrempel/blot/actions/runs/53189122698) passed on f48bc10. Reviewed OpenAI’s [function calling flow](https://developers.openai.com/api/docs/guides/function-calling) and [plan route limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations). Review before sending now offers a second sequential clock or calculator request per worker. The switch defaults off, stays in the one-use review and allows up to three model requests per worker. No new tools, background execution or additional permission on retry. Preserve both receipts across interruption and retry. Reject multiple calls in a single response, duplicate call identifiers and over-budget requests.

Local scripts/test.sh, strict lint, Swift parsing, project and diff checks passed. Controlled streams verified clock then calculator, stateless call ordering, a sibling completing without tools, withdrawn context before execution, duplicate rejection, cap enforcement and receipt restoration. Added a private simulator milestone and walkthrough for an optional live check. No live plan usage or Apple run for this change. Verify a real model asks for both checks, review the cost copy and check the receipt order with VoiceOver and large type.

## Verify a fresh connection independently of saved sessions

[Portable checks](https://github.com/nrempel/blot/actions/runs/53190541013) passed on 0d164eb. The private Mac launcher now accepts `--verify-connection`. It stops on a fixed, empty `plan-connected` marker for a successful model list loaded directly after a new plan grant in the same bound workspace. Keep ordinary restoration and manual retry observable separately. No automatic prompt, screenshot, account detail or token is needed.

Local scripts/test.sh, strict Swift lint, parsing, launcher and diff checks passed. Controlled checks covered a saved catalog followed by a failed grant check, cancellation with a late result, successful manual retry and a new connection. A temporary Linux client reached OpenAI’s Blot sign-in screen using the app’s UUID URN host format. This only establishes that OpenAI accepted the initial authorization request. Verify consent, callback, model loading and cleanup privately in Simulator and on iPhone. No hosted Apple run.

## Check plan access after a workspace switch

[Portable checks](https://github.com/nrempel/blot/actions/runs/53191654747) passed on c0adc27. A successful sign-in from ChatGPT accounts now carries the destination workspace’s verified local owner into its first account load. Consume that signal once, in memory, after the old workspace saves. This allows the destination to clear a previous access refusal on a successful model check and report a fresh connection in private Simulator verification. Renewed authorization alone cannot remove an active usage limit.

Local scripts/test.sh, strict Swift lint, parsing, project and diff checks passed. Controlled checks switched to a workspace with a saved draft and access refusal, confirmed discovery used the destination account, checked a second load did not reuse the grant signal and switched again under a usage limit without a model read or replay. Verify real account switching in the private walkthrough. No screenshot tour or hosted Apple build.

## Keep the first page of a manual GitHub investigation

[Portable checks](https://github.com/nrempel/blot/actions/runs/53192548584) passed on 269ba2f. The temporary Linux ChatGPT check expired without a callback. No live plan grant or model request was verified. Wait for an interactive session before another attempt.

Save the first page of a manual channel check before fetching page two. On interruption or failure, review saved commits immediately or explicitly load just the second page for the same repository and dates. Keep coverage partial across that gap, deduplicate overlapping commits and never start linked lookups or attach the result automatically. Automatic checks keep their existing review rules.

Local scripts/test.sh, strict lint, Swift parsing, project and diff checks passed. Controlled tests covered interruption, timeout, a changed draft, stale and duplicate approvals, overlap and reopening. The live `--live-page` check recovered 40 public commits from nrempel/blot with one request per page across a local workspace reload. Test real suspension, large text and VoiceOver on the recovery action in the next combined Apple review. No hosted Apple run.

## Spend fewer requests on public GitHub history

Revalidate repeated commit and linked pull request reads with ETags and reuse the minimized previews from a bounded, protected on-device cache on a 304. Stop paging once the date window is covered and check each linked commit SHA at most once per batch. Preserve partial results and show GitHub’s next available check time when supplied. Public reads stay anonymous.

Portable stubs cover cache revalidation, date-window pagination, duplicate lookups, both forms of rate limiting and a saved partial investigation. Native presentation and iOS file protection still need an Apple device check.

## Batched local simulator review of portable-only features

Reviewed in the local iPhone 17e Simulator (iOS 26.5) with Xcode's unsigned build, signed out, using `--tour` and an isolated fictional workspace behind the UI-test launch state. No hosted tour, account, credential or model request. Each screen was checked at default size in light mode and at the largest accessibility size in dark mode, and its VoiceOver labels were read from the accessibility tree.

- Verified the “Since you left” summary and sheet, the Needs you list, channel brief actions, weekly repeat options, calendar import choices and empty state, recent conversation context, Work and results search, answer review, source review with citation links, the paused worker with its no-automatic-retry notice and Keep partial work, selective request deletion with its confirmation, and the worker thread hierarchy with the earlier answer and the reply.
- Fixed at the largest size: return-review rows now stack their icon and text and drop the chevron, Work and results rows stack the status above the date and allow four lines, the answer version picker became a labelled menu (`answer-version`), and Save to Files and Share stack vertically instead of splitting into fragments.
- Added `testReturnReviewAtLargestTextSize`, which opens the summary at the largest size and reaches the Needs you update. It and `testReturnToGroupedUpdates` passed locally.
- At the largest size the sheet title shortens to “Since you l…” while VoiceOver reads the full title. The return banner and the signed-out Continue with ChatGPT button leave little of the thread visible until the banner is minimized. Left as native behavior.
- Still unverified: the plan pause banner, which needs a signed-in eligible plan and cannot appear signed out; scoped retry dispatch and its review sheet; real notification delivery for weekly reminders; calendar import with real EventKit access; opening citation links in Safari; Reduce Motion, Increase Contrast and on-device VoiceOver focus order.

## Put a commit review aside without attaching it

[Portable checks](https://github.com/nrempel/blot/actions/runs/53194020631) and the [unsigned iOS build](https://github.com/nrempel/blot/actions/runs/53194078185) passed on 1113f6a. A channel check now offers **Save for later** after changes to the proposed selection or linked pull requests. Keep those changes separate from original evidence, draft attachments and completed reviews. Alert entry intersects the saved choices with the matching commits. Recovering another page keeps new rows unchecked when a selection was saved.

Local scripts/test.sh, strict Swift lint, parsing, project and diff checks passed. Covered empty and narrowed choices, removed and added lookups, wrong repository links, changed evidence, stale review and owner, channel switch, relaunch and explicit attachment. Check the bookmark and saved label at accessibility sizes and with VoiceOver in the next combined Apple review. No hosted Apple build or tour for this change.

## Milestone 3 decision document for hosted workers

Documentation only. No app code, capability or provider was added or enabled.

- Added the [delegation decision document](delegation.md), linked from the architecture, README and provider notes. It inventories the existing local host, compares the person's own Mac, a sandbox or browser service in the person's own account and project-operated infrastructure, and ends with a recommendation, a first slice and the maintainer's open decisions.
- Verified by reading official pages on 2027-01-01: the Sign in with ChatGPT terms, self-hosted VM, token and preview-limitation pages; E2B, Browserbase, Steel, Daytona, Cloudflare and Fly documentation and pricing; and the licenses of the open-source components named.
- `Tests/Delegation.py` checks the link, required sections, official sources and that no app source names a hosted provider. `scripts/test.sh` passed on Linux.
- Still unverified: every provider capability and cost in practice, a phone-suitable provider authorization flow, lightweight VM isolation on a Mac, function-tool browser control on the plan route, transferring a ChatGPT credential to a person-controlled runtime, and OpenAI's position on remote runtimes. No account, key or paid service was used. No macOS build or simulator run was needed because no app file changed.

## Product, architecture and roadmap alignment for Agents API delegation

Documentation only. No app code or provider integration was changed or enabled.

- Updated [PRODUCT.md](../PRODUCT.md) with a **Two accounts, one app** section separating Sign in with ChatGPT (required, user's plan pays) from the optional user-owned OpenAI API key (user's API org pays, in progress), rewrote Milestones 3 and 4 around the Agents API hosted VM/browser, scheduled automations, vault-backed connectors and opt-in proactive chiefs, and dropped optional Mac execution.
- Updated [ARCHITECTURE.md](../ARCHITECTURE.md) with the Agents API path, device-local Keychain API key rules, open/foreground/background-refresh reconciliation (noting alerts may be late without a webhook receiver), swappable environment boundary (Cloudflare as a later optional provider), and vault-backed background connectors, and marked the earlier paired-Mac / third-party-sandbox runner direction in `docs/delegation.md` and `Host/README.md` as superseded.
- Added [ROADMAP.md](../ROADMAP.md) (Now / Next / Later) with one link from [README.md](../README.md), added the vault path for background jobs to [docs/connectors-plan.md](connectors-plan.md), and added the 2027-01-01 addendum to [docs/research/platform-2027.md](research/platform-2027.md).
- Hosted VM/browser, scheduled automations and vaults remain in progress and unverified on device.

## Agent-browser UX research for hosted VM and browser jobs

Documentation only. Added [agent-browser UX research](research/agent-browser-ux.md) studying ChatGPT agent / Work and Operator history, Perplexity Comet (desktop and iOS), Claude computer use / Claude in Chrome, Manus (web and iOS), Google Project Mariner / Gemini Agent / Chrome auto browse, Opera Neon, and Devin-style async agents across remote visibility, approvals, takeover/handback, interruption/resume, notifications, failure honesty, cost display, and mobile surfaces. Ends with 12 iPhone UI recommendations aligned with [the design plan](design.md). Verified via official docs, release notes, App Store listings, issue trackers, and published reviews on 2027-01-01; direct on-device competitor testing, OpenAI Agents API mobile takeover transport, zero-server iOS push delivery, and live sandbox bot-block/cost rates remain unverified.

## Hands-on sign-in runbook and grouped device walkthrough

Added a [Milestone 1 sign-in runbook](verify-sign-in.md) for a contributor's own eligible ChatGPT account. It runs first in the private Simulator session and then on a signed iPhone. It covers the callback, plan consent, model discovery, one streamed response, the local clock tool, revocation and usage-limit recovery. It also asks for screenshots of two screens that need a signed-in plan: **Review retry** at default size, the largest text size and dark mode, and the plan-pause banner. The steps were compared with OpenAI's current pages on sign-in, limitations, errors, models and sessions. [Device checks](device-checks.md) now form seven ordered groups. Each group has one setup, an estimate and rows in a results table. No check was removed.

Tests/DeviceChecks.py checks four things. Every earlier check is still present. The results table matches the walkthrough. Links into both pages resolve. The runbook names only milestones and options the launcher supports. This change is documentation only and used no account, so nothing in the runbook has been verified yet.

## Live ChatGPT sign-in and agent loop on Simulator

Revision `ddefce5`, 2027-01-01. Ran [verify-sign-in.md](verify-sign-in.md) Part A in the dedicated `Blot Sign-In` Simulator (`iOS 27.0`, `Xcode 26.6` build `17F113`) with the maintainer signing in directly on the desktop. Kept under 10 plan requests total, using fictional prompts only.

- **Verified on Simulator (live ChatGPT plan):**
  - Fresh browser callback and plan grant (`--verify-connection` observed `callback`, `browser-closed`, `plan-granted`, `models-loaded`, `plan-connected`).
  - Account-specific model discovery: 9 eligible models listed under **Options → Using ChatGPT plan** (`GPT-6.3-Astra` selected by default).
  - Streamed response (`text-delta`, `answer-complete`, `answer-restored`) with visible token streaming.
  - Local device clock tool round trip (`clock-round-trip`, `Review activity` receipt, returned UTC time matched `date -u` within 1 second).
  - Relaunch persistence (`--verify-session` relaunch opened signed in with no browser, observed `models-loaded`, and restored prior conversation history; see `docs/verify-sign-in-restored.png`).
  - End-to-end agent loop: two concurrent fictional workers ran simultaneously, and steering one worker with a targeted **Reply** follow-up produced a revised answer (`revision-restored`).
- **Observed issues / limitations:**
  - **Mid-stream Stop / Review retry (A7):** While tokens stream rapidly, the `Writing` card and its `Stop` button sit at the bottom of the scrolling transcript and continuously scroll off-screen, making `Stop` very difficult to tap mid-stream. Tapping the `Working` row in **Work and results** also returns to the scrolling transcript rather than offering a pinned `Stop` control. Because `Stop` could not be reliably tapped mid-stream, **Review retry** screenshots were not captured.
  - **Public GitHub investigation (`nrempel/blot`):** Triggering **Connections and context → Public GitHub** for `nrempel/blot` hit unauthenticated GitHub API rate limiting on the shared VM IP. Blot handled the failure cleanly, showing `Couldn’t check nrempel/blot` and `GitHub limited access. Try later or paste changes.` with recovery actions (`Check the same dates`, `Change source or dates`, `Dismiss check`).
- **Not observed / skipped:**
  - A1 (cancel keeps draft) was skipped during the interactive sign-in.
  - A8 `session-renewed` (not due within the <1h window).
  - A9 usage-limit plan-pause banner (not triggered; did not exhaust allowance).
  - A10/A11 sign-out, revocation, and simulator erase were intentionally skipped to preserve the signed-in `Blot Sign-In` simulator as Blot's live test bench.
- **Still requires a physical iPhone (Part B):** on-device Safari IPv4 loopback callback without custom scheme, on-device Keychain persistence across force-quit and reboot, on-device revocation, and real-device accessibility/VoiceOver checks.

## Keep Stop reachable while an answer streams
The composer keeps **Stop answer** in reach while Blot writes, preserves the unsent draft and stops auto-following when you scroll up.
The fictional streaming UI tests cover the stop action and draft preservation at default text size, the largest text size and in dark mode. No account or plan request is needed.

## Check the experience review stress cases

Worked through every row of [Stress cases before expanding the product](experience-review.md#stress-cases-before-expanding-the-product). `WorkerChecks.checkStressCases` in Tests/StressChecks.swift adds one portable check per row using fictional names and local files only. Local scripts/test.sh passed on Linux.

- Verified offline: an ambiguous “stop the review” with two same-titled tasks stops nothing and offers both with distinct number and file source; a saved specialist cannot be started from another channel and receives no channel history or saved facts; a correction during a pending clock approval replaces only that worker, rejects the stale approval and a stale result notification falls back to the current request; a timed-out send stays blocked with its original message, survives relaunch and only offers a reviewed retry; a late response after stopping keeps the partial answer, tool reading and stop time; a long report while reading history does not auto-scroll and is recorded as a channel update; attached text is reused exactly on retry even after the file changes or disappears, and missing files or folders do not attach; an archived channel keeps its decisions and running work in the sidebar.
- Fixed: signing out now labels each interrupted task “Paused when you signed out.” and the sign-out dialog says paused tasks and earlier answers stay on the iPhone and how to clear them. The archive dialog now says Docs watches also turn off, matching what Archive does.
- Kept as designed: plain text attachments keep recording the file name only, with no import time or version. Archive keeps turning off return checks and Docs watches, and the dialog says so.
- Still open: VoiceOver reading order, announcement behavior and spoken-instruction equivalents need a device. Live sign-out, account switching and delivery timeouts need a signed-in ChatGPT account. The two dialog text changes were not captured in the simulator from this Linux session.


## Live Activity and Needs you widget

Privacy follow-up: Live Activities now carry only route identifiers, worker count and update time, not channel names, requests or worker notes. The one-minute deadline follows the last worker update. Widget snapshots omit the unused last-answer prompt on the next write. Portable state, routing and old snapshot round-trip checks passed. Recheck the Lock Screen and all Island layouts before and after expiry, including a relaunch with old work, on a signed device.

Added an iPhone Live Activity and a Home Screen widget using local assignment state and saved answers. The portable checks and unsigned simulator build passed. On an iPhone 17 simulator (iOS 26.5), the Lock Screen and Dynamic Island rendered a fictional running assignment, and a local ad-hoc simulator build displayed both widget sizes from the shared App Group. The `blot://needs-you` link opened the Needs you filter. To reproduce, run a Debug build with `--tour --widget-preview`; the widget needs a shared App Group to read the demo snapshot. Still to verify: larger text, dark mode, VoiceOver, exact item taps with non-demo content, and App Group provisioning and activity dismissal on a signed physical iPhone.

With deferred channel history, the widget chooses its last answer from history already loaded. Its portable regression check covers a quiet channel before and after its history loads. The simulator UI was not rechecked for this storage change.

## See who receives the next message

The main composer labels the selected worker and names that worker in the send control’s accessibility label. Same-name workers show their assignment number and available source. Clearing the target restores the Blot draft and parks the unsent reply for reselecting that worker.

Local `scripts/test.sh`, strict Swift formatting and the unsigned simulator build passed. Portable checks confirmed that a targeted correction leaves the sibling worker untouched, an ordinary Blot question starts a separate turn, and both drafts survive switching channels and reopening. They also covered labels and explicit choices for corrections and descriptive stops.

On an iPhone 17 simulator (iOS 26.5), the fictional UI test confirmed that the composer names the worker, clearing restores the Blot draft, returning to the worker restores its unsent reply, and sending returns to Blot. Inspected both composer states with the keyboard open. Live steering, physical-device authorization, accessibility text sizes and VoiceOver remain unverified. No hosted tour.

## Turn a correction into a preference and a result into a routine

Inventory against PRODUCT.md found the existing channel writing preference (review, scope checks, Undo), repeating reminders from “Do this every Friday”, public return checks, quiet Saved checks, and run now, pause and stop commands already in place. This change only fills the gaps. A reusable correction now offers **Keep this format in** the channel with **Just this time** inline. The saved state shows the rule, its channel scope and that it grants no access, next to Undo. Preferences that ask Blot to act (send, email, publish, merge, delete and similar) are neither suggested nor saved. A reminder proposal from a finished result lists source, scope, destination, next run, what interrupts you and what still needs a tap, and offers only **Remind me to run this**, because unattended model work isn’t available. Saved checks read **Checked, no changes** or **Couldn’t check**, with missed dates kept open. Stored raw values are unchanged. `--tour --routine-tour` adds a fictional Studio channel for simulator review. The tour keeps a preference in memory only and never schedules reminders.

Verified locally: scripts/test.sh (new RoutineChecks cover action rejection, suggestion filtering, routine summary text and distinct check labels; pause, run now and stop remain covered by existing History checks) and the unsigned `xcodebuild build-for-testing` for the iOS Simulator. On an iOS 26.5 iPhone 17 simulator with `--tour --routine-tour`, exercised the inline offer, the editor, rejection of “Put the screenshots first and email it to Pat”, save with scope and Undo, the routine proposal and Saved checks with both labels. Unverified: scheduling a real notification and opening it from the lock screen, Dynamic Type at accessibility sizes, dark mode, VoiceOver order, and the deterministic UI tour tests (not run). No device or live ChatGPT account was used.

## Contributor guide and community files

Added CONTRIBUTING.md, CODE_OF_CONDUCT.md (Contributor Covenant 2.1), SECURITY.md, bug and feature issue forms and a pull request template, linked from the README. The contributing guide now holds setup, the `--tour` demo, `scripts/test.sh` and its live flags, strict swift-format and pull request expectations, with the product principles from AGENTS.md in brief. Docs only.

Local scripts/test.sh, including the Markdown link check, and strict swift-format lint passed on Linux. The issue forms parse as YAML. Not verified: how GitHub renders the issue forms and template chooser until merged to main. Private vulnerability reporting is currently disabled in the repository settings, so SECURITY.md falls back to a detail-free contact request issue until a maintainer enables it. No app change, so no simulator review.

## Static landing site and GitHub Pages workflow

Added a static landing site under `site/` (`index.html`, `privacy.html`, `style.css`, `.nojekyll`, and copied `Design/Blot.svg` and tour screenshots under `site/assets/`) with no JavaScript, trackers, analytics, or external fonts, monochrome ink light and dark mode via `prefers-color-scheme`, and a draft privacy policy rendered from `docs/privacy-policy.md`. Added `.github/workflows/pages.yml` with pinned action SHAs (`pages:write` and `id-token:write`, triggered only on `main` pushes touching `site/**`, `docs/oauth/client-metadata.json`, or the workflow itself and `workflow_dispatch`), staging `docs/oauth/client-metadata.json` to `oauth/client-metadata.json` when present alongside `.nojekyll`. Updated `README.md`, `CONTRIBUTING.md`, and `docs/release.md` with setup instructions for enabling Pages (single GitHub Actions source) and room for a future `site/.well-known/` OAuth client metadata file.

Verified locally on Linux with `python3 -m http.server -d site`, headless Chrome screenshots at phone (390×844) and desktop (1280×900) widths in light and dark mode, `Tests/Project.py`, `Tests/DeviceChecks.py`, `Tests/Delegation.py`, and `Host/test_jobs.py`. Unverified: live GitHub Pages deployment until the maintainer enables **Settings → Pages → Source: GitHub Actions** and merges to `main`. No app change, so no simulator review.

## Security audit and hardening

[docs/security.md](security.md) records the threat model, controls and residual risks. Three gaps were fixed. Attachments, calendar copies and quoted answers now reach the model without Unicode tag characters or direction overrides, which a review cannot show. Commit, pull request and documentation titles also lose control and zero-width characters. A web citation is refused unless its label names the public host that opens, which rejects percent-encoded separators, IP addresses and local names.

Verified on Linux with Swift 6.1.2: `scripts/test.sh` including the new `Tests/SecurityChecks.swift`, `Host/test_private_phone.py`, `Host/test_loopback.py` and `Host/test_simulator.py`. The new checks cover hostile tool requests and repeated calls, hidden text in attachments and calendar copies, forged GitHub rows and links, deceptive citation hosts and automatic channel scope.

Unverified: the Xcode build, Keychain behavior, the share extension and citation links on an iPhone or Simulator. No view changed, so no simulator tour was run. `Blot/GitHubConnection.swift` was read in its open proposal and left unchanged.

## Read-only public page tool

The model can ask Blot to read a public page through a fourth local function, `open_page`. It is off in every channel until the person allows it from an inline prompt the first time the model asks. [docs/security.md](security.md#public-web-pages) lists the controls: supplied addresses only, HTTPS public names, address checks after DNS and after connection, three validated redirects, GET without cookies or credentials, 2 MB, three text types, script and hidden-element removal, the connector untrusted-evidence label, five pages per request, a saved receipt for each call and a checked source link on the answer.

Verified with `scripts/test.sh`, strict swift-format lint and an unsigned iOS Simulator build-for-testing. The new `Tests/WebPageChecks.swift` uses a stub resolver and transport and covers private and reserved addresses, refused addresses, redirects to private destinations, a changed address after lookup, oversized bodies, wrong content types, injected page text staying under the label, hidden Unicode, the call cap and the unanswered and declined channel states.

An independent security review of the first version found three Medium and eight Low issues. Fixed and covered in `Tests/WebPageChecks.swift`: the person's own spelling of the address is requested and recorded, and encoded reserved characters never match plain ones (M1). Unmatched end tags cost constant time, nesting inside a hidden element is capped, the parser checks for cancellation, trailing punctuation trims are capped, and worst-case pages of about 2 MB are timed (M2). A refused login or client-certificate request is a “site asks for a sign-in” failure with a receipt (M3). A network's own NAT64 prefix is found and checked (L2). Turning pages off cancels a fetch in progress, is read before each redirect and leaves a receipt (L3). Receipts list every contacted host (L4). CSS comments, escapes, numeric values, more hiding styles, `popover`, stray end tags, nested script escapes and the other comment endings are handled (L5). Characters Unicode defines as invisible are dropped except where they shape emoji or Arabic and Indic text (L6). Page text sits between two copies of a random mark after the source list (L7). Bare file names are not addresses and one twenty-second limit covers the call (L8). L1 stays a documented residual risk: a name that changes between lookup and connection can get one TLS handshake with a private address.

Unverified: a live page fetch with `URLSession` and `getaddrinfo`, the reported remote address on cellular, VPN or NAT64 networks, the inline prompt and receipts on an iPhone or Simulator, and a real model choosing the tool. No simulator tour was run.

## Read Calendar and Reminders when asked

The model can call two read-only tools, `calendar_events(start, end, calendars?)` and `reminders(list?, due_before?, include_completed)`. Both are off for every channel. The first request stops on an inline card that names what is read and sent to OpenAI. The person chooses calendars or lists there, which is the only place the iOS prompt can appear, and then confirms the usual retry review. Channel details can change the choice or turn it off. A read covers at most 31 days and 50 items, leaves out notes, guests and links, runs text through `Untrusted.visible`, labels rows as untrusted evidence and leaves a receipt without event text in **Review activity**. One read may follow a clock reading so the model can learn the date first. The clock returns UTC with the phone’s local time, UTC offset and IANA time zone, so day ranges use the local day; a portable check covers 22:30 local, where the UTC day has already changed. A result already read is held if access is turned off before it is sent, day-only reminders are overdue after their day ends, and canceled events are left out. Nothing writes to EventKit.

Verified: `scripts/test.sh` with the new `Tests/DeviceDataChecks.swift` and `WorkerChecks.checkDeviceData`, strict swift-format lint, the unsigned simulator build and a local Simulator review of `--tour --device-data-tour` at default text, largest text and dark mode using fictional records.

Unverified: the iOS Calendar and Reminders permission prompts and a real EventKit read, on a device or Simulator, and a live model choosing the tools. The fictional tour finishes locally and makes no model request.

Visual checks to keep: the consent card in a channel and in the thread, the chooser sheet, the **Review activity** receipt and **Channel details → Calendar and Reminders**.

## Open a channel from Shortcuts or Spotlight

Added Ask Blot in Channel, Open Channel and What Needs Me. The Ask route only prepares a draft; a displaced text draft stays in Saved drafts and a worker reply stays with the worker. What Needs Me uses the existing Channels filter and reports counts only. Spotlight uses a protected local index with channel names and a generic label, not conversation or draft contents.

Verified on macOS: `scripts/test.sh`, strict Swift lint for the new sources and the unsigned generic iOS Simulator build. Portable checks covered channel lookup and routing, archived and missing channels, draft preservation and relaunch, attachment refusal, count-only summaries and the Spotlight projection. The built app contained three foreground intents and six shortcut phrases.

Visually checked on the iPhone 17 Simulator (iOS 26.5) using the [fictional launch routes](tours.md#local): Travel opens with its unsent composer draft, and Channels opens with Needs you on and the fictional blocked item visible. Siri recognition, the live Shortcuts handoff, Spotlight indexing and tapping a system search result remain unverified; the tour does not donate fictional channels.

## Private GitHub groundwork

Added read-only private GitHub access with the GitHub App device flow and no client secret. Connect is offered in channel settings and inline in the commit review, after explaining the account, read-only access, what reaches OpenAI and the purpose. Each account has its own Keychain item. Channels bind an account explicitly, reconnect must approve the same user, and disconnect cancels pending approvals, discards in-flight reads, removes bindings and clears Keychain. Private reads reuse the public commit and pull request path, so evidence keeps the same github.com links and partial versus empty distinction. The client ID and app slug are empty build settings. See [providers](providers.md#private-github-groundwork) for the registration the maintainer must create.

Local scripts/test.sh passed with stubbed GitHub covering configuration, device polling and slow-down, denial, expired codes, disabled device flow, a spoofed verification page, two accounts with isolated tokens and bindings, no silent fallback, same-user reconnect, pagination caps, empty results, rate limits on the first and second page, organization refusal, refresh rotation, revoked tokens, disconnect during a page, between pages and during a pending reconnect, cancelled approval and a Keychain failure. The unsigned simulator build passed. Simulator screens were checked with the fictional `--tour` account (connect, consent, code, binding, account detail, disconnect) and the inline prompt with `--source-tour`; the fictional account never touches the network or Keychain.

Unverified: no GitHub App is registered, so device approval, the real token and refresh responses, app installation, SSO and organization policies, Keychain on device and live private commits have not been exercised. Upstream revocation is not possible from a public client. Background return checks stay public-only. Check VoiceOver, large type and dark mode on the new screens in the next batched visual review.

## Private GitHub review fixes

Fixed the nine findings from the [security and correctness review](https://github.com/nrempel/blot/pull/3). Device approval survives dropped, failed and throttled polls. The store refuses anonymous checks in a bound channel. Staggered 401s share one token rotation and no read signs a request after a disconnect. Grants without an account record are deleted at launch, and an unfinished Keychain deletion is recorded and retried. Accounts and bindings belong to one local workspace, and deleted channels lose their binding. Only the two commit and pull request request shapes are signed. Approval never replaces a binding chosen while the code was pending. Secondary rate limits and empty repositories are classified correctly. The copied code stays local and expires.

The account list is now written before any change takes effect. A failed save changes nothing and is shown in settings. An unreadable list pauses GitHub reads instead of being treated as empty, and offers retry or explicit removal. The Keychain service follows the bundle identifier.

Local scripts/test.sh passed on Linux with a portable check for each fix and for save, load and Keychain failures. Not built with Xcode here: `Blot/GitHubSettings.swift`, `Blot/Blot.swift`, `Blot/Sources.swift` and the Keychain vault changed and need the unsigned simulator build. The new settings rows for a save error, an unreadable list and an account that is not removed yet have not been seen on a simulator. Add them to the next batched visual review with VoiceOver and large text. Everything listed as unverified under Private GitHub groundwork still applies.

Second review round, four fixes. Background App Refresh skips channels bound to an account instead of stalling on the oldest one. Accounts connected before ChatGPT sign-in carry their workspace, so a failed save during the claim no longer hides them and the claim is retried at each launch. A grant rotated during a workspace switch is saved for its account. Saved-check recovery in a bound channel shows why it can’t run and offers only actions that work. The one-time “check now” proposal is not offered there either. Local scripts/test.sh passed with a portable check for each. Still not built with Xcode: `Blot/Sources.swift`, `Blot/Blot.swift` and `Blot/GitHubSettings.swift` changed again.

Third review round, two fixes. A recognized “check now” in a bound channel now shows the bound-channel explanation with **Change source or dates** and **Dismiss check** instead of falling through to a ChatGPT message. Account records saved without a workspace before sign-in are claimed by the workspace whose channel chose them, deleted from Keychain when no channel ever chose them, and otherwise listed in settings for removal. Local scripts/test.sh passed with a portable check for each. Not built with Xcode: the new alert in `Blot/Blot.swift` has not been seen on a simulator.

Fourth review round, three fixes, then a merge of main after the buildable-folder conversion. **Change source or dates** on a refused “check now” now opens the commit review continuing from the refused check's reviewed boundary instead of the seven-day default. Records without a workspace that no channel in the opening workspace chose are deleted from Keychain rather than listed, so one workspace never sees or removes another's login; the settings rows for them are gone. Claiming a record brings only that workspace's channel choices, and choosing None ends an unclaimed earlier choice. Local scripts/test.sh passed with a portable check for each. Not built with Xcode.

After main added the public ETag cache, reads made with a connected account use a cache that keeps nothing, with a portable check that no validator is sent and nothing is stored. The GitHub sources were formatted with swift-format for the new lint step.

After merging main at e81c64e, GitHub Keychain items use the same attributes as the MCP connector vault: not synchronizable and in the data protection keychain. Local scripts/test.sh, strict swift-format lint and the unsigned generic iOS Simulator build passed. Not rerun in the Simulator.

## Persistence reliability and large-workspace performance

Hardened local archive recovery in `Blot/Storage.swift` and optimized large-workspace launch, channel switching, scrolling and typing latency across `Blot/Storage.swift`, `Blot/Workspace.swift`, `Blot/Store.swift`, `Blot/Blot.swift` and `Blot/Channels.swift`.

- **Corruption recovery & backups:** `Archive.loadRecovering` recovers intact channels when a page file or `workspace.json` is truncated or contains invalid JSON, falling back to `workspace.json.backup`, rebuilding channels from surviving `.pages/*.json` files, or salvaging complete channel objects from truncated legacy single-file archives. Every file that recovery is about to replace (a damaged page, the index that still named it, a damaged backup index) is first copied to a `.corrupt` file beside the index. If that copy cannot be written, the load fails and nothing is replaced. Identical bytes are kept once, so repeated launches cannot fill the disk. Recovery removes only what `Workspace.restore()` would reject and never sweeps unreferenced pages; only a clean load does.
- **Unreadable is not damaged:** Only a page that fails to decode counts as damage. Any other failed read of an existing file, for example a protected file while the device is locked, fails the load and changes nothing. If it happens later while reading deferred history, the channel shows what could be read, a save that would replace the unread pages fails, and the next save merges with the pages on disk once they can be read.
- **Schema migration, atomic writes & low disk space:** Legacy v0/v1 archives omitting newer optional or default fields (including `Turn` and `Worker` defaults) migrate cleanly. A newer index, workspace version or backup index is refused before recovery can write. Index and page writes use `.atomic` and `.completeFileProtection`, clean up newly staged pages on failure, and keep the last committed index and pages intact under simulated `CocoaError.fileWriteOutOfSpace`.
- **Large-workspace performance:** Added per-channel index summaries and deferred history. When the index names more than 64 pages (2,048 turns), a channel whose summary proves it quiet keeps its turns on disk. `Channel.turns` is a `History` property wrapper: reading deferred turns loads them, so search, reminders, export, delete and every other reader see the whole channel, and a save keeps the committed pages of any channel that is still deferred. The selected channel and any channel with unread results, working, blocked or paused tasks, a reply target, follow-ups, a repository check or a browser job load at launch, as does every channel of an index written before summaries existed. Launch, the sidebar, previews and streaming updates use `liveTurns` and never load deferred history. The cached preview holds only the last line of history, so a draft or notice that no longer exists is never shown. Also cached the `Store` selected-index lookup, added a direct `$store.draft` binding, an `Equatable` transcript view (`TranscriptTurns`), and a fast prefix check before recurring-reminder parsing on each keystroke.
- **Cut characters and taken-back requests:** an index cut inside a multi-byte character is recovered from the backup instead of locking the workspace, and text nested too deeply is still refused without writing. A request added to a partly read channel, saved and then removed stays removed.
- **Storage checks alone:** after `scripts/test.sh` has built `.build/check`, `.build/check --storage` reruns only the storage suites.
- **Local macOS benchmark (`./scripts/benchmark.sh --channels 200 --turns 2500`, 1,000,000 messages):**
  - Cold launch (`Store.init`): 9,950.36 ms → 57.93 ms (~172x faster)
  - Cold launch (`Archive.load`, eager): 10,773.56 ms → 3,001.63 ms (~3.6x faster)
  - Sidebar + 200 previews: avg 416.05 ms → 1.49 ms (~279x faster)
  - Channel switch (`Store.open`): avg 61.46 ms → 24.00 ms (~2.6x faster)
  - Scroll anchor update: avg 0.31 ms → 0.04 ms (~7.8x faster)
  - Composer keystroke: avg 4.18 ms → 0.46 ms (~9.1x faster)
  - Draft autosave checkpoint: avg 62.36 ms → 12.07 ms (~5.2x faster)
- **Verified:** `scripts/test.sh` (including new corruption recovery, schema migration, atomic write, low-disk-space and lazy-loading tests in `Tests/StorageChecks.swift`), `xcrun swift-format lint --strict`, `xcodebuild build-for-testing` for iOS Simulator, and `testSwitchUnsentDraftsAfterRelaunch`, `testScreenshotTour`, and `--tour` light/dark captures on iPhone 17 Simulator (iOS 26.5).
- **Unverified:** Physical iPhone hardware performance (including 120 Hz scrolling, keyboard rendering and memory footprint on device with 200x5k workspaces), real OS-level full-disk exhaustion on iOS, and live signed-in ChatGPT inference.

## Split the large files and add a router

Workstream D1 of the [design plan](design.md#d1-foundation-split-files-add-a-router-change-nothing-visible). `Blot.swift`, `Channels.swift` and `Store.swift` are divided into the files of the ownership table, attention and check types left `Workspace.swift`, and the follow-up editors left `ChannelBrief.swift`. Apart from access levels, the split commit only moves code. Nothing visible is meant to change.

The conversation now has one `Router`: a `Route` for pushes, one `Sheet` enum and one `.sheet(item:)`. A second sheet waits for the first to close, as SwiftUI did with separate modifiers. A notification waits for the closing animation too, and for voice and the camera, which the earlier rule missed. The camera keeps its own full-screen cover. The Microsoft 365 consent sheet offered above the draft goes through the router too, so changing channel can’t close it during sign-in. That sheet hasn’t been run on a Simulator or device.

`scripts/portable-files.sh` derives the portable sources from their imports. `Tests/Project.py` enforces the surface budget at today's numbers: 37 sheets and covers, 52 alerts, 29 confirmation dialogs and 46 toggles.

- Verified on Linux: `scripts/test.sh`, including the saved-workspace suites with unchanged bodies and `Tests/RouterChecks.swift`, which walks sheets through opening, closing and waiting while a notification is pending. Strict swift-format lint passes.
- Unverified: matching tour captures before and after, the UI tests, a real notification tap during each sheet, voice, camera and live sign-in.

## Exercise inference flows without an account

The [Debug test server](testing.md) drives Blot's usual streaming and recovery paths from local HTTP/SSE fixtures without using a ChatGPT account. The Test server badge distinguishes the conversation and settings from live activity. The hosted workflow runs only on manual dispatch.

Eight UI tests passed on the local iPhone 17 Simulator (iOS 27.0), covering streamed replies, a clock tool round trip, concurrent workers, steering, draft preservation after stopping and relaunching, plan-limit recovery, revocation and reviewed retry. Inspected all eleven exported screenshots. Real-account authorization and live plan behavior on a physical iPhone remain unverified.

## Prepare for TestFlight and App Store review

Completed the privacy manifest with empty tracking domains and the three data types OpenAI receives. Set the export-compliance key. Rewrote the calendar permission text to say what is shown and copied. Added a [release checklist](release.md) with privacy answers, review notes, manual TestFlight steps and a screenshot checklist. Nothing was signed, uploaded or submitted, and Xcode Cloud stays disabled.

Local scripts/test.sh passed. The unsigned Debug simulator and Release device builds succeeded. Both built apps contain the encryption key, manifest and new calendar text. The Release app has no camera text and references no camera framework classes. A temporary UI test, not committed, confirmed the calendar prompt on an iOS 26.5 simulator. The fictional tour opened on an iOS 27.0 simulator.

On that iOS 27.0 simulator the calendar prompt did not appear in two attempts, and Blot showed its access-denied message in one. The cause is unknown. Check the prompt on an iPhone running iOS 27.

Still unverified: signing, archive validation, Xcode's privacy report, App Store Connect's handling of the encryption key, and the review notes against a live ChatGPT sign-in. Blot needs an in-app privacy policy link, a published policy and a review account before App Store review. Confirm OpenAI's retention terms for ChatGPT plan requests before submitting the privacy answers.

## App Store listing material

Added the [App Store listing](app-store.md): name, subtitle, promotional text, description, keywords, URLs, age rating answers, privacy answers by destination, export compliance, review notes, TestFlight text and a shot list mapped to the UI test tour. Nothing was entered in App Store Connect or published.

Reading the source for the privacy answers found two gaps. Camera photos attached to a message reach OpenAI, so the privacy manifest and the answers now declare Photos or Videos. The Release camera text mentioned the Debug-only invitation scanner and no longer does. The microphone, Calendar and Reminders texts were accurate. Speech recognition, Photos and local network need no text: Blot uses on-device transcribers, the system photo picker and a `127.0.0.1` listener. The listing covers the default build; it marks what to change when a build enables Microsoft 365 or publishing to GitHub, and holds the Use a computer text back until that feature, verified live in the Simulator, is verified on a physical iPhone.

`python3 Tests/Project.py` passed on Linux. No Swift source changed. Still unverified: the changed camera prompt in a Release build on a device, that the on-device transcribers never raise a speech recognition prompt on a physical iPhone, and every listing claim against a live sign-in. The Pages URLs in the listing return 404 until Pages is enabled.

## Review a write before it is sent (gated, stubbed only)

Added a generic decision record for actions outside Blot, an inline card and two GitHub adapters: open a pull request and post an issue or pull request comment. The capability is off in every build. No write-capable connection, registration or credential exists, nothing in the app creates a decision, and investigations remain read-only. A Debug-only stand-in behind `--tour --write-tour` answers from memory for review. Its completed card says nothing was created and offers no link.

- Verified with `scripts/test.sh` against stubbed HTTP: approve, decline, edit then approve with the stale approval ignored, access revoked between approval and the request, another account or repository offered instead, a timeout followed by reconciliation that finds the result or confirms its absence without a second `POST`, three simultaneous taps plus one during flight, relaunch after approval and relaunch during flight from the saved archive, a failed save before sending, refusals, ambiguous success answers, a correction withdrawing its decision, the gate being off and the credential staying out of the saved workspace.
- Verified locally in the iPhone 17 Simulator with Xcode’s unsigned build, signed out, fictional data: `xcodebuild build-for-testing`, and `testWriteApproval`, `testUnconfirmedWriteIsChecked`, `testWriteIsOffWithoutConnection` and `testWriteApprovalAtLargestTextSize`, which reaches all three actions at the largest accessibility size. Looked at the card pending, edited, completed, unconfirmed and gated off in light mode, pending in dark mode and at the largest accessibility size. No hosted tour.
- Unverified: any real GitHub request or response, real authorization, revocation and organization policy, Keychain storage for a write grant, two devices acting on one decision, VoiceOver focus order on a device, Reduce Motion and Increase Contrast. Nothing yet proposes a decision from a model response. That needs its own tool definition and review.

## Hand off to a coding agent (gated, stubbed only)

Researched the documented ways to give a repository task to an agent the person already uses and recorded them in [coding-handoff.md](research/coding-handoff.md). GitHub’s agent tasks API for Copilot cloud agent is the only documented path that works from the phone with a user token. Codex cloud tasks have no documented start interface for another app. Added that API as a third write adapter with read-only status and pull request evidence, an entry on the channel page and a composer. It is off in every build: the default capability excludes the adapter and no write-capable connection exists. A Debug-only stand-in behind `--tour --handoff-tour` answers from memory and says nothing was sent.

- Verified with `scripts/test.sh` and strict swift-format on Linux, stubbed HTTP only: exact request and single send, repeated and stale approval, access lost before sending and before a check, access for another repository, all eight task states, one read per unfinished hand-off when Blot comes to the foreground with settled, unsent, unconfirmed and archived ones left alone, failure and missing evidence never Ready, evidence only from the approved repository, unsafe branch names never requested, timeout then reconciliation without a second `POST`, refusals, gates and the credential staying out of the saved workspace.
- Unverified: any real GitHub request, the preview API’s actual shapes, plan and organization policy, a real authorization or Keychain grant, revocation, background checks, VoiceOver on a device. The two new UI tests (`testCodingHandoff`, `testCodingHandoffIsOffWithoutConnection`) were written on Linux and have not been run, and the composer and card have not been looked at in the simulator.

## Accessibility pass on main screens

Audited the conversation, channel brief, sidebar/channels, Needs you, settings/details, Work and results, and sign-in screens in the iPhone 17e Simulator (iOS 26.5) with `XCUIApplication.performAccessibilityAudit` and visual inspection under Increase Contrast and largest accessibility Dynamic Type (`AX5`). Kept PR #4’s four large-text layouts untouched.

Fixed:
- Expanded `Prepare`, `Set alert`, `Complete`, `Review in Calendar`, `Original request`, `Later`, and `Delete request` tap targets to at least 44pt inside their button labels, eliminating the hit-region audit failures in the channel brief.
- Excluded the decorative `ChannelSeal` monogram text and decorative chevrons/checkmarks/status icons from the accessibility tree so VoiceOver does not read stray glyphs, and added `.isSelected` to the active account row.
- Removed fixed line limits on opening follow-up and channel-role text at accessibility Dynamic Type sizes.
- Added `@Environment(\.colorSchemeContrast)` support for `WritingSurface`, disabled `ComposerKey`, prompt bubbles, task cards, and `BrowserImage` borders, and raised worker-row chevron contrast from `.tertiary` to `.secondary`.

Verified: `scripts/test.sh` (all portable suites and 20 Python checks), the unsigned generic iOS Simulator `xcodebuild build-for-testing`, and the new deterministic `BlotUITests/AccessibilityTests.swift` suite (`testAuditMainTourScreens` and `testAuditSignInAndEmptyConversation`) passing with zero hit-region, description, detection, or trait audit failures on the iPhone 17e Simulator (iOS 26.5). Visually verified `--tour` captures at `AX5` + Increase Contrast (light and dark) and default size + Increase Contrast.

Still unverified: physical-device VoiceOver spoken focus order and rotor navigation, system Bold Text on hardware, and live signed-in / real-account states.

## Connect GitHub for reviewed writes (stubbed only)

**Simulator-only — timeout tour recheck.** On `c26d5673`, **Check GitHub** failed after a fictional timeout: the stub omitted the HTTP date and pull request title. With the corrected in-memory responses, iPhone 17 / iOS 26.5 showed one demo receipt per approved action (pull request and issue comment), with no retry or link. No live GitHub writes or physical device tested. On the same baseline, **+ → More → New channel from draft** was reachable after scrolling, and the unsent draft moved from General to Launch and survived another relaunch without a duplicate.

Made the review card from the section above usable with a connection a fork configures. GitHub’s documentation, read on 2027-01-01, requires a client secret for the web flow even with PKCE and none for a GitHub App’s device flow or for refreshing a device-flow token, so Blot uses a GitHub App with device flow. The client ID comes from `BLOT_GITHUB_WRITE_CLIENT_ID` in `Config/Local.xcconfig`, a second GitHub App apart from the read-only `BLOT_GITHUB_CLIENT_ID`, because every user token of one app carries that app’s permissions. The project ships none. Unset, no authorizer exists, the channel setting is absent and a card cannot be approved. Setup is in [providers](providers.md#set-up-a-fork).

A grant is one account and one repository, kept in its own Keychain service apart from read connections, chosen per channel. `GitHubWriteAuthorizer` asks GitHub again at approval for the account ID, the installation’s Issues and Pull requests write permission and the repository ID before leasing. Only the two existing adapters can send. The channel’s screen lets a person write a comment or pull request, which becomes a pending card. Nothing yet proposes one from a model response.

- Verified with `scripts/test.sh` against an in-memory transport (`Tests/GitHubWriteChecks.swift`): unset and malformed client IDs; device flow pacing including `slow_down`; denial, expiry, device flow disabled and a token carrying scopes; app not installed, installed for another owner, read-only permission, suspended; one Keychain item per account and repository with nothing stored on refusal or cancel; a lease for the exact account and repository only, with another repository, login, account or provider refused without a request; permission reduced, repository removed or replaced by the same name, outage and a token answering for another account between connecting and approving; one shared refresh for simultaneous callers, rotation saved, refused refresh ends the grant and an outage keeps it; disconnect clearing Keychain before an unauthenticated revocation, withdrawing only that account’s pending cards and leaving a second account intact; and the real authorizer behind `WriteDesk` sending one `POST` with that grant’s token only after approval. The saved workspace never contains a token, and no request carries a client secret.
- Verified in `Tests/WriteChecks.swift`: after a timed-out pull request, one row with the same head, base, exact title and account created since the attempt (ten seconds of skew allowed) becomes the receipt. No row, another author, an earlier one, another head, another base, another title, or two matching rows each leave the write unconfirmed with “Check GitHub before trying again” and a link to the pull request list, and nothing is sent again. A pull request lookup no longer ends as “Not sent”.
- `scripts/doctor.sh` now reports both optional GitHub client IDs and fails on a malformed one, a shared one or a client secret. Unverified: it needs Xcode, so only the new checks were run on Linux against sample configs.
- Independent security review fixes, each verified with a portable check and none against real GitHub or on a device:
  - Clock (H1): the attempt is placed on GitHub’s clock, taken from the `Date` header of the access check just before sending and saved with it, and “not found” never becomes “Not sent”. Phones 10 minutes fast, 10 minutes slow, a day fast, and moved a month forward or two hours back after sending all reject an identical older comment and confirm the delivered one with one `POST`. No match, an older identical comment, other text, two matches and an answer without a `Date` header each stay unconfirmed.
  - Workspace (H2): a grant records its ChatGPT workspace, which is part of its ID. Another workspace lists nothing, gets no lease or status without a request, and cannot disconnect it. Signed out, nothing is leased: the authorizer check is portable, while `Store.publisher` returning none after ChatGPT sign-out and the new screen states are unverified. The revocation retry on opening Blot is also unverified on a device. Keycap emoji such as 1️⃣ pass the hidden-text check.
  - Disconnect (M1): a review GitHub refused is declined on disconnect and cannot be approved after reconnecting. Approval also requires the review’s channel to publish to that account and repository still.
  - Permissions (M2): `contents`, `administration`, `workflows` or `secrets` on the installation refuses the sign-in and, later, every lease. For a private repository the code screen says the sign-in covers every repository the app is installed on. Narrowing on refresh was not tried because GitHub does not document it. The screen text is unverified.
  - Expiry (L1): a token without an expiry and refresh token is refused and revoked at sign-in and at refresh.
  - Revocation (L2): tokens GitHub did not confirm revoking wait in a separate Keychain record and are sent again at launch and before the next sign-in.
  - Hidden text (L3): bidirectional, zero-width, tag and control characters are refused in titles, descriptions and comments; emoji with joiners pass. A branch mixing ASCII letters with another alphabet is refused.
- Dark mode: the Simulator E2E found the approve button (**Open PR**, **Post comment**) was a white pill with a white label. The label now takes the background color on the primary fill. Added `testWriteApprovalInDarkMode`, which captures the actions and asserts contrast inside the button. Unverified: the fix and the new UI test were written on Linux and have not been run in a Simulator; CI only compiles them.
- After D1: the channel row moved to `ChannelPage.swift` and the empty-channel condition to `Conversation.swift`. The connect and draft screens are pushed pages instead of sheets, so the sheet budget of 37 is unchanged. Frozen files carry five lines: two in `Blot.swift` (revocation retry on opening), one in `Store.swift` (the capability) and two in `Workspace.swift` (`Channel.writeAccess`). Unverified: the pushed pages have not been seen in a Simulator.
- Verified: strict `swift format lint` on Linux for the changed files.
- Unverified: every real GitHub request and response, a real app registration, `repository_id` narrowing, refresh rotation, the revocation endpoint, organization approval and SAML, rate limits, and Keychain on a device. The new screens have not been seen in a simulator or on a device: layout, Dynamic Type, dark mode and VoiceOver are unchecked. The native `xcodebuild build-for-testing` result is the pull request’s macOS check.

## Living documents (first slice)

**What changed** now clears when you edit a section or restore an earlier version. A later update from Blot compares against the version you were reading. The earlier versions still have their own change lists. Simulator recheck: open a document with an unseen update, restore v1, go back to the document and confirm the previous update is gone without reopening the page.

A channel can keep a document made from a finished answer ([design](living-documents.md)). New code is in `Blot/LivingDocument.swift` (Foundation only) and `Blot/LivingDocumentView.swift`. Existing files change by one stored property on `Channel`, one request method and one settle call in `Store`, and four lines that place the views. Documents are stored as an optional `Channel.documents` array in the existing JSON archive, so an archive written before this change loads unchanged and needs no version bump. The design's SwiftData model is not used.

An update is one ordinary request in the open channel on the Sign in with ChatGPT route. It is never sent when `canRequest` is false, never uses the optional API key, and is not available in the tour. The on-open routine starts at most one due document, only while Blot is active. The reply is untrusted text: only `http` and `https` links become links, and a reply cannot replace text the person edited or restore a section they removed without their choice.

- Verified with `scripts/test.sh` on Linux (`Tests/LivingDocumentChecks.swift`): splitting an answer into sections and links, rejecting non-web links, append-only dated versions, no-change receipts that keep the version and keep checked time separate from updated time, the Added, Changed and Removed list, the person's edits, additions and removals surviving an update with the differing update held as Needs you, accepting and declining a held update, restore as a new version, failed, partial, stopped and removed requests never becoming Ready, a version or a check, the routine's due rule, Markdown export, loading a pre-document single-file archive, saving and reloading documents through the paged archive and through `Store`, per-channel isolation, and no request while signed out. Strict `swift-format` lint passes.
- Verified by CI only: the unsigned `xcodebuild build-for-testing` on the pull request. See the pull request for the run.
- Unverified: every screen in a simulator or on a device (layout, Dynamic Type, dark mode, VoiceOver order), a real update against ChatGPT including how well the model keeps headings and replies `NO CHANGE`, the on-open routine firing on a real foreground, and a refresh that is interrupted by backgrounding. No UI test or screenshot exists yet.
- Not built: the inline suggestion under an answer, a compact transcript receipt, sidebar Needs you and Since you left entries for documents, deterministic local pre-checks before a model request, per-section "Couldn't check", PDF export, CloudKit, and the Agents API scheduled route. The `agentsAPIScheduled` case is reserved and nothing selects it. Against the current [Sign in with ChatGPT preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), the plan route still has no background mode, so unattended updates stay out of scope for this route.

## Suggest a channel name on device and start a new task from the Action Button

Added an optional **Suggest a name and shorter role** button to New channel. It uses only Apple's on-device `SystemLanguageModel.default` behind `canImport(FoundationModels)` and an availability check, and is absent otherwise. Output is treated as untrusted: trimmed, length-limited, rejected when it repeats an existing channel name or echoes the role, and applied only on tap. Added a **New Task** App Intent and shortcut that opens the last selected channel with the composer focused, keeps the existing draft and sends nothing; it refuses when that channel is archived or missing. New Task also closes an open voice conversation, which stops the microphone and speech through the sheet's existing teardown; turns already in the channel stay. Other shortcuts still leave voice paused.

The Control Center control is not shipped. A `ControlWidget` needs a WidgetKit extension, and main has none; the only one is in the open Live Activity pull request (#22). The control should be added to that bundle once it lands, reusing `NewTaskIntent`.

Verified on Linux: `scripts/test.sh` and strict `swift format lint` for the changed sources. Portable checks covered no model, model not ready, blank and overlong roles, a thrown error, blank output, cleanup, duplicate and overlong names, echoed summaries, and new-task routing with draft preservation and archived-channel refusal. `Tests/Project.py` checks that Foundation Models is imported in one file with no Private Cloud Compute or networking reference.

Unverified: the Foundation Models code path itself (generation quality, languages, refusals, availability states) on an Apple Intelligence iPhone, the suggestion button's appearance, Dynamic Type, dark mode and VoiceOver, Action Button assignment, the locked-device authentication prompt, composer focus after a cold launch from the intent, and the voice sheet actually closing with audio stopped and the composer focused when New Task runs mid-conversation (only the routing decision and the engine reset are covered by portable checks). The native build and lint are checked by CI on the pull request.

## Live Simulator retest of newly merged features (e81c64e)

Retested `main` at `e81c64e` on Xcode 26.6 (`17F113`), iOS 27.0 Simulator (account-free tests on iPhone 17, live signed-in checks on `Blot Sign-In`). All results below are Simulator-only and are not device-verified.

- **Signed-in session survival (`Blot Sign-In`):** **Pass** — rebuild and reinstall at `e81c64e` preserved the Keychain ChatGPT session (`Observed session-renewed`, `Observed models-loaded`, no browser).
- **Account-free E2E tests (`scripts/e2e.sh`, #47):** **Pass** — `FakeResponsesUITests` executed 8/8 tests with 0 failures against the local fake Responses server and exported all 11 screenshots.
- **Accessibility audits (`BlotUITests/AccessibilityTests`, #60/#61):** **Pass** — 2/2 tests (`testAuditMainTourScreens`, `testAuditSignInAndEmptyConversation`) passed with 0 failures.
- **First-run flow (#56):** **Pass** — clean signed-out launch displayed the ink drop mark, `What’s on your mind?`, `Continue with ChatGPT`, and the composer voice button. (Note: unsigned `CODE_SIGNING_ALLOWED=NO` Debug launch shows `Unlock Keychain and try again.` when Keychain entitlements are absent.)
- **Write-review tour (`--tour --write-tour`):** **Pass** — rendered the inline **Open a pull request** approval card (`Needs your decision. Nothing has been sent.`, repository/branch/account/title/description/changes/effect, and Open PR / Edit / Decline actions).
- **Voice conversation (#58, Simulator):** **Pass (graceful Simulator fallback on the earlier sheet)** — the microphone prompt and unsupported-language pause worked without a crash. The [full-screen redesign](#full-screen-voice) supersedes that sheet. Real microphone speech recognition and audio playback still require a physical iPhone.
- **Camera attachment (#59, Simulator):** **Pass (graceful fallback + photo picker)** — **Camera** reported `Camera isn’t available on this device.` without crashing, and **Text from photo** opened the native `PhotosPicker` cleanly. Real camera capture and Vision OCR still require a physical iPhone.
- **MCP OAuth discovery (#46, live public server):** **Pass (metadata discovery & read/write separation)** — entered `https://mcp.linear.app/mcp` under **Connections · Remote servers → Your servers → Add a server**. Blot discovered the live OAuth metadata (`Signs in at: mcp.linear.app`), separated `read` from `write`, kept `Allow access that can make changes` toggled off by default, and showed `Blot will use: Read-only tools only`. Full end-to-end OAuth token exchange and tool invocation against a signed-in MCP account remain to be tested on device.

## Optional private sync behind a protocol

Milestone 4 continuity. Inventory first: nothing synced before this change. ARCHITECTURE called for optional private CloudKit sync with credentials kept out of records, and the archive was one local file set per workspace. Added an opt-in copy of channels, messages, drafts, saved drafts and channel briefs (including decisions) to the person’s private CloudKit database. See [sync](sync.md) for the record contents, merge rules, setup and limits.

- `SyncBackend` is the only transport surface. `InMemorySyncBackend` backs the portable checks and the fictional `--tour` demo. `CloudSyncBackend` is compiled only with CloudKit and created only when the build names a container.
- Records carry an allowlist of fields. Tokens and registrations live in Keychain and are not part of the workspace model. Content goes only into encrypted CloudKit fields. No end-to-end encryption is promised.
- Off by default and off in a fresh clone. `BLOT_ICLOUD_SYNC=NO` keeps the existing entitlements and an empty container name, so the unsigned build and the default device build are unchanged. `BLOT_ICLOUD_CONTAINER` defaults to `iCloud.$(BLOT_BUNDLE_ID)`. No maintainer identifier is committed.
- Decisions made without Apple developer access, all reversible: the container name above; one synced workspace per Apple Account and per iPhone; deletion always wins; the later draft stays in the composer and the other becomes a saved draft; a message sent from another device after an archive reopens the channel; unfinished work is shown as not finished on another device and cannot be resumed there; turning sync off forgets sync progress, so turning it on again merges rather than replays deletions made while off; sync runs only while Blot is open.

Verified locally on macOS with Swift 6 and Xcode 26.6:

- `scripts/test.sh` passed, including new portable checks: off until enabled and no writes before; second-device history without echoes; record keys limited to the declared fields with planted local-only markers, grants and owner identifiers absent; draft conflicts in both arrival orders; deletion markers with empty payloads, deletion over later edits, deferral while work runs and no deletion from missing data; archive rules; added fields preserved by an older build, newer formats left untouched, unreadable records skipped; offline, quota, signed-out iCloud, lost position and local storage failure; work ownership; turning off, deleting the stored copy and an account change; one damaged record set aside without blocking others; and twelve seeded rounds of random edits on three devices settling to identical history.
- The blueprint’s unsigned `xcodebuild build-for-testing` passed. The built Info.plist has an empty container name. A second local build with `BLOT_ICLOUD_SYNC=YES` and a placeholder bundle identifier wrote the container name and compiled the CloudKit transport.
- `testOptionalSyncStartsOffAndKeepsHistory` passed in the iPhone 17 Simulator (iOS 26.5) with `--tour`: the row reads Off, the explanation appears before the confirmation, **Not now** changes nothing, turning on shows the demo notice and status, turning off offers both choices and the fictional channels remain. Reviewed the five screens at default size in light mode. It attaches `BlotSync-` images and is not part of the thirteen-step tour.
- Without `--tour`, the default build shows the disabled control with “This build of Blot isn’t set up for iCloud.” The configured simulator build reached the CloudKit account check and reported that iCloud is signed out, with history unchanged. No hosted tour ran.

Not verified: any read or write against a real CloudKit container, two-device sync, schema deployment, iCloud account switching, quota and zone deletion against the real service, encrypted field behavior, and timing with long histories. The fictional sync flow also passed in the simulator at the largest accessibility text size in dark mode, where the turn-off dialog scrolls its message. The sync screens were not checked with VoiceOver. Follow [the device walkthrough](sync.md#verify-on-devices) once a container exists.

Remaining: push-triggered and background sync, a per-channel “keep only on this iPhone” option, attachments, scheduling reminders for follow-ups received from another device, expiry of old deletion markers, and syncing more than one workspace.
## Live Simulator pass on main (ca8fa25)

Tested revision `ca8fa25` on Xcode 26.6 (`17F113`), iOS 27.0 Simulator (`Blot Sign-In`). These results are Simulator-only; none were verified on a physical device.

- **Signed-in session survival:** **Pass** — rebuild and reinstall into `Blot Sign-In` preserved Keychain sign-in (`session-renewed`, `models-loaded`, no browser prompt).
- **Public page summary (`open_page`, #45):** **Pass** — initially blocked with `Web pages are off in this channel`. After inline consent (`Let Blot open public web pages in Live Pass?`), Blot fetched `https://example.com` (`Status 200 · 577 bytes`) and returned a one-sentence summary with the clickable citation `Opened pages: example.com`.
- **Calendar and Reminders (#48):** **Pass** — granted separate per-channel access. For Calendar: **Choose calendars** → iOS Full Access → enable **Calendar** → **Allow**. For Reminders: **Choose lists** → iOS Reminders Access → enable **Reminders** → **Allow**. Both read-only tool calls succeeded and showed **Review activity** receipts.
- **Auto model (#37):** **Pass** — **Model · Auto** was active by default. The worker receipt showed `Answered with GPT-6.3-Astra · low effort (Auto used the discovered default)`.
- **Preferences and routines (#2):** **Pass** — subsequent answers followed the channel preference `Answer in one short sentence and end with [pref-ok].` After notification permission, **Remind me to revisit** scheduled a **Daily** reminder. The UI said `Only a reminder... Nothing runs automatically.`
- **Private GitHub device flow (#3):** **Blocked before the code screen** — **Connect GitHub** showed Account, Read-only access, Sent to OpenAI, Purpose and On this iPhone. **Continue to GitHub** was disabled with `This build has no GitHub registration. Public commits still work.` No GitHub credentials were entered.
- **iCloud sync (#38):** **Pass for the control and explanation only** — **Your devices → iCloud sync** showed a disabled `Turn on iCloud sync...` control, `This build of Blot isn't set up for iCloud. History stays on this iPhone.`, and separate **What syncs** and **Stays on this iPhone** lists. Sync was not enabled or exercised.

## Full Simulator end-to-end pass (03a9c4e)

Tested `main` at `03a9c4e` on Xcode 26.6 (`17F113`), iPhone 17 Simulator, iOS 27.0. Every result below is **Simulator-only**; nothing was verified on a physical iPhone. This VM had no signed-in Simulator, so there was no live ChatGPT sign-in: model replies came from the account-free fake Responses server or `--tour` launch arguments and are marked **fixture**. `BLOT_TEST_OPENAI_API_KEY` was not set, so the live "Use a computer" task and the scheduled job with Run now were skipped. No credentials were entered anywhere and no app code changed.

Automated suites:

| Suite | Result |
|---|---|
| `scripts/e2e.sh` (`FakeResponsesUITests`, fixture) | Pass, 8 of 8, 11 screenshots exported |
| `BlotUITests/AccessibilityTests` | Pass, 2 of 2 |
| `BlotUITests/BlotUITests` | 25 of 26; `testSwitchUnsentDraftsAfterRelaunch` fails (bug 2) |

Manual pass, recorded:

| Area | Kind | Result |
|---|---|---|
| First run, sign-in screen, Continue with ChatGPT consent | real UI | Pass up to the `auth.openai.com` page on a signed Simulator build. Live login not tested. The unsigned `CODE_SIGNING_ALLOWED=NO` build stops at `Unlock Keychain and try again.` before any browser handoff |
| Channels, composer, set a draft aside and restore it after relaunch | real UI | Pass |
| Streaming, two concurrent workers, steering one with Reply | fixture | Pass |
| Stop mid-stream, then relaunch keeps the partial answer, `Stopped locally` and the unsent draft | fixture | Pass |
| Needs you filter opens the blocked worker | fixture | Pass |
| Write review (`--tour --write-tour`) | fixture | Works, but fails visually in dark mode (bug 1) |
| Largest Dynamic Type with dark mode on General, Channels, worker thread, write review | real UI and fixture | Partial: navigation and scrolling work and composer placeholders ellipsize; bug 1 applies. Not every screen or size was checked |
| Voice and camera fallbacks | real UI | Pass: voice pauses and asks for plan access; Camera reports `Camera isn’t available on this device.` |
| `open_page` | fixture model, real fetch | Pass: held with `Nothing was opened`, per-channel consent, explicit retry, `example.com` receipt `HTTP 200 · 577 bytes` |
| Calendar and Reminders consent | fixture and real iOS prompt | Pass for the branches tried: fictional calendar returned two events; denying the Reminders prompt showed Settings recovery. No real list was read |
| Auto model receipt | fixture | Pass: `Answered with Test Model · low effort (Auto used the discovered default)` |
| Preferences and routines | fixture workspace | Pass: saved a preference, reviewed a weekly routine. No notification delivery checked |
| Shortcuts and New Task intent | real Shortcuts app | Pass: `New Task in Blot` opened General with the composer focused and sent nothing. `Ask Blot in Channel`, `Open Channel` and `What Needs Me` were listed but not run. No Run Routine action at this revision |
| Curated connectors | real UI | Partial: the curated list has one entry, OpenAI Docs, which returned five linked results |
| MCP sign-in (`https://mcp.linear.app/mcp`) | real UI and provider | Pass up to Linear's `Blot is requesting access` page on the signed build. Stopped there |
| Private GitHub device flow | real UI and fixture | Fictional code screen passes. Real flow blocked: `This build has no GitHub registration.` |
| iCloud sync toggle | real UI and fixture | Gate and fictional toggle pass. Real sync blocked: the build is not set up for iCloud |
| Living documents, scheduled jobs, hosted computer UI, API key entry | | Not on main at `03a9c4e` |
| Live OpenAI API features | | Skipped, no key |

Bugs:

1. **The approve button on a write review has no visible label in dark mode.** Set the Simulator to dark appearance, launch with `--tour --write-tour`, and scroll either review card to its actions. **Open PR** and **Post comment** render as solid white pills with no text; **Edit** and **Decline** stay readable. The blank button is enabled, keeps its accessibility name and still approves the fictional write. Reproduced at default and the largest text size; light mode is correct. The accessibility audits do not catch it. Likely in `Blot/WriteReview.swift` lines 127 to 138, where the `.borderedProminent` approve button inherits `.tint(.primary)`. Screenshots (local run output, not committed): `.build/pass1/manual/27-dark-vs-light.png` and `19-dark-invisible-open-pr.png`.
2. **`testSwitchUnsentDraftsAfterRelaunch` fails, 3 of 3 runs, but the feature works by hand.** Run `xcodebuild test-without-building ... -only-testing:BlotUITests/BlotUITests/testSwitchUnsentDraftsAfterRelaunch`. It fails at `BlotUITests/BlotUITests.swift:209` waiting for `app.buttons["set-aside"]` after opening **Connections and context**. By hand, in a fresh workspace and in an isolated `BLOT_UI_TEST` workspace with the test's locale, **Set draft aside** is in the menu, clears the composer, and the draft is restored after relaunch. Likely a test lookup problem with the menu item's identifier on iOS 27.0, in `BlotUITests/BlotUITests.swift` lines 197 to 215 (the item is defined in `Blot/Blot.swift` near line 1355). Screenshots: `.build/pass1/manual/02-draft-menu.png` and `35-draft-menu-test-env.png`.

Also noted: after a failing UI test, `xcodebuild test-without-building` did not exit on this VM and had to be stopped.

Still unverified: live ChatGPT sign-in and real model replies, real microphone and camera, a real Reminders or Calendar read, notification delivery, a registered private GitHub flow, CloudKit sync, VoiceOver, and anything on a physical iPhone.

## Full Simulator end-to-end pass (187ddad)

Retested `main` at `187ddad` on Xcode 26.6 (`17F113`), iPhone 17 Simulator, iOS 27.0, with a signed Simulator Debug build for the manual pass. Every result is **Simulator-only**. No signed-in Simulator and no `BLOT_TEST_OPENAI_API_KEY`, so model replies are **fixture** (fake Responses server or `--tour`) and live OpenAI API checks were skipped. No credentials entered, no app code changed. File and line references are as of `187ddad`.

| Area | Kind | Result |
|---|---|---|
| `scripts/e2e.sh` (`FakeResponsesUITests`) | fixture | Pass, 8 of 8 |
| `BlotUITests/AccessibilityTests` | | Pass, 2 of 2 |
| `BlotUITests/BlotUITests` | | 29 of 31; `testSwitchUnsentDraftsAfterRelaunch` and `testDraftSurvivesConsentCancellationAndRelaunch` fail (bug 3) |
| Living documents: Keep this updated, both entry points, Update now | real UI, fixture replies | Pass |
| Living documents: update choices, edit, add a section, Keep mine and Use Blot’s update | real UI, fixture replies | Pass. Timed updates were not waited for |
| Living documents: Restore, Share as Markdown, Remove, dark mode at the largest text size | real UI, fixture content | Pass except the stale **What changed** (bug 1) |
| Run a Blot Routine from the Shortcuts app, sending off | real Shortcuts, signed-out app | Pass: instructions placed unsent, the earlier draft moved to Saved drafts, run listed as `Needs you · Started by Shortcuts` |
| Run a Blot Routine with **Let Shortcuts send this** | real Shortcuts | Signed out: pass, `Nothing was sent.` Sending from Shortcuts against the fake server is not reachable because test-server workspaces are excluded from intents. **Routines → Run now** completed against the fake server |
| Dictation: first-use explanation, microphone prompt, denial with Settings link, turn off | real UI | Pass. With permission granted the Simulator reports `Dictation couldn’t start. Your draft is unchanged.` No real speech recognition |
| Dictation and voice together (`--dictation-tour`, `--dictation-denied`) | fixture | Pass |
| Microsoft 365 | real UI | Pass for the gates only: `Not configured in this build`, and with `--microsoft-test-server` `Sign in with ChatGPT first`. Consent sheet, provider page and Graph reads not reached |
| Curated connectors | real UI | Unchanged: OpenAI Docs only |
| First run, channels, draft to new channel, Stop, Needs you | real UI and fixture | Pass |
| Write review in dark mode | fixture | Still fails (bug 2) |
| Scheduled jobs, hosted computer UI, API key entry | | Not on main at `187ddad` |

Bugs:

1. **What changed is stale after restoring a living document.** Keep an answer as a document, update it a few times, then open **Earlier versions**, pick v1 and **Restore**. Back on the still-open document page the history says `Restored by you` and the sections show the restored text, but **What changed** still lists the previous update (`Added: Version 4 shipped.`). Reopening the document from the channel title clears it. Likely `Blot/LivingDocumentView.swift` lines 116 to 163: `changes` is only replaced after an update from Blot, not after a restore or manual edit. Screenshot: `.build/pass2/manual/07-restored-v8-stale-diff.png`.
2. **The approve button on a write review still has no visible label in dark mode.** Same steps as the `03a9c4e` pass; `Blot/WriteReview.swift` lines 127 to 138. Screenshot: `.build/pass2/manual/19-dark-blank-approvals.png`.
3. **The Connections and context menu opens scrolled to its lower end, hiding New channel from draft.** Type a draft, relaunch, open **Connections and context**. **Attach from Files** and **Set draft aside** are visible; **New channel from draft** is above the visible part and needs a drag to reach. With the keyboard up it is not in the visible accessibility tree at all. The action itself works. This is the likely cause of the new `testDraftSurvivesConsentCancellationAndRelaunch` failure at `BlotUITests/BlotUITests.swift:153` (it passed at `03a9c4e`). `testSwitchUnsentDraftsAfterRelaunch` still fails at line 209 looking up `set-aside` by identifier although the item is visible and works. Likely `Blot/Blot.swift` near lines 1358 and 1453 (the menu) and the two tests. Screenshot: `.build/pass2/manual/menu-before-after.png`.

Still unverified: everything listed under the `03a9c4e` pass, plus timed living-document updates, a real Shortcuts automation trigger, real dictation, and any Microsoft sign-in or read.

## Run a saved routine from a Shortcuts automation

Research: [docs/research/event-triggers.md](research/event-triggers.md) compares triggers that work with no Blot server (Shortcuts personal automations, scheduled hosted polling on the Agents API, connector change checks with cursors) and recommends an order. Provider behavior was read in current official documentation on 2027-01-01: Apple App Intents `supportedModes` and `authenticationPolicy`, GitHub conditional requests and `X-Poll-Interval`, Microsoft Graph delta links and `410 Gone`, Google Calendar `syncToken` and `410`, and OpenAI Agents API cron automations.

Built the Apple-side path only. A channel keeps routines (name and instructions) under the channel title → **Routines**. The **Run a Blot Routine** App Intent lets a Shortcuts automation start one. It runs in the foreground with local device authentication, like the other intents. It sends the saved instructions as an ordinary Sign in with ChatGPT request only when the routine has **Let Shortcuts send this** on and Blot can ask; otherwise it fills the composer and reports Needs you. Each run leaves a local record whose status (Working, Needs you, Paused, Ready, Stopped) is read from the saved work. Only a finished answer is Ready. The intent refuses in tour and test workspaces. No API key, hosted job, schedule, polling or background execution is involved.

Verified: `scripts/test.sh` on Linux, including the new `Tests/RoutineTriggerChecks.swift` (validation, archived and missing routines refused, signed-out and not-allowed runs only draft, held composer, send with record, persistence, status mapping where failures are never Ready, record cap, no instructions in records).

Still unverified: everything on a device or Simulator. That covers the Routines screens (layout, Dynamic Type, dark mode, VoiceOver), the routine picker in Shortcuts, each automation trigger type bringing Blot forward from the lock screen, the line Shortcuts shows for an automation that runs without asking, Siri phrases, and a live signed-in send started by Shortcuts. Hosted polling and connector cursor checks are researched only.

## 2027-01-02 — Keep scheduled tasks separate from alert consent

The scheduling sheet shows the current channel preference. Creating a job no longer changes that preference or requests notification permission. Portable schedule tests passed with scripted responses and the local test server, including uncertain creation, refusal and retry. Simulator recheck: try all three alert choices with OS permission undecided; verify the sheet, no permission prompt and unchanged settings after relaunch. Live delivery remains unverified.

## 2027-01-02 — D7: Routines, receipts and channel alerts

- Return checks, weekly public GitHub checks, docs checks, and result reminders project into one Routine model. Shortcut and hosted job triggers and runners round-trip through the same model without enabling either capability. Receipts distinguish no change from failure.
- The **Remind me** sheet and follow-up editor use What, When, and Repeat. Weekly review offers **Start**, **Change time**, and **Try once**. Each channel has one alert choice, and quiet hours remain. Assignment notification plans share one identifier and use fixed, content-free wording.
- On Linux, `scripts/test.sh` compiled the portable suite and passed the D7 `RoutineChecks`: permission migration, private notification planning and deduplication, quiet-hour boundaries, receipt and attention persistence after notification denial, resolved links, and the Friday change-only proposal. The run then stopped at the known ISO-8859-1 assertion in `Tests/WebPageChecks.swift:663`. `python3 Tests/Project.py` and strict Swift lint passed.
- No iOS SDK build, Simulator run, device test, or visual verification was performed. The proposal card is in weekly review, not inline in the conversation; the resolved-link tests exercise the Store resolver, not notification-tap dispatch.

## 2027-01-02 — D8 Settings and consent

- Settings opens from the sidebar and keeps ChatGPT account, model, usage, connections, privacy and about together. Connections separates GitHub, the existing connector list and the optional OpenAI API key home. API-key entry and paid execution are not enabled by D8.
- Plan authorization, GitHub and web search reuse one consent design. Cancelling sends nothing. The sign-in browser mechanism is unchanged. Account and limit notices are available for D6, and Keychain recovery offers **Try again**.
- On Ubuntu, Swift parsing, strict swift-format lint, the D8 portable checks, and the standalone project, device-runbook, delegation, fake-response and job checks passed. The full `scripts/test.sh` run stopped after the D8 checks at the known ISO-8859-1 assertion in `Tests/WebPageChecks.swift:663`.
- The macOS compile, Simulator UI tests, default-size screen fit and physical-device sign-in are not verified by this run.

## Live Simulator daily-driver pass (187ddad)

Tested `187ddad` on Xcode 26.6 (`17F113`), iOS 27.0 Simulator (`Blot Sign-In`), with a live ChatGPT plan. These results are Simulator-only; none were verified on a physical device.

- **First launch after update and sign-in survival:** **Pass** — rebuilding and reinstalling preserved Keychain sign-in (`models-loaded`, no browser prompt) and restored channels, history, and `Needs you · 1`.
- **Live conversation and Auto model:** **Pass** — answers streamed cleanly in `Daily 187ddad` with **Model · Auto** active (`gpt-6.3-astra`).
- **Living documents (#70):** **Pass** — **Keep in brief → Keep this updated** promoted a finished answer. It showed `Living document · v1 · Updates when you open Blot · Using ChatGPT plan`. The Living Document page showed `Ready · Updated just now`, **Update now**, **Edit**, and `Updates: When I open Blot, daily`. A subsequent update was not verified.
- **Shortcuts routines (#71):** **Pass for routine setup** — saved `Quick check` under **Live Pass → Routines**. **Let Shortcuts send this** was off by default, and the screen showed how to add **Run a Blot Routine** to a Shortcuts automation. An actual automation run was not verified.
- **On-device dictation (#24):** **Pass for the Simulator fallback** — the consent sheet opened, then Blot reported `Dictation couldn't start. Your draft is unchanged.`
- **Voice (#58) and camera (#59):** **Pass for Simulator fallbacks** — **Talk with Blot** opened cleanly, and **Camera** reported `Camera isn't available on this device.`
- **Microsoft 365 connector (#62):** **Verified unconfigured state** — **Connections → Microsoft 365** showed `Not configured in this build` and self-install client ID guidance. No live connection was exercised.
- **Hosted computer/browser and scheduled jobs (#63, #74):** **Not tested** — not on `main` at `187ddad`; `BLOT_TEST_OPENAI_API_KEY` was not set for this pass.
- **Not verified for this revision:** two concurrent workers, steering and Stop; persistence after a separate relaunch; `open_page`; Calendar and Reminders.

## Live Simulator daily-driver pass — D1 Router refactor (1c700a6)

Tested `1c700a6` (D1 file split and Router refactor, #67, plus widgets and Live Activity, #22) on Xcode 26.6 (`17F113`), iOS 27.0 Simulator (`Blot Sign-In`), with a live ChatGPT plan. None of these results were verified on a physical device.

- **Release and Debug launches and sign-in survival:** **Pass** — both builds installed over the existing app and launched cleanly. Keychain sign-in survived (`models-loaded`), and channel history was preserved.
- **Router presentation:** **Pass for the surfaces exercised** — Channels sidebar, New Channel sheet, ChannelPage sheet, Options/Settings menu, and Voice sheet all opened and dismissed cleanly.
- **Live streaming and worker thread:** **Pass** — `Reply with exactly: d1-ok` streamed on `gpt-6.3-astra` with **Model · Auto**. **Review activity** opened the worker thread, which showed `Answered with GPT-6.3-Astra · low effort (Auto used the discovered default)`.
- **Regressions:** None observed in the flows above. Notification taps, widget and Live Activity links, a fresh sign-in, and other sheets were not verified in this pass.

## Live Agents API verification on Simulator (PR #63 / #74)

Tested PR #74 (`171d29a`, stacked on PR #63 `158f3c7`) live against OpenAI’s Agents API on Xcode 26.6 (`17F113`), fresh iPhone 17 Pro Simulator (iOS 26.5, ad-hoc signed for Keychain), using a spend-limited user API key pasted via the simulator pasteboard. These results are Simulator-only and are not verified on a physical iPhone.

- **API key setup and consent copy:** **Pass** — **Use a computer…** displayed the billing, read-only limitation, ~$5 best-effort spend limit and restricted-scope instructions (`api.agents.read`, `api.agents.write`, `api.responses.write`), accepted the key in the masked `SecureField`, verified it against OpenAI, saved it in device-local Keychain and displayed the connected organization and project.
- **Use a computer (#63):** **Pass** — started a read-only task (`Open https://example.com and report the page title.`). Run 1 paused on **Needs you** with a local notification asking for exact-origin approval (`https://example.com`) before navigation; **Stop** → **Stop and delete OpenAI’s session** transitioned through `Stopping…` to `Stopped. OpenAI’s session is deleted. Partial results kept.` Run 2 paused on the same approval, completed as **Ready** after **Allow once** with `The page title is **Example Domain**.`, and **How this was made · untrusted** listed the allowed site, cited link, reported browser steps and cost disclosure. **Delete from OpenAI** deleted the completed session cleanly.
- **Scheduled jobs (#74):** **Pass** — **Do this every…** created a live daily automation (noting OpenAI refused a per-run spend limit on the automation target, falling back to per-run checks). Two **Run now** invocations completed and logged dated receipts (`No changes reported.`, about `$0.01` each, `$0.02` total). **Pause**, **Resume** and **Delete job…** → **Delete the schedule on OpenAI** all succeeded.
- **Key removal and isolation:** **Pass** — **Delete key from this iPhone** removed the key from Keychain and reverted the computer sheet to setup. Ordinary chat remained gated on **Continue with ChatGPT** and never silently used the API key.
- **Cleanup:** Confirmed 0 remaining items in `/v1/agents/sessions` and `/v1/agents/automations` via the OpenAI API after testing (4 hosted runs total). Still unverified: physical iPhone execution, Background App Refresh timing, sign-in handoff, artifact downloads and spend-limit pauses.

## 2027-01-02 — D4 channel page

- On Linux, strict Swift-format lint and `python3 Tests/Project.py` passed. The new portable channel page checks passed for saved sharing flags, reply context for newly written roles, and reachability, editing and removal across saved entry groups.
- `scripts/test.sh` compiled the portable suite and ran through the channel page checks, then stopped at the known Linux ISO-8859-1 decoding assertion in `Tests/WebPageChecks.swift:663`. The Python stages after the Swift runner were run separately and passed.
- The unsigned macOS compile, iOS 27 Simulator reruns of the draft test and visual review are pending. No physical device verification was performed.

## January 2, 2027 — D3: one Attention list and the sign-in gate

- On Linux, the targeted portable Attention and intent checks passed, including grouping, ordering, stale notices, mute and archive rules, and keeping decisions pending when updates are read. The actual Debug `--tour --brief-tour` workspace returned one **Needs you** item.
- `scripts/test.sh` parsed the Swift sources and compiled the portable suite, then stopped at the known Linux ISO-8859-1 assertion in `Tests/WebPageChecks.swift:663`. The remaining Python checks ran separately.
- Strict `swift-format` lint on the changed Swift files and `python3 Tests/Project.py` passed. The project budgets now allow 50 alerts and 44 toggles.
- macOS compilation is pending PR CI, and Simulator UI tests need a separate CI run. The revised UI tests cover the split sidebar, the Attention pill at the largest text size, search, and the non-scrolling sign-in gate through cancellation, refusal, relaunch, and browser handoff. No Simulator or physical-device results are claimed here.

## 2027-01-02 — D5 evidence cards

- Assignments and worker threads use the same five work states, with a fact and the age of the last confirmation. Stop requests remain **Stopping…** while the stored phase is still running. The status resolver does not depend on a provider, and no stored phases changed.
- The closed assignment shows the finding and what couldn't be checked. Expand to see cited evidence, the review window and worker threads. Only Stop remains inline on a worker row; secondary actions share one menu, and Copy no longer vibrates. Ordinary answers stay outside the card.
- Linux verification: the portable evidence-card checks passed. The aggregate script compiled and then hit the known ISO-8859-1 assertion in `WebPageChecks.swift:663`. The project check, the remaining Python stages and recursive strict Swift formatting lint passed separately.
- The assignment steps in `testScreenshotTour` and `testCombinedAnswers` were updated but not run on Linux. The macOS build, Simulator UI, VoiceOver and physical-device behavior remain unverified.

## 2027-01-02 — D6: Composer

- Send keeps its named reply target. Recognized local instructions post in the transcript with an **On this iPhone** proposal to review; a clear Stop still stops locally.
- The composer shows one priority line. **Add** brings photo, file, source, earlier-answer and draft actions into the same sheet used for incoming shared items. A pasted GitHub link opens the change review with the date range and repository named before any read.
- Linux: `scripts/test.sh` compiled and passed the portable composer checks for line priority, local proposals with no requests, and draft continuity. The aggregate run stopped at the known ISO-8859-1 assertion in `Tests/WebPageChecks.swift:663`. Project surface checks and strict Swift formatter lint passed separately.
- Native compilation, the composer UI tests, Dynamic Type, and the dictation, voice and camera interactions remain unverified.

## Live Simulator deep-link and notification follow-up (1c700a6)

Tested the D1 Router refactor (#67) at `1c700a6` using the Release build on `Blot Sign-In` (Xcode 26.6 `17F113`, iOS 27.0 Simulator). These results are Simulator-only and were not verified on a physical device.

**Widget and Live Activity URL routing (`xcrun simctl openurl`):**

- `blot://channel/<channel-id>` — **Pass:** switched from `Daily 187ddad` to `Live Pass`.
- `blot://worker/<channel-id>/<turn-id>/<worker-id>` — **Pass:** jumped from `Live Pass` to the `Reply with exactly: d1-ok` worker thread in `Daily 187ddad`.
- `blot://turn/<channel-id>/<turn-id>` — **Pass:** dismissed that worker thread, switched to `Live Pass`, scrolled to `Check my reminders.`, and expanded **Review activity**.
- `blot://channel/<channel-id>/repository` (channel without a connected repository) — **Pass, safe no-op:** no crash or unintended navigation.

**Notification taps (`xcrun simctl push`):** **Pass for foreground banner presentation and tap without a crash.** Destination routing for routine alerts, worker-finished alerts, and Needs You was not verified. `Blot/Reminders.swift` builds `ReminderTap` from `UNNotificationRequest.identifier`. Simulator pushes receive an iOS-generated identifier that the `.apns` payload cannot set to Blot's local request identifier. Verifying those destinations requires tapping actual local notifications scheduled by Blot.

No regressions were observed in the paths exercised. The URL checks did not exercise tapping an actual widget or Live Activity.

## 2027-01-02 — D2 Ink and glass

- Reused the type, ink, motion and haptic tokens, glass fallback, BrushLine, and previewable seal press, drying beads, count drop, receipt stamp and nap in `Blot/Ink/`. `Ink.swift` uses the shared companion haptic and writing-surface glass while retaining the solid, outlined Increase Contrast surface.
- Expanded `InkChecks.swift` for drying boundaries, age labels and status metadata. The standalone checks passed on Linux, including dry beads when the last confirmation is more than a minute old. Strict Swift formatting checks passed. The full `scripts/test.sh` stopped at the existing Linux ISO-8859-1 assertion in `Tests/WebPageChecks.swift`.
- `InkTests.swift` launches the Debug-only `--ink-gallery` to attach light, dark, largest text, Reduce Motion, Reduce Transparency and Increase Contrast captures, and taps **Confirm activity** in the default appearance. Native compile and Simulator captures were not run on Linux; the gallery remains visually unverified.
- D5 handoff: remove the Copy haptic from `CopyAnswer` in `Blot/Assignment.swift` (`.sensoryFeedback(.success, trigger: copied)`, line 488).

## Reviewed server list in Connections

Added a bundled list of reviewed remote servers (`Blot/Directory.json`: Linear’s read-only address and Sentry) to **Settings → Connections → Your servers**. Connect opens the existing consent card and sign-in and asks only for the entry’s read-only scopes. A new account is bound to no channel; the person picks the channels that may read from it on the account’s page. Adding a server by address moved behind **Advanced**. The inline Connect row for a draft that names a reviewed server is held back until conversations can read from these servers: the local match (`ServerDirectory.offer`) is tested but nothing shows it. Details are in [docs/providers.md](providers.md#reviewed-server-list).

- Verified with `scripts/test.sh` on Linux: the bundled file parses; entries with HTTP, private, local, credentialed, ported or query-carrying endpoints, unknown sign-in types or non-read-only scopes are refused; through the existing planner against the stub authorization server a challenge naming a write scope is narrowed to the read scope, no write acceptance is needed, the authorization request carries only the read scope, a wider token reply is discarded, and a server that stops offering the reviewed scope is refused; channel bindings encode, stay per channel and suppress the held-back draft match.
- Verified on Linux on 2027-01-01 with `.build/check --live-directory`: unauthenticated discovery for both real servers yields `read` for Linear and `org:read`, `dashboard:read`, `saved_query:read` for Sentry. Endpoints were checked against [Linear’s](https://linear.app/docs/mcp) and [Sentry’s](https://docs.sentry.io/ai/mcp/) documentation the same day.
- Unverified: strict `swift-format` lint and `xcodebuild build-for-testing` locally (no Mac in this session, left to CI); every new screen in a simulator or on an iPhone, including Dynamic Type, dark mode and VoiceOver; a real sign-in, token exchange, refresh, revocation or tool listing for Linear or Sentry; whether either issues a token for the narrowed scopes. No UI test covers the list. Bindings are recorded only: nothing reads from these servers in conversations yet, so the inline row connects an account the task can’t use yet.

## 2027-01-02 — Keep going when I close Blot

- Added opt-in per-task **Keep going when I close Blot** reusing `Blot/Computer.swift` and `Blot/ComputerCenter.swift` (OpenAI Agents API, user-owned Keychain API key). Progressive disclosure: hidden everywhere without a saved API key; with a key, placed in the Add sheet’s **More** section and on a running task card’s expanded actions, with a per-task consent sheet (task text only by default, optional transcript opt-in, OpenAI/project recipient, per-use API key billing, per-run spend cap, **Continue** / **Not now**).
- Handoff stops the local stream first, waits for confirmed remote session creation, then shows **Working · on OpenAI · your API key** only while actively running on OpenAI; creation failure restores the local worker as **Paused** with no duplicate session.
- Added the off-by-default **Always keep going** Settings switch under **OpenAI API key** (visible only with a saved key) and `Store.handleContinuedProcessingExpiration(runID:)` for the parallel `BGContinuedProcessingTask` expiration handler. Plan pauses/limits never trigger a handoff.
- Added `computer.<UUID>` alert-to-channel routing via `ReminderTap` and `Workspace.reminderDestination(_:)`, preserving generic notification text with no prompt or answer content.
- Verification (Simulator / macOS only, not physical iPhone):
  - `scripts/test.sh` (including new `checkKeepGoing()` portable tests and `Tests/Project.py`) passed.
  - `xcrun swift-format lint --strict` passed on all changed Swift files.
  - Unsigned `xcodebuild build-for-testing` for `generic/platform=iOS Simulator` passed.
  - Live Agents API probe using `Blot/Computer.swift` (`AgentsAPI` with `kind: .keepGoing`) and `BLOT_TEST_OPENAI_API_KEY` validated the key, created one read-only session to summarize `https://example.com`, polled from `in_progress` to `idle`, retrieved the summary answer, and deleted the remote session afterward. No API key or account/project identifiers were logged or saved. Physical-device verification remains open.

## Full Simulator end-to-end pass (540b254)

Retested `main` at `540b254` on Xcode 26.6 (`17F113`), iPhone 17 Simulator, iOS 27.0, with a signed Simulator Debug build for the manual pass. Every result is **Simulator-only**. No signed-in Simulator and no `BLOT_TEST_OPENAI_API_KEY`, so model replies are **fixture** (fake Responses server or `--tour`) and live OpenAI API checks were skipped. No credentials entered, no app code changed. File and line references are as of `540b254`.

| Area | Kind | Result |
|---|---|---|
| `scripts/e2e.sh` (`FakeResponsesUITests`) | fixture | Pass, 8 of 8 |
| `BlotUITests/AccessibilityTests` | | Pass, 2 of 2 |
| `BlotUITests/BlotUITests` | | 29 of 32. `testSwitchUnsentDraftsAfterRelaunch` fails every run (bug 2), `testUnconfirmedWriteIsChecked` fails 3 of 3 (bug 3), `testDraftSurvivesConsentCancellationAndRelaunch` fails 2 of 3 (bug 2) |
| Router (#67): sidebar, new channel, channel page, options, voice, documents and routines sheets | real UI | Pass. No stuck or overlapping sheet |
| Home Screen widget (#22): `--widget-preview`, empty state, dark mode, tap-through | real UI, preview content | Pass |
| Live Activity (#22) | preview content | Pass for the preview on the lock screen and Dynamic Island. A populated activity from non-preview work was not confirmed |
| Continue with ChatGPT: browser sheet, cancel twice, draft kept | real UI | Pass to `auth.openai.com`. No login |
| Reviewed GitHub writes (#69): edit, decline, timeout | fixture | Pass. **Check GitHub** after a timeout never confirms in the tour (bug 3). Nothing was sent again |
| GitHub write setup | real UI | Absent in the default build, as designed. Real authorization and publishing not tested |
| Write review in dark mode | fixture | **Fixed.** Open PR and Post comment labels are readable |
| Living documents: restore | real UI, fixture content | Content and history correct; **What changed** still stale (bug 1) |
| Shortcuts: Run a Blot Routine, New Task, draft intent | real Shortcuts, signed-out app | Pass |
| Scheduled jobs, hosted computer UI, API key entry | | Not on main at `540b254` |

Bugs:

1. **What changed is still stale after restoring a living document.** Same steps as the `187ddad` pass. `Blot/LivingDocumentView.swift` lines 117 to 160: `changes` is set on open and after an update from Blot, not after a restore or manual edit. Screenshot: `.build/pass3/manual/16-v3-stale-diff.png`.
2. **The Connections and context menu still opens with New channel from draft out of view.** Type a draft, relaunch, open **Connections and context**; the item needs a drag to reach and the action works. `testDraftSurvivesConsentCancellationAndRelaunch` (`BlotUITests/ComposerTests.swift:38`) fails on some runs for this reason. `testSwitchUnsentDraftsAfterRelaunch` (`BlotUITests/ChannelPageTests.swift:45`) fails every run looking up `set-aside` by identifier although **Set draft aside** is visible and works by hand. Likely `Blot/Composer.swift` lines 18 and 113 (the menu) and the two tests. Screenshots: `.build/pass3/manual/02-menu-no-scroll.png`, `.build/pass3/manual/19-menu-after-scroll.png`.
3. **Check GitHub never confirms in the write tour.** Launch `--tour --write-tour --write-timeout`, approve the pull request card, wait for `Not confirmed. It may have gone through.`, tap **Check GitHub**. The card shows `GitHub couldn’t be checked right now. Nothing was sent again.` and never reaches the demo receipt, so `testUnconfirmedWriteIsChecked` fails at `BlotUITests/BlotUITests.swift:403`. Likely `Blot/WriteApproval.swift`: `rows` (lines 643 to 652) requires a `Date` response header, and the fictional `TourWriteWire` (lines 946 to 974) answers with no headers. This is a fixture and test problem; GitHub sends `Date`, but the real check was not run. Screenshot: `.build/pass3/manual/12-check-no-replay.png`.

Still unverified: everything listed under the earlier passes, plus a Live Activity driven by real work, a widget showing live signed-in state, and any real GitHub write authorization, publish or check.

## Failure and recovery verification — Simulator-only

Used the iPhone 17 Simulator on iOS 27.0 (E0224A22-F874-4B8C-83FB-EB084492C493), the local fake Responses server, and Debug launch arguments. No real accounts or physical devices were used.

- **Mid-stream disconnect:** The reviewed retry test passed: the assignment showed Paused, offered **Review retry**, and completed only after confirmation. The synthetic network case showed Paused, preserved the partial answer after relaunch, and showed Stopped after **Keep partial work**.
- **Usage limit:** The fake 429 test passed: the assignment showed Paused, explicit resume did not replay the failed request, and a new send succeeded.
- **Revocation:** The fake 401 test passed: the assignment showed the revocation reason and offered **Reconnect test server**. Renewal-failure copy is covered by portable mocks, not a real account or token refresh on Simulator.
- **Relaunch:** Terminating with a fixture worker still Working reconciled it to Paused and preserved the unsent draft. Stop followed by relaunch also preserved an unsent draft. Portable checks cover submitted follow-ups and parked drafts.
- **Redirect and Stop:** The fake-server disconnect test passed: the redirected worker showed Paused, then Stopped, and stale output did not return after connection recovery. This simulated a dropped stream, not device-wide airplane mode.
- **Archive write failure:** Portable checks inject write failures on an existing archive and verify that retry persists the latest work and the archive reopens. No disk-full condition was induced on the Simulator.

## Live Simulator regression pass — redesign batch 1 (261861a)

Tested `261861a` (#63 Use a computer, #92 D2 ink, #94 D5 evidence card, #97 D6 composer, #14 proactive updates, #69 GitHub writes, and #91 web authentication session) on Xcode 26.6 (`17F113`), iOS 27.0 Simulator (`Blot Sign-In`), with a live ChatGPT plan. No result was verified on a physical device.

- **Debug and Release launch: Pass.** Both builds installed over the existing app and launched without a crash. Keychain sign-in survived (`session-renewed`, `models-loaded`).
- **Streaming, Stop, and relaunch reconciliation: Pass.** A live prompt showed `Working · ChatGPT is responding`. Relaunching mid-stream showed `Paused · Since you left`, then `Needs you · OpenAI started responding. No answer was saved. No automatic retry.` with **Review retry**. Stopping a second stream from the expanded **Working** card showed `Stopped · Stopped receiving on this iPhone. Usage may still count.` Follow-up and worker redirection during active work were not verified.
- **D6 composer and computer setup: Pass for the paths exercised.** The **+** opened the grouped **Add** sheet (**Photo**, **File**, **Link or source**, **More**). **Send** stayed a send control during streaming. **Use a computer…** prompted `Write what the computer should look up first.` with an empty draft and opened setup with a filled draft, showing **Who pays and what it can do** and **Set up your own API key**. Drafts survived closing sheets and switching channels. Not verified: opening every Add item, draft restoration after relaunch, and the key-configured flow. No live computer task was run because `BLOT_TEST_OPENAI_API_KEY` was unset in the test shell.
- **D5 status words: Pass.** All five appeared live: **Working**, **Needs you**, **Paused**, **Ready**, and **Stopped**. Source taps and VoiceOver labels were not verified.
- **#91 sign-in and draft retention on cancel: Skipped.** The existing `Blot Sign-In` session was preserved. Opening and cancelling the new sign-in sheet and completing a fresh authorization were not verified; completing authorization requires the maintainer to sign in.
- **Dark mode at AX5: Pass with a composer layout issue.** Contrast was legible, but the empty composer truncated `Message Blot` to `Mes...`, and the **+** icon touched the bottom edge of the composer pill. Reduce Transparency was not verified.
- **Computer-task alert routing (#105): Not tested.** The change was not on `main` at `261861a`.

## Full Simulator end-to-end pass (88d7d11)

Retested `main` at `88d7d11` on Xcode 26.6 (`17F113`). Automated suites ran on the iPhone 17 Simulator, iOS 27.0; the manual pass used a signed Debug build on the iPhone 17 Simulator, iOS 26.5. Every result is **Simulator-only**. No signed-in Simulator, so model replies are **fixture** (fake Responses server or `--tour`). `BLOT_TEST_OPENAI_API_KEY` was available for the first time; it was pasted from the Simulator pasteboard into the masked field, never shown, and deleted afterwards. No app code changed. File and line references are as of `88d7d11`.

| Area | Kind | Result |
|---|---|---|
| `scripts/e2e.sh` (`FakeResponsesUITests`) | fixture | **2 of 8** (8 of 8 at `540b254`). Only `testUsageLimitPausesAndResumesWithoutReplay` and `testReviewsInterruptedStreamBeforeRetry` pass (bug 1) |
| `BlotUITests/AccessibilityTests` | | **0 of 2** (bug 1) |
| `BlotUITests/BlotUITests` | | Stopped after 55 minutes: 3 passed, 8 failed of the first 11; each failure waits out its timeouts (bug 1) |
| Streaming, two workers, Stop and draft after relaunch, clock tool receipt, revocation, usage-limit pause and resume | fixture, by hand | Pass. The features are present; the automated failures are timing and changed presentation |
| Steering one worker | fixture, by hand | Partial: the main worker revised; the steering text was entered twice by the test driver and the review worker was not proven unchanged |
| Signed-out login gate, sidebar, Attention list (D3) | real UI and tour | Pass visually, slow to respond in the tour (bug 1) |
| Use a computer: setup copy, key check, dark mode at the largest text size, delete key | **live API key check**, real UI | Pass. Chat stayed gated on Continue with ChatGPT |
| Use a computer: read `example.com` then `iana.org` | live | **Not run** (bug 4). No OpenAI session or automation was created |
| Scheduled jobs | | Not on main at `88d7d11` |
| Continue with ChatGPT to `auth.openai.com`, cancel, draft kept | real UI | Pass. No login |
| Proactive updates, quiet hours, `blot://` routing to Attention (#14) | real UI and tour | Partial: settings and routing pass; delivery, Focus suppression and notification taps not verified |
| Ink gallery (D2): light, dark, largest text, Reduce Motion, Reduce Transparency, Increase Contrast | fixture | Pass |
| Explicit sends and local instruction proposals (D6) | real composer, fixture workspace | Pass for a role change |
| Evidence card (D5) and pushed channel page (D4) | fixture | Pass for the paths opened |
| Write review in dark mode; timeout handling | fixture | Pass. **Check GitHub** still cannot confirm in the tour (bug 3 of the `540b254` pass) |
| Living document restore | real UI, fixture content | Still stale (bug 2) |
| MCP sign-in to `mcp.linear.app`, Microsoft gate, iCloud toggle | real UI | Pass, stopped before authorization |
| GitHub device flow | real UI | Incomplete: Connect returned to chat, no code screen seen |
| Live Activity preview, voice and camera fallbacks | real UI, preview | Pass |
| Widget, Shortcuts intents, Calendar and Reminders prompts | | Not retested at this revision |

Bugs:

1. **The app uses a full CPU core while idle in the tour, and taps take tens of seconds to register.** Launch with `--tour` (or `--tour --brief-tour`) and touch nothing: the process stays at 99 to 100% CPU on both Simulators, with the second Simulator shut down and the Mac otherwise idle. A plain signed-out launch sits at 0%. In the tour, tapping Back, selecting **Studio** in Channels or expanding the assignment can leave the old screen up for tens of seconds, and the accessibility tree is intermittently empty. This is the likely cause of most automated failures at this revision; the suites completed in about 15 minutes at `540b254`. It does not explain `testAuditSignInAndEmptyConversation`, which launches without the tour and cannot find `signin` although `Blot/Conversation.swift:878` still sets it; that one is undiagnosed. A main-thread sample shows continuous SwiftUI layout and `Conversation.body` re-evaluation. Likely `Blot/Conversation.swift` lines 83 to 106 and the time-driven views at `Blot/Assignment.swift:249` and `Blot/WorkerThread.swift:204`; the sample does not prove which view. Not measured with a signed-in account or on a device. Screenshots: `.build/pass4/manual/37-sidebar.png`, `.build/pass4/manual/38-expanded-evidence.png`; samples `.build/pass4/tour.sample`, `.build/pass4/idle-tour.sample`.
2. **What changed is still stale after restoring a living document.** Same steps as the `187ddad` pass. `Blot/LivingDocumentView.swift` lines 117 and 151 to 160. Screenshot: `.build/pass4/manual/30-restored-stale-diff.png`.
3. **The Connections and context menu still opens with New channel from draft out of view.** Same steps as the `187ddad` pass. Likely `Blot/Composer.swift` lines 125 and 155. Screenshot: `.build/pass4/manual/menu-before-after.png`.
4. **Use a computer accepts the key and a task, then does nothing, in a workspace where it cannot run.** In a test workspace, open **Use a computer**, paste a valid key, check it, enter a task and tap Start. The sheet closes, the prompt is untouched and no task or origin prompt appears. `Blot/ComputerCenter.swift` line 213 returns for fictional workspaces unless the computer test server is in use, and the ordinary signed-out workspace has no composer behind the login gate (`Blot/Conversation.swift` lines 80 and 211). The guard is correct; the missing piece is any explanation. A live run needs a Simulator signed in to ChatGPT, which this machine does not have. Screenshots: `.build/pass4/manual/04-computer-cost.png` to `.build/pass4/manual/07-no-live-task.png`.

Still unverified: everything listed under the earlier passes, plus a live computer task, scheduled jobs, notification delivery and quiet hours, the GitHub device-code screen, and whether bug 1 appears outside the tour.

## Release transcript performance — Simulator only

Measured on iPhone 17 / iOS 26.5 Simulator, Xcode 26.6 (`17F113`). The before and after builds were based on `488dae2`, before integrating later changes from main. Both used optimized Release; the stock signed-out case used ad hoc Simulator signing without DEBUG, and the fictional fixtures required DEBUG and explicit launch arguments. These are not physical-device or live sign-in results.

The transcript now initially renders a 40-turn window and pages on demand. The conversation also reuses transcript-derived attention across draft-only edits.

| Scenario | Before | After |
| --- | --- | --- |
| Ad hoc signed stock Release, signed-out | Sign-in button visible by 0.854 s mean upper bound (five launches); 18 MB direct footprint | 0.838 s mean upper bound (five launches); 18 MB direct footprint |
| Ordinary `--tour` | Composer visible by 14.883 s mean upper bound (three launches); 27 MB direct footprint | 15.042 s mean upper bound (three launches); 27 MB direct footprint |
| In-memory 500 turns | 16.152 s XCTest responsive first frame; 236.152 MB average / 238.938 MB peak average XCTest memory | 71.067 MB average / 73.819 MB peak average XCTest memory; no responsive-first-frame metric. Composer visible by 14.364 s mean upper bound (three launches); 37–38 MB direct footprint. |
| Archive-backed 500 turns | 17.445 s XCTest responsive first frame; 258.317 MB average / 261.115 MB peak average XCTest memory | Composer visible by 14.172 s mean upper bound (three launches); 41 MB direct footprint. Not comparable to the before XCTest measurements. |
| Archive-backed 500-turn scroll | 5.872 s to dispatch four drags; 214 MB direct footprint; 14,814.496 ms main-thread hang overlapping all four drags | 5.838 s to dispatch four drags; 41 MB direct footprint. No hang record overlapped the final input window, but the wider trace reported a 5,854.390 ms hang starting 10.735 s into recording. |
| 500-turn composer typing | No confirmed text entry; 195 MB direct footprint and 14,739.608 ms hang during attempted input | Final archive-backed attempt dispatched 20 keys in 2.165 s (108.27 ms/key), but did not confirm entry; 39 MB direct footprint and 14,695.840 ms hang. No valid typing latency comparison. |

Launch screenshots bound when a control became visible, not when it became responsive. The 500-turn launch captures varied between 10.280 and 16.323 s. The original combined XCTest probe passed the in-memory 500-turn case with memory metrics only; the ordinary tour and archive-backed cases failed because the metric count varied between iterations. The replacement probes measure cold-launch wall time around `XCUIApplication.launch()` and physical memory in separate tests. The new wall-time metric includes XCTest launch automation and is not the original responsive-first-frame metric. Drag timings include three deliberate 1.5 s pauses and are not gesture-to-frame latency. In the after drag window, Time Profiler attributed 5,291 of 5,838 main-thread samples to `_UIHostingView.layoutSubviews()` and 4,468 to `ViewGraph.updateOutputs(at:)` (inclusive counts). Direct scroll footprint fell substantially, but multi-second layout stalls remain, and no launch or typing speedup is established. SwiftUI body counts and the Hitches instrument were unavailable on this Simulator.

## Idle conversation CPU — Simulator-only

On iPhone 17 / iOS 26.5, signed Debug, five process CPU readings starting after ten seconds idle: `7a8412ee` used 96.9–100% in untouched `--tour` and 98.4–100% after stopping a partial fake Responses answer. Removing either the outer minute timeline or the task-card timeline dropped both to 0%; restoring both reproduced the spin. With the new attention clock, all ten readings were 0%. The stopped card kept its partial text and advanced from “just now” to “1m ago.” A tour expansion showed detail in 0.20–0.30 s instead of 1.69–1.79 s (one tap per build). `PerformanceTests/testTourIdleCPU` records idle CPU time separately from launch. No device or live account measured.

## Release launch smoke check

- The `release-launch` job in `.github/workflows/native.yml` runs `scripts/release-launch.sh` and `BlotUITests/ReleaseLaunchTests.swift` without credentials on pushes to `main` and manual runs unless `checks_only` is selected. Pull requests use the portable Conversation modifier-chain guard (#79) instead.
- This check catches Release launch crashes in general: a temporary fatal error at launch failed the test. It did not reproduce the device-only stack overflow; the pre-D1 revision (`1c700a6~1`) passed on Simulator. Both signed-out Release and populated workspace Release with `DEBUG` enabled also passed against main (`261861a`) on Xcode 26.6 / iOS 27.0 Simulator.

## Connections and the + sheet put personal sources first

**Simulator-only.** Fixes P0-1, P0-2, P1-7 and P1-14 from the [product pass](research/product-pass-2027-01-02.md).

- **One directory.** **Settings → Connections** and a channel’s **Channel options → Connections** now open the same page for the open channel: **On this iPhone** (Calendar, Reminders) with **Turn on**, then **Accounts** as equal rows for Google Calendar, Gmail, Microsoft 365, GitHub and the servers in `Blot/Directory.json`, then **Advanced** (a server by address, the OpenAI API key and any background sign-in left to remove). A provider without a client ID is hidden, with one Debug-only footnote. Connecting GitHub from the list uses the account in the open channel, as Google and Microsoft already did. A reviewed server is still bound only on its account’s page, and the footer says conversations don’t use those servers yet.
- **The + sheet.** **Photo library** attaches the picked picture through the same preparation as **Camera**. **Paste a link** puts a copied web address in the draft. **Public GitHub** and **OpenAI Docs** move to **More** unless the draft links to one or the channel uses GitHub. **Keep going when I close Blot** needs a draft.
- **Checked on an iPhone 17 Simulator (iOS 27.0)** in light, dark and largest text: both routes to Connections, Advanced, Add with empty and linked drafts, and the Google and Microsoft sign-in gates. `testDeviceDataConsent` turned both rows on with fictional calendars and lists. `testSettingsAddsAndRemovesAPIKey` used the local test server to check **Keep going** with an empty and a written task. A Simulator library photo reached review without sending. Portable tests, strict lint, project checks and Simulator Debug and Release builds passed.
- **Follow-up:** checked pasting a link and reviewing a library photo in light, dark and largest text without sending. Pasting no longer adds a trailing space that would leave an unchanged draft behind after starting a computer task.
- **Unverified:** physical iPhone, real provider sign-ins, Gmail’s row (not enabled by the test server), real EventKit permissions, pasteboard permission, spoken VoiceOver and every below-fold disclosure at largest text. The Google and Microsoft **On here** state was seen only with fictional servers and a temporary local stand-in for a signed-in workspace.

## Connector instructions before and after sign-in

**Simulator-only.** Rechecked the [second live pass](research/product-pass-live-r2-2027-01-02.md) P2 finding. **Connected** describes the sign-in on this iPhone. Setup and the account page explain that chat can’t use these servers yet. With an API key saved, setup explains the separate approval and the account shows **Computer tasks → Use in background jobs** above the tool list. Each task also needs an account selection.

Compared Settings, Advanced, custom setup, Linear setup, pre-browser consent and a fictional connected account on an iPhone 17 Simulator in light mode and in dark mode with the largest text size. The screenshots use presentation fixtures. The new copy wrapped cleanly. The existing field placeholders looked small and dim at the largest size.

The signed XCUITests passed on iOS 26.5 and 27.0. They checked the shared setup sheet before and after saving a test key against the local server, then removed the key. Portable tests, project checks and strict lint passed. No live provider sign-in, new grant, hosted task, physical device or VoiceOver check.

## What adding a custom server enables

**Simulator-only.** **Add a server** now explains that connecting lets you see the server’s read-only tools. The sheet identifies unreviewed servers and the chat limitation. Only a saved API key brings up the separate approval for computer tasks.

Compared both key states on an iPhone SE (3rd generation), iOS 26.5, in light mode at default size and dark mode at the largest accessibility size. The saved-key state used a fixture. At the largest size, **Next** could lose focus when the account name was offscreen. Keeping both fields in one row at their full height fixed that and kept the optional label readable. Verified typing, **Done** and scrolling to **Continue** without pressing it. No live discovery, sign-in, grant, physical device or spoken VoiceOver check.

## Readable server setup fields

**Simulator-only.** Reproduced the small, dim placeholders on iPhone 17 Simulators running iOS 26.5 and 27.0. Compared **Add a server** and a fictional **Linear** setup before and after in light mode at default size and dark mode at the largest accessibility size. Both labels stay visible as you type. The examples scale with text size and the example URL wraps in full.

With the software keyboard, **Next** moved focus from the address to the optional account name above the keyboard. **Done** closed the keyboard and kept the entries. Scrolled to **Continue** and **Continue in browser** without pressing them. The reviewed setup used a local fixture. No live discovery, sign-in, new grant, physical iPhone or spoken VoiceOver check.

## Full Simulator end-to-end pass (a6310da)

Retested `main` at `a6310da` on Xcode 26.6 (`17F113`). Automated suites ran on the iPhone 17 Simulator, iOS 27.0; the manual pass used a signed Debug build on the iPhone 17 Simulator, iOS 26.5. Every result is **Simulator-only**. No signed-in Simulator, so model replies are **fixture** (fake Responses server or `--tour`). No live OpenAI API call was made in this pass and no credentials were entered. No app code changed. File and line references are as of `a6310da`.

| Area | Kind | Result |
|---|---|---|
| `scripts/e2e.sh` (`FakeResponsesUITests`) | fixture | **2 of 8**, the same six failures as `88d7d11` |
| `BlotUITests/AccessibilityTests` | | **0 of 2** |
| `BlotUITests/BlotUITests` | | Stopped after the first 6: 1 passed, 5 failed (bug 1) |
| Idle CPU: signed-out launch; fake-server workspace, empty and after a completed answer | real app, fixture | Pass, 0% |
| Idle CPU: `--tour` untouched; fake-server conversation after **Stop** | fixture | **Fail, 96 to 100%** (bug 1) |
| Routines and receipts (D7): create, Run now, Working then Ready receipt | real UI, fixture replies | Pass |
| Remind me sheet (D7), light and dark at the largest text size | real UI, fixture workspace | Pass for the sheet; Save is disabled in a test workspace, so scheduling was not verified |
| Change-only alerts and quiet hours (D7) | real settings and iOS prompt, fixture workspace | Partial: three choices and the 10 PM to 7 AM window shown; saving is refused in a test workspace with `This channel changed. Review alert settings again.` Delivery and deferral not verified |
| Gmail (#89) | real UI, self-builder configuration | Pass to the gate: `Sign in with ChatGPT first` and the read-only disclosure. No Google sign-in |
| GitHub read-only device flow | tour fixture | Pass: consent, then `TOUR-0000`, Copy code, Open GitHub, Waiting for approval. The `88d7d11` return to chat did not reproduce |
| Home Screen widget: add, empty state, `--widget-preview`, tap-through | real widget, preview content | Pass |
| Shortcuts: built-in **New Task** and **Run Routine** tiles | real Shortcuts, signed-out app | **Fail** (bug 3). A shortcut built from the **New Task in Blot** action opens Blot |
| Calendar and Reminders: inline disclosure, then the iOS prompts | fixture request, real EventKit prompt | Pass; Don’t Allow chosen on both |
| Streaming and Stop | fixture | Pass for what is shown; CPU after Stop is bug 1 |
| Use a computer setup sheet | real UI, fixture workspace | Pass to setup; Start not retried |

Bugs:

1. **The app uses a full CPU core while idle, not only in the tour.** Case A: launch with `--tour` and touch nothing; 96 to 100% CPU. Case B: against the fake Responses server, send a slow request, tap **Stop**, leave the stopped conversation on screen; 99 to 100% CPU. A signed-out launch, an empty fake-server workspace and the same workspace after a normally completed answer all sit at 0%. Samples are dominated by `_UIHostingView.layoutSubviews`; in the tour the Blot frames seen are `Assignment.body` (`Blot/Assignment.swift` lines 30 and 48), `Channels.channelRows` (`Blot/Sidebar.swift` lines 133 and 160) and `Conversation` navigation (`Blot/Conversation.swift` lines 85 to 105). Something keeps the assignment or status view invalidating for work that is stopped or needs attention; the samples do not prove which. Not measured on a signed-in conversation or a device. Screenshots: `.build/pass5/manual/02-tour-idle.png`, `.build/pass5/manual/08-stopped.png`; data in `.build/pass5/cpu.txt`, `.build/pass5/tour.sample`, `.build/pass5/fake-stopped.sample`.
2. **The sign-in button is not reachable as `signin`.** Plain launch; XCTest sees `Button, identifier: 'sign-in-gate', label: 'Continue with ChatGPT'`. `Blot/Conversation.swift` line 872 sets `signin` on the button and line 889 sets `sign-in-gate` on its container, which wins. This is why `testAuditSignInAndEmptyConversation` fails. The button itself works. Screenshot: `.build/pass5/manual/01-real-login.png`.
3. **The Blot tiles in Shortcuts fail with “Unable to run App Shortcut.”** Open Shortcuts, **All Shortcuts → Blot**, tap **New Task** or **Run Routine**. The system log says `Couldn't find AppShortcutsProvider`. Repeated after reinstalling and relaunching Shortcuts. Likely `BlotShortcuts` in `Blot/Intents.swift` lines 227 to 255; a Simulator registration cache is not ruled out. Screenshots: `.build/pass5/manual/25-newtask-error.png` to `.build/pass5/manual/28-shortcuts-routine-picker.png`; log `.build/pass5/shortcuts.txt`.
4. **What changed is still stale after restoring a living document.** `Blot/LivingDocumentView.swift` lines 117 and 151 to 160. Screenshot: `.build/pass5/manual/19-restored-stale.png`.
5. **The Connections and context menu still opens with New channel from draft out of view.** `Blot/Composer.swift` lines 125 and 155. Screenshot: `.build/pass5/manual/menu-before-after.png`.

Still unverified: everything listed under the earlier passes, plus reminder and alert delivery, quiet-hour deferral, any Gmail read, and a routine run started from Shortcuts.

## Full Simulator end-to-end pass (ba9d8e6)

Retested `main` at `ba9d8e6` on Xcode 26.6 (`17F113`). Automated suites ran on the iPhone 17 Simulator, iOS 27.0; the manual pass used signed Debug and Release builds on the iPhone 17 Simulator, iOS 26.5. Every result is **Simulator-only**. No signed-in Simulator, so model replies are **fixture** (fake Responses server, loopback Agents test server or `--tour`). No live OpenAI API call and no credentials. No app code changed. File and line references are as of `ba9d8e6`.

| Area | Kind | Result |
|---|---|---|
| `scripts/e2e.sh` (`FakeResponsesUITests`) | fixture | **2 of 8**, the same six failures as `88d7d11` and `a6310da` |
| `BlotUITests/AccessibilityTests` | | **0 of 2** |
| `BlotUITests/BlotUITests` | | Stopped after the first 7: 1 passed, 6 failed |
| Idle CPU after #118: signed out, fake-server empty, after a completed answer | real app, fixture | Pass, 0% |
| Idle CPU after #118: `--tour` untouched; fake-server conversation after **Stop** | fixture | **Fail, 98 to 114%**, unchanged by #118 |
| Release build (#111): plain launch, and `--tour` (ignored in Release, shows the sign-in gate) | real app | Pass, 0% idle |
| Release build with the tour fixture compiled in | fixture | Launches; **100% idle CPU**, so the spin is not a Debug artifact |
| Always keep going (#113): off by default, persists across relaunch; light, dark, largest text | real settings | Pass |
| Keep going when I close Blot (#113): consent shows task, recipient, API project, who pays, spend limit, read-only boundary | real UI, loopback Agents test server | Pass; no hosted task started |
| Backgrounding mid-answer (#112): Home, wait, return | fixture | Pass for recovery: partial answer kept, `Needs you · Paused in background`, Review retry, no automatic retry. iOS continued-processing scheduling and handoff not verified |
| Long transcript (#118), 500-turn fixture | fixture | Partial (bug 1) |
| Sign-in identifier, Shortcuts tiles, document restore diff, draft menu | | Still failing as recorded for `a6310da`; Shortcuts tiles also fail after reinstall and Simulator reboot |

Bugs new in this pass (the five recorded for `a6310da` all remain):

1. **Show earlier messages does not hold an earlier page in a long transcript.** Open the 500-turn archive fixture, scroll to the top of the loaded window (turns 461 and 462 and **Show earlier messages**), tap it: the view shows turn 500 again rather than a stable earlier page. No data loss was shown; turn 1 and the pages between were not reached. Likely scroll anchoring in `Blot/Conversation.swift` lines 1095 and 1117 to 1168 and `Blot/TranscriptWindow.swift` line 21. Screenshots: `.build/pass6/manual/17-change500.png`, `.build/pass6/manual/18-first-window.png`.

Idle CPU evidence for this revision: `.build/pass6/cpu.txt`, `.build/pass6/debug-tour.sample`, `.build/pass6/fake-stop.sample`, `.build/pass6/release-tour.sample`; screenshots `.build/pass6/manual/02-debug-tour.png`, `.build/pass6/manual/05-stop.png`. Tour frames seen: `Blot/Assignment.swift` lines 30, 75 and 322.

Still unverified: everything listed under the earlier passes, plus continued processing and its Live Activity on a device, the handoff to a hosted task, the Gmail read receipt (#117), and typing latency in a long transcript with Needs-you items.

## Personal-tour screenshot refresh

**Simulator-only.** Captured the fictional `--personal-tour` with XCUITest on an iPhone 17 Simulator in [light](screenshots/light.jpg) and [dark](screenshots/dark.jpg). Reviewed the conversation, evidence sources, Needs you, Home channel and routine receipt, Add sheet, and Settings at phone size. No physical iPhone or real accounts were used.

## Product pass fixes: alerts, channel options, saved requests and naming

**Simulator-only.** Fixes P0-3, P0-5, P1-4, P1-10, the Reminders part of P1-11 and P1-13 from [the product pass](research/product-pass-2027-01-02.md).

- **Alerts (P0-3).** Reproduced after Allow on the fake Responses server. The save rejected test workspaces and enabled alerts on muted channels. Both failures reported a changed channel. Quiet hours were never written in those workspaces. Test workspaces now save choices without scheduling notifications and keep quiet hours for the session. An explicit choice can unmute a channel; starting a scheduled job does not change Alerts. Older channels with only finished results muted show “Results muted”. A refused save says "Couldn't save. Try again." and leaves the row tappable. Archived or removed channels get a separate message.
- **Channel options (P1-4).** Four rows: Alerts with its current value, Connections, Memory (recent messages, sharing) and Manage (rename, pin, archive, share transcript, clear, delete). iCloud sync moved to Settings. "Alerts" is the one name; "Change alerts" and "Channel alerts" are gone.
- **Saved requests (P0-5).** Tap a row to ask now or **…** to edit. General saved requests have no schedule of their own. A row explains how to use the existing "Run a Blot Routine" Shortcuts action. Remind me, inline proposals and repeating computer tasks keep their separate schedules.
- **Naming (P1-10, P1-11, P1-13).** "Role" is "About this channel" and "Looking after" is "Coming up". The grey helper on an empty channel page opens the editor and goes away once a role exists. The Reminders empty state gives an example and a **+** that puts "Remind me " in the composer. The archive confirmation uses plain words.

Verified: `scripts/test.sh` (new cases in `Tests/ProactiveChecks.swift` for the muted channel, the refused save and quiet hours), strict `swift-format` lint, `python3 Tests/Project.py` (toggle budget lowered to 36), and an unsigned Debug build on an iPhone 17 Simulator. Walked every changed screen with the fake Responses server and the fictional tour in light mode, dark mode and the largest Dynamic Type size, including allowing the iOS notification prompt and seeing "When it needs me" stay selected.

Unverified: a physical iPhone, a real ChatGPT sign-in, delivery of an alert after the choice is saved, and a Shortcuts automation running a saved request.

## Full Simulator end-to-end pass (09d2fac)

Retested `main` at `09d2fac` on Xcode 26.6 (`17F113`). Automated suites ran on the iPhone 17 Simulator, iOS 27.0; the manual pass used a signed Debug build on the iPhone 17 Simulator, iOS 26.5. Every result is **Simulator-only**. No signed-in Simulator, so model replies are **fixture** (fake Responses server, loopback Agents test server or `--tour`). No live OpenAI API call and no credentials. No app code changed. File and line references are as of `09d2fac`.

| Area | Kind | Result |
|---|---|---|
| `scripts/e2e.sh` (`FakeResponsesUITests`) | fixture | **9 of 10** (was 2 of 8). Only `testSteersOnlyOneWorker` fails, at `BlotUITests/FakeResponsesUITests.swift` line 157, waiting for the independent review to finish |
| `BlotUITests/AccessibilityTests` | | **0 of 2** |
| `BlotUITests/BlotUITests` | | Stopped after the first 6: 1 passed, 5 failed |
| Idle CPU: signed out, fake-server empty, after a completed answer | real app, fixture | Pass, 0% |
| Idle CPU: `--tour` untouched; fake-server conversation after **Stop** | fixture | **Fail, 97 to 100%**, unchanged |
| Dropped stream (#119): partial text kept, paused, completes only after Review retry then Retry this task | fixture | Pass |
| Stop with the server down (#119): stays Stopped, no later output | fixture | Pass |
| Force-quit while working, relaunch (#119): draft kept, work marked interrupted, not restarted | fixture | Pass |
| HTTP 429 (#119): allowance pause; Resume does not replay | fixture | Pass; a later successful send not checked |
| `401 invalid_grant` (#119): `Test server access was revoked`, Reconnect test server | fixture | Pass for revocation; a successful token refresh was not exercised |
| Archive write fault (#119) | | Not reachable by hand; covered only in `Tests/WorkerChecks.swift` |
| Steering one of two workers by hand | fixture | Pass: Main revised, Independent finished its original review |
| Computer-task alerts (#105): three alert choices and quiet hours shown; loopback task reached Needs you, Allow once, Ready with `No browser ran` | real UI, loopback Agents test server, dummy key | Partial: changing the choice is refused in a test workspace; notification copy, delivery and quiet-hour suppression not verified |
| Show earlier messages, 500-turn fixture | fixture | Partial: the earlier page loads (reached turn 421) but the view first jumps to turn 500 |
| Sign-in identifier, Shortcuts tiles, document restore diff, draft menu | | Still failing as recorded for `a6310da` |

No new bugs. Still present, with this revision’s evidence under `.build/pass7/manual/`:

1. Idle CPU spin in `--tour` and after Stop: `02` and `12` screenshots, `.build/pass7/cpu.txt`, `.build/pass7/tour.sample`, `.build/pass7/fake-stop.sample`.
2. Show earlier messages jumps to the latest turn before the earlier page can be read: `21` to `23`; `Blot/Conversation.swift`, `Blot/TranscriptWindow.swift`.
3. `signin` identifier: `01`; `Blot/Conversation.swift` lines 875 and 892.
4. Shortcuts tiles fail with “Unable to run App Shortcut”: `25`; `Blot/Intents.swift` lines 227 to 255.
5. Stale What changed after restore: `24`; `Blot/LivingDocumentView.swift` lines 117 and 151 to 160.
6. Draft menu hides New channel from draft: `menu-before-after.png`; `Blot/Composer.swift` lines 130 and 160.

Still unverified: everything listed under the earlier passes, plus notification delivery for computer tasks, a real token refresh, and archive write faults in the running app.

## Conversation product pass — Simulator-only

**Second Send and answer actions · Simulator-only.** On iPhone SE (3rd generation, iOS 26.5), the original reply now finishes even when the next answer arrives first. The controlled server required both questions and the available reply text. Both completed answers survived relaunch. Checked the two-line draft with the keyboard up, explicit Stop with draft recovery, targeted steering, two parallel workers and usage-limit recovery without replay. All five More commands fit above the keyboard and the arrow beside the menu opens the thread. On iPhone 17, checked the conversation and menus in light, dark and the largest accessibility text, where menus scroll. Checked excluding an unfinished exchange in Memory. Physical iPhone and live plan streaming remain unverified.

On the iPhone 17 Simulator, checked the single Channels button, General and new-channel starters, answer menu and More, Working and Stopped rows, lost-access choices and Settings after switching channels. Reviewed fictional tour and local test-server screens in light mode, dark mode and at the largest accessibility text size. Long menus and transcripts can require scrolling at that size.

The fake server required both messages and the partial answer to produce the follow-up. Relaunch showed one copy of each message. Stopping without sending kept the draft; the usage notice appeared under How this was made, not as a second failure. Settings opened Connections after returning through Channels from Studio and General.

Not verified on a physical iPhone, with live ChatGPT streaming or with an expired live account. The tour demonstrates the recovery choices without connecting to a service.

## Computer setup, hosted results and account consent

**Simulator-only.** Product pass P0-4, P1-8 and P1-9; live-pass P1-1 through P1-6 and P2-3. Used an iPhone 17 Simulator with a local test server, not OpenAI. The screenshot fixture adds Markdown and a simulated cost to the server response.

- **Use a computer** without a key shows two lines, **Set up (3 steps)** and the **How it works and what is shared** disclosure, which holds the earlier consent text unchanged in substance. The three steps are separate pages; step 1 lists all three permissions without requiring a clipboard change. With a key saved, the start button is at the top and **Key and account** opens organization, project and delete.
- “Chat uses your ChatGPT plan. Browser tasks are extra and are paid through your own OpenAI account.” is one constant used on the sign-in sheet, Use a computer, Keep going and Settings.
- The sign-in sheet’s **What is sent** is in plain words; Settings → Privacy keeps the full list.
- A blank request opens the editor. A finished card shows the reported cost, formats emphasis, attributes web content and distinguishes deleting on OpenAI from removing locally.
- Live round 2, Simulator-only: fictional **Keep going** cards retained the payer when Ready or Paused without a reported cost. Checked a reported cost and a separately labelled test server. A snack suggestion without browser steps no longer claimed to be from the web. Step 1 showed each permission on its own line, without added hyphens at the largest text size.
- With a fictional result and offline services, **Run once…** and **+ → Run last computer task once…** both opened the original request for editing and explicit confirmation. Cancel kept the separate composer draft. New live schedules stay disabled. Portable checks cover a matching draft, one confirmed task and rejection of a stale schedule.
- Design review 2 and 9: site access names its task-wide scope before a neutral decline; one-off tool reads remain separate. The receipt flags omitted steps and labels the image with its own saved step, title and reported outcome, including for accessibility.
- On the local test server only, Repeat showed **Channel alerts → In Blot only** before Start. Creating the test schedule didn’t prompt for notification permission or change the selection. Checked **Run now**, the no-change receipt and deletion. Portable checks cover a failed save with an edited request and brackets in inline code.
- Checked the empty **Reminders** draft, **Channel options → Alerts** and the optional iCloud sync demo. A fictional change-only request offered a weekly reminder instead; cancelling and reopening showed the same choice. No notification was scheduled.
- Rechecked **Settings → Connections → Advanced** with the shared directory. The Add sheet offered Keep going with a saved test key and a draft, not with an empty composer. Markdown image addresses stay inert; linked image lines retain their source because the system parser drops destinations.
- Checked in light, dark and the largest Dynamic Type size. Not verified: a physical iPhone, VoiceOver, a real OpenAI key, and the **Open OpenAI** and limits links outside the Simulator.

## Capped schedule creation · 2027-01-02 · Simulator only

An authenticated request returned HTTP 400 `unknown_parameter` for `target.spend_control` (see [provider contract](providers.md)). A temporary Debug harness on the signed-in Simulator exercised the app’s schedule start path with an existing read-only example.com title result and a daily 9 AM draft. The app returned the specific per-run limit explanation, kept the draft and saved no job. The optional key was removed, ChatGPT stayed signed in and OpenAI listed zero sessions, automations and vaults.

After confirming the refusal, Blot disabled new live schedules. On the signed-in Release Simulator, both the result card and Add explained the missing spending limit. Each opened **Use a computer** for the original request without a schedule picker. Cancel returned to the channel. No key was configured and neither flow ran a task.

Portable tests check that even with a saved key there is no automatic run or schedule request. Only the scripted and local test servers exercise schedule creation, including the capped refusal without an uncapped fallback. Live creation, Run now, receipts and alerts remain blocked; no physical device was tested.

## 2027-01-02 · Change-only requests after a result

The reminder fallback asks for explicit acceptance and links the saved date and Edit to the posted proposal. Portable tests cover cancellation, relaunch, ordinary reminders and the public GitHub check path. Strict Swift lint and project checks passed. The local Linux run passed RoutineChecks before the known WebPageChecks ISO-8859-1 assertion. Simulator verification pending. No device or notification delivery test.

## Household approval in the personal tour

**Simulator-only.** In the fictional Debug `--personal-tour`, Needs you asks whether to add “Boiler service” to the Family calendar. Tapping the question opens the exact event in Home, with **Add event**, **Edit** and **Decline**. Approval ends in “Event added” with “Demo only. Nothing was created on iCloud.” The bike-share renewal remains in Home’s saved commitments. `--tour` and its developer fixtures are unchanged.

Checked with XCUITest on an iPhone 17 Simulator in light, dark and the largest accessibility text size: Needs you, the Home conversation with the pending card, and the receipt. [review.jpg](screenshots/review.jpg), [brief.jpg](screenshots/brief.jpg) and the [light](screenshots/light.jpg) and [dark](screenshots/dark.jpg) galleries were recaptured. No physical iPhone, real calendar or real account was used.

## Inline decisions with the software keyboard open

Simulator only, iPhone SE (3rd generation), 375 × 667 points, iOS 26.5. On 47d34712 the composer covered Choose calendars and Review retry extended 17 points into the draft field. After following the latest decision’s layout change, Choose calendars, Review retry and Weigh both answers were hittable above the composer with the keyboard open. The combined device fixture also tapped Choose lists directly. The Add sheet dismissed the keyboard and needed a scroll to reach Set draft aside and Add independent review. Switching saved drafts after relaunch passed.

Portable checks cover unchanged answer bytes, delayed layout, scrolling away, VoiceOver suppression and changes of turn. Physical devices and spoken VoiceOver remain unverified.

## Combined Calendar and Reminders checks

**Simulator-only.** The [combined question in the second product pass](research/product-pass-live-r2-2027-01-02.md) could spend its last device check on Calendar after reading the clock. The answer card then treated any text as a complete answer. A direct question about both sources can now read each once. Completed device receipts distinguish zero matches from missing or limited coverage. **Check Reminders** or **Check Calendar** retries the missing part without resending the earlier answer.

On an iPhone 17 Simulator (iOS 26.5), `testCombinedDeviceReads` passed in light, dark and the largest accessibility text size with a local test server and fictional records only. It chose Field notes, received a partial answer, checked Reminders through a separate Errands grant, then asked again with both grants. Portable tests cover the read budget, denied access, date bounds, empty and truncated results, saved receipts and retry isolation. No live credentials, physical iPhone or real EventKit stores were tested.

**Simulator-only follow-up.** After the conversation controls changed, the keyboard could cover the consent button during the test. Revealing the latest message before choosing a source or retrying restored the same checks in all three display modes. The combined read, answer menu, cancellation with draft restoration and second message during a response also passed together at default text size.

**Simulator-only · Results after a retry.** On an iPhone SE (3rd generation, iOS 26.5), checking Reminders hid the Calendar result under **Earlier answer**. With fictional data, both results now fit above the open keyboard at default text size. On iPhone 17, checked light, dark and the largest accessibility text size, where the results scroll together without a disclosure. Portable tests check both source orders, an intervening failed attempt and unchanged retry context. No physical phone, real EventKit data or live account was used.

## Full-screen voice

The composer waveform opens a full-screen conversation and starts listening after any system microphone prompt. The ink orb follows microphone input or rendered speech output and stays static with Reduce Motion. Live captions show both sides of the conversation, with End and Mute in reach at large text sizes. A decision pauses voice and can only be reviewed in chat. Voice turns still use the ChatGPT plan and land in the current channel.

The Debug Simulator-only voice tour is synthetic: it does not check the real mic, speech synthesis, haptics, VoiceOver audio or the live ChatGPT plan path. Use `--tour --voice-tour --voice-state listening|thinking|speaking|paused` for screenshots, optionally adding `--voice-first-use`, `--dark-tour` or `--voice-reduce-motion`. On a physical iPhone still check microphone permission, real-time orb response to both audio directions, interruption, mute and playback, and VoiceOver.

Simulator review covers iPhone 17 and iPhone SE (3rd generation) on iOS 26.5: listening, thinking, speaking and paused in light and dark, plus approval, Reduce Motion and AX5 with scrollable captions. The bottom controls remain available while scrolling.

The review follow-up gives AX5 a smaller orb, an icon-only **Show chat** button and a separate caption area that follows the newest text. **Audio stays on iPhone · Details** opens the first-use notice. The orb breathes while idle, scales and glows with sound, and shimmers while thinking; Reduce Motion keeps it still.

## 2027-01-02 · One citation per opened page

The [second live review](research/product-pass-live-r2-2027-01-02.md) found a parenthesized address followed by another link to the same page. Blot now shows one underlined label with the host per distinct successful address. Only an exact, standalone parenthesized copy at the end of a line drops out. Other addresses stay plain text. The full addresses and every read remain in evidence.

**Simulator only.** Compared a fictional local museum answer on an iPhone 17 before (`3f4635c`) and after (changes on `8f7d50d`) at default and largest accessibility text. Results previously needed scrolling at the largest size. The sentence and **Opening hours · museum.example.org ↗** now fit together in light and dark mode. A temporary local handler caught a tap and received the exact receipt URL. Live browsing and physical iPhone behavior remain unverified.

`scripts/test.sh`, strict Swift formatting checks and the Simulator build for testing passed. Regression tests cover the separate preference line, inline and untrusted addresses, distinct queries, duplicate and failed reads, and saved evidence. A two-page check verifies that numbered references match each claim to its source even when the answer cites the pages in reverse order.

## 2027-01-02 · ChatGPT consent and retry contrast

**Simulator-only.** On an iPhone SE (3rd generation, iOS 26.5), the light **What is sent** heading rose from 3.29:1 to 8.18:1. The billing note and retry scope rose from 4.00:1 to 8.59:1. Across 12 sampled headings, notes, footers and values, minimum contrast was 8.18:1 in light and 7.67:1 in dark. With Increase Contrast on, the minimums were 15.08:1 and 10.11:1 respectively. Ratios use the WCAG relative luminance of solid text and adjacent backgrounds in default-size Simulator captures.

The sign-in accessibility audit now reads the recipient in context as “Recipient: OpenAI.” The audit and interrupted-response retry through a fictional local server passed in all four configurations. Physical devices and VoiceOver audio remain unverified.

## 2027-01-02 · One-tap channels and starter cards

**Simulator-only.** Compared New channel and the General opening before and after on iPhone 17 in light mode and iPhone SE (3rd generation) in dark mode, including the largest accessibility text size on SE. The description opens with the keyboard, and preset cards scroll above it. At the largest text size, channel and General starters scroll above the composer and fill a draft without sending. The starter screenshots use a fictional local test server.

Checked one-tap creation, Return submission, changing an icon and relaunching. Physical haptics, VoiceOver audio and live account sign-in were not verified.

**Simulator-only follow-up.** The New channel suggestions now scroll horizontally beneath the focused field. Checked that Trip is visible and tappable above the open keyboard on iPhone 17 in light mode and iPhone SE in dark mode at default text size and AX5. At default text size on both phones, checked the live name and icon preview, changing the icon, and Return to create.
