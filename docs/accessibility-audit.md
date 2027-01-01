# Accessibility Audit

Accessibility audit of Blot (`main` at `0c7df51`) on iPhone 17 Simulator (iOS 26.5, Xcode 26.6) using XCUITest `performAccessibilityAudit(for: .all)`, visual inspection at default and Accessibility XXXL (`AX5`) Dynamic Type sizes, Light/Dark appearances, Increase Contrast (`simctl ui increase_contrast`), Reduce Transparency (`EnhancedBackgroundContrastEnabled`), and static code review of VoiceOver semantics and Reduce Motion handling.

> **Fictional tour fixtures only:** Every screenshot below was captured using Blot's synthetic tour launch arguments (`--tour`, `--dark-tour`, `--stream-tour`, `--plan-limit-tour`, `--source-tour`, `--review-updates`, `--intent-needs-tour`) or the signed-out launch state. None of these captures represent real agent activity or live provider responses.

## Surface & Dimension Summary

| Surface / Dimension | Result | Notes |
| --- | --- | --- |
| **Conversation (collapsed & expanded)** | Fixed (local) + Deferred items | Decorative `ChannelSeal` text and chevrons hidden; `Assignment` wash responds to Increase Contrast; AX5 composer placeholder truncation deferred to D1–D9. |
| **Sidebar / Channels** | Fixed (local) + Deferred items | Redundant selected `checkmark` and decorative `chevron.right` hidden; `FICTIONAL TOUR` badge clipping/contrast and AX5 search bar overlap deferred. |
| **Needs you** | Mostly Pass + Deferred AX5 | Filter toggle, combined attention labels, and 44pt shortcut buttons pass; AX5 search bar overlays bottom content. |
| **Composer & Stop** | Fixed (local) + Deferred AX5 | `WritingSurface` gains Reduce Transparency & Increase Contrast border; sub-44pt inline composer actions raised to 44pt; `Stop` button (`44×44`) passes; AX5 placeholder truncation deferred. |
| **Worker threads** | Fixed (local) + Deferred contrast | Unlabeled 14×14 `ProgressView` spinner hidden (resolves hit-area failure); sub-44pt account switch raised to 44pt; secondary status text contrast deferred. |
| **Settings / Channel details & Connections** | Fixed (local) + Deferred AX5 | Spinner in `Sources` hidden; `Connections and context` menu labels pass; AX5 placeholder truncation and `Sources` form clipping deferred. |
| **Sign-in & Plan limit** | Fixed (local) + Deferred cap | `Resume requests…` / `Check access…` raised from 18pt to 44pt height; `PlanNotice` `.dynamicTypeSize(...accessibility1)` cap and system alert Dynamic Type warnings deferred. |
| **Dark mode** | Pass | Monochrome ink tokens maintain hierarchy across conversation, channels, and settings. |
| **Increase Contrast** | Fixed (local) | `WritingSurface` and `Assignment` task card now adapt to `colorSchemeContrast == .increased` (matching `InkGlassSurface`). |
| **Reduce Transparency (Liquid Glass fallback)** | Fixed (local) | `WritingSurface` opaque fallback now draws a contrast-aware hairline border instead of borderless fill. |
| **Reduce Motion** | Pass | All custom animations (`Ink.swift`, `Blot.swift`, `Channels.swift`, `WorkerThread.swift`, `Blot/Ink/`) check `accessibilityReduceMotion` / `inkReduceMotion`. |
| **Color-only status cues** | Pass (1 low note) | Statuses pair SF Symbols and explicit text (`Working`, `Blocked`, `Needs you`, `Paused`); one low-severity error text in `ShareReview.swift:71` uses red without an icon. |

---

## Issues Fixed in This PR (Small, Safe, Local Fixes)

### A11Y-01 — Unlabeled 14×14 `ProgressView` fails hit-area audit in Worker Thread
- **Severity:** High
- **Status:** Fixed in this PR
- **Location:** `Blot/WorkerThread.swift:249` (and sibling spinner in `Blot/Sources.swift:224`)
- **Audit finding:** `performAccessibilityAudit` reported `Hit area is too small` (`frame=14x14`, empty label) on the small `ProgressView()` beside `"Working"`. VoiceOver also focused an unlabeled spinner before the status text.
- **Fix:** Added `.accessibilityHidden(true)` to `ProgressView().controlSize(.small)` (matching `Blot/Blot.swift:1594`) and `Blot/Sources.swift:224`. Verified passing in `testMainTourAccessibilityAudit`.

