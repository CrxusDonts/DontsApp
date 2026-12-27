import AppKit
import FlutterMacOS
import WebKit

/// The bundled reader runs in an isolated world. The document cannot run scripts,
/// navigate, or load resources other than its authorized preview media.
final class BlogPreviewHost: NSObject, FlutterPlatformViewFactory {
  private let events: FlutterMethodChannel
  private let world = WKContentWorld.world(name: "DontsAppBlogPreview")
  private lazy var shell = bundledAsset("index.html")
  private lazy var renderer = bundledAsset("preview.js")

  init(messenger: FlutterBinaryMessenger) {
    events = FlutterMethodChannel(name: "dontsapp/blog-preview-events", binaryMessenger: messenger)
    super.init()
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  private func bundledAsset(_ name: String) -> String? {
    let key = FlutterDartProject.lookupKey(forAsset: "assets/blog-preview/\(name)")
    return try? String(contentsOf: Bundle.main.bundleURL.appendingPathComponent(key), encoding: .utf8)
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    guard let payload = args as? [String: Any],
      let html = payload["html"] as? String, html.utf8.count <= 8 * 1024 * 1024,
      let content = payload["content"] as? [String: Any],
      let kind = content["kind"] as? String, ["post", "site"].contains(kind),
      let shell, let renderer, let head = shell.range(of: "<head>"),
      let rawMedia = payload["media"] as? [[String: Any]], rawMedia.count <= 100
    else {
      DispatchQueue.main.async { [events] in events.invokeMethod("failed", arguments: ["viewId": viewId]) }
      return NSTextField(labelWithString: "博客预览不可用。")
    }
    var media: [String: BlogPreviewSchemeHandler.Resource] = [:]
    var total = 0
    let allowedMime = Set(["image/png", "image/jpeg", "image/gif", "image/webp", "image/avif"])
    for item in rawMedia {
      guard let key = item["key"] as? String, let uuid = UUID(uuidString: key),
        let mime = item["mimeType"] as? String, allowedMime.contains(mime),
        let typed = item["bytes"] as? FlutterStandardTypedData,
        typed.data.count > 0, typed.data.count <= 20 * 1024 * 1024
      else {
        DispatchQueue.main.async { [events] in events.invokeMethod("failed", arguments: ["viewId": viewId]) }
        return NSTextField(labelWithString: "博客预览资源无效。")
      }
      total += typed.data.count
      let id = uuid.uuidString.lowercased()
      guard total <= 64 * 1024 * 1024, media[id] == nil else {
        DispatchQueue.main.async { [events] in events.invokeMethod("failed", arguments: ["viewId": viewId]) }
        return NSTextField(labelWithString: "博客预览资源超出限制。")
      }
      media[id] = BlogPreviewSchemeHandler.Resource(data: typed.data, mime: mime)
    }
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    config.preferences.javaScriptCanOpenWindowsAutomatically = false
    config.userContentController.addUserScript(WKUserScript(
      source: renderer, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world
    ))
    config.userContentController.addScriptMessageHandler(
      BlogPreviewClipboard(), contentWorld: world, name: "copyBlogPreviewCode"
    )
    let state = BlogPreviewLoadState(viewId: viewId, events: events)
    let artworks = payload["artworks"] as? [String: String] ?? [:]
    let resources = BlogPreviewSchemeHandler(media: media, artworks: artworks, state: state)
    config.setURLSchemeHandler(resources, forURLScheme: "dontsapp-blog-media")
    config.setURLSchemeHandler(resources, forURLScheme: "dontsapp-blog-artwork")
    let view = BlogPreviewWebView(configuration: config, state: state, world: world, artworkURLs: Set(artworks.keys),
      input: ["content": content, "html": html])
    let policy = """
      <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'none'; style-src 'unsafe-inline'; img-src dontsapp-blog-media: blob:; frame-src dontsapp-blog-artwork:; form-action 'none'; base-uri 'none'">
      <meta name="referrer" content="no-referrer">
      """
    var document = shell
    document.insert(contentsOf: policy, at: head.upperBound)
    view.loadHTMLString(document, baseURL: nil)
    return view
  }
}

final class BlogPreviewClipboard: NSObject, WKScriptMessageHandlerWithReply {
  private let pasteboard: NSPasteboard

  init(pasteboard: NSPasteboard = .general) {
    self.pasteboard = pasteboard
  }

