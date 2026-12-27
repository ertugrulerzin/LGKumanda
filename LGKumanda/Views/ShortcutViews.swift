import SwiftUI
import UIKit

/// The favourite apps and inputs as square tiles, four across, with the TV's own icons,
/// and a dashed "+" tile at the end to add more.
struct ShortcutStrip: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var shortcuts: ShortcutStore
    @State private var launching: String?
    @State private var tints = TileTints.shared
    var add: () -> Void = {}
    @State private var width: CGFloat = 0
    /// Four tiles and three gaps fill the row.
    private var side: CGFloat { max(64, ((width - 30) / 4).rounded(.down)) }
    var body: some View {
        let items = shortcuts.items(for: client.selected?.id)
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(items) { item in
                    tile(item).frame(width: side, height: (side * 0.86).rounded())
                }
                addTile.frame(width: side, height: (side * 0.86).rounded())
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityElement(children: .contain).accessibilityLabel("Ana ekran kısayolları")
    }
    private var addTile: some View {
        Button(action: add) {
            Image(systemName: "plus").font(.title2.weight(.medium)).foregroundStyle(.white.opacity(0.6))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
                .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(PressStyle())
        .disabled(client.selected == nil)
        .accessibilityLabel("Kısayolları düzenle")
        .accessibilityIdentifier("editShortcuts")
    }
    private func tile(_ item: TVShortcut) -> some View {
        Button {
            launching = item.id
            Task {
                defer { launching = nil }
                do { try await client.activate(item) } catch { client.error = error.localizedDescription }
            }
        } label: {
            let tint = tints.color(for: item, icon: icon(item))
            VStack(spacing: 8) {
                ShortcutIcon(url: icon(item), symbol: item.symbol, tint: tint)
                Text(item.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    .foregroundStyle(.white.opacity(0.92))
            }
            .padding(.horizontal, 6)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { TintedTile(tint: tint) }
            .overlay { if launching == item.id { ProgressView().tint(.white) } }
        }
        .buttonStyle(PressStyle())
        .disabled(client.state != .connected || launching != nil || !available(item))
        .opacity(client.state == .connected && available(item) ? 1 : 0.45)
        .accessibilityLabel(item.title)
        .accessibilityIdentifier("shortcut.\(item.id)")
        .contextMenu {
            Button("Kısayolu kaldır", systemImage: "star.slash", role: .destructive) {
                if let tv = client.selected { shortcuts.remove(item.id, tv: tv.id) }
            }
        }
    }
    private func icon(_ item: TVShortcut) -> URL? {
        (item.kind == .app ? client.apps : client.inputs).first { $0.id == item.targetID }?.icon
    }
    private func available(_ item: TVShortcut) -> Bool {
        (item.kind == .app ? client.apps : client.inputs).contains { $0.id == item.targetID }
    }
}

/// A tile washed in the app's colour, over the glass of the other keys.
struct TintedTile: View {
    let tint: Color?
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18)
        ZStack {
            Glass(shape: shape)
            if let tint {
                shape.fill(LinearGradient(colors: [tint.opacity(0.42), tint.opacity(0.10)], startPoint: .top, endPoint: .bottom))
                shape.strokeBorder(tint.opacity(0.45), lineWidth: 1)
            }
        }
    }
}