![Worker thread before fix showing 14x14 spinner beside Working](screenshots/accessibility/worker-thread.jpg)

---

### A11Y-02 — Plan limit action buttons below 44pt minimum hit target (`130×18pt`)
- **Severity:** High
- **Status:** Fixed in this PR
- **Location:** `Blot/Blot.swift:1991`, `Blot/Blot.swift:1996` (plus sibling sub-44pt inline composer/card buttons in `Blot/Blot.swift:1394,1498,1503-1505,1548,1554-1556,1576-1581,1600-1603,1617-1623,1627-1630`, `Blot/WorkerThread.swift:352`, `Blot/Assignment.swift:324-326,356,362-364`)
- **Audit finding:** `performAccessibilityAudit` reported `Hit area is too small` on `"Resume requests…"` (`frame=130x18`). Code review identified adjacent inline text buttons above the composer and in `Assignment` (`Stop all on this request`, `Move to new channel`, `Remind me to revisit`) also missing `.frame(minHeight: 44)`.
- **Fix:** Added `.frame(minHeight: 44)` to `Check access…`, `Resume requests…`, and the listed inline buttons without altering layout structure.

| Before (`Resume requests…` 18pt tall) | After (44pt minimum hit target) |
| --- | --- |
| ![Plan limit before fix](screenshots/accessibility/plan-limit-before.jpg) | ![Plan limit after fix](screenshots/accessibility/plan-limit-after.jpg) |

---

### A11Y-03 — `ChannelSeal` decorative monogram leaks into VoiceOver and Dynamic Type audit
- **Severity:** Medium
- **Status:** Fixed in this PR
- **Location:** `Blot/Ink.swift:232-240`
- **Audit finding:** Although `ChannelSeal` had `.accessibilityHidden(true)` on its outer `ZStack`, `performAccessibilityAudit` still inspected the inner `Text(String(name.prefix(1)).uppercased())` (`label=S`, `22×22pt` in Conversation toolbar and `16×17pt` in `ReturnReviewSheet`), flagging `Dynamic Type font sizes are unsupported` and `Contrast failed`.
- **Fix:** Added `.accessibilityHidden(true)` to the inner `Text` and `.accessibilityElement(children: .ignore).accessibilityHidden(true)` on the `ZStack`.

![Conversation light mode with ChannelSeal in navigation bar](screenshots/accessibility/conversation-light.jpg)
![Return review sheet with ChannelSeal monogram](screenshots/accessibility/review-updates-sheet.jpg)

---

### A11Y-04 — `WritingSurface` lacks border under Reduce Transparency and Increase Contrast
- **Severity:** Medium
- **Status:** Fixed in this PR
- **Location:** `Blot/Ink.swift:193-218`
- **Audit finding:** Unlike `InkGlassSurface` (`Blot/Ink/InkGlass.swift:14-20`), the composer `WritingSurface` fell back to flat `Color(uiColor: .secondarySystemBackground)` with no stroke border when Reduce Transparency was enabled, and did not respond to `colorSchemeContrast == .increased`, leaving the composer boundary faint against white/black backgrounds.
- **Fix:** Added `colorSchemeContrast` and `displayScale` environment reads to `WritingSurface` and rendered a contrast-aware `strokeBorder` (`0.22` opacity / `1px` for Reduce Transparency, `0.55` opacity / `2px` for Increase Contrast) with `.allowsHitTesting(false)`.

| Increase Contrast — Before | Increase Contrast — After |
| --- | --- |
| ![Increase Contrast before fix](screenshots/accessibility/increase-contrast-before.jpg) | ![Increase Contrast after fix](screenshots/accessibility/increase-contrast-after.jpg) |

| Reduce Transparency — Before | Reduce Transparency — After |
| --- | --- |
| ![Reduce Transparency before fix](screenshots/accessibility/reduce-transparency-before.jpg) | ![Reduce Transparency after fix](screenshots/accessibility/reduce-transparency-after.jpg) |

---

### A11Y-05 — `Assignment` task card wash does not adapt to Increase Contrast
- **Severity:** Low
- **Status:** Fixed in this PR
- **Location:** `Blot/Assignment.swift:8`, `Blot/Assignment.swift:389-391`
- **Audit finding:** `taskCard` used hardcoded `Color.primary.opacity(0.045)` even with Increase Contrast enabled, reducing card-to-background distinction compared to `InkColor.wash(contrast:)`.
- **Fix:** Added `@Environment(\.colorSchemeContrast) private var contrast` and used `0.09` opacity when `contrast == .increased` (visible in the Increase Contrast before/after comparison above).

