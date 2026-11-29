import Cocoa
import FlutterMacOS
import WebKit

@main
class AppDelegate: FlutterAppDelegate, NSWindowDelegate, WKUIDelegate {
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
      let configuration = WKWebViewConfiguration()
      configuration.mediaTypesRequiringUserActionForPlayback = []
      configuration.allowsAirPlayForMediaPlayback = true
      if #available(macOS 12.3, *) {
        configuration.preferences.isElementFullscreenEnabled = true
      }
      let webView = WKWebView(
        frame: NSRect(x: 0, y: 0, width: 960, height: 640),
        configuration: configuration
      )
      webView.uiDelegate = self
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

  func openSystemBrowser(url: String, completion: @escaping (Bool) -> Void) {
    guard let target = URL(string: url),
          let scheme = target.scheme?.lowercased(),
          scheme == "http" || scheme == "https",
          let application = NSWorkspace.shared.urlForApplication(toOpen: target) else {
      completion(false)
      return
    }
    let bundleID = Bundle(url: application)?.bundleIdentifier ?? ""
    // A headless Chrome with the same bundle id swallows NSWorkspace.open.
    // open -n reaches the normal Chrome profile instead.
    let newInstance = bundleID.lowercased().contains("chrome")
      || bundleID.lowercased().contains("chromium")
      || bundleID.lowercased().contains("edgemac")
      || bundleID.lowercased().contains("brave")
      || bundleID.lowercased() == "company.thebrowser.browser"
    DispatchQueue.global(qos: .userInitiated).async {
      let opened = self.launchBrowser(application, url: url, newInstance: newInstance)
      DispatchQueue.main.async {
        if opened {
          self.activateVisibleBrowser(bundleID)
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            self.activateVisibleBrowser(bundleID)
          }
        }
        completion(opened)
      }
    }
  }

  private func launchBrowser(_ application: URL, url: String, newInstance: Bool) -> Bool {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    var arguments = [String]()
    if newInstance {
      arguments.append("-n")
    }
    arguments.append(contentsOf: ["-a", application.path, url])
    task.arguments = arguments
    do {
      try task.run()
      task.waitUntilExit()
      return task.terminationStatus == 0
    } catch {
      return false
    }
  }

  private func activateVisibleBrowser(_ bundleID: String) {
    guard !bundleID.isEmpty else {
      return
    }
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    let visible = running.first { !isHeadless($0.processIdentifier) } ?? running.first
    guard let visible else {
      return
    }
    if #available(macOS 14.0, *) {
      NSApp.deactivate()
      visible.activate(from: .current, options: [.activateAllWindows])
    } else {
      visible.activate(options: [.activateAllWindows])
    }
  }

  private func isHeadless(_ pid: pid_t) -> Bool {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/ps")
    task.arguments = ["-p", String(pid), "-o", "command="]
    let output = Pipe()
    task.standardOutput = output
    task.standardError = FileHandle.nullDevice
    do {
      try task.run()
    } catch {
      return false
    }
    task.waitUntilExit()
    let text = String(data: output.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return text.contains("--headless")
  }

  func closeBrowserWindow() {
    browserWindow?.close()
    browserWindow = nil
    browserWebView = nil
  }

  func webView(
    _ webView: WKWebView,
    requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo,
    type: WKMediaCaptureType,
    decisionHandler: @escaping (WKPermissionDecision) -> Void
  ) {
    decisionHandler(.prompt)
  }

  func windowWillClose(_ notification: Notification) {
    if notification.object as? NSWindow == browserWindow {
      browserWindow = nil
      browserWebView = nil
    }
  }
}
