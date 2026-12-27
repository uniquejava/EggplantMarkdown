import Cocoa
import FlutterMacOS
import WebKit

class MainFlutterWindow: NSWindow {
  // The current document stays readable while a replacement is indexed.
  private var scopedURLs: [URL] = []
  private var shortcuts: FlutterMethodChannel?

  deinit {
    for url in scopedURLs { url.stopAccessingSecurityScopedResource() }
  }

  // After a click in WKWebView, command keys no longer reach Flutter's Focus.
  override func sendEvent(_ event: NSEvent) {
    if event.type == .keyDown, let shortcuts = shortcuts {
      var view = firstResponder as? NSView
      while let current = view {
        if current is WKWebView {
          let key = event.charactersIgnoringModifiers?.lowercased() ?? ""
          let modifiers = event.modifierFlags.intersection([.command, .control, .option])
          if event.keyCode == 53 || (modifiers == .command && ["f", "[", "]", "\\", "=", "+", "-", "0"].contains(key)) {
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