---

### A11Y-06 — Decorative icons and redundant selected checkmark exposed to VoiceOver
- **Severity:** Low
- **Status:** Fixed in this PR
- **Location:** `Blot/Channels.swift:221-223`, `Blot/Channels.swift:422`, `Blot/Blot.swift:311-313`, `Blot/Blot.swift:1547`, `Blot/Assignment.swift:231-236,286-288`
- **Audit finding:** Selected channel rows exposed both `.isSelected` trait and an unhidden `Image(systemName: "checkmark")` (causing redundant announcement), and several decorative `chevron.down` / `chevron.right` / status symbols inside labeled buttons lacked `.accessibilityHidden(true)`.
- **Fix:** Added `.accessibilityHidden(true)` to those decorative SF Symbols while preserving all button labels, traits, and hints.

![Channels sidebar with selected channel checkmark](screenshots/accessibility/channels-light.jpg)

---

## Deferred Issues (Tracked for D1–D9 Redesign)

These issues require view/layout restructuring or typography token changes planned in `docs/design.md` (D1–D9) and were intentionally left untouched in this PR.

### A11Y-07 — Composer and search placeholders truncate at AX5 (`AccessibilityXXXL`)
- **Severity:** High
- **Status:** Deferred to D1–D9 redesign
- **Location:** `Blot/Blot.swift:1647-1653`, `Blot/Channels.swift:114-116`, `Blot/Channels.swift:921-925`
- **Observation:** At `UICTContentSizeCategoryAccessibilityXXXL`:
  - Conversation composer placeholder truncates to `"Message Bl…"` inside the horizontal composer pill.
  - Channels `.searchable` prompt truncates to `"Find a chan…"` / `"Find a task…"` and the bottom search bar overlaps lower list items (`Needs you` task card and channel rows).
  - Channel details `"Writing preference for this channel"` placeholder truncates to `"Writing prefer…"`.

| Conversation AX5 | Channels AX5 | Needs you AX5 | Channel details AX5 |
| --- | --- | --- | --- |
| ![Conversation at AX5](screenshots/accessibility/conversation-ax5.jpg) | ![Channels at AX5](screenshots/accessibility/channels-ax5.jpg) | ![Needs you at AX5](screenshots/accessibility/needs-you-ax5.jpg) | ![Channel details at AX5](screenshots/accessibility/channel-details-ax5.jpg) |

---

### A11Y-08 — `PlanNotice` caps Dynamic Type at `.accessibility1`
- **Severity:** Medium
- **Status:** Deferred to D1–D9 redesign
- **Location:** `Blot/Blot.swift:1947`
- **Audit finding:** `performAccessibilityAudit` flagged `Dynamic Type font sizes are partially unsupported` on the plan-limit detail text because `.dynamicTypeSize(...DynamicTypeSize.accessibility1)` caps scaling at AX1 so the notice does not cover the conversation. Moving this banner into a scrollable or collapsible layout in D1–D9 will allow full AX5 scaling.

![Plan limit banner](screenshots/accessibility/plan-limit-after.jpg)

---

### A11Y-09 — `FICTIONAL TOUR` badge uses `.caption2` and clips / fails contrast audit
- **Severity:** Medium
- **Status:** Deferred to D1–D9 redesign
- **Location:** `Blot/Channels.swift:35-36`
- **Audit finding:** `performAccessibilityAudit` flagged `Text clipped`, `Dynamic Type font sizes are partially unsupported`, and `Contrast nearly passed` on `Text("FICTIONAL TOUR").font(.caption2.bold()).tracking(1.6).foregroundStyle(.secondary)` across light, dark, and AX5 Channels and Needs you views. (Currently whitelisted only for this exact label in `testMainTourAccessibilityAudit`.)

![Channels dark mode showing FICTIONAL TOUR badge](screenshots/accessibility/channels-dark.jpg)

---

