# Local browser worker

Experimental developer check for one part of [remote delegation](../PRODUCT.md#give-a-worker-its-own-computer). This command-line host runs on user-owned compute. It has no listener, iPhone pairing, AI connection or billing integration. It cannot take control of a browser, sign in, or run general instructions.

A local operator approves a single public URL by passing it to `submit`. The client fetches up to 2 MB of UTF-8 HTML over HTTPS before starting the job. It accepts only the exact pages in `jobs.PAGES`, refuses redirects and sends no account credentials. Chromium reads a snapshot in a detached container. It has no network, login, JavaScript, downloads, service workers or access to other jobs’ files through a shared volume. The result includes the page title, visible text up to 8,000 characters, truncation status, source URL and times. Content loaded by scripts or additional requests is absent. Treat every result as untrusted evidence.

## Try it

Use Python 3.11+ and a local rootless Docker Engine on Linux with memory, PID and CPU limits available. Build the browser on a trusted host. No OpenAI credential is needed.

```sh
docker build -t blot-browser:dev Host/browser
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

Use `stop` with the same ID to request cancellation. A finished result wins if the job already exited. Use `release` with the ID once the job exits to remove its container and source snapshot. The file `~/.blot-jobs/<id>/evidence.json` retains the local result. Deleting that directory also removes the reservation that prevents ID reuse. If the daemon is unreachable, inspect the same ID after reconnecting. A missing status is never a reason to start a replacement automatically.

## Review a finished result on iPhone

After `status` reports `finished`, copy `~/.blot-jobs/<id>/evidence.json` to a location you can open in Files. In Blot, choose **+ → Attach text or snapshot** and select the file. The app checks the result format, supports only the public pages listed in this host and labels the content as unverified. The transfer is manual. No pairing, network connection to the phone or automatic send occurs.

To check interoperability without an iPhone, run the following command from the repository root with the job ID from the example above.

```sh
scripts/test.sh --snapshot="$HOME/.blot-jobs/$job/evidence.json"
```

## Limits

Use only on a single-owner development machine. This is process and container isolation with a shared host kernel. Playwright uses its default Chromium launch configuration. A production execution service needs a hardened sandbox, authenticated pairing, scoped grants, recovery after host loss, expiry, automatic cleanup and independent security review. Keep Docker control confined to the local operator. Never expose the Docker socket or this CLI to a model or public endpoint.
