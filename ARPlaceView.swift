import SwiftUI
import ARKit
import SceneKit

@MainActor
final class ARPlaceModel: NSObject, ObservableObject, ARSCNViewDelegate {
    enum Phase: Equatable { case locating, align(Int), ready }
    @Published var phase: Phase = .locating
    @Published var status = ""
    @Published var alignError: Double?
    @Published var wallID: UUID?

    let view = ARSCNView(frame: .zero)
    private let plan = SCNNode()
    private var survey: Survey
    private var layers = SceneBuilder.Layers()
    private var outline = true
    private(set) var alignment = Alignment()
    private var firstPoint: V3?
    private var timer: Timer?
    private var usesMap = false
    /// Atingerea vine direct din ARSCNView, ca punctul să fie în coordonatele imaginii.
    var onTap: ((CGPoint) -> Void)?

    init(survey: Survey) {
        self.survey = survey
        super.init()
        wallID = survey.walls.max { $0.length < $1.length }?.id
        view.delegate = self
        view.automaticallyUpdatesLighting = true
        view.autoenablesDefaultLighting = true
        view.scene.rootNode.addChildNode(plan)
        plan.isHidden = true
        view.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) { onTap?(g.location(in: view)) }

    func start() {
        let c = ARWorldTrackingConfiguration()
        c.planeDetection = [.horizontal, .vertical]
        if survey.scanAlignment != nil, let data = try? Data(contentsOf: SurveyStore.mapURL(survey.id)),
           let map = try? NSKeyedUnarchiver.unarchivedObject(ofClass: ARWorldMap.self, from: data) {
            c.initialWorldMap = map
            usesMap = true
            phase = .locating
        } else {
            phase = .align(0)
        }
        view.session.run(c, options: [.resetTracking, .removeExistingAnchors])
        // Imaginea pentru PC sau televizor se ia doar când o privește cineva.
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, MirrorServer.shared.hasViewers else { return }
                MirrorServer.shared.push(self.view.snapshot())
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        view.session.pause()
    }

    func update(_ s: Survey, _ l: SceneBuilder.Layers, outline: Bool) {
        survey = s
        layers = l
        self.outline = outline
        rebuild()
    }

    private func rebuild() {
        plan.childNodes.forEach { $0.removeFromParentNode() }
        plan.addChildNode(SceneBuilder.content(survey, layers))
        if outline { plan.addChildNode(SceneBuilder.outline(survey)) }
    }

    private func apply(_ a: Alignment) {
        alignment = a
        // Rotația din plan este în sens invers față de cea din SceneKit.
        plan.eulerAngles = SCNVector3(0, Float(-a.angle), 0)
        plan.position = SCNVector3(Float(a.origin.x), Float(a.origin.y), Float(a.origin.z))
        plan.isHidden = false
        phase = .ready
    }

