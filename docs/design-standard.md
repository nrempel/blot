# Blot design standard

**Can I ask, leave and come back knowing what happened and what needs me?** Review a change against the [plan](design.md), then run the [screen checklist](design-checklist.md). These are targets, not a claim that every build passes. Numbers are Blot decisions unless attributed to Apple. Evidence links lead to dated sources.

## Reduce the surface

**Show, don't explain.** Prefer defaults, suggestions and direct manipulation over forms and descriptive text. Features appear where and when they're useful.

1. **One invitation.** Signed out: ink companion, “What’s on your *mind?*”, **Continue with ChatGPT**. No other controls. After consent and sign-in, open General with the composer and at most three working starters. A starter fills, never sends. Hide them on drafting; retire after the first finished answer. [First launch](design.md#first-launch) · [Onboarding](research/design-research-2027-01-02.md#entry-and-navigation)
2. **Three places.** Conversation first. Sidebar for attention, channels, search and Settings. Tap the title for the channel page. Push persistent destinations; one temporary sheet for one task, never sheet on sheet. Back restores the draft and reading position. No tabs, setup hub or gesture-only actions. [Plan](design.md) · [Navigation](research/design-research-2027-01-02.md#entry-and-navigation)
3. **One prominent action.** One command? Show it directly. At most **five** first-level commands **plus one** named group or More; one submenu level, at most five children. Count disabled commands, not separators. Frequent first, destructive last and separate. Long user data belongs in searchable lists. Stricter screen budgets win; never raise [CI ceilings](../Tests/Project.py). [Menus and choice](research/design-research-2027-01-02.md#choice-and-disclosure)
4. **Send means send.** Blot by default; name a different recipient on screen and on the key. Keep Send for a draft during work. Only an empty composer may offer Stop instead. One accessory row: target before account notice, attachments, suggestion or plan; dictation replaces it. **+** starts with Photo, File, Link or source, Earlier answer; draft tools under More. [Channel](design.md#in-a-channel) · [Correction](research/design-research-2027-01-02.md#agency-and-recovery)

## Make work legible

5. **Answer first.** Ordinary answers are text. One expandable card per assignment groups workers. Show the finding and any missing coverage before disclosure; put sources, observed steps and versions inside. Never style a guess as evidence. [Status](design.md#honest-status) · [Agency](research/design-research-2027-01-02.md#agency-and-recovery)
6. **One label, one fact, age.** Use [InkStatus](../Blot/Ink/InkCore.swift): **Working** (confirmed), **Needs you** (one actionable question), **Paused** (resumable), **Ready** (usable result with evidence), **Stopped** (ended without a full result). “Working · Stopping…” until confirmed. At 60 seconds without confirmation, still the ink and show last known age; unknown is not running. Distinguish phone from hosted work. [Freshness](research/design-research-2027-01-02.md#work-and-interruptions)
7. **One queue.** Needs you: oldest unresolved first, counted until resolved, never future plans. Since you left: newest unseen results and changes, not progress. One offscreen pill jumps to the item. Default to quiet; opt in per channel. No repeated alert for one event or private text on a locked screen. [Return](design.md#on-returning) · [Interruptions](research/design-research-2027-01-02.md#work-and-interruptions)
8. **Three layers of consent.** At use, say why, **what is sent, to whom, who pays** and for how long. Disclose technical detail separately, never cost or risk. Request the minimum OS access in context. Before a write, review exact account, destination, payload and effect inline; offer a specific verb, Edit and Decline. Recheck scope, invalidate edited approvals, leave a receipt. If outcome is unknown, verify before retrying. [Product](../PRODUCT.md) · [Consent](research/design-research-2027-01-02.md#agency-and-recovery)
9. **No invisible handoff.** Chat uses explicit ChatGPT plan consent. Optional hosted computers, browsers and scheduled jobs use the user’s separately billed OpenAI API key, device Keychain only. Never switch payer or account on failure. Name limits on control before allowing a site; disconnecting is not stopping. [Provider contract](../ARCHITECTURE.md) · [AI guidance](research/design-research-2027-01-02.md#agency-and-recovery)

## Sound like a calm assistant

10. **Lead with the fact.** Sentence case, familiar nouns, specific verbs. Empty: what belongs here and how to start. Failure: what didn’t happen, what survived, one next step. No blame, internal terms, mascot jokes or claims of continuous monitoring. [Writing and tone](research/design-research-2027-01-02.md#writing)

| Situation | Do | Don’t |
| --- | --- | --- |
| Partial result | “Checked two calendars. The third needs access.” | “All clear!” |
| Known failure | “Couldn’t send. Your draft is saved. Try again.” | “Request failed.” |
| Unknown outcome | “Can’t confirm it was sent. Check Sent first.” | “Send again” |
| Permission | “Allow for this task” | “OK” |
| Timing | “Checks when you open Blot.” | “Always watching.” |

## Draw with ink

11. **Space by relationship.** Prefer system margins and list insets. For custom layouts start at 4 pt between label and fact, 8 between controls, 16 around a group, 24 between sections. Expand for text. Give controls 44 × 44 pt hit areas, no overlap. [Layout](research/design-research-2027-01-02.md#ink-and-access)
12. **Scale, don’t shrink.** [Ink tokens](../Blot/Ink/InkTokens.swift): serif Large Title semibold once for the opening; serif Title 2 for roles. System Headline for titles, Body for answers, medium Subheadline for status, Footnote with monospaced digits for metadata. Stack and wrap at accessibility sizes. VoiceOver reads subject, status, age, action; no focus theft during streaming. [Access](research/design-research-2027-01-02.md#ink-and-access)
13. **Paper below, glass above.** Semantic primary and secondary ink, 4.5% wash for cards and user messages, red for destructive actions. Pair symbols with words; target 4.5:1 text contrast in both appearances. Keep system bars native. Regular glass only over scrolling content for composer, pill or jump control; one container per edge, three custom shapes total. Never clear, nested or on content. Opaque fallback under Reduce Transparency. [Visual language](design.md#liquid-glass) · [Materials](research/design-research-2027-01-02.md#ink-and-access)
14. **Motion confirms a change.** Interruptible 0.15–0.35 s transitions, no token animation or idle loops. Only one working indicator moving at rest; still equivalent with Reduce Motion. Light impact for acceptance or companion tap, medium for confirmed stop, success for recorded decision, warning for a visible transition to Needs you. Once, always with visible feedback; nothing else. [Motion and haptics](design.md#motion-and-haptics) · [Feedback](research/design-research-2027-01-02.md#ink-and-access)
