import SwiftUI

/// Android key codes the LG remote has no key for.
enum BoxKeys {
    static let search = 84
    static let allApps = 284
    static let input = 178
}

/// An app the box can open by link. Web links open the app that owns them; market:// opens a package.
struct BoxApp: Identifiable, Hashable {
    let title: String
    let symbol: String
    let link: String
    var id: String { link }
    static let popular = [
        BoxApp(title: "YouTube", symbol: "play.rectangle.fill", link: "https://www.youtube.com"),
        BoxApp(title: "Netflix", symbol: "film", link: "https://www.netflix.com/title"),
        BoxApp(title: "Prime Video", symbol: "play.tv", link: "https://app.primevideo.com"),
        BoxApp(title: "Disney+", symbol: "sparkles.tv", link: "https://www.disneyplus.com"),
        BoxApp(title: "Spotify", symbol: "music.note", link: "market://launch?id=com.spotify.tv.android"),
        BoxApp(title: "Play Store", symbol: "bag", link: "market://launch?id=com.android.vending"),
    ]
}

/// Keys that are needed now and then, in groups. Opened from "Daha fazla" on the TV remote.
struct TVMoreKeysView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var box: BoxClient
    @Environment(\.dismiss) private var dismiss
    @State private var keyboard = false
    @State private var hdmiHelp = false
    @State private var addingBox = false
    @State private var casting = false
    private var connected: Bool { client.state == .connected }
    private var keysAvailable: Bool { client.pointerReady || box.handles(foregroundAppID: client.foregroundAppID) }
    private var mediaAvailable: Bool { client.controlContext == .television || keysAvailable }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    KeySection("TV menüleri") {
                        KeyGrid {
                            RemoteButton(title: "Menü", symbol: "line.3.horizontal") { client.key(.menu) }.disabled(!keysAvailable)
                            RemoteButton(title: "Rehber", symbol: "list.bullet.rectangle") { client.key(.guide) }.disabled(!keysAvailable)
                            RemoteButton(title: "Bilgi", symbol: "info.circle") { client.key(.info) }.disabled(!keysAvailable)
                            RemoteButton(title: "Kanal listesi", symbol: "list.number") { client.key(.list) }.disabled(!keysAvailable)
                            RemoteButton(title: "Altyazı", symbol: "captions.bubble") { client.key(.subtitles) }.disabled(!keysAvailable)
                            RemoteButton(title: "Teletekst", symbol: "doc.plaintext") { client.key(.teletext) }.disabled(!keysAvailable)
                            RemoteButton(title: "Durdur", symbol: "stop.fill") { client.media(.stop) }.disabled(!mediaAvailable)
                            RemoteButton(title: "Çıkış", symbol: "rectangle.portrait.and.arrow.right") { client.key(.exit) }.disabled(!keysAvailable)
                        }
                    }
                    KeySection("Kanal numarası") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                            ForEach([RemoteKey.one, .two, .three, .four, .five, .six, .seven, .eight, .nine], id: \.self) { key in
                                RemoteButton(title: key.rawValue) { client.key(key) }
                            }
                            RemoteButton(title: "–") { client.key(.dash) }
                            RemoteButton(title: "0") { client.key(.zero) }
                            RemoteButton(title: "Önceki", symbol: "arrow.left.arrow.right") { client.key(.previous) }
                        }.disabled(!keysAvailable)
                    }
                    KeySection("Renkli tuşlar") { ColorKeys { client.key($0) }.disabled(!keysAvailable) }
                    KeySection("Diğer") {
                        VStack(spacing: 8) {
                            MoreRow(title: "Fotoğraf ve video gönder", symbol: "photo.on.rectangle.angled") { casting = true }
                            MoreRow(title: "Klavye ile yaz", symbol: "keyboard") { keyboard = true }
                            HStack {
                                Label("Kanal ve medya tuşları", systemImage: "slider.horizontal.3")
                                Spacer()
                                Picker("Kanal ve medya tuşları", selection: $client.controlMode) {
                                    ForEach(ControlMode.allCases) { mode in Text(mode.title).tag(mode) }
                                }.labelsHidden()
                            }
                            .padding(.leading, 14).frame(minHeight: 50)
                            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                            MoreRow(title: "TV kutusu ekle (Android TV)", symbol: "plus") { addingBox = true }
                            MoreRow(title: "HDMI kutusu yardımı", symbol: "questionmark.circle") { hdmiHelp = true }
                        }
                    }
                }
                .disabled(!connected)
                .padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Tüm tuşlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .sheet(isPresented: $keyboard) { KeyboardView() }
            .sheet(isPresented: $hdmiHelp) { HDMIHelpView() }
            .sheet(isPresented: $addingBox) { BoxSetupView() }
            .sheet(isPresented: $casting) { MediaCastView() }
        }
    }
}

