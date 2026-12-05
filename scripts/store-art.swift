// App Store images: a caption, the TV with the picture it showed, and the phone screen.
// Usage: swift scripts/store-art.swift <captures-dir> <tr|en> <out-dir>
//        swift scripts/store-art.swift --template <tr|en> <out-dir>   (app preview frame: screens left clear)
// Captures come from scripts/store-shots.sh (phone: N-name.png, TV: tv-N-name.png).
import AppKit

let args = CommandLine.arguments
guard args.count == 4 else { fatalError("usage: store-art.swift <captures> <tr|en> <out>") }
let template = args[1] == "--template"
let input = URL(fileURLWithPath: args[1]), lang = args[2], output = URL(fileURLWithPath: args[3])
try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

struct Slide { let phone: String; let tv: String; let airplay: Bool; let title: [String: String]; let subtitle: [String: String] }
let slides = [
    Slide(phone: "1-web", tv: "tv-1-web", airplay: true,
          title: ["tr": "Telefonda aç,\nTV'de izle", "en": "Open on your phone,\nwatch on TV"],
          subtitle: ["tr": "AirPlay ile web sayfaları LG TV'de tam ekran", "en": "Web pages full screen on your LG TV with AirPlay"]),
    Slide(phone: "2-video", tv: "tv-2-video", airplay: true,
          title: ["tr": "Videolar\nbüyük ekranda", "en": "Videos on\nthe big screen"],
          subtitle: ["tr": "Telefondan oynat, duraklat, ileri sar", "en": "Play, pause and seek from your phone"]),
    Slide(phone: "3-kumanda", tv: "tv-2-video", airplay: false,
          title: ["tr": "LG TV'n için\nkumanda", "en": "A remote for\nyour LG TV"],
          subtitle: ["tr": "Ses, kanal, yön tuşları ve güç", "en": "Volume, channels, arrows and power"]),
    Slide(phone: "4-uygulamalar", tv: "tv-2-video", airplay: false,
          title: ["tr": "Uygulamaları\ntek dokunuşla aç", "en": "Open TV apps\nwith one tap"],
          subtitle: ["tr": "Uygulamalar, kanallar ve girişler", "en": "Apps, channels and inputs"]),
    Slide(phone: "5-klavye", tv: "tv-1-web", airplay: false,
          title: ["tr": "TV'ye\ntelefondan yaz", "en": "Type on the TV\nfrom your phone"],
          subtitle: ["tr": "Arama ve şifreler telefon klavyesiyle", "en": "Searches and passwords with your phone's keyboard"]),
    Slide(phone: "6-cihazlar", tv: "tv-2-video", airplay: false,
          title: ["tr": "TV'ni kendiliğinden\nbulur", "en": "Finds your TV\nautomatically"],
          subtitle: ["tr": "IP adresi değişse bile yeniden bağlanır", "en": "Reconnects even when its IP address changes"]),
]

let W: CGFloat = 1320, H: CGFloat = 2868
let accent = NSColor(red: 0.58, green: 0.12, blue: 0.27, alpha: 1)
let deep = NSColor(red: 0.17, green: 0.04, blue: 0.10, alpha: 1)

func image(_ name: String) -> NSImage {
    if template { return NSImage(size: NSSize(width: 1320, height: 2868)) }
    guard let image = NSImage(contentsOf: input.appendingPathComponent(name + ".png")) else { fatalError("missing \(name).png") }
    return image
}

