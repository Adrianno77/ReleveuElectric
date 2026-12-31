import SwiftUI

@main
struct ReleveuApp: App {
    @StateObject private var store = SurveyStore()
    @StateObject private var prices = PriceStore()
    var body: some Scene {
        WindowGroup { SurveyListView().environmentObject(store).environmentObject(prices) }
    }
}

@MainActor
final class SurveyStore: ObservableObject {
    @Published private(set) var surveys: [Survey] = []
    @Published var errorMessage: String?

    static let folder: URL = {
        let u = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Relevee", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }()

    static func mapURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).armap") }
    static func modelURL(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).usdz") }
    private func jsonURL(_ id: UUID) -> URL { Self.folder.appendingPathComponent("\(id.uuidString).json") }

    init() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Self.folder, includingPropertiesForKeys: nil)) ?? []
        surveys = files.filter { $0.pathExtension == "json" }
            .compactMap { try? JSONDecoder().decode(Survey.self, from: Data(contentsOf: $0)) }
            .sorted { $0.date > $1.date }
    }

    func save(_ s: Survey) {
        do {
            try JSONEncoder().encode(s).write(to: jsonURL(s.id), options: .atomic)
            if let i = surveys.firstIndex(where: { $0.id == s.id }) { surveys[i] = s } else { surveys.insert(s, at: 0) }
        } catch {
            errorMessage = "Releveul nu a putut fi salvat: \(error.localizedDescription)"
        }
    }

    func delete(_ s: Survey) {
        try? FileManager.default.removeItem(at: jsonURL(s.id))
        try? FileManager.default.removeItem(at: Self.modelURL(s.id))
        try? FileManager.default.removeItem(at: Self.mapURL(s.id))
        surveys.removeAll { $0.id == s.id }
    }
}