  func userContentController(_ userContentController: WKUserContentController,
      didReceive message: WKScriptMessage, replyHandler: @escaping (Any?, String?) -> Void) {
    guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.absoluteString == "about:blank",
      let text = message.body as? String, text.utf8.count <= 8 * 1024 * 1024
    else { replyHandler(false, nil); return }
    pasteboard.clearContents()
    replyHandler(pasteboard.setString(text, forType: .string), nil)
  }
}

private final class BlogPreviewLoadState {
  let viewId: Int64
  let events: FlutterMethodChannel
  var failed = false
  init(viewId: Int64, events: FlutterMethodChannel) { self.viewId = viewId; self.events = events }
  func fail() {
    guard !failed else { return }
    failed = true
    events.invokeMethod("failed", arguments: ["viewId": viewId])
  }
}

private final class BlogPreviewSchemeHandler: NSObject, WKURLSchemeHandler {
  struct Resource { let data: Data; let mime: String }
  private let media: [String: Resource]
  private let artworks: [String: String]
  private let state: BlogPreviewLoadState
  init(media: [String: Resource], artworks: [String: String], state: BlogPreviewLoadState) {
    self.media = media
    self.artworks = artworks
    self.state = state
  }

  func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
    if let url = urlSchemeTask.request.url, url.scheme == "dontsapp-blog-artwork", let source = artworks[url.absoluteString] {
      let policy = "sandbox allow-scripts; default-src 'none'; script-src 'unsafe-inline' data:; style-src 'unsafe-inline' data:; "
        + "img-src data: blob:; font-src data: blob:; media-src data: blob:; base-uri 'none'; form-action 'none'"
      if let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: [
        "Content-Type": "text/html; charset=utf-8", "Content-Security-Policy": policy,
        "Referrer-Policy": "no-referrer", "Cache-Control": "no-store",
      ]) {
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(Data(source.utf8))
        urlSchemeTask.didFinish()
        return
      }
    }
    guard let url = urlSchemeTask.request.url, url.scheme == "dontsapp-blog-media",
      url.host == "preview", url.query == nil, url.fragment == nil,
      let uuid = UUID(uuidString: String(url.path.dropFirst())),
      let resource = media[uuid.uuidString.lowercased()]
    else {
      state.fail()
      urlSchemeTask.didFailWithError(NSError(domain: "DontsAppBlogPreview", code: 1))
      return
    }
    let response = URLResponse(url: url, mimeType: resource.mime, expectedContentLength: resource.data.count, textEncodingName: nil)
    urlSchemeTask.didReceive(response)
    urlSchemeTask.didReceive(resource.data)
    urlSchemeTask.didFinish()
  }
  func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {}
}

private final class BlogPreviewWebView: WorkspaceWebView, WKNavigationDelegate {
  private let state: BlogPreviewLoadState
  private let world: WKContentWorld
  private var input: [String: Any]?
  private let artworkURLs: Set<String>
  init(configuration: WKWebViewConfiguration, state: BlogPreviewLoadState,
       world: WKContentWorld, artworkURLs: Set<String>, input: [String: Any]) {
    self.state = state
    self.world = world
    self.input = input
    self.artworkURLs = artworkURLs
    super.init(frame: .zero, configuration: configuration)
    navigationDelegate = self
  }
  @available(*, unavailable) required init?(coder: NSCoder) { return nil }
  func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
    if let url = navigationAction.request.url, url.scheme == "dontsapp-blog-artwork",
      navigationAction.targetFrame?.isMainFrame == false, navigationAction.sourceFrame.isMainFrame,
      navigationAction.navigationType == .other, artworkURLs.contains(url.absoluteString) {
      decisionHandler(.allow)
      return
    }
    guard let url = navigationAction.request.url, navigationAction.targetFrame?.isMainFrame == true,
      input != nil, url.absoluteString == "about:blank", navigationAction.navigationType == .other
    else { decisionHandler(.cancel); return }
    decisionHandler(.allow)
  }
  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard let input, !state.failed else { return }
    self.input = nil
    callAsyncJavaScript(
      "return await globalThis.renderDontsAppBlogPreview(content, html);",
      arguments: input, in: nil, in: world
    ) { [state] result in
      guard !state.failed else { return }
      if (try? result.get()) as? Bool == true {
        state.events.invokeMethod("ready", arguments: ["viewId": state.viewId])
      } else {
        state.fail()
      }
    }
  }
  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    state.fail()
  }
  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
    state.fail()
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    state.fail()
  }
}
