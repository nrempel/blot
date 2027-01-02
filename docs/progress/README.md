# Progress evidence fragments

Keep the existing history in [`../progress.md`](../progress.md); do not move or rewrite its entries. For each pull request, add exactly one new file here, named with the current UTC date and a short kebab-case slug: `YYYY-MM-DD-<short-slug>.md`.

Each file contains one evidence section in this format:

```md
## <Evidence title>

### What was verified and where
<Checks performed and the relevant build, test, simulator, or device evidence.>

### Simulator-only vs device
<What was verified on a simulator and what was verified on a physical device.>

### Not verified
<Relevant checks that were not performed or did not pass.>

### Remaining
<Open work, limitations, or follow-up needed.>
```

Keep account data, credentials, private URLs, and personal identifiers out of fragments.
