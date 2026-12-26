import Foundation
import Network

/// A tiny HTTP server on the phone that gives the TV the photo or video the user picked.
/// Only files registered here are served, each under an unguessable path, and only while the
/// "Fotoğraf ve video" screen is open. Byte ranges are supported so the TV can seek.
final class MediaServer: @unchecked Sendable {
    /// A file served where it is, or bytes made in memory (a photo turned into JPEG).
    struct Item: Sendable {
        var file: URL?
        var data: Data?
        let mime: String
        let kind: DLNA.Kind
        init(file: URL, mime: String, kind: DLNA.Kind) { self.file = file; self.mime = mime; self.kind = kind }
        init(data: Data, mime: String, kind: DLNA.Kind) { self.data = data; self.mime = mime; self.kind = kind }
        var size: Int64? {
            if let data { return Int64(data.count) }
            guard let file else { return nil }
            return (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value
        }
        var pathExtension: String {
            if let file { return file.pathExtension.lowercased() }
            return mime == "image/jpeg" ? "jpg" : "bin"
        }
    }

    private let queue = DispatchQueue(label: "com.ertugrul.LGKumanda.media")
    private var listener: NWListener?
    private var items: [String: Item] = [:]
    private(set) var port: UInt16?
    private let wifiOnly: Bool

    /// `wifiOnly: false` is for tests on the loopback interface.
    init(wifiOnly: Bool = true) { self.wifiOnly = wifiOnly }

    /// Starts listening on a free port; returns it once ready.
    func start() async throws -> UInt16 {
        if let port { return port }
        let parameters = NWParameters.tcp
        if wifiOnly { parameters.requiredInterfaceType = .wifi }
        let listener = try NWListener(using: parameters)
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        let port: UInt16 = try await withCheckedThrowingContinuation { continuation in
            var resumed = false
            listener.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    resumed = true
                    continuation.resume(throwing: error)
                case .cancelled:
                    resumed = true
                    continuation.resume(throwing: CancellationError())
                default: break
                }
            }
            listener.start(queue: queue)
        }
        queue.sync {
            self.listener = listener
            self.port = port
        }
        AppLog.log("cast", "server on port \(port)")
        return port
    }

    func stop() {
        queue.sync {
            listener?.cancel()
            listener = nil
            port = nil
            items.removeAll()
        }
    }

    /// Registers `item` and returns its path ("/m/<random>.<ext>").
    func publish(_ item: Item) -> String {
        let path = "/m/\(UUID().uuidString.lowercased()).\(item.pathExtension)"
        queue.sync { items[path] = item }
        return path
    }

    func withdraw(_ path: String) { queue.sync { _ = items.removeValue(forKey: path) } }

    // MARK: Connections

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(connection, buffer: Data())
    }

    private func receiveRequest(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [weak self] data, _, complete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                let head = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                self.respond(connection, to: MediaRequest(head: head))
            } else if error != nil || complete || buffer.count > 64 * 1024 {
                connection.cancel()
            } else {
                self.receiveRequest(connection, buffer: buffer)
            }
        }
    }

    private func respond(_ connection: NWConnection, to request: MediaRequest?) {
        guard let request, let item = items[request.path], let size = item.size else {
            send(connection, head: "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", body: nil)
            return
        }
        let reply = MediaRequest.reply(for: request, size: size, mime: item.mime, kind: item.kind)
        AppLog.log("cast", "\(request.method) \(reply.status) \(request.range ?? "-")")
        guard request.method == "GET", let range = reply.range else {
            send(connection, head: reply.head, body: nil)
            return
        }
        if let data = item.data {
            send(connection, head: reply.head, body: data.subdata(in: Int(range.lowerBound)..<Int(range.upperBound + 1)))
            return
        }
        guard let file = item.file, let handle = try? FileHandle(forReadingFrom: file) else {
            send(connection, head: "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", body: nil)
            return
        }
        try? handle.seek(toOffset: UInt64(range.lowerBound))
        connection.send(content: Data(reply.head.utf8), completion: .contentProcessed { [weak self] error in
            guard error == nil else { try? handle.close(); connection.cancel(); return }
            self?.stream(connection, handle: handle, remaining: range.upperBound - range.lowerBound + 1)
        })
    }

    private func stream(_ connection: NWConnection, handle: FileHandle, remaining: Int64) {
        guard remaining > 0, let chunk = try? handle.read(upToCount: Int(min(remaining, 256 * 1024))), !chunk.isEmpty else {
            try? handle.close()
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
            return
        }
        connection.send(content: chunk, completion: .contentProcessed { [weak self] error in
            guard error == nil, let self else { try? handle.close(); connection.cancel(); return }
            self.stream(connection, handle: handle, remaining: remaining - Int64(chunk.count))
        })
    }

    private func send(_ connection: NWConnection, head: String, body: Data?) {
        var data = Data(head.utf8)
        if let body { data.append(body) }
        connection.send(content: data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }
}

/// The parts of an HTTP request the server needs, and the reply head for it. Pure, for tests.
struct MediaRequest: Equatable {
    let method: String
    let path: String
    let range: String?
    let wantsFeatures: Bool

    init?(head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let first = lines.first?.split(separator: " ") ?? []
        guard first.count >= 2, ["GET", "HEAD"].contains(String(first[0])) else { return nil }
        method = String(first[0])
        path = String(first[1].split(separator: "?").first ?? "")
        var range: String?
        var features = false
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if name == "range" { range = value }
            if name == "getcontentfeatures.dlna.org" { features = value == "1" }
        }
        self.range = range
        wantsFeatures = features
    }

    /// The byte range asked for, clamped to the file; nil when it cannot be satisfied.
    static func byteRange(_ header: String?, size: Int64) -> ClosedRange<Int64>? {
        guard size > 0 else { return nil }
        guard let header, header.lowercased().hasPrefix("bytes=") else { return 0...(size - 1) }
        let spec = header.dropFirst(6).split(separator: ",").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else { return nil }
        if parts[0].isEmpty {
            guard let suffix = Int64(parts[1]), suffix > 0 else { return nil }
            return max(0, size - suffix)...(size - 1)
        }
        guard let start = Int64(parts[0]), start < size else { return nil }
        let end = parts[1].isEmpty ? size - 1 : min(Int64(parts[1]) ?? -1, size - 1)
        guard end >= start else { return nil }
        return start...end
    }

    static func reply(for request: MediaRequest, size: Int64, mime: String, kind: DLNA.Kind) -> (status: Int, head: String, range: ClosedRange<Int64>?) {
        let partial = request.range != nil
        guard let range = byteRange(request.range, size: size) else {
            return (416, "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(size)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", nil)
        }
        var lines = [partial ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK",
                     "Content-Type: \(mime)",
                     "Content-Length: \(range.upperBound - range.lowerBound + 1)",
                     "Accept-Ranges: bytes",
                     "transferMode.dlna.org: \(kind == .video ? "Streaming" : "Interactive")",
                     "Connection: close"]
        if partial { lines.append("Content-Range: bytes \(range.lowerBound)-\(range.upperBound)/\(size)") }
        if request.wantsFeatures { lines.append("contentFeatures.dlna.org: \(DLNA.contentFeatures(kind))") }
        return (partial ? 206 : 200, lines.joined(separator: "\r\n") + "\r\n\r\n", range)
    }
}
