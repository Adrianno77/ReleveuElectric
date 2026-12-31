import Foundation

struct P2: Codable, Hashable {
    var x: Double
    var y: Double
    func dist(_ o: P2) -> Double { hypot(x - o.x, y - o.y) }
    func rotated(_ a: Double) -> P2 {
        P2(x: x * cos(a) - y * sin(a), y: x * sin(a) + y * cos(a))
    }
}

/// Planul este văzut de sus: x spre dreapta, y în jos (ca pe ecran). Unitatea este metrul.
struct Wall: Codable, Identifiable, Hashable {
    var id = UUID()
    var a: P2
    var b: P2
    var height: Double
    var length: Double { a.dist(b) }
}

enum OpeningKind: String, Codable { case door, window, passage }

struct Opening: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: OpeningKind
    var a: P2
    var b: P2
    var height: Double
    var sill: Double
}

enum DeviceKind: String, Codable, CaseIterable, Identifiable {
    case panel, socket, doubleSocket, wallSwitch, light, junction, data
    var id: String { rawValue }
    var title: String {
        switch self {
        case .panel: return "Tablou electric"
        case .socket: return "Priză simplă"
        case .doubleSocket: return "Priză dublă"
        case .wallSwitch: return "Întrerupător"
        case .light: return "Corp de iluminat"
        case .junction: return "Doză de derivație"
        case .data: return "Priză date/TV"
        }
    }
    var code: String {
        switch self {
        case .panel: return "TE"
        case .socket: return "P"
        case .doubleSocket: return "P2"
        case .wallSwitch: return "I"
        case .light: return "L"
        case .junction: return "D"
        case .data: return "R"
        }
    }
    var snapsToWall: Bool { self != .light && self != .junction }
    func defaultHeight(ceiling: Double) -> Double {
        switch self {
        case .panel: return 1.6
        case .socket, .doubleSocket, .data: return 0.3
        case .wallSwitch: return 1.1
        case .light: return ceiling
        case .junction: return max(0, ceiling - 0.3)
        }
    }
}

struct Device: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: DeviceKind
    var pos: P2
    var height: Double
    var circuitID: UUID?
    var note = ""
}

enum CircuitType: String, Codable, CaseIterable, Identifiable {
    case lighting, sockets, dedicated
    var id: String { rawValue }
    var title: String {
        switch self {
        case .lighting: return "Iluminat"
        case .sockets: return "Prize"
        case .dedicated: return "Dedicat"
        }
    }
    /// Limita de cădere de tensiune folosită la verificare, în procente.
    var dropLimit: Double { self == .lighting ? 3 : 5 }
}

struct Circuit: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var type: CircuitType
    var powerW: Double
    var threePhase = false
    var section: Double
    var breaker: Int

    static func preset(_ type: CircuitType, number: Int) -> Circuit {
        switch type {
        case .lighting:
            return Circuit(name: "C\(number) Iluminat", type: type, powerW: 500, section: 1.5, breaker: 10)
        case .sockets:
            return Circuit(name: "C\(number) Prize", type: type, powerW: 2000, section: 2.5, breaker: 16)
        case .dedicated:
            return Circuit(name: "C\(number) Dedicat", type: type, powerW: 3500, section: 4, breaker: 20)
        }
    }
}

struct RouteSettings: Codable, Hashable {
    /// Distanța dintre tavan și traseul orizontal de cablu, în metri.
    var ceilingOffset = 0.3
    var reservePercent = 10.0
    /// Lungimea lăsată la fiecare capăt de cablu, în metri.
    var endAllowance = 0.2
}

struct Survey: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
    var date = Date()
    var walls: [Wall] = []
    var openings: [Opening] = []
    var devices: [Device] = []
    var circuits: [Circuit] = []
    var settings = RouteSettings()
    var ceiling = 2.6
    var floorArea: Double?
    var hasModel = false

    static func rectangle(name: String, width: Double, depth: Double, height: Double) -> Survey {
        let p = [P2(x: 0, y: 0), P2(x: width, y: 0), P2(x: width, y: depth), P2(x: 0, y: depth)]
        var s = Survey(name: name)
        s.walls = (0..<4).map { Wall(a: p[$0], b: p[($0 + 1) % 4], height: height) }
        s.ceiling = height
        s.floorArea = width * depth
        return s
    }

    struct Bounds { var minX, minY, maxX, maxY: Double
        var width: Double { maxX - minX }
        var height: Double { maxY - minY }
        var center: P2 { P2(x: (minX + maxX) / 2, y: (minY + maxY) / 2) }
    }

    var bounds: Bounds {
        let pts = walls.flatMap { [$0.a, $0.b] } + openings.flatMap { [$0.a, $0.b] } + devices.map(\.pos)
        guard let f = pts.first else { return Bounds(minX: 0, minY: 0, maxX: 1, maxY: 1) }
        return pts.reduce(Bounds(minX: f.x, minY: f.y, maxX: f.x, maxY: f.y)) {
            Bounds(minX: min($0.minX, $1.x), minY: min($0.minY, $1.y),
                   maxX: max($0.maxX, $1.x), maxY: max($0.maxY, $1.y))
        }
    }

    /// Rotește planul astfel încât cel mai lung perete să fie orizontal.
    mutating func alignToLongestWall() {
        guard let w = walls.max(by: { $0.length < $1.length }), w.length > 0 else { return }
        var angle = -atan2(w.b.y - w.a.y, w.b.x - w.a.x)
        // Alege rotația minimă, fiindcă sensul peretelui nu contează.
        while angle > .pi / 2 { angle -= .pi }
        while angle <= -.pi / 2 { angle += .pi }
        for i in walls.indices { walls[i].a = walls[i].a.rotated(angle); walls[i].b = walls[i].b.rotated(angle) }
        for i in openings.indices { openings[i].a = openings[i].a.rotated(angle); openings[i].b = openings[i].b.rotated(angle) }
        for i in devices.indices { devices[i].pos = devices[i].pos.rotated(angle) }
    }

    /// Lipește punctul de cel mai apropiat perete, dacă este la mai puțin de `limit` metri.
    func snapped(_ p: P2, limit: Double = 0.5) -> P2 {
        var best = p
        var bestD = limit
        for w in walls {
            let dx = w.b.x - w.a.x, dy = w.b.y - w.a.y
            let l2 = dx * dx + dy * dy
            guard l2 > 0 else { continue }
            let t = max(0, min(1, ((p.x - w.a.x) * dx + (p.y - w.a.y) * dy) / l2))
            let q = P2(x: w.a.x + t * dx, y: w.a.y + t * dy)
            if q.dist(p) < bestD { bestD = q.dist(p); best = q }
        }
        return best
    }

    /// Eticheta unui aparat pe plan, de exemplu P3.
    func label(for d: Device) -> String {
        if d.kind == .panel { return d.kind.code }
        let n = devices.filter { $0.kind == d.kind }.firstIndex { $0.id == d.id } ?? 0
        return d.kind == .doubleSocket ? "PD\(n + 1)" : "\(d.kind.code)\(n + 1)"
    }

    func circuit(_ id: UUID?) -> Circuit? { circuits.first { $0.id == id } }
}
