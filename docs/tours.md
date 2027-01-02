# Screenshot tours

Start with `--personal-tour` in Debug on an English iPhone simulator. Add `--dark-tour` for dark mode. Everything in this tour is fictional.

1. Open the Lisbon trip answer to see its sources.
2. Open Channels. **Needs you** asks whether to add the boiler service to the Family calendar.
3. Tap the question to open Home. Check the calendar, time, account, title and notes. Choose **Edit**, **Decline** or **Add event**. The [demo receipt](screenshots/review.jpg) confirms that nothing was added to a real calendar.

## Developer tour

Use one English iPhone simulator per run and Debug for tests. The shared scheme runs BlotUITests. The suite checks cancellation and relaunch, dark worker routing, public source selection and domain briefs. It exports a worker thread, a targeted reply, General, suggestion, permission, commit selection, a Finance brief, a Design follow-up, the Needs you filter, a version preview, channel creation from a draft, answer selection at accessibility size and the channel switcher. A separate isolated test follows a local Safari redirect for denied consent. It never signs in or exchanges credentials. The source test uses --source-tour with an isolated BLOT_UI_TEST workspace and fictional commits. It never contacts a provider. For manual worker review use --tour and optionally --dark-tour. Use --tour --brief-tour for fictional domain examples. Use --tour --comparison-tour for two individually selected fictional answers. Use --tour --dictation-tour for fictional dictated words with the microphone off. Add --dictation-denied to see the denied permission page. A tour is complete only when all thirteen named screenshots exist.

## Everyday development

Run `scripts/test.sh` and check the [latest reviewed screens](../README.md). On a Mac use Command-B for a native build and run the individual test affected by the change from the Test navigator. Keep a list of outstanding visual questions in [progress](progress.md). Group them for a single review. A full hosted tour can take over fifteen minutes.

## Compile without a tour

The [iOS build](https://github.com/nrempel/blot/actions/workflows/native.yml) runs automatically on pull requests that touch build-relevant paths (`Blot/`, `Share/`, `BlotUITests/`, `Blot.xcodeproj/`, `Tests/`, `scripts/test.sh`, `.swift-format`, or the workflow itself) so docs-only PRs skip it, and it can also be dispatched manually on `main`. It runs strict `swift-format` linting, compiles the app and UI tests unsigned for a generic iOS Simulator with a cached Xcode module cache, and runs `scripts/test.sh` on macOS (including extraction from a generated PDF with PDFKit). It uses no credentials or secrets, cancels superseded runs, and skips UI test execution, screenshots, signing and distribution. For a macOS-only test failure on manual dispatch, select **Run macOS checks without compiling the iOS targets** to save build time. Simulator tours, Xcode Cloud, and the [signed-out browser check](device-checks.md#check-the-signed-out-browser-handoff) run only on manual dispatch.

```sh
gh workflow run native.yml --ref main
```

## Occasional hosted review

Run [iPhone simulator tour](https://github.com/nrempel/blot/actions/workflows/simulator.yml) on main. No Apple credentials are needed. From an authenticated GitHub CLI checkout:

```sh
gh workflow run simulator.yml --ref main
gh run list --workflow simulator.yml --commit "$(git rev-parse HEAD)"
gh run watch RUN_ID --exit-status
gh run download RUN_ID --dir .tours/review-RUN_ID
```

Use the matching run ID in the last two commands. Inspect all thirteen screenshots in order. Xcode Cloud below is optional and requires initial Apple setup.

## Local

Use Xcode 26+ and Python 3.10+. Choose an available iPhone UDID from `xcrun simctl list devices available`. Run `python3 scripts/tour.py --local UDID`. Images and the test result stay under the ignored .tours directory.

For screenshots of real app flows driven by a local stand-in rather than the tour's preloaded fixtures, see [Test Blot without an account](testing.md).

For full-screen voice, run `BlotUITests/testVoiceVisualStates` on a Debug Simulator. It captures listening, thinking, speaking and paused in both appearances, plus AX5 and Reduce Motion. The synthetic fixture never opens the microphone or connects to a provider. For a manual preview, launch with `--tour --voice-tour --voice-state speaking` (or use `listening`, `thinking`, `paused` or `review`) and tap the composer waveform.

To preview the shortcut destinations with fictional data, launch Blot with `--tour --intent-draft-tour` for the Travel composer, or `--tour --review-updates --intent-needs-tour` for the filtered Channels sheet. These launch arguments exercise the route and presentation without invoking Siri or indexing demo channels.

## Maintainer setup

1. In Xcode select the correct team and verify the proposed com.nrempel.blot bundle identifier is available. Configure the [first Xcode Cloud workflow](https://developer.apple.com/documentation/xcode/configuring-your-first-xcode-cloud-workflow), grant GitHub access to this repository and associate the app record. Use a manual workflow named Blot Tour with the shared Blot scheme, a Test action, one iPhone simulator, Debug, no retries and no distribution. Confirm the initial run returns a test result bundle.
2. Use a dedicated App Store Connect API team key with the minimum role permitted for builds and artifacts. Team keys can reach other apps. Keep the one-time private download in secure storage. Do not reuse distribution credentials. See [Apple API keys](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api).
3. In GitHub create a protected environment named xcode-cloud, limited to main, with required maintainer review. Protect main and review changes to workflows, dependencies and scripts before approving. Add environment secrets ASC_KEY_ID, ASC_ISSUER_ID and ASC_PRIVATE_KEY (raw multiline PEM). Add environment variables XC_WORKFLOW_ID and XC_REF_ID. Use Apple's ciWorkflow resource ID and the scmGitReference ID for main from the connected repository, not its Git SHA. No App Store Connect keys belong in Xcode Cloud build steps.
4. Run `gh workflow run tour.yml --ref main`. Find the matching SHA with `gh run list --workflow tour.yml`, then `gh run watch RUN_ID --exit-status` and `gh run download RUN_ID --dir .tours/review-RUN_ID`. Only synthetic screenshots may be uploaded. Public repository artifacts are visible to signed-in readers. To resume after timeout use `-f run_id=APPLE_RUN_UUID` for the same Git revision. The Apple run ID and GitHub run ID differ.
5. On a trusted Mac you can skip GitHub Actions. Install cryptography in a venv, set the two IDs for Apple authentication and the two workflow variables above, and set ASC_KEY_PATH to the private file outside the repo. Run `python3 scripts/tour.py --sha "$(git rev-parse HEAD)"` on the pushed revision. Add `--run APPLE_RUN_UUID` to recover a run.

Apple bills Xcode Cloud compute against the team's allowance. Avoid duplicate runs. If the expected SHA differs, a result bundle is unavailable or images are missing, inspect the Apple run before retrying. Never publish raw logs, download links, secrets or result bundles.
