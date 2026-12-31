import Foundation

/// Simboluri pentru planuri de instalații, după IEC / SR EN 60617.
enum Symbols {
    /// Unghiul de text care se citește de jos sau din dreapta desenului.
    static func readable(_ a: Double) -> Double {
        var v = a
        while v > .pi / 2 - 0.01 { v -= .pi }
        while v <= -.pi / 2 - 0.01 { v += .pi }
        return v
    }

    static func device(_ kind: DeviceKind, at o: P2, normal n: P2, scale k: Double = 1, layer l: PlanLayer = .devices) -> [PlanShape] {
        // Reper local: u de-a lungul peretelui, v spre interiorul camerei.
        let t = P2(x: -n.y, y: n.x)
        func p(_ u: Double, _ v: Double) -> P2 {
            P2(x: o.x + (t.x * u + n.x * v) * k, y: o.y + (t.y * u + n.y * v) * k)
        }
        func line(_ a: (Double, Double), _ b: (Double, Double)) -> PlanShape { .line(p(a.0, a.1), p(b.0, b.1), l) }
        func label(_ s: String, _ u: Double, _ v: Double) -> PlanShape { .text(s, p(u, v), height: 0.075 * k, angle: readable(atan2(t.y, t.x)), l) }

        /// Priză: semicerc deschis spre cameră; bara tangentă arată contactul de protecție.
        func socket() -> [PlanShape] {
            let r = 0.09, c = 0.19
            let arc = (0...12).map { i -> P2 in
                let a = Double(i) / 12 * .pi
                return p(r * cos(a), c - r * sin(a))
            }
            return [line((0, 0), (0, 0.1)), line((-r, 0.1), (r, 0.1))] + zip(arc, arc.dropFirst()).map { .line($0, $1, l) }
        }
        /// Braț de întrerupător, cu liniuța de la capăt.
        func arm(_ v0: Double, _ degrees: Double, _ length: Double, tick: Double) -> [PlanShape] {
            let a = degrees * .pi / 180, c = cos(a), s = sin(a), r = 0.04
            let e = (c * length, v0 + s * length)
            return [line((c * r, v0 + s * r), e), line(e, (e.0 + s * 0.06 * tick, e.1 - c * 0.06 * tick))]
        }
        func lamp(_ v: Double) -> [PlanShape] {
            let r = 0.11, q = r * 0.7071
            return [.circle(p(0, v), r * k, l), line((-q, v - q), (q, v + q)), line((-q, v + q), (q, v - q))]
        }

        switch kind {
        case .socket: return socket()
        case .doubleSocket: return socket() + [line((-0.03, 0.03), (0.03, 0.07)), label("2", 0.15, 0.14)]
        case .socket400: return socket() + [label("3~", 0.17, 0.14)]
        case .data, .tv:
            let base = [line((0, 0), (0, 0.1)), line((-0.08, 0.1), (0.08, 0.1)), line((-0.08, 0.1), (-0.08, 0.2)), line((0.08, 0.1), (0.08, 0.2))]
            return base + [label(kind == .tv ? "TV" : "PC", 0.16, 0.14)]
        case .wallSwitch: return [.circle(p(0, 0.04), 0.04 * k, l)] + arm(0.04, 60, 0.22, tick: 1)
        case .doubleSwitch: return [.circle(p(0, 0.04), 0.04 * k, l)] + arm(0.04, 60, 0.22, tick: 1) + arm(0.04, 120, 0.22, tick: -1)
        case .twoWaySwitch: return [.circle(p(0, 0.15), 0.04 * k, l)] + arm(0.15, 60, 0.14, tick: 1) + arm(0.15, 240, 0.14, tick: 1)
        case .crossSwitch:
            return [.circle(p(0, 0.15), 0.04 * k, l)] + arm(0.15, 60, 0.14, tick: 1) + arm(0.15, 240, 0.14, tick: 1)
                + arm(0.15, 120, 0.14, tick: 1) + arm(0.15, 300, 0.14, tick: 1)
        case .pushButton: return [.circle(p(0, 0.08), 0.08 * k, l), .circle(p(0, 0.08), 0.04 * k, l)]
        case .light: return lamp(0)
        case .wallLight: return [line((0, 0), (0, 0.06))] + lamp(0.17)
        case .tubeLight: return [line((-0.3, 0), (0.3, 0)), line((-0.3, -0.06), (-0.3, 0.06)), line((0.3, -0.06), (0.3, 0.06))]
        case .junction:
            return [.fill((0..<12).map { p(0.05 * cos(Double($0) * .pi / 6), 0.05 * sin(Double($0) * .pi / 6)) }, l)]
        case .panel:
            let w = 0.25, h = 0.16
            return [line((-w, 0), (w, 0)), line((w, 0), (w, h)), line((w, h), (-w, h)), line((-w, h), (-w, 0)),
                    .fill([p(-w, 0), p(w, 0), p(w, h)], l)]
        }
    }
}

