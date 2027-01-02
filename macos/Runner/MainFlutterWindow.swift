import Cocoa
import FlutterMacOS
import WebKit

class MainFlutterWindow: NSWindow {
  // The current document stays readable while a replacement is indexed.
  private var scopedURLs: [URL] = []
  private var shortcuts: FlutterMethodChannel?
  private var canvasBackgroundColor = NSColor(
    srgbRed: 0x16 / 255.0,
    green: 0x16 / 255.0,
    blue: 0x1E / 255.0,
    alpha: 1.0
  )
  private var readerBackgroundColor = NSColor(
    srgbRed: 0x1D / 255.0,
    green: 0x1D / 255.0,
    blue: 0x26 / 255.0,
    alpha: 1.0
  )
  private var webViewSyncGeneration = 0

  deinit {
    for url in scopedURLs { url.stopAccessingSecurityScopedResource() }
  }

  private func nsColor(fromArgb argb: Int) -> NSColor {
    let alpha = CGFloat((argb >> 24) & 0xFF) / 255.0
    let red = CGFloat((argb >> 16) & 0xFF) / 255.0
    let green = CGFloat((argb >> 8) & 0xFF) / 255.0
    let blue = CGFloat(argb & 0xFF) / 255.0
    return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
  }

  @discardableResult
  private func applyWebViewAppearance(in root: NSView?) -> Bool {
    guard let root = root else { return false }
    var styled = false
    if let webView = root as? WKWebView {
      if webView.responds(to: Selector(("_setDrawsBackground:"))) {
        webView.setValue(false, forKey: "drawsBackground")
      }
      if #available(macOS 12.0, *) {
        webView.underPageBackgroundColor = readerBackgroundColor
      }
      webView.wantsLayer = true
      webView.layer?.backgroundColor = readerBackgroundColor.cgColor
      styled = true
    }
    for subview in root.subviews {
      if applyWebViewAppearance(in: subview) {
        styled = true
      }
    }
    return styled
  }

  private func scheduleWebViewAppearanceRetry(
    generation: Int,
    delays: [TimeInterval]
  ) {
    guard let delay = delays.first else { return }
    let remaining = Array(delays.dropFirst())
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self = self, self.webViewSyncGeneration == generation else { return }
      if !self.applyWebViewAppearance(in: self.contentViewController?.view) {
        self.scheduleWebViewAppearanceRetry(generation: generation, delays: remaining)
      }
    }
  }

  private func applyWindowAppearance(isDark: Bool, expectWebView: Bool = false) {
    appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
    backgroundColor = canvasBackgroundColor
    (contentViewController as? FlutterViewController)?.backgroundColor = canvasBackgroundColor
    webViewSyncGeneration += 1
    let styled = applyWebViewAppearance(in: contentViewController?.view)
    if expectWebView && !styled {
      scheduleWebViewAppearanceRetry(
        generation: webViewSyncGeneration,
        delays: [0.05, 0.15, 0.35]
      )
    }
  }

  private func handleTitleBarDoubleClick() {
    guard !styleMask.contains(.fullScreen) else { return }
    switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
    case "None":
      break
    case "Minimize":
      performMiniaturize(nil)
    default:
      performZoom(nil)
    }
  }

  // After a click in WKWebView, command keys no longer reach Flutter's Focus.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, let shortcuts = shortcuts {
      var view = firstResponder as? NSView
      while let current = view {
        if current is WKWebView {
          let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
          let modifiers = event.modifierFlags.intersection([.command, .control, .option])
          if event.keyCode == 53 || (modifiers == .command && ["f", "r", "[", "]", "\\", "=", "+", "-", "0"].contains(key)) {
            shortcuts.invokeMethod("key", arguments: event.keyCode == 53 ? "escape" : key)
            return
          }
          break
        }
        view = current.superview
      }
    }
    super.sendEvent(event)
  }

  override func awakeFromNib() {
    let controller = FlutterViewController()
    contentViewController = controller
    styleMask.insert(.fullSizeContentView)
    titleVisibility = .hidden
    titlebarAppearsTransparent = true
    isMovableByWindowBackground = true
    applyWindowAppearance(isDark: true)
    minSize = NSSize(width: 420, height: 560)
    if let visible = (screen ?? NSScreen.main)?.visibleFrame {
      let width = min(1240, visible.width)
      let height = min(820, visible.height)
      setFrame(NSRect(x: visible.midX - width / 2, y: visible.midY - height / 2,
                      width: width, height: height), display: true)
    }

    RegisterGeneratedPlugins(registry: controller)
    shortcuts = FlutterMethodChannel(name: "com.eggplant.markdown/shortcuts",
                                     binaryMessenger: controller.engine.binaryMessenger)
    let windowChannel = FlutterMethodChannel(name: "com.eggplant.markdown/window",
                                             binaryMessenger: controller.engine.binaryMessenger)
    windowChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "titleBarDoubleClick":
        self.handleTitleBarDoubleClick()
        result(nil)
      case "setAlwaysOnTop":
        let pinned = (call.arguments as? Bool) ?? false
        self.level = pinned ? .floating : .normal
        result(pinned)
      case "syncAppearance":
        if let args = call.arguments as? [String: Any] {
          let isDark = (args["isDark"] as? Bool) ?? true
          let expectWebView = (args["expectWebView"] as? Bool) ?? false
          if let canvasArgb = args["canvasColor"] as? Int {
            self.canvasBackgroundColor = self.nsColor(fromArgb: canvasArgb)
          }
          if let readerArgb = args["readerColor"] as? Int {
            self.readerBackgroundColor = self.nsColor(fromArgb: readerArgb)
          }
          self.applyWindowAppearance(isDark: isDark, expectWebView: expectWebView)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let storage = FlutterMethodChannel(name: "com.eggplant.markdown/storage",
                                       binaryMessenger: controller.engine.binaryMessenger)
    storage.setMethodCallHandler { [weak self] call, result in
      guard let self = self, let path = call.arguments as? String else {
        result(FlutterMethodNotImplemented)
        return
      }
      let key = "bookmark." + path
      let defaults = UserDefaults.standard
      func saveBookmark(_ url: URL) throws {
        let data = try url.bookmarkData(options: [.withSecurityScope, .securityScopeAllowOnlyReadAccess],
                                        includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(data, forKey: key)
      }
      do {
        switch call.method {
        case "revealInFileManager":
          let url = URL(fileURLWithPath: path)
          guard FileManager.default.fileExists(atPath: url.path) else {
            result(false)
            return
          }
          NSWorkspace.shared.activateFileViewerSelecting([url])
          result(true)
        case "bookmark":
          try saveBookmark(URL(fileURLWithPath: path))
          result(nil)
        case "resolveBookmark":
          guard let data = defaults.data(forKey: key) else {
            // INITIAL_PATH can still point inside the app container.
            result(nil)
            return
          }
          var stale = false
          let url = try URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                            relativeTo: nil, bookmarkDataIsStale: &stale)
          guard url.startAccessingSecurityScopedResource() else {
            throw CocoaError(.fileReadNoPermission)
          }
          self.scopedURLs.append(url)
          if stale { try? saveBookmark(url) }
          result(url.path)
        case "releaseBookmark":
          if let index = self.scopedURLs.firstIndex(where: { $0.path == path }) {
            self.scopedURLs.remove(at: index).stopAccessingSecurityScopedResource()
          }
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      } catch {
        result(FlutterError(code: "bookmark", message: error.localizedDescription, details: nil))
      }
    }
    super.awakeFromNib()
  }
}
