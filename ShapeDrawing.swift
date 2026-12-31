import SwiftUI

/// Conversia dintre metri și puncte de ecran.
struct PlanMapping {
    var scale: CGFloat
    var origin: CGPoint
    func screen(_ p: P2) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
    func plan(_ c: CGPoint) -> P2 { P2(x: Double((c.x - origin.x) / scale), y: Double((c.y - origin.y) / scale)) }
}

enum ShapeDrawing {
    static func draw(_ shapes: [PlanShape], in ctx: GraphicsContext, _ m: PlanMapping, lineWidth: CGFloat = 1.5) {
        for shape in shapes {
            switch shape {
            case let .line(a, b, layer):
                var p = Path()
                p.move(to: m.screen(a)); p.addLine(to: m.screen(b))
                let width: CGFloat = layer == .walls ? max(3, 0.06 * m.scale) : layer == .mounting ? 0.7 : lineWidth
                ctx.stroke(p, with: .color(layer.color),
                           style: StrokeStyle(lineWidth: width, lineCap: .round, dash: layer == .routes ? [6, 4] : []))
            case let .circle(c, r, layer):
                let q = m.screen(c), rr = CGFloat(r) * m.scale
                let e = Path(ellipseIn: CGRect(x: q.x - rr, y: q.y - rr, width: 2 * rr, height: 2 * rr))
                ctx.fill(e, with: .color(Color(.systemBackground)))
                ctx.stroke(e, with: .color(layer.color), lineWidth: lineWidth)
            case let .fill(points, layer):
                var p = Path()
                p.addLines(points.map { m.screen($0) })
                p.closeSubpath()
                ctx.fill(p, with: .color(layer.color))
            case let .text(t, c, h, angle, layer):
                let size = CGFloat(h) * m.scale * 1.25
                guard size > 3 else { continue }
                var g = ctx
                let q = m.screen(c)
                g.translateBy(x: q.x, y: q.y)
                g.rotate(by: .radians(angle))
                g.draw(Text(t).font(.system(size: layer == .dims ? max(10, size) : size)).foregroundColor(layer.color), at: .zero)
            }
        }
    }
}

extension PlanLayer {
    var color: Color {
        switch self {
        case .walls, .schema: return .primary
        case .doors: return .green
        case .windows: return .blue
        case .dims, .mounting: return .secondary
        case .devices: return .red
        case .routes: return .orange
        }
    }
}

struct SymbolIcon: View {
    let kind: DeviceKind
    var body: some View {
        Canvas { ctx, size in
            let s: CGFloat = kind == .tubeLight ? 60 : 95
            let y = [.light, .tubeLight, .junction].contains(kind) ? size.height / 2 : size.height - 3
            ShapeDrawing.draw(Symbols.device(kind, at: P2(x: 0, y: 0), normal: P2(x: 0, y: -1), layer: .schema), in: ctx,
                              PlanMapping(scale: s, origin: CGPoint(x: size.width / 2, y: y)), lineWidth: 1.2)
        }
        .accessibilityHidden(true)
    }
}

/// Schema monofilară, cu mărire și derulare.
struct SchematicView: View {
    let survey: Survey
    @State private var zoom: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1

    var body: some View {
        if survey.circuits.isEmpty {
            ContentUnavailableView("Nicio schemă", systemImage: "point.bottomleft.forward.to.point.topright.scurvepath",
                                   description: Text("Adaugă circuite ca să se deseneze schema monofilară."))
        } else {
            GeometryReader { geo in
                let z = Schematic.size(survey)
                let fit = max(45, min(geo.size.width / z.x, geo.size.height / z.y))
                let s = fit * min(5, max(0.5, zoom * pinch))
                ScrollView([.horizontal, .vertical]) {
                    Canvas { ctx, _ in
                        ShapeDrawing.draw(Schematic.build(survey), in: ctx, PlanMapping(scale: s, origin: CGPoint(x: 0, y: 8)))
                    }
                    .frame(width: max(geo.size.width, z.x * s), height: max(geo.size.height, z.y * s + 16))
                }
                .simultaneousGesture(MagnifyGesture()
                    .updating($pinch) { v, st, _ in st = v.magnification }
                    .onEnded { zoom = min(5, max(0.5, zoom * $0.magnification)) })
            }
        }
    }
}
