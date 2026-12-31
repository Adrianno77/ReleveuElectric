import SwiftUI
import QuickLook
import SceneKit

struct SurveyView: View {
    @EnvironmentObject private var store: SurveyStore
    @EnvironmentObject private var prices: PriceStore
    @State var survey: Survey
    @State private var tab = 0
    @State private var modelURL: URL?
    @State private var shared: SharedFile?
    @State private var exportError: String?
    @State private var showAR = false
    @State private var mirroring = false
    @State private var showVR = false

    var body: some View {
        VStack(spacing: 0) {
            Picker("Secțiune", selection: $tab) {
                Text("Plan").tag(0)
                Text("Circuite").tag(1)
                Text("Schemă").tag(2)
                Text("Deviz").tag(3)
            }
            .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
            switch tab {
            case 0: PlanEditorView(survey: $survey)
            case 1: CircuitsView(survey: $survey)
            case 2: SchematicView(survey: survey)
            default: EstimateView(survey: $survey)
            }
        }
        .navigationTitle($survey.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showAR = true } label: { Label("AR", systemImage: "arkit") }
                Menu {
                    Button("PDF cu plan, schemă și cote") { export("pdf") { PDFExport.data(survey) } }
                    Button("DXF pentru CAD") { export("dxf") { Data(TextExports.dxf(survey).utf8) } }
                    Button("CSV pentru Excel") { export("csv") { Data(TextExports.csv(survey).utf8) } }
                    Button("Deviz PDF") { export("pdf", suffix: " - deviz") { PDFExport.estimate(survey, prices.book) } }
                    Button("Deviz pentru Excel") { export("csv", suffix: " - deviz") { Data(Estimate.csv(survey, prices.book).utf8) } }
                    Button("Model 3D cu instalația") { showModel() }
                    Divider()
                    Button("Tur virtual și VR") { showVR = true }
                    Button("Oglindire pe PC sau TV") { mirroring = true }
                } label: { Label("Exportă", systemImage: "square.and.arrow.up") }
            }
        }
        .onChange(of: survey) { _, new in store.save(new); MirrorServer.shared.update(new, prices.book) }
        .onChange(of: prices.book) { _, b in MirrorServer.shared.update(survey, b) }
        .onAppear { MirrorServer.shared.update(survey, prices.book) }
        .fullScreenCover(isPresented: $showAR) { ARPlaceView(survey: $survey) }
        .fullScreenCover(isPresented: $showVR) { VRView(survey: survey) }
        .sheet(isPresented: $mirroring) { MirrorView() }
        .quickLookPreview($modelURL)
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .alert("Exportul nu a reușit", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(exportError ?? "") }
    }

    private func showModel() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Model 3D.usdz")
        try? FileManager.default.removeItem(at: url)
        if SceneBuilder.model(survey).write(to: url, options: nil, delegate: nil, progressHandler: nil) {
            modelURL = url
        } else if survey.hasModel {
            modelURL = SurveyStore.modelURL(survey.id)
        } else { exportError = "Modelul 3D nu a putut fi creat." }
    }

    private func export(_ ext: String, suffix: String = "", _ make: () throws -> Data) {
        do {
            let safe = survey.name.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe.isEmpty ? "Releveu" : safe)\(suffix).\(ext)")
            try make().write(to: url, options: .atomic)
            shared = SharedFile(url: url)
        } catch { exportError = error.localizedDescription }
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}
