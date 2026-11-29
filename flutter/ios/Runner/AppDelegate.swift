import Flutter
import UIKit
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var browser: BrowserController?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let messenger = engineBridge.applicationRegistrar.messenger()
    FlutterMethodChannel(name: "com.mx1024.mxonepeer/host", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "paths":
          guard let paths = Self.hostPaths() else {
            result(FlutterError(code: "start", message: "引擎没有启动", details: nil))
            return
          }
          result(paths)
        case "start":
          let args = call.arguments as? [String: Any]
          let stateDir = args?["stateDir"] as? String ?? ""
          let hostname = args?["hostname"] as? String ?? "mxonepeer-ios"
          if stateDir.isEmpty {
            result(FlutterError(code: "start", message: "引擎没有启动", details: nil))
            return
          }
          stateDir.withCString { statePtr in
            hostname.withCString { hostPtr in
              MxonepeerStart(UnsafeMutablePointer(mutating: statePtr), UnsafeMutablePointer(mutating: hostPtr))
            }
          }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    FlutterMethodChannel(name: "com.mx1024.mxonepeer/browser", binaryMessenger: messenger)
      .setMethodCallHandler { [weak self] call, result in
        self?.openBrowser(call, result: result)
      }
  }

  private static func hostPaths() -> [String: String]? {
    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
      return nil
    }
    let dir = base.appendingPathComponent("mxonepeer-client", isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    } catch {
      return nil
    }
    return ["stateDir": dir.path, "hostname": deviceHostname()]
  }

  private static func deviceHostname() -> String {
    var out = ""
    var hyphen = false
    for scalar in UIDevice.current.name.lowercased().unicodeScalars {
      let value = scalar.value
      let ok = (value >= 97 && value <= 122) || (value >= 48 && value <= 57)
      if ok {
        out.unicodeScalars.append(scalar)
        hyphen = false
      } else if !hyphen && !out.isEmpty {
        out.append("-")
        hyphen = true
      }
    }
    let trimmed = String(out.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(63))
      .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    return trimmed.isEmpty ? "mxonepeer-ios" : trimmed
  }

  private func openBrowser(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    guard let url = URL(string: args?["url"] as? String ?? ""),
          let scheme = url.scheme?.lowercased(),
          scheme == "http" || scheme == "https" else {
      result(FlutterError(code: "open", message: "打不开窗口", details: nil))
      return
    }
    switch call.method {
    case "open":
      guard let presenter = topController() else {
        result(FlutterError(code: "open", message: "打不开窗口", details: nil))
        return
      }
      if let browser, browser.presentingViewController != nil {
        browser.load(url)
      } else {
        let next = BrowserController(url: url)
        browser = next
        next.modalPresentationStyle = .fullScreen
        presenter.present(next, animated: true)
      }
      result(nil)
    case "openSystem":
      UIApplication.shared.open(url, options: [:]) { opened in
        if opened {
          result(nil)
        } else {
          result(FlutterError(code: "open", message: "打不开窗口", details: nil))
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func topController() -> UIViewController? {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
    var controller = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let presented = controller?.presentedViewController {
      controller = presented
    }
    return controller
  }
}

final class BrowserController: UIViewController, WKNavigationDelegate, WKUIDelegate {
  private let webView: WKWebView

  init(url: URL) {
    let configuration = WKWebViewConfiguration()
    configuration.allowsInlineMediaPlayback = true
    configuration.mediaTypesRequiringUserActionForPlayback = []
    webView = WKWebView(frame: .zero, configuration: configuration)
    super.init(nibName: nil, bundle: nil)
    webView.navigationDelegate = self
    webView.uiDelegate = self
    webView.load(URLRequest(url: url))
  }

  required init?(coder: NSCoder) {
    return nil
  }

  func load(_ url: URL) {
    webView.load(URLRequest(url: url))
  }

  override func viewDidLoad() {
    super.viewDidLoad()
    view.backgroundColor = .systemBackground
    let close = UIButton(type: .system)
    close.setTitle("关闭", for: .normal)
    close.addTarget(self, action: #selector(closePage), for: .touchUpInside)
    close.translatesAutoresizingMaskIntoConstraints = false
    webView.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(close)
    view.addSubview(webView)
    let guide = view.safeAreaLayoutGuide
    NSLayoutConstraint.activate([
      close.topAnchor.constraint(equalTo: guide.topAnchor, constant: 8),
      close.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16),
      webView.topAnchor.constraint(equalTo: close.bottomAnchor, constant: 8),
      webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
    ])
  }

  @objc private func closePage() {
    dismiss(animated: true)
  }

  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for navigationAction: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    if let url = navigationAction.request.url {
      webView.load(URLRequest(url: url))
    }
    return nil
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
}
