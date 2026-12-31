import Foundation

enum WallMaterial: String, Codable, CaseIterable, Identifiable {
    case brick, aac, concrete, drywall, wood
    var id: String { rawValue }
    var title: String {
        switch self {
        case .brick: return "cărămidă"
        case .aac: return "BCA"
        case .concrete: return "beton"
        case .drywall: return "gips-carton"
        case .wood: return "lemn"
        }
    }
    /// Materiale în care cablul se îngroapă în șliț.
    var needsChase: Bool { self == .brick || self == .aac || self == .concrete }
}

extension Survey {
    func material(of w: Wall) -> WallMaterial { w.material ?? defaultMaterial ?? .brick }
    func wallName(_ id: UUID?) -> String? { walls.firstIndex { $0.id == id }.map { "M\($0 + 1)" } }
}

struct EstimateLine: Identifiable, Hashable {
    enum Section: String { case materials, works }
    var section: Section
    var name: String
    var quantity: Double
    var unit: String
    /// Cheia prețului: aceeași poziție își păstrează prețul în toate releveele.
    var id: String { "\(section.rawValue)|\(name)" }
}

/// Prețurile utilizatorului, comune tuturor releveelor.
struct PriceBook: Codable, Equatable {
    var prices: [String: Double] = [:]
    var vat = 21.0
}

struct EstimateTotals {
    var materials = 0.0, works = 0.0, vat = 0.0
    var missing = 0
    var net: Double { materials + works }
    var total: Double { net + vat }
}

enum Estimate {
    static func lines(_ s: Survey) -> [EstimateLine] {
        let results = Calc.evaluateAll(s).filter { $0.deviceCount > 0 }
        var out: [EstimateLine] = []
        func put(_ sec: EstimateLine.Section, _ values: [String: Double], _ unit: String) {
            out += values.filter { $0.value > 0 }.sorted { $0.key < $1.key }.map {
                EstimateLine(section: sec, name: $0.key, quantity: unit == "m" ? ($0.value - 1e-6).rounded(.up) : $0.value, unit: unit)
            }
        }

        // Materiale
        for k in DeviceKind.allCases {
            let n = s.devices.filter { $0.kind == k }.count
            if n > 0 { out.append(EstimateLine(section: .materials, name: k.title, quantity: Double(n), unit: "buc")) }
        }
        var cable: [String: Double] = [:], tube: [String: Double] = [:], mcb: [String: Double] = [:]
        for r in results {
            let c = r.circuit
            if r.wiring == .cable {
                for l in r.cableLengths { cable["Cablu Cu \(l.cores)x\(Calc.num(c.section)) mm²", default: 0] += l.length }
            } else {
                for l in r.conductorLengths { cable["Conductor Cu \(Calc.num(c.section)) mm² \(l.name)", default: 0] += l.length }
                for l in r.tubeLengths { tube["Tub de protecție Ø\(l.size) mm", default: 0] += l.length }
            }
            mcb["\(c.hasRCD ? "Disjunctor diferențial 30 mA" : "Siguranță automată") \(c.threePhase ? "3P+N" : "1P+N") \(c.breaker) A", default: 0] += 1
        }
        put(.materials, cable, "m"); put(.materials, tube, "m"); put(.materials, mcb, "buc")

        var boxes: [String: Double] = [:], holes: [String: Double] = [:]
        for d in s.devices where d.kind.isSocket || d.kind.isSwitch || d.kind == .data || d.kind == .tv {
            guard let w = s.wall(at: d.pos) else { continue }
            let m = s.material(of: w)
            boxes["Doză de aparat pentru \(m == .drywall ? "gips-carton" : m == .wood ? "montaj pe lemn" : "zidărie")", default: 0] += 1
            holes["Execuție locaș doză în \(m.title)", default: 0] += 1
        }
        put(.materials, boxes, "buc")

        // Lucrări
        let laid = layout(s, results)
        var chase: [String: Double] = [:], lay: [String: Double] = [:]
        for (m, v) in laid.unique where m.needsChase { chase["Șliț în \(m.title), cu închidere", default: 0] += v }
        for w in Wiring.allCases {
            let part = layout(s, results.filter { $0.wiring == w })
            let what = w == .cable ? "Pozare cablu" : "Pozare tub și conductoare"
            for (m, v) in part.cable {
                let how = m.needsChase ? "în șliț" : m == .drywall ? "în perete de gips-carton" : "pe perete de lemn"
                lay["\(what) \(how)", default: 0] += v
            }
            lay["\(what) la tavan", default: 0] += part.ceiling
        }
        put(.works, chase, "m"); put(.works, holes, "buc"); put(.works, lay, "m")
        func count(_ name: String, _ test: (DeviceKind) -> Bool) {
            let n = s.devices.filter { test($0.kind) }.count
            if n > 0 { out.append(EstimateLine(section: .works, name: name, quantity: Double(n), unit: "buc")) }
        }
        count("Montaj priză sau întrerupător") { $0.isSocket || $0.isSwitch || $0 == .data || $0 == .tv }
        count("Montaj corp de iluminat") { [.light, .wallLight, .tubeLight].contains($0) }
        count("Montaj doză de derivație și legături") { $0 == .junction }
        count("Montaj tablou electric") { $0 == .panel }
        if !results.isEmpty {
            out.append(EstimateLine(section: .works, name: "Echipare și legare circuit în tablou", quantity: Double(results.count), unit: "buc"))
            out.append(EstimateLine(section: .works, name: "Verificare și măsurători pe circuit", quantity: Double(results.count), unit: "buc"))
        }
        return out
    }

