import SwiftUI

@main
struct BlotApp: App {
    var body: some Scene {
        WindowGroup { Channels().tint(.primary) }
    }
}

struct Channels: View {
    private var touring: Bool {
        #if DEBUG
        return ProcessInfo.processInfo.arguments.contains("--tour")
        #else
        return false
        #endif
    }

    var body: some View {
        NavigationStack {
            List {
                if touring {
                    Section("Pinned") {
                        NavigationLink { TourConversation() } label: {
                            Label("Studio", systemImage: "paintpalette")
                        }.accessibilityIdentifier("studio")
                        Label("Travel", systemImage: "airplane")
                        Label("Personal", systemImage: "person")
                    }
                } else {
                    ContentUnavailableView("Blot", systemImage: "drop.fill",
                        description: Text("This development build has no connected assistant."))
                }
            }
            .navigationTitle("Channels")
        }
    }
}

private struct TourConversation: View {
    @State private var expanded = false
    @State private var held = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("SCREENSHOT TOUR").font(.caption2.bold()).tracking(2).foregroundStyle(.secondary)
                Text("Check the trial funnel. Keep pricing as is.")
                    .padding().background(.mint.opacity(0.18), in: RoundedRectangle(cornerRadius: 20))
                    .frame(maxWidth: .infinity, alignment: .trailing)
                Image(systemName: "drop.fill").font(.title2)
                Text("I checked the checkout flow. The first tap selects a plan. It takes a second tap to start the trial.")
                DisclosureGroup(isExpanded: $expanded) {
                    VStack(alignment: .leading, spacing: 12) {
                        Divider()
                        Label("Checkout reviewed", systemImage: "checkmark.circle")
                        Label("8 tests passed", systemImage: "checkmark.circle")
                        Text("2 files changed • Pricing unchanged").foregroundStyle(.secondary)
                    }.font(.subheadline)
                } label: {
                    Text("Review changes").bold()
                }.padding().background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
                if held {
                    Text("On hold. No pull request opened.")
                } else {
                    Text("Open a pull request?")
                    Button("Hold off") { held = true }
                        .buttonStyle(.borderedProminent).tint(.indigo)
                }
            }.padding(20)
        }
        .navigationTitle("Studio").navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Label("Message Blot", systemImage: "plus").foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding().background(.thinMaterial, in: Capsule()).padding(.horizontal)
        }
    }
}
