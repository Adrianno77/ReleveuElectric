import SwiftUI

struct PlanEditorView: View {
    @Binding var survey: Survey
    @State private var tool: DeviceKind?
    @State private var circuitID: UUID?
    @State private var editing: Device?
    @State private var showRoutes = true
    @State private var showDims = true
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @State private var panStart: CGSize?
    @State private var dragged: UUID?

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let m = mapping(geo.size)
                Canvas { ctx, _ in draw(ctx, m) }
                    .background(Color(.systemBackground))
                    .contentShape(Rectangle())
                    .gesture(drag(m))
                    .simultaneousGesture(MagnifyGesture()
                        .updating($pinch) { v, s, _ in s = v.magnification }
                        .onEnded { zoom = min(8, max(0.5, zoom * $0.magnification)) })
                    .simultaneousGesture(SpatialTapGesture().onEnded { tap($0.location, m) })
            }
            .clipped()
            .overlay(alignment: .topTrailing) {
                Menu {
                    Toggle("Trasee", isOn: $showRoutes)
                    Toggle("Cote", isOn: $showDims)
                    Button("Încadrează planul") { zoom = 1; pan = .zero }
                } label: {
                    Label("Afișare", systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
                        .frame(width: 44, height: 44).background(.thinMaterial, in: Circle())
                }
                .padding(8)
            }
            Divider()
            palette
        }
        .sheet(item: $editing) { d in
            DeviceEditor(device: d, survey: survey) { new in
                if let i = survey.devices.firstIndex(where: { $0.id == new.id }) { survey.devices[i] = new }
            } delete: { survey.devices.removeAll { $0.id == d.id } }
        }
    }

    private var palette: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tool.map { "Atinge planul ca să pui: \($0.title)" } ?? "Alege un aparat sau atinge unul de pe plan ca să îl editezi")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(DeviceKind.allCases) { k in
                        Button(k.title) { tool = tool == k ? nil : k }
                            .buttonStyle(.bordered).tint(tool == k ? Color.accentColor : Color.secondary)
                    }
                }.padding(.horizontal)
            }
            Picker("Circuit", selection: $circuitID) {
                Text("Fără circuit").tag(UUID?.none)
                ForEach(survey.circuits) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            .padding(.horizontal, 8)
        }
        .padding(.vertical, 8)
    }

    // MARK: Conversie metri – ecran

    struct Mapping {
        var scale: CGFloat
        var origin: CGPoint
        func screen(_ p: P2) -> CGPoint { CGPoint(x: origin.x + p.x * scale, y: origin.y + p.y * scale) }
        func plan(_ c: CGPoint) -> P2 { P2(x: Double((c.x - origin.x) / scale), y: Double((c.y - origin.y) / scale)) }
    }

    private func mapping(_ size: CGSize) -> Mapping {
        let b = survey.wallBounds
        let fit = min(size.width / (b.width + 1.2), size.height / (b.height + 1.2))
        let s = max(1, fit) * zoom * pinch
        return Mapping(scale: s, origin: CGPoint(x: size.width / 2 + pan.width - b.center.x * s,
                                                 y: size.height / 2 + pan.height - b.center.y * s))
    }

    private func nearest(_ c: CGPoint, _ m: Mapping) -> Device? {
        func d(_ x: Device) -> CGFloat { let p = m.screen(x.pos); return hypot(p.x - c.x, p.y - c.y) }
        return survey.devices.filter { d($0) < 26 }.min { d($0) < d($1) }
    }

    private func place(_ kind: DeviceKind, _ p: P2) -> P2 { kind.snapsToWall ? survey.snapped(p) : p }

    // MARK: Gesturi

    private func tap(_ c: CGPoint, _ m: Mapping) {
        if let hit = nearest(c, m) { editing = hit; return }
        guard let tool else { return }
        let pos = place(tool, m.plan(c))
        if tool == .panel, let i = survey.devices.firstIndex(where: { $0.kind == .panel }) {
            survey.devices[i].pos = pos // un singur tablou pe plan
            return
        }
        survey.devices.append(Device(kind: tool, pos: pos, height: tool.defaultHeight(ceiling: survey.ceiling),
                                     circuitID: tool == .panel ? nil : circuitID))
    }

    private func drag(_ m: Mapping) -> some Gesture {
        DragGesture(minimumDistance: 8)
            .onChanged { v in
                if dragged == nil && panStart == nil {
                    if let hit = nearest(v.startLocation, m) { dragged = hit.id } else { panStart = pan }
                }
                if let id = dragged, let i = survey.devices.firstIndex(where: { $0.id == id }) {
                    survey.devices[i].pos = place(survey.devices[i].kind, m.plan(v.location))
                } else if let s = panStart {
                    pan = CGSize(width: s.width + v.translation.width, height: s.height + v.translation.height)
                }
            }
            .onEnded { _ in dragged = nil; panStart = nil }
    }

    // MARK: Desen

    private func draw(_ ctx: GraphicsContext, _ m: Mapping) {
        for shape in PlanShapes.build(survey, routes: showRoutes, dims: showDims) {
            switch shape {
            case let .line(a, b, layer):
                var p = Path()
                p.move(to: m.screen(a)); p.addLine(to: m.screen(b))
                ctx.stroke(p, with: .color(layer.color),
                           style: StrokeStyle(lineWidth: layer == .walls ? max(3, 0.08 * m.scale) : 1.5,
                                              lineCap: .round, dash: layer == .routes ? [6, 4] : []))
            case let .circle(c, r, layer):
                let q = m.screen(c), rr = max(11, r * m.scale)
                let e = Path(ellipseIn: CGRect(x: q.x - rr, y: q.y - rr, width: 2 * rr, height: 2 * rr))
                ctx.fill(e, with: .color(Color(.systemBackground)))
                ctx.stroke(e, with: .color(layer.color), lineWidth: 1.5)
            case let .text(t, c, h, angle, layer):
                var g = ctx
                let q = m.screen(c)
                g.translateBy(x: q.x, y: q.y)
                g.rotate(by: .radians(angle))
                g.draw(Text(t).font(.system(size: max(10, h * m.scale))).foregroundColor(layer.color), at: .zero)
            }
        }
    }
}

extension Survey {
    /// Limitele pereților, ca planul să nu sară când muți un aparat.
    var wallBounds: Bounds {
        var s = self
        if !walls.isEmpty { s.devices = [] }
        return s.bounds
    }
}

extension PlanLayer {
    var color: Color {
        switch self {
        case .walls: return .primary
        case .doors: return .green
        case .windows: return .blue
        case .dims: return .secondary
        case .devices: return .red
        case .routes: return .orange
        }
    }
}

struct DeviceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var device: Device
    let survey: Survey
    let save: (Device) -> Void
    let delete: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(device.kind.title)
                    NumberRow(title: "Înălțime de montaj (m)", value: $device.height)
                    if device.kind != .panel {
                        Picker("Circuit", selection: $device.circuitID) {
                            Text("Fără circuit").tag(UUID?.none)
                            ForEach(survey.circuits) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                    TextField("Notă", text: $device.note)
                }
                Button("Șterge aparatul", role: .destructive) { dismiss(); delete() }
            }
            .navigationTitle(survey.label(for: device))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Renunță") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvează") { save(device); dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
