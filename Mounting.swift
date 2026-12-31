import Foundation

/// O cotă orizontală: distanța de la aparat la un reper.
struct MountRef: Identifiable, Hashable {
    var key: String
    var title: String
    var point: P2
    var distance: Double
    var isDoor = false
    var id: String { key }
}

extension Survey {
    func wall(at p: P2, limit: Double = 0.1) -> Wall? {
        func d(_ w: Wall) -> Double { Survey.project(p, on: w).dist(p) }
        guard let w = walls.min(by: { d($0) < d($1) }), d(w) < limit else { return nil }
        return w
    }

    static func project(_ p: P2, on w: Wall) -> P2 {
        let dx = w.b.x - w.a.x, dy = w.b.y - w.a.y, l2 = dx * dx + dy * dy
        guard l2 > 0 else { return w.a }
        let t = max(0, min(1, ((p.x - w.a.x) * dx + (p.y - w.a.y) * dy) / l2))
        return P2(x: w.a.x + t * dx, y: w.a.y + t * dy)
    }

    /// Normala peretelui spre interiorul încăperii.
    func inward(_ w: Wall, at p: P2) -> P2 {
        guard w.length > 0 else { return P2(x: 0, y: 1) }
        let n = P2(x: -(w.b.y - w.a.y) / w.length, y: (w.b.x - w.a.x) / w.length)
        let plus = isInside(P2(x: p.x + n.x * 0.1, y: p.y + n.y * 0.1))
        let minus = isInside(P2(x: p.x - n.x * 0.1, y: p.y - n.y * 0.1))
        if plus != minus { return plus ? n : P2(x: -n.x, y: -n.y) }
        let c = bounds.center
        return (c.x - p.x) * n.x + (c.y - p.y) * n.y >= 0 ? n : P2(x: -n.x, y: -n.y)
    }

    /// Un loc din interior, de unde începe turul virtual.
    var startPoint: P2 {
        let c = bounds.center
        if isInside(c) { return c }
        guard let w = walls.max(by: { $0.length < $1.length }) else { return c }
        let m = P2(x: (w.a.x + w.b.x) / 2, y: (w.a.y + w.b.y) / 2), n = inward(w, at: m)
        return P2(x: m.x + n.x * 0.8, y: m.y + n.y * 0.8)
    }

    private func isInside(_ p: P2) -> Bool {
        // Număr de intersecții cu o semidreaptă oblică, ca să nu treacă prin colțuri.
        let d = P2(x: 0.9211, y: 0.3894)
        var n = 0
        for w in walls {
            let e = P2(x: w.b.x - w.a.x, y: w.b.y - w.a.y), q = P2(x: w.a.x - p.x, y: w.a.y - p.y)
            let den = d.x * e.y - d.y * e.x
            guard abs(den) > 1e-9 else { continue }
            let t = (q.x * e.y - q.y * e.x) / den, u = (q.x * d.y - q.y * d.x) / den
            if t > 0, u >= 0, u < 1 { n += 1 }
        }
        return n % 2 == 1
    }

    /// Golurile aflate pe perete.
    func openings(on w: Wall) -> [Opening] {
        openings.filter { Survey.project($0.a, on: w).dist($0.a) < 0.25 && Survey.project($0.b, on: w).dist($0.b) < 0.25 }
    }