/// The box's less frequent keys: channel number, colour keys and the box's own menus.
struct BoxMoreKeysView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var box: BoxClient
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    @State private var typed = ""
    @State private var clearTyped: Task<Void, Never>?
    @State private var setup = false
    private var name: String { box.boxes.first { $0.id == id }?.title(inputs: client.inputs) ?? "Kutu" }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    KeySection("Kanal numarası") { numberPad }
                    KeySection("Kutu menüleri") {
                        KeyGrid {
                            RemoteButton(title: "Tüm uygulamalar", symbol: "square.grid.3x3") { press(code: BoxKeys.allApps) }
                            RemoteButton(title: "Menü", symbol: "line.3.horizontal") { press(.menu) }
                            RemoteButton(title: "Rehber", symbol: "list.bullet.rectangle") { press(.guide) }
                            RemoteButton(title: "Bilgi", symbol: "info.circle") { press(.info) }
                            RemoteButton(title: "Altyazı", symbol: "captions.bubble") { press(.subtitles) }
                            RemoteButton(title: "Durdur", symbol: "stop.fill") { press(.stop) }
                            RemoteButton(title: "Oynat", symbol: "play.fill") { press(.play) }
                            RemoteButton(title: "Duraklat", symbol: "pause.fill") { press(.pause) }
                        }
                    }
                    KeySection("Renkli tuşlar") { ColorKeys { press($0) } }
                    KeySection("Diğer") {
                        MoreRow(title: "\(name) ayarları", symbol: "gearshape") { setup = true }
                            .accessibilityIdentifier("boxSettings")
                    }
                }.padding(16)
            }
            .background(Theme.background)
            .navigationTitle(name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
            .sheet(isPresented: $setup) { BoxSetupView(boxID: id) }
        }
    }

    /// Digits go to the box on every tap, like a real remote; the box tunes once the number is complete.
    private var numberPad: some View {
        VStack(spacing: 10) {
            HStack {
                Text("Girilen").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Text(typed.isEmpty ? "—" : typed)
                    .font(.title2.weight(.bold)).monospacedDigit()
                    .accessibilityLabel(typed.isEmpty ? "Kanal numarası girilmedi" : "Girilen kanal \(typed)")
                    .accessibilityIdentifier("boxTypedChannel")
            }.padding(.horizontal, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                ForEach([RemoteKey.one, .two, .three, .four, .five, .six, .seven, .eight, .nine], id: \.self) { key in
                    digit(key)
                }
                RemoteButton(title: "Önceki", symbol: "arrow.left.arrow.right") { press(.previous); reset() }
                digit(.zero)
                RemoteButton(title: "OK", prominent: true) { press(.enter); reset() }
            }
        }
    }
    private func digit(_ key: RemoteKey) -> some View {
        RemoteButton(title: key.rawValue) {
            press(key)
            typed = String((typed + key.rawValue).suffix(4))
            clearTyped?.cancel()
            clearTyped = Task {
                try? await Task.sleep(for: .seconds(3))
                if !Task.isCancelled { typed = "" }
            }
        }.accessibilityIdentifier("boxDigit\(key.rawValue)")
    }
    private func press(_ key: RemoteKey) { box.select(id); box.send(key) }
    private func press(code: Int) { box.select(id); box.send(code: code) }
    private func reset() { clearTyped?.cancel(); typed = "" }
}

/// Opens popular apps on the box directly, or the box's own app list.
struct BoxAppsView: View {
    @EnvironmentObject private var box: BoxClient
    @Environment(\.dismiss) private var dismiss
    let id: UUID
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        ForEach(BoxApp.popular) { app in
                            RemoteButton(title: app.title, symbol: app.symbol) {
                                box.select(id)
                                box.launch(link: app.link)
                                dismiss()
                            }.accessibilityIdentifier("boxApp.\(app.title)")
                        }
                    }
                    MoreRow(title: "Kutudaki tüm uygulamalar", symbol: "square.grid.3x3") {
                        box.select(id); box.send(code: BoxKeys.allApps); dismiss()
                    }
                    Text("Uygulama kutuda yüklü değilse kutu Play Store'u açar.")
                        .font(.footnote).foregroundStyle(.secondary)
                }.padding(16)
            }
            .background(Theme.background)
            .navigationTitle("Uygulamalar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
        }
    }
}

// MARK: Shared parts

struct KeySection<Content: View>: View {
    let title: String
    let content: Content
    init(_ title: String, @ViewBuilder content: () -> Content) { self.title = title; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline)
            content
        }
    }
}

struct KeyGrid<Content: View>: View {
    let content: Content
    init(@ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) { content }
    }
}

struct MoreRow: View {
    let title: String
    let symbol: String
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: symbol).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14).frame(minHeight: 50)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
        }.buttonStyle(PressStyle())
    }
}

struct ColorKeys: View {
    let press: (RemoteKey) -> Void
    var body: some View {
        HStack(spacing: 10) {
            ForEach([(RemoteKey.red, Color.red, "Kırmızı"), (.green, .green, "Yeşil"), (.yellow, .yellow, "Sarı"), (.blue, .blue, "Mavi")], id: \.0) { key, color, title in
                Button { press(key) } label: {
                    Capsule().fill(color).frame(height: 10).padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel("\(title) tuş")
            }
        }
    }
}
