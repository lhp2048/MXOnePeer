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
      let args = call.arguments as? [String: Any]
      let url = args?["url"] as? String ?? ""
      let delegate = NSApp.delegate as? AppDelegate
      let opened: Bool
      switch call.method {
      case "open":
        let title = args?["title"] as? String ?? ""
        opened = delegate?.openBrowser(title: title, url: url) ?? false
      case "openSystem":
        guard let delegate else {
          result(FlutterError(code: "open", message: "打不开窗口", details: nil))
          return
        }
        delegate.openSystemBrowser(url: url) { opened in
          if opened {
            result(nil)
          } else {
            result(FlutterError(code: "open", message: "打不开窗口", details: nil))
          }
        }
        return
      default:
        result(FlutterMethodNotImplemented)
        return
      }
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
