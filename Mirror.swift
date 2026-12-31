import SwiftUI
import Network
import UIKit

/// Server web mic, din telefon: orice browser din aceeași rețea Wi-Fi vede AR-ul, planul și devizul.
final class MirrorServer: ObservableObject {
    static let shared = MirrorServer()
    @Published private(set) var address: String?
    @Published private(set) var problem: String?

    private let queue = DispatchQueue(label: "releveu.oglindire")
    private var listener: NWListener?
    /// Conexiunile care primesc imagini; `true` înseamnă că ultima imagine încă se trimite.
    private var viewers: [ObjectIdentifier: (NWConnection, Bool)] = [:]
    private var survey: Survey?
    private var book = PriceBook()
    private var code = ""
    private let lock = NSLock()
    private var viewerCount = 0

    private init() {
        // iOS oprește conexiunile în fundal, deci adresa afișată n-ar mai fi valabilă.
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            self?.stop()
        }
    }

    var hasViewers: Bool { lock.lock(); defer { lock.unlock() }; return viewerCount > 0 }

    func update(_ s: Survey, _ b: PriceBook) { queue.async { self.survey = s; self.book = b } }

    func start() {
        guard listener == nil else { return }
        problem = nil
        guard let ip = Self.wifiAddress() else { problem = "Telefonul nu este conectat la Wi-Fi."; return }
        // Codul din adresă împiedică accesul altora din rețea.
        let code = String(Int.random(in: 1000...9999))
        do {
            let p = NWParameters.tcp
            p.allowLocalEndpointReuse = true
            let l = try NWListener(using: p, on: 8080)
            l.newConnectionHandler = { [weak self] c in self?.accept(c) }
            l.stateUpdateHandler = { [weak self] st in
                DispatchQueue.main.async {
                    switch st {
                    case .ready: self?.address = "http://\(ip):8080/\(code)/"
                    case let .failed(e): self?.problem = e.localizedDescription; self?.stop()
                    default: break
                    }
                }
            }
            listener = l
            queue.async { self.code = code }
            l.start(queue: queue)
        } catch { problem = error.localizedDescription }
    }

    func stop() {
        listener?.cancel()
        listener = nil
        address = nil
        queue.async {
            self.viewers.values.forEach { $0.0.cancel() }
            self.viewers = [:]
            self.count()
        }
    }

    func push(_ image: UIImage) {
        let k = min(1, 1280 / max(image.size.width * image.scale, image.size.height * image.scale))
        let size = CGSize(width: image.size.width * image.scale * k, height: image.size.height * image.scale * k)
        queue.async {
            guard self.viewers.values.contains(where: { !$0.1 }) else { return }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            format.opaque = true
            let jpeg = UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.6) { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
            var part = Data("--cadru\r\nContent-Type: image/jpeg\r\nContent-Length: \(jpeg.count)\r\n\r\n".utf8)
            part.append(jpeg)
            part.append(Data("\r\n".utf8))
            for (id, v) in self.viewers where !v.1 {
                self.viewers[id]?.1 = true
                v.0.send(content: part, completion: .contentProcessed { [weak self] error in
                    if error != nil { self?.drop(id) } else { self?.viewers[id]?.1 = false }
                })
            }
        }
    }

    private func count() { lock.lock(); viewerCount = viewers.count; lock.unlock() }

    private func drop(_ id: ObjectIdentifier) {
        viewers.removeValue(forKey: id)?.0.cancel()
        count()
    }

    private func accept(_ c: NWConnection) {
        c.stateUpdateHandler = { [weak self] st in
            switch st {
            case .failed, .cancelled: self?.drop(ObjectIdentifier(c)); c.stateUpdateHandler = nil
            default: break
            }
        }
        c.start(queue: queue)
        read(c, Data())
    }

    private func read(_ c: NWConnection, _ got: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, done, error in
            guard let self else { return }
            let all = got + (data ?? Data())
            if all.range(of: Data("\r\n\r\n".utf8)) != nil {
                self.answer(c, String(decoding: all, as: UTF8.self))
            } else if done || error != nil || all.count > 16384 { c.cancel() } else { self.read(c, all) }
        }
    }

    private func answer(_ c: NWConnection, _ request: String) {
        let words = request.prefix { $0 != "\r\n" && $0 != "\r" }.split(separator: " ")
        let path = words.count > 1 ? String(words[1].prefix { $0 != "?" }) : ""
        guard words.first == "GET", path.hasPrefix("/\(code)/") else {
            reply(c, "text/html", "<!DOCTYPE html><meta charset=\"utf-8\"><p>Adresa nu este completă. Scrie și codul afișat pe telefon.</p>", status: "404 Not Found")
            return
        }
        switch path.dropFirst(code.count + 2) {
        case "": reply(c, "text/html", WebPages.page)
        case "plan.svg": reply(c, "image/svg+xml", survey.map(WebPages.plan) ?? "")
        case "schema.svg": reply(c, "image/svg+xml", survey.map(WebPages.schema) ?? "")
        case "date.html": reply(c, "text/html", survey.map { WebPages.tables($0, book) } ?? "")
        case "live.mjpg":
            let head = "HTTP/1.1 200 OK\r\nContent-Type: multipart/x-mixed-replace; boundary=cadru\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
            c.send(content: Data(head.utf8), completion: .contentProcessed { [weak self] error in
                guard error == nil, let self else { return }
                self.viewers[ObjectIdentifier(c)] = (c, false)
                self.count()
            })
        default: reply(c, "text/plain", "", status: "404 Not Found")
        }
    }

    private func reply(_ c: NWConnection, _ type: String, _ body: String, status: String = "200 OK") {
        let b = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type); charset=utf-8\r\nContent-Length: \(b.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
        c.send(content: Data(head.utf8) + b, completion: .contentProcessed { _ in c.cancel() })
    }

    /// Adresa IPv4 a telefonului în rețeaua Wi-Fi.
    private static func wifiAddress() -> String? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var next = list
        while let i = next {
            next = i.pointee.ifa_next
            guard let a = i.pointee.ifa_addr, a.pointee.sa_family == UInt8(AF_INET), String(cString: i.pointee.ifa_name) == "en0" else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(a, socklen_t(a.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 { return String(cString: host) }
        }
        return nil
    }
}

struct MirrorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var server = MirrorServer.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let a = server.address {
                        Text(a).font(.title3.monospaced().bold()).textSelection(.enabled)
                        Button("Oprește", role: .destructive) { server.stop() }
                    } else {
                        Button("Pornește oglindirea") { server.start() }
                    }
                    if let p = server.problem { Text(p).foregroundStyle(.orange) }
                } header: { Text("PC sau televizor cu browser") } footer: {
                    Text("Deschide adresa în browser, pe un dispozitiv din aceeași rețea Wi-Fi. Vezi AR-ul live, planul, schema și devizul. Ține aplicația deschisă pe telefon.")
                }
                Section("Televizor cu AirPlay") {
                    Text("Deschide Centrul de control, apasă Oglindire ecran și alege televizorul. Se vede tot ecranul telefonului.")
                }
            }
            .navigationTitle("Oglindire")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gata") { dismiss() } } }
        }
    }
}
