# Living documents in Blot

Status: **first slice in progress.** Built and covered by portable tests: keeping a finished answer as a document, the channel page rows and pushed document page, append-only dated versions, no-change receipts, the **What changed** list, per-section and per-version source links, the person's own edits with held updates, restore, Markdown sharing, local persistence, **Update now** and the on-open routine on the ChatGPT plan. Not built: the inline suggestion beneath an answer, the compact transcript receipt (an update is an ordinary request in the conversation), sidebar attention entries, deterministic local pre-checks, per-section "Couldn't check", PDF export, CloudKit, and the Agents API scheduled route. Not yet verified on a device or with a real ChatGPT account. The model in section 10 is a sketch: documents are stored as `Channel.documents` in the existing JSON archive, not SwiftData. See [progress](progress.md#living-documents-first-slice).

A **living document** is a durable, channel-scoped document — such as a trip plan, a renewal tracker, or a weekly brief — that starts from a useful Blot answer and stays current over time. It captures what people love about Claude Duet's **Make** tab ([duet research](research/duet.md)) while holding Blot's simplicity contract ([design plan](design.md), [simplicity research](research/simplicity.md)): **three places, no new tabs, no nested sheets, no rich-text editor, and never ahead of the truth.**

---

## 1. What a living document is (and is not)

In ordinary chat, a great answer quickly gets buried under follow-up messages. When the user returns a week later to check flight confirmations, contract renewal dates, or customer-facing changes, they have to scroll back or re-ask the same question from scratch.

A living document promotes one answer into a **named, versioned artifact owned by its channel**:

- **Scoped to one channel.** A trip plan belongs to *Travel*; a renewal tracker belongs to *Finance*; a weekly brief belongs to *Studio*. It inherits that channel's role, remembered preferences, and authorized connections — and never leaks into another channel unless explicitly shared (`PRODUCT.md`).
- **Structured into cited sections.** Each section carries its own evidence links and last-verified timestamp, plus an explicit **Couldn't check** line whenever a source was unavailable.
- **Steered in conversation.** To change structure, scope, or tone, the user speaks normally in the channel ("Drop the Kyoto hotel and add a per-day budget") or replies directly to the document. Blot updates the document and records a new revision.
- **Quiet and honest.** When nothing changed on a refresh, Blot leaves a dated receipt ("Checked Fri 9:02 · No changes") and stays silent. When a check fails or has not run recently, the document shows its true age (`Updated 3h ago`) rather than pretending to be fresh.

---

## 2. Comparable products and lessons

Research snapshot: January 1, 2027. Sources are official product docs and verified release notes.

