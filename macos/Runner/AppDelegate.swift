import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var openChannel: FlutterMethodChannel?
  private var pendingFile: String?
  private var dartReady = false

  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    guard let controller = mainFlutterWindow?.contentViewController as? FlutterViewController else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "ezMdViewer/open", binaryMessenger: controller.engine.binaryMessenger)
    openChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "takePending" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self?.dartReady = true
      result(self?.pendingFile)
      self?.pendingFile = nil
    }
  }

  override func application(_ sender: NSApplication, openFiles filenames: [String]) {
    guard let filename = filenames.first else { return }
    if dartReady {
      openChannel?.invokeMethod("open", arguments: filename)
    } else {
      pendingFile = filename
    }
    sender.reply(toOpenOrPrint: .success)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    true
  }
}
