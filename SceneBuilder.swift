import SceneKit
import UIKit

/// Construiește aparatele, traseele și cotele la scara 1:1. Reperul local: x și z din plan, y în sus.
enum SceneBuilder {
    static let circuitColors: [UIColor] = [.systemOrange, .systemBlue, .systemGreen, .systemPurple, .systemPink, .systemTeal, .systemYellow, .systemBrown]

    static func vector(_ p: P3) -> SCNVector3 { SCNVector3(Float(p.x), Float(p.h), Float(p.y)) }

    private static func material(_ c: UIColor, lit: Bool = true) -> SCNMaterial {
        let m = SCNMaterial()
        m.diffuse.contents = c
        m.lightingModel = lit ? .blinn : .constant
        m.isDoubleSided = true
        return m
    }

    static func bar(_ a: P3, _ b: P3, radius: CGFloat, color: UIColor) -> SCNNode {
        let p = vector(a), q = vector(b)
        let d = simd_float3(q.x - p.x, q.y - p.y, q.z - p.z), l = simd_length(d)
        let g = SCNCylinder(radius: radius, height: CGFloat(max(l, 0.0001)))
        g.radialSegmentCount = 8
        g.materials = [material(color, lit: false)]
        let n = SCNNode(geometry: g)
        n.simdPosition = simd_float3(p.x, p.y, p.z) + d / 2
        if l > 0.0001 {
            let u = d / l, up = simd_float3(0, 1, 0)
            // Rotația nu este definită pentru sensuri exact opuse.
            n.simdOrientation = simd_dot(u, up) < -0.9999 ? simd_quatf(angle: .pi, axis: simd_float3(1, 0, 0)) : simd_quatf(from: up, to: u)
        }
        return n
    }

    /// Etichetă care se întoarce mereu spre privitor.
    static func label(_ s: String, at p: P3, size: CGFloat = 0.045, color: UIColor = .white, back: UIColor = UIColor(white: 0.08, alpha: 0.85)) -> SCNNode {
        let t = SCNText(string: s, extrusionDepth: 0)
        t.font = .systemFont(ofSize: 10, weight: .semibold)
        t.flatness = 0.3
        t.materials = [material(color, lit: false)]
        let node = SCNNode(geometry: t)
        let (lo, hi) = t.boundingBox
        let k = Float(size / 10)
        node.scale = SCNVector3(k, k, k)
        node.position = SCNVector3(-(lo.x + hi.x) / 2 * k, -(lo.y + hi.y) / 2 * k, 0.002)
        let plate = SCNPlane(width: CGFloat((hi.x - lo.x) * k) + size * 0.6, height: CGFloat((hi.y - lo.y) * k) + size * 0.5)
        plate.cornerRadius = size * 0.2
        plate.materials = [material(back, lit: false)]
        let root = SCNNode()
        root.addChildNode(SCNNode(geometry: plate))
        root.addChildNode(node)
        root.position = vector(p)
        root.constraints = [SCNBillboardConstraint()]
        return root
    }

    private static func box(_ w: CGFloat, _ h: CGFloat, _ d: CGFloat, _ c: UIColor, x: Float = 0, y: Float = 0, z: Float = 0) -> SCNNode {
        let g = SCNBox(width: w, height: h, length: d, chamferRadius: min(w, min(h, d)) * 0.15)
        g.materials = [material(c)]
        let n = SCNNode(geometry: g)
        n.position = SCNVector3(x, y, z)
        return n
    }

    private static func disc(_ r: CGFloat, _ d: CGFloat, _ c: UIColor, x: Float = 0, y: Float = 0, z: Float = 0) -> SCNNode {
        let g = SCNCylinder(radius: r, height: d)
        g.materials = [material(c)]
        let n = SCNNode(geometry: g)
        n.eulerAngles.x = .pi / 2
        n.position = SCNVector3(x, y, z)
        return n
    }

