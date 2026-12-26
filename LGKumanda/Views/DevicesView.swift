import SwiftUI

struct DevicesView: View {
    @State private var sharedLog: SharedFile?
    @State private var logError: String?
    /// "Kumanda · Sürüm 1.0 (23)" from the bundle.
    static var versionText: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "Kumanda · Sürüm \(version) (\(build))"
    }
    @ObservedObject private var ads = AdsManager.shared
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var box: BoxClient
    @State private var addingBox = false
    @State private var editingBox: UUID?
    @State private var adding = false
    @StateObject private var discovery = TVDiscovery()
    @State private var editing: Television?
    @State private var reset = false
    @AppStorage("haptics") private var haptics = true
    private func summary(_ item: BoxClient.Box) -> String {
        let input = item.inputID.map { $0.replacingOccurrences(of: "_", with: " ") } ?? "giriş seçilmedi"
        return "\(input) · \(item.host)" + (item.enabled ? "" : " · kapalı")
    }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button { Task { await discovery.search(knownHosts: client.televisions.map(\.host)) } } label: {
                        HStack {
                            Label(discovery.searching ? "Televizyonlar aranıyor…" : "Ağda TV ara", systemImage: "magnifyingglass")
                            Spacer()
                            if discovery.searching { ProgressView() }
                        }.frame(minHeight: 44)
                    }.disabled(discovery.searching)
                    if discovery.searching {
                        ProgressView(value: Double(discovery.checkedCount), total: Double(max(1, discovery.totalCount)))
                            .accessibilityLabel("Ağ araması")
                        Button("Aramayı durdur") { discovery.cancel() }
                    }
                    ForEach(discovery.found) { tv in
                        Button {
                            discovery.cancel()
                            editing = client.savedTelevision(for: tv, candidates: discovery.found, fingerprints: discovery.fingerprints) ?? tv
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(tv.name).foregroundStyle(.primary)
                                Text(tv.host).font(.subheadline).foregroundStyle(.secondary)
                            }.frame(minHeight: 44)
                        }
                    }
                    if discovery.completed && discovery.found.isEmpty {
                        Text(discovery.message ?? "TV bulunamadı. IP adresiyle eklemeyi deneyebilirsin.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if discovery.permissionDenied {
                            Button("Ayarları aç") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }
                        }
                    }
                } header: { Text("Yerel ağ") }
                if client.televisions.isEmpty {
                    Section {
                        ContentUnavailableView {
                            Label("TV'ni bağla", systemImage: "tv.badge.wifi")
                        } description: {
                            Text("iPhone ve televizyon aynı Wi-Fi ağına bağlı olsun. TV'nin IP adresiyle başlayabilirsin.")
                        } actions: {
                            Button("Televizyon ekle") { adding = true }.buttonStyle(.borderedProminent)
                        }
                    }
                } else {
                    Section("Televizyonlar") {
                        ForEach(client.televisions) { tv in
                            HStack(spacing: 12) {
                                Image(systemName: "tv").foregroundStyle(Theme.accent)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(tv.name).font(.headline)
                                    Text(tv.host).font(.subheadline).foregroundStyle(.secondary)
                                    if client.selected?.id == tv.id { Text(client.connectionLabel).font(.caption).foregroundStyle(Theme.accent) }
                                }
                                Spacer()
                                editButton(tv)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { client.connect(to: tv) }
                            .accessibilityAction(named: "Bağlan") { client.connect(to: tv) }
                            .swipeActions { Button("Sil", role: .destructive) { client.remove(tv) } }
                        }
                        Button { adding = true } label: { Label("Televizyon ekle", systemImage: "plus") }.frame(minHeight: 44)
                    }
                }
                if let tv = client.selected {
                    Section {
                        LabeledContent("Durum", value: client.connectionLabel)
                        if client.state == .connecting || client.state == .pairing {
                            HStack { ProgressView(); Text(client.state == .pairing ? "TV ekranındaki bağlantı isteğini kabul et." : "Televizyonla bağlantı kuruluyor…").font(.subheadline) }
                            Button("İptal et", role: .cancel) { client.disconnect() }.frame(minHeight: 44)
                        } else if client.state == .connected {
                            Button("Bağlantıyı kes") { client.disconnect() }.frame(minHeight: 44)
                        } else {
                            Button("Bağlan") { client.connect(to: tv) }.frame(minHeight: 44)
                        }
                        Button("TV'yi uyandır") { client.wake() }.frame(minHeight: 44)
                        Button("Yeniden eşleştir", role: .destructive) { reset = true }.frame(minHeight: 44)
                    } header: { Text("Bağlantı") } footer: {
                        Text("İlk bağlantıda TV ekranından izin ver. Sertifika değişirse veya TV sıfırlanırsa yeniden eşleştir.")
                    }
                }
                Section {
                    ForEach(box.pairedBoxes) { item in
                        Button { editingBox = item.id } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "wifi").foregroundStyle(Theme.accent).frame(width: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title(inputs: client.inputs)).foregroundStyle(.primary)
                                    Text(summary(item)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                            }.frame(minHeight: 44)
                        }.accessibilityIdentifier("devicesBox")
                    }
                    Button { addingBox = true } label: { Label("TV kutusu ekle", systemImage: "plus") }
                        .frame(minHeight: 44).accessibilityIdentifier("devicesAddBox")
                } header: { Text("TV kutuları") } footer: {
                    Text("Set üstü kutuları Wi-Fi ile kumanda et. Her kutu Kumanda sekmesinde kendi sekmesini alır.")
                }
                Section {
                    Toggle("Tuş titreşimi", isOn: $haptics)
                    if ads.privacyOptionsRequired {
                        Button("Reklam gizlilik seçenekleri") { Task { try? await ads.showPrivacyOptions() } }
                    }
                }
                Section {
                    Button {
                        do { sharedLog = SharedFile(url: try AppLog.export()) } catch { logError = error.localizedDescription }
                    } label: { Label("Kayıtları paylaş", systemImage: "square.and.arrow.up") }
                        .frame(minHeight: 44).accessibilityIdentifier("shareLogs")
                } header: { Text("Sorun bildir") } footer: {
                    Text(logError ?? "Bağlantı ve TV'yi açma kayıtları yalnızca bu telefonda tutulur. Paylaşırsan TV'nin ağ adresi ve MAC adresi de dosyada yer alır.")
                }
                Section("Bağlantı yardımı") {
                    help(title: "Aynı ağa bağlan", text: "iPhone ve TV aynı yerel ağda olmalı. iPhone Ayarlar uygulamasından Kumanda için Yerel Ağ iznini aç.")
                    help(title: "TV'nin IP adresini bul", text: "TV Ayarlar → Ağ → Bağlantı bilgileri bölümüne bak. Menü adı modele göre değişebilir.")
                    help(title: "Mobil bağlantıya izin ver", text: "TV ayarlarında mobil cihazlardan bağlantıya izin veren seçeneği etkinleştir (adı modele göre değişir). Uyandırmak için TV'nin MAC adresini ekle ve ağ üzerinden açmayı etkinleştir.")
                }
                Section {
                    Text("Kumanda bağımsız bir uygulamadır. Özellik desteği TV modeli ve yazılım sürümüne göre değişir. Kızılötesi ve TV'nin sesli asistanı desteklenmez. iPhone klavyesindeki dikteyi metin girişi için kullanabilirsin.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text(Self.versionText).font(.footnote).foregroundStyle(.secondary)
                        .accessibilityIdentifier("appVersion")
                }
            }
            .adBanner()
            .navigationTitle("Cihazlar")
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { adding = true } label: { Image(systemName: "plus") }.accessibilityLabel("Televizyon ekle") } }
            .sheet(isPresented: $adding) { DeviceEditor() }
            .sheet(item: $sharedLog) { ShareSheet(items: [$0.url]).presentationDetents([.medium, .large]) }
            .sheet(isPresented: $addingBox) { BoxSetupView() }
            .sheet(item: Binding(get: { editingBox.map(BoxSheetID.init) }, set: { editingBox = $0?.id })) { BoxSetupView(boxID: $0.id) }
            .sheet(item: $editing) { DeviceEditor(existing: $0) }
            .confirmationDialog("Eşleştirme bilgileri silinip yeniden bağlantı kurulacak.", isPresented: $reset, titleVisibility: .visible) {
                Button("Yeniden eşleştir", role: .destructive) { client.resetPairing() }
            }
        }
    }
    private func editButton(_ tv: Television) -> some View {
        Button { editing = tv } label: {
            Image(systemName: "pencil").frame(width: 44, height: 44)
        }.buttonStyle(.borderless).accessibilityLabel("Televizyonu düzenle")
    }
    private func help(title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        }.padding(.vertical, 6)
    }
}