func text(_ string: String, font: NSFont, color: NSColor, in rect: CGRect) {
    let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineSpacing = 4
    (string as NSString).draw(with: rect, options: [.usesLineFragmentOrigin],
                              attributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
}

for (index, slide) in (template ? [slides[0]] : slides).enumerated() {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W), pixelsHigh: Int(H), bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
    let cg = context.cgContext
    cg.translateBy(x: 0, y: H); cg.scaleBy(x: 1, y: -1)   // top-left origin

    NSGradient(starting: accent, ending: deep)!.draw(in: CGRect(x: 0, y: 0, width: W, height: H), angle: 90)

    // Caption.
    text(slide.title[lang]!, font: .systemFont(ofSize: 104, weight: .heavy), color: .white, in: CGRect(x: 60, y: 130, width: W - 120, height: 260))
    text(slide.subtitle[lang]!, font: .systemFont(ofSize: 46, weight: .medium), color: NSColor.white.withAlphaComponent(0.82),
         in: CGRect(x: 80, y: 400, width: W - 160, height: 120))

    // TV: thin bezel, the brand on the lower bezel, a stand.
    let tvTop: CGFloat = 560
    let screen = CGRect(x: 80, y: tvTop + 18, width: W - 160, height: (W - 160) * 9 / 16)
    let bezel = CGRect(x: screen.minX - 18, y: tvTop, width: screen.width + 36, height: screen.height + 18 + 44)
    NSColor(white: 0.07, alpha: 1).setFill()
    NSBezierPath(roundedRect: bezel, xRadius: 18, yRadius: 18).fill()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(rect: screen).addClip()
    if template { cg.clear(screen) }
    image(slide.tv).draw(in: screen)
    NSGraphicsContext.restoreGraphicsState()
    text("LG", font: .systemFont(ofSize: 28, weight: .bold), color: NSColor(white: 0.72, alpha: 1),
         in: CGRect(x: bezel.midX - 60, y: screen.maxY + 6, width: 120, height: 36))
    NSColor(white: 0.12, alpha: 1).setFill()
    let stand = NSBezierPath()
    stand.move(to: CGPoint(x: bezel.midX - 40, y: bezel.maxY)); stand.line(to: CGPoint(x: bezel.midX + 40, y: bezel.maxY))
    stand.line(to: CGPoint(x: bezel.midX + 150, y: bezel.maxY + 44)); stand.line(to: CGPoint(x: bezel.midX - 150, y: bezel.maxY + 44)); stand.close(); stand.fill()

    // Phone.
    let phoneWidth: CGFloat = 690
    let shot = image(slide.phone)
    let phoneScreen = CGRect(x: (W - phoneWidth) / 2, y: bezel.maxY + 110, width: phoneWidth, height: phoneWidth * shot.size.height / shot.size.width)
    let body = phoneScreen.insetBy(dx: -20, dy: -20)
    NSColor.black.withAlphaComponent(0.35).setFill()
    NSBezierPath(roundedRect: body.offsetBy(dx: 0, dy: 16), xRadius: 104, yRadius: 104).fill()
    NSColor(white: 0.05, alpha: 1).setFill()
    NSBezierPath(roundedRect: body, xRadius: 104, yRadius: 104).fill()
    NSGraphicsContext.saveGraphicsState()
    NSBezierPath(roundedRect: phoneScreen, xRadius: 86, yRadius: 86).addClip()
    if template { cg.clear(phoneScreen) }
    shot.draw(in: phoneScreen)
    NSGraphicsContext.restoreGraphicsState()

    // AirPlay: the phone's page goes to the TV.
    if slide.airplay, let symbol = NSImage(systemSymbolName: "airplayvideo", accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: 64, weight: .semibold)) {
        let badge = CGRect(x: W - 250, y: bezel.maxY + 8, width: 150, height: 150)
        NSColor.white.setFill(); NSBezierPath(ovalIn: badge).fill()
        let tinted = NSImage(size: symbol.size, flipped: false) { rect in
            symbol.draw(in: rect); accent.set(); rect.fill(using: .sourceAtop); return true
        }
        let s = tinted.size
        tinted.draw(in: CGRect(x: badge.midX - s.width / 2, y: badge.midY - s.height / 2, width: s.width, height: s.height),
                    from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }
    NSGraphicsContext.restoreGraphicsState()
    if template { print("tv", screen, "phone", phoneScreen) }
    let file = output.appendingPathComponent(template ? "template-\(lang).png" : String(format: "%d-%@.png", index + 1, lang))
    try rep.representation(using: .png, properties: [:])!.write(to: file)
    print(file.path)
}
