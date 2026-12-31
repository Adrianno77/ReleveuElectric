import SwiftUI
import ARKit
import SceneKit

/// Tur virtual prin camera scanată: pe tot ecranul sau împărțit pentru ochelari de tip Cardboard.
@MainActor
final class VRModel: NSObject, ObservableObject, ARSessionDelegate {
    @Published var stereo = false { didSet { layout() } }
    @Published var status = "Se pregătește urmărirea…"

    /// Conținutul este rotit cu 90°, fiindcă în ochelari telefonul stă culcat, iar aplicația rămâne pe portret.
    let holder = VRHolder()
    private let session = ARSession()
    private let rig = SCNNode()
    private let eyes = [SCNNode(), SCNNode()]
    private var timer: Timer?
    private static let eyeDistance: Float = 0.063

    init(survey: Survey) {
        super.init()
        let scene = SceneBuilder.model(survey, SceneBuilder.Layers())
        SceneBuilder.addFloorAndCeiling(survey, to: scene)
        scene.background.contents = UIColor(white: 0.55, alpha: 1)
        scene.rootNode.addChildNode(rig)
        let start = survey.startPoint
        // Originea ARKit este locul telefonului la pornire, deci la înălțimea ochilor.
        rig.position = SceneBuilder.vector(P3(start, min(1.6, survey.ceiling * 0.65)))
        for (e, v) in zip(eyes, holder.views) {
            let c = SCNCamera()
            c.zNear = 0.03
            c.zFar = 100
            e.camera = c
            rig.addChildNode(e)
            v.scene = scene
            v.pointOfView = e
            v.autoenablesDefaultLighting = true
            v.antialiasingMode = .multisampling2X
            v.rendersContinuously = true
            v.isUserInteractionEnabled = false
        }
        holder.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(step)))
        layout()
    }

    func start() {
        guard ARWorldTrackingConfiguration.isSupported else { status = "Telefonul acesta nu poate urmări mișcarea."; return }
        session.delegate = self
        session.run(ARWorldTrackingConfiguration(), options: [.resetTracking, .removeExistingAnchors])
        timer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, MirrorServer.shared.hasViewers else { return }
                MirrorServer.shared.push(self.holder.views[0].snapshot())
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        session.pause()
        holder.views.forEach { $0.isPlaying = false; $0.scene = nil }
    }

    private func layout() {
        holder.stereo = stereo
        for e in eyes {
            e.camera?.projectionDirection = .vertical
            e.camera?.fieldOfView = stereo ? 80 : 75
        }
    }

    /// O atingere mută privitorul cu jumătate de metru înainte, pe orizontală.
    @objc private func step() {
        let f = eyes[0].simdWorldFront, l = (f.x * f.x + f.z * f.z).squareRoot()
        guard l > 0.1 else { return }
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.25
        rig.simdPosition += simd_float3(f.x / l, 0, f.z / l) * 0.5
        SCNTransaction.commit()
    }

    nonisolated func session(_ session: ARSession, didUpdate frame: ARFrame) {
        let flat = frame.camera.viewMatrix(for: .landscapeRight).inverse, upright = frame.camera.viewMatrix(for: .portrait).inverse
        let tracking: Bool
        if case .normal = frame.camera.trackingState { tracking = true } else { tracking = false }
        DispatchQueue.main.async {
            let text = tracking ? "" : "Mișcă telefonul încet, ca să se orienteze."
            if self.status != text { self.status = text }
            for (i, e) in self.eyes.enumerated() {
                var shift = matrix_identity_float4x4
                if self.stereo { shift.columns.3.x = (i == 0 ? -0.5 : 0.5) * Self.eyeDistance }
                e.simdTransform = simd_mul(self.stereo ? flat : upright, shift)
            }
        }
    }

    nonisolated func session(_ session: ARSession, didFailWithError error: Error) {
        let text = error.localizedDescription
        DispatchQueue.main.async { self.status = text }
    }
}

final class VRHolder: UIView {
    let views = [SCNView(frame: .zero), SCNView(frame: .zero)]
    private let content = UIView()
    var stereo = false { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        addSubview(content)
        views.forEach { content.addSubview($0) }
    }

    required init?(coder: NSCoder) { return nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        content.transform = .identity
        content.bounds = CGRect(x: 0, y: 0, width: stereo ? h : w, height: stereo ? w : h)
        content.center = CGPoint(x: w / 2, y: h / 2)
        content.transform = stereo ? CGAffineTransform(rotationAngle: .pi / 2) : .identity
        let b = content.bounds
        views[0].frame = stereo ? CGRect(x: 0, y: 0, width: b.width / 2 - 1, height: b.height) : b
        views[1].frame = CGRect(x: b.width / 2 + 1, y: 0, width: b.width / 2 - 1, height: b.height)
        views[1].isHidden = !stereo
        views[1].isPlaying = stereo
    }
}

private struct VRContainer: UIViewRepresentable {
    let model: VRModel
    func makeUIView(context: Context) -> VRHolder { model.holder }
    func updateUIView(_ v: VRHolder, context: Context) {}
}

struct VRView: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model: VRModel
    @State private var mirroring = false

    init(survey: Survey) { _model = StateObject(wrappedValue: VRModel(survey: survey)) }

    var body: some View {
        VRContainer(model: model)
            .ignoresSafeArea()
            .overlay(alignment: .top) {
                HStack {
                    Button("Închide") { dismiss() }
                    Spacer()
                    if !model.stereo { Button { mirroring = true } label: { Label("Oglindire", systemImage: "tv") } }
                    Button(model.stereo ? "Ecran întreg" : "Ochelari VR") { model.stereo.toggle() }
                }
                .buttonStyle(.bordered).padding(8)
                .background(.thinMaterial.opacity(model.stereo ? 0 : 1))
            }
            .overlay(alignment: .bottom) {
                if !model.stereo {
                    Text(model.status.isEmpty ? "Rotește telefonul ca să privești în jur. O atingere te mută 0,5 m înainte." : model.status)
                        .font(.footnote).multilineTextAlignment(.center)
                        .padding(10).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10)).padding()
                }
            }
            .statusBarHidden()
            .onAppear { UIApplication.shared.isIdleTimerDisabled = true; model.start() }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false; model.stop() }
            .sheet(isPresented: $mirroring) { MirrorView() }
    }
}
