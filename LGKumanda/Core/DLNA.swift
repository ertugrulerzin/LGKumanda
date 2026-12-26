import Darwin
import Foundation

/// The TV's own media player over UPnP/DLNA (AVTransport). The phone serves a file on the local
/// network (MediaServer) and asks the TV to open its address; no pairing or permission is needed.
/// Volume (RenderingControl) is deliberately never touched.
enum DLNA {
    static let avTransport = "urn:schemas-upnp-org:service:AVTransport:1"

    enum Failure: LocalizedError {
        case notFound, rejected(String), badReply
        var errorDescription: String? {
            switch self {
            case .notFound: return "TV'nin medya oynatıcısı bulunamadı. TV açık ve aynı Wi-Fi ağında olmalı."
            case .rejected(let reason): return "TV dosyayı açmadı. \(reason)"
            case .badReply: return "TV'den anlaşılmayan bir cevap geldi."
            }
        }
    }

    enum Kind: Equatable { case photo, video }

    // MARK: Discovery

    /// The description address in an SSDP answer, only when it points at `host`.
    static func location(from response: String, host: String) -> URL? {
        for line in response.components(separatedBy: "\r\n") {
            guard let colon = line.firstIndex(of: ":"),
                  line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "location" else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard let url = URL(string: value), url.scheme?.lowercased() == "http", url.host == host,
                  url.user == nil, url.password == nil else { return nil }
            return url
        }
        return nil
    }

    /// The AVTransport control address in a device description, resolved against `location`.
    static func controlURL(description: Data, location: URL) -> URL? {
        let parser = XMLParser(data: description)
        let delegate = ServiceParser()
        parser.delegate = delegate
        guard parser.parse() || delegate.control != nil, let control = delegate.control?.trimmingCharacters(in: .whitespacesAndNewlines),
              !control.isEmpty else { return nil }
        let base = delegate.base.flatMap { URL(string: $0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? location
        guard let url = URL(string: control, relativeTo: base)?.absoluteURL,
              url.scheme?.lowercased() == "http", url.host == location.host else { return nil }
        return url
    }

    /// Asks `host` (unicast, and the SSDP group for TVs that only answer there) where its
    /// AVTransport description is. Blocking; run off the main thread.
    static func searchLocation(host: String, wait: TimeInterval = 3) -> URL? {
        guard TVProtocol.validHost(host) else { return nil }
        let descriptor = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { return nil }
        defer { Darwin.close(descriptor) }
        var wifi = UInt32(if_nametoindex("en0"))
        if wifi != 0 { _ = setsockopt(descriptor, IPPROTO_IP, IP_BOUND_IF, &wifi, socklen_t(MemoryLayout.size(ofValue: wifi))) }
        let query = Array("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: \(avTransport)\r\n\r\n".utf8)
        var tvAddress = in_addr()
        guard inet_pton(AF_INET, host, &tvAddress) == 1 else { return nil }
        for target in [host, "239.255.255.250"] {
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(1900).bigEndian
            inet_pton(AF_INET, target, &address.sin_addr)
            _ = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.sendto(descriptor, query, query.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        let end = Date().addingTimeInterval(wait)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < end {
            var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard Darwin.poll(&poller, 1, 200) > 0 else { continue }
            var from = sockaddr_in(); var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.recvfrom(descriptor, &buffer, buffer.count, 0, $0, &length) }
            }
            guard count > 0, from.sin_addr.s_addr == tvAddress.s_addr else { continue }
            if let url = location(from: String(decoding: buffer[0..<count], as: UTF8.self), host: host) { return url }
        }
        return nil
    }

    // MARK: Messages

    static func escape(_ text: String) -> String {
        var out = ""
        for c in text {
            switch c {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"": out += "&quot;"
            case "'": out += "&apos;"
            default: out.append(c)
            }
        }
        return out
    }

    static func contentFeatures(_ kind: Kind) -> String {
        // OP=01: byte ranges (seeking); FLAGS: streaming (video) or interactive (photo) transfer.
        kind == .video
            ? "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000"
            : "DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=00f00000000000000000000000000000"
    }

    /// DIDL-Lite item describing the file; most TVs refuse an address without it.
    static func metadata(url: URL, title: String, mime: String, kind: Kind, size: Int64?) -> String {
        let upnpClass = kind == .video ? "object.item.videoItem" : "object.item.imageItem.photo"
        let sizeAttribute = size.map { " size=\"\($0)\"" } ?? ""
        let didl = "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">"
            + "<item id=\"kumanda\" parentID=\"0\" restricted=\"1\"><dc:title>\(escape(title))</dc:title><upnp:class>\(upnpClass)</upnp:class>"
            + "<res protocolInfo=\"http-get:*:\(mime):\(contentFeatures(kind))\"\(sizeAttribute)>\(escape(url.absoluteString))</res></item></DIDL-Lite>"
        return didl
    }

    static func envelope(action: String, arguments: [(String, String)]) -> String {
        let body = arguments.map { "<\($0.0)>\(escape($0.1))</\($0.0)>" }.joined()
        return "<?xml version=\"1.0\" encoding=\"utf-8\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body>"
            + "<u:\(action) xmlns:u=\"\(avTransport)\"><InstanceID>0</InstanceID>\(body)</u:\(action)></s:Body></s:Envelope>"
    }

    /// "H:MM:SS" (optionally with a fraction) to seconds; NOT_IMPLEMENTED and junk give nil.
    static func seconds(_ time: String?) -> Double? {
        guard let time else { return nil }
        let parts = time.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let s = Double(parts[2]),
              h >= 0, m >= 0, s >= 0 else { return nil }
        return h * 3600 + m * 60 + s
    }

    static func time(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0).rounded())
        return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
    }

