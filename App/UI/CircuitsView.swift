import SwiftUI

struct CircuitsView: View {
    @Binding var survey: Survey

    var body: some View {
        List {
            ForEach($survey.circuits) { $c in
                NavigationLink {
                    CircuitEditor(circuit: $c)
                } label: { CircuitRow(result: Calc.evaluate(c, in: survey)) }
            }
            .onDelete { idx in
                let ids = idx.map { survey.circuits[$0].id }
                for i in survey.devices.indices where ids.contains(where: { $0 == survey.devices[i].circuitID }) {
                    survey.devices[i].circuitID = nil
                }
                survey.circuits.removeAll { ids.contains($0.id) }
            }
            Menu {
                ForEach(CircuitType.allCases) { t in
                    Button(t.title) { survey.circuits.append(.preset(t, number: survey.circuits.count + 1)) }
                }
            } label: { Label("Adaugă circuit", systemImage: "plus") }

            Section("Calculul traseului") {
                NumberRow(title: "Înălțimea încăperii (m)", value: $survey.ceiling)
                NumberRow(title: "Traseu sub tavan (m)", value: $survey.settings.ceilingOffset)
                NumberRow(title: "Rezervă (%)", value: $survey.settings.reservePercent)
                NumberRow(title: "Capăt la fiecare conexiune (m)", value: $survey.settings.endAllowance)
            }
        }
    }
}

private struct CircuitRow: View {
    let result: CircuitResult
    var body: some View {
        let c = result.circuit
        VStack(alignment: .leading, spacing: 4) {
            Text(c.name).font(.headline)
            Text("\(c.threePhase ? 5 : 3)x\(Calc.num(c.section)) mm² · \(c.breaker) A · \(result.deviceCount) aparate")
                .font(.subheadline)
            Text("Cablu \(Calc.num(result.cableLength, 1)) m · \(Calc.num(result.current, 1)) A · ΔU \(Calc.num(result.voltageDrop, 2))%")
                .font(.subheadline).foregroundStyle(.secondary)
            ForEach(result.warnings, id: \.self) {
                Label($0, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(.orange)
            }
        }
    }
}

private struct CircuitEditor: View {
    @Binding var circuit: Circuit
    var body: some View {
        Form {
            TextField("Nume", text: $circuit.name)
            Picker("Tip", selection: $circuit.type) { ForEach(CircuitType.allCases) { Text($0.title).tag($0) } }
            NumberRow(title: "Putere (W)", value: $circuit.powerW)
            Toggle("Trifazat (400 V)", isOn: $circuit.threePhase)
            Picker("Secțiune", selection: $circuit.section) {
                ForEach(Calc.sections, id: \.self) { Text("\(Calc.num($0)) mm²").tag($0) }
            }
            Picker("Siguranță", selection: $circuit.breaker) {
                ForEach(Calc.breakers, id: \.self) { Text("\($0) A").tag($0) }
            }
            Section {} footer: {
                Text("Curentul admisibil este orientativ: cupru/PVC în tub, în perete izolant, la 30 °C. Verifică după modul real de pozare.")
            }
        }
        .navigationTitle(circuit.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct MaterialsView: View {
    @Binding var survey: Survey
    var body: some View {
        let lines = Calc.materials(survey)
        List {
            Section("Încăpere") {
                if let a = survey.floorArea { LabeledContent("Suprafață", value: "\(Calc.num(a, 2)) m²") }
                LabeledContent("Înălțime", value: "\(Calc.num(survey.ceiling, 2)) m")
            }
            Section {
                if lines.isEmpty { Text("Pune aparate pe plan ca să apară lista.").foregroundStyle(.secondary) }
                ForEach(lines) { LabeledContent($0.name, value: "\(Calc.num($0.quantity)) \($0.unit)") }
            } header: { Text("Materiale") } footer: {
                Text("Cablul este estimat pe trasee în unghi drept și include rezerva.")
            }
        }
    }
}
