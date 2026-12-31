import Foundation

enum PlanLayer: String, CaseIterable {
    case walls = "PERETI", doors = "USI", windows = "FERESTRE", dims = "COTE"
    case devices = "APARATE", mounting = "COTE_APARATE", routes = "TRASEE", schema = "SCHEMA"
}

/// Forme simple, în metri, folosite la fel pe ecran, în PDF și în DXF.
enum PlanShape {
    case line(P2, P2, PlanLayer)
    case circle(P2, Double, PlanLayer)
    /// Poligon convex plin.
    case fill([P2], PlanLayer)
    /// Text centrat; unghiul este în radiani, în sensul acelor de ceas pe ecran.
    case text(String, P2, height: Double, angle: Double, PlanLayer)
}

enum PlanShapes {
    static func build(_ s: Survey, routes: Bool = true, dims: Bool = true, mounting: Bool = true) -> [PlanShape] {
        var out: [PlanShape] = []
        let c = s.bounds.center

        for (index, w) in s.walls.enumerated() {
            for (a, b) in solidParts(of: w, openings: s.openings) { out.append(.line(a, b, .walls)) }
            guard dims, w.length >= 0.3 else { continue }
            let mid = P2(x: (w.a.x + w.b.x) / 2, y: (w.a.y + w.b.y) / 2)
            var n = P2(x: -(w.b.y - w.a.y) / w.length, y: (w.b.x - w.a.x) / w.length)
            if (mid.x - c.x) * n.x + (mid.y - c.y) * n.y < 0 { n = P2(x: -n.x, y: -n.y) }
            var ang = atan2(w.b.y - w.a.y, w.b.x - w.a.x)
            if ang > .pi / 2 + 0.01 { ang -= .pi }
            if ang <= -.pi / 2 + 0.01 { ang += .pi }
            out.append(.text("M\(index + 1) · \(Calc.num(w.length, 2))", P2(x: mid.x + n.x * 0.25, y: mid.y + n.y * 0.25),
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
            for (i, r) in Calc.evaluateAll(s).enumerated() {
                // Circuitele se decalează spre interior, ca să se vadă separat lângă perete.
                let shift = 0.07 + 0.045 * Double(i % 5)
                for g in r.segments where !g.isVertical {
                    var a = g.a.flat, b = g.b.flat
                    if let w = s.walls.first(where: { $0.id == g.wall }) {
                        let n = s.inward(w, at: P2(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
                        a = P2(x: a.x + n.x * shift, y: a.y + n.y * shift); b = P2(x: b.x + n.x * shift, y: b.y + n.y * shift)
                    }
                    out.append(.line(a, b, .routes))
                }
            }
        }

        // Pe planurile mari simbolurile cresc, ca să rămână lizibile.
        let k = max(1, min(2.2, max(s.bounds.width, s.bounds.height) / 7))
        var used: [UUID: Int] = [:]
        for d in s.devices {
            let w = d.kind.snapsToWall ? s.wall(at: d.pos) : nil
            let n = w.map { s.inward($0, at: d.pos) } ?? P2(x: 0, y: -1)
            out += Symbols.device(d.kind, at: d.pos, normal: n, scale: k)
            func off(_ v: Double) -> P2 { P2(x: d.pos.x + n.x * v * k, y: d.pos.y + n.y * v * k) }
            var name = off(0.34), level = off(0.47)
            let angle = w == nil ? 0 : Symbols.readable(atan2(n.x, -n.y))
            if w == nil {
                // La aparatele din tavan textul stă în partea opusă cotelor.
                var v = P2(x: 0, y: 0)
                for r in s.mountDims(for: d) where r.distance > 0 {
                    v.x -= (r.point.x - d.pos.x) / r.distance; v.y -= (r.point.y - d.pos.y) / r.distance
                }
                if v.x == 0 && v.y == 0 { v = P2(x: 1, y: 1) }
                name = P2(x: d.pos.x + v.x * 0.27 * k, y: d.pos.y + (v.y * 0.2 - 0.06) * k)
                level = P2(x: name.x, y: name.y + 0.12 * k)
            }
            let by = s.controlText(for: d)
            out.append(.text(s.label(for: d) + (by.isEmpty ? "" : " (\(by))"), name, height: 0.09 * k, angle: angle, .devices))
            guard mounting else { continue }
            out.append(.text("h=\(Calc.num(d.height, 2))", level, height: 0.075 * k, angle: angle, .mounting))
            if let w, let r = s.mountDims(for: d).first, r.distance > 0.005 {
                // Liniile de cotă de pe același perete se decalează.
                let row = used[w.id, default: 0]
                used[w.id] = row + 1
                let e = 0.62 + 0.17 * Double(row % 4)
                dimension(r.point, d.pos, normal: n, offset: e * k, scale: k, r.distance, &out)
            } else if w == nil {
                for r in s.mountDims(for: d) where r.distance > 0.3 {
                    dimension(r.point, d.pos, normal: P2(x: 0, y: 0), offset: 0, scale: k, r.distance, &out)
                }
            }
        }
        return out
    }

    private static func dimension(_ a: P2, _ b: P2, normal n: P2, offset: Double, scale k: Double,
                                  _ value: Double, _ out: inout [PlanShape]) {
        func up(_ p: P2, _ v: Double) -> P2 { P2(x: p.x + n.x * v, y: p.y + n.y * v) }
        let p = up(a, offset), q = up(b, offset), l = p.dist(q)
        guard l > 0 else { return }
        out.append(.line(p, q, .mounting))
        if offset > 0 { out.append(.line(a, up(a, offset + 0.05 * k), .mounting)) }
        let u = P2(x: (q.x - p.x) / l, y: (q.y - p.y) / l), t = 0.035 * k
        for e in [p, q] {
            out.append(.line(P2(x: e.x - (u.x + u.y) * t, y: e.y - (u.y - u.x) * t),
                             P2(x: e.x + (u.x + u.y) * t, y: e.y + (u.y - u.x) * t), .mounting))
        }
        let ang = Symbols.readable(atan2(u.y, u.x))
        // Textul stă deasupra liniei, în sensul citirii.
        let v = P2(x: sin(ang) * 0.065 * k, y: -cos(ang) * 0.065 * k)
        out.append(.text(Calc.num(value, 2), P2(x: (p.x + q.x) / 2 + v.x, y: (p.y + q.y) / 2 + v.y),
                         height: 0.075 * k, angle: ang, .mounting))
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
