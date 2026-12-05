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

    super.awakeFromNib()
  }
}
