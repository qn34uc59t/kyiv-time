import AppKit
import WebKit

/// The full Kyiv Time app in a window. The web view exists only while the window is open.
final class FullWindow: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate {
  private static let scheme = "kyivtime"
  private var window: NSWindow?
  private var watch: NSKeyValueObservation?
  private let files: WebFiles
  /// The web app keeps its state in its address; this gets the query part each time it changes.
  var onQuery: (String) -> Void = { _ in }
  var onClose: () -> Void = {}

  init(folder: URL) { files = WebFiles(folder: folder) }

  func open(query: String) {
    if let window {
      if window.isMiniaturized { window.deminiaturize(nil) }
      return window.makeKeyAndOrderFront(nil)
    }
    let config = WKWebViewConfiguration()
    config.setURLSchemeHandler(files, forURLScheme: Self.scheme)
    // Tells the web app it is already installed, so it leaves out the "Install this app" help.
    config.userContentController.addUserScript(WKUserScript(
      source: "Object.defineProperty(navigator, 'standalone', { value: true })",
      injectionTime: .atDocumentStart, forMainFrameOnly: true))
    let web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = self
    web.uiDelegate = self
    web.underPageBackgroundColor = Self.paper
    watch = web.observe(\.url) { [weak self] web, _ in
      guard web.url?.scheme == Self.scheme, let q = web.url?.query(percentEncoded: true) else { return }
      self?.onQuery(q)
    }

    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1080, height: 860),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
    w.title = "Kyiv Time"
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent = true
    w.backgroundColor = Self.paper
    w.minSize = NSSize(width: 375, height: 560)
    w.isReleasedWhenClosed = false
    w.contentView = web
    w.delegate = self
    w.center()
    w.setFrameAutosaveName("full")
    window = w
    web.load(URLRequest(url: URL(string: "\(Self.scheme)://app/index.html?\(query)")!))
    w.makeKeyAndOrderFront(nil)
  }

  private static let paper = NSColor(name: nil) { Style.paper($0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua) }

  func windowWillClose(_ note: Notification) {
    watch = nil
    window?.contentView = nil
    window = nil
    onClose()
  }

  /// Links to anywhere else open in the default browser or mail app.
  func webView(_ web: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    guard let url = action.request.url, url.scheme != Self.scheme else { return decisionHandler(.allow) }
    if action.navigationType == .linkActivated { NSWorkspace.shared.open(url) }
    decisionHandler(.cancel)
  }

  func webView(_ web: WKWebView, createWebViewWith c: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
}

/// Serves the web app's built files from inside the app, so it works offline and needs no server.
final class WebFiles: NSObject, WKURLSchemeHandler {
  private let folder: URL
  init(folder: URL) { self.folder = folder.standardizedFileURL }

  private static let types = [
    "html": "text/html; charset=utf-8", "js": "text/javascript", "css": "text/css", "svg": "image/svg+xml",
    "png": "image/png", "woff2": "font/woff2", "webmanifest": "application/manifest+json", "json": "application/json",
  ]

  func webView(_ web: WKWebView, start task: WKURLSchemeTask) {
    let url = task.request.url!
    let file = folder.appendingPathComponent(url.path).standardizedFileURL
    let data = file.path.hasPrefix(folder.path + "/") ? try? Data(contentsOf: file) : nil
    let headers = [
      "Content-Type": Self.types[file.pathExtension] ?? "application/octet-stream",
      "Content-Length": "\(data?.count ?? 0)", "Access-Control-Allow-Origin": "*",
    ]
    task.didReceive(HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: headers)!)
    task.didReceive(data ?? Data())
    task.didFinish()
  }

  func webView(_ web: WKWebView, stop task: WKURLSchemeTask) {}
}
