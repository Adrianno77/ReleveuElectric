import SwiftUI

struct DeviceEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var device: Device
    let survey: Survey
    let save: (Device) -> Void
    let delete: () -> Void

    private var isPanel: Bool { device.kind == .panel }
    private var warnings: [String] { survey.mountWarnings(for: device) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NumberRow(title: isPanel ? "Înălțimea laturii de sus (m)" : "Înălțime la ax (m)", value: $device.height)
                    horizontal
                } header: { Text("Cote de montaj") } footer: {
                    Text(device.kind.snapsToWall
                         ? "Stânga și dreapta sunt văzute din cameră, cu fața la perete. Distanța este până la axul aparatului."
                         : "Distanțele sunt de la pereți până la axul aparatului.")
                }
                if !warnings.isEmpty {
                    Section {
                        ForEach(warnings, id: \.self) {
                            Label($0, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                }
                Section {
                    if !isPanel {
                        Picker("Circuit", selection: $device.circuitID) {
                            Text("Fără circuit").tag(UUID?.none)
                            ForEach(survey.circuits) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                    TextField("Notă", text: $device.note)
                }
                if device.kind.isSwitch { control }
                Button("Șterge aparatul", role: .destructive) { dismiss(); delete() }
            }
            .navigationTitle("\(survey.label(for: device)) · \(device.kind.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Renunță") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Salvează") { save(device); dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Releveul cu modificările încă nesalvate ale acestui aparat.
    private var current: Survey {
        var s = survey
        if let i = s.devices.firstIndex(where: { $0.id == device.id }) { s.devices[i] = device }
        return s
    }

    @ViewBuilder private var control: some View {
        let s = current
        let lights = s.devices.filter { $0.kind.isLight && $0.circuitID == device.circuitID && device.circuitID != nil }
        ForEach(0..<device.kind.gangs, id: \.self) { g in
            Section {
                if lights.isEmpty {
                    Text("Pune întrerupătorul și corpurile de iluminat pe același circuit.").foregroundStyle(.secondary)
                }
                ForEach(lights) { l in
                    Toggle("\(s.label(for: l)) · \(l.kind.title)", isOn: Binding(
                        get: { s.controlled(by: device, gang: g).contains(l.id) },
                        set: { on in
                            var all = (0..<device.kind.gangs).map { s.controlled(by: device, gang: $0) }
                            all[g].removeAll { $0 == l.id }
                            if on { all[g].append(l.id) }
                            device.controls = all
                        }))
                }
            } header: {
                Text(device.kind.gangs > 1 ? "Clapeta \(["a", "b"][g]) comandă" : "Comandă")
            } footer: {
                if device.kind.isStairSwitch { Text("Alege aceleași corpuri la toate comutatoarele care le comandă.") }
            }
        }
    }

    @ViewBuilder private var horizontal: some View {
        let dims = survey.mountDims(for: device)
        if device.kind.snapsToWall {
            if let r = dims.first {
                Picker("Măsurat de la", selection: Binding(get: { r.key }, set: { device.refKey = $0 })) {
                    ForEach(survey.references(for: device)) { Text($0.title).tag($0.key) }
                }
                distanceRow("Distanță (m)", r)
            } else {
                Text("Aparatul nu este pe un perete.").foregroundStyle(.secondary)
            }
        } else {
            ForEach(dims) { distanceRow("Până la \($0.title) (m)", $0) }
        }
    }

    private func distanceRow(_ title: String, _ r: MountRef) -> some View {
        NumberRow(title: title, value: Binding(
            get: { (r.distance * 100).rounded() / 100 },
            set: { v in
                // Un „0” tastat la început nu mută aparatul pe reper.
                guard v >= 0.01, abs(v - r.distance) > 0.004 else { return }
                // Reperul rămâne același și după mutare.
                if device.kind.snapsToWall { device.refKey = r.key }
                device = survey.moved(device, from: r, to: v)
            }))
    }
}
