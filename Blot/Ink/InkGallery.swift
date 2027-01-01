#if DEBUG
    import SwiftUI

    extension BlotApp {
        static func main() {
            if ProcessInfo.processInfo.arguments.contains("--ink-gallery") {
                InkGalleryApp.main()
            } else {
                runSwiftUIApp(BlotApp.self)
            }
        }

        private static func runSwiftUIApp<Application: App>(_ app: Application.Type) {
            app.main()
        }
    }

    private struct InkGalleryApp: App {
        private let arguments = ProcessInfo.processInfo.arguments

        var body: some Scene {
            WindowGroup {
                gallery
                    .preferredColorScheme(arguments.contains("--gallery-dark") ? .dark : nil)
                    .environment(\.inkGalleryReduceMotion, arguments.contains("--gallery-reduce-motion"))
                    .environment(
                        \.inkGalleryReduceTransparency, arguments.contains("--gallery-reduce-transparency")
                    )
                    .environment(
                        \.inkGalleryIncreaseContrast, arguments.contains("--gallery-increase-contrast"))
            }
        }

        @ViewBuilder private var gallery: some View {
            if arguments.contains("--gallery-large-text") {
                InkGallery().dynamicTypeSize(.accessibility5)
            } else {
                InkGallery()
            }
        }
    }

    struct InkGallery: View {
        @State private var lastConfirmed = Date.now
        @State private var sampleDate = Date.now
        @State private var count = 2
        @State private var seal = 0
        @State private var receipt = 0
        @State private var nap = 0
        @State private var feedback: [InkHaptic: Int] = [:]
        @State private var played = "No feedback played"
        @Environment(\.dynamicTypeSize) private var textSize
        @Environment(\.inkReduceMotion) private var reduceMotion
        @Environment(\.inkReduceTransparency) private var reduceTransparency
        @Environment(\.inkContrast) private var contrast

        var body: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    heading
                    statuses
                    activity
                    BrushLine(label: "Where you stopped reading")
                    typography
                    palette
                    moments
                    haptics
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 20)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(InkColor.paper)
            .foregroundStyle(InkColor.primary)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                InkGlassContainer {
                    Button {
                        lastConfirmed = .now
                    } label: {
                        Label("Confirm activity", systemImage: "drop")
                            .font(.inkStatus)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 8)
                            .frame(minHeight: 44)
                            .contentShape(.capsule)
                    }
                    .buttonStyle(.plain)
                    .inkGlass(in: Capsule())
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity)
            }
            .scrollEdgeEffectStyle(.hard, for: .bottom)
        }

        private var heading: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text("Ink gallery").font(.inkDisplay).accessibilityAddTraits(.isHeader)
                Text("Paper, ink and a little glass.").font(.inkBody)
                Text("Debug samples · no live work").font(.inkMeta).foregroundStyle(InkColor.secondary)
                if reduceMotion { mode("Reduce Motion · Still beads") }
                if reduceTransparency { mode("Reduce Transparency · Solid controls") }
                if contrast == .increased { mode("Increase Contrast · Stronger edges") }
            }
        }

        private var statuses: some View {
            VStack(alignment: .leading, spacing: 12) {
                header("Status")
                InkStatusRow(status: .working, fact: "Read 2 of 3 sources", age: "just now")
                InkStatusRow(status: .needsYou, fact: "Choose a project", age: "2 min ago")
                InkStatusRow(status: .paused, fact: "Waiting for a connection", age: "5 min ago")
                InkStatusRow(status: .ready, fact: "Two changes found", age: "8 min ago")
                InkStatusRow(
                    status: .resolve(phase: .finished, hasEvidence: false, failed: true),
                    fact: "Couldn’t finish", age: "12 min ago")
            }
            .padding(16)
            .background(InkColor.wash(contrast: contrast), in: .rect(cornerRadius: 16))
        }

        private var activity: some View {
            VStack(alignment: .leading, spacing: 8) {
                header("Activity")
                activitySample("Recent confirmation", date: lastConfirmed)
                activitySample("Older confirmation", date: sampleDate - 120)
                activitySample("No confirmation", date: nil)
            }
            .font(.inkBody)
        }

        private func activitySample(_ label: String, date: Date?) -> some View {
            let layout =
                textSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(spacing: 8))
            return layout {
                Text(label)
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                InkWorkingIndicator(lastConfirmed: date)
            }
            .accessibilityElement(children: .combine)
        }

        private var typography: some View {
            VStack(alignment: .leading, spacing: 8) {
                header("Type scale")
                Text("Large Title · Display").font(.inkDisplay)
                Text("Title 2 · Role").font(.inkRole)
                Text("Headline · Title").font(.inkTitle)
                Text("Body · Conversation").font(.inkBody)
                Text("Subheadline · Status").font(.inkStatus)
                Text("Footnote · Collected at 12:40").font(.inkMeta).foregroundStyle(InkColor.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }

        private var palette: some View {
            VStack(alignment: .leading, spacing: 8) {
                header("Ink colors")
                swatch("Primary ink", color: InkColor.primary)
                swatch("Secondary ink", color: InkColor.secondary)
                swatch("Wash", color: InkColor.wash(contrast: contrast))
                swatch("Paper", color: InkColor.paper)
                swatch("Solid surface", color: InkColor.surface)
                swatch("Destructive actions", color: InkColor.destructive)
            }
        }

        private var moments: some View {
            VStack(alignment: .leading, spacing: 12) {
                header("Small moments")
                InkSealPress(name: "Studio", trigger: seal)
                Button {
                    count = count == 3 ? 0 : count + 1
                } label: {
                    InkCountDrop(count: count)
                }
                .accessibilityHint("Changes the sample attention count")
                Button {
                    receipt += 1
                } label: {
                    InkReceiptStamp(
                        decision: receipt.isMultiple(of: 2) ? .approved : .declined,
                        date: sampleDate, trigger: receipt)
                }
                .accessibilityHint("Records a sample decision")
                .inkHaptic(.decisionRecorded, trigger: receipt)
                Button {
                    nap += 1
                } label: {
                    InkNap(trigger: nap)
                }
                .accessibilityHint("Replays the sample nap")
                Button("Press the seal") {
                    seal += 1
                }
                .buttonStyle(InkPrimaryButtonStyle())
            }
            .buttonStyle(.plain)
        }

        private var haptics: some View {
            VStack(alignment: .leading, spacing: 8) {
                header("Haptics")
                Text(played).font(.inkMeta).foregroundStyle(InkColor.secondary)
                hapticButton("Message accepted", feedback: .messageAccepted)
                hapticButton("Stop confirmed", feedback: .stopConfirmed)
                hapticButton("Decision recorded", feedback: .decisionRecorded)
                hapticButton("Needs you", feedback: .needsYou)
                hapticButton("Companion tapped", feedback: .companionTapped)
            }
        }

        private func hapticButton(_ title: String, feedback kind: InkHaptic) -> some View {
            Button(title) {
                played = title
                feedback[kind, default: 0] += 1
            }
            .buttonStyle(.bordered)
            .inkHaptic(kind, trigger: feedback[kind, default: 0])
        }

        private func header(_ label: String) -> some View {
            Text(label).font(.inkTitle).accessibilityAddTraits(.isHeader)
        }

        private func mode(_ label: String) -> some View {
            Text(label).font(.inkMeta).foregroundStyle(InkColor.secondary)
        }

        private func swatch(_ title: String, color: Color) -> some View {
            Label {
                Text(title).font(.inkBody)
            } icon: {
                Circle()
                    .fill(color)
                    .overlay { Circle().strokeBorder(InkColor.secondary) }
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
            }
        }
    }

    #Preview("Light") { InkGallery().preferredColorScheme(.light) }
    #Preview("Dark") { InkGallery().preferredColorScheme(.dark) }
    #Preview("Largest text") { InkGallery().dynamicTypeSize(.accessibility5) }
    #Preview("Reduce Motion") { InkGallery().environment(\.inkGalleryReduceMotion, true) }
    #Preview("Reduce Transparency") { InkGallery().environment(\.inkGalleryReduceTransparency, true) }
    #Preview("Increase Contrast") { InkGallery().environment(\.inkGalleryIncreaseContrast, true) }
#endif
