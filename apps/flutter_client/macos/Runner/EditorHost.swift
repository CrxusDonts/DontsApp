import AppKit
import FlutterMacOS
import WebKit

final class EditorHost: NSObject, FlutterPlatformViewFactory, EditorPlatformApi {
  private let webViews = NSMapTable<NSNumber, WKWebView>(keyOptions: .strongMemory, valueOptions: .weakMemory)
  private let containers = NSMapTable<NSNumber, EditorContainerView>(keyOptions: .strongMemory, valueOptions: .weakMemory)
  private let flutter: EditorFlutterApi
  private let entry: URL?

  init(messenger: FlutterBinaryMessenger) {
    flutter = EditorFlutterApi(binaryMessenger: messenger)
    let asset = FlutterDartProject.lookupKey(forAsset: "assets/editor/index.html")
    entry = Bundle.main.bundleURL.appendingPathComponent(asset)
    super.init()
    EditorPlatformApiSetup.setUp(binaryMessenger: messenger, api: self)
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    guard let entry, FileManager.default.fileExists(atPath: entry.path) else {
      return NSTextField(labelWithString: "编辑器资源缺失，请重新安装应用。")
    }

    let themeArg = (args as? [String: Any])?["theme"] as? String
    let isDark = switch themeArg {
    case "dark": true
    case "light": false
    default: NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    let container = EditorContainerView(dark: isDark)
    let receiver = EditorMessageReceiver(
      entry: entry,
      receive: { [weak self] json in
        self?.flutter.receive(viewId: viewId, json: json) { _ in }
      },
      reveal: { [weak container] in
        container?.reveal()
      }
    )
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
    configuration.userContentController.addUserScript(WKUserScript(
      source: "document.documentElement.dataset.theme = '\(isDark ? "dark" : "light")';",
      injectionTime: .atDocumentStart,
      forMainFrameOnly: true
    ))
    configuration.userContentController.add(receiver, name: "editor")
    let view = WorkspaceWebView(frame: .zero, configuration: configuration)
    view.setValue(false, forKey: "drawsBackground")
    view.underPageBackgroundColor = WorkspaceColors.readingSurface(dark: isDark)
    view.wantsLayer = true
    view.layer?.backgroundColor = NSColor.clear.cgColor
    view.alphaValue = 0
    view.navigationDelegate = receiver
    container.attach(webView: view)
    webViews.setObject(view, forKey: NSNumber(value: viewId))
    containers.setObject(container, forKey: NSNumber(value: viewId))
    view.loadFileURL(entry, allowingReadAccessTo: entry.deletingLastPathComponent())
    return container
  }

  func send(viewId: Int64, json: String) throws {
    guard let view = webViews.object(forKey: NSNumber(value: viewId)) else {
      throw PigeonError(code: "editor_unavailable", message: nil, details: nil)
    }
    if json.contains("\"appearance\""),
       let data = json.data(using: .utf8),
       let payload = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       payload["type"] as? String == "appearance",
       let theme = payload["theme"] as? String {
      containers.object(forKey: NSNumber(value: viewId))?.updateTheme(dark: theme == "dark")
    }
    view.callAsyncJavaScript(
      "window.dontsappReceive?.(JSON.parse(payload));",
      arguments: ["payload": json],
      in: nil,
      in: .page,
      completionHandler: nil
    )
  }

  private func isTrusted(_ url: URL?) -> Bool {
    guard let entry, let url, url.isFileURL else { return false }
    return url.resolvingSymlinksInPath().standardizedFileURL
      == entry.resolvingSymlinksInPath().standardizedFileURL
  }

  // Keep the selection in the bundled page. A preview never receives
  // editor commands, even when it happens to have keyboard focus.
  func paletteFocus(_ action: String, in view: WKWebView, completion: @escaping (Bool) -> Void) {
    guard isTrusted(view.url), view.navigationDelegate is EditorMessageReceiver else {
      completion(false)
      return
    }
    view.callAsyncJavaScript(
      """
      return !document.dispatchEvent(new CustomEvent('dontsapp-palette-focus', {
        cancelable: true, detail: action
      }));
      """,
      arguments: ["action": action], in: nil, in: .page
    ) { result in
      completion((try? result.get()) as? Bool == true)
    }
  }

  // The document and diagram tools use ProseMirror history. Only the
  // bundled editor can claim a menu action. Form fields and previews
  // keep the native responder chain.
  func performHistory(
    in view: WKWebView, command: String, fallback: @escaping () -> Void
  ) {
    guard isTrusted(view.url), view.navigationDelegate is EditorMessageReceiver,
          command == "undo" || command == "redo" else {
      fallback()
      return
    }
    view.callAsyncJavaScript(
      """
      const event = new CustomEvent('dontsapp-history', {
        bubbles: true, cancelable: true, detail: command
      });
      return document.activeElement?.dispatchEvent(event) === false;
      """,
      arguments: ["command": command], in: nil, in: .page
    ) { result in
      if (try? result.get()) as? Bool != true { fallback() }
    }
  }

  func focusEditor(
    viewId: Int64, session: String, target: EditorFocusTarget,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    guard let view = webViews.object(forKey: NSNumber(value: viewId)),
          isTrusted(view.url),
          let window = view.window, window.makeFirstResponder(view) else {
      completion(.success(false))
      return
    }

    let command = switch target {
    case .title: "focusTitle"
    case .body: "focusBody"
    case .findReplace: "openFindReplace"
    }
    view.callAsyncJavaScript(
      "return window.dontsappReceive?.({ version: 1, type: command, session: editorSession }) === true;",
      arguments: ["command": command, "editorSession": session],
      in: nil,
      in: .page
    ) { [weak view, weak window] result in
      let accepted = (try? result.get()) as? Bool == true
      guard accepted, let view, let window, view.window === window,
            let responder = window.firstResponder as? NSView else {
        completion(.success(false))
        return
      }
      completion(.success(responder === view || responder.isDescendant(of: view)))
    }
  }

  func setTitle(
    viewId: Int64, session: String, title: String,
    completion: @escaping (Result<Bool, Error>) -> Void
  ) {
    guard let view = webViews.object(forKey: NSNumber(value: viewId)),
          isTrusted(view.url) else {
      completion(.success(false))
      return
    }

    view.callAsyncJavaScript(
      "return window.dontsappReceive?.({ version: 1, type: 'setTitle', session: editorSession, title: nextTitle }) === true;",
      arguments: ["editorSession": session, "nextTitle": title],
      in: nil,
      in: .page
    ) { result in
      completion(.success((try? result.get()) as? Bool == true))
    }
  }
}

private final class EditorContainerView: NSView {
  private weak var webView: WKWebView?
  private var revealed = false

