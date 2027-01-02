import ImageIO
import SwiftUI

struct ConnectorMark: View {
    let id: String
    var size: CGFloat = 40
    var source: String?
    @State private var artwork: CGImage?

    var body: some View {
        let tile = RoundedRectangle(cornerRadius: size * 12 / 44)
        ZStack {
            tile
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay { tile.strokeBorder(Color.primary.opacity(0.12)) }
            if let artwork {
                Image(decorative: artwork, scale: 1).resizable().scaledToFit().padding(size * 0.16)
            } else if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.49, weight: .semibold))
            } else {
                Canvas { context, bounds in
                    var context = context
                    context.scaleBy(x: bounds.width / 24, y: bounds.height / 24)
                    draw(context)
                }
                .padding(size * 0.17)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: source) {
            artwork = nil
            if let source = RegistryServer.acceptedIcon(source) {
                artwork = await RegistryArtwork.shared.image(source)
            }
        }
    }

    private var symbol: String? {
        switch id {
        case "calendar": "calendar"
        case "reminders": "checklist"
        case "linear", "sentry", "github", "google", "gmail", "microsoft",
            "notion", "todoist", "figma", "atlassian":
            nil
        default: "point.3.connected.trianglepath.dotted"
        }
    }

    private func draw(_ context: GraphicsContext) {
        func fill(_ points: [CGPoint], _ color: Color) {
            context.fill(
                Path { path in
                    path.addLines(points)
                    path.closeSubpath()
                }, with: .color(color))
        }
        func line(_ points: [CGPoint], _ color: Color, width: CGFloat) {
            context.stroke(
                Path { $0.addLines(points) }, with: .color(color),
                style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: x, y: y) }
        switch id {
        case "linear":
            let tint = Color(red: 0.37, green: 0.4, blue: 0.89)
            var orb = Path()
            orb.addArc(
                center: pt(12, 12), radius: 10, startAngle: .degrees(200), endAngle: .degrees(70),
                clockwise: false)
            orb.closeSubpath()
            context.fill(orb, with: .color(tint))
            line([pt(2.7, 12.6), pt(11.4, 21.3)], tint, width: 1.4)
            line([pt(4.2, 17), pt(7, 19.8)], tint, width: 1.4)
        case "sentry":
            let ink = Color.primary
            line([pt(3, 20), pt(20, 20), pt(12, 5), pt(9, 10)], ink, width: 2)
            line([pt(7, 13), pt(11, 15), pt(13, 20)], ink, width: 2)
            line([pt(5, 16), pt(8, 18), pt(9, 20)], ink, width: 2)
        case "github":
            let silhouette = Path { path in
                path.move(to: pt(4, 10))
                path.addQuadCurve(to: pt(5, 4), control: pt(3, 7))
                path.addQuadCurve(to: pt(8, 6), control: pt(6, 4))
                path.addQuadCurve(to: pt(16, 6), control: pt(12, 4))
                path.addQuadCurve(to: pt(19, 4), control: pt(18, 4))
                path.addQuadCurve(to: pt(20, 10), control: pt(21, 7))
                path.addQuadCurve(to: pt(15, 17), control: pt(22, 16))
                path.addLine(to: pt(15, 21))
                path.addLine(to: pt(9, 21))
                path.addLine(to: pt(9, 17))
                path.addQuadCurve(to: pt(4, 10), control: pt(2, 16))
                path.closeSubpath()
            }
            context.fill(silhouette, with: .color(.primary))
            line([pt(9, 19), pt(6, 19), pt(3, 16)], .primary, width: 1.6)
        case "gmail":
            line([pt(3, 19), pt(3, 6), pt(12, 13), pt(21, 6), pt(21, 19)], .red, width: 3.4)
            line([pt(3, 10), pt(3, 19)], .blue, width: 3.4)
            line([pt(21, 10), pt(21, 19)], .green, width: 3.4)
        case "google":
            fill([pt(3, 4), pt(21, 4), pt(21, 8), pt(3, 8)], .blue)
            fill([pt(3, 8), pt(7, 8), pt(7, 21), pt(3, 21)], .blue)
            fill([pt(17, 8), pt(21, 8), pt(21, 17), pt(17, 17)], .green)
            fill([pt(7, 17), pt(21, 17), pt(17, 21), pt(7, 21)], .yellow)
            context.draw(
                Text("31").font(.system(size: 8, weight: .bold)).foregroundStyle(Color.primary),
                at: pt(12, 12.5))
        case "microsoft":
            let colors: [Color] = [.red, .green, .blue, .yellow]
            for index in colors.indices {
                let rect = CGRect(x: 3 + 10 * (index % 2), y: 3 + 10 * (index / 2), width: 8, height: 8)
                context.fill(Path(rect), with: .color(colors[index]))
            }
        case "notion":
            line(
                [pt(3, 6), pt(17, 4), pt(21, 7), pt(21, 20), pt(7, 22), pt(3, 18), pt(3, 6)], .primary,
                width: 1.4)
            line([pt(3, 6), pt(7, 9), pt(21, 7)], .primary, width: 1.4)
            line([pt(7, 9), pt(7, 22)], .primary, width: 1.4)
            context.draw(Text("N").font(.system(size: 12, weight: .black, design: .serif)), at: pt(14, 14.5))
        case "todoist":
            let tint = Color(red: 0.88, green: 0.27, blue: 0.23)
            context.fill(
                Path(roundedRect: CGRect(x: 2, y: 2, width: 20, height: 20), cornerRadius: 5),
                with: .color(tint))
            for index in 0..<3 {
                let y = 7.0 + CGFloat(index) * 4
                line([pt(5, y), pt(9, y + 2), pt(18, y - 2)], .white, width: 1.4)
            }
        case "figma":
            let colors = [
                Color(red: 0.95, green: 0.3, blue: 0.12), Color(red: 1, green: 0.44, blue: 0.37),
                Color.purple, Color.cyan, Color.green,
            ]
            for (index, color) in colors.enumerated() {
                let rect = CGRect(x: 5 + 7 * (index % 2), y: 1 + 7 * (index / 2), width: 7, height: 7)
                context.fill(Path(roundedRect: rect, cornerRadius: 3.5), with: .color(color))
            }
        case "atlassian":
            fill([pt(2, 20), pt(7, 10), pt(11, 16), pt(9, 20)], .blue)
            fill([pt(10, 11), pt(13, 3), pt(22, 20), pt(15, 20)], Color(red: 0.1, green: 0.35, blue: 0.95))
        default: break
        }
    }
}

private actor RegistryArtwork {
    static let shared = RegistryArtwork()
    private var images = [String: CGImage]()

    func image(_ source: String) async -> CGImage? {
        if let image = images[source] { return image }
        let data: Data
        if source.hasPrefix("data:") {
            guard let payload = source.split(separator: ",", maxSplits: 1).last,
                let decoded = Data(base64Encoded: String(payload))
            else { return nil }
            data = decoded
        } else {
            guard let url = URL(string: source),
                let (bytes, response) = try? await MCPServer.bounded(
                    URLRequest(url: url, timeoutInterval: 5)),
                let http = response as? HTTPURLResponse, http.statusCode == 200, http.url == url
            else { return nil }
            data = bytes
        }
        guard data.count <= 64_000, let imageSource = CGImageSourceCreateWithData(data as CFData, nil),
            let format = CGImageSourceGetType(imageSource) as String?,
            ["public.png", "public.jpeg"].contains(format),
            let image = CGImageSourceCreateThumbnailAtIndex(
                imageSource, 0,
                [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceThumbnailMaxPixelSize: 132,
                ] as CFDictionary)
        else { return nil }
        if images.count >= 64 { images.removeAll(keepingCapacity: true) }
        images[source] = image
        return image
    }
}