/// Schema monofilară a tabloului. O unitate de desen corespunde unui metru din plan.
enum Schematic {
    static func size(_ s: Survey) -> P2 { P2(x: max(4, 1.4 + 1.1 * Double(s.circuits.count)), y: 6.4) }

    static func build(_ s: Survey) -> [PlanShape] {
        guard !s.circuits.isEmpty else { return [] }
        var out: [PlanShape] = []
        let l = PlanLayer.schema
        let w = size(s).x
        func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) { out.append(.line(P2(x: x1, y: y1), P2(x: x2, y: y2), l)) }
        func text(_ t: String, _ x: Double, _ y: Double, _ h: Double = 0.12, vertical: Bool = false) {
            out.append(.text(t, P2(x: x, y: y), height: h, angle: vertical ? -.pi / 2 : 0, l))
        }
        /// Contact de întrerupător pe verticală, între y și y + 0,5. Crucea arată funcția de întrerupător automat.
        func contact(_ x: Double, _ y: Double, breaker: Bool) {
            line(x, y + 0.5, x - 0.17, y + 0.08)
            if breaker {
                line(x - 0.05, y - 0.05, x + 0.05, y + 0.05); line(x - 0.05, y + 0.05, x + 0.05, y - 0.05)
            } else { line(x - 0.06, y, x + 0.06, y) }
        }
        /// Numărul de conductoare de pe linie.
        func wires(_ x: Double, _ y: Double, _ n: Int) { line(x - 0.07, y + 0.06, x + 0.07, y - 0.06); text(String(n), x + 0.15, y - 0.06, 0.1) }

        let three = s.circuits.contains { $0.threePhase }
        let mid = w / 2
        text("TE \(three ? "3N~ 400/230 V" : "1N~ 230 V") 50 Hz", mid + 1, 0.12)
        line(mid, 0, mid, 0.5); wires(mid, 0.25, three ? 5 : 3)
        contact(mid, 0.5, breaker: true)
        text("Întrerupător general", mid + 0.85, 0.75, 0.11)
        line(mid, 1, mid, 1.4)
        line(0.4, 1.4, w - 0.4, 1.4); line(0.4, 1.42, w - 0.4, 1.42)

        for (i, r) in Calc.evaluateAll(s).enumerated() {
            let c = r.circuit
            let x = 1.25 + 1.1 * Double(i)
            line(x, 1.4, x, 1.7)
            contact(x, 1.7, breaker: true)
            line(x, 2.2, x, 3.0)
            text("\(c.breaker) A", x + 0.27, 1.95, 0.11)
            if c.hasRCD {
                // Transformatorul de curent diferențial și legătura spre contact.
                let e = (0...16).map { P2(x: x + 0.15 * cos(Double($0) * .pi / 8), y: 2.45 + 0.06 * sin(Double($0) * .pi / 8)) }
                for (a, b) in zip(e, e.dropFirst()) { out.append(.line(a, b, l)) }
                line(x - 0.15, 2.45, x - 0.28, 2.45); line(x - 0.28, 2.45, x - 0.28, 1.95); line(x - 0.28, 1.95, x - 0.1, 1.95)
                text("30 mA", x + 0.4, 2.47, 0.1)
            }
            wires(x, 2.8, c.threePhase ? 5 : 3)
            line(x, 3.0, x, 3.2); line(x - 0.06, 3.1, x, 3.2); line(x + 0.06, 3.1, x, 3.2)
            let cable = "\(r.wiringText) · \(Calc.num(r.cableLength, 1)) m"
            text(String(c.name.prefix(26)), x - 0.2, 4.6, 0.13, vertical: true)
            text(cable, x + 0.03, 4.6, 0.11, vertical: true)
            text("\(Calc.num(c.powerW)) W · \(Calc.num(r.current, 1)) A · ΔU \(Calc.num(r.voltageDrop, 2))%", x + 0.24, 4.6, 0.11, vertical: true)
            line(x - 0.36, 3.3, x - 0.36, 6)
            // Tipul consumatorului, cu simbolul de pe plan.
            let kind = s.devices.first { $0.circuitID == c.id && $0.kind != .junction && !$0.kind.isSwitch }?.kind
            if let kind { out += Symbols.device(kind, at: P2(x: x, y: 6.1), normal: P2(x: 0, y: 1), scale: 1.1, layer: l) }
        }
        return out
    }

    static func offset(_ s: PlanShape, dx: Double, dy: Double) -> PlanShape {
        func m(_ p: P2) -> P2 { P2(x: p.x + dx, y: p.y + dy) }
        switch s {
        case let .line(a, b, l): return .line(m(a), m(b), l)
        case let .circle(c, r, l): return .circle(m(c), r, l)
        case let .fill(p, l): return .fill(p.map(m), l)
        case let .text(t, p, h, a, l): return .text(t, m(p), height: h, angle: a, l)
        }
    }
}
