import Foundation

enum TextExports {
    /// DXF R12, în metri. Axa y este inversată, fiindcă în CAD crește în sus.
    static func dxf(_ s: Survey) -> String {
        var t: [String] = []
        func put(_ code: Int, _ v: String) { t.append(String(code)); t.append(v) }
        func f(_ v: Double) -> String { String(format: "%.4f", v) }
        let b = s.bounds
        put(0, "SECTION"); put(2, "HEADER")
        put(9, "$ACADVER"); put(1, "AC1009")
        put(9, "$EXTMIN"); put(10, f(b.minX)); put(20, f(-b.maxY)); put(30, "0.0")
        put(9, "$EXTMAX"); put(10, f(b.maxX)); put(20, f(-b.minY)); put(30, "0.0")
        put(0, "ENDSEC")
        put(0, "SECTION"); put(2, "TABLES")
        put(0, "TABLE"); put(2, "LTYPE"); put(70, "1")
        put(0, "LTYPE"); put(2, "CONTINUOUS"); put(70, "0"); put(3, "Solid line"); put(72, "65"); put(73, "0"); put(40, "0.0")
        put(0, "ENDTAB")
        let colors: [PlanLayer: Int] = [.walls: 7, .doors: 3, .windows: 5, .dims: 8, .devices: 1, .mounting: 9, .routes: 6, .schema: 7]
        put(0, "TABLE"); put(2, "LAYER"); put(70, String(PlanLayer.allCases.count))
        for l in PlanLayer.allCases {
            put(0, "LAYER"); put(2, l.rawValue); put(70, "0"); put(62, String(colors[l]!)); put(6, "CONTINUOUS")
        }
        put(0, "ENDTAB"); put(0, "ENDSEC")
        put(0, "SECTION"); put(2, "ENTITIES")
        // Schema monofilară stă la dreapta planului.
        let diagram = Schematic.build(s).map { Schematic.offset($0, dx: b.maxX + 2, dy: b.minY) }
        for shape in PlanShapes.build(s) + diagram {
            switch shape {
            case let .line(p, q, l):
                put(0, "LINE"); put(8, l.rawValue)
                put(10, f(p.x)); put(20, f(-p.y)); put(30, "0.0")
                put(11, f(q.x)); put(21, f(-q.y)); put(31, "0.0")
            case let .circle(p, r, l):
                put(0, "CIRCLE"); put(8, l.rawValue)
                put(10, f(p.x)); put(20, f(-p.y)); put(30, "0.0"); put(40, f(r))
            case let .fill(pts, l):
                for i in 1..<max(1, pts.count - 1) {
                    put(0, "SOLID"); put(8, l.rawValue)
                    for (n, p) in [pts[0], pts[i], pts[i + 1], pts[i + 1]].enumerated() {
                        put(10 + n, f(p.x)); put(20 + n, f(-p.y)); put(30 + n, "0.0")
                    }
                }
            case let .text(str, p, h, ang, l):
                put(0, "TEXT"); put(8, l.rawValue)
                put(10, f(p.x)); put(20, f(-p.y)); put(30, "0.0"); put(40, f(h))
                put(1, ascii(str)); put(50, f(-ang * 180 / .pi)); put(72, "1")
                put(11, f(p.x)); put(21, f(-p.y)); put(31, "0.0"); put(73, "2")
            }
        }
        put(0, "ENDSEC"); put(0, "EOF")
        return t.joined(separator: "\r\n") + "\r\n"
    }

    /// DXF R12 nu are Unicode, deci textele se scriu fără diacritice.
    static func ascii(_ s: String) -> String {
        let map: [Character: String] = ["ă": "a", "â": "a", "î": "i", "ș": "s", "ş": "s", "ț": "t", "ţ": "t", "Ă": "A", "Â": "A", "Î": "I",
                                        "Ș": "S", "Ş": "S", "Ț": "T", "Ţ": "T", "²": "2", "Ø": "%%c", "…": "...", "Δ": "d", "·": "-", "×": "x", "–": "-"]
        return s.map { map[$0] ?? ($0.isASCII ? String($0) : "?") }.joined()
    }

    /// CSV pentru Excel în română: separator punct și virgulă, zecimale cu virgulă, BOM UTF-8.
    static func csv(_ s: Survey) -> String {
        var rows: [[String]] = [["Circuit", "Tip", "Aparate", "Putere (W)", "Curent (A)", "Siguranță (A)", "Secțiune (mm²)",
                                 "Traseu (m)", "Lungime cu rezervă (m)", "Conductoare sau cablu", "Cădere de tensiune (%)", "Observații"]]
        for r in Calc.evaluateAll(s) {
            let c = r.circuit
            rows.append([c.name, c.type.title, String(r.deviceCount), Calc.num(c.powerW), Calc.num(r.current, 1), String(c.breaker),
                         Calc.num(c.section), Calc.num(r.routeLength, 1), Calc.num(r.cableLength, 1), r.lengthsText,
                         Calc.num(r.voltageDrop, 2), r.warnings.joined(separator: "; ")])
        }
        rows += [[], ["Material", "Cantitate", "UM"]]
        rows += Estimate.lines(s).filter { $0.section == .materials }.map { [$0.name, Calc.num($0.quantity), $0.unit] }
        rows += [[], ["Aparat", "Tip", "Circuit", "Înălțime (m)", "Distanță (m)", "Față de", "Comandat de", "Verificare", "Notă"]]
        for d in s.devices {
            let r = s.mountDims(for: d)
            rows.append([s.label(for: d), d.kind.title, s.circuit(d.circuitID)?.name ?? "", Calc.num(d.height, 2),
                         r.map { Calc.num($0.distance, 2) }.joined(separator: " / "), r.map(\.title).joined(separator: " / "), s.controlText(for: d),
                         s.mountWarnings(for: d).joined(separator: "; "), d.note])
        }
        return table(rows)
    }

    static func table(_ rows: [[String]]) -> String {
        func q(_ v: String) -> String { "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        return "\u{FEFF}" + rows.map { $0.map(q).joined(separator: ";") }.joined(separator: "\r\n") + "\r\n"
    }
}
