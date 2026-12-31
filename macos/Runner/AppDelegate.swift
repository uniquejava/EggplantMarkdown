import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate, NSWindowDelegate, NSMenuDelegate {
  private var statusItem: NSStatusItem?
  private var isTerminating = false
  private var hideAfterExitingFullScreen = false

  override func applicationDidFinishLaunching(_ notification: Notification) {
    mainFlutterWindow?.isReleasedWhenClosed = false
    mainFlutterWindow?.delegate = self
    setupStatusItem()
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return false
  }

  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    isTerminating = true
    return .terminateNow
  }

  override func applicationShouldHandleReopen(
    _ sender: NSApplication, hasVisibleWindows flag: Bool
  ) -> Bool {
    if !flag || visibleMainWindow == nil {
      showMainWindow()
    }
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    if isTerminating { return true }
    hideMainWindow(sender)
    return false
  }

  private func finishHidingMainWindow(_ window: NSWindow) {
    window.orderOut(nil)
    NSApp.setActivationPolicy(.accessory)
  }

  private func hideMainWindow(_ window: NSWindow) {
    if window.styleMask.contains(.fullScreen) {
      hideAfterExitingFullScreen = true
      window.toggleFullScreen(nil)
    } else {
      finishHidingMainWindow(window)
    }
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    guard hideAfterExitingFullScreen else { return }
    hideAfterExitingFullScreen = false
    guard let window = (notification.object as? NSWindow) ?? mainFlutterWindow else { return }
    finishHidingMainWindow(window)
  }

  func windowDidFailToExitFullScreen(_ window: NSWindow) {
    hideAfterExitingFullScreen = false
  }

  private func showMainWindow() {
    hideAfterExitingFullScreen = false
    guard let window = mainFlutterWindow else { return }
    let restoredRegularPolicy = NSApp.activationPolicy() != .regular
    if restoredRegularPolicy {
      NSApp.setActivationPolicy(.regular)
    }
    NSApp.unhide(nil)
    if window.isMiniaturized {
      window.deminiaturize(nil)
    }
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    if restoredRegularPolicy {
      DispatchQueue.main.async { [weak self, weak window] in
        guard let self = self, let window = window,
              !self.hideAfterExitingFullScreen,
              NSApp.activationPolicy() == .regular,
              window.isVisible else { return }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
      }
    }
  }

  private var visibleMainWindow: NSWindow? {
    guard let window = mainFlutterWindow, window.isVisible, !window.isMiniaturized,
          !NSApp.isHidden else { return nil }
    return window
  }

  private func setupStatusItem() {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    statusItem = item
    item.button?.image = makeTrayIconImage()
    item.button?.toolTip = "EggplantMarkdown"

    let menu = NSMenu()
    menu.delegate = self
    menu.addItem(
      withTitle: "显示主窗口", action: #selector(toggleMainWindow(_:)), keyEquivalent: ""
    ).target = self
    menu.addItem(.separator())
    menu.addItem(
      withTitle: "退出 EggplantMarkdown", action: #selector(quitApplication(_:)), keyEquivalent: "q"
    ).target = self
    item.menu = menu
  }

  func menuWillOpen(_ menu: NSMenu) {
    menu.items.first?.title = visibleMainWindow == nil ? "显示主窗口" : "隐藏主窗口"
  }

  @objc private func toggleMainWindow(_ sender: NSMenuItem) {
    if let window = visibleMainWindow {
      hideMainWindow(window)
    } else {
      showMainWindow()
    }
  }

  @objc private func quitApplication(_ sender: NSMenuItem) {
    isTerminating = true
    NSApp.terminate(nil)
  }

  private func makeTrayIconImage() -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
      NSColor.black.setStroke()

      let document = NSBezierPath()
      document.lineWidth = 1.3
      document.lineJoinStyle = .round
      document.move(to: NSPoint(x: 12.7, y: 16.5))
      document.appendArc(withCenter: NSPoint(x: 4, y: 14), radius: 2.5, startAngle: 90, endAngle: 180)
      document.appendArc(withCenter: NSPoint(x: 4, y: 4), radius: 2.5, startAngle: 180, endAngle: 270)
      document.appendArc(withCenter: NSPoint(x: 14, y: 4), radius: 2.5, startAngle: 270, endAngle: 360)
      document.line(to: NSPoint(x: 16.5, y: 12.7))
      document.close()
      document.move(to: NSPoint(x: 12.7, y: 16.5))
      document.appendArc(from: NSPoint(x: 12.7, y: 12.7), to: NSPoint(x: 16.5, y: 12.7), radius: 1)
      document.line(to: NSPoint(x: 16.5, y: 12.7))
      document.stroke()

      let mark = NSBezierPath()
      mark.lineWidth = 1.35
      mark.lineCapStyle = .round
      mark.lineJoinStyle = .round
      mark.move(to: NSPoint(x: 4, y: 5.4))
      mark.line(to: NSPoint(x: 4, y: 10.6))
      mark.line(to: NSPoint(x: 6.5, y: 6.7))
      mark.line(to: NSPoint(x: 9, y: 10.6))
      mark.line(to: NSPoint(x: 9, y: 5.4))

      mark.move(to: NSPoint(x: 12.6, y: 10.6))
      mark.line(to: NSPoint(x: 12.6, y: 5.4))
      mark.move(to: NSPoint(x: 10.8, y: 7.2))
      mark.line(to: NSPoint(x: 12.6, y: 5.4))
      mark.line(to: NSPoint(x: 14.4, y: 7.2))
      mark.stroke()
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "EggplantMarkdown"
    return image
  }
}