    /// Aparatul la dimensiune apropiată de cea reală, cu fața spre +z.
    private static func body(_ k: DeviceKind) -> SCNNode {
        let n = SCNNode()
        let white = UIColor(white: 0.96, alpha: 1), dark = UIColor(white: 0.3, alpha: 1)
        func outlet(_ x: Float) {
            n.addChildNode(disc(0.02, 0.004, UIColor(white: 0.8, alpha: 1), x: x, z: 0.011))
            for dx: Float in [-0.0095, 0.0095] { n.addChildNode(disc(0.0028, 0.002, dark, x: x + dx, z: 0.0135)) }
        }
        switch k {
        case .socket:
            n.addChildNode(box(0.081, 0.081, 0.01, white, z: 0.005)); outlet(0)
        case .doubleSocket:
            n.addChildNode(box(0.152, 0.081, 0.01, white, z: 0.005)); outlet(-0.0355); outlet(0.0355)
        case .socket400:
            n.addChildNode(box(0.1, 0.13, 0.06, .systemRed, z: 0.03)); n.addChildNode(disc(0.035, 0.03, dark, z: 0.07))
        case .wallSwitch, .twoWaySwitch, .crossSwitch:
            n.addChildNode(box(0.081, 0.081, 0.01, white, z: 0.005)); n.addChildNode(box(0.055, 0.055, 0.008, UIColor(white: 0.86, alpha: 1), z: 0.012))
        case .doubleSwitch:
            n.addChildNode(box(0.081, 0.081, 0.01, white, z: 0.005))
            for x: Float in [-0.0142, 0.0142] { n.addChildNode(box(0.026, 0.055, 0.008, UIColor(white: 0.86, alpha: 1), x: x, z: 0.012)) }
        case .pushButton:
            n.addChildNode(box(0.081, 0.081, 0.01, white, z: 0.005)); n.addChildNode(disc(0.015, 0.01, UIColor(white: 0.8, alpha: 1), z: 0.012))
        case .data, .tv:
            n.addChildNode(box(0.081, 0.081, 0.01, white, z: 0.005))
            n.addChildNode(k == .tv ? disc(0.008, 0.006, dark, z: 0.012) : box(0.016, 0.013, 0.004, dark, z: 0.011))
        case .wallLight:
            n.addChildNode(box(0.12, 0.2, 0.08, UIColor(red: 1, green: 0.95, blue: 0.75, alpha: 1), z: 0.04))
        case .junction:
            n.addChildNode(box(0.1, 0.1, 0.04, UIColor(white: 0.75, alpha: 1), z: 0.02))
        case .panel:
            // Înălțimea tabloului este a laturii de sus.
            n.addChildNode(box(0.36, 0.4, 0.09, white, y: -0.2, z: 0.045))
            n.addChildNode(box(0.3, 0.1, 0.006, dark, y: -0.16, z: 0.092))
        case .light:
            let g = SCNCylinder(radius: 0.16, height: 0.06)
            g.materials = [material(UIColor(red: 1, green: 0.95, blue: 0.75, alpha: 1))]
            let l = SCNNode(geometry: g); l.position.y = -0.03
            n.addChildNode(l)
        case .tubeLight:
            n.addChildNode(box(1.2, 0.06, 0.08, UIColor(red: 1, green: 0.95, blue: 0.75, alpha: 1), y: -0.03))
        }
        return n
    }

    struct Layers { var devices = true, routes = true, dims = true, labels = true }

