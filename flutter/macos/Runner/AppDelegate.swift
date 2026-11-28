import Cocoa
import FlutterMacOS
import WebKit

@main
class AppDelegate: FlutterAppDelegate, NSWindowDelegate {
  private var browserWindow: NSWindow?
  private var browserWebView: WKWebView?

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    closeBrowserWindow()
    return .terminateNow
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  func openBrowser(title: String, url: String) -> Bool {
    guard let target = URL(string: url) else {
      return false
    }
    if browserWindow == nil {
      let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
      let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 960, height: 640),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
      )
      window.contentView = webView
      window.isReleasedWhenClosed = false
      window.delegate = self
      browserWindow = window
      browserWebView = webView
    }
    browserWindow?.title = title
    browserWebView?.load(URLRequest(url: target))
    browserWindow?.makeKeyAndOrderFront(nil)
    return true
  }

  func closeBrowserWindow() {
    browserWindow?.close()
    browserWindow = nil
    browserWebView = nil
  }

  func windowWillClose(_ notification: Notification) {
    if notification.object as? NSWindow == browserWindow {
      browserWindow = nil
      browserWebView = nil
    }
  }
}
