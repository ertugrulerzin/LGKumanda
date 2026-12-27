import SwiftUI

struct RootView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var shortcuts: ShortcutStore
    @EnvironmentObject private var box: BoxClient
    @Environment(\.scenePhase) private var phase
    @State private var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            RemoteView(openDevices: { tab = 3 }).tabItem { Label("Kumanda", systemImage: "appletvremote.gen4") }.tag(0)
            LibraryView(kind: .apps, ad: true).tabItem { Label("Uygulamalar", systemImage: "square.grid.2x2") }.tag(1)
            LibraryView(kind: .channels, ad: true).tabItem { Label("Kanallar", systemImage: "tv") }.tag(2)
            KeyboardView(isSheet: false).tabItem { Label("Klavye", systemImage: "keyboard") }.tag(4)
            DevicesView().tabItem { Label("Cihazlar", systemImage: "wifi") }.tag(3)
        }
        .alert("İşlem tamamlanamadı", isPresented: Binding(get: { client.error != nil }, set: { if !$0 { client.error = nil } })) {
            Button("Tamam", role: .cancel) { client.error = nil }
        } message: { Text(client.error ?? "") }
        .sheet(isPresented: $client.browserAddressRequested) { BrowserAddressView() }
        .task { if let tv = client.selected, client.state == .disconnected { client.connect(to: tv) } }
        .onChange(of: client.libraryReady) { _, ready in
            if ready { shortcuts.seed(tv: client.selected?.id, apps: client.apps, inputs: client.inputs) }
        }
        .onChange(of: phase) { _, phase in
            AppLog.log("app", "phase \(phase)")
            if phase == .background { client.disconnect(); box.disconnect() }
            else if phase == .active, let tv = client.selected, client.state == .disconnected { client.connect(to: tv) }
        }
    }
}

