# Historical workspace archives

| Fixture | Encoder revision |
| --- | --- |
| `testflight-pr80` | `57393a6f5668992e1c6872e91a87d89ecf64c206` (PR #80, pre-D1 TestFlight baseline) |
| `d1` | `1c700a6b84ae57a94047eebe84d0e53a07dbf0a7` (D1) |

The TestFlight fixture is pinned to the PR #80 merge, not to a verified source
revision for build `202701020127`.

Each directory contains a format-2 index and its referenced history page, written by
`Archive.save` in a detached worktree at the listed revision and pretty-printed
without changing values. The fictional Finance and Design channels use the
`--brief-tour` scenario and the Morning routine from `RoutineTriggerChecks`.
D1 also has a fictional Microsoft 365 channel binding and read receipt. There
are no real user records or tokens. Settings and connection data here are only
the metadata stored in the workspace, not separate preference or credential stores.

Keep these fixtures frozen. The portable checks open them with the strict
archive loader, without recovery. A new required Codable field on a record
present in these archives fails the check if the old record omits the field;
a Swift property initializer alone does not supply a default to synthesized
decoding. Use optional storage with a safe fallback, or an explicit decoding
default, for a new field. Add a golden from a deployed revision when it
introduces persisted record types not represented here.
