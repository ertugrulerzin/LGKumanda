import Foundation

/// A stable device UUID and the saved TLS pin survive DHCP address changes.
/// Names, shared certificates and IP addresses alone never select another device.
/// Records saved before the UUID was known match on the pin plus the TV's own wake MAC,
/// which the TV announces over DIAL before any pairing.
enum TVAddressRecovery {
    enum Result: Equatable {
        case found(Television), notFound, ambiguous, permissionDenied, cancelled
    }

    static func resolve(_ saved: Television, fingerprint: String, candidates: [Television], fingerprints: [String: String],
                        macs: [String: String] = [:]) -> Result {
        guard saved.secure, validPin(fingerprint) else { return .notFound }
        let uuid = saved.deviceUUID.flatMap { UUID(uuidString: $0) != nil ? $0 : nil }
        let savedMACs = WakeOnLAN.macs(saved.mac)
        guard uuid != nil || !savedMACs.isEmpty else { return .notFound }
        let matches = Set(candidates.filter { candidate in
            guard TVProtocol.validHost(candidate.host), fingerprints[candidate.host] == fingerprint else { return false }
            if let uuid, candidate.deviceUUID == uuid { return true }
            // Without a UUID on either side, the MAC decides; a TV that reports a different
            // UUID is another TV even when its MAC was misread.
            guard uuid == nil || candidate.deviceUUID == nil, !savedMACs.isEmpty,
                  let announced = normalizedMAC(macs[candidate.host] ?? "") else { return false }
            return savedMACs.contains(announced)
        }.map(\.host))
        guard matches.count <= 1 else { return .ambiguous }
        guard let host = matches.first else { return .notFound }
        var updated = saved
        updated.host = host
        return .found(updated)
    }

    static func canRecover(_ saved: Television) -> Bool {
        saved.secure && (saved.deviceUUID.flatMap { UUID(uuidString: $0) } != nil || !WakeOnLAN.macs(saved.mac).isEmpty)
    }

    static func validPin(_ fingerprint: String) -> Bool {
        fingerprint.count == 64 && fingerprint.allSatisfy(\.isHexDigit)
    }

    static func normalizedMAC(_ value: String) -> String? {
        let mac = value.trimmingCharacters(in: .whitespaces).uppercased().replacingOccurrences(of: "-", with: ":")
        guard (try? WakeOnLAN.packet(mac: mac)) != nil, mac != "00:00:00:00:00:00", mac != "FF:FF:FF:FF:FF:FF" else { return nil }
        return mac
    }

    /// Asks the network first (SSDP: a TV that is on answers within a second, at any address),
    /// then scans the phone's subnet address by address.
    @MainActor static func find(_ saved: Television, fingerprint: String) async -> Result {
        guard !Task.isCancelled else { return .cancelled }
        guard canRecover(saved), validPin(fingerprint) else { return .notFound }
        let quick = await quickFind(saved, fingerprint: fingerprint)
        switch quick {
        case .found, .ambiguous, .cancelled: return quick
        default: break
        }
        let discovery = TVDiscovery()
        await discovery.search(knownHosts: [saved.host], useMulticast: false)
        guard !Task.isCancelled else { return .cancelled }
        if discovery.permissionDenied { return .permissionDenied }
        let macs = await self.macs(for: saved, fingerprint: fingerprint, candidates: discovery.found, fingerprints: discovery.fingerprints)
        guard !Task.isCancelled else { return .cancelled }
        return resolve(saved, fingerprint: fingerprint, candidates: discovery.found, fingerprints: discovery.fingerprints, macs: macs)
    }

    /// Only the SSDP answer: cheap enough to repeat while waiting for a TV to come back on.
    static func quickFind(_ saved: Television, fingerprint: String, wait: TimeInterval = 2.5) async -> Result {
        guard canRecover(saved), validPin(fingerprint), !Task.isCancelled else { return .notFound }
        let hosts = await Task.detached(priority: .utility) { TVDiscovery.announcedHosts(wait: wait) }.value
        guard !Task.isCancelled else { return .cancelled }
        guard !hosts.isEmpty else { return .notFound }
        let candidates = await withTaskGroup(of: (Television, String)?.self) { group -> [(Television, String)] in
            for host in hosts.prefix(16) {
                group.addTask {
                    guard let certificate = await TVDiscovery.inspectCertificate(host), certificate.fingerprint == fingerprint else { return nil }
                    var tv = Television(name: saved.name, host: host)
                    tv.deviceUUID = await TVIdentityProbe.read(host: host, fingerprint: fingerprint)
                    return (tv, certificate.fingerprint)
                }
            }
            var found: [(Television, String)] = []
            for await item in group { if let item { found.append(item) } }
            return found
        }
        guard !Task.isCancelled else { return .cancelled }
        let tvs = candidates.map(\.0)
        let fingerprints = Dictionary(candidates.map { ($0.0.host, $0.1) }, uniquingKeysWith: { a, _ in a })
        let macs = await self.macs(for: saved, fingerprint: fingerprint, candidates: tvs, fingerprints: fingerprints)
        guard !Task.isCancelled else { return .cancelled }
        return resolve(saved, fingerprint: fingerprint, candidates: tvs, fingerprints: fingerprints, macs: macs)
    }

    /// Wake MACs of pinned candidates without a matching UUID, asked only when they decide.
    private static func macs(for saved: Television, fingerprint: String, candidates: [Television], fingerprints: [String: String]) async -> [String: String] {
        guard !WakeOnLAN.macs(saved.mac).isEmpty else { return [:] }
        let hosts = candidates.filter { fingerprints[$0.host] == fingerprint && ($0.deviceUUID == nil || saved.deviceUUID == nil) }.map(\.host)
        guard !hosts.isEmpty else { return [:] }
        return await withTaskGroup(of: (String, String?).self) { group in
            for host in hosts.prefix(16) { group.addTask { (host, await WakeOnLAN.discoverMAC(host: host, wait: .seconds(2))) } }
            var result: [String: String] = [:]
            for await (host, mac) in group { if let mac { result[host] = mac } }
            return result
        }
    }
}