struct RemoteButton: View {
    let title: String
    var symbol: String? = nil
    var prominent = false
    var color: Color? = nil
    /// Remote keys show only their symbol; the title stays for VoiceOver and tests.
    var showsTitle = true
    let action: () -> Void
    @AppStorage("haptics") private var haptics = true
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Button {
            if haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            action()
        } label: {
            VStack(spacing: 5) {
                if let symbol { Image(systemName: symbol).font(.title3.weight(.medium)) }
                if showsTitle || symbol == nil {
                    Text(title).font(symbol == nil ? .body.weight(.semibold) : .caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, minHeight: showsTitle ? 56 : 50)
            .foregroundStyle(prominent ? Theme.onAccent : (color ?? Color.white.opacity(0.9)))
            .background {
                if prominent { RoundedRectangle(cornerRadius: 16).fill(Theme.accent.gradient) }
                else { Glass(shape: RoundedRectangle(cornerRadius: 16)) }
            }
            .contentShape(RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(PressStyle())
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(title)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.55 : 1)
    }
}

/// One screen with the keys used every day; everything else is one tap away in "Daha fazla".
/// The pad shrinks to the room left above the ad banner; only very large text sizes scroll.
struct RemoteView: View {
    @EnvironmentObject private var client: TVClient
    @EnvironmentObject private var box: BoxClient
    let openDevices: () -> Void
    @AppStorage("remote.touchMode") private var touchMode = false
    @State private var sources = false
    @State private var powerOff = false
    @State private var more = false
    @State private var editingShortcuts = false
    @State private var hdmiHelp = false
    @State private var target: RemoteTarget = .tv
    @State private var switching = false
    @State private var addingBox = false
    @State private var casting = false
    @State private var diameter: CGFloat = 212
    @State private var available: CGFloat = 0
    @State private var used: CGFloat = 0
    private var connected: Bool { client.state == .connected }
    private var powerTitle: String { client.waking ? "Açılıyor…" : connected ? "Kapat" : "Aç" }
    private var keysAvailable: Bool { client.pointerReady || box.handles(foregroundAppID: client.foregroundAppID) }
    private var mediaAvailable: Bool { client.controlContext == .television || keysAvailable }
    private var boxShown: UUID? {
        if case .box(let id) = target, box.pairedBoxes.contains(where: { $0.id == id }) { return id }
        return nil
    }
    var body: some View {
        NavigationStack {
            // Measured, not guessed: the ad banner arrives after the first layout and takes space
            // from the bottom, so the pad is resized to what is really left. Only if the smallest
            // pad still does not fit does the page scroll; nothing ever sits under the banner.
            GeometryReader { outer in
                ScrollView {
                    page(diameter: diameter)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { used = $0; fit() }
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: outer.size.height, initial: true) { _, height in available = height; fit() }
            }
            // Inside the navigation stack, so the page above knows the room the banner takes.
            .adBanner()
            .background(RemoteBackdrop())
            .toolbarBackground(.hidden, for: .navigationBar)
            .navigationTitle("Kumanda")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear { followTV() }
            .onChange(of: client.foregroundAppID) { _, _ in followTV() }
            .onChange(of: box.boxes) { _, _ in followTV() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { casting = true } label: { Image(systemName: "airplayvideo") }
                        .accessibilityLabel("Fotoğraf ve video gönder").accessibilityIdentifier("remoteCast")
                        .disabled(client.selected == nil)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Kanal ve medya tuşları", selection: $client.controlMode) {
                            ForEach(ControlMode.allCases) { mode in Text(mode.title).tag(mode) }
                        }
                        Button("TV kutusu ekle", systemImage: "plus") { addingBox = true }
                        Button("HDMI kutusu yardımı") { hdmiHelp = true }
                    } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel("Kontrol hedefi")
                }
            }
            .sheet(isPresented: $sources) { LibraryView(kind: .inputs) }
            .sheet(isPresented: $editingShortcuts) { ShortcutEditor() }
            .sheet(isPresented: $hdmiHelp) { HDMIHelpView() }
            .sheet(isPresented: $addingBox) { BoxSetupView() }
            .sheet(isPresented: $more) { TVMoreKeysView().presentationDetents([.medium, .large]) }
            .sheet(isPresented: $casting) { MediaCastView() }
            .confirmationDialog("Televizyon kapatılsın mı?", isPresented: $powerOff, titleVisibility: .visible) {
                Button("TV'yi kapat", role: .destructive) { client.powerOff() }
            }
        }
    }
    /// The page grows or shrinks one-for-one with the pad, so one step lands on the right size.
    private func fit() {
        guard available > 0, used > 0 else { return }
        let target = min(212, max(150, (diameter + available - used).rounded(.down)))
        if abs(target - diameter) >= 1 { diameter = target }
    }
    private func page(diameter: CGFloat) -> some View {
        VStack(spacing: 12) {
            header
            if !box.pairedBoxes.isEmpty { targetPicker }
            banner
            if let id = boxShown {
                BoxRemoteView(id: id, diameter: diameter)
            } else {
                ShortcutStrip { editingShortcuts = true }
                tvRemote(diameter: diameter)
            }
        }
        .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 12)
        .frame(maxWidth: 520).frame(maxWidth: .infinity)
    }

    // MARK: Header

    /// The TV's name and state, with the power key and "Daha fazla" beside it.
    private var header: some View {
        HStack(spacing: 12) {
            Button(action: openDevices) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(client.selected?.name ?? "Televizyonunu ekle").font(.title2.weight(.bold)).lineLimit(1)
                        Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
                    }
                    HStack(spacing: 6) {
                        Circle().fill(connected ? Theme.on : Color.secondary).frame(width: 7, height: 7)
                        Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Cihazları açar")
            .accessibilityIdentifier("connectionCard")
            if client.state == .connecting || client.state == .pairing { ProgressView() }
            Button { more = true } label: {
                Image(systemName: "ellipsis").font(.title3.weight(.semibold)).frame(width: 46, height: 46)
                    .foregroundStyle(.white.opacity(0.9)).glass(Circle())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Daha fazla").accessibilityIdentifier("remoteMore")
            PowerKey(on: connected, busy: client.waking, title: powerTitle) {
                if connected { powerOff = true } else { client.wake() }
            }
            .disabled(client.waking).accessibilityIdentifier("tvPower")
        }
        .padding(.leading, 18).padding(.trailing, 12).padding(.vertical, 12)
        .glass(RoundedRectangle(cornerRadius: 24))
        .padding(.top, 4)
    }
    private var status: String {
        guard client.selected != nil else { return "Aynı Wi-Fi üzerinden bağlan" }
        return connected ? "Açık · " + client.controlLabel : client.connectionLabel
    }
    /// One short line at most; the HDMI warning opens its help.
    @ViewBuilder private var banner: some View {
        if let notice = client.notice {
            HStack(spacing: 8) {
                Image(systemName: "info.circle")
                Text(notice).font(.footnote).lineLimit(2)
                Spacer(minLength: 0)
                Button { client.notice = nil } label: { Image(systemName: "xmark").frame(width: 32, height: 32) }.accessibilityLabel("Bilgiyi kapat")
            }.foregroundStyle(.secondary)
        } else if connected, boxShown == nil, let input = client.activeInputWithoutSimplink, !box.isLinked(foregroundAppID: client.foregroundAppID) {
            Button { hdmiHelp = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                    Text("\(input.title): tuşlar kutuya ulaşmayabilir. Wi-Fi ile kumanda için dokun.").font(.footnote).lineLimit(2).multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }.foregroundStyle(.orange)
            }.buttonStyle(.plain).accessibilityIdentifier("simplinkWarning")
        }
    }
    /// TV | box | box | + tabs, shown once a box is paired. Picking a box also puts the TV on that box's input.
    private var targetPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                targetChip("TV", symbol: "tv", selected: target == .tv, id: "remoteTarget.tv") { choose(.tv) }
                ForEach(box.pairedBoxes) { item in
                    targetChip(item.title(inputs: client.inputs), symbol: "wifi", selected: target == .box(item.id), id: "remoteTarget.box") {
                        choose(.box(item.id))
                    }
                }
                Button { addingBox = true } label: {
                    Image(systemName: "plus").font(.subheadline.weight(.semibold))
                        .frame(width: 40, height: 36)
                        .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("TV kutusu ekle")
                .accessibilityIdentifier("remoteTarget.add")
            }
        }
    }
    private func targetChip(_ title: String, symbol: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold)).lineLimit(1)
                .padding(.horizontal, 14).frame(minHeight: 36)
                .foregroundStyle(selected ? Theme.onAccent : Color.primary)
                .background(selected ? Theme.accent : Theme.surface, in: Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
    /// Follows the TV: showing a box's input selects that box's remote; leaving it returns to the TV remote.
    private func followTV() {
        guard !switching else { return }
        if let linked = box.box(forForeground: client.foregroundAppID) {
            if target != .box(linked.id), !box.suspended { box.select(linked.id); target = .box(linked.id) }
        } else if client.foregroundAppID != nil {
            // Leaving the box's input ends an explicit "TV remote here" choice.
            box.suspended = false
            if case .box = target { target = .tv }
        }
        if case .box(let id) = target, !box.pairedBoxes.contains(where: { $0.id == id }) { target = .tv }
    }
    private func choose(_ value: RemoteTarget) {
        target = value
        guard case .box(let id) = value else {
            box.suspended = box.isLinked(foregroundAppID: client.foregroundAppID)
            return
        }
        box.suspended = false
        box.select(id)
        guard connected, let input = box.box?.inputID,
              box.box(forForeground: client.foregroundAppID)?.id != id else { return }
        switching = true
        Task {
            defer { switching = false }
            do { try await client.switchInput(input) } catch { client.error = error.localizedDescription }
        }
    }

    // MARK: TV remote

    private func tvRemote(diameter: CGFloat) -> some View {
        VStack(spacing: 12) {
            if touchMode, connected {
                if client.isHDMIActive { Text("HDMI: işaretçisiz gezinme").font(.caption).foregroundStyle(.secondary) }
                else { PointerModePicker() }
            }
            ViewThatFits(in: .horizontal) {
                navigationCluster(diameter: diameter)
                navigationCluster(diameter: min(diameter, 180))
                navigationCluster(diameter: 150)
            }.frame(maxWidth: .infinity)
            HStack(spacing: 10) {
                RemoteButton(title: "Geri", symbol: "arrow.uturn.backward", showsTitle: false) { client.key(.back) }
                    .disabled(!connected || !keysAvailable)
                RemoteButton(title: "Ana ekran", symbol: "house", showsTitle: false) { client.key(.home) }
                    .disabled(!connected || !keysAvailable)
                RemoteButton(title: "Giriş", symbol: "rectangle.on.rectangle", showsTitle: false) { sources = true }
                    .disabled(!connected)
                RemoteButton(title: "Ayarlar", symbol: "gearshape", showsTitle: false) {
                    // A box shown on the TV gets its own settings key; otherwise the TV's settings open.
                    if box.handles(foregroundAppID: client.foregroundAppID) { client.key(.settings) } else { client.openSettings() }
                }
                    .disabled(!connected)
            }
            mediaBar
        }
    }
    /// Playback keys on one glass strip, with mute at its end.
    private var mediaBar: some View {
        HStack(spacing: 0) {
            Group {
                mediaKey("Geri sar", symbol: "backward.fill") { client.media(.rewind) }
                mediaKey("Oynat", symbol: "play.fill") { client.media(.play) }
                mediaKey("Duraklat", symbol: "pause.fill") { client.media(.pause) }
                mediaKey("İleri sar", symbol: "forward.fill") { client.media(.fastForward) }
            }.disabled(!connected || !mediaAvailable)
            Button { client.command("audio/setMute", ["mute": !client.muted]) } label: {
                Image(systemName: client.muted ? "speaker.slash.fill" : "speaker.slash")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(client.muted ? Theme.onAccent : .white.opacity(0.8))
                    .frame(width: 42, height: 42)
                    .background(Circle().fill(client.muted ? Theme.accent : .white.opacity(0.08)))
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(client.muted ? "Sesi aç" : "Sessiz")
            .accessibilityIdentifier("remoteMute")
            .disabled(!connected)
            .opacity(connected ? 1 : 0.4)
            .padding(.leading, 4)
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .glass(RoundedRectangle(cornerRadius: 24))
    }
    private func mediaKey(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        MediaKey(title: title, symbol: symbol, action: action)
    }
    /// Tuşlar / Dokunmatik above the pad, inside the same panel.
    private var modeToggle: some View {
        HStack(spacing: 2) {
            modeSegment("Tuşlar", selected: !touchMode) { touchMode = false }
            modeSegment("Dokunmatik", selected: touchMode) { touchMode = true }
        }
        .padding(3)
        .background(Capsule().fill(.black.opacity(0.3)))
        .overlay(Capsule().strokeBorder(.white.opacity(0.08), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Kumanda biçimi")
        .accessibilityIdentifier("touchModeToggle")
        .disabled(!connected)
    }
    private func modeSegment(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                .foregroundStyle(selected ? Color.white : Color.white.opacity(0.55))
                .frame(maxWidth: .infinity, minHeight: 30)
                .background {
                    if selected {
                        Capsule().fill(Theme.accent.opacity(0.22))
                            .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private func navigationCluster(diameter: CGFloat) -> some View {
        let panel = diameter + 30 + 10 + 24
        return HStack(spacing: 10) {
            Rocker(title: "CH", value: nil, plus: "plus", minus: "minus",
                   increaseLabel: "Sonraki kanal", decreaseLabel: "Önceki kanal",
                   increase: { client.channel(up: true) }, decrease: { client.channel(up: false) }, height: panel).frame(width: 62)
                .disabled(!connected || (client.controlContext != .television && !keysAvailable))
            VStack(spacing: 10) {
                modeToggle
                Group {
                    if touchMode { TouchPad(forceCursorless: client.isHDMIActive).frame(width: diameter, height: diameter).disabled(!keysAvailable) }
                    else { DirectionPad(diameter: diameter).disabled(!keysAvailable) }
                }.disabled(!connected)
            }
            .padding(12)
            .frame(width: diameter + 24)
            .glass(RoundedRectangle(cornerRadius: 26))
            Rocker(title: "SES", value: client.volume.map(String.init) ?? "—", plus: "plus", minus: "minus",
                   increaseLabel: "Sesi artır", decreaseLabel: "Sesi azalt",
                   increase: { client.command("audio/volumeUp") }, decrease: { client.command("audio/volumeDown") },
                   symbol: client.muted ? "speaker.slash.fill" : "speaker.wave.2.fill", height: panel).frame(width: 62)
                .disabled(!connected)
        }.fixedSize(horizontal: true, vertical: false)
    }
}

/// A playback key on the media strip.
struct MediaKey: View {
    let title: String
    let symbol: String
    let action: () -> Void
    @AppStorage("haptics") private var haptics = true
    @Environment(\.isEnabled) private var isEnabled
    var body: some View {
        Button {
            if haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            action()
        } label: {
            Image(systemName: symbol).font(.title3.weight(.medium)).foregroundStyle(.white.opacity(0.9))
                .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .opacity(isEnabled ? 1 : 0.4)
        .accessibilityLabel(title)
    }
}

struct DirectionPad: View {
    @EnvironmentObject private var client: TVClient
    var diameter: CGFloat = 212
    /// Where keys go; the TV remote by default.
    var send: ((RemoteKey) -> Void)? = nil
    private func press(_ key: RemoteKey) { if let send { send(key) } else { client.key(key) } }
    private var centerSize: CGFloat { diameter * 0.40 }
    private var edge: CGFloat { (diameter - centerSize) / 2 }
    var body: some View {
        VStack(spacing: 0) {
            direction("Yukarı", symbol: "chevron.up", key: .up).frame(width: centerSize, height: edge)
            HStack(spacing: 0) {
                direction("Sol", symbol: "chevron.left", key: .left).frame(width: edge, height: centerSize)
                Button { press(.enter) } label: {
                    Text("OK").font(.title2.weight(.bold)).foregroundStyle(.white)
                        .frame(width: centerSize - 12, height: centerSize - 12)
                        .background {
                            Circle().fill(LinearGradient(colors: [Color(red: 0.13, green: 0.20, blue: 0.20), Color(red: 0.06, green: 0.09, blue: 0.10)],
                                                         startPoint: .top, endPoint: .bottom))
                                .overlay(Circle().strokeBorder(Theme.accent.opacity(0.85), lineWidth: 2))
                                .shadow(color: Theme.accent.opacity(0.35), radius: 10)
                        }
                        .frame(width: centerSize, height: centerSize)
                        .contentShape(Circle())
                }.buttonStyle(PressStyle()).accessibilityLabel("Tamam")
                direction("Sağ", symbol: "chevron.right", key: .right).frame(width: edge, height: centerSize)
            }
            direction("Aşağı", symbol: "chevron.down", key: .down).frame(width: centerSize, height: edge)
        }
        .frame(width: diameter, height: diameter)
        .background {
            ZStack {
                Circle()
                    .fill(RadialGradient(colors: [Color(white: 0.27), Color(white: 0.15), Color(white: 0.10)],
                                         center: UnitPoint(x: 0.4, y: 0.2), startRadius: 0, endRadius: diameter * 0.7))
                    .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.03)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
                    .shadow(color: .black.opacity(0.6), radius: 18, y: 10)
                // Four keys: dark seams on the diagonals.
                Path { path in
                    let c = diameter / 2, inner = centerSize / 2, outer = diameter / 2
                    for angle in stride(from: 45.0, to: 360, by: 90) {
                        let r = angle * .pi / 180
                        path.move(to: CGPoint(x: c + cos(r) * inner, y: c + sin(r) * inner))
                        path.addLine(to: CGPoint(x: c + cos(r) * outer, y: c + sin(r) * outer))
                    }
                }
                .stroke(.black.opacity(0.55), lineWidth: 3)
                // The groove around OK.
                Circle().fill(Color(white: 0.06)).frame(width: centerSize + 2, height: centerSize + 2)
            }
        }
    }
    private func direction(_ title: String, symbol: String, key: RemoteKey) -> some View {
        Button { press(key) } label: { Image(systemName: symbol).font(.title2.weight(.medium)).frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle()) }
            .buttonStyle(PressStyle()).foregroundStyle(.white.opacity(0.8)).accessibilityLabel(title)
    }
}


/// The round power key: a green ring and glow while the TV is on.
struct PowerKey: View {
    let on: Bool
    let busy: Bool
    let title: String
    let action: () -> Void
    @AppStorage("haptics") private var haptics = true
    var body: some View {
        Button {
            if haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            action()
        } label: {
            Image(systemName: "power").font(.title2.weight(.semibold))
                .foregroundStyle(on ? Theme.onAccent : .white.opacity(0.85))
                .frame(width: 56, height: 56)
                .background {
                    Circle().fill(on ? AnyShapeStyle(Theme.on.gradient) : AnyShapeStyle(Color.white.opacity(0.07)))
                        .overlay(Circle().strokeBorder(on ? .white.opacity(0.35) : .white.opacity(0.18), lineWidth: 1.5))
                        .shadow(color: on ? Theme.on.opacity(0.55) : .clear, radius: 14)
                }
                .overlay { if busy { ProgressView().tint(.white) } }
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(title)
    }
}
