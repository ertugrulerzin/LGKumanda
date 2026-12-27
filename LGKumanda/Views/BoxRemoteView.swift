import SwiftUI

/// Which remote the Kumanda tab shows.
enum RemoteTarget: Hashable { case tv, box(UUID) }

/// Remote for one Wi-Fi Android TV box, on one screen like the TV remote: apps, search and the
/// pad up front; numbers, colour keys and box menus in "Daha fazla".
/// Keys go straight to the box; volume and mute stay on the TV, where the sound plays.
struct BoxRemoteView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var box: BoxClient
    let id: UUID
    var diameter: CGFloat = 212
    @State private var setup = false
    @State private var more = false
    @State private var apps = false

    var body: some View {
        VStack(spacing: 12) {
            if box.boxes.first(where: { $0.id == id })?.paired == true {
                status
                HStack(spacing: 10) {
                    RemoteButton(title: "Uygulamalar", symbol: "square.grid.2x2") { apps = true }.accessibilityIdentifier("boxApps")
                    RemoteButton(title: "Ara", symbol: "magnifyingglass") { press(code: BoxKeys.search) }
                    RemoteButton(title: client.muted ? "Sesi aç" : "Sessiz", symbol: client.muted ? "speaker.slash.fill" : "speaker.wave.2") {
                        client.command("audio/setMute", ["mute": !client.muted])
                    }.disabled(client.state != .connected)
                    RemoteButton(title: "Daha fazla", symbol: "ellipsis.circle") { more = true }.accessibilityIdentifier("boxMore")
                }
                ViewThatFits(in: .horizontal) {
                    cluster(diameter: diameter)
                    cluster(diameter: min(diameter, 180))
                    cluster(diameter: 150)
                }.frame(maxWidth: .infinity)
                HStack(spacing: 10) {
                    RemoteButton(title: "Geri", symbol: "arrow.uturn.backward") { press(.back) }
                    RemoteButton(title: "Ana sayfa", symbol: "house", prominent: true) { press(.home) }
                    RemoteButton(title: "Ayarlar", symbol: "gearshape") { press(.settings) }
                }
                HStack(spacing: 10) {
                    RemoteButton(title: "Geri sar", symbol: "backward.fill") { press(.rewind) }
                    RemoteButton(title: "Durdur/Devam", symbol: "playpause.fill", prominent: true) { press(code: BoxClient.playPauseCode) }
                        .accessibilityIdentifier("boxPlayPause")
                    RemoteButton(title: "İleri sar", symbol: "forward.fill") { press(.fastForward) }
                }
            } else {
                pairingCard
            }
        }
        .sheet(isPresented: $setup) { BoxSetupView(boxID: id) }
        .sheet(isPresented: $more) { BoxMoreKeysView(id: id).presentationDetents([.medium, .large]) }
        .sheet(isPresented: $apps) { BoxAppsView(id: id).presentationDetents([.medium, .large]) }
        .onAppear { box.select(id) }
    }

    private var status: some View {
        HStack(spacing: 8) {
            Circle().fill(statusColor).frame(width: 8, height: 8)
            Text(box.statusText).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
            Spacer(minLength: 0)
        }.accessibilityIdentifier("boxStatus")
    }
    private var statusColor: Color {
        switch box.state {
        case .connected: return .green
        case .failed: return .orange
        default: return .secondary
        }
    }

    private func cluster(diameter: CGFloat) -> some View {
        HStack(spacing: 12) {
            Rocker(title: "SES", value: client.volume.map(String.init), plus: "plus", minus: "minus",
                   increaseLabel: "Sesi artır", decreaseLabel: "Sesi azalt",
                   increase: { client.command("audio/volumeUp") }, decrease: { client.command("audio/volumeDown") })
                .frame(width: 56).disabled(client.state != .connected)
            DirectionPad(diameter: diameter, send: { press($0) })
            Rocker(title: "KANAL", value: nil, plus: "chevron.up", minus: "chevron.down",
                   increaseLabel: "Sonraki kanal", decreaseLabel: "Önceki kanal",
                   increase: { press(.channelUp) }, decrease: { press(.channelDown) })
                .frame(width: 56)
        }.fixedSize(horizontal: true, vertical: false)
    }

    /// Keys always go to this tab's box, even if another box was active.
    private func press(_ key: RemoteKey) { box.select(id); box.send(key) }
    private func press(code: Int) { box.select(id); box.send(code: code) }

    private var pairingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Kutuyu bağla", systemImage: "wifi").font(.title3.weight(.bold))
            Text("TV kutuları Wi-Fi ile kumanda edilir. Kutu ve telefon aynı ağda olmalı. Bir kez eşleştirmen yeterli: TV'yi kutunun girişine al, kutunun ekranındaki 6 karakterlik kodu yaz.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button { setup = true } label: {
                Text("Kutuyu bul ve eşleştir").font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("boxPairCTA")
        }
        .padding(16)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Vertical +/– key with a label, shared by the TV and box remotes.
struct Rocker: View {
    let title: String
    let value: String?
    let plus: String
    let minus: String
    let increaseLabel: String
    let decreaseLabel: String
    let increase: () -> Void
    let decrease: () -> Void
    /// A small symbol under the value (the speaker on the volume key).
    var symbol: String? = nil
    /// Stretched to this height, keys at the ends, the label in the middle.
    var height: CGFloat? = nil
    var body: some View {
        VStack(spacing: 0) {
            Button(action: increase) { Image(systemName: plus).font(.title2.weight(.medium)).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle()) }
                .accessibilityLabel(increaseLabel)
            if height != nil { Spacer(minLength: 0) }
            VStack(spacing: 4) {
                Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.5)
                if let value { Text(value).font(.title2.weight(.bold)).monospacedDigit() }
                if let symbol { Image(systemName: symbol).font(.footnote).foregroundStyle(.white.opacity(0.7)) }
            }.frame(minHeight: 44)
            if height != nil { Spacer(minLength: 0) }
            Button(action: decrease) { Image(systemName: minus).font(.title2.weight(.medium)).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle()) }
                .accessibilityLabel(decreaseLabel)
        }.foregroundStyle(.white.opacity(0.9)).frame(maxWidth: .infinity)
            .frame(height: height)
            .glass(RoundedRectangle(cornerRadius: height == nil ? 29 : 22))
    }
}