  init(dark: Bool) {
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = WorkspaceColors.readingSurface(dark: dark).cgColor
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { return nil }

  func attach(webView: WKWebView) {
    self.webView = webView
    webView.translatesAutoresizingMaskIntoConstraints = true
    webView.frame = bounds
    webView.autoresizingMask = [.width, .height]
    addSubview(webView)
  }

  func updateTheme(dark: Bool) {
    let apply = {
      let color = WorkspaceColors.readingSurface(dark: dark)
      self.layer?.backgroundColor = color.cgColor
      self.webView?.underPageBackgroundColor = color
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }

  func reveal() {
    let apply = {
      guard !self.revealed else { return }
      self.revealed = true
      self.webView?.alphaValue = 1
    }
    if Thread.isMainThread {
      apply()
    } else {
      DispatchQueue.main.async(execute: apply)
    }
  }
}

private final class EditorMessageReceiver: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
  private let trustedEntry: URL
  private let receive: (String) -> Void
  private let reveal: () -> Void

  init(entry: URL, receive: @escaping (String) -> Void, reveal: @escaping () -> Void) {
    trustedEntry = entry.resolvingSymlinksInPath().standardizedFileURL
    self.receive = receive
    self.reveal = reveal
  }

  private func isTrusted(_ url: URL?) -> Bool {
    guard let url, url.isFileURL else { return false }
    return url.resolvingSymlinksInPath().standardizedFileURL == trustedEntry
  }

  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame, isTrusted(message.frameInfo.request.url),
          let json = message.body as? String, json.utf8.count <= 9 * 1024 * 1024
    else { return }
    receive(json)
    if let data = json.data(using: .utf8),
       let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
       let type = object["type"] as? String,
       type == "opened" || type == "error" {
      reveal()
    }
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard isTrusted(webView.url) else { return }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [reveal] in
      reveal()
    }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    receive(#"{"version":1,"type":"error","reason":"renderer_crashed"}"#)
    reveal()
  }