    /// Tot conținutul electric al releveului.
    static func content(_ s: Survey, _ show: Layers = Layers()) -> SCNNode {
        let root = SCNNode()
        func inward(_ d: Device) -> P2 {
            d.kind.snapsToWall || d.kind == .junction ? (s.wall(at: d.pos).map { s.inward($0, at: d.pos) } ?? P2(x: 0, y: 1)) : P2(x: 0, y: 1)
        }
        func push(_ p: P2, _ n: P2, _ v: Double) -> P2 { P2(x: p.x + n.x * v, y: p.y + n.y * v) }

        if show.routes {
            for (i, r) in Calc.evaluateAll(s).enumerated() {
                let color = circuitColors[i % circuitColors.count]
                // Circuitele paralele se desenează unul sub altul.
                let shift = 0.035 * Double(i % 8), level = s.ceiling - s.settings.ceilingOffset
                func lower(_ p: P3) -> P3 { abs(p.h - level) < 0.001 ? P3(p.flat, p.h - shift) : p }
                for (g, cores) in r.hops.flatMap({ h in h.segments.map { ($0, r.baseCores + h.extra) } }) {
                    var a = lower(g.a), b = lower(g.b)
                    var n = P2(x: 0, y: 0)
                    if let w = s.walls.first(where: { $0.id == g.wall }) {
                        n = s.inward(w, at: P2(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
                        a = P3(push(a.flat, n, 0.012), a.h); b = P3(push(b.flat, n, 0.012), b.h)
                    }
                    root.addChildNode(bar(a, b, radius: 0.007, color: color))
                    if show.labels, g.length > 0.6 {
                        let c = r.circuit
                        let mid = P3(push(P2(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), n, 0.05), (a.h + b.h) / 2)
                        root.addChildNode(label("\(c.name) · \(cores)x\(Calc.num(c.section)) · \(Calc.num(g.length, 2)) m",
                                                at: mid, size: 0.04, color: .black, back: color.withAlphaComponent(0.9)))
                    }
                }
            }
        }

        for d in s.devices {
            let n = inward(d)
            if show.devices {
                let node = body(d.kind)
                node.position = vector(P3(d.pos, d.height))
                if d.kind.snapsToWall || d.kind == .junction { node.eulerAngles.y = Float(atan2(n.x, n.y)) }
                root.addChildNode(node)
            }
            if show.labels {
                let up = d.kind == .panel ? 0.08 : d.kind.snapsToWall ? 0.1 : -0.15
                root.addChildNode(label("\(s.label(for: d)) · h \(Calc.num(d.height, 2)) m", at: P3(push(d.pos, n, 0.06), d.height + up)))
            }
            guard show.dims else { continue }
            let grey = UIColor.white
            for r in s.mountDims(for: d) where r.distance > 0.02 {
                let a = P3(push(r.point, n, 0.02), d.height), b = P3(push(d.pos, n, 0.02), d.height)
                root.addChildNode(bar(a, b, radius: 0.003, color: grey))
                if show.labels {
                    root.addChildNode(label("\(Calc.num(r.distance, 2)) m", at: P3(push(P2(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), n, 0.03), d.height + 0.04), size: 0.03))
                }
            }
            if d.kind.snapsToWall, d.height > 0.05 {
                root.addChildNode(bar(P3(push(d.pos, n, 0.02), 0), P3(push(d.pos, n, 0.02), d.height), radius: 0.003, color: grey))
            }
        }
        return root
    }

    /// Conturul pereților, ca să se vadă cât de bine se suprapune planul peste cameră.
    static func outline(_ s: Survey) -> SCNNode {
        let root = SCNNode()
        for w in s.walls {
            for h in [0, s.ceiling] { root.addChildNode(bar(P3(w.a, h), P3(w.b, h), radius: 0.004, color: .systemCyan)) }
            root.addChildNode(bar(P3(w.a, 0), P3(w.a, s.ceiling), radius: 0.004, color: .systemCyan))
        }
        return root
    }

    static func addFloorAndCeiling(_ s: Survey, to scene: SCNScene) {
        let b = s.bounds
        for (h, c) in [(0.0, UIColor(red: 0.62, green: 0.52, blue: 0.42, alpha: 1)), (s.ceiling, UIColor(white: 0.97, alpha: 1))] {
            let g = SCNPlane(width: CGFloat(b.width), height: CGFloat(b.height))
            g.materials = [material(c)]
            let n = SCNNode(geometry: g)
            // Corpurile din tavan rămân sub plan, nu în el.
            n.position = vector(P3(b.center, h == 0 ? -0.002 : h + 0.002))
            n.eulerAngles.x = -.pi / 2
            scene.rootNode.addChildNode(n)
        }
    }

    /// Model 3D complet, cu pereți și instalație, pentru vizualizare și export.
    static func model(_ s: Survey, _ layers: Layers = Layers(devices: true, routes: true, dims: false, labels: false)) -> SCNScene {
        let scene = SCNScene()
        let paint = material(UIColor(white: 0.85, alpha: 1))
        for w in s.walls where w.length > 0.01 {
            let u = P2(x: (w.b.x - w.a.x) / w.length, y: (w.b.y - w.a.y) / w.length)
            func piece(_ t0: Double, _ t1: Double, _ h0: Double, _ h1: Double) {
                guard t1 - t0 > 0.005, h1 - h0 > 0.005 else { return }
                let g = SCNPlane(width: CGFloat(t1 - t0), height: CGFloat(h1 - h0))
                g.materials = [paint]
                let n = SCNNode(geometry: g), t = (t0 + t1) / 2
                n.position = vector(P3(P2(x: w.a.x + u.x * t, y: w.a.y + u.y * t), (h0 + h1) / 2))
                n.eulerAngles.y = Float(-atan2(u.y, u.x))
                scene.rootNode.addChildNode(n)
            }
            for (a, b) in PlanShapes.solidParts(of: w, openings: s.openings) { piece(a.dist(w.a), b.dist(w.a), 0, w.height) }
            for o in s.openings(on: w) {
                let t = [Survey.project(o.a, on: w).dist(w.a), Survey.project(o.b, on: w).dist(w.a)].sorted()
                piece(t[0], t[1], 0, o.sill)
                piece(t[0], t[1], o.sill + o.height, w.height)
            }
        }
        scene.rootNode.addChildNode(content(s, layers))
        return scene
    }
}
