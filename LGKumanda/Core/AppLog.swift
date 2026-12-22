import Foundation
import os
import UIKit

/// A small on-device log the user can share from Devices ("Kayıtları paylaş").
/// Lines stay on the phone; nothing is sent anywhere unless the user shares the file.
/// The file is capped: past 512 KB it moves to a single ".1" backup.
enum AppLog {
    private static let queue = DispatchQueue(label: "com.ertugrul.LGKumanda.log")
    private static let system = Logger(subsystem: "com.ertugrul.LGKumanda", category: "app")
    private static let limit = 512 * 1024
    nonisolated(unsafe) private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return f
    }()

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Logs", isDirectory: true)
    }
    static var file: URL { directory.appendingPathComponent("kumanda.log") }
    private static var backup: URL { directory.appendingPathComponent("kumanda.1.log") }

    /// Writes one line: "time [area] message".
    static func log(_ area: String, _ message: String) {
        let date = Date()
        system.info("[\(area, privacy: .public)] \(message, privacy: .public)")
        queue.async {
            let line = "\(stamp.string(from: date)) [\(area)] \(message)\n"
            let fm = FileManager.default
            try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
            if let size = (try? fm.attributesOfItem(atPath: file.path)[.size] as? Int) ?? nil, size > limit {
                try? fm.removeItem(at: backup)
                try? fm.moveItem(at: file, to: backup)
            }
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: file) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            } else {
                try? data.write(to: file)
            }
        }
    }

    /// The first line of every launch: app build, iOS and device, so a shared log explains itself.
    @MainActor static func launched() {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        var system = utsname(); uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        log("app", "launch \(version) (\(build)) iOS \(UIDevice.current.systemVersion) \(model)")
    }

    /// One file with the backup and the current log, oldest first, for the share sheet.
    static func export() throws -> URL {
        try queue.sync {
            let fm = FileManager.default
            var text = ""
            for url in [backup, file] where fm.fileExists(atPath: url.path) {
                text += (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            }
            if text.isEmpty { text = "Henüz kayıt yok.\n" }
            let day = DateFormatter()
            day.locale = Locale(identifier: "en_US_POSIX")
            day.dateFormat = "yyyyMMdd-HHmm"
            let out = fm.temporaryDirectory.appendingPathComponent("Kumanda-kayitlari-\(day.string(from: Date())).txt")
            try? fm.removeItem(at: out)
            try text.write(to: out, atomically: true, encoding: .utf8)
            return out
        }
    }

    static func clear() {
        queue.async {
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: backup)
        }
    }
}
