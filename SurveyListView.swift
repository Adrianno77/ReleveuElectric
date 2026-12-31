import SwiftUI
import RoomPlan

struct SurveyListView: View {
    @EnvironmentObject private var store: SurveyStore
    @State private var path: [UUID] = []
    @State private var scanning = false
    @State private var manual = false
    @State private var toDelete: Survey?

    private var canScan: Bool { RoomCaptureSession.isSupported }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(store.surveys) { s in
                    NavigationLink(value: s.id) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(s.name).font(.headline)
                            Text("\(s.date.formatted(date: .abbreviated, time: .shortened)) · \(s.devices.count) aparate · \(s.circuits.count) circuite")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    .swipeActions {
                        Button("Șterge") { toDelete = s }.tint(.red)
                    }
                }
            }
            .overlay {
                if store.surveys.isEmpty {
                    ContentUnavailableView("Niciun releveu", systemImage: "square.split.bottomrightquarter",
                                           description: Text("Scanează o încăpere sau introdu dimensiunile manual."))
                }
            }
            .navigationTitle("Relevee")
            .navigationDestination(for: UUID.self) { id in
                if let s = store.surveys.first(where: { $0.id == id }) { SurveyView(survey: s) }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button { scanning = true } label: {
                        Label("Scanează cu LiDAR", systemImage: "viewfinder").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent).disabled(!canScan)
                    if !canScan {
                        Text("Telefonul acesta nu are LiDAR.").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button { manual = true } label: {
                        Label("Introdu dimensiunile", systemImage: "ruler").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large).padding().background(.bar)
            }
            .fullScreenCover(isPresented: $scanning) { ScanView { open($0) } }
            .sheet(isPresented: $manual) { ManualRoomView { open($0) } }
            .confirmationDialog("Ștergi releveul „\(toDelete?.name ?? "")”?",
                                isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }),
                                titleVisibility: .visible) {
                Button("Șterge", role: .destructive) {
                    if let s = toDelete { store.delete(s) }
                    toDelete = nil
                }
            }
            .alert("Eroare", isPresented: Binding(get: { store.errorMessage != nil }, set: { if !$0 { store.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(store.errorMessage ?? "") }
        }
    }

    private func open(_ s: Survey) {
        store.save(s)
        path = [s.id]
    }
}

struct ManualRoomView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Cameră"
    @State private var width = 4.0
    @State private var depth = 3.0
    @State private var height = 2.6
    let done: (Survey) -> Void

    var body: some View {
        NavigationStack {
            Form {
                TextField("Nume", text: $name)
                NumberRow(title: "Lungime (m)", value: $width)
                NumberRow(title: "Lățime (m)", value: $depth)
                NumberRow(title: "Înălțime (m)", value: $height)
            }
            .navigationTitle("Cameră dreptunghiulară")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Renunță") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Creează") {
                        dismiss()
                        done(.rectangle(name: name, width: width, depth: depth, height: height))
                    }
                    .disabled(name.isEmpty || width <= 0 || depth <= 0 || height <= 0)
                }
            }
        }
    }
}

/// Câmp numeric care actualizează valoarea la fiecare tastă, cu virgulă sau punct.
struct NumberRow: View {
    let title: String
    @Binding var value: Double
    @State private var text = ""
    @FocusState private var focused: Bool

    private var shown: String { Calc.num((value * 100).rounded() / 100) }

    var body: some View {
        LabeledContent(title) {
            TextField(title, text: $text)
                .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                .focused($focused)
        }
        .onAppear { text = shown }
        .onChange(of: text) { _, new in
            guard focused, let v = Double(new.replacingOccurrences(of: ",", with: ".")), v >= 0, v.isFinite else { return }
            value = v
        }
        .onChange(of: value) { if !focused { text = shown } }
        .onChange(of: focused) { if !focused { text = shown } }
    }
}
