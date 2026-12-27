import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var pendingOpenFiles: [String] = []
  private var openFilesChannel: FlutterMethodChannel?
  private var dartReadyForOpenFiles = false

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  /// Called from MainFlutterWindow once the Flutter engine is available.
  func attachOpenFilesChannel(_ channel: FlutterMethodChannel) {
    openFilesChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "getPendingFiles" {
        self?.dartReadyForOpenFiles = true
        let files = self?.pendingOpenFiles ?? []
        self?.pendingOpenFiles.removeAll()
        result(files)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Handles files opened via Finder / `open -a Lumareel <file>` and forwards
  /// them to Dart. Files arriving before Dart is ready are queued.
  override func application(_ sender: NSApplication, openFiles filenames: [String]) {
    if dartReadyForOpenFiles, let channel = openFilesChannel {
      channel.invokeMethod("openFiles", arguments: filenames)
    } else {
      pendingOpenFiles.append(contentsOf: filenames)
    }
    sender.reply(toOpenOrPrint: .success)
  }
}
