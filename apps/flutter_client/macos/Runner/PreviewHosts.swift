import AppKit
import FlutterMacOS
import WebKit

/// Displays a user-owned attachment in a separate WebKit instance with no
/// script message handlers or access to the editor's file URL or storage.
final class HtmlPreviewHost: NSObject, FlutterPlatformViewFactory {
  private let events: FlutterMethodChannel
  private let views = NSMapTable<NSNumber, WKWebView>.strongToWeakObjects()

  init(messenger: FlutterBinaryMessenger) {
    events = FlutterMethodChannel(name: "dontsapp/html-preview-events", binaryMessenger: messenger)
    super.init()
    events.setMethodCallHandler { [weak self] call, result in
      guard call.method == "setAppearance" else { result(FlutterMethodNotImplemented); return }
      if let args = call.arguments as? [String: Any], let id = args["viewId"] as? Int64,
         let dark = args["dark"] as? Bool {
        self?.setAppearance(dark: dark, viewId: id)
      }
      result(nil)
    }
  }

  func setAppearance(dark: Bool, viewId: Int64) {
    views.object(forKey: NSNumber(value: viewId))?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let payload = args as? [String: Any]
    guard let html = payload?["html"] as? String,
          html.utf8.count <= 6 * 1024 * 1024 else {
      DispatchQueue.main.async { [events] in
        events.invokeMethod("status", arguments: ["viewId": viewId, "status": "error", "externalOriginCount": 0])
      }
      return NSTextField(labelWithString: "HTML 预览不可用。")
    }
    // External resources require the current API origin to be explicitly excluded.
    // Missing or malformed configuration falls back to an offline preview.
    let origins = (payload?["excludedOrigins"] as? [String]) ?? []
    let validOrigins = origins.count <= 16 && origins.allSatisfy { origin in
      guard let parts = URLComponents(string: origin),
        ["http", "https"].contains(parts.scheme?.lowercased() ?? ""),
        parts.host != nil, parts.user == nil, parts.password == nil,
        parts.query == nil, parts.fragment == nil, parts.path.isEmpty || parts.path == "/"
      else { return false }
      return origin.utf8.count <= 2048
    }
    let externalResources = (payload?["externalResources"] as? Bool == true)
      && !origins.isEmpty && validOrigins
    let asset = FlutterDartProject.lookupKey(forAsset: "assets/editor/html-preview.html")
    let entry = Bundle.main.bundleURL.appendingPathComponent(asset)
    guard FileManager.default.fileExists(atPath: entry.path) else {
      DispatchQueue.main.async { [events] in
        events.invokeMethod("status", arguments: ["viewId": viewId, "status": "error", "externalOriginCount": 0])
      }
      return NSTextField(labelWithString: "HTML 预览资源缺失，请重新安装应用。")
    }
    let autoHeight = payload?["autoHeight"] as? Bool == true
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    if autoHeight {
      let heightReceiver = HtmlPreviewHeightReceiver(entry: entry) { [events] height in
        DispatchQueue.main.async {
          events.invokeMethod("height", arguments: ["viewId": viewId, "height": height])
        }
      }
      config.userContentController.add(heightReceiver, name: OfflineHtmlView.heightMessageName)
    }
    let view = OfflineHtmlView(configuration: config, entry: entry, html: html,
      externalResources: externalResources, excludedOrigins: validOrigins ? origins : [],
      autoHeight: autoHeight) { [events] status, count in
        events.invokeMethod("status", arguments: ["viewId": viewId, "status": status, "externalOriginCount": count])
      }
    if autoHeight {
      view.setValue(false, forKey: "drawsBackground")
    }
    // AppKit hosts the WKWebView above Flutter's painted surface. Clip
    // the native layer too so a light page respects the inner frame in dark mode.
    if let radius = (payload?["cornerRadius"] as? NSNumber)?.doubleValue,
       radius.isFinite, radius > 0 {
      view.wantsLayer = true
      view.layer?.cornerRadius = CGFloat(radius)
      view.layer?.masksToBounds = true
    }
    views.setObject(view, forKey: NSNumber(value: viewId))
    setAppearance(dark: payload?["dark"] as? Bool == true, viewId: viewId)
    view.loadFileURL(entry, allowingReadAccessTo: entry.deletingLastPathComponent())
    return view
  }
}

