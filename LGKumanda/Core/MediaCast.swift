import AVFoundation
import CoreTransferable
import Foundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A photo or video picked on the phone, prepared as a file the TV can open.
struct CastItem: Identifiable, Equatable {
    let id = UUID()
    let kind: DLNA.Kind
    let file: URL
    let mime: String
    let thumbnail: UIImage?
    let title: String
    var size: Int64? { (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.int64Value }
    static func == (a: CastItem, b: CastItem) -> Bool { a.id == b.id }
}

/// A picked video handed over as a file (no photo library permission needed).
struct PickedMovie: Transferable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { SentTransferredFile($0.url) } importing: { received in
            let copy = MediaCast.folder.appendingPathComponent(UUID().uuidString + "." + (received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension))
            try FileManager.default.createDirectory(at: MediaCast.folder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// Sends picked photos and videos to the TV's own player over DLNA, one at a time.
@MainActor @Observable final class MediaCast {
    static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Cast", isDirectory: true)
    /// Photos are made no larger than a 4K screen: smaller files open faster on the TV.
    static let longestSide: CGFloat = 3840

    private(set) var items: [CastItem] = []
    private(set) var current: Int?
    private(set) var preparing = 0
    private(set) var sending = false
    private(set) var error: String?
    private(set) var position: Double = 0
    private(set) var duration: Double = 0
    private(set) var playing = false
    var slideshow = false { didSet { scheduleSlide() } }

    @ObservationIgnored private let server = MediaServer()
    @ObservationIgnored private var renderer: (host: String, renderer: DLNARenderer)?
    @ObservationIgnored private var published: String?
    @ObservationIgnored private var poll: Task<Void, Never>?
    @ObservationIgnored private var slide: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    var currentItem: CastItem? { current.flatMap { items.indices.contains($0) ? items[$0] : nil } }

    func clearError() { error = nil }

    // MARK: Picking

    func add(_ picked: [PhotosPickerItem]) async {
        preparing += picked.count
        for item in picked {
            defer { preparing -= 1 }
            do {
                if let prepared = try await Self.prepare(item) { items.append(prepared) }
                else { error = "Bu öğe açılamadı." }
            } catch {
                AppLog.log("cast", "prepare failed \(error.localizedDescription)")
                self.error = "Seçilen öğe hazırlanamadı. \(error.localizedDescription)"
            }
        }
    }

    func remove(_ item: CastItem) {
        guard let index = items.firstIndex(of: item) else { return }
        if index == current { stop() }
        try? FileManager.default.removeItem(at: item.file)
        items.remove(at: index)
        if let current, current > index { self.current = current - 1 }
    }

    nonisolated static func prepare(_ item: PhotosPickerItem) async throws -> CastItem? {
        let types = item.supportedContentTypes
        if types.contains(where: { $0.conforms(to: .movie) }) {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { return nil }
            return await video(movie.url)
        }
        guard let data = try await item.loadTransferable(type: Data.self) else { return nil }
        return try photo(data)
    }

    /// Any photo (HEIC too) as an upright JPEG, at most 4K: every TV opens that.
    nonisolated static func photo(_ data: Data) throws -> CastItem? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        let scale = min(1, longestSide / max(size.width, size.height, 1))
        let target = CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        let upright = UIGraphicsImageRenderer(size: target, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: target)) }
        guard let jpeg = upright.jpegData(compressionQuality: 0.88) else { return nil }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        try jpeg.write(to: file)
        let thumb = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 240 * target.height / max(target.width, 1)), format: format)
            .image { context in upright.draw(in: context.format.bounds) }
        return CastItem(kind: .photo, file: file, mime: "image/jpeg", thumbnail: thumb, title: "Fotoğraf")
    }

    /// A video as MP4 when it can be rewrapped without re-encoding (iPhone videos are MOV);
    /// TVs accept MP4 more readily. Otherwise the original file is sent.
    nonisolated static func video(_ source: URL) async -> CastItem {
        let asset = AVURLAsset(url: source)
        var file = source
        var mime = source.pathExtension.lowercased() == "mp4" ? "video/mp4" : "video/quicktime"
        if source.pathExtension.lowercased() != "mp4",
           let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) {
            let output = source.deletingPathExtension().appendingPathExtension("mp4")
            export.outputURL = output
            export.outputFileType = .mp4
            await export.export()
            if export.status == .completed {
                try? FileManager.default.removeItem(at: source)
                file = output
                mime = "video/mp4"
            } else {
                AppLog.log("cast", "mp4 rewrap failed \(export.error?.localizedDescription ?? "")")
            }
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        let thumb = try? await generator.image(at: .zero).image
        return CastItem(kind: .video, file: file, mime: mime, thumbnail: thumb.map(UIImage.init(cgImage:)), title: "Video")
    }

    // MARK: Sending

    /// Opens item `index` on the TV at `host`.
    func show(_ index: Int, host: String?) async {
        guard items.indices.contains(index) else { return }
        guard let host, TVProtocol.validHost(host) else { error = "Önce Cihazlar'dan bir TV seç."; return }
        generation += 1
        let run = generation
        let item = items[index]
        current = index
        sending = true
        error = nil
        poll?.cancel()
        slide?.cancel()
        position = 0; duration = 0; playing = false
        defer { if run == generation { sending = false } }
        do {
            let renderer = try await renderer(for: host)
            let port = try await server.start()
            guard let phone = Self.phoneAddress(near: host) else { throw DLNA.Failure.notFound }
            let path = server.publish(MediaServer.Item(file: item.file, mime: item.mime, kind: item.kind))
            guard let url = URL(string: "http://\(phone):\(port)\(path)") else { return }
            AppLog.log("cast", "open \(item.kind) \(item.mime) \(item.size ?? 0) bytes")
            try await renderer.open(url, title: item.title, mime: item.mime, kind: item.kind, size: item.size)
            guard run == generation else { return }
            if let previous = published { server.withdraw(previous) }
            published = path
            playing = true
            UIApplication.shared.isIdleTimerDisabled = true
            if item.kind == .video { follow(renderer, run: run) } else { scheduleSlide() }
        } catch {
            guard run == generation else { return }
            AppLog.log("cast", "show failed \(error.localizedDescription)")
            if !(error is DLNA.Failure) { renderer = nil }
            self.error = (error as? LocalizedError)?.errorDescription ?? "TV'ye gönderilemedi. \(error.localizedDescription)"
        }
    }

    func next(host: String?) async {
        guard !items.isEmpty else { return }
        await show(((current ?? -1) + 1) % items.count, host: host)
    }

    func previous(host: String?) async {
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

    /// Stops the TV's player and stops serving files.
    func stop() {
        generation += 1
        poll?.cancel(); slide?.cancel()
        let renderer = renderer?.renderer
        if current != nil, let renderer { Task { try? await renderer.stop() } }
        current = nil
        playing = false
        sending = false
        if let published { server.withdraw(published) }
        published = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Leaving the screen: the TV stops and the prepared copies are deleted.
    func close() {
        stop()
        server.stop()
        for item in items { try? FileManager.default.removeItem(at: item.file) }
        items.removeAll()
    }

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
            guard let self, !Task.isCancelled, run == self.generation, let host = self.renderer?.host else { return }
            await self.next(host: host)
        }
    }

    /// The phone's Wi-Fi address on the TV's network.
    static func phoneAddress(near host: String) -> String? {
        let subnets = LocalSubnet.wifi()
        return (subnets.first { $0.contains(host) } ?? subnets.first)?.address
    }
}
