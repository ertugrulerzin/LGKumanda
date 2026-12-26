import AVFoundation
import Foundation
import ImageIO
import Photos
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Something on the phone to show on the TV, used where it is: a photo library item or a file
/// from Files. Nothing is copied into the app beforehand.
enum CastSource: Identifiable, Equatable {
    case asset(PHAsset)
    case file(URL)
    /// A video found on a web page: the TV opens its address itself.
    case web(WebVideo)

    var id: String {
        switch self {
        case .asset(let asset): return "asset:" + asset.localIdentifier
        case .file(let url): return "file:" + url.absoluteString
        case .web(let video): return "web:" + video.id
        }
    }

    var kind: DLNA.Kind {
        switch self {
        case .asset(let asset): return asset.mediaType == .video ? .video : .photo
        case .file(let url): return CastSource.type(of: url).conforms(to: .image) ? .photo : .video
        case .web: return .video
        }
    }

    var title: String {
        switch self {
        case .asset(let asset): return asset.mediaType == .video ? "Video" : "Fotoğraf"
        case .file(let url): return url.deletingPathExtension().lastPathComponent
        case .web(let video): return video.title
        }
    }

    static func type(of url: URL) -> UTType {
        (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? UTType(filenameExtension: url.pathExtension) ?? .data
    }
}

/// Sends photos and videos to the TV's own player over DLNA, one at a time.
@MainActor @Observable final class MediaCast {
    /// Photos are made no larger than a 4K screen: smaller files open faster on the TV.
    static let longestSide: CGFloat = 3840
    /// Formats sent unchanged; anything else (HEIC, …) is turned into JPEG first.
    static let tvImageTypes: [UTType] = [.jpeg, .png]

    /// The list being shown, in order: next/previous and the slideshow walk through it.
    private(set) var items: [CastSource] = []
    private(set) var current: Int?
    private(set) var sending = false
    private(set) var error: String?
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var playing = false
    /// The video's file once known, for AirPlay playback.
    private(set) var videoURL: URL?
    var slideshow = false { didSet { scheduleSlide() } }

    @ObservationIgnored private let server = MediaServer()
    @ObservationIgnored private var renderer: (host: String, renderer: DLNARenderer)?
    @ObservationIgnored private var published: String?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var slide: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var host: String?

    var currentItem: CastSource? { current.flatMap { items.indices.contains($0) ? items[$0] : nil } }

    func clearError() { error = nil }

    // MARK: Sending

    /// Shows `items[index]` on the TV at `host`; `items` becomes the list next/previous follow.
    func show(_ index: Int, of items: [CastSource], host: String?) async {
        self.items = items
        await show(index, host: host)
    }

    private func show(_ index: Int, host: String?) async {
        guard items.indices.contains(index) else { return }
        guard let host, TVProtocol.validHost(host) else { error = "Önce Cihazlar'dan bir TV seç."; return }
        self.host = host
        generation += 1
        let run = generation
        let source = items[index]
        current = index
        sending = true
        error = nil
        poll?.cancel()
        slide?.cancel()
        position = 0; duration = 0; playing = false; videoURL = nil
        defer { if run == generation { sending = false } }
        do {
            if case .web(let video) = source {
                let renderer = try await renderer(for: host)
                guard run == generation else { return }
                AppLog.log("cast", "open web \(video.mimeType) \(video.url.host ?? "")")
                try await renderer.open(video.url, title: video.title, mime: Self.webMIME(video), kind: .video, size: nil)
                guard run == generation else { return }
                playing = true
                UIApplication.shared.isIdleTimerDisabled = true
                follow(renderer, run: run)
                return
            }
            async let found = renderer(for: host)
            let item = try await Self.servable(source)
            let renderer = try await found
            guard run == generation else { return }
            let port = try await server.start()
            guard let phone = Self.phoneAddress(near: host) else { throw DLNA.Failure.notFound }
            let path = server.publish(item)
            guard let url = URL(string: "http://\(phone):\(port)\(path)") else { return }
            AppLog.log("cast", "open \(source.kind) \(item.mime) \(item.size ?? 0) bytes")
            if source.kind == .video { videoURL = item.file }
            try await renderer.open(url, title: source.title, mime: item.mime, kind: source.kind, size: item.size)
            guard run == generation else { server.withdraw(path); return }
            if let previous = published { server.withdraw(previous) }
            published = path
            playing = true
            UIApplication.shared.isIdleTimerDisabled = true
            if source.kind == .video { follow(renderer, run: run) } else { scheduleSlide() }
        } catch {
            guard run == generation else { return }
            AppLog.log("cast", "show failed \(error.localizedDescription)")
            if !(error is DLNA.Failure) && !(error is Failure) { renderer = nil }
            current = nil
            self.error = (error as? LocalizedError)?.errorDescription ?? "TV'ye gönderilemedi. \(error.localizedDescription)"
        }
    }