/// The TV's picture for an app (fetched from the TV); until it arrives, a symbol on the app's colour.
struct ShortcutIcon: View {
    let url: URL?
    let symbol: String
    var tint: Color? = nil
    var body: some View {
        Group {
            if let url {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                    else { badge }
                }
            } else {
                badge
            }
        }
        .frame(width: 36, height: 36)
        .clipShape(RoundedRectangle(cornerRadius: 9))
    }
    private var badge: some View {
        Image(systemName: symbol).font(.title3.weight(.semibold)).foregroundStyle(.white)
            .frame(width: 36, height: 36)
            .background((tint ?? .white.opacity(0.15)).gradient, in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Tile colours: the known colour of the app, otherwise the average colour of the TV's icon.
@MainActor @Observable final class TileTints {
    static let shared = TileTints()
    private var fromIcons: [URL: Color] = [:]
    @ObservationIgnored private var loading: Set<URL> = []

    func color(for item: TVShortcut, icon: URL?) -> Color? {
        if let known = item.knownTint { return Color(red: known.0, green: known.1, blue: known.2) }
        guard let icon else { return nil }
        if let color = fromIcons[icon] { return color }
        if !loading.contains(icon) {
            loading.insert(icon)
            Task {
                guard let (data, _) = try? await URLSession.shared.data(from: icon),
                      let rgb = await Task.detached(priority: .utility, operation: { TileTints.average(data) }).value else { return }
                fromIcons[icon] = Color(red: rgb.0, green: rgb.1, blue: rgb.2)
            }
        }
        return nil
    }

    /// The mean colour of the icon's opaque, not-too-grey pixels; nil for a grey or blank icon.
    nonisolated static func average(_ data: Data) -> (Double, Double, Double)? {
        guard let image = UIImage(data: data)?.cgImage else { return nil }
        let side = 24
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        guard let context = CGContext(data: &pixels, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        var sum = (0.0, 0.0, 0.0), count = 0.0
        for i in stride(from: 0, to: pixels.count, by: 4) {
            let a = Double(pixels[i + 3]) / 255
            guard a > 0.5 else { continue }
            let r = Double(pixels[i]) / 255 / a, g = Double(pixels[i + 1]) / 255 / a, b = Double(pixels[i + 2]) / 255 / a
            guard max(r, g, b) - min(r, g, b) > 0.18 else { continue }
            sum.0 += r; sum.1 += g; sum.2 += b; count += 1
        }
        guard count >= 8 else { return nil }
        return (min(sum.0 / count, 1), min(sum.1 / count, 1), min(sum.2 / count, 1))
    }
}

struct ShortcutEditor: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var shortcuts: ShortcutStore
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""
    @State private var naming: TVShortcut?
    @State private var title = ""
    @State private var renaming = false
    private var items: [TVShortcut] { shortcuts.items(for: client.selected?.id) }
    private var apps: [TVItem] { client.apps.filter { !$0.id.hasPrefix("com.webos.app.hdmi") && matches($0) } }
    private var inputs: [TVItem] { client.inputs.filter(matches) }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    if items.isEmpty { Text("Henüz kısayol yok. Aşağıdan uygulama veya HDMI girişi ekle.").foregroundStyle(.secondary) }
                    ForEach(items) { item in
                        Button { rename(item) } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.symbol).foregroundStyle(Theme.accent).frame(width: 28)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(item.title).foregroundStyle(.primary)
                                    Text(item.kind == .input ? "HDMI girişi" : "TV uygulaması").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "pencil").foregroundStyle(.secondary)
                            }.frame(minHeight: 44)
                        }.accessibilityIdentifier("editShortcut.\(item.id)")
                    }.onDelete { offsets in
                        guard let tv = client.selected else { return }
                        let ids = offsets.map { items[$0].id }
                        for id in ids { shortcuts.remove(id, tv: tv.id) }
                    }.onMove { source, destination in
                        guard let tv = client.selected else { return }
                        var list = items; list.move(fromOffsets: source, toOffset: destination)
                        shortcuts.reorder(list.map(\.id), tv: tv.id)
                    }
                } header: { Text("Ana ekranda") } footer: {
                    Text("Adını değiştirmek için kısayola dokun. Silmek için sola kaydır; sıralamak için Düzenle'yi kullan.")
                }
                if client.state == .connected {
                    Section("TV uygulamaları") {
                        ForEach(apps) { item in addRow(TVShortcut.fromApp(item, inputs: client.inputs)) }
                        if apps.isEmpty { Text("Uygulama bulunamadı. Listeyi yenileyebilirsin.").foregroundStyle(.secondary) }
                    }
                    Section {
                        ForEach(inputs) { item in
                            addRow(TVShortcut(kind: .input, targetID: item.id, title: item.title), detail: item.detail)
                        }
                    } header: { Text("HDMI girişleri") } footer: {
                        Text("Tivibu veya TVP kutusunun bağlı olduğu girişi seç. Kısayola istediğin adı verebilirsin.")
                    }
                    Section {
                        Button("Önerilen kısayolları geri getir") {
                            if let tv = client.selected { shortcuts.restore(tv: tv.id, apps: client.apps, inputs: client.inputs) }
                        }.frame(minHeight: 44).disabled(!client.libraryReady)
                    }
                } else {
                    Section { Text("Yeni kısayol eklemek için önce Cihazlar'dan TV'ye bağlan.").foregroundStyle(.secondary) }
                }
            }
            .navigationTitle("Kısayollar").navigationBarTitleDisplayMode(.inline)
            .searchable(text: $search, prompt: "Uygulama veya giriş ara")
            .refreshable { await client.refreshLibrary(reportErrors: false) }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { EditButton() }
                ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } }
            }
            .alert("Kısayol adı", isPresented: $renaming) {
                TextField("Ad", text: $title)
                Button("İptal", role: .cancel) { naming = nil }
                Button("Kaydet") {
                    if var item = naming, let tv = client.selected {
                        item.title = title; shortcuts.put(item, tv: tv.id)
                    }
                    naming = nil
                }
            } message: { Text("Bu ad yalnızca kumandandaki kısayolda görünür.") }
        }
    }
    private func matches(_ item: TVItem) -> Bool {
        search.isEmpty || item.title.localizedCaseInsensitiveContains(search) || item.detail.localizedCaseInsensitiveContains(search)
    }
    private func rename(_ item: TVShortcut) { naming = item; title = item.title; renaming = true }
    private func addRow(_ item: TVShortcut, detail: String = "") -> some View {
        let exists = items.contains { $0.id == item.id }
        return Button { rename(item) } label: {
            HStack {
                Image(systemName: item.symbol).foregroundStyle(Theme.accent).frame(width: 28)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.title).foregroundStyle(.primary)
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer()
                Image(systemName: exists ? "checkmark" : "plus.circle").foregroundStyle(Theme.accent)
            }.frame(minHeight: 44)
        }.accessibilityLabel("\(item.title), \(exists ? "kısayolu düzenle" : "kısayol ekle")")
    }
}

