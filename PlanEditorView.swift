import SwiftUI

struct PlanEditorView: View {
    @Binding var survey: Survey
    @State private var tool: DeviceKind?
    @State private var circuitID: UUID?
    @State private var editing: Device?
    @State private var showRoutes = true
    @State private var showDims = true
    @State private var showMounting = true
    @State private var zoom: CGFloat = 1
    @State private var pan: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @State private var panStart: CGSize?
    @State private var dragged: UUID?

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                let m = mapping(geo.size)
                Canvas { ctx, _ in
                    ShapeDrawing.draw(PlanShapes.build(survey, routes: showRoutes, dims: showDims, mounting: showMounting), in: ctx, m)
                }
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
                    Toggle("Cote pereți", isOn: $showDims)
                    Toggle("Cote de montaj", isOn: $showMounting)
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
                        Button { tool = tool == k ? nil : k } label: {
                            VStack(spacing: 2) {
                                SymbolIcon(kind: k).frame(width: 44, height: 30)
                                Text(k.title).font(.caption)
                            }
                        }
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

    private func mapping(_ size: CGSize) -> PlanMapping {
        let b = survey.wallBounds
        let fit = min(size.width / (b.width + 1.2), size.height / (b.height + 1.2))
        let s = max(1, fit) * zoom * pinch
        return PlanMapping(scale: s, origin: CGPoint(x: size.width / 2 + pan.width - b.center.x * s,
                                                 y: size.height / 2 + pan.height - b.center.y * s))
    }

    private func nearest(_ c: CGPoint, _ m: PlanMapping) -> Device? {
        func d(_ x: Device) -> CGFloat { let p = m.screen(x.pos); return hypot(p.x - c.x, p.y - c.y) }
        return survey.devices.filter { d($0) < 26 }.min { d($0) < d($1) }
    }

    private func place(_ kind: DeviceKind, _ p: P2) -> P2 { kind.snapsToWall ? survey.snapped(p) : p }

    // MARK: Gesturi

    private func tap(_ c: CGPoint, _ m: PlanMapping) {
        if let hit = nearest(c, m) { editing = hit; return }
        guard let tool else { return }
        let pos = place(tool, m.plan(c))
        if tool == .panel, let i = survey.devices.firstIndex(where: { $0.kind == .panel }) {
            survey.devices[i].pos = pos // un singur tablou pe plan
            return
        }
        survey.devices.append(Device(kind: tool, pos: pos, height: tool.defaultHeight(ceiling: survey.ceiling, use: survey.use),
                                     circuitID: tool == .panel ? nil : circuitID))
    }

    private func drag(_ m: PlanMapping) -> some Gesture {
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
}

extension Survey {
    /// Limitele pereților, ca planul să nu sară când muți un aparat.
    var wallBounds: Bounds {
        var s = self
        if !walls.isEmpty { s.devices = [] }
        return s.bounds
    }
}

