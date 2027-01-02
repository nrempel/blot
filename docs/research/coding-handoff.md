# Handing a repository task to a coding agent

Status: research plus a gated prototype. The prototype is off in every build and has only been run against stubbed HTTP. Checked 2027-01-01 against the official pages linked below. It follows [triggers, skills and coding hand-off](triggers-skills-coding.md).

## Question

Can Blot give a repository task to a coding agent the person already uses, without a Blot server, a developer-funded key or a pasted secret, and then show the status and resulting pull request?

## Findings

| Path | Documented | Authorization | Who pays | Without a Blot server |
| --- | --- | --- | --- | --- |
| Copilot cloud agent, [agent tasks REST API](https://docs.github.com/en/rest/agent-tasks/agent-tasks) | Yes. Public preview, “subject to change”. Start, list and read a task. | A user token only: GitHub App user access token, OAuth app token or personal access token. Fine-grained permission “Agent tasks” (read and write to start, read to follow). Installation tokens are not supported. | The person’s or their organization’s Copilot plan. The start endpoint is documented as “only available to users with a Copilot Business or Copilot Enterprise subscription”. The agent also uses GitHub Actions compute and Copilot’s usage allowance, see [Copilot billing](https://docs.github.com/en/copilot/reference/copilot-billing/request-based-billing-legacy/github-copilot-premium-requests). | Yes. The phone calls `api.github.com` directly. |
| Copilot cloud agent, [issue assignment](https://docs.github.com/en/copilot/how-tos/use-copilot-agents/cloud-agent/use-cloud-agent-via-the-api) | Yes. Assign an issue to `copilot-swe-agent` over REST or GraphQL. | A user token. The fine-grained token needs metadata read plus actions, contents, issues and pull requests read and write. | The person’s Copilot plan, as above. | Yes, but it first creates or changes a visible issue, and the status comes from issue and pull request events rather than a task record. |
| OpenAI Codex cloud tasks | The [Codex cloud page](https://developers.openai.com/codex/cloud) documents starting tasks from OpenAI’s own surfaces. No public endpoint for another app to start one was found. | A ChatGPT sign-in inside OpenAI’s surfaces. Sign in with ChatGPT for open source excludes background execution and hosted sandboxes, see the [preview limitations](https://developers.openai.com/siwc/token-sharing-open-source/preview-limitations). | The ChatGPT plan, inside OpenAI’s surfaces only. | Not possible through a documented interface. |
| OpenAI [Agents API](https://developers.openai.com/api/docs/guides/agents-api/overview) | Yes. | The person’s own OpenAI API key. | The person’s API project, at API and container rates. Not the ChatGPT plan. | Possible, but it is the separately gated hosted computer in [delegation](../delegation.md), not a hand-off to an agent the person already uses. |
| Claude Code cloud sessions | No third-party start interface found in the earlier research. Not rechecked here. | A claude.ai sign-in in Anthropic’s surfaces. | The Claude plan. | No documented path. |

### Chosen path

The agent tasks API. It starts a task with one `POST /agents/repos/{owner}/{repo}/tasks`, returns a task ID and page, reports one of eight states, and names the pull request as an artifact. It needs one narrow permission and creates nothing visible until the agent opens its pull request. Issue assignment stays a fallback for plans the start endpoint excludes. It needs broader write permissions and changes an issue first.

### What still blocks real use

- **No registration.** GitHub’s [device flow](https://docs.github.com/en/apps/oauth-apps/building-oauth-apps/authorizing-oauth-apps#device-flow) needs a client ID and no client secret, so a public client is possible. Blot has no GitHub App or OAuth registration, and a fork would supply its own through build configuration. Blot never asks for a pasted token.
- **No write connection.** Nothing in the app implements `WriteAuthorizer` with a Keychain-stored grant. Until one exists, the entry point never appears.
- **Preview API.** Request and response shapes were read from the reference, not observed.

## What was built

A third adapter on the existing [write approval](../providers.md#github-writes) path, plus read-only follow-up.

1. **Entry.** The channel page shows **Hand off to coding agent** only when the channel follows a repository and the build’s write connection includes the hand-off and names an account for it. The GitHub write connection in a fork build does not include it, so only the Debug demo shows it. The repository comes from the channel. There is no picker.
2. **Compose.** One screen pushed from the channel page, not another sheet, with the fixed destination, repository and account, an editable branch (default `main`) and the task text. **Review** saves a pending decision. Nothing is sent.
3. **Approve.** The inline card shows To, Repository, Branch, Account, the exact Task and the effect, including who is billed. **Hand off** approves that revision once. Blot saves, asks for access again for that account and repository, saves again, then sends one request with `prompt`, `base_ref` and `create_pull_request: true`.
4. **Result.** Only `201` with a task page inside the approved repository counts as sent. A timeout or server error is “not confirmed” and is never retried. The check lists the repository’s recent tasks and matches prompt and branch, using GitHub’s clock and never the phone’s. Exactly one match is the result. None, or more than one, stays “not confirmed” with a link to the repository’s tasks.
5. **Follow.** While the card is on screen Blot reads the task every 45 seconds, or on **Check now**. Each time Blot comes to the foreground it also looks once at every unfinished hand-off, up to ten, in channels that are not archived. Access is requested again for every read.

| GitHub state | Blot status |
| --- | --- |
| `queued`, `in_progress` | Working |
| `waiting_for_user` | Needs you |
| `idle`, unknown state, task missing, check failed, access lost | Paused |
| `completed` with a confirmed pull request link | Ready |
| `completed` without one | Needs you |
| `failed`, `timed_out`, `cancelled` | Stopped |

A task names its pull request by numeric ID. Blot finds the link by listing pull requests from the task’s own branch and matching that ID. A link outside the approved repository is discarded. Ready and Stopped are final and are not asked about again.

Everything the service returns is treated as data. Branch names from a task are validated before use, links are checked against the approved repository, and no returned text is shown as an instruction or sent to a model. The token exists only in a `WriteLease` in memory and is never saved, logged or described.

## Limits of the prototype

- Nothing runs while Blot is closed. Status changes are seen when Blot next comes forward or the card is on screen.
- Reconciliation after a timeout matches prompt and branch, not the creator. An identical task started by someone else in the same minutes would be accepted as the answer.
- The branch is typed, not read from GitHub. A wrong name is refused by GitHub and shown as not sent. Reading the default branch, with typed input as the fallback, is planned once a GitHub connection exists.
- No model proposes a hand-off. Only the person starts one.
- Follow-up replies to the agent, stopping a task and choosing a model or custom agent are not built.

## Verified and unverified

Verified with `scripts/test.sh` against stubbed HTTP: the exact request, single send, stale and repeated approval, access lost before sending and before a check, access for another repository, every state mapping, one look per unfinished hand-off on foreground and none for settled, unsent or unconfirmed ones, failure never Ready, pull request evidence only from the approved repository, unconfirmed then found without a second `POST`, refusals, the capability gate and the credential staying out of the saved workspace.

Unverified: any real GitHub request or response, the preview API’s actual shapes and limits, plan and organization policy refusals, a real authorization and Keychain grant, revocation, and whether `create_pull_request` always yields a pull request artifact.
