# Local browser worker

Experimental developer check for one part of [remote delegation](../PRODUCT.md#give-a-worker-its-own-computer). This command-line host runs on user-owned compute. The CLI has no listener. A separate integration test and private iPhone simulator launcher use localhost. A Debug iPhone can request up to two separately approved jobs through an experimental private HTTPS listener. There is no AI connection or billing integration. A paired person can optionally scroll one static copy. The browser cannot sign in, follow links or run general instructions.

A local operator approves a single public URL by passing it to `submit`. The client fetches up to 2 MB of UTF-8 HTML over HTTPS before starting the job. It accepts the fixed pages in `jobs.PAGES` and direct English Wikipedia article URLs. It refuses redirects and sends no account credentials. Chromium reads a snapshot in a detached container. It has no network, login, JavaScript, downloads, service workers or access to other jobs’ files through a shared volume. The result includes the page title, visible text up to 8,000 characters, truncation status, source URL and times. Chromium also captures its first 1280 × 900 viewport as a timestamped PNG. It omits images larger than 128 KiB. Older text-only results remain readable. Content loaded by scripts or additional requests is absent. The image shows the offline rendering, which can differ substantially from the live site. Treat every result as untrusted evidence.

## Try it

Use Python 3.11+ and a local rootless Docker Engine on Linux with memory, PID and CPU limits available. Build the browser on a trusted host. No OpenAI credential is needed.

```sh
docker build -t blot-browser:dev -t blot-browser:inspect Host/browser
python3 Host/test_jobs.py
python3 Host/live.py
```

The live check reads IANA and Python.org, starts two independent submit processes, waits for those clients to exit, inspects the actual container configuration, checks duplicate submissions and collects both results. It releases the containers and reads each receipt again. The offline checks in `scripts/test.sh` never run Docker or visit a website.

For one job, keep the printed ID. You can close the terminal after submission and query it from a later session on the same host.

```sh
job=$(python3 -c 'import uuid; print(uuid.uuid4())')
echo "$job"
python3 Host/jobs.py submit "$job" https://www.python.org/
python3 Host/jobs.py status "$job"
```

Use `stop` with the same ID to request cancellation. A finished result wins if the job already exited. After release, stop returns the saved receipt. Repeating submit checks the existing job and cannot confirm an uncertain start from a downloaded page alone. Use `release` with the ID once the job exits to remove its container and source snapshot. The file `~/.blot-jobs/<id>/evidence.json` retains the local result. Deleting that directory also removes the reservation that prevents ID reuse. If the daemon is unreachable, inspect the same ID after reconnecting. A missing status is never a reason to start a replacement automatically.

## Run a bounded job on your Mac

This separate host experiment is not connected to the iOS app. On an awake Mac or a Linux VM only you control, with local Docker and the Chromium image built above, save a reviewed list such as this to `steps.json`:

```json
[
  {"kind":"read","stepId":"iana","url":"https://www.iana.org/help/example-domains"},
  {"kind":"read","stepId":"python","url":"https://www.python.org/"}
]
```

```sh
job=$(python3 -c 'import uuid; print(uuid.uuid4())')
python3 Host/bounded_jobs.py submit "$job" steps.json
python3 Host/bounded_jobs.py run
python3 Host/bounded_jobs.py events "$job" --after 0
```

Keep the Mac and runner available; closing the phone app or losing the phone connection does not stop the runner. After a host process restart, run the same `run` command again to reconcile the original job. Save the job ID and pass the last event cursor to `events --after` on return. Reusing the ID with the same specification just returns the job; changing it is rejected. Use `stop "$job"` with the same CLI to cancel. If the Docker daemon is unavailable, cancellation remains pending until the runner can check and stop the container. State, evidence and the ID reservation stay under `~/.blot-bounded-jobs/<job-id>/`. The runner removes completed containers, not the retained local files. Deleting that folder removes its duplicate protection. The deadline defaults to one day; `submit --deadline` accepts an earlier Unix timestamp in seconds.

Only jobs staged locally with `submit --pairable` can use `pair "$job" --host HOST --cert FILE --key FILE` instead of `run`. Pairing prints a short-lived one-time `blot-pair-v1` invitation in the private terminal. The listener is HTTPS on port 8443 and defaults to loopback. To reach it from another device, explicitly select the Mac's RFC1918 or private tailnet IPv4 address with `--address` and use a trusted, matching TLS certificate. Do not expose it via public proxies or port forwarding. A successful `POST /v1/pair` with the eight-digit code grants an in-memory, job-scoped bearer and a separate approval secret until the job deadline or listener shutdown. After restarting the listener, pair again; old credentials cannot authorize requests.

- Poll `GET /v1/bounded-jobs/<job-id>/events?after=<cursor>` with the paired bearer. This returns events after the cursor, the latest cursor and job status.
- An optional `write` step accepts only action `save-note`, a filename like `review.json` inside the job's `notes/` directory and a payload like `{"text":"Reviewed note"}`. It pauses with the exact preview. The paired client must show the preview and obtain explicit approval before using its approval secret to sign the job ID, approval ID and preview hash (`issue_approval_token`). Send the token as `approvalToken` with a UUID `requestId` to `POST /v1/bounded-jobs/<job-id>/resume`. The runner rechecks and consumes the approval before writing. A consumed approval is rejected even with the same resume ID; check the event cursor to recover a lost confirmation. An uncertain write stays blocked for manual verification. There is no general shell, file or external write adapter.
- A `model_call` step accepts a `prompt` string and defaults to `"runOn":"phone"`. The host records a pending request and pauses with `phone_unreachable` until the paired phone handles it; the future client should deduplicate model invocations by the pending request ID. Return `modelResponse` with that `requestId` and bounded `text` through the same resume endpoint, using a separate outer UUID for idempotent delivery. Never send iPhone ChatGPT credentials to the host. The paired interface rejects credential fields. Returned text and public page evidence are untrusted and cannot add steps.
- Use the paired bearer with `DELETE /v1/bounded-jobs/<job-id>` to request cancellation.

### Optional host-owned ChatGPT sign-in

A locally reviewed model step can opt into `"runOn":"host"`. This requires a separate Sign in with ChatGPT registration for the user's Mac or Linux VM, a local model adapter, and separate permission to use the ChatGPT plan in the background. No iPhone grant is copied, and the runner never silently switches the account that pays for a model step.

1. Run `python3 Host/bounded_jobs.py prepare-host` on the execution host. It displays the host name and assigns a persistent `ext_agent_host_id`. The local SIWC integration must use that ID and the documented OpenAI registration flow, obtain the issued `client_id`, validate the account and plan grant, and then call `Host/host_signin.py`'s `record_host_signin` on the same host. That hook is not a token import feature. Do not paste credentials, copy the phone's session or put credentials in a command, job, environment variable or backup. The owner-only `host_auth.json` stays under the private host root, outside browser mounts and the pairing API.
2. Run `python3 Host/bounded_jobs.py consent-background` after signing in. It explains ChatGPT plan use while the iPhone is offline and requires typing the host's exact name. The consent record identifies that host, its ID, the affirmative choice and its time. This is separate from signing in and required by [Sign in with ChatGPT Terms §3.1](https://openai.com/policies/sign-in-with-chatgpt-terms/).
3. A trusted local integration can supply a bounded model callback to `run(..., host_model=...)`. Use only this host's validated plan grant; report a confirmed authentication rejection with `SignInRejected`. Missing, expired or revoked sign-in, missing consent, or an absent adapter pauses the job with a specific reason. An unknown host-model outcome is not retried automatically. A paired phone can still explicitly answer the pending request without sharing its grant. There is no developer-funded fallback.
4. Use `disable-background` to withdraw the local permission or `forget-host-signin` to remove this host's stored grant. OpenAI's [Self-hosted VMs guide](https://developers.openai.com/siwc/token-sharing-open-source/self-hosted-vms) describes a protected transfer from the computer that ran OAuth when a VM cannot run the browser itself; it notes that host-specific usage attribution and per-host revocation are not yet available for transferred sessions. Blot does not implement that transfer. Local disable or removal does not revoke issuer sessions.

This foundation implements the storage, consent and execution boundary, not a built-in browser OAuth flow, refresh integration, or live OpenAI model adapter. Those remain to be connected and verified on both Mac and Linux; the stock CLI will pause a host-model step rather than pretend it ran.

## Review a finished result on iPhone

After `status` reports `finished`, copy `~/.blot-jobs/<id>/evidence.json` to a location you can open in Files. In Blot, choose **+ → Attach from Files** and select the file. The app checks the result format, checks the source against the same public page rules as the host and labels the content as unverified. Tap **Later** to keep the page for review or **Attach** to include it in the draft. Tap the saved image to inspect it at full size. The image stays with the local evidence. Only text and source details enter the model request. The transfer is manual. No pairing, network connection to the phone or automatic send occurs.

To check interoperability without an iPhone, run the following command from the repository root with the job ID from the example above.

```sh
scripts/test.sh --snapshot="$HOME/.blot-jobs/$job/evidence.json"
```

## Pair a Debug iPhone over private HTTPS

This is a developer experiment for your own computer. The public page list, read-only container and manual review are the same as above. A local HTTPS test covered pairing and job recovery. An actual phone on a private Tailscale network remains unverified. Production iPhone builds omit these controls.

Use a running private tailnet, MagicDNS, rootless Docker with the image above, Python 3.11+ and a private Xcode Debug install. Restrict your tailnet policy to the testing devices on TCP 8443. Never use a public proxy, Funnel, port forwarding or a shared terminal. The listener binds only to the running node’s Tailscale IPv4 address. It uses the exact machine name from Tailscale and a trusted TLS certificate. No external Blot service is involved.

1. Read [Tailscale HTTPS setup](https://tailscale.com/kb/1153/enabling-https) first. Issuing a certificate makes the full node name public in certificate transparency logs. Use a non-sensitive name. If you already have a current matching certificate and private key, install them privately at the paths below. Otherwise, after deciding to publish the name, use the [certificate command](https://tailscale.com/docs/reference/tailscale-cli) on the host. Substitute your actual node name. Keep the key private and renew the certificate before expiry.

   ```sh
   umask 077
   mkdir -p ~/.blot-jobs
   node=computer.example.ts.net
   tailscale cert --cert-file "$HOME/.blot-jobs/$node.crt" --key-file "$HOME/.blot-jobs/$node.key" "$node"
   ```

2. From the project root, run `python3 Host/private_phone.py --page https://www.iana.org/help/example-domains`. Keep that terminal open. The code expires in ten minutes, after five failed attempts or on first successful use. The code and grant are secrets. Never share them in a message or screenshot.
3. Run the Debug app with the Xcode launch argument `--verify-private-browser`. Open the intended channel. Choose **Connect private browser** and enter the exact computer name and code on your terminal. Verify both the destination and page. Choose the recovery option below before tapping **Read on my computer**. Blot saves the job ID before attempting submission. A connection alone starts no browser.
4. To return without another code, turn on **Reconnect after closing** before starting the read. Blot can keep eight active status keys. If the phone can’t save a key, nothing starts. Retry after a job finishes or turn off reconnection to proceed without saving a key. Leave the listener running. Switch to a different channel after acceptance. Terminate Blot and reopen it with the same launch argument before the displayed expiration. Blot checks the saved job ID and retrieves the page in the original channel while leaving your current draft open. Look for the globe beside the original channel. For active, unmuted channels, you can also open the finished read from **Needs you**. If a copy of the same page is saved for comparison, the row summarizes whether the captured text or title differs. Closing the review leaves it available until you attach, keep or discard the result. Previously saved keys still require opening that channel. The saved credential only permits a status read. **Forget saved access** removes that option while the restored read is pending. For stop access after relaunch, use the computer or a new invitation once the listener closes.
5. For the manual path, leave reconnection off. The detached container can finish without the app. For a fresh invitation, close the listener and run `python3 Host/private_phone.py --resume JOB_ID` with the same ID. Launch again with the same argument. In the original channel, choose **Reconnect private browser**. Check the job ID and enter the new code. The new invitation allows status and stop only. Verify the saved preview survives closing the host. Confirm the draft stays unchanged until attachment and no message sends automatically.
6. End access with Control-C. Use the CLI above to check, stop or release the container. Closing the listener does not stop a running container. If the host has no record after a lost acknowledgment, inspect the original ID locally before doing anything else. Blot cannot resolve a lost reservation on another computer.

### Scan an invitation

On a supported Debug iPhone, you can skip typing the computer name and code. The optional terminal renderer uses [qrcode](https://pypi.org/project/qrcode/). From the project root, with the private host configured above, use an isolated Python environment.

```sh
python3 -m venv ~/.blot-qr
~/.blot-qr/bin/python -m pip install qrcode==8.2
~/.blot-qr/bin/python Host/private_phone.py --qr --page https://www.iana.org/help/example-domains
```

Choose **Connect private browser → Scan invitation**, allow camera access and tap the highlighted QR code for your job. Verify the computer name and job ID against your terminal before choosing **Connect**. Scanning alone makes no request. Review the page as usual. You can also add `--qr` to a `--resume` command. The phone checks the saved computer and job before sending a reconnect code.

Treat the QR code like the one-time code it contains. Keep the terminal private and out of recordings. Use manual entry if the camera is unavailable or the terminal can’t display the symbol. A UTF-8 terminal with a line width of 80 columns works for the supported host names.

### Cancel a missing submission

A phone can save its job ID and lose connectivity before the host receives anything. Check the ID and page under **Reconnect private browser**. Use the original machine, user, storage and Docker daemon. If any of these changed or records were deleted, investigate first. A missing file cannot establish what a different computer did.

Try `python3 Host/jobs.py status JOB_ID` first. If a job exists, use its normal stop or recovery path. If you’ve confirmed there is no job directory, cancel the unused ID explicitly. Copy the exact URL from Blot in place of the example and quote it.

```sh
python3 Host/jobs.py cancel-missing JOB_ID 'https://www.iana.org/help/example-domains'
python3 Host/private_phone.py --resume JOB_ID
```

The first command refuses an existing directory, a matching Docker label or container name, or an unavailable Docker daemon. It reserves the unused ID with a stopped receipt. A delayed submission cannot start that ID afterward. Use the new invitation in the original channel to retrieve the receipt. A mismatched URL will prevent recovery. No replacement browser starts. Keep the stopped receipt on the host.

### Choose a screen

Build both image tags above. In the private Debug setup, explicitly allow inspection on the host.

```sh
python3 Host/private_phone.py --allow-inspection --wikipedia
```

Pair, choose an article and turn on **Choose a screen** before reading. This option only works for immediate reads. Chromium applies a narrow reading layout and pauses on the saved HTML for up to four minutes. Tap the image to enlarge it or read the nearby text. Use **Up** and **Down** for up to 60 overlapping steps. **Hand back this screen** resumes text extraction and keeps that image with the result. **Stop browser** ends the job. A timeout or an oversized image interrupts inspection without attaching anything. If the pause ends with Blot open and access still valid, Blot checks the same job shortly after expiry. This is a status read only. The time on the phone can disable the controls, but only the host can confirm that the job ended. If the computer is unreachable, reconnect to that job.

If the connection drops during handback, look for **Browser handback unconfirmed** in **Needs you**. Blot hides the old controls and saves the job before sending the command. Check status on the same job. If the computer confirms it’s still paused, you can choose to hand back again with a current control grant. Reopening Blot never sends the command again.

If disconnected, check the original job. For a new listener use `python3 Host/private_phone.py --allow-inspection --resume JOB_ID` and pair again before the pause expires. A saved read key can display the last screen but cannot move it. Each command names a screen revision. An old command cannot move a newer screen.

Chromium has no network access. Styles, images and scripts from other requests are absent. The short excerpt can include text from a paragraph that extends beyond the image. In **Review page**, **Page text** starts at the beginning and includes up to 8,000 characters. Choose **Excerpt** to preview up to 480 characters near the screen you handed back. This works only when Blot can match the returned image, time and scroll position to your handback. An empty excerpt or a different capture leaves only **Page text** available. Page comparisons use the original snapshot.

Review your selection before attaching. Only sending the message shares the selected text and source details with OpenAI. The image stays out of the request. Choosing the excerpt removes the other page text from the phone’s pending review. Your computer retains the original result.

### Schedule one public read

In the private Debug setup above, allow the paired phone to pick a time within 24 hours.

```sh
python3 Host/private_phone.py --allow-later --page https://www.iana.org/help/example-domains
```

Pair in the intended channel. Open the job, turn on **Read later**, choose a time and tap **Schedule one read**. Check the date on the receipt. Each invitation covers one page, once. The computer fetches the page at the chosen time, even if the phone closes. Keep the original terminal open and computer awake. No ChatGPT request runs on that computer. Use the same flag with `--wikipedia` to choose an article on the phone.

If this channel has a saved comparison copy for the same page, **Keep matching reads quiet** can skip the **Needs you** row for this one read. The phone checks the title and extracted text locally. Images and linked resources are outside the comparison. A newer matching capture stays accessible from the channel and its globe button. Changes, incomplete copies and inconclusive timestamps still get a review row unless you muted results. This choice never schedules another read.

To retrieve the result without another code, add `--allow-return` alongside `--allow-later`. On the phone, enable **Reconnect after closing** for that scheduled read. Check the displayed deadline. Return to Blot before one hour past the chosen time. The computer accepts the saved read key only for that job. Pairing and browser controls still expire after ten minutes. The listener occupies port 8443 until the last approved window ends, even if the phone forgets its key. Use `python3 Host/jobs.py stop JOB_ID` on the computer to cancel while the port is in use.

By default all access expires after ten minutes. If the read is later, leave the scheduling terminal open. Once it says **Access closed**, run `python3 Host/private_phone.py --resume JOB_ID` in a second terminal to check or stop that job. Pair with the new code in the original channel. For local cancellation use `python3 Host/jobs.py stop JOB_ID`. Control-C in the original terminal cancels jobs still waiting. A job that already started may continue. Check its ID to confirm.

If the host misses the time by more than one minute, the next check records a missed read. Once Blot retrieves a missed or unavailable result, open **Channels → Needs you** to find the original page. Opening the channel leaves the notice in place until you dismiss it or approve a new job. If you requested a stop in Blot, a confirmed interruption clears the pending stop. An unexpected interruption stays in Needs you for review.

When Blot is open and has access, it checks the same job promptly and then spaces checks up to 15 seconds apart. A confirmed future schedule waits until the due time before using this polling window. Checks cover just over two minutes of waiting, then stop. Use **Check status** for a slower read. Returning to the app can also check an existing job with a valid grant.

During automatic status checks, **Reconnecting…** means Blot is trying to read the same job after a temporary network or host failure. Blot retries after one and three seconds while access is valid. For a scheduled read, early connection failures leave both retries available once the read is due. If the early retries fail and access lasts beyond the due time, Blot waits until then to check again while the app stays active. You can also choose **Check now**. This never repeats a start, stop, scroll or handback. If the connection stays down, check the original job once the computer is reachable.

After the computer confirms a schedule, open **Channels → Scheduled reads**. The next read appears first. Tap its domain and local time to return to the original channel. A due time alone cannot confirm that the browser started. If the status goes stale, look in **Needs you**. Checking the list never contacts the computer.

Open **Channels → Working** to see the page domain and confirmation time while the host reports a running browser. Tap to return to the original channel. A scheduled or accepted job alone does not count as running. A lost stop confirmation appears in Needs you immediately. An unconfirmed start or stale status appears after 90 seconds. A confirmed schedule has the same grace period after its due time. The timer only changes the local display. Open the original channel and check the same job. If the grant expired, reconnect with a new code for that ID. The last confirmation time records when Blot received a status, which may differ from when the computer fetched the page.

Reopening a listener never starts a replacement or reactivates a schedule after the original process dies. A pending receipt is the last confirmed reservation. A lost response during dispatch can leave the result unknown. Inspect the same job before authorizing any new work.

### Return to the question behind a read

Write a plain question in the channel before reviewing a private browser invitation. Turn on **Save question with this read** to move it into Saved Drafts when you start or schedule the read. Your computer receives the page address. The question stays on the phone. You can write something else immediately.

When the page arrives, review the source and choose **Attach to saved question**. Blot sets aside your current plain draft, restores the question and attaches the page locally. Check the composer before sending. **Attach** in the toolbar uses the current composer instead. Opening or deleting the saved question separately removes the shortcut. A stopped or missed read leaves the question in Saved Drafts.

If the computer confirms a missed, interrupted or unavailable read, tap **Reopen saved question** under the notice. Review the question, then open it as a draft. **Save draft and open** keeps any current plain draft in Saved Drafts. This clears the notice without starting another read. With an attachment or worker reply open, finish that draft first. Dismissing the notice alone leaves the saved question in place.

If you kept an earlier copy of this page and the captures differ, choose **Ask about changes** to pair the comparison with the saved question. Choose **General comparison** to leave your question in Saved Drafts. Review the attachment and prepare the draft before sending.

### Close the terminal before a scheduled read

For a read that survives closing the pairing terminal, use a new invitation on your private computer.

```sh
python3 Host/private_phone.py --independent --page https://www.iana.org/help/example-domains
```

Keep the job ID. On the paired Debug iPhone, choose **Read later**, review the address and time and tap **Schedule independent read**. Wait for confirmation. A separate local process now waits for just that page and time. **Control-C closes the listener and leaves the read scheduled.** To cancel use `python3 Host/jobs.py stop JOB_ID`. Check the returned status. A request already underway may finish.

Keep the computer awake, signed in and connected, with Docker running. This mode installs no service. Restarting the computer or logging out can end the waiting process. Recovery requires an explicit action on the computer. Check the job after the scheduled time. A check more than a minute late marks an unclaimed read missed.

After launch the independent process checks the same container for up to two minutes and saves the validated result in `~/.blot-jobs/JOB_ID/evidence.json`. No phone or listener needs to be open. The process never retries the page fetch.

After a successful independent read, the waiting process checks the saved receipt and the exact container ID from launch. It then removes the exited browser and raw HTML. The job directory keeps the approved address, schedule and evidence for reconnection. A finished receipt confirms the read only. If collection times out, Docker becomes unavailable or cleanup is interrupted, check the original job and container. Use `python3 Host/jobs.py release JOB_ID` for a remaining exited browser once you have confirmed its identity. Ordinary immediate and terminal-dependent reads still need manual release.

For automatic recovery after the ten-minute pairing window, use both options when you create the invitation.

```sh
python3 Host/private_phone.py --independent --allow-return --page https://www.iana.org/help/example-domains
```

Choose **Read later** and **Reconnect after closing** before scheduling. You can close Blot and return in any channel until one hour past the chosen time. The phone can check only that job with its saved key. Pairing and control still close after ten minutes. Leave the pairing terminal open for automatic recovery or use the background option below.

Closing the terminal before handoff normally ends access but leaves the approved read running. Ordinary scheduled reads with `--allow-later` still depend on the original terminal.

### Leave results available after closing the terminal

To finish setup from your phone, choose automatic handoff when creating the invitation.

```sh
python3 Host/private_phone.py --independent --allow-return --keep-after-pairing --page https://www.iana.org/help/example-domains
```

Leave the terminal open for the ten-minute pairing window. On the phone choose **Read later** and **Reconnect after closing** and confirm the schedule. You can now leave the app. Once pairing expires the terminal command exits and a temporary listener keeps read-only access for each confirmed read with reconnection enabled. An unused second invitation or a read without reconnection stays out. Control-C before expiry cancels the handoff and leaves confirmed independent reads scheduled. If the handoff fails, check the original job before trying [read-only recovery](#reopen-a-read-only-window).

To close pairing early instead, omit `--keep-after-pairing`. With `--independent --allow-return`, wait for the phone to confirm each scheduled read with **Reconnect after closing** enabled. In the original private terminal, type `keep` and press Return. Wait for **Pairing closed** before closing the terminal. You can now quit Blot, return later and check the result without a new code or another trip to your computer.

Typing `keep` ends pairing and phone controls immediately, even within the first ten minutes. With two invitations, both must be scheduled with recovery before this manual handoff. If either is missing, the original listener stays open.

Both modes use a separate process that accepts only status reads on the same private port. Each job keeps its original deadline. No service is installed. Keep the computer awake and logged in. After a restart, check the original schedule and reopen access manually if needed.

Open the job in Blot to refresh its controls. **Read-only access** means you can still collect results, and stopping the work requires the computer. If Stop reaches the background listener during handoff, Blot reports the refusal. A lost reply stays **Stop unconfirmed** until the job ends. Check that same ID on the computer. Blot won’t repeat the stop.

To end background access early for one job, use the exact command printed after handoff.

```sh
python3 Host/private_phone.py --end-return JOB_ID
```

This removes the saved verifier for that job. Its phone key can no longer retrieve the result from the background listener. The listener exits when all its windows expire or close. Ending access preserves the read and its evidence. To cancel the work itself, use `python3 Host/jobs.py stop JOB_ID`. Neither command issues a new invitation. If the original pairing terminal is still open, close it with Control-C to end its grants.

### Reopen a read-only window

If you closed the pairing terminal, you can reconnect without a new code when the computer offered `--independent --allow-return` and the phone chose **Reconnect after closing** for the scheduled read. On the same computer, use the original job ID before the displayed deadline.

```sh
python3 Host/private_phone.py --restore-return JOB_ID
```

Reopen Blot with the private browser option. Check the result in the original channel. For two jobs, supply `--restore-return` twice with different IDs. Each retains its own expiration. Control-C ends access for both. This listener accepts only status requests for the specified jobs. It cannot offer a pairing code, start a read, restart a paused schedule or accept control commands.

For these opted-in independent reads the computer stores a verifier in the job’s private `return.json` alongside the existing schedule. It contains a digest bound to the original host and reservation. The phone keeps the random status key in Keychain. To prevent reopening this window, close the listener and remove just that job’s `return.json`. Keep the job directory and receipts to prevent reuse.

If the window expired, the phone forgot its key or the computer has no matching record, close the listener and use `python3 Host/private_phone.py --resume JOB_ID` for a fresh invitation. Reconnect in the original channel. A fresh invitation does not restore the earlier key.

### Recover a scheduled read after restarting the computer

Run `python3 Host/jobs.py status JOB_ID` on the original computer. For independent reads confirmed with this version, `waiter-stopped` means the waiting process ended before the read started. Blot shows **Scheduled read paused** when you check status with a valid connection. A fresh pairing with `--resume` only checks the job.

If you still want that read and its time is in the future, check the original URL and time against the channel. Replace the placeholders below with the same job ID, exact URL and integer `scheduledFor` from status.

```sh
python3 Host/jobs.py restore-wait JOB_ID 'ORIGINAL_URL' --at SCHEDULED_FOR
```

Keep the computer awake with Docker running. Check status again for `scheduled`. If a worker already holds the job, the command leaves it alone. It cannot change the destination or time, revive a stopped job, or retry a claimed read. A failed command alone cannot tell you whether another process is waiting. Check the same ID again. Use `stop` to cancel an unwanted read.

### Review two pages in separate channels

On the same private host, invite two channels at once.

```sh
python3 Host/private_phone.py --page https://www.iana.org/help/example-domains --page https://www.python.org/
```

The terminal prints a different job ID and one-time code per page. Use the first code in one channel, review the address and start the read. Switch channels and repeat with the second code. Each job has a separate grant, container and draft. The listener processes requests for different jobs concurrently. A slow fetch in one channel leaves the other free to pair, start or stop. Operations for the same job run one at a time. The listener accepts up to six simultaneous connections and refuses extras. Each detached browser can finish after the app closes. A code does not authorize access to the other page. Five failed pairings across the listener close pairing for both jobs.

To reconnect after closing the listener, pass `--resume FIRST_ID --resume SECOND_ID` with both saved IDs. Use the matching fresh codes in their original channels. You can also resume one ID on its own. Check both source addresses before attaching the pages in either order. No attachment sends a message.

### Choose one article on the phone

Use `python3 Host/private_phone.py --wikipedia` instead of specifying a page. This grants the paired phone a choice of one English Wikipedia article. Enter a title like **Design thinking** or a direct link like `https://en.wikipedia.org/wiki/Design_thinking`. For a question containing direct article links separated by whitespace, **From this draft** offers up to four distinct addresses. An exact article link shared from Safari can also appear here. Tap one to fill the field. Review the resulting address. **Choose article** stays local. **Read on my computer** sends the URL. The host binds the job to that address before fetching. A fresh invitation is required to choose another article. Use `--resume` with the same job ID for recovery.

If the draft already has a shared link matching the returned page, review the copy and choose **Replace link**. This keeps your question and substitutes the captured page and source for the link. Other attachments, addresses with query parameters and different pages do not qualify. Nothing goes to ChatGPT until you send the draft.

For an exact approval on the computer, pass the full article address to `--page` or the CLI's `submit` command. Both sides accept a single title of up to 160 ASCII characters starting with a letter or digit. Spaces in typed titles become underscores. Supported punctuation includes periods, commas, parentheses, apostrophes, hyphens and underscores. No namespaces, query strings, fragments, percent escapes or path separators. A missing, oversized or redirected page may fail. The timestamp and text refer to a snapshot and the article can change.

For an optional QR round trip, run `scripts/test.sh` first, install `numpy` and `zxing-cpp` in the QR environment above and run `~/.blot-qr/bin/python Host/test_private_phone.py --qr`. This reconstructs pixels from the terminal characters, decodes them independently and checks the resulting invitation against the Swift client and local HTTPS listener. The regular suite tests the invitation without an encoder or camera.

Run `python3 Host/test_private_phone.py` on Linux with OpenSSL 3 for offline HTTPS checks. Build the Swift checks with `scripts/test.sh` and add `--live` to the Python command for a two-channel recovery check and a separate English Wikipedia article. For the paired check, two approved pages start concurrently. The first Python listener process exits and a new process serves the saved jobs with fresh codes. The test compares Docker container IDs before and after recovery. The Docker daemon stays running. Python handles HTTPS with a temporary test certificate. Separate Swift processes use the real response bytes to reserve the job, recover its result and attach the saved page offline. Tests use an ephemeral certificate and localhost port 8443. They never issue a public certificate, configure Tailscale or connect to an iPhone.

## Delegate from a private iPhone simulator

This experimental route needs a private Mac with Xcode 26+, Python 3.11+, an iPhone simulator and a **local** Docker engine with the browser image above. The Docker host must support the specified resource limits and read-only mount from your home directory. Do not use a remote Docker context or proxy localhost. The Swift transport runs in the simulator build and portable checks only. The Mac walkthrough still needs verification.

1. From the repository root run `python3 Host/simulator.py --page https://www.iana.org/help/example-domains`. Leave that terminal open. The launcher uses a separate **Blot Browser** simulator. Keep the printed job ID. A fresh grant expires after ten minutes.
2. Enter a draft in any channel. Choose **Read a page on your Mac** and check the channel and URL. Nothing is fetched before you tap **Read on my Mac**. No ChatGPT login is needed. Close the sheet or switch channels during the read.
3. Keep Blot active and switch channels. Blot checks the approved ID automatically, starting immediately and spacing checks up to 15 seconds apart. Each pass stops after the [polling window](#schedule-one-public-read), a terminal result, exhausted retries or leaving the foreground. Return to the original channel for the result. If the host cannot confirm the start, choose **Check status** using the same ID. **Stop browser** asks the host to stop a running container. A completed page wins a late stop. Blot saves the stop request before contacting the host. An unconfirmed stop stays visible after relaunch. Automatic checks only read status, so they cannot repeat the stop.
4. To check after quitting Blot, end the launcher with Control-C, then run `python3 Host/simulator.py --resume JOB_ID` using the original ID. Leave another channel selected at launch. Confirm that the original channel gains a page review without moving your selection or changing either draft. This grant can only check or stop the existing job. Do not launch a replacement to resolve an uncertain start.
5. Open **Review page**. Verify the URL, capture time and excerpt. Attach only after review. Check your original draft, then release the exited container using `python3 Host/jobs.py release JOB_ID`. The host retains the receipt.

The launcher hands a single-use file containing a short-lived bearer credential to the dedicated simulator’s temporary directory with owner-only permissions. Blot removes it before use. Closing the launcher removes any unread handoff and closes the listener. The grant covers one job and page, stays out of the workspace and expires independently of the browser. Never forward this port or use this developer flow on shared machines. The simulator and host retain the reviewed page. No result goes to OpenAI until you choose to send it.

## Test Swift recovery on the same machine

Run the same offline checks as portable CI from the repository root. Build the Swift test client first so the transport tests exercise recovery across process restarts.

```sh
scripts/test.sh
python3 Host/test_private_phone.py
python3 Host/test_loopback.py
python3 Host/test_simulator.py
```

For a longer recovery test, run `BLOT_SLOW_READ=1 python3 Host/test_loopback.py Transport.test_two_channels`. One controlled job stays open for about a minute after a temporary outage while the other returns immediately. Both must finish without another submission.

The loopback tests cover lost start and stop responses. If the job finished, one review for the original job should replace the warning after relaunch.

The following live checks require the browser image above and read the IANA example domains page. The paired check also reads Python.org.

```sh
python3 Host/live_client.py
python3 Host/live_client.py --stop
python3 Host/live_client.py --pair
```

The test opens a temporary HTTP listener on 127.0.0.1. Each session grants access to one job ID and one exact URL. A private pipe supplies the random bearer value to the Swift process. Keep this test on a trusted single-user machine with localhost excluded from proxies. Never forward this port.

The first process saves a receipt in a temporary channel before submission. After that process and listener exit, a new Swift process uses a fresh grant to check the same job. The normal run requests a late stop and checks that the finished evidence survives. The archive records the last confirmed step and its local timestamp. When the result arrives, only the validated page fields are saved for review. A different reply cannot replace the saved preview. After the second listener closes, a third process receives only the job ID and attaches the saved page to the original draft offline. The command-line test exercises acceptance programmatically. The device app has a local page review sheet. The simulator test uses only localhost. The early stop run accepts either a confirmed interruption or a completed result if the browser finished first. Neither command sends a message. Successful runs release their containers. If a check fails, use the printed ID with the CLI above to inspect and clean up the job.

The paired check reserves two jobs in separate channels of the same Swift workspace and submits them concurrently. A second Swift process automatically follows both saved IDs at once with fresh grants after the first client exits. The test releases both browsers and attaches the pages in reverse order without a listener. It reports actual container overlap and how many finished after client exit. Fast completion or serialized Docker startup can prevent overlap even when both requests were sent concurrently. Check those measurements before claiming concurrent execution.

The host allows 90 seconds for Docker launch. If launch times out, check status with the same ID. A container in `created` has no confirmed running browser. Blot never starts it automatically. Inspect the container locally before deciding how to recover.

The loopback suite also simulates a server losing the submission acknowledgment, a mismatched address, a host outage and a running sibling finishing later. With the Swift executable built, the test tries to submit again, verifies that only one submission reached the listener, recovers the result with a new grant and attaches it offline. This test uses a temporary archive and a synthetic page without Docker or outside network access.

## Limits

Use only on a single-owner development machine. This is process and container isolation with a shared host kernel. Playwright uses its default Chromium launch configuration. A production execution service needs a hardened sandbox, authenticated pairing, scoped grants, recovery after host loss, expiry, automatic cleanup and independent security review. Keep Docker control confined to the local operator. Never expose the Docker socket or this CLI to a model or public endpoint.
