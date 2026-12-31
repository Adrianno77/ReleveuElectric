import UIKit

enum PDFExport {
    private static let page = CGRect(x: 0, y: 0, width: 842, height: 595) // A4 orizontal
    private static let margin: CGFloat = 36

    static func data(_ s: Survey) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            ctx.beginPage()
            drawPlan(s, ctx.cgContext)
            if !s.circuits.isEmpty {
                ctx.beginPage()
                drawSchematic(s, ctx.cgContext)
            }
            drawTables(s, ctx)
        }
    }

    private static func text(_ t: String, _ p: CGPoint, size: CGFloat, bold: Bool = false,
                             color: UIColor = .black, width: CGFloat = 770) -> CGFloat {
        let a: [NSAttributedString.Key: Any] = [.font: bold ? UIFont.boldSystemFont(ofSize: size) : .systemFont(ofSize: size),
                                                .foregroundColor: color]
        let r = (t as NSString).boundingRect(with: CGSize(width: width, height: 1000),
                                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: a, context: nil)
        (t as NSString).draw(with: CGRect(x: p.x, y: p.y, width: width, height: r.height + 1),
                             options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: a, context: nil)
        return r.height
    }

    private static func header(_ s: Survey) {
        _ = text(s.name, CGPoint(x: margin, y: 24), size: 16, bold: true)
        var info = s.date.formatted(date: .long, time: .omitted) + " · înălțime \(Calc.num(s.ceiling, 2)) m"
        if let a = s.floorArea { info += " · suprafață \(Calc.num(a, 2)) m²" }
        _ = text(info, CGPoint(x: margin, y: 45), size: 10, color: .darkGray)
    }

    private static func color(_ l: PlanLayer) -> UIColor {
        switch l {
        case .walls, .schema: return .black
        case .doors: return UIColor(red: 0, green: 0.45, blue: 0.2, alpha: 1)
        case .windows: return UIColor(red: 0, green: 0.3, blue: 0.8, alpha: 1)
        case .dims, .mounting: return .darkGray
        case .devices: return UIColor(red: 0.75, green: 0, blue: 0, alpha: 1)
        case .routes: return UIColor(red: 0.85, green: 0.45, blue: 0, alpha: 1)
        }
    }

    private static func drawPlan(_ s: Survey, _ cg: CGContext) {
        header(s)
        let area = CGRect(x: margin, y: 68, width: page.width - 2 * margin, height: page.height - 68 - 64)
        let b = s.bounds
        let k = min(area.width / (b.width + 1), area.height / (b.height + 1))
        func pt(_ p: P2) -> CGPoint {
            CGPoint(x: area.midX + (p.x - b.center.x) * k, y: area.midY + (p.y - b.center.y) * k)
        }
        draw(PlanShapes.build(s), cg, k, pt)
        // Scară grafică de 1 m
        let y = page.height - 36
        cg.setLineDash(phase: 0, lengths: [])
        cg.setStrokeColor(UIColor.black.cgColor); cg.setLineWidth(2)
        cg.move(to: CGPoint(x: margin, y: y)); cg.addLine(to: CGPoint(x: margin + k, y: y)); cg.strokePath()
        _ = text("1 m", CGPoint(x: margin, y: y + 4), size: 9)
        // Legenda, cu simbolurile folosite pe plan
        let used = DeviceKind.allCases.filter { kind in s.devices.contains { $0.kind == kind } }
        let left = margin + k + 24
        let columns = max(1, (used.count + 1) / 2)
        let step = (page.width - margin - left) / CGFloat(max(columns, 5))
        for (i, kind) in used.enumerated() {
            let x = left + CGFloat(i % columns) * step + 10, base = page.height - 34 + CGFloat(i / columns) * 20
            let ceiling = [.light, .tubeLight, .junction].contains(kind)
            draw(Symbols.device(kind, at: P2(x: 0, y: 0), normal: P2(x: 0, y: -1), layer: .schema), cg, 45) {
                CGPoint(x: x + $0.x * (kind == .tubeLight ? 32 : 45), y: base - (ceiling ? 5 : 0) + $0.y * 45)
            }
            _ = text(kind.title, CGPoint(x: x + 14, y: base - 10), size: 7, width: step - 24)
        }
    }

    private static func drawSchematic(_ s: Survey, _ cg: CGContext) {
        header(s)
        _ = text("Schema monofilară", CGPoint(x: margin, y: 62), size: 13, bold: true)
        let area = CGRect(x: margin, y: 84, width: page.width - 2 * margin, height: page.height - 84 - 28)
        let z = Schematic.size(s)
        let k = min(area.width / z.x, area.height / z.y)
        let x0 = area.midX - z.x * k / 2
        draw(Schematic.build(s), cg, k) { CGPoint(x: x0 + $0.x * k, y: area.minY + $0.y * k) }
    }

    private static func draw(_ shapes: [PlanShape], _ cg: CGContext, _ k: CGFloat, _ pt: (P2) -> CGPoint) {
        for shape in shapes {
            switch shape {
            case let .line(a, e, l):
                cg.setStrokeColor(color(l).cgColor)
                cg.setLineWidth(l == .walls ? 3 : l == .mounting ? 0.4 : 0.8)
                cg.setLineDash(phase: 0, lengths: l == .routes ? [4, 3] : [])
                cg.move(to: pt(a)); cg.addLine(to: pt(e)); cg.strokePath()
            case let .circle(c, r, l):
                let q = pt(c), rr = CGFloat(r) * k
                let box = CGRect(x: q.x - rr, y: q.y - rr, width: 2 * rr, height: 2 * rr)
                cg.setLineDash(phase: 0, lengths: [])
                cg.setFillColor(UIColor.white.cgColor); cg.fillEllipse(in: box)
                cg.setStrokeColor(color(l).cgColor); cg.setLineWidth(0.8); cg.strokeEllipse(in: box)
            case let .fill(points, l):
                guard let first = points.first else { continue }
                cg.setFillColor(color(l).cgColor)
                cg.move(to: pt(first))
                for p in points.dropFirst() { cg.addLine(to: pt(p)) }
                cg.closePath(); cg.fillPath()
            case let .text(t, c, h, angle, l):
                let size = l == .dims ? min(12, max(7, CGFloat(h) * k)) : min(12, max(4.5, CGFloat(h) * k * 1.25))
                let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color(l)]
                let z = (t as NSString).size(withAttributes: a)
                let q = pt(c)
                cg.saveGState()
                cg.translateBy(x: q.x, y: q.y); cg.rotate(by: CGFloat(angle))
                (t as NSString).draw(at: CGPoint(x: -z.width / 2, y: -z.height / 2), withAttributes: a)
                cg.restoreGState()
            }
        }
    }

    private static func drawTables(_ s: Survey, _ ctx: UIGraphicsPDFRendererContext) {
        var y: CGFloat = page.height
        func room(_ h: CGFloat) {
            if y + h > page.height - margin { ctx.beginPage(); header(s); y = 72 }
        }
        func row(_ cells: [String], _ widths: [CGFloat], bold: Bool = false) {
            room(18)
            var x = margin
            for (c, w) in zip(cells, widths) {
                _ = text(c, CGPoint(x: x, y: y), size: 10, bold: bold, width: w - 6)
                x += w
            }
            y += 18
        }
        func title(_ t: String) { room(60); y += 10; y += text(t, CGPoint(x: margin, y: y), size: 13, bold: true) + 6 }

        title("Cote de montaj")
        let mw: [CGFloat] = [50, 160, 140, 80, 90, 250]
        row(["Cod", "Aparat", "Circuit", "Înălțime", "Distanță", "Măsurat de la"], mw, bold: true)
        for d in s.devices {
            let dims = s.mountDims(for: d)
            row([s.label(for: d), d.kind.title, String((s.circuit(d.circuitID)?.name ?? "–").prefix(24)), "\(Calc.num(d.height, 2)) m",
                 dims.isEmpty ? "–" : dims.map { Calc.num($0.distance, 2) }.joined(separator: " / ") + " m",
                 dims.map(\.title).joined(separator: " / ")], mw)
            for m in s.mountWarnings(for: d) {
                room(14)
                y += text("Atenție: \(m)", CGPoint(x: margin + 12, y: y), size: 9, color: color(.devices)) + 4
            }
        }
        title("Circuite")
        let w: [CGFloat] = [170, 140, 70, 75, 70, 70, 90, 60]
        row(["Circuit", "Soluție", "Siguranță", "Putere", "Curent", "Traseu", "Pe conductor", "ΔU"], w, bold: true)
        for r in Calc.evaluateAll(s) {
            let c = r.circuit
            row([String(c.name.prefix(34)), r.wiringText, "\(c.breaker) A", "\(Calc.num(c.powerW)) W",
                 "\(Calc.num(r.current, 1)) A", "\(Calc.num(r.routeLength, 1)) m", "\(Calc.num(r.cableLength, 1)) m",
                 "\(Calc.num(r.voltageDrop, 2))%"], w)
            for m in r.warnings {
                room(14)
                y += text("Atenție: \(m)", CGPoint(x: margin + 12, y: y), size: 9, color: color(.devices)) + 4
            }
        }
        title("Materiale")
        for m in Estimate.lines(s).filter({ $0.section == .materials }) { row([m.name, "\(Calc.num(m.quantity)) \(m.unit)"], [300, 100]) }
        room(40)
        y += 10
        _ = text("Lungimile și verificările sunt orientative. Cotele scanate se verifică la fața locului, iar curentul admisibil se verifică după modul real de pozare.",
                 CGPoint(x: margin, y: y), size: 9, color: .darkGray)
    }

    static func estimate(_ s: Survey, _ book: PriceBook) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            var y: CGFloat = page.height
            func row(_ c: [String], bold: Bool = false) {
                if y + 18 > page.height - margin { ctx.beginPage(); header(s); y = 72 }
                var x = margin
                for (t, w) in zip(c, [380, 70, 60, 120, 120] as [CGFloat]) {
                    _ = text(t, CGPoint(x: x, y: y), size: 10, bold: bold, width: w - 6)
                    x += w
                }
                y += 18
            }
            func lei(_ v: Double) -> String { v > 0 ? "\(Calc.num(v, 2)) lei" : "–" }
            let lines = Estimate.lines(s), t = Estimate.totals(lines, book)
            for (title, sec) in [("Materiale", EstimateLine.Section.materials), ("Lucrări", .works)] {
                row([title, "Cantitate", "UM", "Preț fără TVA", "Valoare"], bold: true)
                for l in lines where l.section == sec {
                    let p = book.prices[l.id] ?? 0
                    row([l.name, Calc.num(l.quantity), l.unit, lei(p), lei(p * l.quantity)])
                }
                y += 10
            }
            row(["Total materiale", "", "", "", lei(t.materials)])
            row(["Total lucrări", "", "", "", lei(t.works)])
            row(["TVA \(Calc.num(book.vat))%", "", "", "", lei(t.vat)])
            row(["Total cu TVA", "", "", "", lei(t.total)], bold: true)
            if t.missing > 0 { row(["\(t.missing) poziții nu au preț și nu sunt incluse în total."]) }
            for w in Estimate.warnings(s) { row([w]) }
        }
    }
}
