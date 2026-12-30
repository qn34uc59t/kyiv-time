import AppKit
import CoreText
import Metal
import ServiceManagement

func resource(_ name: String) -> URL { Bundle.main.resourceURL!.appendingPathComponent(name) }

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  private let side: CGFloat = 380
  private var panel: NSPanel!
  private var globe: GlobeView!
  private var settings = Settings.load()
  private let full = FullWindow(folder: resource("web"))
  private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
  private let quietItem = NSMenuItem(title: "Quiet Look", action: #selector(toggleQuiet), keyEquivalent: "")
  private var asleep = false { didSet { globe.suspended = asleep || locked } }
  private var locked = false { didSet { globe.suspended = asleep || locked } }
  private var stats: Timer?

  func applicationDidFinishLaunching(_ note: Notification) {
    CTFontManagerRegisterFontsForURL(resource("inter.woff2") as CFURL, .process, nil)
    guard let device = MTLCreateSystemDefaultDevice(),
      let renderer = try? GlobeRenderer(device: device, mapURL: resource("map.png"))
    else { return NSApp.terminate(nil) }

    makePanel(renderer)
    NSApp.mainMenu = mainMenu()
    show()
    globe.onClick = { [unowned self] in openFull() }
    full.onQuery = { [unowned self] q in
      let next = Settings(query: q)
      guard next != settings else { return }
      settings = next
      next.save()
      show()
    }
    full.onClose = { [unowned self] in
      NSApp.setActivationPolicy(.accessory)
      panel.orderFrontRegardless()
    }
    watchScreen()
    openAtLoginOnce()
    if CommandLine.arguments.contains("--stats") { printStats() }
  }

  /// Opening the app again (Spotlight, Finder, the Dock) brings up the full window.
  func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool {
    openFull()
    return false
  }

  private func show() { globe.show(settings.pins(from: resource("cities.json")), hour12: settings.hour12) }

  /// The Dock icon exists only while the full window does.
  private func openFull() {
    NSApp.setActivationPolicy(.regular)
    full.open(query: settings.query)
    NSApp.activate()
  }

  private func makePanel(_ renderer: GlobeRenderer) {
    let size = CGSize(width: side, height: side)
    let screen = NSScreen.main?.visibleFrame ?? .zero
    let corner = NSRect(x: screen.maxX - size.width - 24, y: screen.minY + 24, width: size.width, height: size.height)
    panel = NSPanel(contentRect: corner, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    // Just above the desktop icons, below every normal window.
    panel.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    panel.hidesOnDeactivate = false
    panel.canHide = false
    // No background: the globe sits straight on the wallpaper.
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = false
    panel.animationBehavior = .none
    panel.setFrameAutosaveName("widget")

    // Keep the saved spot (its top edge), whatever size was saved, and keep it on a screen.
    var frame = panel.frame
    frame.origin.y = frame.maxY - size.height
    frame.size = size
    if let s = NSScreen.screens.first(where: { $0.frame.intersects(frame) })?.visibleFrame {
      frame.origin.y = max(frame.origin.y, s.minY)
    } else {
      frame = corner
    }
    panel.setFrame(frame, display: false)

    globe = GlobeView(frame: NSRect(origin: .zero, size: size), renderer: renderer)
    let menu = NSMenu()
    menu.delegate = self
    menu.addItem(withTitle: "Open Kyiv Time", action: #selector(openFromMenu), keyEquivalent: "").target = self
    UserDefaults.standard.register(defaults: ["quiet": true])
    globe.quiet = UserDefaults.standard.bool(forKey: "quiet")
    quietItem.target = self
    menu.addItem(quietItem)
    loginItem.target = self
    menu.addItem(loginItem)
    menu.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate), keyEquivalent: "")
    globe.menu = menu
    panel.contentView = globe
    panel.orderFrontRegardless()
  }

  @objc private func openFromMenu() { openFull() }

  /// Turned on the first time the installed copy runs; after that it's up to the user.
  private func openAtLoginOnce() {
    let key = "askedForLogin"
    guard Bundle.main.bundlePath.contains("/Applications/"), !UserDefaults.standard.bool(forKey: key) else { return }
    do {
      try SMAppService.mainApp.register()
      UserDefaults.standard.set(true, forKey: key)
    } catch {
      NSLog("Could not turn on Open at Login: %@", "\(error)")
    }
  }

  func menuWillOpen(_ menu: NSMenu) {
    loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
    quietItem.state = globe.quiet ? .on : .off
  }

  @objc private func toggleQuiet() {
    globe.quiet.toggle()
    UserDefaults.standard.set(globe.quiet, forKey: "quiet")
  }

  @objc private func toggleLogin() {
    let service = SMAppService.mainApp
    do {
      if service.status == .enabled { try service.unregister() } else { try service.register() }
    } catch {
      SMAppService.openSystemSettingsLoginItems()
    }
  }

  private func watchScreen() {
    let ws = NSWorkspace.shared.notificationCenter
    ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [unowned self] _ in asleep = true }
    ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [unowned self] _ in asleep = false }
    let dist = DistributedNotificationCenter.default()
    dist.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [unowned self] _ in locked = true }
    dist.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [unowned self] _ in locked = false }
  }

  /// Used only while the full window is open. Cmd+Q closes that window; the widget stays (quit it by right-clicking it).
  private func mainMenu() -> NSMenu {
    func menu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenuItem {
      let m = NSMenu(title: title)
      for (t, a, k) in items { m.addItem(withTitle: t, action: a, keyEquivalent: k) }
      let item = NSMenuItem()
      item.submenu = m
      return item
    }
    let close = #selector(NSWindow.performClose(_:))
    let main = NSMenu()
    main.addItem(menu("Kyiv Time", [("Close Kyiv Time", close, "q")]))
    main.addItem(menu("Edit", [
      ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
      ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
      ("Paste", #selector(NSText.paste(_:)), "v"), ("Select All", #selector(NSText.selectAll(_:)), "a"),
    ]))
    main.addItem(menu("Window", [
      ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), ("Close", close, "w"),
      ("Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f"),
    ]))
    main.items.last?.submenu?.items.last?.keyEquivalentModifierMask = [.command, .control]
    return main
  }

  private func printStats() {
    var before = 0
    stats = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [unowned self] _ in
      print("fps \(globe.frames - before) visible \(panel.occlusionState.contains(.visible)) dock \(NSApp.activationPolicy() == .regular) \(settings.query)")
      fflush(stdout)
      before = globe.frames
    }
  }
}

