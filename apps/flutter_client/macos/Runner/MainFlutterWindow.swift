import Carbon
import Cocoa
import FlutterMacOS
import ImageIO
import WebKit

// Match DaTokens.canvas and readingSurface before Flutter and WebKit paint.
enum WorkspaceColors {
  private static func gray(_ component: Int) -> NSColor {
    let channel = CGFloat(component) / 255
    return NSColor(srgbRed: channel, green: channel, blue: channel, alpha: 1)
  }

  static let canvas = NSColor(name: nil) { appearance in
    let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    return gray(dark ? 0x0C : 0xFA)
  }

  static func readingSurface(dark: Bool) -> NSColor {
    gray(dark ? 0x13 : 0xFF)
  }
}

// AppKit severs the parent chain before viewWillMove(toWindow: nil).
// Remember just the enclosing Flutter view while the hierarchy is intact.
class WorkspaceWebView: WKWebView {
  private weak var flutterParent: NSView?

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    flutterParent = (window as? MainFlutterWindow)?.enclosingFlutterView(of: self)
  }

  override func viewWillMove(toWindow newWindow: NSWindow?) {
    if newWindow == nil, let workspace = window as? MainFlutterWindow, let flutterParent {
      workspace.webViewWillDetach(self, from: flutterParent)
    }
    super.viewWillMove(toWindow: newWindow)
  }
}

class MainFlutterWindow: NSWindow, NSWindowDelegate, NSDraggingDestination {
  static var lifecycle: FlutterMethodChannel?
  private weak var editorHost: EditorHost?
  private let mermaidRenderer = MermaidRenderer()
  private var quickCaptureHotKey: QuickCaptureHotKey?
  private var windowChannel: FlutterMethodChannel?
  private weak var desktopDropTarget: NSView?
  private weak var fullScreenWebFocus: WKWebView?
  private weak var paletteEditor: WKWebView?

  private var focusedWebView: WKWebView? {
    var view = firstResponder as? NSView
    while let current = view {
      if let web = current as? WKWebView { return web }
      view = current.superview
    }
    return nil
  }

  fileprivate func enclosingFlutterView(of web: WKWebView) -> NSView? {
    contentViewController?.view.subviews.first { $0 !== web && web.isDescendant(of: $0) }
  }

  private func isEnclosingFlutterView(_ responder: NSResponder?, of web: WKWebView) -> Bool {
    guard let responder else { return false }
    return enclosingFlutterView(of: web) === responder
  }

