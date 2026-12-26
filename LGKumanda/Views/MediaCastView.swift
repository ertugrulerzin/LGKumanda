import AVKit
import PhotosUI
import SwiftUI

/// "Fotoğraf ve video": photos and videos from the phone shown on the TV. The system picker
/// hands over only what the user picks, so no photo library permission is asked.
struct MediaCastView: View {
    @EnvironmentObject private var client: TVClient
    @Environment(\.dismiss) private var dismiss
    @State private var cast = MediaCast()
    @State private var picked: [PhotosPickerItem] = []
    @State private var airPlay: CastItem?
    private var host: String? { client.selected?.host }
    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 8)]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let item = cast.currentItem { nowShowing(item) }
                    picker
                    if cast.preparing > 0 {
                        HStack(spacing: 10) { ProgressView(); Text("Hazırlanıyor (\(cast.preparing))…").foregroundStyle(.secondary) }
                    }
                    if !cast.items.isEmpty { grid }
                    Text("TV açık ve telefonla aynı Wi-Fi ağında olmalı. Gönderirken Kumanda'yı açık tut; uygulama kapanınca TV'deki gösterim de durur.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Fotoğraf ve video")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                picked = []
                Task {
                    let first = cast.items.count
                    await cast.add(items)
                    // The first pick goes to the TV straight away.
                    if cast.current == nil, cast.items.indices.contains(first) { await cast.show(first, host: host) }
                }
            }
            .alert("Gönderilemedi", isPresented: Binding(get: { cast.error != nil }, set: { if !$0 { cast.clearError() } })) {
                Button("Tamam", role: .cancel) { cast.clearError() }
            } message: { Text(cast.error ?? "") }
            .sheet(item: $airPlay) { item in AirPlayPlayer(url: item.file).ignoresSafeArea() }
            .onDisappear { cast.close() }
        }
    }

    private var picker: some View {
        PhotosPicker(selection: $picked, maxSelectionCount: 30, matching: .any(of: [.images, .videos]), preferredItemEncoding: .current) {
            Label(cast.items.isEmpty ? "Fotoğraf veya video seç" : "Daha fazla ekle", systemImage: "photo.on.rectangle.angled")
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 50)
                .foregroundStyle(.white)
                .background(Theme.accent, in: RoundedRectangle(cornerRadius: 14))
        }
        .accessibilityIdentifier("castPick")
    }

    private func nowShowing(_ item: CastItem) -> some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(Color.black)
                if let thumb = item.thumbnail {
                    Image(uiImage: thumb).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 12)).padding(6)
                }
                if cast.sending { ProgressView().tint(.white).controlSize(.large) }
            }
            .frame(height: 200)
            Text(cast.sending ? "TV'ye gönderiliyor…" : "TV'de gösteriliyor")
                .font(.subheadline).foregroundStyle(.secondary)
            if item.kind == .video { videoControls(item) }
            HStack(spacing: 10) {
                RemoteButton(title: "Önceki", symbol: "backward.end.fill") { Task { await cast.previous(host: host) } }
                    .disabled(cast.items.count < 2)
                if item.kind == .video {
                    RemoteButton(title: cast.playing ? "Duraklat" : "Oynat", symbol: cast.playing ? "pause.fill" : "play.fill", prominent: true) {
                        Task { await cast.toggle() }
                    }.disabled(cast.sending)
                }
                RemoteButton(title: "Sonraki", symbol: "forward.end.fill") { Task { await cast.next(host: host) } }
                    .disabled(cast.items.count < 2)
                RemoteButton(title: "Durdur", symbol: "stop.fill") { cast.stop() }
            }
            if item.kind == .photo, cast.items.count > 1 {
                Toggle("Slayt gösterisi (6 sn)", isOn: $cast.slideshow)
                    .padding(.horizontal, 14).frame(minHeight: 50)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
            }
            if item.kind == .video {
                MoreRow(title: "AirPlay ile oynat", symbol: "airplayvideo") { cast.stop(); airPlay = item }
            }
        }
    }

    private func videoControls(_ item: CastItem) -> some View {
        VStack(spacing: 4) {
            Slider(value: Binding(get: { cast.position }, set: { value in Task { await cast.seek(to: value) } }),
                   in: 0...max(cast.duration, 1))
                .disabled(cast.duration <= 0)
                .tint(Theme.accent)
            HStack {
                Text(Self.clock(cast.position))
                Spacer()
                Text(Self.clock(cast.duration))
            }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                RemoteButton(title: "10 sn geri", symbol: "gobackward.10") { Task { await cast.seek(to: cast.position - 10) } }
                RemoteButton(title: "30 sn ileri", symbol: "goforward.30") { Task { await cast.seek(to: cast.position + 30) } }
            }.disabled(cast.duration <= 0)
        }
    }

    private var grid: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(Array(cast.items.enumerated()), id: \.element.id) { index, item in
                Button { Task { await cast.show(index, host: host) } } label: {
                    ZStack(alignment: .bottomTrailing) {
                        Color.black
                        if let thumb = item.thumbnail { Image(uiImage: thumb).resizable().scaledToFill() }
                        if item.kind == .video {
                            Image(systemName: "video.fill").font(.caption).foregroundStyle(.white).padding(6)
                                .shadow(radius: 2)
                        }
                    }
                    .frame(height: 96)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.accent, lineWidth: cast.current == index ? 3 : 0))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(item.kind == .video ? "Video \(index + 1)" : "Fotoğraf \(index + 1)")
                .contextMenu {
                    Button("Listeden çıkar", systemImage: "trash", role: .destructive) { cast.remove(item) }
                }
            }
        }
    }

    static func clock(_ seconds: Double) -> String {
        let total = Int(max(0, seconds.isFinite ? seconds : 0))
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
                             : String(format: "%d:%02d", total / 60, total % 60)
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
