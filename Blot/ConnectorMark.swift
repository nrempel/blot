import SwiftUI

struct ConnectorMark: View {
    let id: String
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28)
                .fill(Color(uiColor: .secondarySystemGroupedBackground))
                .overlay {
                    RoundedRectangle(cornerRadius: size * 0.28).strokeBorder(Color.primary.opacity(0.12))
                }
            Canvas { context, bounds in
                var context = context
                context.scaleBy(x: bounds.width / 24, y: bounds.height / 24)
                draw(context)
            }
            .padding(size * 0.2)
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.49, weight: .semibold))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var symbol: String? {
        switch id {
        case "calendar": "calendar"
        case "reminders": "checklist"
        case "linear", "sentry", "github", "google", "gmail", "microsoft": nil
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
        default: break
        }
    }
}
