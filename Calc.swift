import Foundation

struct CircuitResult: Identifiable {
    var circuit: Circuit
    var deviceCount: Int
    /// Drumurile dintre aparate, în ordine, din tablou spre ultimul aparat.
    var hops: [RouteHop]
    var segments: [RouteSegment] { hops.flatMap(\.segments) }
    /// Lungimea traseului fără rezervă, în metri.
    var routeLength: Double
    /// Lungimea de cumpărat, cu rezervă și capete.
    var cableLength: Double
    var current: Double
    var voltageDrop: Double
    var warnings: [String]
    var wiring: Wiring
    /// Rezerva și capetele adăugate la fiecare drum.
    var settings = RouteSettings()

    var baseCores: Int { circuit.threePhase ? 5 : 3 }
    private func bought(_ h: RouteHop) -> Double { h.length * (1 + settings.reservePercent / 100) + 2 * settings.endAllowance }

    /// Metri de cumpărat din fiecare conductor.
    var conductorLengths: [(name: String, length: Double)] {
        let extra = hops.reduce(0) { $0 + Double($1.extra) * bought($1) }
        return circuit.conductors.map { ($0, cableLength) } + (extra > 0 ? [("negru (comandă)", extra)] : [])
    }
    /// Metri de cablu, pe număr de conductoare.
    var cableLengths: [(cores: Int, length: Double)] {
        var sum: [Int: Double] = [:]
        for h in hops {
            var n = baseCores + h.extra
            while n > 7 { sum[7, default: 0] += bought(h); n -= 7 }
            if n > 0 { sum[[3, 4, 5, 7].first { $0 >= n }!, default: 0] += bought(h) }
        }
        return sum.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
    /// Metri de tub, pe diametre.
    var tubeLengths: [(size: Int, length: Double)] {
        var sum: [Int: Double] = [:]
        for h in hops { sum[Estimate.tubeSize(circuit.section, count: baseCores + h.extra), default: 0] += h.length * (1 + settings.reservePercent / 100) }
        return sum.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
    /// De exemplu „3x2,5 mm² în tub Ø20” sau „cablu 3x2,5 mm²”.
    var wiringText: String {
        let most = baseCores + (hops.map(\.extra).max() ?? 0)
        let size = "\(most > baseCores ? "\(baseCores)–\(most)" : "\(baseCores)")x\(Calc.num(circuit.section)) mm²"
        if wiring == .cable { return "cablu \(size)" }
        let tubes = tubeLengths.isEmpty ? [Estimate.tubeSize(circuit.section, count: baseCores)] : tubeLengths.map(\.size)
        return "\(size) în tub \(tubes.map { "Ø\($0)" }.joined(separator: "/"))"
    }
    /// Lungimile, scrise pe scurt.
    var lengthsText: String {
        wiring == .cable
            ? cableLengths.map { "cablu \($0.cores)x\(Calc.num(circuit.section)): \(Calc.num($0.length, 1)) m" }.joined(separator: ", ")
            : conductorLengths.map { "\($0.name) \(Calc.num($0.length, 1)) m" }.joined(separator: ", ")
    }
    var id: UUID { circuit.id }
}

enum Calc {
    /// Rezistivitatea cuprului la aproximativ 70 °C, în Ω·mm²/m.
    static let rho = 0.0225
    static let sections: [Double] = [1.5, 2.5, 4, 6, 10, 16]
    static let breakers = [6, 10, 16, 20, 25, 32, 40, 50, 63]

    /// Curent admisibil orientativ: cablu Cu/PVC în tub, în perete izolant (metoda A2), 30 °C.
    static func admissibleCurrent(section: Double, threePhase: Bool) -> Double {
        let one: [Double: Double] = [1.5: 14, 2.5: 18.5, 4: 25, 6: 32, 10: 43, 16: 57]
        let three: [Double: Double] = [1.5: 13, 2.5: 17.5, 4: 23, 6: 29, 10: 39, 16: 52]
        return (threePhase ? three : one)[section] ?? 0
    }

    static func current(_ c: Circuit) -> Double {
        c.threePhase ? c.powerW / (3.0.squareRoot() * 400) : c.powerW / 230
    }

    /// Căderea de tensiune în procente, cu toată puterea la capătul circuitului și cos φ = 1.
    static func voltageDrop(_ c: Circuit, length: Double) -> Double {
        guard c.section > 0 else { return 0 }
        let i = current(c)
        let k = c.threePhase ? 3.0.squareRoot() : 2.0
        return k * rho * length * i / c.section / (c.threePhase ? 400 : 230) * 100
    }

    static func evaluate(_ c: Circuit, in s: Survey, net: RouteNet? = nil) -> CircuitResult {
        let devices = s.devices.filter { $0.circuitID == c.id && $0.kind != .panel }
        let panel = s.devices.first { $0.kind == .panel }
        var warnings: [String] = []
        var hops: [RouteHop] = []
        var route = 0.0
        var cable = 0.0

        if let panel, !devices.isEmpty {
            hops = Control.annotate((net ?? RouteNet(s)).route(from: panel, through: devices), s)
            route = hops.reduce(0) { $0 + $1.length }
            for name in crossedOpenings(hops.flatMap(\.segments), s) {
                warnings.append("Traseul trece printr-un gol pe \(name). Verifică distanța sub tavan.")
            }
            cable = route * (1 + s.settings.reservePercent / 100)
                + Double(2 * devices.count) * s.settings.endAllowance
        } else if panel == nil {
            warnings.append("Pune tabloul electric pe plan")
        } else {
            warnings.append("Niciun aparat pe circuit")
        }

        let i = current(c)
        let iz = admissibleCurrent(section: c.section, threePhase: c.threePhase)
        let drop = voltageDrop(c, length: route)
        if i > Double(c.breaker) {
            warnings.append("Curentul \(num(i, 1)) A depășește siguranța de \(c.breaker) A")
        }
        if Double(c.breaker) > iz {
            warnings.append("Siguranța de \(c.breaker) A depășește curentul admisibil orientativ de \(num(iz, 1)) A pentru \(num(c.section)) mm²")
        }
        if drop > c.type.dropLimit {
            warnings.append("Cădere de tensiune \(num(drop, 2))%, peste limita de \(num(c.type.dropLimit))%")
        }
        if c.type == .lighting, c.powerW > (c.threePhase ? 8000 : 3000) {
            warnings.append("I7 art. 5.4.5 recomandă cel mult \(c.threePhase ? 8 : 3) kW pe circuitul de iluminat")
        }
        warnings += Control.warnings(s, devices)
        return CircuitResult(circuit: c, deviceCount: devices.count, hops: hops, routeLength: route,
                             cableLength: cable, current: i, voltageDrop: drop, warnings: warnings,
                             wiring: c.wiring ?? s.defaultWiring ?? .conductors, settings: s.settings)
    }

    static func evaluateAll(_ s: Survey) -> [CircuitResult] {
        let net = RouteNet(s)
        return s.circuits.map { evaluate($0, in: s, net: net) }
    }

    /// Pereții pe care traseul orizontal trece prin golul unei uși sau ferestre.
    private static func crossedOpenings(_ segments: [RouteSegment], _ s: Survey) -> [String] {
        var out: [String] = []
        for seg in segments where !seg.isVertical {
            guard let w = s.walls.first(where: { $0.id == seg.wall }), let name = s.wallName(w.id), !out.contains(name) else { continue }
            let lo = min(seg.a.flat.dist(w.a), seg.b.flat.dist(w.a)), hi = max(seg.a.flat.dist(w.a), seg.b.flat.dist(w.a))
            for o in s.openings(on: w) where seg.a.h > o.sill && seg.a.h < o.sill + o.height {
                let t = [Survey.project(o.a, on: w).dist(w.a), Survey.project(o.b, on: w).dist(w.a)].sorted()
                if min(hi, t[1]) - max(lo, t[0]) > 0.02 { out.append(name); break }
            }
        }
        return out
    }

    /// Număr cu virgulă zecimală. Fără `digits` se elimină zecimalele inutile.
    static func num(_ v: Double, _ digits: Int? = nil) -> String {
        let t: String
        if let digits { t = String(format: "%.\(digits)f", v) }
        else { t = v == v.rounded() ? String(Int(v)) : String(v) }
        return t.replacingOccurrences(of: ".", with: ",")
    }
}