### A11Y-10 — `.secondary` text contrast near-failures on subtle surfaces
- **Severity:** Medium
- **Status:** Deferred to D1–D9 redesign
- **Location:** `Blot/Assignment.swift:280-283`, `Blot/WorkerThread.swift:155-156,256-259`, `Blot/Blot.swift:1027-1030,1940-1946`, `Blot/Sources.swift:211`
- **Audit finding:** `performAccessibilityAudit` reported `Contrast nearly passed` / `Contrast failed` for `.secondary` text rendered over `Color.primary.opacity(0.045)`, `.secondarySystemBackground`, or Liquid Glass navigation chrome (`Reading iOS changes`, `Checking trial starts`, `Studio · Tour`, `Working`, `Draft a question or a plan. Signing in won’t send it.`, `Fictional tour · Public repository`). Switching to higher-contrast ink tokens (`InkColor.secondary` with contrast-aware opacity) in D1–D9 will resolve these uniformly.

| Expanded assignment | Signed-out sign-in | Public GitHub source sheet |
| --- | --- | --- |
| ![Expanded assignment](screenshots/accessibility/conversation-expanded.jpg) | ![Signed-out sign-in](screenshots/accessibility/signed-out-signin.jpg) | ![Source connections](screenshots/accessibility/source-connections.jpg) |

---

### A11Y-11 — System `.buttonStyle(.bordered)` controls render ~32–34pt tall
- **Severity:** Medium
- **Status:** Deferred to D1–D9 redesign
- **Location:** `Blot/Assignment.swift:314-317,392-416`
- **Observation:** In expanded assignments, `Reply` (`80×32pt`) and `Stop` (`89×32pt`) use SwiftUI's default `.buttonStyle(.bordered)` control size, which renders below 44pt vertically. Adopting `InkButtonStyle` / `.controlSize(.large)` in D1–D9 will bring these inline controls to ≥44pt without crowding the current card layout.

---

### A11Y-12 — `Sources` repository field and `Preview commits` button clip in form layout
- **Severity:** Medium
- **Status:** Deferred to D1–D9 redesign
- **Location:** `Blot/Sources.swift:178-181`, `Blot/Sources.swift:229-247`
- **Audit finding:** `performAccessibilityAudit` reported `Text clipped` on `public-repo` and `Preview commits`, plus `Dynamic Type font sizes are partially unsupported` on `Preview commits` and `Cancel`.

---

### A11Y-13 — `ShareReview` error text uses red without an accompanying symbol
- **Severity:** Low
- **Status:** Deferred to D1–D9 redesign
- **Location:** `Blot/ShareReview.swift:71`
- **Observation:** `Text(problem).foregroundStyle(.red)` relies on red color alone to distinguish the error banner visually from surrounding body text. Adding an `exclamationmark.triangle` / `Label` in D1–D9 will reinforce the status cue without relying on color.

---

### A11Y-14 — System sign-in consent alert & Liquid Glass chrome audit noise
- **Severity:** Low (System / OS-owned)
- **Status:** Informational
- **Location:** `Blot/Blot.swift:684-693` (system `.alert` presentation)
- **Observation:** `performAccessibilityAudit(for: .all)` reports `Dynamic Type font sizes are partially unsupported` and `Element has potential inaccessible text` inside iOS 26's native `UIAlertController` and `0×0` Liquid Glass container nodes (`Done`, navigation bar chrome). No app-side change can alter system alert chrome; the alert copy and buttons (`Cancel`, `Continue`) remain legible and VoiceOver-accessible.

| Sign-in consent alert | Connections menu | Composer Stop (streaming) |
| --- | --- | --- |
| ![Sign-in consent alert](screenshots/accessibility/signin-consent-alert.jpg) | ![Connections menu](screenshots/accessibility/connections-menu.jpg) | ![Composer stop while streaming](screenshots/accessibility/composer-stop.jpg) |

| Dark mode conversation | Increase Contrast dark mode | Needs you (active filter) |
| --- | --- | --- |
| ![Dark mode conversation](screenshots/accessibility/conversation-dark.jpg) | ![Increase Contrast dark mode](screenshots/accessibility/increase-contrast-dark.jpg) | ![Needs you active filter](screenshots/accessibility/needs-you.jpg) |

---

## Automated Regression Test

Added `BlotUITests.testMainTourAccessibilityAudit()` in `BlotUITests/BlotUITests.swift`, which launches the main synthetic `--tour` and runs `XCUIApplication.performAccessibilityAudit(for:)` across:
1. Conversation (collapsed)
2. Conversation (expanded assignment)
3. Worker thread (`Checkout review`)
4. Channel details / settings
5. Channels sidebar

The test asserts zero regressions for `.elementDetection`, `.sufficientElementDescription`, `.hitRegion`, `.trait`, and `.textClipped` (with a single documented exception for the deferred `FICTIONAL TOUR` `.caption2` badge).