private final class HtmlPreviewHeightReceiver: NSObject, WKScriptMessageHandler {
  private let trustedEntry: URL
  private let onHeight: (Int) -> Void
  private var lastHeight: Int?

  init(entry: URL, onHeight: @escaping (Int) -> Void) {
    trustedEntry = entry.resolvingSymlinksInPath().standardizedFileURL
    self.onHeight = onHeight
  }

  func userContentController(
    _ userContentController: WKUserContentController,
    didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame,
          let url = message.frameInfo.request.url, url.isFileURL,
          url.resolvingSymlinksInPath().standardizedFileURL == trustedEntry,
          let body = message.body as? [String: Any],
          let rawNumber = body["height"] as? NSNumber,
          CFGetTypeID(rawNumber) != CFBooleanGetTypeID() else {
      return
    }
    let raw = rawNumber.doubleValue
    guard raw.isFinite, raw > 0 else { return }
    let clamped = min(2400, max(80, Int(ceil(raw))))
    if let lastHeight, abs(clamped - lastHeight) <= 2 { return }
    lastHeight = clamped
    onHeight(clamped)
  }
}

private final class OfflineHtmlView: WorkspaceWebView, WKNavigationDelegate {
  static let heightMessageName = "dontsappHtmlPreviewHeight"

  private let entry: URL
  private let html: String
  private let externalResources: Bool
  private let excludedOrigins: [String]
  private let autoHeight: Bool
  private var initialized = false
  private let onStatus: (String, Int) -> Void

  init(configuration: WKWebViewConfiguration, entry: URL, html: String,
       externalResources: Bool, excludedOrigins: [String], autoHeight: Bool,
       onStatus: @escaping (String, Int) -> Void) {
    self.entry = entry.resolvingSymlinksInPath().standardizedFileURL
    self.html = html
    self.externalResources = externalResources
    self.excludedOrigins = excludedOrigins
    self.autoHeight = autoHeight
    self.onStatus = onStatus
    super.init(frame: .zero, configuration: configuration)
    navigationDelegate = self
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { return nil }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard !initialized, let url = webView.url, url.isFileURL,
      url.resolvingSymlinksInPath().standardizedFileURL == entry else { return }
    initialized = true
    let script = autoHeight
      ? """
        document.documentElement.style.overscrollBehavior = 'contain';
        return await window.dontsappHtmlPreviewOpen(source, externalResources, excludedOrigins, {
          autoHeight: true,
          onHeight: function(h) {
            window.webkit?.messageHandlers?.dontsappHtmlPreviewHeight?.postMessage({ height: h });
          }
        });
        """
      : "return await window.dontsappHtmlPreviewOpen(source, externalResources, excludedOrigins);"
    webView.callAsyncJavaScript(
      script,
      arguments: ["source": html, "externalResources": externalResources, "excludedOrigins": excludedOrigins],
      in: nil, in: .page
    ) { [weak self] result in
      if case .success(let value) = result, let report = value as? [String: Any],
         let status = report["status"] as? String, ["ready", "blocked", "error", "timeout"].contains(status),
         let count = report["externalOriginCount"] as? Int, count >= 0 {
        self?.onStatus(status, count)
      } else {
        self?.onStatus("error", 0)
      }
    }
  }

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = navigationAction.request.url, let frame = navigationAction.targetFrame else {
      decisionHandler(.cancel)
      return
    }
    if frame.isMainFrame {
      let allowed = !initialized && url.isFileURL
        && url.resolvingSymlinksInPath().standardizedFileURL == entry
      decisionHandler(allowed ? .allow : .cancel)
      return
    }
    decisionHandler(url.absoluteString == "about:srcdoc" || url.absoluteString == "about:blank" ? .allow : .cancel)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    onStatus("error", 0)
  }
}

