# Optional iCloud sync

Blot keeps history on the iPhone. Sync is an optional copy of non-secret history in the person’s private CloudKit database, so a second device signed in to the same Apple Account can show the same channels. It is off by default, off in a fresh clone, and Blot runs no server for it.

**Status.** The merge rules, deletion markers, record contents, offline behavior and the on/off flow are covered by portable tests against an in-memory store. The CloudKit transport compiles and is exercised only up to the point where an iCloud account is required. **Live sync between two devices has not been verified.** It needs a paid Apple Developer membership, an iCloud container and two signed-in devices. See [what to verify](#verify-on-devices).

## What the person sees

Open **Settings → iCloud sync** from the sidebar. The screen lists what syncs, what stays on the iPhone and how conflicts behave. **Turn on iCloud sync…** shows the same explanation again and only then asks for confirmation. Dismissing the sheet changes nothing.

What syncs:

- Channel names, icons, pins, archive state and whether a channel uses earlier messages
- Messages: your requests, answers, task notes and source links
- The unsent draft in each channel and saved drafts
- Channel briefs, including decisions and follow-ups

What stays on this iPhone:

- ChatGPT sign-in and every connection credential
- Attached files, pages and browser snapshots
- Device tool results, permissions, checks and reminders
- Work that is still running on this iPhone

How it behaves:

- Off by default. Turning it off keeps everything on this iPhone.
- Deleting a channel, message or brief entry deletes it on your other devices.
- If a draft changed on two devices, the newer one stays in the composer and the other is kept in saved drafts.
- Changes made offline upload the next time Blot is open and online.

Turning sync off offers **Turn off** or **Turn off and delete iCloud copy**. Neither touches history on the iPhone. Deleting the iCloud copy turns sync off on the other devices the next time they sync. Each keeps its own history. With sync on, the **Delete channel** and **Clear channel** confirmations state that the removal also applies to iCloud and other devices.

Sending a message to ChatGPT still transmits the selected content to OpenAI whether sync is on or off. Sync does not change what a model receives.

## Privacy boundaries

- ChatGPT tokens, connection tokens and registrations live in Keychain on each device. They are not part of the workspace model, so a record cannot contain them. Each device signs in to ChatGPT separately, and signing out on one device does not sign out another.
- A record carries only the fields declared in `SyncFields` in [Sync.swift](../Blot/Sync.swift). A portable check fails if a record contains any other key. Adding a field is a privacy decision: update that list, this page and the check together.
- Content is written only to [encrypted CloudKit fields](https://developer.apple.com/documentation/cloudkit/encrypting-user-data) in a custom zone of the private database. The record name, kind, channel identifier, device identifier, timestamp, format number and deletion flag are ordinary fields. Blot does not promise end-to-end encryption. Whether Apple can read the keys depends on the person’s iCloud settings, such as Advanced Data Protection.
- The journal that tracks sync progress stays in Application Support with complete file protection. It holds identifiers, digests and a digest of the iCloud user record name used to notice an account change. It holds no message text.
- Retrieved content stays untrusted after sync. A synced answer is history, not an instruction.

## How merging works

Each channel, message, task answer, brief entry, saved draft and channel draft is one record with a stable identifier. Every local edit is stamped with a clock that never runs backwards and the device identifier. A device uploads a record only if the stored copy is the version it last saw. Otherwise it receives the stored copy and merges first.

| Situation | Result |
| --- | --- |
| The same record edited on two devices | The later edit wins. Equal content is not a conflict. |
| The channel draft edited on two devices | The later text stays in the composer. The other text is added to saved drafts once, on every device. |
| A channel, message or brief entry deleted on one device | A deletion marker replaces the content in iCloud. Deletion always wins, including over a later edit elsewhere. An identifier never returns. |
| A channel deleted while another device added messages to it | The channel and the new messages are removed everywhere. |
| A channel deleted while work runs in it on another device | That device keeps the channel until the work settles, then removes it. |
| A channel archived, with older offline messages arriving later | The messages are kept. The channel stays archived. |
| A channel archived, then a new message sent from another device | The channel returns to recent on every device. |
| Two devices each created a channel with the same name | Both are kept. One gains a number, such as “General 2”. |
| A task is paused, blocked or stopped on the device that ran it | Other devices show it as not finished on another device. They cannot resume it. Only the device that ran it can continue. |
| A task is running | Neither the request nor its task is uploaded until it settles. |
| A conversation moved to another channel | It moves on every device. |
| A repeating follow-up completed on two devices | One next occurrence remains. |
| Sync turned on again after being off | History already on the iPhone does not outrank edits other devices made in the meantime. New edits do. |
| Records are missing from iCloud | Nothing is deleted. Only a deletion marker removes history. |
| The iCloud account changes | Sync turns off. History stays. Turning sync on again is a new decision. |
| iCloud is signed out, offline or full | Sync stays on and waits. Edits keep their original time and upload later. |
| A record was written by a newer version of Blot | Added optional fields are preserved through edits by older builds. A record with a higher format number, or one this build cannot read, is left untouched in iCloud and never overwritten. The screen asks to update Blot. |
| A record would make the workspace unreadable | Only that channel’s changes are set aside. Local history is unchanged and other changes apply. |

Sync is not a lock and not an execution host. It never starts, retries or cancels a request.

## Enable sync in your own build

A fresh clone builds and runs without any of this. Sync needs CloudKit, which requires a paid Apple Developer membership.

1. Set your team and bundle identifier in `Config/Local.xcconfig`, as for any device build. A free Personal Team cannot use iCloud, so leave `BLOT_FREE_TEAM` off.
2. In the Apple Developer account, add the **iCloud** capability with **CloudKit** to the app identifier and create a container. The default name is `iCloud.<your bundle identifier>`. To use a different one, set **BLOT_ICLOUD_CONTAINER**.
3. Add `BLOT_ICLOUD_SYNC = YES` to `Config/Local.xcconfig`. This selects [Blot/Cloud.entitlements](../Blot/Cloud.entitlements), which adds the container to the existing App Group entitlement, and writes the container name into the app’s Info.plist. With `NO`, the app never creates a CloudKit container.
4. Build to a device or simulator signed in to iCloud. Open **Settings → iCloud sync**.

From the command line, the same settings can be passed without editing any file:

```sh
xcodebuild build -project Blot.xcodeproj -scheme Blot \
  BLOT_BUNDLE_ID=org.example.blot BLOT_ICLOUD_SYNC=YES
```

The first upload creates the record type `BlotRecord` in the container’s development environment. Before a TestFlight or App Store build, [deploy the schema to production](https://developer.apple.com/documentation/cloudkit/deploying-an-icloud-container-s-schema) in CloudKit Console. No identifiers, keys or team settings are committed to this repository.

## Current limits

- Sync runs while Blot is open: when it returns to the foreground, a few seconds after a local change, and on **Sync now**. There are no push notifications or background sync yet.
- One workspace per iPhone can sync. If a second ChatGPT account has its own workspace on the same iPhone, sync must be turned off in the first before it can be turned on in the second. All devices with sync on share one synced workspace per Apple Account.
- Attachments, imported pages and browser snapshots do not sync. A synced message shows its text and source links without them.
- Follow-up reminders are scheduled per device. A follow-up that arrives through sync appears in the brief, but no notification is scheduled for it on the receiving device.
- Saved specialists, writing preferences, GitHub selections, return checks and connection bindings stay on the device that made them.
- There is no per-channel “keep only on this iPhone” switch yet.
- Deletion markers are kept indefinitely.

## Verify on devices

Not yet done. With two devices on the same Apple Account and a configured build:

1. Confirm sync is off after install and that no container access happens until it is turned on.
2. Turn it on for one device, then the other. Confirm channels, messages, drafts and briefs appear, and that neither device is signed in to ChatGPT by the other.
3. Edit the same draft on both in Airplane Mode, reconnect and confirm both texts survive.
4. Delete a channel on one device and confirm the confirmation text, removal on the other device and empty records in CloudKit Console.
5. Archive on one device and send from the other.
6. Sign out of iCloud, switch Apple Accounts and fill iCloud storage. Confirm local history remains each time.
7. Turn off with and without deleting the iCloud copy, and inspect the zone in CloudKit Console.
8. Check the screens with VoiceOver and the largest text size.
