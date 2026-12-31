import SwiftUI

@MainActor
final class PriceStore: ObservableObject {
    private static let url = SurveyStore.folder.appendingPathComponent("preturi.prices")
    @Published var book: PriceBook { didSet { try? JSONEncoder().encode(book).write(to: Self.url, options: .atomic) } }
    init() { book = (try? JSONDecoder().decode(PriceBook.self, from: Data(contentsOf: Self.url))) ?? PriceBook() }
}

struct EstimateView: View {
    @Binding var survey: Survey
    @EnvironmentObject private var prices: PriceStore

    var body: some View {
        let lines = Estimate.lines(survey), t = Estimate.totals(lines, prices.book)
        List {
            Section {
                Picker("Material implicit", selection: Binding(get: { survey.defaultMaterial ?? .brick }, set: { survey.defaultMaterial = $0 })) {
                    ForEach(WallMaterial.allCases) { Text($0.title).tag($0) }
                }
                DisclosureGroup("Materialul fiecărui perete") {
                    ForEach($survey.walls) { $w in
                        Picker("\(survey.wallName(w.id) ?? "") · \(Calc.num(w.length, 2)) m", selection: $w.material) {
                            Text("implicit").tag(WallMaterial?.none)
                            ForEach(WallMaterial.allCases) { Text($0.title).tag(WallMaterial?.some($0)) }
                        }
                    }
                }
            } header: { Text("Pereți") } footer: { Text("Numerele M1, M2… sunt pe plan, lângă cote.") }

            let notes = Estimate.warnings(survey)
            if !notes.isEmpty {
                Section { ForEach(notes, id: \.self) { Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange) } }
            }
            section("Materiale", lines.filter { $0.section == .materials })
            section("Lucrări", lines.filter { $0.section == .works })
            Section {
                NumberRow(title: "TVA (%)", value: $prices.book.vat)
                LabeledContent("Materiale", value: "\(Calc.num(t.materials, 2)) lei")
                LabeledContent("Lucrări", value: "\(Calc.num(t.works, 2)) lei")
                LabeledContent("Total fără TVA", value: "\(Calc.num(t.net, 2)) lei")
                LabeledContent("Total cu TVA", value: "\(Calc.num(t.total, 2)) lei").font(.headline)
            } header: { Text("Total") } footer: {
                if t.missing > 0 { Text("\(t.missing) poziții nu au preț și nu sunt incluse în total.") }
            }
        }
    }

    private func section(_ title: String, _ lines: [EstimateLine]) -> some View {
        Section {
            if lines.isEmpty { Text("Pune aparate pe plan și leagă-le de circuite.").foregroundStyle(.secondary) }
            ForEach(lines) { l in
                VStack(alignment: .leading, spacing: 4) {
                    Text(l.name)
                    NumberRow(title: "\(Calc.num(l.quantity)) \(l.unit) × preț fără TVA", value: price(l)).font(.subheadline)
                    if let p = prices.book.prices[l.id], p > 0 {
                        Text("Valoare: \(Calc.num(p * l.quantity, 2)) lei").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        } header: { Text(title) }
    }

    private func price(_ l: EstimateLine) -> Binding<Double> {
        Binding(get: { prices.book.prices[l.id] ?? 0 }, set: { prices.book.prices[l.id] = $0 })
    }
}