/// Renders an SVG attachment as an image resource in an offline document.
final class SvgPreviewHost: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let payload = args as? [String: Any]
    let data = (payload?["bytes"] as? FlutterStandardTypedData)?.data
    let backdrop = payload?["backdrop"] as? Int ?? 0xffffff
    let channel = FlutterMethodChannel(name: "dontsapp/svg-preview/\(viewId)", binaryMessenger: messenger)
    return OfflineSvgView(data: data, backdrop: backdrop, channel: channel)
  }
}

private final class OfflineSvgView: WorkspaceWebView, WKNavigationDelegate {
  private let channel: FlutterMethodChannel
  private let world = WKContentWorld.world(name: "DontsAppSvgPreview")
  private var source: String?
  private var documentAdmitted = false
  private var decoded: Bool?
  private var pending: FlutterResult?

  init(data: Data?, backdrop: Int, channel: FlutterMethodChannel) {
    self.channel = channel
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.defaultWebpagePreferences.allowsContentJavaScript = false
    super.init(frame: .zero, configuration: config)
    allowsMagnification = true
    navigationDelegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(false)
        return
      }
      self.receive(call, result: result)
    }

    guard let data, !data.isEmpty, data.count <= 6 * 1024 * 1024 else {
      finish(false)
      return
    }
    source = "data:image/svg+xml;base64," + data.base64EncodedString()
    let background = Self.cssColor(backdrop)
    loadHTMLString("""
      <!doctype html>
      <meta charset="utf-8">
      <meta name="viewport" content="width=device-width, initial-scale=1">
      <meta http-equiv="Content-Security-Policy"
        content="default-src 'none'; img-src data:; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'">
      <style>
      html, body { height: 100%; margin: 0; }
      body { display: grid; place-items: center; background: \(background); }
      img { display: block; max-width: 100%; max-height: 100vh; width: auto; height: auto; }
      </style>
      <img alt="" draggable="false">
      """, baseURL: nil)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { return nil }

  deinit {
    pending?(false)
    channel.setMethodCallHandler(nil)
  }

  private static func cssColor(_ value: Int) -> String {
    String(format: "#%06x", value & 0xffffff)
  }

  private func receive(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "waitForImage":
      if let decoded {
        result(decoded)
      } else if pending == nil {
        pending = result
      } else {
        result(false)
      }
    case "backdrop":
      guard decoded == true, let rgb = call.arguments as? Int else {
        result(FlutterError(code: "invalid_preview", message: nil, details: nil))
        return
      }
      callAsyncJavaScript("document.body.style.backgroundColor = color;",
        arguments: ["color": Self.cssColor(rgb)], in: nil, in: world) { outcome in
          if case .failure = outcome {
            result(FlutterError(code: "invalid_preview", message: nil, details: nil))
          } else {
            result(nil)
          }
        }
    case "zoom":
      guard decoded == true, let action = call.arguments as? String else {
        result(FlutterError(code: "invalid_preview", message: nil, details: nil))
        return
      }
      let level: CGFloat
      switch action {
      case "larger": level = min(6, magnification * 1.25)
      case "smaller": level = max(0.5, magnification * 0.8)
      case "fit": level = 1
      default:
        result(FlutterMethodNotImplemented)
        return
      }
      setMagnification(level, centeredAt: NSPoint(x: bounds.midX, y: bounds.midY))
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func finish(_ success: Bool) {
    guard decoded == nil else { return }
    decoded = success
    source = nil
    let waiting = pending
    pending = nil
    waiting?(success)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard webView.url?.absoluteString == "about:blank", let source else {
      finish(false)
      return
    }
    callAsyncJavaScript("""
      const image = document.querySelector('img');
      image.src = source;
      await image.decode();
      return image.naturalWidth > 0 && image.naturalHeight > 0;
      """, arguments: ["source": source], in: nil, in: world) { [weak self] outcome in
        if case .success(let value) = outcome, value as? Bool == true {
          self?.finish(true)
        } else {
          self?.finish(false)
        }
      }
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    finish(false)
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    finish(false)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    finish(false)
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    let initialDocument = !documentAdmitted && action.targetFrame?.isMainFrame == true
      && action.request.url?.absoluteString == "about:blank"
    if initialDocument { documentAdmitted = true }
    decisionHandler(initialDocument ? .allow : .cancel)
  }
}
