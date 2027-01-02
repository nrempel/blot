import SwiftUI

extension EnvironmentValues {
    @Entry var marketplaceStarter: (String) -> Bool = { _ in false }
}

extension Conversation {
    func insertConnectorStarter(_ prompt: String) -> Bool {
        guard store.canChangeDraft || store.deviceTour, channel.archived != true,
            channel.connectionsDisabled != true
        else {
            return false
        }
        let draft = store.draft
        store.draft = draft.isEmpty ? prompt : draft + "\n\n" + prompt
        sidebarPath.removeAll()
        router.path.removeAll()
        compactColumn = .detail
        focused = true
        return true
    }
}

struct MarketplaceRow: View {
    let item: MarketConnector
    let reason: String?
    let status: RegistryServer.OAuthSupport?
    let checking: Bool
    let open: () -> Void
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let layout =
            size.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Button(action: open) {
                HStack(spacing: 10) {
                    ConnectorMark(id: item.mark, size: 44, source: item.community?.iconSource)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: item.name).font(.headline)
                        if let reason {
                            MarketplaceSubtitle(text: reason).font(.caption)
                        } else if !item.summary.isEmpty {
                            MarketplaceSubtitle(text: item.summary).font(.subheadline)
                        }
                        if item.community != nil { MarketplaceBadge(title: "Community") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("connector-" + item.id)
            .accessibilityValue(label)
            .accessibilityHint("Opens connection details")
            if item.connected {
                Image(systemName: "checkmark").font(.subheadline.weight(.semibold))
                    .foregroundStyle(ReviewDetailStyle()).frame(minWidth: 44, minHeight: 44)
                    .accessibilityHidden(true)
            } else if checking {
                ProgressView().accessibilityLabel("Checking sign-in").frame(minWidth: 44, minHeight: 44)
            } else if label == "Needs setup" {
                Text(label).font(.footnote).foregroundStyle(ReviewDetailStyle())
            } else {
                Button(action: action) {
                    Text(label).font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .frame(minWidth: 44, minHeight: 44)
                        .background(InkColor.primary.opacity(0.09), in: Capsule())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(label + " · " + item.name)
                .accessibilityIdentifier("connector-action-" + item.id)
            }
        }
        .padding(.vertical, 2)
    }

    private var label: String {
        if item.connected { return "Connected" }
        if item.reconnect { return "Sign in again" }
        switch status {
        case .needsSetup: return "Needs setup"
        case .unknown: return "Check sign-in"
        default: return "Connect"
        }
    }
}

private struct MarketplaceSubtitle: View {
    let text: String
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Group {
            if size.isAccessibilitySize {
                Text(verbatim: text)
            } else {
                ViewThatFits(in: .horizontal) {
                    Text(verbatim: text).fixedSize(horizontal: true, vertical: false)
                    let words = text.split(whereSeparator: \.isWhitespace)
                    ForEach(Array(stride(from: min(8, words.count - 1), through: 1, by: -1)), id: \.self) {
                        count in
                        Text(verbatim: words.prefix(count).joined(separator: " ") + "…")
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    Text(verbatim: "…")
                }.accessibilityLabel(text)
            }
        }
        .foregroundStyle(ReviewDetailStyle())
    }
}

struct MarketplaceBadge: View {
    let title: String

    var body: some View {
        Text(title).font(.caption.weight(.semibold))
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(InkColor.primary.opacity(0.08), in: Capsule())
    }
}

struct MarketplaceTryIt: View {
    let item: MarketConnector
    let use: (String) -> Bool
    @State private var refused = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Try it").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(item.starter, id: \.self) { prompt in
                Button {
                    refused = !use(prompt)
                } label: {
                    Label(prompt, systemImage: "arrow.turn.down.right")
                        .multilineTextAlignment(.leading).frame(minHeight: 44)
                }
                .buttonStyle(.borderless)
                .accessibilityHint("Inserts into your draft without sending")
                .accessibilityIdentifier("connector-starter-" + item.id)
            }
            if refused { Text("This channel can’t use a starter right now.").font(.footnote) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(InkColor.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct MarketplaceBurst: View, Animatable {
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let progress = min(1, max(0, progress))
            for index in 0..<12 {
                let angle = Double(index) * .pi / 6
                let distance = Double(13 + index % 3 * 9) + 36 * progress
                let x = size.width / 2 + cos(angle) * distance * 1.6
                let y = size.height / 2 + sin(angle) * distance * 0.75
                let dot = Double(index.isMultiple(of: 3) ? 5 : 3)
                context.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: dot, height: dot)),
                    with: .color(InkColor.primary.opacity(0.65 * (1 - progress))))
            }
        }
    }
}

struct MarketplaceConsent: View {
    let summary: String
    let sent: String
    let recipient: String
    let retention: String

    var body: some View {
        Text(summary)
        DisclosureGroup("Details") {
            LabeledContent("What is sent", value: sent)
            LabeledContent("To whom", value: recipient)
            LabeledContent("Retention", value: retention)
        }
        .accessibilityIdentifier("connector-consent-details")
    }
}
