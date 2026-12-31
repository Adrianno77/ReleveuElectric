import Foundation

/// Conținutul trimis browserului de pe PC sau televizor.
enum WebPages {
    static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func svg(_ shapes: [PlanShape], x: Double, y: Double, width: Double, height: Double) -> String {
        func f(_ v: Double) -> String { String(format: "%.3f", v) }
        func color(_ l: PlanLayer) -> String {
            switch l {
            case .walls, .schema: return "#111"
            case .doors: return "#0a7a3c"
            case .windows: return "#1f5fd0"
            case .dims, .mounting: return "#666"
            case .devices: return "#b00000"
            case .routes: return "#d97400"
            }
        }
        var o = "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"\(f(x)) \(f(y)) \(f(width)) \(f(height))\"><rect x=\"\(f(x))\" y=\"\(f(y))\" width=\"\(f(width))\" height=\"\(f(height))\" fill=\"#fff\"/>"
        for s in shapes {
            switch s {
            case let .line(a, b, l):
                let w = l == .walls ? 0.06 : l == .mounting ? 0.006 : 0.013
                o += "<line x1=\"\(f(a.x))\" y1=\"\(f(a.y))\" x2=\"\(f(b.x))\" y2=\"\(f(b.y))\" stroke=\"\(color(l))\" stroke-width=\"\(w)\" stroke-linecap=\"round\"\(l == .routes ? " stroke-dasharray=\"0.06 0.05\"" : "")/>"
            case let .circle(c, r, l):
                o += "<circle cx=\"\(f(c.x))\" cy=\"\(f(c.y))\" r=\"\(f(r))\" fill=\"#fff\" stroke=\"\(color(l))\" stroke-width=\"0.013\"/>"
            case let .fill(p, l):
                o += "<polygon points=\"\(p.map { "\(f($0.x)),\(f($0.y))" }.joined(separator: " "))\" fill=\"\(color(l))\"/>"
            case let .text(t, p, h, a, l):
                // Textul se scrie la scară mare și se micșorează, fiindcă browserele limitează fonturile foarte mici.
                o += "<text transform=\"translate(\(f(p.x)) \(f(p.y))) rotate(\(f(a * 180 / .pi))) scale(0.01)\" font-family=\"sans-serif\" font-size=\"\(f(h * 120))\" text-anchor=\"middle\" dominant-baseline=\"central\" fill=\"\(color(l))\">\(escape(t))</text>"
            }
        }
        return o + "</svg>"
    }

    static func plan(_ s: Survey) -> String {
        let b = s.bounds
        return svg(PlanShapes.build(s), x: b.minX - 0.6, y: b.minY - 0.6, width: b.width + 1.2, height: b.height + 1.2)
    }

    static func schema(_ s: Survey) -> String {
        let z = Schematic.size(s)
        return svg(Schematic.build(s), x: 0, y: -0.1, width: z.x, height: z.y + 0.2)
    }

    static func tables(_ s: Survey, _ book: PriceBook) -> String {
        func row(_ c: [String], _ tag: String = "td") -> String { "<tr>" + c.map { "<\(tag)>\(escape($0))</\(tag)>" }.joined() + "</tr>" }
        var o = "<h2>Circuite</h2><table>" + row(["Circuit", "Conductoare", "Protecție", "Traseu", "Lungime pe conductor", "ΔU"], "th")
        for r in Calc.evaluateAll(s) {
            let c = r.circuit
            o += row([c.name, r.wiringText + ": " + r.lengthsText, "\(c.breaker) A", "\(Calc.num(r.routeLength, 1)) m",
                      "\(Calc.num(r.cableLength, 1)) m", "\(Calc.num(r.voltageDrop, 2))%"])
        }
        o += "</table><h2>Deviz</h2><table>" + row(["Denumire", "Cantitate", "Preț unitar", "Valoare"], "th")
        let lines = Estimate.lines(s), t = Estimate.totals(lines, book)
        for l in lines {
            let p = book.prices[l.id] ?? 0
            o += row([l.name, "\(Calc.num(l.quantity)) \(l.unit)", p > 0 ? "\(Calc.num(p, 2)) lei" : "–", p > 0 ? "\(Calc.num(p * l.quantity, 2)) lei" : "–"])
        }
        o += row(["Total fără TVA", "", "", "\(Calc.num(t.net, 2)) lei"], "th") + row(["Total cu TVA \(Calc.num(book.vat))%", "", "", "\(Calc.num(t.total, 2)) lei"], "th")
        o += "</table>"
        if t.missing > 0 { o += "<p>\(t.missing) poziții nu au preț și nu sunt incluse în total.</p>" }
        return o
    }

    static let page = """
    <!DOCTYPE html><html lang="ro"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>Releveu Electric</title>
    <style>
    body{margin:0;font:16px sans-serif;background:#16202a;color:#eee}
    nav{display:flex;gap:8px;padding:10px;align-items:center}
    button{font:inherit;padding:8px 16px;border:1px solid #567;background:#22313f;color:#eee;border-radius:6px}
    button.on{background:#ffc42e;color:#111}
    main{height:calc(100vh - 62px);overflow:auto;text-align:center}
    #ar img,#plan img,#schema img{max-width:100%;height:calc(100vh - 70px);object-fit:contain}
    #date{background:#fff;color:#111;text-align:left;padding:16px}
    table{border-collapse:collapse;width:100%}td,th{border:1px solid #bbb;padding:6px;text-align:left}
    section{display:none}section.on{display:block}
    </style></head><body>
    <nav><button data-t="ar">AR live</button><button data-t="plan">Plan</button><button data-t="schema">Schemă</button><button data-t="date">Circuite și deviz</button></nav>
    <main><section id="ar"><p id="wait">Deschide AR pe telefon.</p><img id="live" alt=""></section>
    <section id="plan"><img alt="Plan"></section><section id="schema"><img alt="Schemă"></section><section id="date"></section></main>
    <script>
    var tab='plan',live=document.getElementById('live');
    function show(t){tab=t;document.querySelectorAll('section').forEach(function(s){s.className=s.id==t?'on':''});
      document.querySelectorAll('button').forEach(function(b){b.className=b.dataset.t==t?'on':''});
      if(t=='ar')live.src='live.mjpg?'+Date.now();else live.removeAttribute('src');tick()}
    live.onload=function(){document.getElementById('wait').style.display='none'};
    live.onerror=function(){if(tab=='ar')setTimeout(function(){live.src='live.mjpg?'+Date.now()},2000)};
    function tick(){
      if(tab=='plan'||tab=='schema')document.querySelector('#'+tab+' img').src=tab+'.svg?'+Date.now();
      if(tab=='date')fetch('date.html').then(function(r){return r.text()}).then(function(h){document.getElementById('date').innerHTML=h}).catch(function(){})}
    document.querySelectorAll('button').forEach(function(b){b.onclick=function(){show(b.dataset.t)}});
    setInterval(tick,2000);show('plan');
    </script></body></html>
    """
}
