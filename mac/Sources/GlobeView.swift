import AppKit
import QuartzCore

/// The turning globe with its city badges. Draws only while it can be seen.
final class GlobeView: NSView {
  /// Same speed as the web app: one turn takes about a minute.
  private static let spin = 0.1
  private static let fps: Float = 30
  private static let theta = 50.45 * Double.pi / 180

  private let renderer: GlobeRenderer
  private var pins: [Pin] = []
  private let metal = CAMetalLayer()
  private var badges: [BadgeLayer] = []
  /// Runs when the widget is clicked (not dragged).
  var onClick: () -> Void = {}
  private var link: CADisplayLink?
  private var phi = -30.52 * Double.pi / 180 - .pi / 2
  private var last: CFTimeInterval = 0
  private var clock: Timer?
  private(set) var frames = 0
  /// False until badges have been laid out once; the first layout jumps straight into place.
  private var settled = false

  /// Set by the app when the screen sleeps or locks.
  var suspended = false { didSet { sync() } }

  init(frame: NSRect, renderer: GlobeRenderer) {
    self.renderer = renderer
    super.init(frame: frame)
    wantsLayer = true
    metal.device = renderer.device
    metal.pixelFormat = GlobeRenderer.format
    metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    metal.isOpaque = false
    metal.framebufferOnly = true
    metal.maximumDrawableCount = 2
    layer!.addSublayer(metal)
    setAccessibilityElement(true)
    setAccessibilityRole(.button)
    setAccessibilityLabel("Open Kyiv Time")

    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(self, selector: #selector(sync), name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    center.addObserver(self, selector: #selector(tick), name: NSWorkspace.didWakeNotification, object: nil)
    NotificationCenter.default.addObserver(self, selector: #selector(tick), name: .NSSystemClockDidChange, object: nil)
  }

  required init?(coder: NSCoder) { fatalError() }

  func show(_ next: [Pin], hour12: Bool) {
    pins = next
    badges.forEach { $0.removeFromSuperlayer() }
    // Kyiv goes last so it sits above its neighbours.
    badges = next.sorted { !$0.home && $1.home }.map { BadgeLayer(pin: $0, hour12: hour12) }
    badges.forEach { layer!.addSublayer($0) }
    settled = false
    restyle()
  }

  override func accessibilityPerformPress() -> Bool { onClick(); return true }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

  /// A press that moves drags the widget; one that doesn't is a click.
  override func mouseDown(with event: NSEvent) {
    let start = NSEvent.mouseLocation
    while let e = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
      if e.type == .leftMouseUp { return onClick() }
      let p = NSEvent.mouseLocation
      if hypot(p.x - start.x, p.y - start.y) > 4 { window?.performDrag(with: event); return }
    }
  }

  override func viewDidMoveToWindow() {
    super.viewDidMoveToWindow()
    guard let window else { return }
    NotificationCenter.default.addObserver(
      self, selector: #selector(sync), name: NSWindow.didChangeOcclusionStateNotification, object: window)
    let link = displayLink(target: self, selector: #selector(step))
    link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: Self.fps, preferred: Self.fps)
    link.isPaused = true
    link.add(to: .main, forMode: .common)
    self.link = link
    resize()
    tick()
    sync()
  }

  override func viewDidChangeBackingProperties() {
    super.viewDidChangeBackingProperties()
    resize()
    restyle()
  }

  override func viewDidChangeEffectiveAppearance() {
    super.viewDidChangeEffectiveAppearance()
    restyle()
  }

  /// Looked up in `restyle`, not per frame.
  private var look = Look()
  /// Greys instead of colour.
  var quiet = false { didSet { restyle() } }
  private var scale: CGFloat { window?.backingScaleFactor ?? 2 }

  private func resize() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    metal.frame = bounds
    metal.contentsScale = scale
    metal.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
    CATransaction.commit()
  }

  private var visible: Bool { !suspended && window?.occlusionState.contains(.visible) == true }

  /// Starts or stops the display link; when stopped, nothing at all is drawn.
  @objc private func sync() {
    guard let link else { return }
    let turning = visible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    if turning && link.isPaused { last = 0 }
    link.isPaused = !turning
    if visible {
      restyle()
    }
  }

  @objc private func step(_ link: CADisplayLink) {
    if last > 0 { phi += Self.spin * min(link.timestamp - last, 0.1) }
    last = link.timestamp
    if phi > .pi * 2 { phi -= .pi * 2 }
    draw()
  }

  private func draw() {
    guard visible, let drawable = metal.nextDrawable() else { return }
    frames += 1
    let buffer = renderer.draw(to: drawable.texture, phi: phi, theta: Self.theta, look: look, pins: pins)
    buffer.present(drawable)
    buffer.commit()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    arrange(badges, phi: phi, theta: Self.theta, in: bounds, ease: settled ? 0.12 : 1)
    settled = true
    CATransaction.commit()
  }

  /// Redraws badge text and one frame. Runs once a minute, not per frame.
  private func restyle() {
    look = Look(dark: effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua, quiet: quiet)
    let now = Date()
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    badges.forEach { $0.update(at: now, look: look, scale: scale) }
    CATransaction.commit()
    draw()
  }

  @objc private func tick() {
    clock?.invalidate()
    let next = 60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
    let timer = Timer(timeInterval: next + 0.02, repeats: false) { [weak self] _ in self?.tick() }
    timer.tolerance = 0.2
    RunLoop.main.add(timer, forMode: .common)
    clock = timer
    if visible { restyle() }
  }
}
