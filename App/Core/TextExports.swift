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
        let colors: [PlanLayer: Int] = [.walls: 7, .doors: 3, .windows: 5, .dims: 8, .devices: 1, .routes: 6]
        put(0, "TABLE"); put(2, "LAYER"); put(70, String(PlanLayer.allCases.count))
        for l in PlanLayer.allCases {
            put(0, "LAYER"); put(2, l.rawValue); put(70, "0"); put(62, String(colors[l]!)); put(6, "CONTINUOUS")
        }
        put(0, "ENDTAB"); put(0, "ENDSEC")
        put(0, "SECTION"); put(2, "ENTITIES")
        for shape in PlanShapes.build(s) {
            switch shape {
            case let .line(p, q, l):
                put(0, "LINE"); put(8, l.rawValue)
                put(10, f(p.x)); put(20, f(-p.y)); put(30, "0.0")
                put(11, f(q.x)); put(21, f(-q.y)); put(31, "0.0")
            case let .circle(p, r, l):
                put(0, "CIRCLE"); put(8, l.rawValue)
                put(10, f(p.x)); put(20, f(-p.y)); put(30, "0.0"); put(40, f(r))
            case let .text(str, p, h, ang, l):
                put(0, "TEXT"); put(8, l.rawValue)
                put(10, f(p.x)); put(20, f(-p.y)); put(30, "0.0"); put(40, f(h))
                put(1, str); put(50, f(-ang * 180 / .pi)); put(72, "1")
                put(11, f(p.x)); put(21, f(-p.y)); put(31, "0.0"); put(73, "2")
            }
        }
        put(0, "ENDSEC"); put(0, "EOF")
        return t.joined(separator: "\r\n") + "\r\n"
    }

    /// CSV pentru Excel în română: separator punct și virgulă, zecimale cu virgulă, BOM UTF-8.
    static func csv(_ s: Survey) -> String {
        func q(_ v: String) -> String { "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        var rows: [[String]] = [["Circuit", "Tip", "Aparate", "Putere (W)", "Curent (A)", "Siguranță (A)", "Secțiune (mm²)",
                                 "Traseu (m)", "Cablu cu rezervă (m)", "Cădere de tensiune (%)", "Observații"]]
        for r in Calc.evaluateAll(s) {
            let c = r.circuit
            rows.append([c.name, c.type.title, String(r.deviceCount), Calc.num(c.powerW), Calc.num(r.current, 1), String(c.breaker),
                         Calc.num(c.section), Calc.num(r.routeLength, 1), Calc.num(r.cableLength, 1),
                         Calc.num(r.voltageDrop, 2), r.warnings.joined(separator: "; ")])
        }
        rows += [[], ["Material", "Cantitate", "UM"]]
        rows += Calc.materials(s).map { [$0.name, Calc.num($0.quantity), $0.unit] }
        rows += [[], ["Aparat", "Tip", "Circuit", "Înălțime (m)", "Notă"]]
        rows += s.devices.map { [s.label(for: $0), $0.kind.title, s.circuit($0.circuitID)?.name ?? "", Calc.num($0.height, 2), $0.note] }
        return "\u{FEFF}" + rows.map { $0.map(q).joined(separator: ";") }.joined(separator: "\r\n") + "\r\n"
    }
}