| Product | How it handles living artifacts | What works | What to avoid in Blot |
| --- | --- | --- | --- |
| **Claude Duet — Make tab** ([Claude Help](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet), [Claude Academy](https://academy.claude.com/tutorials/use-claude-duet), [Safety & Security](https://claude.com/resources/articles/claude-duet-safety-privacy-and-security), [duet.md](research/duet.md)) | Bigger jobs (research briefs, financial models, slide decks, dashboards) land as files in a dedicated **Make** bottom tab and can be put on a recurring schedule. | Revisit-able deliverables tied to recurring work; proposing a schedule *after* a first useful output; out-of-model approval cards for consequential actions. | Adding a separate **Make** and **Tasks** bottom tab splits user attention across three thread types; auto-enabled briefs and silent background polling drain shared plan limits. |
| **Notion AI — AI Autofill & Knowledge Hubs** ([Notion Autofill](https://www.notion.com/help/autofill), [Knowledge Hubs Guide](https://www.notion.com/help/guides/ultimate-guide-to-ai-powered-knowledge-hubs-in-notion), [Notion AI FAQs](https://www.notion.com/help/notion-ai-faqs)) | Pages live in a wiki database with verification properties; **Basic Autofill** updates properties from page content on create/update, while **Custom Agent Autofill** runs multi-step workspace/web updates using Notion credits. | Separating cheap local/page-scoped updates from multi-step agent runs with explicit credit disclosure; explicit page verification metadata. | Requiring users to build databases, configure per-property autofill rules, and maintain a block-editor workspace just to keep one brief current. |
| **ChatGPT — Projects & Canvas** ([Projects Help](https://help.openai.com/en/articles/10169521-projects-in-chatgpt), [Projects Learn](https://learn.chatgpt.com/docs/projects), [Model Release Notes](https://help.openai.com/en/articles/9624314-model-release-notes)) | **Projects** group related chats, files, and instructions; **Canvas** offered a side-by-side document/code editor. On May 28, 2026 (GPT-5.5), OpenAI retired Canvas on current models in favor of inline writing/code blocks directly inside chat. | Channel/project-scoped context so instructions and sources carry across updates; keeping document output inline instead of trapping users in a separate editor mode. | Static chat blocks that still drift out of date with no revision history, no per-section freshness, and no automatic change receipts. |
| **Perplexity Pages** ([Launch Blog](https://www.perplexity.ai/hub/blog/perplexity-pages), [Enterprise Sharing](https://www.perplexity.ai/help-center/en/articles/10517443-enterprise-security-hub-settings), [Projects Help](https://www.perplexity.ai/help-center/en/articles/10352961-what-are-projects)) | Turned research queries into formatted, illustrated, shareable web articles with section-level editing and hosted public/org links. Perplexity temporarily retired standalone "Create page" in July 2026 while pivoting toward persistent **Projects**. | Clean section structure with inline source citations; converting an existing research answer into a readable page rather than starting from a blank editor. | Building a hosted publishing platform, public content gallery, or desktop-only creation wizard; mixing public web publishing with private personal assistant work. |

**Synthesis for Blot:** take Duet's *earned after a win* recurring deliverable, Notion's *explicit separation of lightweight vs. metered agent updates*, ChatGPT's *channel-scoped context without a separate editor*, and Perplexity's *answer-to-cited-sections conversion* — while keeping everything inside Blot's existing **Channel page** (`docs/design.md`, D4).

---

## 3. Creation: "Keep this updated"

Living documents are never created from an empty template wizard or a `+ New document` button. They are **earned from an answer the user already likes**, following `PRODUCT.md`'s *From a good answer to an ongoing responsibility* loop:

1. **Inline suggestion (one per answer).** After Blot delivers an answer or assignment result that looks durable (e.g., an itinerary, tracker, checklist, or recurring summary), Blot may offer one compact suggestion beneath the answer: **Keep this updated**. Dismissing it retires the suggestion for that answer.
2. **Always reachable from the answer menu.** Any finished answer's `…` menu includes **Keep this updated**, so the user can promote any answer even when Blot did not suggest it.
3. **One-step confirmation (no wizard).** Tapping **Keep this updated** creates `v1` immediately from the answer's structured sections and citations, names it from the answer's heading (editable inline on the document), and shows one inline confirmation row:
   - **Saved to Travel · Updates when you open Blot** (ChatGPT plan default), with a single secondary action **Schedule** (or **Change** if an optional Agents API key is configured).
4. **No hidden permissions.** Promoting an answer copies only the answer's structure, source citations, and explicit query intent — it never widens connector scopes, enables notifications, or starts background polling without explicit opt-in.

---

## 4. Where it lives (Channel page, per D4)

Per [docs/design.md](design.md#1-information-architecture) (**Principle 1: Three places**), living documents add **zero bottom tabs**, **zero new sidebar sections**, and **zero nested sheets**:

- **Channel page (primary home, D4).** On the pushed channel page (`Role` → `Looking after` → `Remembers` → `Can use` → `Results`), living documents appear at the top of **Results** (pinned ahead of one-off answers, or as a compact **Living documents** subsection inside **Results** only once at least one exists). Empty channels draw nothing.
  - Each row shows: document title, one-line honest status (`Ready · Updated 3h ago`, `Needs you · Calendar access expired`, `Paused · Usage limit`), and an unread dot if a new revision landed since the user last viewed it.
  - Tapping a row pushes the **Living document** view onto the existing `NavigationSplitView` stack (never a modal sheet).
- **Conversation transcript.** The originating answer card shows a subtle one-line link (`Living document · v3 · Updated 3h ago ↗`) that pushes the same document view. When a later refresh produces a meaningful change, Blot posts one compact receipt/update card in the channel transcript pointing to the new revision — never dumping the entire document text into chat again.
- **One attention list (D3).**
  - A blocked refresh that requires user action (expired connector, write/scope consent, ambiguous conflict) enters **Needs you** in the sidebar and counts on the ink drop.
  - A completed refresh with real changes enters **Since you left** in the sidebar (and the channel's attention pill) until opened or cleared with **Mark all seen**.
  - An unchanged refresh ("Checked · No changes") never enters either list and never sends a notification.

**Surface budget compliance (D1):** adds 0 `.sheet` sites, 0 `.alert` sites, 0 `Toggle` sites, and 0 persistent channel settings. Refresh cadence reuses D7's `Routine` model (`schedule`, `what counts as news`, `paused`).

---

## 5. How updates happen (two execution routes)

Blot strictly separates the free **ChatGPT plan** route from optional **Agents API** scheduled execution, matching [ARCHITECTURE.md](../ARCHITECTURE.md#sign-in-and-funding) and [docs/delegation.md](delegation.md#the-chatgpt-plan-boundary-for-unattended-work). There is **never** a silent fallback from one route to the other.

| Route | Trigger | Who pays & where credentials live | What Blot discloses |
| --- | --- | --- | --- |
| **ChatGPT plan (default)** | **Manual** (**Refresh now**) or **On open / foreground** when the user opens the channel or document and the document is older than its staleness threshold (e.g., 6h or daily). | User's eligible ChatGPT plan via Sign in with ChatGPT. Tokens stay in device-local Keychain. Runs only while Blot is active on iPhone (stateless Responses streaming; no `background` field, no hosted MCP). | `"Updates when you open Blot · Using ChatGPT plan"` |
| **Agents API (optional)** | **Scheduled unattended** (e.g., every weekday at 7:00 AM, or every Friday at 9:00 AM) using OpenAI's Agents API (with hosted sandbox/browser when a source requires it). | User's own OpenAI API key, entered once in Settings and stored in device-local Keychain. No bundled key, no Blot server custody. Explicitly opted in per document. | `"Updates Fri 9:00 AM · Using your OpenAI API key"` |

### Update mechanics

1. **Deterministic local pre-check first.** Before spending model tokens, Blot checks cheap local or native sources on-device where supported (e.g., EventKit calendar/reminder changes, public GitHub ETag/commit SHA checks). If all tracked sources are strictly unchanged, Blot records a `CheckReceipt(outcome: .noChanges)` without calling OpenAI.
2. **Scoped evidence refresh.** Blot fetches only the channel's authorized sources (EventKit, Blot-side MCP connectors, or approved web/sandbox reads under the Agents API route), redacts secrets, and bounds payload size per `ARCHITECTURE.md`.
3. **Structured section update.** The model receives the current revision's sections, the channel's role/preferences, and the newly retrieved `ConnectorEvidence`, and returns updated sections with explicit citation IDs and any `unresolvedSources` ("Couldn't check").
4. **No-op vs. new revision.** Blot compares normalized section text and citations locally. If nothing material changed, it stores a `CheckReceipt` (`Checked Fri 9:02 · No changes`) and keeps the existing version number. If anything changed, it appends a new immutable `DocumentRevision` (`vN+1`) and computes section-level diffs.
5. **Failure & limit handling.**
   - Usage limit reached → `Paused · Usage limit reached` + **Manage usage** link (never switches to API key silently, never names an invented reset time).
   - App backgrounded mid-refresh on ChatGPT plan → `Paused · Paused when you left` + **Continue** (reconciled on return; never claims background progress).
   - Connector expired or denied → `Needs you · <Source> access expired` + **Reconnect** or **Keep partial**.
   - Offline / network drop → `Paused · Offline` (previous verified revision remains fully readable with its true age).

---

## 6. Versioning and "What changed" diff view

Trust in a living document depends on answering *"what actually changed since I last looked?"* in under five seconds.

- **Append-only revisions.** Every material change creates an immutable `DocumentRevision` (`version: Int`, `createdAt: Date`, `executionRoute`, `sections`, `receiptID`). Earlier revisions are never overwritten.
- **No-change receipts do not bump the version.** A document checked 14 times with 2 real changes is at `v3`, with a quiet check history under **How this was made** (`Last checked 12m ago · No changes`).
- **Inline "What changed" banner.** When viewing a revision newer than the user's `lastViewedVersion` (or when tapping `v3 · What changed` in the document header), an expandable flat-ink card at the top of the document summarizes the delta:
  - Groups changes by section heading.
  - Shows human-readable item-level changes with explicit prefixes (`Added`, `Changed`, `Removed`) rather than raw unified diff syntax.
  - Links each changed line to the new citation that caused the update.
- **Revision history & restore.** Tapping **Earlier versions** (inside the document's `…` menu) pushes a plain list of revisions (`v3 · Today 9:02 · 2 sections changed`, `v2 · Tue 18:10 · 1 section changed`, `v1 · Mon 14:05 · Created`). Opening an older revision shows it read-only with a single **Restore as v4** action (which appends a new revision rather than deleting history).

*Note on `docs/design.md` section 5:* `docs/design.md` deletes generic "Compare answers / compare saved pages" across arbitrary transcripts because general-purpose diffing is a separate product. Living-document **What changed** is narrowly scoped to consecutive revisions of a single living document, always defaulting to the delta since the user's last view.

---

## 7. Evidence, citations, and honest staleness

### Per-section evidence and citations

- Every `DocumentSection` holds its `body` (plain Markdown subset: paragraphs, bullet lists, compact key-value rows) and an ordered list of `DocumentCitation` entries.
- Each citation records `label` (e.g., `github.com`, `Calendar`, `Delta confirmation PDF`), `url` or local reference, `sourceAccount` (when from a connected account), `retrievedAt`, and `excerpt` (bounded snippet).
- **Visual honesty rule (`docs/design.md`):** a claim without a citation is **never** styled like a cited claim. Cited items display a trailing source link (`inkMeta`, e.g., `github.com ↗` or `Calendar`); uncited synthesis stays plain `inkBody`.
- **Section-level "Couldn't check".** If one source failed while others succeeded, the affected section shows a flat-ink `Couldn't check` row naming the missing source and the reason (e.g., `Couldn't check · Analytics isn't connected`). Missing coverage always appears *above* any next-step action.

### Honest staleness ("Updated 3h ago", never fake-fresh)

- **Always show true age.** The document header displays the five-word status plus the exact age of the last *confirmed* update using `InkWetness.ageLabel` (`Updated just now`, `Updated 3h ago`, `Updated 2d ago`) in `inkMeta` with monospaced digits.
- **Separate "Updated" from "Checked".**
  - `Updated 3h ago` = when the content last changed (or was first verified).
  - `Checked 12m ago · No changes` = when sources were last verified unchanged (shown as a secondary line or inside the status expansion).
- **Never fake-fresh.**
  - A failed, offline, or partial refresh **never** advances `lastVerifiedAt` for unchecked sections and **never** shows "Up to date".
  - While a refresh is running, ink beads move only while confirmation is under 60 seconds old (`InkWetness.dryingTime`); if the connection stalls, beads settle and show the last confirmed age.
  - If a section's citation is older than the document's refresh interval (e.g., a cached file from 4 days ago inside a daily brief), the section displays its own source age (`Source from 4d ago`).

---

## 8. Export and share (Markdown & PDF)

Living documents are meant to be useful outside Blot too, using native Apple frameworks with zero third-party dependencies:

- **Share button in the document toolbar** opens the standard iOS share sheet (`ShareLink` / `UIActivityViewController`) with two formats (chosen via the document's **Share** menu: **Share as Markdown**, **Share as PDF**, plus **Copy Markdown**):
  - **Markdown (`.md`)**: clean GitHub-Flavored Markdown containing the title, channel name, honest freshness header (`Updated: 2027-01-01 09:02 PST (v3)`), each section heading and body, any `Couldn't check` disclosures, and numbered source citations at the bottom of each section. Strips all internal UUIDs, tokens, and private account identifiers.
  - **PDF (`.pdf`)**: rendered on-device via SwiftUI `ImageRenderer` / `PDFKit` using Blot's monochrome ink typography (New York serif title and section headings, San Francisco body, monospaced-digit metadata, hairline rules, and footer citations with page numbers). Always renders in light/print paper-and-ink mode regardless of current Dark Mode setting.
- **No haptic on Copy**, per `docs/design.md#motion-and-haptics`.
- **No "Save to Files" button**, per `docs/design.md` (the system Share sheet already provides Save to Files, AirDrop, Mail, Messages, and Print).

---

## 9. Storage and optional iCloud sync

Per [ARCHITECTURE.md](../ARCHITECTURE.md#continuity-and-privacy):

- **Local-first SwiftData store.** Living documents, revisions, sections, citations, and check receipts are modeled as `@Model` SwiftData entities stored locally on-device with `FileProtectionType.complete` (matching `Blot/Storage.swift`'s `.completeFileProtection` posture).
- **Bridge from `Archive` (`Blot/Storage.swift`).** Today's workspace uses a paged JSON `Archive` (`Blot/Storage.swift`). Living documents can be introduced in their own local SwiftData `ModelContainer` keyed by `channelID: UUID` and `originTurnID: UUID`, avoiding a big-bang migration of `Workspace.swift` while keeping the schema CloudKit-ready from day one.
- **Optional private CloudKit sync.** When the user enables iCloud sync in Settings, the `ModelContainer` uses Apple's private CloudKit database (`ModelConfiguration(..., cloudKitDatabase: .private("iCloud.com.nrempel.blot"))`):
  - **Local-only channels stay local.** Channels marked local-only (`isLocalOnly == true`) are written to a separate local-only `ModelConfiguration` (`cloudKitDatabase: .none`) so they never touch CloudKit.
  - **No secrets in SwiftData.** ChatGPT tokens, optional Agents API keys, and MCP connector OAuth tokens stay strictly in device-local Keychain (`ARCHITECTURE.md`).
  - **Conflict-safe by design.** Because `DocumentRevision` and `CheckReceipt` are append-only (each with a client-generated `UUID` and `createdAt`), two devices syncing delayed edits never silently clobber each other. If two revisions share the same `parentRevisionID`, Blot marks the document **Needs you · Two updates to review** and lets the user keep either or merge in the channel.
  - **Deletion tombstones.** Soft-delete (`deletedAt: Date?`) propagates cleanly across devices before local pruning.
  - **Single execution owner.** Cloud sync is never used as a distributed lock. An active refresh records `activeOwnerDeviceID` and `leaseExpiresAt`; a second device observes the status rather than starting a duplicate run.
  - **Honest privacy disclosure.** Never claim end-to-end encryption from private CloudKit database access alone; disclose that sending a refresh prompt to OpenAI still transmits selected channel context and authorized evidence.

---

## 10. Swift data model sketch

Designed for Swift 6 (`Sendable` value types for portable logic + SwiftData `@Model` classes for persistence) and CloudKit compatibility (all properties have defaults or are optional; all relationships are optional with explicit inverses; no `@Attribute(.unique)` constraints that CloudKit rejects).

```swift
import Foundation
import SwiftData

/// Execution route for updating a living document. Never silently falls back across routes.
enum DocumentExecutionRoute: String, Codable, Sendable {
    /// Runs only while Blot is active on iPhone using Sign in with ChatGPT plan consent.
    case chatGPTPlanOnOpen
    /// Runs on a schedule via OpenAI's Agents API using the user's own Keychain-stored API key.
    case agentsAPIScheduled
}

/// Portable refresh policy; reuses D7's Routine cadence concepts without adding channel settings.
struct DocumentRefreshPolicy: Codable, Equatable, Sendable {
    var route: DocumentExecutionRoute = .chatGPTPlanOnOpen
    /// Refresh automatically when the user opens the channel/document and age exceeds this interval.
    var onOpenMinAgeSeconds: TimeInterval? = 21_600  // 6 hours; nil = manual refresh only
    /// Cron/calendar schedule used only when route == .agentsAPIScheduled.
    var scheduledCadenceDescription: String? = nil
    var nextScheduledAt: Date? = nil
    var isPaused: Bool = false
}

/// Maps directly onto InkStatus (Blot/Ink/InkCore.swift) for the five-word honest status bar.
struct DocumentStatusSnapshot: Codable, Equatable, Sendable {
    var phase: InkStatus.Phase
    var hasEvidence: Bool
    var needsChoice: Bool
    var failed: Bool
    var fact: String
    var lastConfirmedAt: Date?

    var inkStatus: InkStatus {
        InkStatus.resolve(
            phase: phase,
            hasEvidence: hasEvidence,
            needsChoice: needsChoice,
            failed: failed
        )
    }
}

@Model
final class LivingDocument {
    var id: UUID = UUID()
    var channelID: UUID = UUID()
    var originTurnID: UUID? = nil
    var title: String = ""
    var promptIntent: String = ""
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var lastCheckedAt: Date? = nil
    var lastViewedVersion: Int = 1
    var currentVersion: Int = 1
    var isLocalOnly: Bool = false
    var deletedAt: Date? = nil

    // Single-owner execution lease (never used as a CloudKit lock).
    var activeOwnerDeviceID: String? = nil
    var leaseExpiresAt: Date? = nil

    // Encoded portable value types keep CloudKit schema flat and migration-safe.
    var policyData: Data = Data()
    var statusData: Data = Data()

    @Relationship(deleteRule: .cascade, inverse: \DocumentRevision.document)
    var revisions: [DocumentRevision]? = []

    @Relationship(deleteRule: .cascade, inverse: \CheckReceipt.document)
    var receipts: [CheckReceipt]? = []

    init(
        id: UUID = UUID(),
        channelID: UUID,
        originTurnID: UUID? = nil,
        title: String,
        promptIntent: String,
        isLocalOnly: Bool = false
    ) {
        self.id = id
        self.channelID = channelID
        self.originTurnID = originTurnID
        self.title = title
        self.promptIntent = promptIntent
        self.isLocalOnly = isLocalOnly
    }
}

@Model
final class DocumentRevision {
    var id: UUID = UUID()
    var parentRevisionID: UUID? = nil
    var version: Int = 1
    var createdAt: Date = Date()
    var executionRouteRaw: String = DocumentExecutionRoute.chatGPTPlanOnOpen.rawValue
    var summaryOfChanges: String = ""
    var modelUsed: String? = nil
    var receiptID: UUID? = nil

    var document: LivingDocument? = nil

    @Relationship(deleteRule: .cascade, inverse: \DocumentSection.revision)
    var sections: [DocumentSection]? = []

    init(
        id: UUID = UUID(),
        parentRevisionID: UUID? = nil,
        version: Int,
        executionRoute: DocumentExecutionRoute,
        summaryOfChanges: String = "",
        modelUsed: String? = nil
    ) {
        self.id = id
        self.parentRevisionID = parentRevisionID
        self.version = version
        self.executionRouteRaw = executionRoute.rawValue
        self.summaryOfChanges = summaryOfChanges
        self.modelUsed = modelUsed
    }
}

@Model
final class DocumentSection {
    var id: UUID = UUID()
    /// Stable key across revisions (e.g. "flights", "renewals-due") so diffs match accurately.
    var stableKey: String = ""
    var sortOrder: Int = 0
    var heading: String = ""
    var bodyMarkdown: String = ""
    /// Explicit disclosure when a source for this section could not be read; nil when complete.
    var couldntCheckNote: String? = nil
    var verifiedAt: Date? = nil

    var revision: DocumentRevision? = nil

    @Relationship(deleteRule: .cascade, inverse: \DocumentCitation.section)
    var citations: [DocumentCitation]? = []

    init(
        id: UUID = UUID(),
        stableKey: String,
        sortOrder: Int,
        heading: String,
        bodyMarkdown: String,
        couldntCheckNote: String? = nil,
        verifiedAt: Date? = nil
    ) {
        self.id = id
        self.stableKey = stableKey
        self.sortOrder = sortOrder
        self.heading = heading
        self.bodyMarkdown = bodyMarkdown
        self.couldntCheckNote = couldntCheckNote
        self.verifiedAt = verifiedAt
    }
}

@Model
final class DocumentCitation {
    var id: UUID = UUID()
    var label: String = ""
    var urlString: String? = nil
    var sourceAccountName: String? = nil
    var excerpt: String? = nil
    var retrievedAt: Date = Date()

    var section: DocumentSection? = nil

    init(
        id: UUID = UUID(),
        label: String,
        urlString: String? = nil,
        sourceAccountName: String? = nil,
        excerpt: String? = nil,
        retrievedAt: Date = Date()
    ) {
        self.id = id
        self.label = label
        self.urlString = urlString
        self.sourceAccountName = sourceAccountName
        self.excerpt = excerpt
        self.retrievedAt = retrievedAt
    }
}

@Model
final class CheckReceipt {
    enum Outcome: String, Codable, Sendable {
        case changed
        case noChanges
        case partial
        case paused
        case needsUser
        case failed
    }

    var id: UUID = UUID()
    var checkedAt: Date = Date()
    var outcomeRaw: String = Outcome.noChanges.rawValue
    var note: String = ""
    var executionRouteRaw: String = DocumentExecutionRoute.chatGPTPlanOnOpen.rawValue
    var producedVersion: Int? = nil

    var document: LivingDocument? = nil

    init(
        id: UUID = UUID(),
        checkedAt: Date = Date(),
        outcome: Outcome,
        note: String,
        executionRoute: DocumentExecutionRoute,
        producedVersion: Int? = nil
    ) {
        self.id = id
        self.checkedAt = checkedAt
        self.outcomeRaw = outcome.rawValue
        self.note = note
        self.executionRouteRaw = executionRoute.rawValue
        self.producedVersion = producedVersion
    }
}
```

**Portable core separation:** section diffing (`DocumentDiff`), Markdown rendering, status resolution (`DocumentStatusSnapshot`), and freshness formatting (`InkWetness`) live in a pure-Foundation file with no SwiftUI/SwiftData imports so `scripts/test.sh` runs them on Linux CI in under two minutes.

---

## 11. States mapped to Honest Status

Every living document uses the exact five words defined in [docs/design.md](design.md#honest-status) and implemented in `Blot/Ink/InkCore.swift` (`InkStatus`):

| Word (`InkStatus`) | When a living document enters this state | Status line example (word · one fact · age) | Attention list & alert behavior |
| --- | --- | --- | --- |
| **Working** | Active refresh confirmed (on-device ChatGPT plan stream or active Agents API job). Beads move only while `InkWetness` is `.wet` (< 60s). | `Working · Checking 2 of 3 sources · just now` (or `Working · Stopping…` until confirmed) | Neither list; moving ink beads on channel row if confirmed. |
| **Needs you** | A refresh is blocked on something the user must resolve: expired connector grant, missing consent for a new source, or two conflicting CloudKit revisions. | `Needs you · GitHub access expired · 14m ago` | Enters **Needs you** (counted on sidebar ink drop). Active alert if channel Alerts ≥ *When it needs me*. |
| **Paused** | Refresh stopped cleanly without finishing and is resumable: app backgrounded on ChatGPT plan, offline, ChatGPT plan usage limit reached, or user paused the schedule. | `Paused · Paused when you left · 2h ago` or `Paused · Usage limit · Updated 1d ago` | Neither list (unless user-actionable, which moves it to **Needs you**). Previous verified revision stays readable with true age. |
| **Ready** | Latest verified revision is readable with its evidence (including partial refreshes where unchecked sources are named in **Couldn't check** and no user choice is needed). | `Ready · Updated 3h ago` or `Ready · Couldn't check flights · 3h ago` | If `currentVersion > lastViewedVersion`, enters **Since you left**. Passive alert only if channel Alerts = *When something changes*. |
| **Stopped** | User cancelled a refresh before completion, or a refresh failed with no usable output and no recovery action available. Never styled as **Ready**. | `Stopped · Kept v2 · Updated 1d ago` or `Stopped · Couldn't finish · 5m ago` | Enters **Since you left** only when a scheduled run failed silently and the user has not seen it; never alerts as "no changes". |

---

## 12. Accessibility

Living documents must meet every native iOS accessibility bar in `PRODUCT.md`, `AGENTS.md`, and `docs/design.md`:

- **Dynamic Type (up to AX5):** All text uses Blot's system text styles (`inkRole` for document title, `inkTitle` for section headings, `inkBody` for section text, `inkStatus` for the five-word status line, `inkMeta` for ages and source hosts). No fixed row heights, no truncated multi-word badges; source links wrap below their claim at accessibility text sizes.
- **VoiceOver:**
  - Deterministic reading order: Document title → Status word, fact, and age → **What changed** summary (when present) → Section heading (`.isHeader` trait for rotor navigation) → Section body → Source citations (`"Source: github.com, opened in browser"`) → `Couldn't check` callout → Primary action.
  - **Spoken diffs without relying on color or strikethrough:** Each diff row sets an explicit `accessibilityLabel` prefixed with `"Added:"`, `"Changed from <old> to <new>:"`, or `"Removed:"`.
  - Refreshing state announces completion politely via `AccessibilityNotification.Announcement` only when the user is viewing the document.
- **Reduce Motion:** Ink working beads stay still (`InkWorkingIndicator` static fallback); expanding **What changed** or switching revisions cross-fades or snaps without sliding transitions.
- **Reduce Transparency & Increase Contrast:** Toolbar controls and any floating glass affordance use `InkGlass` opaque fallbacks; the 4.5% ink card wash for `What changed` and `Couldn't check` switches to a 1pt primary hairline border under Increase Contrast.
- **Dark Mode & Monochrome:** Strictly paper-and-ink hierarchy (`primary`, `secondary`, 4.5% wash); never uses red/green alone to encode added/removed diff lines (uses `+` / `−` / `~` symbols and explicit labels).
- **Motor & discoverability:** Every action (Refresh, What changed, Share, Earlier versions, Pause/Delete) is at least 44×44 pt and reachable by tap without requiring swipe or long-press gestures.

---

## 13. What NOT to build

To protect Blot's simplicity ([docs/design.md](design.md), [docs/research/simplicity.md](research/simplicity.md)), the following are **explicitly out of scope**:

- **No new bottom tab or home screen** (no Make tab, no Docs tab, no Artifacts hub). Living documents belong to their channel.
- **No slide decks, video generation, audio podcasts, or interactive HTML/JS dashboards.** Blot is a calm text-and-evidence personal assistant, not a presentation or app-builder suite.
- **No WYSIWYG rich-text, block, or slash-command editor.** Users steer living documents in plain English inside the channel ("move hotels above flights") or export Markdown to their favorite editor.
- **No public web publishing, custom domains, or social gallery** (unlike Perplexity Pages). Sharing goes through the iOS share sheet as Markdown or PDF.
- **No multi-user real-time collaboration or inline comment threads.** Blot is a single-person assistant.
- **No template gallery or setup wizard.** Every living document starts from a real answer with one tap on **Keep this updated**.
- **No silent background polling on the ChatGPT plan, and no silent fallback to a paid API key.**

---

## 14. iPhone wireframes

All three wireframes target a standard iPhone portrait width (~393 pt), monochrome ink on paper, one prominent action per screen, and Liquid Glass reserved strictly for system bars and the composer.

### Wireframe 1: Conversation → "Keep this updated"

```text
+---------------------------------------+
| [= 1]   Travel                  (seal)|  <- NavigationSplitView; tap title -> Channel page
+---------------------------------------+
|                                       |
|  You                                  |
|  Build a Lisbon trip plan from my     |
|  calendar and confirmation PDFs.      |
|                                       |
|  Ready · 2 of 2 sources · just now  v |  <- Flat-ink inline evidence card
|  Lisbon trip plan (Oct 12-16)         |
|                                       |
|  Flights                              |
|  Outbound TAP 208, Oct 12 21:15       |
|                         Confirm.pdf / |
|  Hotel                                |
|  Bairro Alto Hotel, check-in 15:00    |
|                            Calendar / |
|                                       |
|  +---------------------------------+  |
|  | [ Keep this updated ]  Dismiss  |  |  <- Single suggestion after answer (one tap)
|  +---------------------------------+  |
|                                       |
|                                       |
| +-----------------------------------+ |
| | +  Message Travel            (->) | |  <- Liquid Glass composer; Send always sends
| +-----------------------------------+ |
+---------------------------------------+
```

### Wireframe 2: Channel page (D4) with Living documents

```text
+---------------------------------------+
| < Travel                              |  <- Pushed from channel title (no modal sheet)
+---------------------------------------+
|                                       |
|  Keep Lisbon travel plans, bookings   |  <- Role (inkRole, New York serif, edited in place)
|  and schedule clashes organized.      |
|  Sent to OpenAI with messages here.   |
|                                       |
|  Looking after                        |
|  Trip check · On open                 |
|  Checked Today 9:02 · No changes      |
|                                       |
|  Results                              |  <- Living documents pinned at top of Results
|  +---------------------------------+  |
|  | Lisbon trip plan             v3 |  |
|  | Ready · Updated 3h ago        > |  |  <- Honest staleness; tap pushes document view
|  +---------------------------------+  |
|  | Renewal tracker              v2 |  |
|  | Needs you · Mail expired      > |  |  <- Same five-word InkStatus
|  +---------------------------------+  |
|  Packing checklist · Oct 9          > |  <- Ordinary one-off saved answer below
|  All results (6)                    > |
|                                       |
|  Remembers                            |
|  Prefer morning flights · Forget      |
|                                       |
|  Can use                              |
|  Calendar (On this iPhone)            |
|                                       |
|  > Channel options                    |  <- Collapsed (4 settings max, per D4)
+---------------------------------------+
```

### Wireframe 3: Living document view + "What changed" & citations

```text
+---------------------------------------+
| < Travel                [Share] [...] |  <- Share (MD/PDF), ... (History, Schedule, Delete)
+---------------------------------------+
|                                       |
|  Lisbon trip plan                     |  <- inkRole (New York serif)
|  Ready · Updated 3h ago               |  <- inkStatus + inkMeta (monospaced digits)
|  Updates when you open Blot           |  <- Honest route disclosure (never fake-fresh)
|                                       |
|  +---------------------------------+  |
|  | What changed in v3            ^ |  |  <- Expandable section-level diff (flat ink)
|  | Flights                         |  |
|  | ~ Gate changed B14 -> B22       |  |  <- Explicit symbol + spoken VO label
|  | + Added airport train note      |  |
|  +---------------------------------+  |
|                                       |
|  Flights                              |  <- inkTitle (.isHeader for VoiceOver rotor)
|  Outbound TAP 208, Oct 12 21:15       |
|  Gate B22 (updated).                  |
|                         Confirm.pdf / |  <- Cited claim -> source link
|  Airport metro runs every 10 min.     |  <- Uncited note -> plain inkBody, no link style
|                                       |
|  Hotel                                |
|  Bairro Alto Hotel, Oct 12-16         |
|                            Calendar / |
|                                       |
|  Couldn't check  Weather forecast.    |  <- Missing source always visible, outranks CTA
|  Web access isn't enabled here.       |
|                                       |
|  +---------------------------------+  |
|  |         [ Refresh now ]         |  |  <- One prominent ink-filled primary action
|  +---------------------------------+  |
+---------------------------------------+
```

---

## 15. Implementation plan (3 PRs)

Scoped to land cleanly after or alongside D4 (`ChannelPage.swift`) and D5 (`WorkStatus.swift` / `InkCore.swift`) without touching frozen files beyond one router case.

### PR 1 — Data model, SwiftData persistence, "Keep this updated" & Channel page display

- **Scope:**
  - Add portable types (`DocumentExecutionRoute`, `DocumentRefreshPolicy`, `DocumentStatusSnapshot`, `DocumentDiff` stub) in `Blot/LivingDocumentCore.swift` (Foundation-only, compiled by `scripts/test.sh`).
  - Add SwiftData `@Model` entities (`LivingDocument`, `DocumentRevision`, `DocumentSection`, `DocumentCitation`, `CheckReceipt`) and local-only `ModelContainer` store in `Blot/LivingDocumentStore.swift`.
  - Add **Keep this updated** to the answer `…` menu and as an optional single post-answer suggestion (max 1 suggestion per answer).
  - Surface living documents at the top of **Results** on `ChannelPage.swift` (pushed view `LivingDocumentView.swift` via `Router`, 0 new `.sheet` sites).
- **Acceptance criteria:**
  - Promoting any answer creates `v1` with its sections and citations in one tap and no modal wizard.
  - Living document survives app relaunch and channel switching; deleting a channel cascades cleanly.
  - Empty channels show no Living documents heading; D1 surface budget does not increase.
- **Tests:**
  - Portable (`Tests/LivingDocumentChecks.swift`): promotion from an answer preserves sections/citations, version starts at 1, `DocumentStatusSnapshot` maps all 7 `InkStatus.Phase` values onto the 5 words, uncited text never emits citation metadata.
  - UI (`BlotUITests/LivingDocumentTests.swift`): tap **Keep this updated** in `--tour` fixture → verify row appears on Channel page → push document view → relaunch and verify persistence.

### PR 2 — On-open refresh (ChatGPT plan), honest staleness, per-section citations & "What changed" diff

- **Scope:**
  - Implement on-open / manual refresh using the existing Sign in with ChatGPT inference path (`Inference.swift`), with deterministic local pre-checks before spending plan requests.
  - Implement section-level diffing (`DocumentDiff.compute(from:to:)`) in `Blot/LivingDocumentCore.swift` and the expandable **What changed** card + **Earlier versions** pushed list in `LivingDocumentView.swift`.
  - Wire honest staleness (`Updated 3h ago`, `Checked 12m ago · No changes`), `Couldn't check` section callouts, and attention-list routing (`Needs you` vs. `Since you left`) in `Attention.swift`.
  - Pause cleanly on backgrounding, offline, or ChatGPT usage limit without advancing `updatedAt`.
- **Acceptance criteria:**
  - Unchanged refresh writes a `CheckReceipt(.noChanges)`, does **not** bump `currentVersion`, and produces zero alerts and zero **Since you left** entries.
  - Material change bumps `currentVersion`, populates **What changed** with `Added` / `Changed` / `Removed` lines, and adds one **Since you left** entry.
  - Failed/offline/limit refresh preserves prior revision and its true age; never claims "Up to date".
  - VoiceOver reads title, status, age, diff prefixes, and section headings in order; passes Dynamic Type AX5, Reduce Motion, and Increase Contrast checks.
- **Tests:**
  - Portable (`Tests/LivingDocumentChecks.swift`): no-op refresh keeps version and records receipt; added/changed/removed section diffing; failed refresh preserves prior `updatedAt`; expired connector routes to `.needsYou` while partial without choice routes to `.ready` with `couldntCheckNote`.
  - UI (`BlotUITests/LivingDocumentTests.swift`): fixture refresh showing `What changed in v2`, `Couldn't check` visibility above primary action, and Restore earlier version appending `v3`.

### PR 3 — Export/share (Markdown & PDF), optional iCloud sync readiness & optional Agents API scheduled hook

- **Scope:**
  - Add pure-Foundation Markdown exporter (`LivingDocumentExporter.markdown(for:)`) and on-device SwiftUI/PDFKit print-styled PDF renderer (`LivingDocumentPDFRenderer`), wired to the system Share sheet (**Share as Markdown**, **Share as PDF**, **Copy Markdown** without haptic).
  - Add optional private CloudKit `ModelConfiguration` toggle (respecting `isLocalOnly` per channel, soft-delete tombstones, and two-revision conflict detection → `Needs you · Two updates to review`).
  - Add capability-gated **Schedule** hook for the optional user-owned OpenAI Agents API key (when configured in Keychain per `ARCHITECTURE.md` / `docs/delegation.md`), strictly never falling back from the ChatGPT plan.
- **Acceptance criteria:**
  - Exported Markdown and PDF include title, honest `Updated` timestamp, sections, citations, and `Couldn't check` notes — and zero internal IDs or credentials.
  - PDF renders in light ink-on-paper styling even when the device is in Dark Mode.
  - Local-only channels never write to the CloudKit-backed configuration; concurrent revisions surface a `Needs you` conflict instead of silent data loss.
  - Without an Agents API key, **Schedule** explains the requirement clearly and offers **Remind me to refresh** (local notification) instead of a dead control.
- **Tests:**
  - Portable (`Tests/LivingDocumentChecks.swift`): Markdown export formatting & secret/ID redaction, CloudKit conflict detection on shared `parentRevisionID`, route isolation (ChatGPT plan never falls back to Agents API key).
  - UI (`BlotUITests/LivingDocumentTests.swift`): Share menu exposes Markdown/PDF/Copy; PDF generation succeeds on simulator (`PDFDocument` page count ≥ 1); local-only channel disclosure.

---

## 16. References

- Blot product & architecture: [PRODUCT.md](../PRODUCT.md), [ARCHITECTURE.md](../ARCHITECTURE.md), [docs/design.md](design.md), [docs/delegation.md](delegation.md), [docs/providers.md](providers.md), [docs/research/duet.md](research/duet.md), [docs/research/simplicity.md](research/simplicity.md).
- Claude Duet (Anthropic): [Get started with Claude Duet](https://support.claude.com/en/articles/17631495-get-started-with-claude-duet), [Use Claude Duet (Claude Academy)](https://academy.claude.com/tutorials/use-claude-duet), [Claude Duet Safety, Privacy, and Security](https://claude.com/resources/articles/claude-duet-safety-privacy-and-security).
- Notion AI: [Notion AI autofill for databases](https://www.notion.com/help/autofill), [AI-powered knowledge hubs in Notion](https://www.notion.com/help/guides/ultimate-guide-to-ai-powered-knowledge-hubs-in-notion), [Notion AI FAQs](https://www.notion.com/help/notion-ai-faqs).
- ChatGPT Projects & Canvas (OpenAI): [Projects in ChatGPT](https://help.openai.com/en/articles/10169521-projects-in-chatgpt), [Projects and chats (ChatGPT Learn)](https://learn.chatgpt.com/docs/projects), [Model Release Notes (GPT-5.5 Canvas retirement)](https://help.openai.com/en/articles/9624314-model-release-notes).
- Perplexity Pages: [Introducing Perplexity Pages](https://www.perplexity.ai/hub/blog/perplexity-pages), [Enterprise Security Hub Settings (Pages sharing)](https://www.perplexity.ai/help-center/en/articles/10517443-enterprise-security-hub-settings), [What are Projects?](https://www.perplexity.ai/help-center/en/articles/10352961-what-are-projects).
- Apple frameworks & HIG: [Syncing SwiftData across devices](https://developer.apple.com/documentation/swiftdata/syncing-model-data-across-a-persons-devices), [NavigationSplitView](https://developer.apple.com/documentation/swiftui/navigationsplitview), [HIG: Modality](https://developer.apple.com/design/human-interface-guidelines/modality), [HIG: Materials (Liquid Glass)](https://developer.apple.com/design/human-interface-guidelines/materials), [HIG: Typography](https://developer.apple.com/design/human-interface-guidelines/typography).
