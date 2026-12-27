import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let openFilesChannel = FlutterMethodChannel(
      name: "lumareel/open_files",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    if let appDelegate = NSApplication.shared.delegate as? AppDelegate {
      appDelegate.attachOpenFilesChannel(openFilesChannel)
    }

    super.awakeFromNib()
  }
}
