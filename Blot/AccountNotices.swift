import SwiftUI

struct AccountNoticeLine: View {
    @EnvironmentObject private var store: Store
    let connect: () -> Void
    let resume: () -> Void

    var body: some View {
        let now = Date.now
        let update = store.accountNotice(at: now)?.retryAfter
        TimelineView(.explicit([now] + (update.map { [$0] } ?? []))) { context in
            if let notice = store.accountNotice(at: max(context.date, .now)) {
                HStack(spacing: 8) {
                    Text(summary(notice)).foregroundStyle(.secondary)
                    if let title = notice.actionTitle {
                        if notice.kind == .limit && notice.includesResetTime && !store.testServerMode {
                            Link(title, destination: PlanPause.usage)
                        } else if !(notice.kind == .limit && notice.includesResetTime) {
                            Button(title) { act(on: notice.kind) }
                                .disabled(
                                    store.loading
                                        || (store.state.waitingToResume && notice.kind != .keychainLocked))
                        }
                    }
                }
                .font(.subheadline)
                .lineLimit(1)
                .accessibilityElement(children: .contain)
            }
        }
    }

    private func summary(_ notice: AccountNotice) -> String {
        guard let deadline = notice.retryAfter else { return notice.message }
        let time = deadline.formatted(
            date: Calendar.current.isDateInToday(deadline) ? .omitted : .abbreviated, time: .shortened)
        return notice.message + " Try after " + time + "."
    }

    private func act(on kind: AccountNotice.Kind) {
        switch kind {
        case .keychainLocked: Task { await store.retryKeychain() }
        case .planOff: connect()
        case .ineligible, .limit, .access, .unavailable: resume()
        case .modelCheck: store.discover()
        case .renewalDelayed: break
        }
    }
}

struct ModelCheckProgress: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        HStack(spacing: 12) {
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Text("Checking ChatGPT models…").fixedSize(horizontal: false, vertical: true)
            Button("Cancel") { store.stopCheckingModels() }
                .accessibilityLabel("Cancel model check")
                .frame(minHeight: 44)
        }
        .font(.subheadline)
    }
}

struct ModelRecoveryNotice: View {
    @EnvironmentObject private var store: Store
    @State private var showingDetails = false

    var body: some View {
        VStack(spacing: 2) {
            if let problem = store.modelCheckIssue {
                Text(problem.message)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Button("Reload ChatGPT models", systemImage: "arrow.clockwise") { store.discover() }
                    .accessibilityIdentifier("reload-models")
                    .accessibilityHint("Checks available models without sending your message.")
                    .frame(minHeight: 44)
                if let diagnostic = store.modelCheckIssue?.diagnostic {
                    Button("Check details", systemImage: "info.circle") { showingDetails = true }
                        .labelStyle(.iconOnly).frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                        .alert("ChatGPT model check", isPresented: $showingDetails) {
                            Button("Done", role: .cancel) {}
                        } message: {
                            Text(verbatim: diagnostic.summary)
                        }
                }
            }.font(.subheadline.weight(.medium))
        }.frame(maxWidth: .infinity)
    }
}

struct RenewalNotice: View {
    let deadline: Date

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text("Try ChatGPT again after " + deadline.formatted(date: .omitted, time: .standard))
                    .font(.subheadline.weight(.medium))
                Text("Session renewal is on hold. Nothing will send automatically.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: "clock")
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("session-wait")
    }
}

#if DEBUG
    struct TestServerBadge: View {
        var body: some View {
            Text("Test server").font(.caption.weight(.semibold))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(.primary.opacity(0.08), in: Capsule())
                .accessibilityIdentifier("test-server-badge")
        }
    }
#endif

struct UsageLimitCard: View {
    let retryAfter: Date?
    let testServer: Bool
    let resume: () -> Void