    /// Reperele posibile pentru un aparat, de la cel mai apropiat.
    func references(for d: Device) -> [MountRef] {
        let p = d.pos
        if d.kind.snapsToWall {
            guard let w = wall(at: p) else { return [] }
            let n = inward(w, at: p)
            // Dreapta celui care stă în cameră cu fața la perete.
            let right = P2(x: n.y, y: -n.x)
            func side(_ q: P2) -> String { (q.x - p.x) * right.x + (q.y - p.y) * right.y >= 0 ? "dreapta" : "stânga" }
            var out = [("a", w.a), ("b", w.b)].map { k, q in
                MountRef(key: "\(w.id):\(k)", title: "colț \(side(q))", point: q, distance: q.dist(p))
            }
            for o in openings(on: w) {
                let q = [("a", Survey.project(o.a, on: w)), ("b", Survey.project(o.b, on: w))].min { $0.1.dist(p) < $1.1.dist(p) }!
                let name = o.kind == .door ? "tocul ușii" : o.kind == .window ? "marginea ferestrei" : "marginea golului"
                out.append(MountRef(key: "\(o.id):\(q.0)", title: "\(name), \(side(q.1))", point: q.1,
                                    distance: q.1.dist(p), isDoor: o.kind == .door))
            }
            return out.sorted { $0.distance < $1.distance }
        }
        let near = walls.compactMap { w -> (Wall, MountRef)? in
            guard w.length > 0.2 else { return nil }
            let q = Survey.project(p, on: w)
            // Doar pereții pe care aparatul cade perpendicular.
            guard abs((p.x - q.x) * (w.b.x - w.a.x) + (p.y - q.y) * (w.b.y - w.a.y)) < 0.01 * w.length else { return nil }
            let dx = q.x - p.x, dy = q.y - p.y
            let name = abs(dx) > abs(dy) ? (dx > 0 ? "dreapta" : "stânga") : (dy > 0 ? "de jos" : "de sus")
            return (w, MountRef(key: "\(w.id):p", title: "peretele \(name) pe plan", point: q, distance: q.dist(p)))
        }.sorted { $0.1.distance < $1.1.distance }
        guard let first = near.first else { return [] }
        let u = P2(x: (first.0.b.x - first.0.a.x) / first.0.length, y: (first.0.b.y - first.0.a.y) / first.0.length)
        let second = near.dropFirst().first { w, _ in
            abs(((w.b.x - w.a.x) * u.x + (w.b.y - w.a.y) * u.y) / w.length) < 0.7
        }
        return [first.1] + (second.map { [$0.1] } ?? [])
    }

    /// Cotele afișate: una pe perete, două pentru aparatele din tavan.
    func mountDims(for d: Device) -> [MountRef] {
        let all = references(for: d)
        guard d.kind.snapsToWall else { return all }
        if let r = all.first(where: { $0.key == d.refKey }) { return [r] }
        if d.kind.isSwitch, let door = all.first(where: { $0.isDoor }) { return [door] }
        return Array(all.prefix(1))
    }

    /// Mută aparatul la distanța cerută de reper, pe aceeași parte.
    func moved(_ d: Device, from r: MountRef, to distance: Double) -> Device {
        var u = P2(x: d.pos.x - r.point.x, y: d.pos.y - r.point.y)
        var l = hypot(u.x, u.y)
        if l < 0.001, let w = wall(at: d.pos) {
            // Aparatul este chiar pe reper: pornește spre mijlocul peretelui.
            u = P2(x: (w.a.x + w.b.x) / 2 - r.point.x, y: (w.a.y + w.b.y) / 2 - r.point.y)
            l = hypot(u.x, u.y)
        }
        guard l > 0.001 else { return d }
        var out = d
        out.pos = P2(x: r.point.x + u.x / l * distance, y: r.point.y + u.y / l * distance)
        if d.kind.snapsToWall { out.pos = snapped(out.pos, limit: 100) }
        return out
    }

    /// Verificări de montaj, cu articolul din I7-2011 (modificat prin Ordinul 959/2023).
    func mountWarnings(for d: Device) -> [String] {
        var out: [String] = []
        if d.kind.isSwitch, d.height < 0.6 || d.height > 1.5 {
            out.append("I7 art. 5.4.22 recomandă 0,6–1,5 m de la pardoseala finită")
        }
        if d.kind.isSocket, d.height <= use.socketMin {
            out.append("I7 art. 5.4.25 recomandă peste \(Calc.num(use.socketMin, 1)) m de la pardoseala finită")
        }
        if d.kind == .panel, d.height > use.panelTopMax {
            out.append("I7 art. 5.3.3.21: latura de sus la cel mult \(Calc.num(use.panelTopMax, 1)) m")
        }
        if d.height > ceiling + 0.001 { out.append("Înălțimea depășește tavanul") }
        if d.kind.snapsToWall {
            if let w = wall(at: d.pos) {
                for o in openings(on: w) where d.height > o.sill && d.height < o.sill + o.height {
                    let a = Survey.project(o.a, on: w), b = Survey.project(o.b, on: w)
                    if a.dist(d.pos) + b.dist(d.pos) < a.dist(b) + 0.001 {
                        out.append(o.kind == .door ? "Aparatul cade în golul ușii" : o.kind == .window ? "Aparatul cade în golul ferestrei" : "Aparatul cade într-un gol")
                    }
                }
            } else { out.append("Aparatul nu este pe un perete") }
        }
        return out
    }
}