struct DeviceEditor: View {
    @EnvironmentObject private var client: TVClient
    @Environment(\.dismiss) private var dismiss
    var existing: Television?
    @State private var name = "Salon TV"
    @State private var host = ""
    @State private var secure = true
    @State private var mac = ""
    @State private var broadcast = "255.255.255.255"
    @State private var validation: String?
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ad", text: $name).textInputAutocapitalization(.words)
                    TextField("IP adresi · 192.168.1.50", text: $host).keyboardType(.decimalPad).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Televizyon") } footer: { Text("TV'nin ağ ayarlarındaki IPv4 adresini yaz. İlk bağlantıda TV ekranında izin isteği görünecek.") }
                Section {
                    Toggle("Şifreli bağlantı", isOn: $secure)
                } footer: { Text(secure ? "WSS · 3001. TV sertifikası ilk eşleştirmede kaydedilir ve sonraki bağlantılarda doğrulanır." : "WS · 3000. Eski TV'ler için. Yerel ağdaki bağlantı şifrelenmez.") }
                Section {
                    TextField("MAC adresi · AA:BB:CC:DD:EE:FF", text: $mac).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    TextField("Yayın adresi", text: $broadcast).keyboardType(.decimalPad).autocorrectionDisabled()
                } header: { Text("TV'yi uyandırma · isteğe bağlı") } footer: { Text("TV'de ağ üzerinden açmayı etkinleştir. Wake-on-LAN desteği modele ve ağ bağlantısına bağlıdır.") }
                if let validation { Section { Text(validation).foregroundStyle(.red) } }
            }
            .navigationTitle(existing == nil ? "Televizyon ekle" : "Televizyonu düzenle").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("İptal") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Bağlan", action: save).fontWeight(.semibold) }
            }
            .onAppear {
                if let tv = existing { name = tv.name; host = tv.host; secure = tv.secure; mac = tv.mac; broadcast = tv.broadcast }
            }
        }
    }
    private func save() {
        let address = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { validation = "Televizyonuna bir ad ver."; return }
        guard TVProtocol.validHost(address) else { validation = "Geçerli bir yerel IPv4 adresi gir. Örnek: 192.168.1.50"; return }
        let trimmedMAC = mac.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedMAC.isEmpty, WakeOnLAN.macList(trimmedMAC) == nil { validation = "MAC adresini kontrol et. Örnek: AA:BB:CC:DD:EE:FF (birden fazlaysa virgülle ayır)"; return }
        if !trimmedMAC.isEmpty {
            var test = in_addr()
            guard inet_pton(AF_INET, broadcast, &test) == 1 else { validation = "Yayın adresini kontrol et."; return }
        }
        var tv = existing ?? Television(name: title, host: address)
        if tv.host != address || tv.secure != secure {
            KeychainStore.delete("key.\(tv.id)"); KeychainStore.delete("cert.\(tv.id)")
        }
        tv.name = title; tv.host = address; tv.secure = secure; tv.mac = WakeOnLAN.macList(trimmedMAC) ?? ""; tv.broadcast = broadcast
        client.save(tv); dismiss()
    }
}

private struct BoxSheetID: Identifiable { let id: UUID }

struct SharedFile: Identifiable { let url: URL; var id: URL { url } }

/// The system share sheet (Mail, Messages, AirDrop, Files…).
struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