  func webView(
    _ webView: WKWebView,
    decidePolicyFor navigationAction: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let frame = navigationAction.targetFrame, let url = navigationAction.request.url else {
      decisionHandler(.cancel)
      return
    }
    if frame.isMainFrame {
      decisionHandler(isTrusted(url) ? .allow : .cancel)
      return
    }
    let host = trustedEntry.deletingLastPathComponent().appendingPathComponent("html-runtime-host.html")
    let allowedHost = navigationAction.sourceFrame.isMainFrame && url.isFileURL &&
      url.resolvingSymlinksInPath().standardizedFileURL.path == host.path
    let allowed = allowedHost || url.absoluteString == "about:srcdoc" || url.absoluteString == "about:blank"
    decisionHandler(allowed ? .allow : .cancel)
  }
}

/// A separate nonpersistent canvas. The remote frame cannot use the editor bridge.
final class DrawioHost: NSObject, FlutterPlatformViewFactory {
  private let events: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    events = FlutterMethodChannel(name: "dontsapp/drawio-events", binaryMessenger: messenger)
    super.init()
  }

  func createArgsCodec() -> (FlutterMessageCodec & NSObjectProtocol)? {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withViewIdentifier viewId: Int64, arguments args: Any?) -> NSView {
    let source = (args as? [String: Any])?["source"] as? String
    let asset = FlutterDartProject.lookupKey(forAsset: "assets/editor/drawio.html")
    let entry = Bundle.main.bundleURL.appendingPathComponent(asset)
    guard (source?.utf8.count ?? 0) <= 2 * 1024 * 1024,
          FileManager.default.fileExists(atPath: entry.path)
    else { return NSTextField(labelWithString: "图表编辑器无法打开。") }
    let receiver = DrawioReceiver(entry: entry, source: source) { [weak self] raw in
      self?.events.invokeMethod("event", arguments: ["viewId": viewId, "json": raw])
    }
    let configuration = WKWebViewConfiguration()
    configuration.websiteDataStore = .nonPersistent()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
    configuration.userContentController.add(receiver, name: "drawio")
    let view = WorkspaceWebView(frame: .zero, configuration: configuration)
    view.navigationDelegate = receiver
    view.loadFileURL(entry, allowingReadAccessTo: entry.deletingLastPathComponent())
    return view
  }
}

private final class DrawioReceiver: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
  private let entry: URL
  private let source: String?
  private let onEvent: (String) -> Void

  init(entry: URL, source: String?, onEvent: @escaping (String) -> Void) {
    self.entry = entry.resolvingSymlinksInPath().standardizedFileURL
    self.source = source
    self.onEvent = onEvent
  }

  private func isWrapper(_ url: URL?) -> Bool {
    guard let url, url.isFileURL else { return false }
    return url.resolvingSymlinksInPath().standardizedFileURL == entry
  }

  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame, isWrapper(message.frameInfo.request.url),
          let raw = message.body as? String, raw.utf8.count <= 14 * 1024 * 1024
    else { return }
    onEvent(raw)
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    guard isWrapper(webView.url) else { return }
    webView.callAsyncJavaScript(
      "window.dontsappDrawioOpen(source);",
      arguments: ["source": source.map { $0 as Any } ?? NSNull()],
      in: nil,
      in: .page
    ) { [weak self] result in
      if case .failure = result {
        self?.onEvent(#"{"type":"error","message":"无法初始化图表编辑器。"}"#)
      }
    }
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    onEvent(#"{"type":"error","message":"图表编辑器进程意外退出。"}"#)
  }

  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let frame = action.targetFrame, let url = action.request.url else {
      decisionHandler(.cancel)
      return
    }
    if frame.isMainFrame {
      decisionHandler(isWrapper(url) ? .allow : .cancel)
      return
    }
    let allowed = url.scheme == "https" && url.host == "embed.diagrams.net"
      && (url.port == nil || url.port == 443) && url.user == nil && url.password == nil
    decisionHandler(allowed ? .allow : .cancel)
  }
}
