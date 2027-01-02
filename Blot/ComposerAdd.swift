import SwiftUI

enum ComposerAddPage {
    case sources, more
}

private struct ComposerAddAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

extension Conversation {
    var addButton: some View {
        Button {
            focused = false
            addOpens += 1
            withAnimation(addAnimation) { addPage = .sources }
        } label: {
            Image(systemName: "plus").font(.title3)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .anchorPreference(key: ComposerAddAnchor.self, value: .bounds) { $0 }
        .inkHaptic(.composerAddOpened, trigger: addOpens)
        .accessibilityLabel("Connections and context").accessibilityHint("Opens Add")
        .accessibilityIdentifier("composer-add")
    }

    func composerAddOverlay(_ content: some View) -> some View {
        content.accessibilityHidden(addPage != nil)
            .overlayPreferenceValue(ComposerAddAnchor.self) { anchor in
                GeometryReader { proxy in
                    if let addPage, let anchor {
                        let button = proxy[anchor]
                        let width = min(344, proxy.size.width - 24)
                        let left = min(max(12, button.minX), proxy.size.width - width - 12)
                        let height = max(1, button.minY - 16)
                        ZStack(alignment: .topLeading) {
                            Color.clear.contentShape(Rectangle()).ignoresSafeArea()
                                .onTapGesture { closeComposerAdd() }
                                .accessibilityHidden(true)
                            addPanel(addPage, height: height)
                                .frame(width: width, height: height, alignment: .bottomLeading)
                                .position(x: left + width / 2, y: 8 + height / 2)
                                .transition(addTransition)
                        }
                    }
                }
            }
            .onChange(of: channel.id) { _, _ in closeComposerAdd() }
            .onChange(of: router.path) { _, _ in closeComposerAdd() }
            .onChange(of: router.sheet?.id) { _, id in
                if id != nil { closeComposerAdd() }
            }
    }

    func closeComposerAdd() {
        guard addPage != nil else { return }
        withAnimation(addAnimation) { addPage = nil }
    }

    private var addAnimation: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.28, dampingFraction: 0.8)
    }

    private var addTransition: AnyTransition {
        if reduceMotion { return .opacity }
        return .scale(scale: 0.86, anchor: .bottomLeading).combined(with: .opacity)
    }

    private var canAttachFromAdd: Bool { channel.passage == nil && !store.readingFile }
    private var canAddPhoto: Bool { canAttachFromAdd && !store.tour && !store.sourceTour }

    private func addPanel(_ page: ComposerAddPage, height: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28)
        return ViewThatFits(in: .vertical) {
            addCommands(page).fixedSize(horizontal: false, vertical: true)
            ScrollView { addCommands(page) }.frame(height: height)
        }
        .background(InkColor.surface.opacity(0.98), in: shape)
        .inkGlass(in: shape)
        .clipShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(page == .sources ? "Add menu" : "More add commands")
        .accessibilityIdentifier("composer-add-menu")
        .accessibilityAction(.escape) { closeComposerAdd() }
    }

    private func addCommands(_ page: ComposerAddPage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            switch page {
            case .sources: sources
            case .more: more
            }
        }
        .font(.body)
        .buttonStyle(.plain)
        .padding(14)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var sources: some View {
        if canAddPhoto {
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    photosTile
                    cameraTile
                    scanTile
                    filesTile
                }
            } else {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        photosTile
                        cameraTile
                    }
                    GridRow {
                        scanTile
                        filesTile
                    }
                }
            }
        } else if canAttachFromAdd {
            filesTile
        }
        addRow("Paste a link", icon: "link") {
            closeComposerAdd()
            pasteLink()
        }.accessibilityIdentifier("paste-link")
        addRow("More", icon: "ellipsis", accessory: "chevron.right") { addPage = .more }
    }

    private var photosTile: some View {
        addTile("Photos", icon: "photo.on.rectangle", color: Color(red: 0.12, green: 0.50, blue: 0.33)) {
            addPhoto(image: true)
        }
    }

    private var cameraTile: some View {
        addTile("Camera", icon: "camera", color: Color(red: 0.34, green: 0.37, blue: 0.42)) {
            addFromCamera()
        }
    }

    private var scanTile: some View {
        addTile(
            "Scan document", icon: "doc.viewfinder", color: Color(red: 0.98, green: 0.79, blue: 0.24),
            ink: .black
        ) {
            addFromCamera(scanning: true)
        }
    }

    private var filesTile: some View {
        addTile("Files", icon: "folder", color: Color(red: 0.13, green: 0.38, blue: 0.77)) {
            selectionID = store.beginFileSelection()
            importing = selectionID != nil
        }
    }

    private func addTile(
        _ title: String, icon: String, color: Color, ink: Color = .white, action: @escaping () -> Void
    ) -> some View {
        let layout =
            typeSize.isAccessibilitySize
            ? AnyLayout(HStackLayout(spacing: 12))
            : AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
        return Button {
            closeComposerAdd()
            action()
        } label: {
            layout {
                Image(systemName: icon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(ink)
                    .frame(width: 48, height: 48)
                    .background(color, in: RoundedRectangle(cornerRadius: 13))
                    .accessibilityHidden(true)
                Text(title).font(.headline).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(InkColor.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 18))
            .contentShape(Rectangle())
        }
    }

    private var more: some View {
        Group {
            addRow("Back", icon: "chevron.left") { addPage = .sources }
            Divider().accessibilityHidden(true)
            if canAddPhoto {
                addRow("Text from photo", icon: "text.viewfinder") {
                    closeComposerAdd()
                    addPhoto(image: false)
                }
            }
            addRow("Earlier answer", icon: "text.quote") {
                closeComposerAdd()
                router.present(.results)
            }
            addRow("Draft actions…", icon: "square.and.pencil") {
                closeComposerAdd()
                router.present(.composerActions(.draft))
            }
            if let computers = store.computers {
                ComposerComputerCommands(computers: computers) {
                    if computers.hasSavedKey {
                        addRow("Use a computer…", icon: "desktopcomputer") {
                            closeComposerAdd()
                            computers.request(channel.draft, in: channel.id)
                        }.accessibilityIdentifier("use-computer")
                    }
                    computerMenuActions(computers).padding(.horizontal, 10).frame(minHeight: 44)
                }
            }
        }
    }

    private func addRow(
        _ title: String, icon: String, accessory: String? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 25).accessibilityHidden(true)
                Text(title).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if let accessory {
                    Image(systemName: accessory).font(.footnote.weight(.semibold)).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 10).frame(minHeight: 44).contentShape(Rectangle())
        }
    }
}

private struct ComposerComputerCommands<Commands: View>: View {
    @ObservedObject var computers: ComputerCenter
    @ViewBuilder let commands: () -> Commands

    var body: some View { commands() }
}
