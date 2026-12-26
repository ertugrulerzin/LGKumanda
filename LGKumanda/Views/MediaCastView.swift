import AVKit
import ImageIO
import Photos
import SwiftUI
import UniformTypeIdentifiers

/// "Fotoğraf ve video": the phone's photos and videos, and files from Files, shown on the TV
/// with one tap, straight from where they are.
struct MediaCastView: View {
    enum Place: String, CaseIterable, Identifiable {
        case photos = "Fotoğraflar", files = "Dosyalar"
        var id: String { rawValue }
    }

    @EnvironmentObject private var client: TVClient
    @Environment(\.dismiss) private var dismiss
    @State private var cast = MediaCast()
    @State private var library = PhotoLibrary()
    @State private var place: Place = .photos
    @State private var files: [URL] = []
    @State private var importing = false
    @State private var airPlay: AirPlayItem?
    private var host: String? { client.selected?.host }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Kaynak", selection: $place) {
                    ForEach(Place.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16).padding(.vertical, 8)
                switch place {
                case .photos: photos
                case .files: fileList
                }
            }
            .safeAreaInset(edge: .bottom) { if let item = cast.currentItem { controls(item) } }
            .background(Theme.background)
            .navigationTitle("Fotoğraf ve video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.image, .movie, .video, .audiovisualContent],
                          allowsMultipleSelection: true) { result in
                guard case .success(let picked) = result else { return }
                for url in picked where !files.contains(url) {
                    // Used in place; access lasts until the screen closes.
                    if url.startAccessingSecurityScopedResource() || FileManager.default.isReadableFile(atPath: url.path) { files.append(url) }
                }
                if let first = picked.first, let index = files.firstIndex(of: first) { send(index, of: files.map(CastSource.file)) }
            }
            .alert("Gönderilemedi", isPresented: Binding(get: { cast.error != nil }, set: { if !$0 { cast.clearError() } })) {
                Button("Tamam", role: .cancel) { cast.clearError() }
            } message: { Text(cast.error ?? "") }
            .sheet(item: $airPlay) { item in AirPlayPlayer(url: item.url).ignoresSafeArea() }
            .task { await library.start() }
            .onDisappear {
                cast.close()
                library.stop()
                for url in files { url.stopAccessingSecurityScopedResource() }
            }
        }
    }

    private func send(_ index: Int, of items: [CastSource]) {
        Task { await cast.show(index, of: items, host: host) }
    }

    // MARK: Photos

    @ViewBuilder private var photos: some View {
        if library.allowed {
            ScrollView {
                if library.status == .limited {
                    HStack {
                        Text("Yalnızca seçtiğin fotoğraflar görünüyor.").font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        Button("Değiştir") { library.chooseMore() }.font(.footnote.weight(.semibold))
                    }.padding(.horizontal, 16)
                }
                if library.assets.isEmpty {
                    Text("Fotoğraf veya video yok.").foregroundStyle(.secondary).padding(.top, 40)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 4), spacing: 2) {
                    ForEach(Array(library.assets.enumerated()), id: \.element.localIdentifier) { index, asset in
                        Button { send(index, of: library.assets.map(CastSource.asset)) } label: {
                            AssetThumbnail(asset: asset, images: library.images)
                                .aspectRatio(1, contentMode: .fill)
                                .overlay { if cast.currentItem == .asset(asset) { Rectangle().stroke(Theme.accent, lineWidth: 4) } }
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityLabel(asset.mediaType == .video ? "Video" : "Fotoğraf")
                    }
                }
                Text("Dokunduğun fotoğraf veya video TV'de açılır. TV açık ve telefonla aynı Wi-Fi ağında olmalı; gönderirken Kumanda'yı açık tut.")
                    .font(.footnote).foregroundStyle(.secondary).padding(16)
            }
        } else if library.status == .notDetermined {
            ProgressView().frame(maxHeight: .infinity)
        } else {
            VStack(spacing: 14) {
                Image(systemName: "photo.on.rectangle.angled").font(.system(size: 44)).foregroundStyle(.secondary)
                Text("Fotoğraflarını TV'de göstermek için Kumanda'nın fotoğraflara erişmesine izin ver.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary)
                Button("Ayarları aç") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }.buttonStyle(.borderedProminent).tint(Theme.accent)
                Text("Ya da Dosyalar sekmesinden bir dosya seç.").font(.footnote).foregroundStyle(.secondary)
            }
            .padding(32).frame(maxHeight: .infinity)
        }
    }

    // MARK: Files

    private var fileList: some View {
        ScrollView {
            VStack(spacing: 8) {
                Button { importing = true } label: {
                    Label("Dosyalardan seç", systemImage: "folder")
                        .font(.body.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white)
                        .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("castFiles")
                ForEach(Array(files.enumerated()), id: \.element) { index, url in
                    Button { send(index, of: files.map(CastSource.file)) } label: {
                        HStack(spacing: 12) {
                            FileThumbnail(url: url).frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 8))
                            Text(url.lastPathComponent).lineLimit(2).foregroundStyle(.primary).multilineTextAlignment(.leading)
                            Spacer()
                            if cast.currentItem == .file(url) { Image(systemName: "tv").foregroundStyle(Theme.accent) }
                        }
                        .padding(8)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(PressStyle())
                    .contextMenu {
                        Button("Listeden çıkar", systemImage: "minus.circle", role: .destructive) {
                            if cast.currentItem == .file(url) { cast.stop() }
                            url.stopAccessingSecurityScopedResource()
                            files.remove(at: index)
                        }
                    }
                }
                Text("Dosyalar kopyalanmadan, bulundukları yerden gönderilir: iPhone'da, iCloud Drive'da ya da bağlı bir diskte.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
            }
            .padding(16)
        }
    }

    // MARK: Now showing

    private func controls(_ item: CastSource) -> some View {
        VStack(spacing: 10) {
            HStack {
                if cast.sending { ProgressView().padding(.trailing, 4) }
                Text(cast.sending ? "TV'ye gönderiliyor…" : "TV'de: \(item.title)")
                    .font(.subheadline.weight(.medium)).lineLimit(1)
                Spacer()
                if item.kind == .photo, cast.items.count > 1 {
                    Toggle("Slayt", isOn: $cast.slideshow).fixedSize().font(.subheadline)
                }
                if item.kind == .video, let url = cast.videoURL {
                    Button { cast.stop(); airPlay = AirPlayItem(url: url) } label: { Image(systemName: "airplayvideo") }
                        .accessibilityLabel("AirPlay ile oynat")
                }
            }
            if item.kind == .video {
                Slider(value: Binding(get: { cast.position }, set: { value in Task { await cast.seek(to: value) } }),
                       in: 0...max(cast.duration, 1))
                    .disabled(cast.duration <= 0).tint(Theme.accent)
                HStack {
                    Text(AssetThumbnail.length(cast.position))
                    Spacer()
                    Text(AssetThumbnail.length(cast.duration))
                }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                RemoteButton(title: "Önceki", symbol: "backward.end.fill") { Task { await cast.previous() } }
                    .disabled(cast.items.count < 2)
                if item.kind == .video {
                    RemoteButton(title: "10 sn", symbol: "gobackward.10") { Task { await cast.seek(to: cast.position - 10) } }
                        .disabled(cast.duration <= 0)
                    RemoteButton(title: cast.playing ? "Duraklat" : "Oynat", symbol: cast.playing ? "pause.fill" : "play.fill", prominent: true) {
                        Task { await cast.toggle() }
                    }.disabled(cast.sending)
                    RemoteButton(title: "30 sn", symbol: "goforward.30") { Task { await cast.seek(to: cast.position + 30) } }
                        .disabled(cast.duration <= 0)
                }
                RemoteButton(title: "Sonraki", symbol: "forward.end.fill") { Task { await cast.next() } }
                    .disabled(cast.items.count < 2)
                RemoteButton(title: "Durdur", symbol: "stop.fill") { cast.stop() }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .background(.regularMaterial)
    }
}

private struct AirPlayItem: Identifiable {
    let url: URL
    var id: String { url.absoluteString }
}

/// A small preview of a file from Files.
private struct FileThumbnail: View {
    let url: URL
    @State private var image: UIImage?
    var body: some View {
        Color.black
            .overlay { if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "doc").foregroundStyle(.white) } }
            .clipped()
            .task(id: url) {
                let request = QLThumbnail(url: url)
                image = await request.load()
            }
    }
}

/// Thumbnails for images and videos alike.
private struct QLThumbnail {
    let url: URL
    func load() async -> UIImage? {
        if CastSource.type(of: url).conforms(to: .image) {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                              kCGImageSourceCreateThumbnailWithTransform: true,
                                                                              kCGImageSourceThumbnailMaxPixelSize: 160] as CFDictionary) else { return nil }
            return UIImage(cgImage: image)
        }
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        return (try? await generator.image(at: .zero).image).map(UIImage.init(cgImage:))
    }
}

/// The system player with its AirPlay button, for TVs that take AirPlay. Its volume is the
/// TV's own; the app never changes it.
private struct AirPlayPlayer: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> AVPlayerViewController {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        let controller = AVPlayerViewController()
        let player = AVPlayer(url: url)
        player.allowsExternalPlayback = true
        player.usesExternalPlaybackWhileExternalScreenIsActive = true
        controller.player = player
        controller.allowsPictureInPicturePlayback = false
        player.play()
        return controller
    }
    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {}
    static func dismantleUIViewController(_ controller: AVPlayerViewController, coordinator: ()) {
        controller.player?.pause()
    }
}