  // Flutter can request focus for the enclosing view twice, including after
  // windowDidEnter/ExitFullScreen. Keep WebKit's actual selection and IME
  // session intact. Never restore focus over a subsequent user action.
  override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
    if let web = fullScreenWebFocus, isKeyWindow, attachedSheet == nil,
       web.window === self, !web.isHiddenOrHasHiddenAncestor, focusedWebView === web,
       isEnclosingFlutterView(responder, of: web) {
      return false
    }
    let changed = super.makeFirstResponder(responder)
    if changed, fullScreenWebFocus != nil, focusedWebView !== fullScreenWebFocus {
      fullScreenWebFocus = nil
    }
    return changed
  }

  // AppKit falls back to the window when a focused platform view is removed.
  // Keyboard navigation (e.g. ⌘, from the editor) has no click to focus Flutter.
  // Wait for removal so a normal blur or a replacement responder always wins.
  fileprivate func webViewWillDetach(_ web: WKWebView, from flutter: NSView) {
    guard isKeyWindow, attachedSheet == nil, focusedWebView === web else { return }
    DispatchQueue.main.async { [weak self, weak web, weak flutter] in
      guard let self, self.isKeyWindow, self.attachedSheet == nil,
            self.firstResponder === self, web?.window == nil,
            let flutter, flutter.window === self, flutter.superview === self.contentViewController?.view,
            !flutter.isHiddenOrHasHiddenAncestor else { return }
      _ = self.makeFirstResponder(flutter)
    }
  }

  override func sendEvent(_ event: NSEvent) {
    if fullScreenWebFocus != nil {
      switch event.type {
      case .keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown:
        fullScreenWebFocus = nil
      default: break
      }
    }
    super.sendEvent(event)
  }

  func windowDidResignKey(_ notification: Notification) {
    fullScreenWebFocus = nil
    if let web = paletteEditor {
      paletteEditor = nil
      editorHost?.paletteFocus("discard", in: web) { _ in }
    }
  }

  private func paletteFocus(_ command: String?, result: @escaping FlutterResult) {
    guard let editorHost else { result(false); return }
    if command == "capture" {
      guard isKeyWindow, attachedSheet == nil, let web = focusedWebView,
            !web.isHiddenOrHasHiddenAncestor else { result(false); return }
      paletteEditor = web
      editorHost.paletteFocus("capture", in: web) { [weak self, weak web] saved in
        guard let self, let web, self.paletteEditor === web else { result(false); return }
        if !saved { self.paletteEditor = nil }
        result(saved)
      }
      return
    }

    guard let web = paletteEditor else { result(false); return }
    paletteEditor = nil
    // Never move focus out of a different field, window, sheet or editor.
    let restore = command == "restore" && isKeyWindow && attachedSheet == nil
      && web.window === self && !web.isHiddenOrHasHiddenAncestor
      && (focusedWebView === web || isEnclosingFlutterView(firstResponder, of: web))
      && makeFirstResponder(web)
    editorHost.paletteFocus(restore ? "restore" : "discard", in: web) { result($0) }
  }

  // Keep an embedded editor's selection in WebKit. An inactive window must
  // never forward a menu command to a Flutter field behind a sheet.
  private func performEdit(_ command: String?) -> Bool {
    guard isKeyWindow, attachedSheet == nil else { return true }
    let original = firstResponder
    guard let web = focusedWebView else { return false }
    let selector: Selector
    switch command {
    case "selectAll": selector = #selector(NSText.selectAll(_:))
    case "cut": selector = #selector(NSText.cut(_:))
    case "copy": selector = #selector(NSText.copy(_:))
    case "paste": selector = #selector(NSText.paste(_:))
    case "undo": selector = Selector(("undo:"))
    case "redo": selector = Selector(("redo:"))
    default: return true
    }
    if let editorHost, let command, command == "undo" || command == "redo" {
      editorHost.performHistory(in: web, command: command) { [weak self, weak original] in
        guard let self, let original, self.isKeyWindow, self.attachedSheet == nil,
              self.firstResponder === original else { return }
        NSApp.sendAction(selector, to: nil, from: self)
      }
    } else {
      NSApp.sendAction(selector, to: nil, from: self)
    }
    return true
  }

  override func awakeFromNib() {
    styleMask.insert(.fullSizeContentView)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    titlebarSeparatorStyle = .none
    isMovableByWindowBackground = false
    let paperColor = WorkspaceColors.canvas
    backgroundColor = paperColor

    let flutterViewController = FlutterViewController()
    flutterViewController.backgroundColor = paperColor
    let windowFrame = frame
    contentViewController = flutterViewController
    setFrame(windowFrame, display: true)
    minSize = NSSize(width: 820, height: 540)
    if !setFrameUsingName("DontsAppWorkspace") {
      let visible = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1280, height: 840)
      setContentSize(NSSize(width: min(1240, visible.width), height: min(820, visible.height)))
      center()
    }
    setFrameAutosaveName("DontsAppWorkspace")

    RegisterGeneratedPlugins(registry: flutterViewController)
    installNonBlockingDropTargetProxy(in: flutterViewController.view)
    let registrar = flutterViewController.registrar(forPlugin: "DontsAppEditor")
    let host = EditorHost(messenger: registrar.messenger)
    editorHost = host
    registrar.register(host, withId: "dontsapp/editor")
    registrar.register(HtmlPreviewHost(messenger: registrar.messenger), withId: "dontsapp/html-preview")
    registrar.register(SvgPreviewHost(messenger: registrar.messenger), withId: "dontsapp/svg-preview")
    registrar.register(BlogPreviewHost(messenger: registrar.messenger), withId: "dontsapp/blog-preview")
    registrar.register(DrawioHost(messenger: registrar.messenger), withId: "dontsapp/drawio")
    mermaidRenderer.register(messenger: registrar.messenger)
    FlutterMethodChannel(name: "dontsapp/device_time", binaryMessenger: registrar.messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "timeZone": result(TimeZone.current.identifier)
        default: result(FlutterMethodNotImplemented)
        }
      }
    FlutterMethodChannel(name: "dontsapp/image_decode", binaryMessenger: registrar.messenger)
      .setMethodCallHandler { call, result in
        switch call.method {
        case "decodeToPng":
          guard let typed = call.arguments as? FlutterStandardTypedData else {
            result(nil)
            return
          }
          decodeImageToPng(typed.data, result: result)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    FlutterMethodChannel(name: "dontsapp/pasteboard", binaryMessenger: registrar.messenger)
      .setMethodCallHandler { [weak self] call, result in
        switch call.method {
        case "readImage": readPasteboardImage(result)
        case "readCoverFile": CoverImageInput.readClipboard(.general, window: self, result: result)
        case "readCoverFileAtPath":
          CoverImageInput.readPath(call.arguments as? String ?? "", window: self, result: result)
        default: result(FlutterMethodNotImplemented)
        }
      }
    let windowChannel = FlutterMethodChannel(
      name: "dontsapp/window",
      binaryMessenger: registrar.messenger
    )
    windowChannel.setMethodCallHandler { [weak self] call, result in
      guard let self else {
        result(nil)
        return
      }
      switch call.method {
      case "startDrag":
        result(nil)
        self.handleStartDrag()
      case "toggleZoom":
        self.handleToggleZoom()
        result(nil)
      case "paletteFocus":
        self.paletteFocus(call.arguments as? String, result: result)
      case "performEdit":
        result(self.performEdit(call.arguments as? String))
      case "setAppearance":
        switch call.arguments as? String {
        case "dark": self.appearance = NSAppearance(named: .darkAqua)
        case "light": self.appearance = NSAppearance(named: .aqua)
        default: self.appearance = nil
        }
        result(nil)
      case "isFullScreen":
        result(self.styleMask.contains(.fullScreen))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.windowChannel = windowChannel
    Self.lifecycle = FlutterMethodChannel(
      name: "dontsapp/lifecycle",
      binaryMessenger: registrar.messenger
    )
    Self.lifecycle?.setMethodCallHandler { [weak self] call, result in
      if call.method == "checkForUpdates", let self, let app = NSApp.delegate as? AppDelegate {
        if let message = app.updater.checkForUpdates() {
          let alert = NSAlert()
          alert.messageText = "检查更新"
          alert.informativeText = message
          alert.addButton(withTitle: "好")
          alert.beginSheetModal(for: self)
        }
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }
    delegate = self
    #if !DEBUG
      quickCaptureHotKey = QuickCaptureHotKey { [weak self] in
        guard let self else { return }
        NSApp.activate()
        self.deminiaturize(nil)
        self.makeKeyAndOrderFront(nil)
        Self.lifecycle?.invokeMethod("quickCapture", arguments: nil)
      }
    #endif
    super.awakeFromNib()
  }

  private func handleStartDrag() {
    guard !styleMask.contains(.fullScreen) else { return }
    guard let event = currentEvent ?? NSApp.currentEvent else { return }
    guard event.type == .leftMouseDown || event.type == .leftMouseDragged else { return }
    guard (NSEvent.pressedMouseButtons & 1) != 0 else { return }
    performDrag(with: event)
  }

  private func handleToggleZoom() {
    guard !styleMask.contains(.fullScreen) else { return }
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "Minimize":
      performMiniaturize(nil)
    case "None":
      break
    default:
      performZoom(nil)
    }
  }

  func windowWillEnterFullScreen(_ notification: Notification) {
    fullScreenWebFocus = focusedWebView
    windowChannel?.invokeMethod("fullScreenChanged", arguments: true)
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    windowChannel?.invokeMethod("fullScreenChanged", arguments: true)
  }

  func windowWillExitFullScreen(_ notification: Notification) {
    fullScreenWebFocus = focusedWebView
    windowChannel?.invokeMethod("fullScreenChanged", arguments: false)
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    windowChannel?.invokeMethod("fullScreenChanged", arguments: false)
  }

  func windowDidFailToEnterFullScreen(_ window: NSWindow) {
    fullScreenWebFocus = nil
    windowChannel?.invokeMethod("fullScreenChanged", arguments: false)
  }

  func windowDidFailToExitFullScreen(_ window: NSWindow) {
    fullScreenWebFocus = nil
    windowChannel?.invokeMethod("fullScreenChanged", arguments: true)
  }

  /// desktop_drop 0.8.4 adds a full-window DropTarget NSView on top of
  /// FlutterView without overriding hitTest(_:), blocking clicks and scroll
  /// events from reaching embedded AppKitView / WKWebView hosts. Hide the
  /// overlay view from normal hit-testing and proxy NSDraggingDestination on
  /// the window itself so Flutter drop targets continue receiving OS file drops.
  private func installNonBlockingDropTargetProxy(in rootView: NSView) {
    guard let dropTarget = rootView.subviews.first(where: {
      String(describing: type(of: $0)) == "DropTarget"
    }) else {
      return
    }
    let draggedTypes = dropTarget.registeredDraggedTypes
    dropTarget.isHidden = true
    desktopDropTarget = dropTarget
    if !draggedTypes.isEmpty {
      registerForDraggedTypes(draggedTypes)
    }
  }

  private func syncDropTargetFrame() {
    if let dropTarget = desktopDropTarget, let bounds = contentView?.bounds {
      dropTarget.frame = bounds
    }
  }

  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    syncDropTargetFrame()
    return desktopDropTarget?.draggingEntered(sender) ?? []
  }

  func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    syncDropTargetFrame()
    return desktopDropTarget?.draggingUpdated(sender) ?? []
  }

  func draggingExited(_ sender: NSDraggingInfo?) {
    desktopDropTarget?.draggingExited(sender)
  }

  func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
    syncDropTargetFrame()
    return desktopDropTarget?.prepareForDragOperation(sender) ?? false
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    syncDropTargetFrame()
    return desktopDropTarget?.performDragOperation(sender) ?? false
  }

  func concludeDragOperation(_ sender: NSDraggingInfo?) {
    desktopDropTarget?.concludeDragOperation(sender)
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    NSApp.terminate(nil)
    return false
  }
}