    func next() async {
        guard !items.isEmpty else { return }
        await show(((current ?? -1) + 1) % items.count, host: host)
    }

    func previous() async {
        guard !items.isEmpty else { return }
        await show(((current ?? 1) - 1 + items.count) % items.count, host: host)
    }

    func toggle() async {
        guard let renderer = renderer?.renderer else { return }
        do {
            if playing { try await renderer.pause(); playing = false }
            else { try await renderer.play(); playing = true }
        } catch { self.error = (error as? LocalizedError)?.errorDescription }
    }

    func seek(to seconds: Double) async {
        guard let renderer = renderer?.renderer, duration > 0 else { return }
        let target = min(max(0, seconds), duration)
        position = target
        do { try await renderer.seek(to: target) } catch { self.error = (error as? LocalizedError)?.errorDescription }
    }

    /// Stops the TV's player and stops serving the file.
    func stop() {
        generation += 1
        poll?.cancel(); slide?.cancel()
        if current != nil, let renderer = renderer?.renderer { Task { try? await renderer.stop() } }
        current = nil
        playing = false
        sending = false
        videoURL = nil
        if let published { server.withdraw(published) }
        published = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Leaving the screen: the TV stops and the server closes.
    func close() {
        stop()
        server.stop()
    }

    // MARK: Preparing

    /// What the server gives the TV for `source`. Videos and TV-ready images are served from
    /// where they are; other images become an upright JPEG in memory.
    nonisolated static func servable(_ source: CastSource) async throws -> MediaServer.Item {
        switch source {
        case .file(let url):
            try local(url)
            let type = CastSource.type(of: url)
            if type.conforms(to: .image) {
                if tvImageTypes.contains(where: { type.conforms(to: $0) }), !needsShrinking(url) {
                    return MediaServer.Item(file: url, mime: type.preferredMIMEType ?? "image/jpeg", kind: .photo)
                }
                guard let data = try? Data(contentsOf: url), let jpeg = jpeg(data) else { throw Failure.unreadable }
                return MediaServer.Item(data: jpeg, mime: "image/jpeg", kind: .photo)
            }
            return MediaServer.Item(file: url, mime: videoMIME(url), kind: .video)
        case .web:
            throw Failure.unreadable
        case .asset(let asset):
            if asset.mediaType == .video {
                let url = try await videoFile(asset)
                return MediaServer.Item(file: url, mime: videoMIME(url), kind: .video)
            }
            let data = try await imageData(asset)
            guard let jpeg = jpeg(data) else { throw Failure.unreadable }
            return MediaServer.Item(data: jpeg, mime: "image/jpeg", kind: .photo)
        }
    }

    /// A file in iCloud Drive (or another provider) is downloaded first; reading waits for it.
    nonisolated static func local(_ url: URL) throws {
        var failure: NSError?
        var readable = false
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &failure) { _ in
            readable = FileManager.default.isReadableFile(atPath: url.path)
        }
        if let failure { throw failure }
        if !readable { throw Failure.unreadable }
    }

    enum Failure: LocalizedError {
        case unreadable, unavailable
        var errorDescription: String? {
            switch self {
            case .unreadable: return "Bu dosya açılamadı."
            case .unavailable: return "Bu öğe telefonda yok ve iCloud'dan indirilemedi."
            }
        }
    }

