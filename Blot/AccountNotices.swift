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
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if store.modelCheckIssue != nil { Text("Couldn’t check ChatGPT models.") }
            Button("Reload ChatGPT models", systemImage: "arrow.clockwise") { store.discover() }
                .accessibilityIdentifier("reload-models")
                .accessibilityHint("Checks available models without sending your message.")
                .frame(minHeight: 44)
            if let problem = store.modelCheckIssue {
                RecoveryDetails {
                    Text(problem.message)
                    if let diagnostic = problem.diagnostic { Text(verbatim: diagnostic.summary) }
                }
            }
        }
        .font(.subheadline)
        .lineLimit(nil)
    }
}

struct RenewalNotice: View {
    let deadline: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let date: Date.FormatStyle.DateStyle =
                Calendar.current.isDateInToday(deadline) ? .omitted : .abbreviated
            Label(
                "Try ChatGPT again after " + deadline.formatted(date: date, time: .shortened),
                systemImage: "clock"
            )
            .font(.subheadline.weight(.medium))
            .accessibilityIdentifier("session-wait")
            RecoveryDetails {
                Text("Session renewal is on hold. Nothing will send automatically.")
            }
        }
        .lineLimit(nil)
    }
}

private struct RecoveryDetails<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        DisclosureGroup("Details") {
            ScrollView {
                VStack(alignment: .leading, spacing: 6, content: content)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 100)
            .font(.footnote)
            .foregroundStyle(ReviewDetailStyle())
        }
        .font(.subheadline)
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

struct PlanNotice: View {
    let reason: PlanPause
    let retryAfter: Date?
    var testServer = false
    var showUsageWhenUnavailable = true
    let resume: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            if reason == .limit {
                Text("Draft saved.").font(.subheadline)
            }
            if let retryAfter, retryAfter > Date.now {
                TimelineView(.explicit([Date.now, retryAfter])) { context in
                    if context.date < retryAfter {
                        let time = retryAfter.formatted(
                            date: Calendar.current.isDateInToday(retryAfter) ? .omitted : .abbreviated,
                            time: .standard)
                        Label("Try again after " + time, systemImage: "clock")
                            .font(.subheadline)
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
            if reason == .limit || retryAfter != nil {
                RecoveryDetails {
                    if reason == .limit && !testServer {
                        Text(
                            "This may be your ChatGPT plan’s limit or Blot’s. On Plus, the five-hour limit is shared with every app using your plan."
                        )
                        .accessibilityIdentifier("plan-limit-detail")
                    }
                    Text("Nothing will send automatically.")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lineLimit(nil)
    }
    private var title: String {
        #if DEBUG
            if testServer {
                switch reason {
                case .access, .ineligible: return "Check test server access"
                case .limit: return "Test server usage limit reached"
                case .unavailable: return "Test server availability unknown"
                }
            }
        #endif
        return switch reason {
        case .access: "Check your ChatGPT account"
        case .ineligible: "This workspace isn’t eligible for ChatGPT plan use"
        case .limit: "Usage limit reached"
        case .unavailable: "ChatGPT plan availability unknown"
        }
    }
    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { actions }
            VStack(alignment: .leading) { actions }
        }.font(.subheadline)
    }
    @ViewBuilder private var actions: some View {
        if reason == .access || reason == .ineligible {
            Button(action: resume) {
                Text("Check access…").frame(minHeight: 44).contentShape(Rectangle())
            }
        } else {
            if !testServer && (reason == .limit || showUsageWhenUnavailable) {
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

struct HistoryRecovery: View {
    let hub: WorkspaceHub
    @State private var failed = false

    var body: some View {
        ScrollView {
            ContentUnavailableView {
                Label("History unavailable", systemImage: "lock.doc")
            } description: {
                Text("History unchanged. Unlock this iPhone to try again.")
                    .foregroundStyle(ReviewDetailStyle())
            } actions: {
                Button("Try again") { failed = !hub.reopenHistory() }
                    .buttonStyle(.bordered).tint(.primary)
                RecoveryDetails {
                    Text("Blot couldn’t read your conversations and won’t replace your saved files.")
                    Text("If trying again fails, keep Blot installed and restart your iPhone.")
                }
            }
        }
        .alert("Still unable to open history", isPresented: $failed) {
            Button("OK") {}
        } message: {
            Text("History unchanged. Restart your iPhone and try again.")
        }
    }
}