struct HDMIHelpView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var box: BoxClient
    @Environment(\.dismiss) private var dismiss
    @State private var boxSetup = false
    @State private var input = ""
    @State private var opening = false
    @State private var error: String?
    var body: some View {
        NavigationStack {
            List {
                Section("Kutuya geç") {
                    Picker("Tivibu / TVP girişi", selection: $input) {
                        Text("Giriş seç").tag("")
                        ForEach(client.inputs) { item in Text("\(item.title) · \(item.detail)" + (item.simplinkName.map { " · \($0)" } ?? "")).tag(item.id) }
                    }
                    Button(opening ? "Açılıyor…" : "Seçili girişi aç") {
                        opening = true
                        Task {
                            defer { opening = false }
                            do { try await client.switchInput(input); client.controlMode = .automatic }
                            catch { self.error = error.localizedDescription }
                        }
                    }.frame(minHeight: 44).disabled(input.isEmpty || opening || client.state != .connected)
                }
                Section {
                    Button { boxSetup = true } label: {
                        LabeledContent("Wi-Fi ile kutu kumandası", value: box.pairedBoxes.isEmpty ? "Kur" : "\(box.pairedBoxes.count) kutu")
                    }.accessibilityIdentifier("openBoxSetup")
                } footer: {
                    Text("TV kutuları HDMI-CEC olmadan, Wi-Fi üzerinden kumanda edilebilir. Kutuları Cihazlar sekmesinden yönetebilirsin.")
                }
                Section("HDMI-CEC durumu") {
                    ForEach(client.inputs.filter { $0.id.uppercased().hasPrefix("HDMI") }) { item in
                        LabeledContent("\(item.title) · \(item.detail)", value: item.simplinkName ?? "Cihaz görünmüyor")
                    }
                    Text("TV üzerinden HDMI-CEC tuşları, TV'nin HDMI-CEC listesinde görünen kutuya iletilebilir. Cihaz görünmüyorsa kutunun ayarlarında HDMI-CEC'i aç, HDMI kablosunu çıkarıp tak veya TV'de HDMI-CEC ayarını kapatıp aç. HDMI-CEC desteği yoksa kutuyu yukarıdaki Wi-Fi eşleştirmesiyle doğrudan kumanda etmeyi dene.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Text("TV üzerinden kumanda için TV ve kutuda HDMI-CEC açık olmalı. Wi-Fi ile eşleştirilmiş kutu için bu ayar gerekmez.")
                    Text("Wi-Fi eşleştirmesi ve giriş seçimi tamamlandıysa tuşlar doğrudan kutuya gider. Diğer durumlarda TV üzerinden iletilir; kutunun HDMI-CEC desteğine bağlıdır.")
                    DirectionPad(diameter: 212).frame(maxWidth: .infinity).padding(.vertical, 12).disabled(client.state != .connected || !(client.pointerReady || box.handles(foregroundAppID: client.foregroundAppID)))
                } header: { Text("Yön ve OK testi") }
                Section("Çalışmazsa") {
                    Text("TV'nin kendi kumandasıyla da dene. Fiziksel kumanda çalışsa bile kızılötesi kullanıyor olabilir; bu kontrol ağ üzerinden aktarılamayabilir. Kutunun marka ve modeliyle ayrıca kontrol yöntemi belirlenmesi gerekir.")
                    Text("HDMI kutusuna TV'nin metin klavyesi veya fare imleci aktarılmaz. Ekrandaki klavyede yön tuşlarıyla gezinebilirsin.")
                }.font(.subheadline)
                if let error { Section { Text(error).foregroundStyle(.red) } }
            }
            .navigationTitle("HDMI kutusu").navigationBarTitleDisplayMode(.inline)
            .sheet(isPresented: $boxSetup) { BoxSetupView(boxID: box.pairedBoxes.first?.id) }
            .refreshable { await client.refreshLibrary() }
            .task { await client.refreshLibrary(reportErrors: false) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
        }
    }
}
