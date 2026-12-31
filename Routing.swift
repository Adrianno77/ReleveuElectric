import Foundation

/// Punct în spațiul planului: x, y pe plan și înălțimea față de pardoseală.
struct P3: Hashable {
    var x: Double, y: Double, h: Double
    init(_ p: P2, _ h: Double) { x = p.x; y = p.y; self.h = h }
    var flat: P2 { P2(x: x, y: y) }
}

struct RouteSegment: Hashable {
    var a: P3
    var b: P3
    /// Peretele pe care stă porțiunea. Fără valoare: tavan sau trecere între pereți.
    var wall: UUID?
    var length: Double { ((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y) + (a.h - b.h) * (a.h - b.h)).squareRoot() }
    var isVertical: Bool { a.flat.dist(b.flat) < 0.001 }
}

/// Rețeaua de trasee posibile: de-a lungul pereților, la nivelul de sub tavan.
struct RouteNet {
    private struct Edge { var to: Int; var length: Double; var wall: UUID? }
    /// Locul de unde un aparat se leagă la traseul orizontal.
    struct Anchor { var vertex: Int?; var foot: P2; var free: Bool; var wall: UUID? }

    private var points: [P2] = []
    private var edges: [[Edge]] = []
    private(set) var anchors: [UUID: Anchor] = [:]
    let level: Double

    init(_ s: Survey) {
        level = max(0, s.ceiling - s.settings.ceilingOffset)
        var stops: [UUID: [Int]] = [:]
        func add(_ p: P2) -> Int { points.append(p); edges.append([]); return points.count - 1 }
        for w in s.walls where w.length > 0.01 { stops[w.id] = [add(w.a), add(w.b)] }
        let corners = points.count

        // Colțurile apropiate se leagă între ele, iar un capăt aflat lângă alt perete se leagă de acel perete.
        for i in 0..<corners {
            for j in 0..<i {
                let d = points[i].dist(points[j])
                if d < 0.25 { link(i, j, d, nil) }
            }
        }
        for w in s.walls where w.length > 0.01 {
            for i in 0..<corners {
                let q = Survey.project(points[i], on: w), d = q.dist(points[i])
                guard d < 0.25, q.dist(w.a) > 0.25, q.dist(w.b) > 0.25 else { continue }
                let v = add(q)
                stops[w.id]?.append(v)
                link(i, v, d, nil)
            }
        }
        for d in s.devices {
            let onWall = d.kind.snapsToWall ? s.wall(at: d.pos) : nil
            guard let w = onWall ?? s.walls.filter({ $0.length > 0.01 }).min(by: {
                Survey.project(d.pos, on: $0).dist(d.pos) < Survey.project(d.pos, on: $1).dist(d.pos)
            }) else {
                anchors[d.id] = Anchor(vertex: nil, foot: d.pos, free: true, wall: nil)
                continue
            }
            let foot = Survey.project(d.pos, on: w), v = add(foot)
            stops[w.id]?.append(v)
            anchors[d.id] = Anchor(vertex: v, foot: foot, free: foot.dist(d.pos) > 0.1, wall: w.id)
        }
        for w in s.walls {
            let line = (stops[w.id] ?? []).sorted { points[$0].dist(w.a) < points[$1].dist(w.a) }
            for (i, j) in zip(line, line.dropFirst()) { link(i, j, points[i].dist(points[j]), w.id) }
        }
    }

    private mutating func link(_ i: Int, _ j: Int, _ d: Double, _ wall: UUID?) {
        edges[i].append(Edge(to: j, length: d, wall: wall))
        edges[j].append(Edge(to: i, length: d, wall: wall))
    }