func readPasteboardImage(_ result: FlutterResult, pasteboard: NSPasteboard = .general) {
  let limit = 6 * 1024 * 1024
  let tooLarge = FlutterError(code: "clipboard_image_too_large", message: "截图超过 6 MiB 上传限制。", details: nil)
  var image = pasteboard.data(forType: .png)
  if image == nil, let tiff = pasteboard.data(forType: .tiff) {
    // Reject oversized representations before decoding the bitmap on the UI thread.
    guard tiff.count <= 64 * 1024 * 1024,
      let source = CGImageSourceCreateWithData(tiff as CFData, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Double,
      let height = properties[kCGImagePropertyPixelHeight] as? Double,
      width * height <= 24_000_000
    else {
      result(tooLarge)
      return
    }
    image = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
  }
  guard let image else {
    result(nil)
    return
  }
  result(image.count <= limit ? FlutterStandardTypedData(bytes: image) : tooLarge)
}

private func decodeImageToPng(_ raw: Data, result: @escaping FlutterResult) {
  let maxInputBytes = 24 * 1024 * 1024
  let maxPixels = 24_000_000.0
  guard !raw.isEmpty, raw.count <= maxInputBytes else {
    result(nil)
    return
  }
  DispatchQueue.global(qos: .userInitiated).async {
    guard
      let source = CGImageSourceCreateWithData(raw as CFData, nil),
      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
      let width = properties[kCGImagePropertyPixelWidth] as? Double,
      let height = properties[kCGImagePropertyPixelHeight] as? Double,
      width > 0, height > 0, width * height <= maxPixels,
      let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil),
      let pngData = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
    else {
      DispatchQueue.main.async { result(nil) }
      return
    }
    DispatchQueue.main.async {
      result(FlutterStandardTypedData(bytes: pngData))
    }
  }
}

private final class QuickCaptureHotKey {
  private var key: EventHotKeyRef?
  private var handler: EventHandlerRef?
  private let activate: () -> Void

  init?(activate: @escaping () -> Void) {
    self.activate = activate
    var specification = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    let target = GetApplicationEventTarget()
    let installed = InstallEventHandler(
      target,
      { _, _, context in
        guard let context else { return OSStatus(eventNotHandledErr) }
        let shortcut = Unmanaged<QuickCaptureHotKey>.fromOpaque(context).takeUnretainedValue()
        shortcut.activate()
        return noErr
      },
      1,
      &specification,
      Unmanaged.passUnretained(self).toOpaque(),
      &handler
    )
    guard installed == noErr else { return nil }
    let id = EventHotKeyID(signature: 0x444B4342, id: 1)
    guard RegisterEventHotKey(
      UInt32(kVK_Space), UInt32(cmdKey | shiftKey), id, target, 0, &key
    ) == noErr else { return nil }
  }

  deinit {
    if let key { UnregisterEventHotKey(key) }
    if let handler { RemoveEventHandler(handler) }
  }
}
