import Foundation

struct V3: Codable, Hashable {
    var x: Double, y: Double, z: Double
    static func + (a: V3, b: V3) -> V3 { V3(x: a.x + b.x, y: a.y + b.y, z: a.z + b.z) }
    static func * (a: V3, k: Double) -> V3 { V3(x: a.x * k, y: a.y * k, z: a.z * k) }
}

/// Legătura dintre plan și spațiul AR (y în sus). Unghiul este cel din `P2.rotated`.
struct Alignment: Codable, Hashable {
    var angle = 0.0
    var origin = V3(x: 0, y: 0, z: 0)

    func world(_ p: P3) -> V3 {
        let q = p.flat.rotated(angle)
        return V3(x: q.x + origin.x, y: p.h + origin.y, z: q.y + origin.z)
    }
    func plan(_ v: V3) -> P3 {
        P3(P2(x: v.x - origin.x, y: v.z - origin.z).rotated(-angle), v.y - origin.y)
    }

    /// Potrivește un perete din plan peste două puncte măsurate în AR. Eroarea este diferența de lungime.
    static func fit(_ a: P2, _ b: P2, to wa: V3, _ wb: V3) -> (Alignment, error: Double)? {
        let lp = a.dist(b), lw = hypot(wb.x - wa.x, wb.z - wa.z)
        guard lp > 0.2, lw > 0.2 else { return nil }
        var r = Alignment()
        r.angle = atan2(wb.z - wa.z, wb.x - wa.x) - atan2(b.y - a.y, b.x - a.x)
        // Mijlocul peretelui se suprapune, ca eroarea să se împartă la ambele capete.
        let m = P2(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2).rotated(r.angle)
        r.origin = V3(x: (wa.x + wb.x) / 2 - m.x, y: (wa.y + wb.y) / 2, z: (wa.z + wb.z) / 2 - m.y)
        return (r, abs(lp - lw))
    }

    /// Reglaj fin în jurul unui punct din plan.
    func adjusted(move: V3 = V3(x: 0, y: 0, z: 0), turn: Double = 0, around p: P2) -> Alignment {
        var r = self
        let before = world(P3(p, 0))
        r.angle += turn
        let after = r.world(P3(p, 0))
        r.origin = r.origin + V3(x: before.x - after.x, y: 0, z: before.z - after.z) + move
        return r
    }
}

extension Survey {
    /// Unde lovește o rază (în spațiul AR) peretele sau tavanul.
    func hit(origin o: V3, direction d: V3, ceilingOnly: Bool, _ al: Alignment) -> P3? {
        let a = al.plan(o), e = al.plan(o + d)
        let dir = (x: e.x - a.x, y: e.y - a.y, h: e.h - a.h)
        func at(_ t: Double) -> P3 { P3(P2(x: a.x + dir.x * t, y: a.y + dir.y * t), a.h + dir.h * t) }
        if ceilingOnly {
            guard dir.h > 1e-6 else { return nil }
            let t = (ceiling - a.h) / dir.h
            return t > 0 ? at(t) : nil
        }
        var best: Double?
        for w in walls {
            let wx = w.b.x - w.a.x, wy = w.b.y - w.a.y
            let den = dir.x * wy - dir.y * wx
            guard abs(den) > 1e-9 else { continue }
            let qx = w.a.x - a.x, qy = w.a.y - a.y
            let t = (qx * wy - qy * wx) / den, u = (qx * dir.y - qy * dir.x) / den
            guard t > 0.01, u >= 0, u <= 1, t < best ?? .infinity else { continue }
            let h = at(t).h
            if h >= 0, h <= max(w.height, ceiling) { best = t }
        }
        return best.map(at)
    }
}