    /// The text of each leaf element in a SOAP reply, by local name.
    static func values(_ reply: Data) -> [String: String] {
        let parser = XMLParser(data: reply)
        let delegate = LeafParser()
        parser.delegate = delegate
        parser.parse()
        return delegate.values
    }
}

/// One TV's AVTransport service.
struct DLNARenderer: Sendable {
    let control: URL

    struct Position: Equatable { var position: Double; var duration: Double }

    /// Finds the TV's media player at `host`.
    static func find(host: String) async throws -> DLNARenderer {
        guard let location = await Task.detached(priority: .userInitiated, operation: { DLNA.searchLocation(host: host) }).value else {
            AppLog.log("cast", "renderer not found at \(host)")
            throw DLNA.Failure.notFound
        }
        var request = URLRequest(url: location, timeoutInterval: 5)
        request.setValue("Kumanda", forHTTPHeaderField: "User-Agent")
        let (data, _) = try await URLSession.shared.data(for: request)
        guard let control = DLNA.controlURL(description: data, location: location) else {
            AppLog.log("cast", "no AVTransport in \(location.absoluteString)")
            throw DLNA.Failure.notFound
        }
        AppLog.log("cast", "renderer \(control.absoluteString)")
        return DLNARenderer(control: control)
    }

    @discardableResult
    func call(_ action: String, _ arguments: [(String, String)] = []) async throws -> [String: String] {
        var request = URLRequest(url: control, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("text/xml; charset=\"utf-8\"", forHTTPHeaderField: "Content-Type")
        request.setValue("\"\(DLNA.avTransport)#\(action)\"", forHTTPHeaderField: "SOAPAction")
        request.httpBody = Data(DLNA.envelope(action: action, arguments: arguments).utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        let values = DLNA.values(data)
        guard (200..<300).contains(status) else {
            let reason = [values["errorCode"], values["errorDescription"]].compactMap { $0 }.joined(separator: " ")
            AppLog.log("cast", "\(action) HTTP \(status) \(reason)")
            throw DLNA.Failure.rejected(reason.isEmpty ? "(HTTP \(status))" : "(\(reason))")
        }
        return values
    }

    func open(_ url: URL, title: String, mime: String, kind: DLNA.Kind, size: Int64?) async throws {
        let metadata = DLNA.metadata(url: url, title: title, mime: mime, kind: kind, size: size)
        do {
            try await call("SetAVTransportURI", [("CurrentURI", url.absoluteString), ("CurrentURIMetaData", metadata)])
        } catch {
            // Some TVs refuse a new address while something plays; stop and try once more.
            _ = try? await call("Stop")
            try await call("SetAVTransportURI", [("CurrentURI", url.absoluteString), ("CurrentURIMetaData", metadata)])
        }
        try await play()
    }

    func play() async throws { try await call("Play", [("Speed", "1")]) }
    func pause() async throws { try await call("Pause") }
    func stop() async throws { try await call("Stop") }
    func seek(to seconds: Double) async throws { try await call("Seek", [("Unit", "REL_TIME"), ("Target", DLNA.time(seconds))]) }

    func position() async throws -> Position {
        let values = try await call("GetPositionInfo")
        return Position(position: DLNA.seconds(values["RelTime"]) ?? 0, duration: DLNA.seconds(values["TrackDuration"]) ?? 0)
    }

    /// PLAYING, PAUSED_PLAYBACK, STOPPED, TRANSITIONING or NO_MEDIA_PRESENT.
    func state() async throws -> String {
        try await call("GetTransportInfo")["CurrentTransportState"] ?? ""
    }
}

private final class ServiceParser: NSObject, XMLParserDelegate {
    var control: String?
    var base: String?
    private var text = ""
    private var serviceType = ""
    private var serviceControl = ""
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        text = ""
        if elementName == "service" { serviceType = ""; serviceControl = "" }
    }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        switch elementName {
        case "URLBase": base = text
        case "serviceType": serviceType = text.trimmingCharacters(in: .whitespacesAndNewlines)
        case "controlURL": serviceControl = text
        case "service":
            if control == nil, serviceType.hasPrefix("urn:schemas-upnp-org:service:AVTransport:") { control = serviceControl }
        default: break
        }
        text = ""
    }
}

private final class LeafParser: NSObject, XMLParserDelegate {
    var values: [String: String] = [:]
    private var text = ""
    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) { text = "" }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let name = elementName.split(separator: ":").last.map(String.init) ?? elementName
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !value.isEmpty, values[name] == nil { values[name] = value }
        text = ""
    }
}
