# Verify ChatGPT sign-in (Milestone 1)

This runbook proves the sign-in path from [AGENTS.md](../AGENTS.md) with your own eligible ChatGPT account: the browser callback, plan consent, account-specific models, one streamed response, a harmless local tool round trip, revocation and usage-limit recovery. Run it on the Mac Simulator first, then on a physical iPhone. It is [Group 1](device-checks.md#group-1-sign-in-and-plan-access) of the device walkthrough.

A Simulator pass never counts as a verified device login. Nothing here is verified until you record it in one dated file under [docs/progress/](progress/README.md) as described [at the end](#record-progress-evidence).

## Before you start

- A private Mac with Xcode 26 or later and an iOS 26 simulator runtime. Pull `main` and note `git rev-parse --short HEAD`.
- A ChatGPT account you own whose plan OpenAI allows for Sign in with ChatGPT. Blot never asks for an API key or a pasted token. If it does, stop and record a Fail.
- For Part B: an iPhone on iOS 26 with Developer Mode on, signed as described in [Install it yourself](../README.md#install-it-yourself). Either signing mode works for this check. Use the Debug configuration without tour arguments. Delete any earlier install first.
- Use fictional prompts only. Screenshots of the account sheet show your name or email, so keep those private. Never record the callback URL, authorization code, tokens, account or workspace IDs, request IDs, response text or logs in the repository.
- The whole run uses about ten plan requests. Don't try to exhaust your allowance. On some plans the limit is shared with other apps.

## What OpenAI documents

Checked on 2027-01-01 against [Sign in](https://developers.openai.com/siwc/token-sharing-open-source/sign-in), [Preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations), [Errors and recovery](https://developers.openai.com/siwc/token-sharing-open-source/errors-and-recovery), [Token reference](https://developers.openai.com/siwc/token-sharing-open-source/token-reference), [UX guidelines](https://developers.openai.com/siwc/ui-ux-guidelines), [Models and inference](https://developers.openai.com/siwc/token-sharing-open-source/models-and-inference) and [Profiles and sessions](https://developers.openai.com/siwc/token-sharing-open-source/profiles-and-sessions). Read them again on the day. If OpenAI now documents something different from this table, record **Fail: docs changed** for the affected step and continue with the others.

| Step | What OpenAI documents | What you should see in Blot |
| --- | --- | --- |
| Registration | The first sign-in registers the app under its own name and later sign-ins reuse the issued client. | The OpenAI page names Blot. A second sign-in on the same install doesn't register again. |
| Callback | The browser returns to `http://127.0.0.1:<port>/auth/callback` with PKCE `S256` and a fresh `state` and nonce. A denial returns `access_denied` and no code is exchanged. | The sheet closes by itself and the account appears. Cancelling or denying keeps the draft and adds no account. |
| Flow | Open-source apps use dynamic registration with the loopback callback. [Universal Links](https://developers.openai.com/siwc/native-mobile) are for clients registered with OpenAI. | Sign-in opens in Safari inside Blot and returns by itself. Blot never asks you to open a link or paste a code. |
| Plan consent | Plan use needs its own `chatgpt.tokens.use.direct` permission. Identity alone doesn't authorize plan requests. | Without the plan permission Blot shows **Enable ChatGPT plan** and sends nothing. |
| Models | The selected account's token lists models from `/v1/models`. Refresh the list after switching accounts or workspaces. | The model menu shows only models from that account's list. |
| Response | `POST /v1/responses` with `store:false` and `stream:true`. An answer is complete only after `response.completed`. | Text arrives in pieces and the answer is marked finished only at the end. |
| Tools | Local function tools are supported. Hosted MCP, connectors and `tool_search` aren't. | Blot runs its own clock tool on the device and shows a receipt. |
| Revocation | Sign-out revokes the refresh token and gets HTTP 200 even if it was already invalid. Disconnecting in ChatGPT Settings isn't pushed to the app. The next refresh or request fails. | **Sign out** confirms revocation or says it couldn't. A disconnected session asks you to sign in again. |
| Disclosures | The action reads **Continue with ChatGPT**. A one-time confirmation explains that eligible requests use your plan and that usage is managed in ChatGPT settings. **Using ChatGPT plan** and **Manage usage** sit by the model selector. | Those exact labels. The confirmation appears once per account and not on later sign-ins. |
| Renewal | Access tokens last one hour and refresh tokens rotate. The token response carries `earliest_refresh_at`. `invalid_grant`, `invalid_refresh_token`, `token_expired`, `refresh_token_expired`, `refresh_token_invalidated` and `refresh_token_reused` end the session. | No renewal before the time OpenAI returned. An ended session shows **Continue with ChatGPT** with drafts and history kept. |
| Limits | `subscription_sharing_usage_limit_exceeded` (429): pause, keep the draft, link to usage settings, don't guess a reset time. The limit may be the plan's or one set for the app, and on Plus the five-hour limit is shared across apps. `subscription_sharing_usage_unavailable` and `subscription_sharing_user_unavailable` (503): retry later. `subscription_sharing_user_not_eligible` (403): explain, don't loop. `subscription_sharing_invalid_user` (401) or a `{"detail"}` body: check the account. | A persistent plan-pause banner with **Manage usage** and a manual **Resume requests…** or **Check access…**. Nothing sends automatically. The full table is in [provider compatibility](providers.md#openai-error-and-refresh-contract). |

## Part A: Mac Simulator

About 60 minutes. On the Mac, from the repository:

```sh
python3 scripts/sign-in.py --verify-session
```

The script builds Blot, uses the dedicated `Blot Sign-In` simulator and observes one launch for 15 minutes. It prints each milestone as it happens. The [milestone table](device-checks.md#observe-a-private-session) explains each one. Press Control-C to end the observation and run the command again for a fresh one. It never enters credentials, sends prompts or signs out for you. For a quick standalone pass or fail of the connection alone, use `--verify-connection` as described in [Verify just the connection](device-checks.md#verify-just-the-connection).

### A1. Cancel keeps the draft

Type a fictional question, tap **Continue with ChatGPT**, then close the browser sheet without signing in.

- Expect: `browser-closed` and `cancelled-draft`. The draft is still in the composer and no account appears.
- Record: the milestones printed and whether the draft survived.

### A2. Callback

Tap **Continue with ChatGPT** again and sign in on the OpenAI page.

- Expect: the page names Blot, the sheet closes by itself and `callback` prints. The account then appears in **ChatGPT accounts**.
- Record: `callback` seen, whether the page named Blot, and whether you had to do anything to return to Blot. Don't record the URL.

### A3. Plan consent

If OpenAI lets you decline plan use while still signing in, decline first.

- Expect after declining: `identity-only`, **Enable ChatGPT plan** in the account sheet and no model list. Then tap **Enable ChatGPT plan** and grant.
- If the page only offers to allow or cancel, cancel once. Expect the draft kept and no account. Then sign in and allow.
- Expect after granting: `plan-granted`, then `plan-connected`.
- Record: which consent choices OpenAI offered and the milestones for each choice.

### A4. Model discovery

- Expect: `models-loaded`. Under **Options → Using ChatGPT plan** the model menu lists the models your plan offers in ChatGPT.
- Record: `models-loaded` seen, the number of models listed and the model you chose. If you see `models-unavailable`, record it and stop Part A.

### A5. One streamed response

Send: “Write three short sentences about the fictional town of Inkwell.”

- Expect: `text-delta` while text appears in pieces, then `answer-complete`.
- Record: both milestones and whether the text visibly streamed.

### A6. A harmless tool round trip

Send: “Use Blot's device clock to tell me the current UTC time.” Blot's clock tool only reads the device clock. If Blot asks to allow the device check, allow it.

- Expect: `clock-round-trip`, a clock receipt in the task thread and an answer within a minute of `date -u` on the Mac.
- Record: the milestone, the receipt and the difference from `date -u`. The optional two-tool check in [Observe a private session](device-checks.md#observe-a-private-session) adds `two-tool-round-trip`.

### A7. Review retry screen

This screen is only reachable with an eligible signed-in plan. The tour and UI tests can't show it.

Send: “List 30 fictional town names, one per line.” While it streams, open the task and tap **Stop**. The stopped task shows **Review retry**. Tap it to open the **Review retry** sheet with **Retry this task**. Take three screenshots with the sheet open:

```sh
xcrun simctl ui "Blot Sign-In" appearance light
xcrun simctl ui "Blot Sign-In" content_size large
xcrun simctl io "Blot Sign-In" screenshot review-retry-default.png
xcrun simctl ui "Blot Sign-In" content_size accessibility-extra-extra-extra-large
xcrun simctl io "Blot Sign-In" screenshot review-retry-largest.png
xcrun simctl ui "Blot Sign-In" content_size large
xcrun simctl ui "Blot Sign-In" appearance dark
xcrun simctl io "Blot Sign-In" screenshot review-retry-dark.png
xcrun simctl ui "Blot Sign-In" appearance light
```

- Expect: at each setting the title, the choices of what to include and **Retry this task** are readable without clipping, and everything is reachable by scrolling. Nothing is sent until you confirm.
- Then cancel, or confirm once and check the retry streams to completion. Confirming uses one plan request.
- Record: the three screenshots, any clipping or overlap, and whether you cancelled or confirmed.

### A8. Relaunch and renewal

Press Control-C and run `python3 scripts/sign-in.py --verify-session` again.

- Expect: no browser, `models-loaded` and the earlier conversation restored. `session-renewed` appears only when a refresh is due, roughly an hour after sign-in. Don't try to force it.
- Record: whether you stayed signed in and whether `session-renewed` appeared.

### A9. Usage limit and the plan-pause banner

Don't use up your allowance to test this. To see the banner and the first-sign-in confirmation without an account, use the synthetic tour in a Debug Simulator build. It is labelled **Tour**, sends nothing and proves nothing about a real account:

```sh
xcrun simctl launch booted "$BLOT_BUNDLE_ID" --tour --plan-limit-tour
xcrun simctl launch booted "$BLOT_BUNDLE_ID" --tour --plan-welcome-tour
```

With a real account, first open **Options → Using ChatGPT plan → Manage usage** and check it opens ChatGPT's usage settings.

The banner above the composer appears only after a real response from OpenAI: **Usage limit reached**, **ChatGPT plan availability unknown**, **This workspace isn’t eligible for ChatGPT plan use** or **Check your ChatGPT account**. If you have a ChatGPT workspace that isn't eligible, switching to it through **ChatGPT accounts** is a harmless way to see one. If a banner appears at any point during this runbook or the walkthrough:

- Expect: the draft stays, nothing retries by itself, a usage limit says it may be your plan’s limit or one set for Blot and names no reset time, **Manage usage** and **Resume requests…** (or **Check access…**) are shown, and a wait time reads “Nothing will send automatically.” The same banner appears in an open task thread and is still there after relaunch.
- Take the same three screenshots as in A7, named `plan-pause-default.png`, `plan-pause-largest.png` and `plan-pause-dark.png`.
- Recover: once ChatGPT's usage page shows you have usage again, tap **Resume requests…** and then **Resume**. Send one fictional question and expect it to complete.
- Record: the banner title, the error category, the three screenshots and whether recovery worked. If you never see a banner, record **Not observed**. Usage-limit recovery then stays unverified with a real account.

### A10. Revocation

Open the account sheet, tap **Sign out** and confirm “Stop all local work and sign out? Local history remains.”

- Expect: `revocation-confirmed`, history still on the device and **Continue with ChatGPT** for the next question. If Blot says “Signed out locally. Couldn’t confirm revocation.”, record it as a Fail with your network state.

Then check a disconnect made in ChatGPT. Start a fresh observation, sign in and grant the plan again. On chatgpt.com, disconnect Blot in Settings. Back in Blot, send a fictional question.

- Expect: the request fails, Blot asks you to sign in again, the draft stays and nothing retries in a loop. OpenAI doesn't notify apps of a disconnect, so if the request still succeeds, note the time and try again an hour later, after the access token expires.
- Record: `revocation-confirmed` for sign-out, then what Blot showed after the disconnect and how long it took.

### A11. Clean up

Sign out if you are still signed in. To remove everything, run `xcrun simctl erase "Blot Sign-In"`. Keep screenshots that show your account out of the repository.

## Part B: Physical iPhone

About 60 minutes. The iPhone prints no milestones, so judge each step from what Blot shows. Run Blot from Xcode on the iPhone with the Debug scheme, then follow the same steps as Part A. The rows in [Before sending](device-checks.md#before-sending) add detail for steps B1 to B3.

- **B1. Cancel keeps the draft.** As A1, plus [Before sending](device-checks.md#before-sending) step 1: cancel the explanation, the browser and a swipe to dismiss, and force quit. Record whether the draft survived each.
- **B2. Callback.** As A2, and [Before sending](device-checks.md#before-sending) step 2. This is the step the Simulator can't prove. Safari must return to Blot on the IPv4 loopback port without a custom scheme or pasted code. If it can't, record the iOS version and exactly where it stopped, then stop Part B.
- **B3. Plan consent.** As A3, and [Before sending](device-checks.md#before-sending) step 3.
- **B4. Model discovery.** As A4.
- **B5. One streamed response.** As A5.
- **B6. Tool round trip.** As A6. Compare the answer with the iPhone's clock converted to UTC.
- **B7. Keychain persistence.** Force quit Blot and reopen it: still signed in with no browser. Restart the iPhone, unlock it and open Blot: still signed in. Record both.
- **B8. Revocation.** As A10.
- **B9. Usage limit.** As A9, if a banner appears. Use the side and volume-up buttons for screenshots.

Then continue with the rest of [Group 1](device-checks.md#group-1-sign-in-and-plan-access).

## Record sheet

Fill this in privately. Start with the date, revision, Xcode version, simulator runtime, iPhone model and iOS version. Results are **Pass**, **Fail**, **Blocked** or **Not observed**.

Latest Simulator run: `2027-01-01`, revision `ddefce5`, `Xcode 26.6` (`17F113`), `Blot Sign-In` (`iOS 27.0`). Physical iPhone: not yet run.

| Step | What to record | Simulator | iPhone |
| --- | --- | --- | --- |
| 1. Cancel keeps the draft | `browser-closed`, `cancelled-draft`, draft kept | Not observed (skipped during interactive sign-in) | |
| 2. Callback | `callback`, page named Blot, returned by itself | Pass (`callback`, `browser-closed`, returned by itself) | |
| 3. Plan consent | Choices offered, `identity-only`, `plan-granted`, `plan-connected` | Pass (`plan-granted`, `plan-connected`) | |
| 4. Model discovery | `models-loaded`, number of models, model chosen | Pass (`models-loaded`, 9 models, `GPT-6.3-Astra`) | |
| 5. Streamed response | `text-delta`, `answer-complete`, visibly streamed | Pass (`text-delta`, `answer-complete`, `answer-restored`, visibly streamed) | |
| 6. Tool round trip | `clock-round-trip`, receipt shown, clock difference | Pass (`clock-round-trip`, `Review activity` receipt, <1s vs `date -u`) | |
| 7. Review retry screen | Three screenshots, clipping, cancelled or confirmed | Blocked (mid-stream `Stop` button scrolls away as tokens stream; `Review retry` not reached) | Not required |
| 8. Relaunch and renewal | Still signed in, `session-renewed` if seen | Pass (stayed signed in, no browser, `models-loaded`, history restored; `session-renewed` not due within <1h) | Force quit and restart |
| 9. Usage limit and plan pause | Banner title, error category, three screenshots, recovery | Not observed (allowance not exhausted) | |
| 10. Revocation | `revocation-confirmed`, behavior after a ChatGPT disconnect | Not observed (intentionally skipped to preserve live test-bench session) | |

## Record progress evidence

On a new branch from `main`:

1. Add exactly one dated evidence file for this pull request under [docs/progress/](progress/README.md). Use this template and leave out anything that identifies the account:

   ```md
   ## Live ChatGPT sign-in on Simulator and iPhone

   ### What was verified and where
   Revision abc1234, YYYY-MM-DD. Ran the [sign-in runbook](verify-sign-in.md) with an eligible ChatGPT account. Simulator: iOS 26.x, Xcode 26.x. iPhone: model, iOS 26.x, signed Debug build.

   ### Simulator-only vs device
   Verified on iPhone: callback, plan consent, model discovery, streamed response, clock tool round trip, Keychain persistence, revocation. Verified on Simulator only: renewal, Review retry screen at default size, largest text and dark mode.

   ### Not verified
   Usage-limit pause and recovery (not observed).

   ### Remaining
   Failures: step, error category, limitation. Screenshots: where they are kept.
   ```

2. Keep these results in the new evidence file; do not append to or update the shared [development log](progress.md) from this runbook.
3. Fill in the Group 1 rows of the [results table](device-checks.md#results) if you keep results in the repository.
4. If the callback failed on the iPhone, record the precise limitation and the iOS version, and say that live sign-in remains unverified on device.
5. Attach screenshots to the pull request only if they show no account details.
