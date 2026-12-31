import Foundation

enum PlanLayer: String, CaseIterable {
    case walls = "PERETI", doors = "USI", windows = "FERESTRE", dims = "COTE"
    case devices = "APARATE", routes = "TRASEE"
}

/// Forme simple, în metri, folosite la fel pe ecran, în PDF și în DXF.
enum PlanShape {
    case line(P2, P2, PlanLayer)
    case circle(P2, Double, PlanLayer)
    /// Text centrat; unghiul este în radiani, în sensul acelor de ceas pe ecran.
    case text(String, P2, height: Double, angle: Double, PlanLayer)
}

enum PlanShapes {
    static let deviceRadius = 0.13

    static func build(_ s: Survey, routes: Bool = true, dims: Bool = true) -> [PlanShape] {
        var out: [PlanShape] = []
        let c = s.bounds.center

        for w in s.walls {
            for (a, b) in solidParts(of: w, openings: s.openings) { out.append(.line(a, b, .walls)) }
            guard dims, w.length >= 0.3 else { continue }
            let mid = P2(x: (w.a.x + w.b.x) / 2, y: (w.a.y + w.b.y) / 2)
            var n = P2(x: -(w.b.y - w.a.y) / w.length, y: (w.b.x - w.a.x) / w.length)
            if (mid.x - c.x) * n.x + (mid.y - c.y) * n.y < 0 { n = P2(x: -n.x, y: -n.y) }
            var ang = atan2(w.b.y - w.a.y, w.b.x - w.a.x)
            if ang > .pi / 2 + 0.01 { ang -= .pi }
            if ang <= -.pi / 2 + 0.01 { ang += .pi }
            out.append(.text(Calc.num(w.length, 2), P2(x: mid.x + n.x * 0.25, y: mid.y + n.y * 0.25),
                             height: 0.15, angle: ang, .dims))
        }

        for o in s.openings {
            let len = o.a.dist(o.b)
            guard len > 0 else { continue }
            let u = P2(x: (o.b.x - o.a.x) / len, y: (o.b.y - o.a.y) / len)
            let n = P2(x: -u.y, y: u.x)
            switch o.kind {
            case .door:
                // Foaia ușii deschisă la 90° și arcul ei. Sensul de deschidere este convențional.
                let side: Double = (c.x - o.a.x) * n.x + (c.y - o.a.y) * n.y >= 0 ? 1 : -1
                func pt(_ t: Double) -> P2 {
                    P2(x: o.a.x + len * (u.x * cos(t) + side * n.x * sin(t)),
                       y: o.a.y + len * (u.y * cos(t) + side * n.y * sin(t)))
                }
                out.append(.line(o.a, pt(.pi / 2), .doors))
                for i in 0..<8 { out.append(.line(pt(.pi / 16 * Double(i)), pt(.pi / 16 * Double(i + 1)), .doors)) }
            case .window:
                for k in [-0.05, 0.05] {
                    out.append(.line(P2(x: o.a.x + n.x * k, y: o.a.y + n.y * k),
                                     P2(x: o.b.x + n.x * k, y: o.b.y + n.y * k), .windows))
                }
            case .passage: break
            }
        }

        if routes {
            for r in Calc.evaluateAll(s) {
                for (a, b) in zip(r.path, r.path.dropFirst()) {
                    let corner = P2(x: b.x, y: a.y)
                    if a.dist(corner) > 0.001 { out.append(.line(a, corner, .routes)) }
                    if corner.dist(b) > 0.001 { out.append(.line(corner, b, .routes)) }
                }
            }
        }

        for d in s.devices {
            out.append(.circle(d.pos, deviceRadius, .devices))
            out.append(.text(s.label(for: d), d.pos, height: 0.1, angle: 0, .devices))
        }
        return out
    }

    /// Porțiunile pline ale peretelui, fără uși, ferestre și goluri.
    static func solidParts(of w: Wall, openings: [Opening]) -> [(P2, P2)] {
        let len = w.length
        guard len > 0 else { return [] }
        let u = P2(x: (w.b.x - w.a.x) / len, y: (w.b.y - w.a.y) / len)
        func along(_ p: P2) -> Double { (p.x - w.a.x) * u.x + (p.y - w.a.y) * u.y }
        func off(_ p: P2) -> Double { abs((p.x - w.a.x) * -u.y + (p.y - w.a.y) * u.x) }
        let gaps = openings.compactMap { o -> (Double, Double)? in
            guard off(o.a) < 0.25, off(o.b) < 0.25 else { return nil }
            let t = [along(o.a), along(o.b)].sorted()
            let lo = max(0, t[0]), hi = min(len, t[1])
            return hi > lo ? (lo, hi) : nil
        }.sorted { $0.0 < $1.0 }
        var parts: [(Double, Double)] = []
        var at = 0.0
        for g in gaps {
            if g.0 > at + 0.001 { parts.append((at, g.0)) }
            at = max(at, g.1)
        }
        if at < len - 0.001 { parts.append((at, len)) }
        return parts.map { p in
            (P2(x: w.a.x + u.x * p.0, y: w.a.y + u.y * p.0), P2(x: w.a.x + u.x * p.1, y: w.a.y + u.y * p.1))
        }
    }
}
