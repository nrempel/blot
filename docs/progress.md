# Blot development log

## Baseline c4f9f0a

Read AGENTS, README, PRODUCT, ARCHITECTURE, experience review and tours. Inspected all four [baseline captures](https://github.com/nrempel/blot/actions/runs/52924021517). Keep full-width native conversation. Replace the disabled composer, inert destinations and unrequested publication with concurrent work, explicit routing and evidence.

## Verification gates

- Checked the official [registration](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [session](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions), [inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and [preview](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations) contracts. Physical iPhone, eligible account and real consent unavailable here. Test callback, denied scope, rotation, revocation, stream, tool and allowance on device before release.
- Verified [anonymous GitHub commits](https://docs.github.com/en/rest/commits/commits#list-commits) on the public project. Use a narrow direct public read, avoiding an OAuth registration or broader account permissions. Private accounts and MCP remain separate work.
- Linux workspace. Use Swift for portable tests and the existing GitHub simulator workflow for a batched visual review. Leave distribution and Xcode Cloud disabled.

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
