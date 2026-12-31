import Foundation

/// Drumul dintre două aparate consecutive ale unui circuit.
struct RouteHop: Hashable {
    var device: Device
    var segments: [RouteSegment]
    /// Conductoare în plus față de N, PE și faze: faze comandate și conductoarele dintre comutatoare.
    var extra = 0
    var length: Double { segments.reduce(0) { $0 + $1.length } }
}

extension DeviceKind {
    var isLight: Bool { [.light, .wallLight, .tubeLight].contains(self) }
    var isStairSwitch: Bool { self == .twoWaySwitch || self == .crossSwitch }
    /// Numărul de comenzi independente.
    var gangs: Int { self == .doubleSwitch ? 2 : isSwitch ? 1 : 0 }
}

extension Survey {
    /// Corpurile comandate de o clapetă. Un singur întrerupător simplu pe circuit le comandă implicit pe toate.
    func controlled(by d: Device, gang: Int) -> [UUID] {
        let lights = devices.filter { $0.kind.isLight && $0.circuitID == d.circuitID && d.circuitID != nil }.map(\.id)
        if let c = d.controls { return gang < c.count ? c[gang].filter { lights.contains($0) } : [] }
        let switches = devices.filter { $0.kind.isSwitch && $0.circuitID == d.circuitID }
        return switches.count == 1 && d.kind.gangs == 1 && !d.kind.isStairSwitch ? lights : []
    }

    /// De exemplu „I1”, „ID1b” sau „CS1, CS2”.
    func controlText(for light: Device) -> String {
        guard light.kind.isLight else { return "" }
        return devices.filter { $0.kind.isSwitch && $0.circuitID == light.circuitID }.flatMap { d in
            (0..<d.kind.gangs).filter { controlled(by: d, gang: $0).contains(light.id) }
                .map { label(for: d) + (d.kind.gangs > 1 ? ["a", "b"][$0] : "") }
        }.joined(separator: ", ")
    }
}

enum Control {
    /// Comutatoarele cap scară și cap cruce care au corpuri comune formează un singur grup.
    static func stairGroups(_ s: Survey, _ devices: [Device]) -> [(switches: [Device], lights: Set<UUID>)] {
        var groups: [(switches: [Device], lights: Set<UUID>)] = []
        for d in devices where d.kind.isStairSwitch {
            var sw = [d], li = Set(s.controlled(by: d, gang: 0))
            guard !li.isEmpty else { continue }
            groups.removeAll { g in
                guard !g.lights.isDisjoint(with: li) else { return false }
                sw = g.switches + sw
                li.formUnion(g.lights)
                return true
            }
            groups.append((sw, li))
        }
        return groups
    }

    /// Completează numărul de conductoare suplimentare pe fiecare porțiune a unui circuit de iluminat.
    static func annotate(_ hops: [RouteHop], _ s: Survey) -> [RouteHop] {
        guard hops.contains(where: { $0.device.kind.isSwitch }) else { return hops }
        let devices = hops.map(\.device)
        // Poziția aparatului pe traseu; porțiunea i ajunge la aparatul i.
        let place = Dictionary(uniqueKeysWithValues: devices.enumerated().map { ($1.id, $0) })
        var live = -1
        var nets: [(ClosedRange<Int>, Int)] = []
        func net(_ ids: [UUID], _ count: Int, _ list: inout [(ClosedRange<Int>, Int)]) {
            let p = ids.compactMap { place[$0] }
            if let lo = p.min(), let hi = p.max(), hi > lo { list.append((lo + 1...hi, count)) }
        }
        var commanded = Set<UUID>()
        for d in devices where d.kind.isSwitch && !d.kind.isStairSwitch {
            live = max(live, place[d.id]!)
            for g in 0..<d.kind.gangs {
                let l = s.controlled(by: d, gang: g)
                commanded.formUnion(l)
                if !l.isEmpty { net([d.id] + l, 1, &nets) }
            }
        }
        let groups = stairGroups(s, devices)
        for g in groups { commanded.formUnion(g.lights) }
        // Fază permanentă: prize, corpuri necomandate și comutatoare încă nelegate.
        let grouped = Set(groups.flatMap { $0.switches.map(\.id) })
        for d in devices where d.kind != .junction && !commanded.contains(d.id) && !grouped.contains(d.id) { live = max(live, place[d.id]!) }

        func browns(_ live: Int, _ nets: [(ClosedRange<Int>, Int)]) -> [Int] {
            hops.indices.map { i in max(1, (i <= live ? 1 : 0) + nets.filter { $0.0.contains(i) }.reduce(0) { $0 + $1.1 }) }
        }
        func metres(_ b: [Int]) -> Double { zip(b, hops).reduce(0) { $0 + Double($1.0) * $1.1.length } }
        for g in groups {
            // Capetele sunt comutatoarele cap scară; crucea stă între ele.
            let ends = g.switches.filter { $0.kind == .twoWaySwitch }.sorted { place[$0.id]! < place[$1.id]! }
            let list = ends.count >= 2 ? [ends.first!, ends.last!] : [g.switches.first!, g.switches.last!]
            // Faza intră la un capăt, iar faza comandată pleacă de la celălalt. Se alege varianta mai scurtă.
            let options = [(list[0], list[1]), (list[1], list[0])].map { a, b -> (Int, [(ClosedRange<Int>, Int)]) in
                var n = nets
                net(g.switches.map(\.id), 2, &n)
                net([b.id] + g.lights, 1, &n)
                return (max(live, place[a.id]!), n)
            }
            let best = options.min { metres(browns($0.0, $0.1)) < metres(browns($1.0, $1.1)) }!
            live = best.0
            nets = best.1
        }
        return zip(hops, browns(live, nets)).map { h, b in
            var r = h
            r.extra = b - 1
            return r
        }
    }

    static func warnings(_ s: Survey, _ devices: [Device]) -> [String] {
        let switches = devices.filter { $0.kind.isSwitch }
        guard !switches.isEmpty else { return [] }
        var out: [String] = []
        for d in switches {
            let empty = (0..<d.kind.gangs).filter { s.controlled(by: d, gang: $0).isEmpty }
            if empty.count == d.kind.gangs { out.append("\(s.label(for: d)): alege corpurile pe care le comandă") }
            else if let g = empty.first { out.append("\(s.label(for: d)): clapeta \(["a", "b"][g]) nu comandă niciun corp") }
        }
        for g in stairGroups(s, devices) where g.switches.filter({ $0.kind == .twoWaySwitch }).count != 2 {
            out.append("\(g.switches.map { s.label(for: $0) }.joined(separator: ", ")): comanda din mai multe locuri cere exact două comutatoare cap scară")
        }
        for d in devices where d.kind.isLight && s.controlText(for: d).isEmpty { out.append("\(s.label(for: d)) nu este comandat de niciun întrerupător") }
        return out
    }
}
