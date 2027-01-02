import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var tvScreen: TVScreen?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    var windowFrame = self.frame
    windowFrame.size = NSSize(width: 1100, height: 800)
    self.minSize = NSSize(width: 520, height: 620)
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    tvScreen = TVScreen(messenger: flutterViewController.engine.binaryMessenger, window: self)
    FlutterMethodChannel(name: "lgkumanda/updater", binaryMessenger: flutterViewController.engine.binaryMessenger)
      .setMethodCallHandler { call, result in
        guard call.method == "openHelper", let path = call.arguments as? String else {
          return result(FlutterMethodNotImplemented)
        }
        Self.openHelper(URL(fileURLWithPath: path), result: result)
      }

    super.awakeFromNib()
  }

  /// Answers true once the helper has ended without closing this app.
  private static func openHelper(_ url: URL, result: @escaping FlutterResult) {
    let options = NSWorkspace.OpenConfiguration()
    options.activates = false
    options.createsNewApplicationInstance = true
    NSWorkspace.shared.openApplication(at: url, configuration: options) { app, _ in
      DispatchQueue.main.async {
        guard let app else { return result(false) }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
          guard app.isTerminated else { return }
          timer.invalidate()
          result(true)
        }
      }
    }
  }
}