    nonisolated func session(_ session: ARSession, cameraDidChangeTrackingState camera: ARCamera) {
        let state = camera.trackingState
        DispatchQueue.main.async {
            switch state {
            case .normal:
                self.status = ""
                if self.phase == .locating, self.usesMap, let a = self.survey.scanAlignment { self.apply(a) }
            case .limited(.relocalizing): self.status = "Îndreaptă telefonul spre locul unde ai terminat scanarea și mișcă-l încet."
            case .limited(.excessiveMotion): self.status = "Mișcă telefonul mai încet."
            case .limited(.insufficientFeatures): self.status = "Prea puține detalii sau prea puțină lumină."
            default: self.status = "Se pregătește urmărirea…"
            }
        }
    }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        let text = error.localizedDescription
        DispatchQueue.main.async { self.status = text }
    }

    // MARK: Aliniere manuală

    func realign() {
        firstPoint = nil
        alignError = nil
        plan.isHidden = true
        phase = .align(0)
    }

    /// Capetele peretelui ales: întâi cel din stânga, privit din cameră.
    private var wallEnds: (P2, P2)? {
        guard let w = survey.walls.first(where: { $0.id == wallID }) else { return nil }
        let n = survey.inward(w, at: P2(x: (w.a.x + w.b.x) / 2, y: (w.a.y + w.b.y) / 2))
        let right = P2(x: n.y, y: -n.x)
        return (w.b.x - w.a.x) * right.x + (w.b.y - w.a.y) * right.y > 0 ? (w.a, w.b) : (w.b, w.a)
    }

    func mark() {
        let c = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        var found: ARRaycastResult?
        for target in [ARRaycastQuery.Target.existingPlaneGeometry, .estimatedPlane] where found == nil {
            if let q = view.raycastQuery(from: c, allowing: target, alignment: .any) { found = view.session.raycast(q).first }
        }
        guard let t = found?.worldTransform.columns.3 else {
            status = "Nu am găsit suprafața. Apropie-te și mai încearcă."
            return
        }
        let p = V3(x: Double(t.x), y: Double(t.y), z: Double(t.z))
        guard let a = firstPoint else {
            firstPoint = p
            phase = .align(1)
            return
        }
        guard let ends = wallEnds, let fit = Alignment.fit(ends.0, ends.1, to: a, p) else {
            status = "Punctele sunt prea apropiate. Ia-o de la primul colț."
            firstPoint = nil
            phase = .align(0)
            return
        }
        alignError = fit.error
        apply(fit.0)
    }

    /// Reglaj fin, în metri, față de direcția în care privește telefonul.
    func nudge(right: Double = 0, forward: Double = 0, up: Double = 0, turn: Double = 0) {
        guard let pov = view.pointOfView else { return }
        let f = pov.simdWorldFront, l = max(0.001, (f.x * f.x + f.z * f.z).squareRoot())
        let fx = Double(f.x / l), fz = Double(f.z / l)
        let move = V3(x: fx * forward - fz * right, y: up, z: fz * forward + fx * right)
        let here = alignment.plan(V3(x: Double(pov.simdWorldPosition.x), y: 0, z: Double(pov.simdWorldPosition.z)))
        apply(alignment.adjusted(move: move, turn: turn, around: here.flat))
    }

    /// Punctul de pe perete sau tavan aflat sub deget.
    func locate(_ c: CGPoint, ceiling: Bool) -> P3? {
        let a = view.unprojectPoint(SCNVector3(Float(c.x), Float(c.y), 0)), b = view.unprojectPoint(SCNVector3(Float(c.x), Float(c.y), 1))
        return survey.hit(origin: V3(x: Double(a.x), y: Double(a.y), z: Double(a.z)),
                          direction: V3(x: Double(b.x - a.x), y: Double(b.y - a.y), z: Double(b.z - a.z)), ceilingOnly: ceiling, alignment)
    }

    /// Aparatul cel mai apropiat de atingere.
    func device(near c: CGPoint) -> Device? {
        func d(_ x: Device) -> CGFloat {
            let v = alignment.world(P3(x.pos, x.height))
            let q = view.projectPoint(SCNVector3(Float(v.x), Float(v.y), Float(v.z)))
            return q.z < 1 ? hypot(CGFloat(q.x) - c.x, CGFloat(q.y) - c.y) : .infinity
        }
        return survey.devices.filter { d($0) < 40 }.min { d($0) < d($1) }
    }
}

private struct ARContainer: UIViewRepresentable {
    let model: ARPlaceModel
    func makeUIView(context: Context) -> ARSCNView { model.view }
    func updateUIView(_ v: ARSCNView, context: Context) {}
}