    var body: some View {
        let now = Date.now
        TimelineView(.explicit([now] + (retryAfter.map { [$0] } ?? []))) { context in
            let reset = retryAfter.flatMap { $0 > max(now, context.date) ? $0 : nil }
            VStack(alignment: .leading, spacing: 4) {
                Label(
                    PlanPause.limit.noticeTitle(testServer: testServer),
                    systemImage: "gauge.with.dots.needle.67percent"
                )
                .font(.subheadline.weight(.semibold))
                if let reset {
                    let time = reset.formatted(
                        date: Calendar.current.isDateInToday(reset) ? .omitted : .abbreviated,
                        time: .shortened)
                    Text("Try again after " + time)
                        .font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("plan-retry-wait")
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { actions(waiting: reset != nil) }
                    VStack(alignment: .trailing, spacing: 0) { actions(waiting: reset != nil) }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .font(.subheadline)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 4)
            .inkGlass(in: RoundedRectangle(cornerRadius: 20))
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("usage-limit-card")
        }
    }

    @ViewBuilder private func actions(waiting: Bool) -> some View {
        if !testServer {
            Link("Manage usage", destination: PlanPause.usage)
                .frame(minHeight: 44)
        }
        Button(action: resume) {
            Text("Resume").fontWeight(.semibold)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .disabled(waiting)
        .accessibilityIdentifier("resume-plan")
    }
}

struct PlanNotice: View {
    let reason: PlanPause
    let retryAfter: Date?
    var testServer = false
    let resume: () -> Void
    var body: some View {
        VStack(spacing: 6) {
            Text(reason.noticeTitle(testServer: testServer))
                .font(.subheadline.weight(.semibold)).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if reason == .limit {
                // The code alone says neither which limit applies nor when it resets.
                Text(
                    "This may be your ChatGPT plan’s limit or a limit set for Blot. On Plus, the five-hour limit is shared with every app using your plan. Your draft is saved."
                )
                .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                // The banner sits above the composer. Keep it from covering the conversation.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .accessibilityIdentifier("plan-limit-detail")
            }
            if let retryAfter, retryAfter > Date.now {
                TimelineView(.explicit([Date.now, retryAfter])) { context in
                    if context.date < retryAfter {
                        let time = retryAfter.formatted(
                            date: Calendar.current.isDateInToday(retryAfter) ? .omitted : .abbreviated,
                            time: .standard)
                        VStack(spacing: 4) {
                            Label("Try again after " + time, systemImage: "clock")
                                .font(.subheadline)
                            Text("Nothing will send automatically.")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("plan-retry-wait")
                        if reason == .limit && !testServer {
                            Link("Manage usage", destination: PlanPause.usage)
                                .font(.subheadline).frame(minHeight: 44)
                        }
                    } else {
                        controls
                    }
                }
            } else {
                controls
            }
        }.frame(maxWidth: .infinity)
    }
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { actions }
            VStack { actions }
        }.font(.subheadline)
    }
    @ViewBuilder private var actions: some View {
        if reason == .access || reason == .ineligible {
            Button(action: resume) {
                Text("Check access…").frame(minHeight: 44).contentShape(Rectangle())
            }
        } else {
            if !testServer {
                Link(destination: PlanPause.usage) {
                    Text("Manage usage").foregroundStyle(Color(uiColor: .systemBackground))
                }.buttonStyle(.borderedProminent)
            }
            Button(action: resume) {
                Text("Resume requests…").frame(minHeight: 44).contentShape(Rectangle())
            }
        }
    }
}

extension PlanPause {
    func noticeTitle(testServer: Bool) -> String {
        #if DEBUG
            if testServer {
                switch self {
                case .access, .ineligible: return "Check test server access"
                case .limit: return "Test server usage limit reached"
                case .unavailable: return "Test server availability unknown"
                }
            }
        #endif
        return switch self {
        case .access: "Check your ChatGPT account"
        case .ineligible: "This workspace isn’t eligible for ChatGPT plan use"
        case .limit: "Usage limit reached"
        case .unavailable: "ChatGPT plan availability unknown"
        }
    }
}

struct HistoryRecovery: View {
    let hub: WorkspaceHub
    @State private var failed = false

    var body: some View {
        ContentUnavailableView {
            Label("History unavailable", systemImage: "lock.doc")
        } description: {
            Text(
                "Blot couldn’t read your conversations. Unlock this iPhone and try again. Your saved files won’t be replaced."
            )
        } actions: {
            Button("Try again") { failed = !hub.reopenHistory() }
                .buttonStyle(.bordered).tint(.primary)
        }
        .alert("Still unable to open history", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("Keep Blot installed to preserve the files. Restart your iPhone and try again.")
        }
    }
}
