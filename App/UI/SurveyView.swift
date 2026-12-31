import SwiftUI
import QuickLook

struct SurveyView: View {
    @EnvironmentObject private var store: SurveyStore
    @State var survey: Survey
    @State private var tab = 0
    @State private var modelURL: URL?
    @State private var shared: SharedFile?
    @State private var exportError: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Secțiune", selection: $tab) {
                Text("Plan").tag(0)
                Text("Circuite").tag(1)
                Text("Materiale").tag(2)
            }
            .pickerStyle(.segmented).padding(.horizontal).padding(.vertical, 8)
            switch tab {
            case 0: PlanEditorView(survey: $survey)
            case 1: CircuitsView(survey: $survey)
            default: MaterialsView(survey: $survey)
            }
        }
        .navigationTitle($survey.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if survey.hasModel {
                    Button { modelURL = SurveyStore.modelURL(survey.id) } label: { Label("Model 3D", systemImage: "cube") }
                }
                Menu {
                    Button("PDF cu plan și circuite") { export("pdf") { PDFExport.data(survey) } }
                    Button("DXF pentru CAD") { export("dxf") { Data(TextExports.dxf(survey).utf8) } }
                    Button("CSV pentru Excel") { export("csv") { Data(TextExports.csv(survey).utf8) } }
                    if survey.hasModel {
                        Button("Model 3D (USDZ)") { export("usdz") { try Data(contentsOf: SurveyStore.modelURL(survey.id)) } }
                    }
                } label: { Label("Exportă", systemImage: "square.and.arrow.up") }
            }
        }
        .onChange(of: survey) { _, new in store.save(new) }
        .quickLookPreview($modelURL)
        .sheet(item: $shared) { ShareSheet(url: $0.url) }
        .alert("Exportul nu a reușit", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(exportError ?? "") }
    }

    private func export(_ ext: String, _ make: () throws -> Data) {
        do {
            let safe = survey.name.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe.isEmpty ? "Releveu" : safe).\(ext)")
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
