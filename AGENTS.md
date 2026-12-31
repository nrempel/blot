# Working on Blot

Build a native iPhone assistant in SwiftUI. Keep work and approvals inline in persistent channels. No bottom tabs, repository picker or environment wizard. Maintain the clean monochrome ink identity, native accessibility, Dynamic Type and dark mode. Keep synthetic state behind explicit test launch arguments. Never present fixtures as real agent activity.

## Product contract

Blot is free and entirely open source. Start on iPhone with no Mac, developer account, API key, repository selection or environment setup required for ordinary chat. The user signs in with their own ChatGPT account and explicitly authorizes use of their eligible ChatGPT plan. Blot supplies the interface and agent loop. Never silently fall back to developer-funded inference, ask for pasted tokens or treat identity alone as plan consent.

Prove the actual sign-in path on iPhone early. Consult https://developers.openai.com/siwc/token-sharing-open-source/sign-in and https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations before implementing. Validate the documented browser callback on device, secure credential rotation in Keychain, account-specific model discovery, one streamed response, a harmless custom tool round trip and recovery from limits or revocation. If blocked, document the precise limitation and keep working on independent features. Never report a fixture or simulator-only result as a verified device login.

Keep hosted computers, browser control, background execution and voice separately capability-gated. Verify documented authorization, who pays and the user's consent before enabling each. Never assume ChatGPT plan access implies API project access. Pause on exhausted allowance and preserve unfinished work. No automatic paid fallback. Keep any required service minimal and open source.

## First usable workflow

Persist channels, messages, drafts, task IDs and decisions locally. Open directly into conversation, switch channels via sidebar, and keep task status in expandable messages. Let the user send follow-up constraints or change channels while a supported worker runs. On relaunch reconcile actual worker state, show evidence and request approval before consequential actions. Never replay an uncertain side effect. Distinguish interrupted local work from work still running remotely. Use only explicitly authorized context across channels.

## Visual review

Reserve GitHub-hosted macOS runners for major visual milestones, such as a complete new screen, a redesigned flow or a substantial layout overhaul. Batch related edits into one screenshot tour per milestone. Use local checks and a local simulator when available between milestones. Skip hosted runs for individual tweaks, copy changes, minor styling and nonvisual work.

At each milestone, update the deterministic UI tour as needed and follow docs/tours.md. Inspect every exported image at phone size for clipping, spacing, navigation and visible state changes. Batch fixes and defer minor polish to the next milestone. Rerun early only to verify a significant regression or recover a failed tour after addressing its cause. Leave Xcode Cloud disabled until the maintainer enables it. Report revision, run link, tests and screenshots, distinguishing unverified work. No credentials on pull request runners. Never trigger distribution or publish user data.

Preserve the Apache-2.0 license. Verify provider capabilities against current official docs. Keep subscription authorization and hosted compute separate until proven. Never bundle developer API keys or imitate a first-party client.
