import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let browserChannel = FlutterMethodChannel(
      name: "com.mx1024.mxonepeer/browser",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    browserChannel.setMethodCallHandler { call, result in
      guard call.method == "open" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let args = call.arguments as? [String: Any]
      let title = args?["title"] as? String ?? ""
      let url = args?["url"] as? String ?? ""
      let opened = (NSApp.delegate as? AppDelegate)?.openBrowser(title: title, url: url) ?? false
      if opened {
        result(nil)
      } else {
        result(FlutterError(code: "open", message: "打不开窗口", details: nil))
      }
    }

    super.awakeFromNib()
  }

  override func close() {
    (NSApp.delegate as? AppDelegate)?.closeBrowserWindow()
    super.close()
  }
}
