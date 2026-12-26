import SwiftUI

@main struct LGKumandaApp: App {
    @StateObject private var client = TVClient()
    @StateObject private var shortcuts = ShortcutStore()
    @StateObject private var box = BoxClient()
    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if let start = ProcessInfo.processInfo.environment["UITEST_PHONE_BROWSER"].flatMap(URL.init(string:)) {
                    NavigationStack { PhoneBrowserView(start: start) }
                } else { RootView() }
                #else
                RootView()
                #endif
            }.environmentObject(client)
                .environmentObject(box)
                .onAppear {
                    AppLog.launched()
                    var preview = false
                    #if DEBUG
                    preview = ProcessInfo.processInfo.environment["UITEST_SCREENSHOTS"] != nil
                    if preview { client.loadScreenshotPreview() }
                    #endif
                    // The preview box is not on the network; its send failures are not shown.
                    if !preview { AdsManager.shared.start() }
                    if !preview { box.onCommandError = { [weak client] reason in client?.error = reason } }
                    client.keyRouter = { [weak client, weak box] key in
                        guard let client, let box else { return false }
                        return box.route(key, foregroundAppID: client.foregroundAppID)
                    }
                }
                .environmentObject(shortcuts)
                .tint(Theme.accent)
                .preferredColorScheme(.dark)
        }
    }
}

/// Dark, night-friendly look: a deep navy page, glassy keys and one warm accent.
enum Theme {
    static let accent = Color(red: 0.93, green: 0.36, blue: 0.52)
    static let background = Color(red: 0.035, green: 0.043, blue: 0.09)
    static let surface = Color.white.opacity(0.075)
    /// The blue light at the top of the remote.
    static let glow = Color(red: 0.13, green: 0.27, blue: 0.86)
    /// A TV that is on.
    static let on = Color(red: 0.27, green: 0.86, blue: 0.52)
}

/// The remote's page: deep navy with a soft blue light from the top.
struct RemoteBackdrop: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.05, green: 0.08, blue: 0.22), Theme.background, Theme.background],
                           startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [Theme.glow.opacity(0.45), .clear], center: .top, startRadius: 0, endRadius: 420)
        }.ignoresSafeArea()
    }
}

/// A key's surface: frosted glass with a light top edge.
struct Glass<S: InsettableShape>: View {
    let shape: S
    var pressed = false
    var body: some View {
        shape.fill(LinearGradient(colors: [.white.opacity(pressed ? 0.05 : 0.11), .white.opacity(pressed ? 0.03 : 0.045)],
                                  startPoint: .top, endPoint: .bottom))
            .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.16), .white.opacity(0.04)],
                                                       startPoint: .top, endPoint: .bottom), lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 8, y: 4)
    }
}

extension View {
    func glass<S: InsettableShape>(_ shape: S) -> some View { background(Glass(shape: shape)) }
}