    static func totals(_ lines: [EstimateLine], _ book: PriceBook) -> EstimateTotals {
        var t = EstimateTotals()
        for l in lines {
            guard let p = book.prices[l.id], p > 0 else { t.missing += 1; continue }
            if l.section == .materials { t.materials += p * l.quantity } else { t.works += p * l.quantity }
        }
        t.vat = t.net * book.vat / 100
        return t
    }

    /// Diametru orientativ, după numărul și secțiunea conductoarelor.
    static func tubeSize(_ section: Double, count: Int) -> Int {
        let sizes = [16, 20, 25, 32, 40, 50]
        let base = section <= 1.5 ? 0 : section <= 2.5 ? 1 : section <= 6 ? 2 : section <= 10 ? 3 : 4
        return sizes[min(sizes.count - 1, base + (count > 8 ? 3 : count > 5 ? 2 : count > 3 ? 1 : 0))]
    }

    /// Lungimi pe materiale. `unique` numără o singură dată porțiunile comune mai multor circuite.
    static func layout(_ s: Survey, _ results: [CircuitResult]) -> (unique: [WallMaterial: Double], cable: [WallMaterial: Double], ceiling: Double) {
        struct Key: Hashable { var wall: UUID; var column: Int? }
        var spans: [Key: [(Double, Double)]] = [:]
        var cable: [WallMaterial: Double] = [:]
        var ceiling = 0.0
        let walls = Dictionary(uniqueKeysWithValues: s.walls.map { ($0.id, $0) })
        for seg in results.flatMap(\.segments) {
            guard let id = seg.wall, let w = walls[id] else { ceiling += seg.length; continue }
            cable[s.material(of: w), default: 0] += seg.length
            let ta = seg.a.flat.dist(w.a), tb = seg.b.flat.dist(w.a)
            if seg.isVertical {
                // Coborârile la mai puțin de 5 cm una de alta intră în același șliț.
                spans[Key(wall: id, column: Int((ta / 0.05).rounded())), default: []].append((min(seg.a.h, seg.b.h), max(seg.a.h, seg.b.h)))
            } else {
                spans[Key(wall: id, column: nil), default: []].append((min(ta, tb), max(ta, tb)))
            }
        }
        var unique: [WallMaterial: Double] = [:]
        for (k, list) in spans {
            guard let w = walls[k.wall] else { continue }
            var sum = 0.0, end = -Double.infinity
            for (lo, hi) in list.sorted(by: { $0.0 < $1.0 }) where hi > end {
                sum += hi - max(lo, end)
                end = hi
            }
            unique[s.material(of: w), default: 0] += sum
        }
        return (unique, cable, ceiling)
    }

    static func warnings(_ s: Survey) -> [String] {
        let used = Set(Calc.evaluateAll(s).flatMap(\.segments).compactMap(\.wall))
        let mats = Set(s.walls.filter { used.contains($0.id) }.map { s.material(of: $0) })
        var out: [String] = []
        if mats.contains(.concrete) { out.append("Șlițuirea elementelor de rezistență din beton se face doar cu acordul inginerului structurist.") }
        if mats.contains(.wood) { out.append("Pe lemn, pozarea trebuie să respecte condițiile I7 pentru materiale combustibile.") }
        return out
    }

    static func csv(_ s: Survey, _ book: PriceBook) -> String {
        func n(_ v: Double, _ d: Int = 2) -> String { Calc.num(v, d) }
        let all = lines(s), t = totals(all, book)
        var rows: [[String]] = [["Deviz", s.name], [], ["Categorie", "Denumire", "UM", "Cantitate", "Preț unitar fără TVA (lei)", "Valoare (lei)"]]
        for l in all {
            let p = book.prices[l.id] ?? 0
            rows.append([l.section == .materials ? "Materiale" : "Lucrări", l.name, l.unit, Calc.num(l.quantity),
                         p > 0 ? n(p) : "", p > 0 ? n(p * l.quantity) : ""])
        }
        rows += [[], ["", "Total materiale", "", "", "", n(t.materials)], ["", "Total lucrări", "", "", "", n(t.works)],
                 ["", "TVA \(Calc.num(book.vat))%", "", "", "", n(t.vat)], ["", "Total cu TVA", "", "", "", n(t.total)]]
        if t.missing > 0 { rows.append(["", "Poziții fără preț, neincluse în total", "", String(t.missing)]) }
        return TextExports.table(rows)
    }
}
