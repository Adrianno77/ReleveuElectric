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

            Section {
                Picker("Implicit", selection: Binding(get: { survey.defaultWiring ?? .conductors }, set: { survey.defaultWiring = $0 })) {
                    ForEach(Wiring.allCases) { Text($0.title).tag($0) }
                }
            } header: { Text("Soluția constructivă") } footer: { Text("Se poate schimba separat la fiecare circuit.") }
            Section {
                Picker("Destinație", selection: $survey.use) { ForEach(RoomUse.allCases) { Text($0.title).tag($0) } }
            } header: { Text("Încăpere") } footer: {
                Text("Stabilește înălțimile recomandate de I7 pentru prize și tablou.")
            }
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
            Text("\(result.wiringText) · \(c.breaker) A · \(result.deviceCount) aparate")
                .font(.subheadline)
            Text(result.lengthsText)
                .font(.subheadline)
            Text("\(Calc.num(result.current, 1)) A · ΔU \(Calc.num(result.voltageDrop, 2))%")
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
            Toggle("Protecție diferențială 30 mA", isOn: $circuit.hasRCD)
            Picker("Soluție constructivă", selection: $circuit.wiring) {
                Text("Ca la releveu").tag(Wiring?.none)
                ForEach(Wiring.allCases) { Text($0.title).tag(Wiring?.some($0)) }
            }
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
