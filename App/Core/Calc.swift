import Foundation

struct CircuitResult: Identifiable {
    var circuit: Circuit
    var deviceCount: Int
    /// Ordinea de parcurgere: tabloul, apoi aparatele.
    var path: [P2]
    /// Lungimea traseului fără rezervă, în metri.
    var routeLength: Double
    /// Lungimea de cumpărat, cu rezervă și capete.
    var cableLength: Double
    var current: Double
    var voltageDrop: Double
    var warnings: [String]
    var id: UUID { circuit.id }
}

struct MaterialLine: Identifiable {
    var name: String
    var quantity: Double
    var unit: String
    var id: String { name }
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

    static func evaluate(_ c: Circuit, in s: Survey) -> CircuitResult {
        let devices = s.devices.filter { $0.circuitID == c.id && $0.kind != .panel }
        let panel = s.devices.first { $0.kind == .panel }
        var warnings: [String] = []
        var path: [P2] = []
        var route = 0.0
        var cable = 0.0

        if let panel, !devices.isEmpty {
            let level = s.ceiling - s.settings.ceilingOffset
            var rest = devices
            var at = panel.pos
            path = [at]
            route = abs(level - panel.height)
            while !rest.isEmpty {
                let i = rest.indices.min { walk(at, rest[$0].pos) < walk(at, rest[$1].pos) }!
                let d = rest.remove(at: i)
                // Coborâre la fiecare aparat și urcare înapoi dacă circuitul continuă.
                route += walk(at, d.pos) + abs(level - d.height) * (rest.isEmpty ? 1 : 2)
                at = d.pos
                path.append(at)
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
        return CircuitResult(circuit: c, deviceCount: devices.count, path: path, routeLength: route,
                             cableLength: cable, current: i, voltageDrop: drop, warnings: warnings)
    }

    static func evaluateAll(_ s: Survey) -> [CircuitResult] { s.circuits.map { evaluate($0, in: s) } }

    /// Distanță în unghi drept, paralelă cu pereții.
    static func walk(_ a: P2, _ b: P2) -> Double { abs(a.x - b.x) + abs(a.y - b.y) }

    static func materials(_ s: Survey) -> [MaterialLine] {
        var lines: [MaterialLine] = []
        for k in DeviceKind.allCases {
            let n = s.devices.filter { $0.kind == k }.count
            if n > 0 { lines.append(MaterialLine(name: k.title, quantity: Double(n), unit: "buc")) }
        }
        var cable: [String: Double] = [:]
        var mcb: [String: Double] = [:]
        for r in evaluateAll(s) where r.deviceCount > 0 {
            let c = r.circuit
            cable["Cablu Cu \(c.threePhase ? 5 : 3)x\(num(c.section)) mm²", default: 0] += r.cableLength
            mcb["Siguranță automată \(c.threePhase ? "3P+N" : "1P+N") \(c.breaker) A", default: 0] += 1
        }
        lines += cable.sorted { $0.key < $1.key }.map { MaterialLine(name: $0.key, quantity: $0.value.rounded(.up), unit: "m") }
        lines += mcb.sorted { $0.key < $1.key }.map { MaterialLine(name: $0.key, quantity: $0.value, unit: "buc") }
        return lines
    }

    /// Număr cu virgulă zecimală. Fără `digits` se elimină zecimalele inutile.
    static func num(_ v: Double, _ digits: Int? = nil) -> String {
        let t: String
        if let digits { t = String(format: "%.\(digits)f", v) }
        else { t = v == v.rounded() ? String(Int(v)) : String(v) }
        return t.replacingOccurrences(of: ".", with: ",")
    }
}
