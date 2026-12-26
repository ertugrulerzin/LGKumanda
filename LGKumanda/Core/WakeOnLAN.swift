import Foundation
import Darwin

enum WakeOnLAN {
    enum Failure: LocalizedError {
        case invalidMAC, invalidAddress, socket, send
        var errorDescription: String? {
            switch self {
            case .invalidMAC: return "Geçerli bir MAC adresi gir: AA:BB:CC:DD:EE:FF."
            case .invalidAddress: return "Geçerli bir IPv4 yayın adresi gir."
            case .socket: return "Ağ bağlantısı açılamadı. Yerel ağ iznini kontrol et."
            case .send: return "Uyandırma paketi gönderilemedi. Wi-Fi bağlantını kontrol et."
            }
        }
    }
    static func packet(mac: String) throws -> Data {
        let parts = mac.replacingOccurrences(of: "-", with: ":").split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 6, parts.allSatisfy({ $0.count == 2 }),
              parts.compactMap({ UInt8($0, radix: 16) }).count == 6 else { throw Failure.invalidMAC }
        let bytes = parts.compactMap { UInt8($0, radix: 16) }
        return Data(Array(repeating: UInt8(255), count: 6) + Array(repeating: bytes, count: 16).flatMap { $0 })
    }
    // getinfo lists both NICs even when only one is in use. Match getStatus to
    // the paired IP rather than saving the first MAC (often the inactive NIC).
    static func networkIdentity(info: [String: Any], status: [String: Any], host: String) -> (mac: String, broadcast: String?)? {
        var candidates: [(mac: String, broadcast: String?)] = []
        for adapter in ["wired", "wifi"] {
            guard let entry = info[adapter + "Info"] as? [String: Any],
                  let mac = entry["macAddress"] as? String, (try? packet(mac: mac)) != nil,
                  !["00:00:00:00:00:00", "FF:FF:FF:FF:FF:FF"].contains(mac.uppercased().replacingOccurrences(of: "-", with: ":")) else { continue }
            let network = status[adapter] as? [String: Any] ?? [:]
            let broadcast = (network["netmask"] as? String).flatMap { LocalSubnet(address: host, mask: $0).broadcast }
            if network["ipAddress"] as? String == host, network["state"] as? String == "connected" {
                return (mac.uppercased().replacingOccurrences(of: "-", with: ":"), broadcast)
            }
            candidates.append((mac.uppercased().replacingOccurrences(of: "-", with: ":"), nil))
        }
        // Older firmware may expose only a single network interface.
        if candidates.count == 1 && status.isEmpty { return candidates[0] }
        // Without a status (some TVs answer getStatus with 404) the adapter in use is unknown:
        // keep every real one, cable first, and wake them all; a packet to the idle one is harmless.
        if candidates.count > 1, status.isEmpty { return (candidates.map(\.mac).joined(separator: ","), nil) }
        // The address did not match (another format, or a second address): the one adapter
        // reported as connected is the one in use.
        let connected = ["wired", "wifi"].filter { ((status[$0] as? [String: Any])?["state"] as? String) == "connected" }
        if connected.count == 1, let entry = info[connected[0] + "Info"] as? [String: Any],
           let mac = entry["macAddress"] as? String, (try? packet(mac: mac)) != nil,
           !["00:00:00:00:00:00", "FF:FF:FF:FF:FF:FF"].contains(mac.uppercased().replacingOccurrences(of: "-", with: ":")) {
            return (mac.uppercased().replacingOccurrences(of: "-", with: ":"), nil)
        }
        return nil
    }
    /// A short, log-safe summary of a connection-manager reply: adapters, state, address, MAC.
    static func describe(_ reply: [String: Any]) -> String {
        var parts: [String] = []
        for key in reply.keys.sorted() {
            guard let entry = reply[key] as? [String: Any] else { continue }
            let fields = ["state", "ipAddress", "macAddress"].compactMap { name in (entry[name] as? String).map { "\(name)=\($0)" } }
            parts.append("\(key){\(fields.joined(separator: ","))}")
        }
        return parts.isEmpty ? "-" : parts.joined(separator: " ")
    }
    /// The wake MACs in a saved field: one address or several separated by commas or spaces.
    static func macs(_ field: String) -> [String] {
        field.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }).reduce(into: [String]()) { list, part in
            let mac = part.uppercased().replacingOccurrences(of: "-", with: ":")
            guard (try? packet(mac: mac)) != nil, mac != "00:00:00:00:00:00", mac != "FF:FF:FF:FF:FF:FF", !list.contains(mac) else { return }
            list.append(mac)
        }
    }
    /// The field as typed, normalised; nil when any part is not a MAC address.
    static func macList(_ field: String) -> String? {
        let parts = field.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace })
        let valid = macs(field)
        guard !parts.isEmpty, valid.count == Set(parts.map { $0.uppercased().replacingOccurrences(of: "-", with: ":") }).count else { return nil }
        return valid.joined(separator: ",")
    }
    static func targets(host: String, broadcast: String, subnets: [LocalSubnet]) throws -> [String] {
        guard TVProtocol.validHost(host), LocalSubnet.number(broadcast) != nil,
              broadcast == "255.255.255.255" || TVProtocol.validHost(broadcast) else { throw Failure.invalidAddress }
        // Every Wi-Fi subnet's broadcast, not only the one holding the saved address: the TV may
        // have come back elsewhere. The /24 guess covers a phone whose mask could not be read.
        let guess = LocalSubnet(address: host, mask: "255.255.255.0").broadcast
        let addresses = [host] + subnets.compactMap(\.broadcast) + [guess, broadcast].compactMap { $0 }
        return addresses.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
    /// What actually left the phone. Without Apple's multicast entitlement iOS rejects
    /// every broadcast; only the unicast copy goes out, and a TV in standby does not
    /// answer ARP, so that copy only arrives while the phone still caches the TV's address.
    struct Delivery: Equatable {
        var unicast = false
        var broadcast = false
    }
    @discardableResult
    static func send(mac: String, host: String, broadcast: String) async throws -> Delivery {
        let packets = macs(mac).compactMap { try? packet(mac: $0) }
        guard !packets.isEmpty else { throw Failure.invalidMAC }
        let destinations = try targets(host: host, broadcast: broadcast, subnets: LocalSubnet.wifi())
        let descriptor = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard descriptor >= 0 else { throw Failure.socket }
        defer { Darwin.close(descriptor) }
        var enabled: Int32 = 1
        // An iPhone without the multicast entitlement can still send unicast.
        _ = setsockopt(descriptor, SOL_SOCKET, SO_BROADCAST, &enabled, socklen_t(MemoryLayout.size(ofValue: enabled)))
        // With mobile data on, iOS may route 255.255.255.255 to the cellular interface;
        // the wake packet must leave over Wi-Fi.
        var wifi = UInt32(if_nametoindex("en0"))
        if wifi != 0 { _ = setsockopt(descriptor, IPPROTO_IP, IP_BOUND_IF, &wifi, socklen_t(MemoryLayout.size(ofValue: wifi))) }
        var delivery = Delivery()
        var report: [String] = []
        for attempt in 0..<3 {
            try Task.checkCancellation()
            for target in destinations {
                for port: UInt16 in [9, 7] {
                    var address = sockaddr_in()
                    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                    address.sin_family = sa_family_t(AF_INET)
                    address.sin_port = port.bigEndian
                    guard inet_pton(AF_INET, target, &address.sin_addr) == 1 else { continue }
                    var outcome = "ok"
                    for data in packets {
                        let sent = data.withUnsafeBytes { bytes in
                            withUnsafePointer(to: &address) { pointer in
                                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                                    Darwin.sendto(descriptor, bytes.baseAddress, bytes.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                                }
                            }
                        }
                        if sent == data.count {
                            if target == host { delivery.unicast = true } else { delivery.broadcast = true }
                        } else {
                            outcome = String(cString: strerror(errno))
                        }
                    }
                    if attempt == 0 { report.append("\(target):\(port)=\(outcome)") }
                }
            }
            if attempt == 0 { AppLog.log("wake", "en0=\(wifi) macs=\(packets.count) " + report.joined(separator: " ")) }
            if attempt < 2 { try await Task.sleep(for: .milliseconds(300)) }
        }
        guard delivery.unicast || delivery.broadcast else { throw Failure.send }
        return delivery
    }
    /// LG TVs announce their wake MAC in the DIAL SSDP reply ("WAKEUP: MAC=…;Timeout=60").
    /// Used when the webOS network API does not report a usable MAC.
    static func wakeMAC(fromSSDP response: String) -> String? {
        for line in response.split(whereSeparator: \.isNewline) {
            guard let colon = line.firstIndex(of: ":"),
                  line[..<colon].trimmingCharacters(in: .whitespaces).uppercased() == "WAKEUP" else { continue }
            let value = String(line[line.index(after: colon)...])
            guard let range = value.range(of: "MAC=([0-9A-Fa-f]{2}([:-][0-9A-Fa-f]{2}){5})", options: .regularExpression) else { continue }
            let mac = value[range].dropFirst(4).uppercased().replacingOccurrences(of: "-", with: ":")
            if mac == "00:00:00:00:00:00" || mac == "FF:FF:FF:FF:FF:FF" { continue }
            return mac
        }
        return nil
    }
    /// Asks the TV directly (unicast, no multicast entitlement needed) for its DIAL announcement.
    static func discoverMAC(host: String, wait: Duration = .seconds(3)) async -> String? {
        guard TVProtocol.validHost(host) else { return nil }
        return await Task.detached(priority: .utility) { () -> String? in
            let descriptor = Darwin.socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
            guard descriptor >= 0 else { return nil }
            defer { Darwin.close(descriptor) }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = UInt16(1900).bigEndian
            guard inet_pton(AF_INET, host, &address.sin_addr) == 1 else { return nil }
            let request = Array("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 1\r\nST: urn:dial-multiscreen-org:service:dial:1\r\n\r\n".utf8)
            let sent = withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.sendto(descriptor, request, request.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard sent == request.count else { return nil }
            let deadline = ContinuousClock.now + wait
            var buffer = [UInt8](repeating: 0, count: 2048)
            while ContinuousClock.now < deadline, !Task.isCancelled {
                var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
                guard Darwin.poll(&poller, 1, 250) > 0 else { continue }
                var from = sockaddr_in(); var length = socklen_t(MemoryLayout<sockaddr_in>.size)
                let count = withUnsafeMutablePointer(to: &from) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        Darwin.recvfrom(descriptor, &buffer, buffer.count, 0, $0, &length)
                    }
                }
                guard count > 0, from.sin_addr.s_addr == address.sin_addr.s_addr else { continue }
                if let mac = wakeMAC(fromSSDP: String(decoding: buffer[0..<count], as: UTF8.self)) { return mac }
            }
            return nil
        }.value
    }
}
