import SwiftUI

enum AssistantAvatar {
    static let shapeKey = "blot.assistant.shape"
    static let colorKey = "blot.assistant.color"
    static let nameKey = "blot.assistant.name"
    static let defaultName = "Blot"

    enum Form: String, CaseIterable {
        case orb, cloud, squircle, star, clover, heart, scallop, drop, pill, triangle, pentagon, burst

        var title: String { rawValue.capitalized }
    }

    enum Pigment: String, CaseIterable {
        case ink, brown, red, orange, amber, green, teal, blue, purple, pink, gray, indigo

        var title: String { rawValue.capitalized }

        var color: Color {
            switch self {
            case .ink: .primary
            case .brown: .brown
            case .red: .red
            case .orange: .orange
            case .amber: .yellow
            case .green: .green
            case .teal: .teal
            case .blue: .blue
            case .purple: .purple
            case .pink: .pink
            case .gray: .gray
            case .indigo: .indigo
            }
        }
    }
}

struct AssistantAvatarView: View {
    @AppStorage(AssistantAvatar.shapeKey) private var savedShape = AssistantAvatar.Form.orb
    @AppStorage(AssistantAvatar.colorKey) private var savedColor = AssistantAvatar.Pigment.ink
    var shape: AssistantAvatar.Form? = nil
    var color: AssistantAvatar.Pigment? = nil
    let size: CGFloat

    var body: some View {
        AvatarBlob(form: shape ?? savedShape)
            .fill((color ?? savedColor).color)
            .overlay {
                HStack(spacing: size * 0.10) {
                    eye(height: size * 0.23)
                    eye(height: size * 0.19)
                }
                .rotationEffect(.degrees(-9))
                .offset(x: size * 0.035, y: -size * 0.035)
                .blendMode(.destinationOut)
            }
            .compositingGroup()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private func eye(height: CGFloat) -> some View {
        Capsule().fill(.black)
            .frame(width: size * 0.085, height: height)
            .rotationEffect(.degrees(-26))
    }
}

private struct AvatarBlob: Shape {
    let form: AssistantAvatar.Form

    func path(in rect: CGRect) -> Path {
        let bounds = rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04)
        switch form {
        case .orb:
            return Circle().path(in: bounds)
        case .squircle:
            return RoundedRectangle(cornerRadius: bounds.width * 0.28).path(in: bounds)
        case .pill:
            return Capsule().path(in: bounds.insetBy(dx: bounds.width * 0.16, dy: 0))
        case .cloud:
            return blob(in: bounds, radii: [0.88, 0.80, 0.95, 0.87, 0.66, 0.88, 0.97, 0.77, 0.91, 0.85])
        case .star:
            return blob(in: bounds, radii: spokes(5, inner: 0.62))
        case .clover:
            return blob(in: bounds, radii: spokes(4, inner: 0.66), rotation: .pi / 4)
        case .heart:
            return blob(in: bounds, radii: [0.42, 0.94, 0.92, 0.78, 0.7, 1, 0.7, 0.78, 0.92, 0.94])
        case .scallop:
            return blob(in: bounds, radii: spokes(7, inner: 0.84))
        case .drop:
            return blob(in: bounds, radii: [0.98, 0.59, 0.87, 0.98, 0.96, 0.98, 0.87, 0.59])
        case .triangle:
            return blob(in: bounds, radii: spokes(3, inner: 0.56))
        case .pentagon:
            return blob(in: bounds, radii: spokes(5, inner: 0.82), tension: 0.18)
        case .burst:
            return blob(in: bounds, radii: spokes(9, inner: 0.65), tension: 0.22)
        }
    }

    private func spokes(_ count: Int, inner: CGFloat) -> [CGFloat] {
        (0..<(count * 2)).map { $0.isMultiple(of: 2) ? 1 : inner }
    }

    private func blob(
        in rect: CGRect, radii: [CGFloat], rotation: CGFloat = 0, tension: CGFloat = 0.14
    ) -> Path {
        let points = radii.enumerated().map { index, radius in
            let angle = rotation - .pi / 2 + 2 * .pi * CGFloat(index) / CGFloat(radii.count)
            return CGPoint(
                x: rect.midX + cos(angle) * rect.width * radius / 2,
                y: rect.midY + sin(angle) * rect.height * radius / 2)
        }
        return Path { path in
            path.move(to: points[0])
            for index in points.indices {
                let start = points[index]
                let end = points[(index + 1) % points.count]
                let previous = points[(index + points.count - 1) % points.count]
                let next = points[(index + 2) % points.count]
                path.addCurve(
                    to: end,
                    control1: CGPoint(
                        x: start.x + (end.x - previous.x) * tension,
                        y: start.y + (end.y - previous.y) * tension),
                    control2: CGPoint(
                        x: end.x + (start.x - next.x) * tension,
                        y: end.y + (start.y - next.y) * tension))
            }
            path.closeSubpath()
        }
    }
}

struct AvatarPickerView: View {
    @AppStorage(AssistantAvatar.shapeKey) private var shape = AssistantAvatar.Form.orb
    @AppStorage(AssistantAvatar.colorKey) private var color = AssistantAvatar.Pigment.ink
    @AppStorage(AssistantAvatar.nameKey) private var name = AssistantAvatar.defaultName

    var body: some View {
        List {
            Section {
                VStack(spacing: 12) {
                    AssistantAvatarView(shape: shape, color: color, size: 108)
                    Text(name.isEmpty ? AssistantAvatar.defaultName : name)
                        .font(.title3.bold())
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Preview: \(name.isEmpty ? AssistantAvatar.defaultName : name)")
                .accessibilityValue("\(shape.title), \(color.title)")
                .accessibilityIdentifier("assistant-avatar-preview")
                TextField("Assistant name", text: $name, prompt: Text(AssistantAvatar.defaultName))
                    .accessibilityIdentifier("assistant-name")
            }
            Section("Shape") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 10) {
                    ForEach(AssistantAvatar.Form.allCases, id: \.self) { form in
                        choice(form.title, selected: form == shape, id: "avatar-shape-" + form.rawValue) {
                            shape = form
                        } preview: {
                            AssistantAvatarView(shape: form, color: color, size: 32)
                        }
                    }
                }
                .padding(.vertical, 6)
            }
            Section("Color") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 0)], spacing: 8) {
                    ForEach(AssistantAvatar.Pigment.allCases, id: \.self) { pigment in
                        choice(
                            pigment.title, selected: pigment == color, id: "avatar-color-" + pigment.rawValue
                        ) {
                            color = pigment
                        } preview: {
                            Circle().fill(pigment.color).frame(width: 29, height: 29)
                        }
                    }
                }
                .frame(maxWidth: 276)
                .padding(.vertical, 6)
            }
            Button("Reset to default") {
                name = AssistantAvatar.defaultName
                shape = .orb
                color = .ink
            }
        }
        .navigationTitle("Name and avatar")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choice(
        _ title: String, selected: Bool, id: String,
        action: @escaping () -> Void, @ViewBuilder preview: () -> some View
    ) -> some View {
        Button(action: action) {
            preview()
                .frame(width: 44, height: 44)
                .background {
                    if selected { Circle().strokeBorder(.primary, lineWidth: 2) }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}