/// `--render out.raw <phi> <theta> <pixels> <dark|light>`: one frame of raw BGRA, for comparing with the web globe.
func renderToFile(_ a: [String]) throws {
  let device = MTLCreateSystemDefaultDevice()!
  let renderer = try GlobeRenderer(device: device, mapURL: resource("map.png"))
  let n = Int(a[3])!
  let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: GlobeRenderer.format, width: n, height: n, mipmapped: false)
  d.usage = [.renderTarget]
  d.storageMode = .shared
  let texture = device.makeTexture(descriptor: d)!
  let pins = Settings.load().pins(from: resource("cities.json"))
  let buffer = renderer.draw(to: texture, phi: Double(a[1])!, theta: Double(a[2])!, look: Look(dark: a[4] == "dark"), pins: pins)
  buffer.commit()
  buffer.waitUntilCompleted()
  var bytes = [UInt8](repeating: 0, count: n * n * 4)
  texture.getBytes(&bytes, bytesPerRow: n * 4, from: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0)
  print("gpu ms", (buffer.gpuEndTime - buffer.gpuStartTime) * 1000)
  try Data(bytes).write(to: URL(fileURLWithPath: a[0]))
}

if let i = CommandLine.arguments.firstIndex(of: "--render") {
  try renderToFile(Array(CommandLine.arguments[(i + 1)...]))
} else {
  let app = NSApplication.shared
  let delegate = App()
  app.delegate = delegate
  app.setActivationPolicy(.accessory)
  app.run()
}