    /// iPhone videos are MOV; their container is the same family as MP4 and TVs that refuse
    /// "video/quicktime" accept them as MP4.
    /// HLS is announced with the name TV players know best.
    nonisolated static func webMIME(_ video: WebVideo) -> String {
        video.mimeType.contains("mpegurl") ? "application/x-mpegURL" : video.mimeType
    }

    nonisolated static func videoMIME(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "mkv": return "video/x-matroska"
        case "avi": return "video/x-msvideo"
        case "webm": return "video/webm"
        case "ts", "m2ts": return "video/mp2t"
        default: return "video/mp4"
        }
    }

    nonisolated static func needsShrinking(_ url: URL) -> Bool {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return true }
        let width = properties[kCGImagePropertyPixelWidth] as? CGFloat ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? CGFloat ?? 0
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return max(width, height) > longestSide || orientation != 1
    }

    /// Any image (HEIC too) as an upright JPEG, at most 4K: every TV opens that.
    nonisolated static func jpeg(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                        kCGImageSourceCreateThumbnailWithTransform: true,
                                        kCGImageSourceThumbnailMaxPixelSize: longestSide]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.88)
    }

    nonisolated static func imageData(_ asset: PHAsset) async throws -> Data {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        return try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, info in
                if let data { continuation.resume(returning: data) }
                else { continuation.resume(throwing: (info?[PHImageErrorKey] as? Error) ?? Failure.unavailable) }
            }
        }
    }

    /// The video's own file in the library. Edited or slow-motion videos have none; those are
    /// written once to a temporary file.
    nonisolated static func videoFile(_ asset: PHAsset) async throws -> URL {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.version = .current
        let video: AVAsset = try await withCheckedThrowingContinuation { continuation in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, info in
                if let video { continuation.resume(returning: video) }
                else { continuation.resume(throwing: (info?[PHImageErrorKey] as? Error) ?? Failure.unavailable) }
            }
        }
        if let url = (video as? AVURLAsset)?.url { return url }
        guard let export = AVAssetExportSession(asset: video, presetName: AVAssetExportPresetHighestQuality) else { throw Failure.unavailable }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Cast", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = folder.appendingPathComponent(asset.localIdentifier.replacingOccurrences(of: "/", with: "-") + ".mp4")
        if FileManager.default.fileExists(atPath: output.path) { return output }
        export.outputURL = output
        export.outputFileType = .mp4
        await export.export()
        guard export.status == .completed else {
            AppLog.log("cast", "video export failed \(export.error?.localizedDescription ?? "")")
            throw Failure.unavailable
        }
        return output
    }

    // MARK: Following

    private func renderer(for host: String) async throws -> DLNARenderer {
        if let renderer, renderer.host == host { return renderer.renderer }
        let found = try await DLNARenderer.find(host: host)
        renderer = (host, found)
        return found
    }

    private func follow(_ renderer: DLNARenderer, run: Int) {
        poll = Task { [weak self] in
            var idle = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard let self, run == self.generation else { return }
                if let now = try? await renderer.position() {
                    self.position = now.position
                    if now.duration > 0 { self.duration = now.duration }
                }
                if let state = try? await renderer.state() {
                    self.playing = state == "PLAYING" || state == "TRANSITIONING"
                    // Stopped after it played to the end (or on the TV's own remote).
                    idle = state == "STOPPED" || state == "NO_MEDIA_PRESENT" ? idle + 1 : 0
                    if idle >= 3, self.duration > 0 { self.playing = false; return }
                }
            }
        }
    }

    private func scheduleSlide() {
        slide?.cancel()
        guard slideshow, currentItem?.kind == .photo, items.count > 1 else { return }
        let run = generation
        slide = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard let self, !Task.isCancelled, run == self.generation else { return }
            await self.next()
        }
    }

    /// The phone's Wi-Fi address on the TV's network.
    static func phoneAddress(near host: String) -> String? {
        let subnets = LocalSubnet.wifi()
        return (subnets.first { $0.contains(host) } ?? subnets.first)?.address
    }
}
