# Blot

**Give it a task. Keep talking.**

Blot is an open-source personal assistant for iPhone, built around channels. Ask about a drop in trial conversions, switch to planning a trip, then come back to the evidence and decide whether to open a pull request. Work stays in the conversation where it started.

## Try the interface

This is an early SwiftUI development build. The UI tour walks through a fictional checkout investigation, expands the evidence and puts a proposed change on hold. No live assistant, account, analytics access or repository changes are involved.

Open [Blot.xcodeproj](Blot.xcodeproj) in Xcode 16 or newer, select the shared **Blot** scheme and an iPhone simulator, then press **Command-U**. Inspect the four named attachments in the test report. To explore manually, add the Debug launch argument `--tour` locally and press **Command-R**.

## Where we’re headed

- One assistant across channels, with a composer and no bottom tab bar.
- Delegate work without choosing machines or preparing repositories.
- Inspect progress, screenshots and changes inline. Approve consequential actions explicitly.
- Sign in with your own eligible ChatGPT plan. Connect services only when a task needs them.
- Use Apple’s native tools and connect to external services through the Model Context Protocol (MCP) from the device.

Read the [product walkthrough](PRODUCT.md) for the first experience we want to ship and the [architecture notes](ARCHITECTURE.md) for how Blot should handle accounts, privacy and interrupted work.

See [screenshot automation](docs/tours.md) for local export and Xcode Cloud. Small pull requests with reproducible tests are welcome. Use fictional data in screenshots and report security issues privately through GitHub when available.

[Apache License 2.0](LICENSE)
