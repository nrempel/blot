# Test Blot without an account

The [fake Responses server](../scripts/fake-responses.py) uses only the Python standard library. It listens on `127.0.0.1` and serves model discovery and Responses HTTP/SSE streams. The JSON [scenarios](../Tests/scenarios) define deterministic replies, tool calls, delays, disconnects and errors. Model and response routes accept only the fixed fixture bearer `blot-test-server-token`, not real credentials.

## Run on a Simulator

From the repository root on a Mac with Xcode 26+, an installed iOS 26+ iPhone Simulator runtime and Python 3.10+, run:

```sh
scripts/e2e.sh
```

The runner starts the server on an unused loopback port, prefers a booted iPhone Simulator and stops the server on exit. The eight UI tests cover streamed answers, a device clock tool round trip, concurrent workers, steering one worker, keeping a draft after cancellation and relaunch, usage-limit pause and recovery, revocation, and reviewing an interrupted reply before retrying.

The test summary is printed in the terminal, the result bundle is saved to `.build/e2e.xcresult`, and screenshots are exported to `.build/e2e-screenshots/`. Both outputs are replaced on the next run. The [Fake Responses E2E workflow](../.github/workflows/e2e.yml) runs the same script on manual dispatch only and uploads the screenshots; it needs no secrets.

## Try a scenario manually

Start the server from the repository root:

```sh
python3 scripts/fake-responses.py --port 0 --scenarios-dir Tests/scenarios
```

In Xcode's Debug Run scheme, launch Blot in the Simulator with `--fake-responses http://127.0.0.1:PORT[/s/<scenario>]`. Replace `PORT` with the port printed by the server; the bracketed path is optional. For example, append `/s/clock-tool` and send **Check the clock**. Stop the server with Control-C when you're done.

This flag is compiled out of Release. Debug test mode connects without signing in, uses only the fixed fixture bearer and never sends real tokens. The conversation and settings display a **Test server** badge.

These runs exercise the app against fixtures. They do not verify real plan access or replace [real-account sign-in verification on a physical iPhone](verify-sign-in.md).
