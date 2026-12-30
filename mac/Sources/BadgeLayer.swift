import AppKit
import QuartzCore

/// Which colours to use: light or dark, and full colour or quiet (greys only, low contrast).
struct Look: Equatable {
  var dark = true, quiet = false

  struct Badge { let fill: NSColor, name: NSColor, time: NSColor }

  func badge(home: Bool) -> Badge {
    switch (quiet, home) {
    case (false, true): Badge(fill: Style.hex(dark ? 0xf27d6c : 0xee6a58), name: Style.hex(0x1d1a17), time: Style.hex(0x1d1a17))
    case (false, false):
      Badge(fill: Style.paper(dark).withAlphaComponent(0.9), name: Style.hex(dark ? 0x929292 : 0x6f675e), time: Style.hex(dark ? 0xededed : 0x1d1a17))
    case (true, true): Badge(fill: Style.hex(dark ? 0x343434 : 0xcfcfcf), name: Style.hex(dark ? 0xa6a6a6 : 0x555555), time: Style.hex(dark ? 0xc4c4c4 : 0x3a3a3a))
    case (true, false):
      Badge(fill: Style.hex(dark ? 0x141414 : 0xf0f0f0).withAlphaComponent(0.9), name: Style.hex(dark ? 0x7a7a7a : 0x7c7c7c), time: Style.hex(dark ? 0xa0a0a0 : 0x5c5c5c))
    }
  }
}

enum Style {
  static func paper(_ dark: Bool) -> NSColor { dark ? hex(0x141414) : hex(0xf6f2ec) }
  static func hex(_ v: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1)
  }

  /// The web app's font (Inter, tabular numerals), or the system font if it fails to load.
  static func font(_ size: CGFloat, _ weight: CGFloat) -> NSFont {
    let d = NSFontDescriptor(fontAttributes: [
      .family: "Inter", .variation: [0x7767_6874: weight],
      .featureSettings: [[NSFontDescriptor.FeatureKey.typeIdentifier: kNumberSpacingType,
                          NSFontDescriptor.FeatureKey.selectorIdentifier: kMonospacedNumbersSelector]],
    ])
    if let f = NSFont(descriptor: d, size: size), f.familyName == "Inter" { return f }
    return .monospacedDigitSystemFont(ofSize: size, weight: weight > 500 ? .semibold : .regular)
  }

  static func text(_ s: String, _ size: CGFloat, _ weight: CGFloat, _ color: NSColor) -> NSAttributedString {
    NSAttributedString(string: s, attributes: [.font: font(size, weight), .foregroundColor: color])
  }
}

func formatter(_ zone: String, _ format: String) -> DateFormatter {
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.timeZone = TimeZone(identifier: zone)
  f.dateFormat = format
  return f
}

/// A layer whose picture is redrawn only when `key` changes, so moving it costs next to nothing.
class PictureLayer: CALayer {
  private var drawn = ""

  func picture(_ key: String, size: CGSize, scale: CGFloat, _ draw: @escaping (CGRect) -> Void) {
    let full = "\(key)|\(scale)|\(size)"
    if full == drawn { return }
    drawn = full
    let image = NSImage(size: size, flipped: false) { draw($0); return true }
    contentsScale = scale
    contents = image.layerContents(forContentsScale: scale)
    bounds.size = size
  }
}

/// A city's name and local time.
final class BadgeLayer: PictureLayer {
  static let height: CGFloat = 23
  let pin: Pin
  private let time: DateFormatter
  /// How far the badge has moved from its marker to stay clear of its neighbours.
  var shift: CGFloat = 0

  init(pin: Pin, hour12: Bool) {
    self.pin = pin
    time = formatter(pin.zone, hour12 ? "h:mm a" : "HH:mm")
    super.init()
  }

  override init(layer: Any) {
    let other = layer as! BadgeLayer
    (pin, time) = (other.pin, other.time)
    super.init(layer: layer)
  }

  required init?(coder: NSCoder) { fatalError() }

  func update(at date: Date, look: Look, scale: CGFloat) {
    let clock = time.string(from: date)
    let name = pin.name.count > 14 ? pin.name.prefix(13).trimmingCharacters(in: .whitespaces) + "…" : pin.name
    let colors = look.badge(home: pin.home)
    let text = NSMutableAttributedString(attributedString: Style.text(name + " ", 12, 400, colors.name))
    text.append(Style.text(clock, 12, 600, colors.time))
    let t = text.size()
    picture("\(clock)|\(look)", size: CGSize(width: ceil(t.width) + 20, height: Self.height), scale: scale) { r in
      colors.fill.setFill()
      NSBezierPath(roundedRect: r, xRadius: r.height / 2, yRadius: r.height / 2).fill()
      text.draw(at: CGPoint(x: 10, y: (r.height - t.height) / 2))
    }
  }

  /// Where the badge wants its centre: Kyiv above its marker, the others below. Uses cobe's own projection.
  func home(phi: Double, theta: Double, in area: CGRect) -> CGPoint {
    let p = pin.unit * 0.81
    let t = SIMD3<Double>(Double(p.x), Double(p.y), Double(p.z))
    let x = cos(phi) * t.x + sin(phi) * t.z
    let y = sin(phi) * sin(theta) * t.x + cos(theta) * t.y - cos(phi) * sin(theta) * t.z
    // Near the rim a badge slides inwards instead of being cut off by the widget's edge.
    let inset = bounds.width / 2
    let gap = 8 + Self.height / 2
    return CGPoint(
      x: min(max(area.minX + (x + 1) / 2 * area.width, area.minX + inset), area.maxX - inset),
      y: area.minY + (y + 1) / 2 * area.height + (pin.home ? gap : -gap))
  }
}

/// Moves badges up or down so they don't cover each other. Kyiv's stays put.
/// `ease` (0...1) is how much of the way to go now; small steps keep the motion calm.
func arrange(_ badges: [BadgeLayer], phi: Double, theta: Double, in area: CGRect, ease: CGFloat) {
  let spacing = BadgeLayer.height + 4
  let homes = badges.map { $0.home(phi: phi, theta: theta, in: area) }
  let widths = badges.map(\.bounds.width)
  var y = homes.map(\.y)
  // Decide who is on top from where badges are now, so a pair never swaps back and forth.
  let now = zip(homes, badges).map { $0.y + $1.shift }
  let half = BadgeLayer.height / 2
  for _ in 0..<24 {
    // Stay inside the widget; neighbours then make room.
    for i in badges.indices { y[i] = min(max(y[i], area.minY + half), area.maxY - half) }
    for i in badges.indices {
      for j in badges.indices where j > i {
        let apart = (widths[i] + widths[j]) / 2 + 4
        guard abs(homes[i].x - homes[j].x) < apart else { continue }
        let (low, high) = now[i] <= now[j] ? (i, j) : (j, i)
        let push = spacing - (y[high] - y[low])
        guard push > 0 else { continue }
        if badges[low].pin.home { y[high] += push }
        else if badges[high].pin.home { y[low] -= push }
        else { y[low] -= push / 2; y[high] += push / 2 }
      }
    }
  }
  for (i, b) in badges.enumerated() {
    b.shift += (y[i] - homes[i].y - b.shift) * ease
    b.position = CGPoint(x: homes[i].x, y: homes[i].y + b.shift)
  }
}
