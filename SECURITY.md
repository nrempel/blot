# Security policy

Blot handles ChatGPT credentials, connected accounts and private conversations, so security reports are especially welcome.

## Report a vulnerability

Please report vulnerabilities privately through [GitHub Security Advisories](https://github.com/nrempel/blot/security/advisories/new) (**Security → Report a vulnerability** in this repository). Only the maintainers can see the report. Don't open a public issue, discussion or pull request for a vulnerability.

If private reporting isn't available, open an issue titled “Security contact request” with no details, and a maintainer will arrange a private channel.

Include what you can:

- The affected area, such as sign-in, Keychain storage, a connection or the Share extension
- The Blot revision and iOS version
- Steps to reproduce and the impact you observed
- Whether the issue is already public

Use fictional data. Never include real tokens, passwords, account identifiers or private conversations in a report. If a credential was exposed, revoke it first.

## What to expect

A maintainer will acknowledge the report, investigate and keep you updated in the advisory. Fixes land on `main` and are credited in the published advisory unless you prefer to stay anonymous. Please allow time for a fix before disclosing publicly.

## Supported versions

Blot is in early development and has no releases yet. Only the latest `main` is supported.

## Scope

In scope: the iPhone app, the Share extension, the scripts in this repository and the developer tools under `Host/`. Issues in OpenAI, GitHub, Apple or other services belong with those providers. See [privacy and recovery](docs/privacy.md) for how Blot stores and sends data.