struct ARPlaceView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var survey: Survey
    @StateObject private var model: ARPlaceModel
    @State private var layers = SceneBuilder.Layers()
    @State private var outline = true
    @State private var tool: DeviceKind?
    @State private var circuitID: UUID?
    @State private var editing: Device?
    @State private var tuning = false
    @State private var mirroring = false

    init(survey: Binding<Survey>) {
        _survey = survey
        _model = StateObject(wrappedValue: ARPlaceModel(survey: survey.wrappedValue))
    }

    var body: some View {
        ARContainer(model: model)
            .ignoresSafeArea()
            .overlay {
                // Crucea stă în mijlocul imaginii întregi, nu al zonei sigure a ecranului.
                if case .align = model.phase {
                    ZStack {
                        Color.clear
                        Image(systemName: "plus").font(.largeTitle).foregroundStyle(.yellow)
                    }
                    .ignoresSafeArea().allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) { topBar }
            .overlay(alignment: .bottom) { bottomBar.padding() }
            .onAppear {
                UIApplication.shared.isIdleTimerDisabled = true
                model.update(survey, layers, outline: outline)
                model.onTap = { tap($0) }
                model.start()
            }
            .onDisappear {
                UIApplication.shared.isIdleTimerDisabled = false
                model.onTap = nil
                model.stop()
            }
            .onChange(of: survey) { refresh() }
            .onChange(of: outline) { refresh() }
            .sheet(item: $editing) { d in
                DeviceEditor(device: d, survey: survey) { new in
                    if let i = survey.devices.firstIndex(where: { $0.id == new.id }) { survey.devices[i] = new }
                } delete: { survey.devices.removeAll { $0.id == d.id } }
            }
            .sheet(isPresented: $mirroring) { MirrorView() }
    }

    private func refresh() { model.update(survey, layers, outline: outline) }

    private func layer(_ key: WritableKeyPath<SceneBuilder.Layers, Bool>) -> Binding<Bool> {
        Binding(get: { layers[keyPath: key] }, set: { layers[keyPath: key] = $0; refresh() })
    }

    private var topBar: some View {
        HStack {
            Button("Închide") { dismiss() }
            Spacer()
            Button { mirroring = true } label: { Label("Oglindire", systemImage: "tv") }
            Menu {
                Toggle("Aparate", isOn: layer(\.devices))
                Toggle("Circuite", isOn: layer(\.routes))
                Toggle("Cote", isOn: layer(\.dims))
                Toggle("Etichete", isOn: layer(\.labels))
                Toggle("Conturul pereților", isOn: $outline)
                Button("Reglaj fin") { tuning.toggle() }
                Button("Aliniază din nou") { model.realign() }
            } label: { Label("Afișare", systemImage: "slider.horizontal.3").labelStyle(.iconOnly).frame(width: 44, height: 36) }
        }
        .buttonStyle(.bordered).padding(8).background(.thinMaterial)
    }

    @ViewBuilder private var bottomBar: some View {
        VStack(spacing: 10) {
            if !model.status.isEmpty { Text(model.status).font(.subheadline).multilineTextAlignment(.center) }
            switch model.phase {
            case .locating:
                ProgressView("Se caută poziția camerei…")
                Button("Aliniază manual") { model.realign() }.buttonStyle(.bordered)
            case let .align(step):
                Picker("Perete", selection: $model.wallID) {
                    ForEach(survey.walls) { w in
                        Text("\(survey.wallName(w.id) ?? "") · \(Calc.num(w.length, 2)) m").tag(UUID?.some(w.id))
                    }
                }
                .disabled(step == 1)
                Text(step == 0 ? "Stai cu fața la perete. Pune crucea pe colțul lui din stânga, jos la pardoseală."
                     : "Acum pune crucea pe colțul din dreapta al aceluiași perete, jos la pardoseală.")
                    .font(.subheadline).multilineTextAlignment(.center)
                Button("Marchează colțul \(step + 1) din 2") { model.mark() }.buttonStyle(.borderedProminent)
                    .disabled(survey.walls.isEmpty)
            case .ready:
                if tuning { tuner } else { palette }
            }
        }
        .padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
    }

    private var tuner: some View {
        VStack(spacing: 8) {
            Text("Potrivește conturul peste colțuri: 1 cm sau 0,25° la o apăsare").font(.footnote)
            HStack {
                Button { model.nudge(right: -0.01) } label: { Image(systemName: "arrow.left") }
                Button { model.nudge(right: 0.01) } label: { Image(systemName: "arrow.right") }
                Button { model.nudge(forward: 0.01) } label: { Image(systemName: "arrow.up.forward") }
                Button { model.nudge(forward: -0.01) } label: { Image(systemName: "arrow.down.backward") }
            }
            HStack {
                Button { model.nudge(up: 0.01) } label: { Image(systemName: "arrow.up.to.line") }
                Button { model.nudge(up: -0.01) } label: { Image(systemName: "arrow.down.to.line") }
                Button { model.nudge(turn: -0.25 * .pi / 180) } label: { Image(systemName: "rotate.left") }
                Button { model.nudge(turn: 0.25 * .pi / 180) } label: { Image(systemName: "rotate.right") }
                Button("Gata") { tuning = false }
            }
        }
        .buttonStyle(.bordered).buttonRepeatBehavior(.enabled)
    }

    private var palette: some View {
        VStack(spacing: 8) {
            if let e = model.alignError {
                Text("Peretele măsurat diferă de plan cu \(Calc.num(e * 100, 1)) cm.").font(.footnote)
                    .foregroundStyle(e > 0.03 ? Color.orange : Color.primary)
            }
            Text(tool.map { "Atinge \($0.snapsToWall ? "peretele" : "tavanul") ca să pui: \($0.title)" } ?? "Alege un aparat sau atinge unul ca să îl editezi")
                .font(.footnote)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(DeviceKind.allCases) { k in
                        Button { tool = tool == k ? nil : k } label: {
                            VStack(spacing: 2) { SymbolIcon(kind: k).frame(width: 40, height: 28); Text(k.title).font(.caption2) }
                        }
                        .buttonStyle(.bordered).tint(tool == k ? Color.accentColor : Color.secondary)
                    }
                }
            }
            Picker("Circuit", selection: $circuitID) {
                Text("Fără circuit").tag(UUID?.none)
                ForEach(survey.circuits) { Text($0.name).tag(UUID?.some($0.id)) }
            }
        }
    }

    private func tap(_ c: CGPoint) {
        guard model.phase == .ready, !tuning else { return }
        if let d = model.device(near: c) { editing = d; return }
        guard let tool, let p = model.locate(c, ceiling: !tool.snapsToWall) else { return }
        let pos = tool.snapsToWall ? survey.snapped(p.flat) : p.flat
        let height = tool.snapsToWall ? (p.h * 100).rounded() / 100 : tool.defaultHeight(ceiling: survey.ceiling, use: survey.use)
        if tool == .panel, let i = survey.devices.firstIndex(where: { $0.kind == .panel }) {
            survey.devices[i].pos = pos
            survey.devices[i].height = height
        } else {
            survey.devices.append(Device(kind: tool, pos: pos, height: height, circuitID: tool == .panel ? nil : circuitID))
        }
    }
}
