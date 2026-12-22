import AppKit
import Station

final class DeckWindow: NSWindow {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }
  override func sendEvent(_ e: NSEvent) {
    if let panel = contentView?.subviews.first as? Panel, e.type == .keyDown || e.type == .keyUp {
      if e.keyCode == 53 && e.type == .keyDown { panel.finish(false) }
      if e.type == .keyUp || panel.editor == nil {
        if e.type == .keyDown && panel.arrows(e.keyCode) { return }
        if panel.unit.handle(e) { return }
      }
    }
    super.sendEvent(e)
  }
}

final class App: NSObject, NSApplicationDelegate, NSWindowDelegate {
  var window: DeckWindow!
  var panel: Panel!
  func applicationDidFinishLaunching(_ n: Notification) {
    let bar = NSMenu()
    let app = bar.group("RMX-750")
    app.addItem(
      withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    app.addItem(
      withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
    app.addItem(
      withTitle: "Hide RMX-750", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    app.addItem(
      withTitle: "Quit RMX-750", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    NSApp.mainMenu = bar
    panel = Panel(frame: .zero)
    window = DeckWindow(
      contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered, defer: false)
    window.title = "RMX-750"
    window.titleVisibility = .hidden
    window.appearance = NSAppearance(named: .darkAqua)
    window.titlebarAppearsTransparent = true
    window.backgroundColor = black
    window.contentView?.addSubview(panel)
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.hasShadow = true
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenPrimary]
    panel.unit.refresh = { [weak self] in self?.panel.needsDisplay = true }
    panel.resize = { [weak self] in self?.layout() }
    layout(initial: true)
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(panel)
    NSApp.activate(ignoringOtherApps: true)
    Timer.scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] _ in
      self?.panel.unit.turnHeldKeys()
    }
    Timer.scheduledTimer(withTimeInterval: 1 / 25, repeats: true) { [weak self] _ in
      guard let self, self.window.isVisible, !self.window.isMiniaturized else { return }
      self.panel.needsDisplay = true
    }
    #if DEBUG
      if CommandLine.arguments.contains("--check-ui") { checkUI() }
    #endif
    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
      self?.panel.unit.tick()
    }
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
    center.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
  }
  var resume = false
  @objc func sleeping() {
    resume = panel.unit.audio.mixer != nil
    panel.unit.silence()
    panel.unit.switchMode(0)
  }
  @objc func wake() {
    if resume { panel.unit.restart() }
    layout()
  }
  func layout(initial: Bool = false) {
    guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return }
    let size = panel.logical
    let title = window.frameRect(forContentRect: .zero).height
    window.contentMinSize = CGSize(width: size.width * 0.65, height: size.height * 0.65)
    if window.styleMask.contains(.fullScreen) {
      fit()
      return
    }
    let scale = min(
      panel.compact ? 0.81 : 1, visible.width / size.width, (visible.height - title) / size.height)
    let w = ceil(size.width * scale)
    let h = ceil(size.height * scale) + title
    let x = initial ? visible.minX + 20 : window.frame.minX
    let y = initial ? visible.midY + h / 2 : window.frame.maxY
    let rect = NSRect(
      x: max(visible.minX, min(x, visible.maxX - w)),
      y: max(visible.minY, min(y - h, visible.maxY - h)), width: w, height: h)
    window.setFrame(rect, display: false)
    fit()
    window.level = panel.pinned ? .floating : .normal
    panel.installHints()
    panel.needsDisplay = true
    window.invalidateCursorRects(for: panel)
  }
  func fit() {
    guard let bounds = window?.contentView?.bounds, bounds.width > 0, bounds.height > 0 else {
      return
    }
    let size = panel.logical
    let ratio = min(bounds.width / size.width, bounds.height / size.height)
    let w = ratio * size.width
    let h = ratio * size.height
    panel.frame = NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h)
    panel.bounds = NSRect(origin: .zero, size: size)
    panel.needsDisplay = true
  }
  func windowDidResize(_ notification: Notification) { fit() }
  func windowDidExitFullScreen(_ notification: Notification) { layout() }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func windowDidResignKey(_ notification: Notification) {
    panel.tracking = nil
    panel.unit.blur()
  }
  func applicationDidChangeScreenParameters(_ n: Notification) { if window != nil { layout() } }
  func applicationWillTerminate(_ n: Notification) {
    panel.unit.capture?.stop()
    panel.unit.audio.stop()
  }
}

let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
