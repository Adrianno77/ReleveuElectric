import SwiftUI
import RoomPlan
import ARKit
import AVFoundation
import simd

/// Clasa este la nivel de fișier și are nume fix, fiindcă protocolul RoomPlan cere NSCoding.
@objc(ReleveuScanController)
final class ScanController: NSObject, ObservableObject, NSCoding, RoomCaptureViewDelegate {
    enum Phase { case scanning, processing, ready, failed }
    @Published var phase: Phase = .scanning
    @Published var message = ""
    private(set) var room: CapturedRoom?
    /// Harta camerei, ca AR-ul să regăsească mai târziu aceeași poziție.
    private(set) var worldMap: ARWorldMap?
    private var view: RoomCaptureView?

    override init() { super.init() }
    required init?(coder: NSCoder) { return nil }
    func encode(with coder: NSCoder) {}

    func makeView() -> RoomCaptureView {
        let v = RoomCaptureView(frame: .zero)
        v.delegate = self
        view = v
        start()
        return v
    }

    func start() {
        room = nil
        worldMap = nil
        phase = .scanning
        view?.captureSession.run(configuration: RoomCaptureSession.Configuration())
    }

    func finish() {
        phase = .processing
        guard let capture = view?.captureSession else { return }
        capture.stop(pauseARSession: false)
        let session = capture.arSession
        session.getCurrentWorldMap { map, _ in
            DispatchQueue.main.async {
                self.worldMap = map
                session.pause()
            }
        }
    }

    func cancel() {
        view?.delegate = nil
        view?.captureSession.stop()
    }

    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
        if let error { fail(error) ; return false }
        return true
    }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {
        if let error { fail(error); return }
        DispatchQueue.main.async {
            guard !processedResult.walls.isEmpty else {
                self.message = "Nu a fost găsit niciun perete. Scanează din nou, mai încet și cu mai multă lumină."
                self.phase = .failed
                return
            }
            self.room = processedResult
            self.phase = .ready
        }
    }

    private func fail(_ error: Error) {
        DispatchQueue.main.async {
            self.message = error.localizedDescription
            self.phase = .failed
        }
    }
}

private struct CaptureContainer: UIViewRepresentable {
    let controller: ScanController
    func makeUIView(context: Context) -> RoomCaptureView { controller.makeView() }
    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}

struct ScanView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var controller = ScanController()
    @State private var allowed: Bool?
    let done: (Survey) -> Void

    var body: some View {
        Group {
            switch allowed {
            case .some(true): scanner
            case .some(false):
                ContentUnavailableView {
                    Label("Camera este blocată", systemImage: "camera.fill")
                } description: {
                    Text("Permite accesul la cameră din Configurări ca să poți scana.")
                } actions: {
                    Button("Deschide Configurări") {
                        if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) }
                    }
                    Button("Închide") { dismiss() }
                }
            case .none: ProgressView()
            }
        }
        .task { allowed = await AVCaptureDevice.requestAccess(for: .video) }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private var scanner: some View {
        CaptureContainer(controller: controller)
            .ignoresSafeArea()
            .overlay(alignment: .topLeading) {
                Button("Renunță") { controller.cancel(); dismiss() }
                    .buttonStyle(.bordered).background(.thinMaterial, in: Capsule()).padding()
            }
            .overlay(alignment: .bottom) {
                VStack(spacing: 12) {
                    switch controller.phase {
                    case .scanning:
                        Button("Termină scanarea") { controller.finish() }.buttonStyle(.borderedProminent)
                    case .processing:
                        ProgressView("Se construiește planul…")
                    case .ready:
                        Button("Folosește planul") { use() }.buttonStyle(.borderedProminent)
                        Button("Scanează din nou") { controller.start() }.buttonStyle(.bordered)
                    case .failed:
                        Text(controller.message).multilineTextAlignment(.center)
                        Button("Scanează din nou") { controller.start() }.buttonStyle(.borderedProminent)
                    }
                }
                .controlSize(.large).padding()
                .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
                .padding()
            }
    }

    private func use() {
        guard let room = controller.room else { return }
        var s = Survey(room: room, name: "Releveu \(Date().formatted(date: .numeric, time: .shortened))")
        do {
            let url = SurveyStore.modelURL(s.id)
            try? FileManager.default.removeItem(at: url)
            try room.export(to: url, exportOptions: .parametric)
            s.hasModel = true
        } catch {
            s.hasModel = false
        }
        if let map = controller.worldMap, let data = try? NSKeyedArchiver.archivedData(withRootObject: map, requiringSecureCoding: true) {
            try? data.write(to: SurveyStore.mapURL(s.id), options: .atomic)
        }
        dismiss()
        done(s)
    }
}

extension Survey {
    init(room: CapturedRoom, name: String) {
        self.init(name: name)

        func ends(_ f: CapturedRoom.Surface) -> (P2, P2) {
            let c = f.transform.columns.3, d = f.transform.columns.0
            let h = f.dimensions.x / 2
            return (P2(x: Double(c.x - d.x * h), y: Double(c.z - d.z * h)),
                    P2(x: Double(c.x + d.x * h), y: Double(c.z + d.z * h)))
        }
        func bottom(_ f: CapturedRoom.Surface) -> Double {
            Double(f.transform.columns.3.y - f.dimensions.y / 2)
        }

        let floorY = room.walls.map(bottom).min() ?? 0
        walls = room.walls.map { w in
            let e = ends(w)
            return Wall(a: e.0, b: e.1, height: Double(w.dimensions.y))
        }
        func add(_ list: [CapturedRoom.Surface], _ kind: OpeningKind) {
            openings += list.map { o in
                let e = ends(o)
                return Opening(kind: kind, a: e.0, b: e.1, height: Double(o.dimensions.y), sill: max(0, bottom(o) - floorY))
            }
        }
        add(room.doors, .door)
        add(room.windows, .window)
        add(room.openings, .passage)
        ceiling = walls.map(\.height).max() ?? 2.6

        // Aria podelei, din colțurile poligonului.
        let area = room.floors.reduce(0.0) { sum, f in
            let p = f.polygonCorners
            guard p.count >= 3 else { return sum }
            var v = simd_float3(repeating: 0)
            for i in p.indices { v += simd_cross(p[i], p[(i + 1) % p.count]) }
            return sum + Double(simd_length(v)) / 2
        }
        floorArea = area > 0 ? area : nil
        // Planul se rotește, deci se reține drumul înapoi spre spațiul scanării.
        let angle = alignToLongestWall()
        scanAlignment = Alignment(angle: -angle, origin: V3(x: 0, y: floorY, z: 0))
    }
}