    /// Distanțele de la un nod la toate celelalte (Dijkstra).
    private func reach(_ s: Int) -> (dist: [Double], via: [(Int, UUID?)?]) {
        var dist = [Double](repeating: .infinity, count: points.count)
        var via = [(Int, UUID?)?](repeating: nil, count: points.count)
        var done = [Bool](repeating: false, count: points.count)
        dist[s] = 0
        while let i = dist.indices.filter({ !done[$0] && dist[$0].isFinite }).min(by: { dist[$0] < dist[$1] }) {
            done[i] = true
            for e in edges[i] where dist[i] + e.length < dist[e.to] - 1e-9 {
                dist[e.to] = dist[i] + e.length
                via[e.to] = (i, e.wall)
            }
        }
        return (dist, via)
    }

    /// Coborârea de la nivelul traseului până la aparat.
    private func drop(_ d: Device) -> [RouteSegment] {
        guard let a = anchors[d.id] else { return [] }
        var out: [RouteSegment] = []
        if abs(level - d.height) > 0.001 { out.append(RouteSegment(a: P3(a.foot, level), b: P3(a.foot, d.height), wall: a.wall)) }
        if a.free, a.foot.dist(d.pos) > 0.001 { out.append(RouteSegment(a: P3(a.foot, d.height), b: P3(d.pos, d.height), wall: nil)) }
        return out
    }

    private static func corner(_ a: P2, _ b: P2, _ h: Double) -> [RouteSegment] {
        let c = P2(x: b.x, y: a.y)
        return [(a, c), (c, b)].filter { $0.0.dist($0.1) > 0.001 }.map { RouteSegment(a: P3($0.0, h), b: P3($0.1, h), wall: nil) }
    }

    /// Traseul unui circuit: din tablou, pe la aparate, mereu la cel mai apropiat.
    func route(from panel: Device, through devices: [Device]) -> [RouteHop] {
        func reversed(_ s: [RouteSegment]) -> [RouteSegment] { s.reversed().map { RouteSegment(a: $0.b, b: $0.a, wall: $0.wall) } }
        func total(_ s: [RouteSegment]) -> Double { s.reduce(0) { $0 + $1.length } }
        var out: [RouteHop] = []
        var at = panel
        var rest = devices
        while !rest.isEmpty {
            guard let from = anchors[at.id] else { break }
            let net = from.vertex.map { reach($0) }
            func leg(_ d: Device) -> [RouteSegment] {
                guard let to = anchors[d.id] else { return [] }
                var trunk: [RouteSegment] = []
                if let net, let v = to.vertex, net.dist[v].isFinite {
                    var i = v
                    while let (p, wall) = net.via[i] {
                        if points[p].dist(points[i]) > 0.001 {
                            trunk.append(RouteSegment(a: P3(points[p], level), b: P3(points[i], level), wall: wall))
                        }
                        i = p
                    }
                    trunk.reverse()
                } else { trunk = Self.corner(from.foot, to.foot, level) }
                let normal = reversed(drop(at)) + trunk + drop(d)
                // Spre sau dinspre un aparat din tavan se poate merge direct pe tavan, dacă este mai scurt.
                var options = [normal]
                func rise(_ a: Anchor, _ h: Double) -> [RouteSegment] {
                    abs(level - h) > 0.001 ? [RouteSegment(a: P3(a.foot, level), b: P3(a.foot, h), wall: a.wall)] : []
                }
                if from.free, to.free, abs(at.height - d.height) < 0.01 {
                    options.append(Self.corner(at.pos, d.pos, d.height))
                } else if to.free, !from.free {
                    options.append(reversed(drop(at)) + rise(from, d.height) + Self.corner(from.foot, d.pos, d.height))
                } else if from.free, !to.free {
                    options.append(Self.corner(at.pos, to.foot, at.height) + reversed(rise(to, at.height)) + drop(d))
                }
                return options.min { total($0) < total($1) }!
            }
            let legs = rest.map(leg)
            let i = legs.indices.min { total(legs[$0]) < total(legs[$1]) }!
            at = rest.remove(at: i)
            out.append(RouteHop(device: at, segments: legs[i]))
        }
        return out
    }
}
