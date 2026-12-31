import UIKit

enum PDFExport {
    private static let page = CGRect(x: 0, y: 0, width: 842, height: 595) // A4 orizontal
    private static let margin: CGFloat = 36

    static func data(_ s: Survey) -> Data {
        UIGraphicsPDFRenderer(bounds: page).pdfData { ctx in
            ctx.beginPage()
            drawPlan(s, ctx.cgContext)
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
        case .walls: return .black
        case .doors: return UIColor(red: 0, green: 0.45, blue: 0.2, alpha: 1)
        case .windows: return UIColor(red: 0, green: 0.3, blue: 0.8, alpha: 1)
        case .dims: return .darkGray
        case .devices: return UIColor(red: 0.75, green: 0, blue: 0, alpha: 1)
        case .routes: return UIColor(red: 0.85, green: 0.45, blue: 0, alpha: 1)
        }
    }

    private static func drawPlan(_ s: Survey, _ cg: CGContext) {
        header(s)
        let area = CGRect(x: margin, y: 68, width: page.width - 2 * margin, height: page.height - 68 - 56)
        let b = s.bounds
        let k = min(area.width / (b.width + 1), area.height / (b.height + 1))
        func pt(_ p: P2) -> CGPoint {
            CGPoint(x: area.midX + (p.x - b.center.x) * k, y: area.midY + (p.y - b.center.y) * k)
        }
        for shape in PlanShapes.build(s) {
            switch shape {
            case let .line(a, e, l):
                cg.setStrokeColor(color(l).cgColor)
                cg.setLineWidth(l == .walls ? 3 : 0.8)
                cg.setLineDash(phase: 0, lengths: l == .routes ? [4, 3] : [])
                cg.move(to: pt(a)); cg.addLine(to: pt(e)); cg.strokePath()
            case let .circle(c, r, l):
                let q = pt(c), rr = max(8, r * k)
                let box = CGRect(x: q.x - rr, y: q.y - rr, width: 2 * rr, height: 2 * rr)
                cg.setLineDash(phase: 0, lengths: [])
                cg.setFillColor(UIColor.white.cgColor); cg.fillEllipse(in: box)
                cg.setStrokeColor(color(l).cgColor); cg.setLineWidth(1); cg.strokeEllipse(in: box)
            case let .text(t, c, h, angle, l):
                let size = min(12, max(7, h * k))
                let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size), .foregroundColor: color(l)]
                let z = (t as NSString).size(withAttributes: a)
                let q = pt(c)
                cg.saveGState()
                cg.translateBy(x: q.x, y: q.y); cg.rotate(by: angle)
                (t as NSString).draw(at: CGPoint(x: -z.width / 2, y: -z.height / 2), withAttributes: a)
                cg.restoreGState()
            }
        }
        // Scară grafică de 1 m
        let y = page.height - 40
        cg.setLineDash(phase: 0, lengths: [])
        cg.setStrokeColor(UIColor.black.cgColor); cg.setLineWidth(2)
        cg.move(to: CGPoint(x: margin, y: y)); cg.addLine(to: CGPoint(x: margin + k, y: y)); cg.strokePath()
        _ = text("1 m", CGPoint(x: margin, y: y + 4), size: 9)
        let used = DeviceKind.allCases.filter { kind in s.devices.contains { $0.kind == kind } }
        let legend = used.map { "\($0 == .doubleSocket ? "PD" : $0.code) = \($0.title)" }.joined(separator: "   ")
        _ = text(legend, CGPoint(x: margin + k + 24, y: y - 6), size: 9, width: page.width - 2 * margin - k - 24)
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

        title("Circuite")
        let w: [CGFloat] = [200, 90, 80, 80, 80, 80, 80, 70]
        row(["Circuit", "Cablu", "Siguranță", "Putere", "Curent", "Traseu", "Cu rezervă", "ΔU"], w, bold: true)
        for r in Calc.evaluateAll(s) {
            let c = r.circuit
            row([String(c.name.prefix(34)), "\(c.threePhase ? 5 : 3)x\(Calc.num(c.section)) mm²", "\(c.breaker) A", "\(Calc.num(c.powerW)) W",
                 "\(Calc.num(r.current, 1)) A", "\(Calc.num(r.routeLength, 1)) m", "\(Calc.num(r.cableLength, 1)) m",
                 "\(Calc.num(r.voltageDrop, 2))%"], w)
            for m in r.warnings {
                room(14)
                y += text("Atenție: \(m)", CGPoint(x: margin + 12, y: y), size: 9, color: color(.devices)) + 4
            }
        }
        title("Materiale")
        for m in Calc.materials(s) { row([m.name, "\(Calc.num(m.quantity)) \(m.unit)"], [300, 100]) }
        room(40)
        y += 10
        _ = text("Lungimile și verificările sunt orientative. Cotele scanate se verifică la fața locului, iar curentul admisibil se verifică după modul real de pozare.",
                 CGPoint(x: margin, y: y), size: 9, color: .darkGray)
    }
}
