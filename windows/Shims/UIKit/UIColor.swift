import Foundation

open class UIColor: NSObject, CGColorConvertible, @unchecked Sendable {
  private let fixed: CGColor?
  private let provider: ((UITraitCollection) -> UIColor)?

  public init(cgColor: CGColor) { (fixed, provider) = (cgColor, nil) }
  public init(dynamicProvider: @escaping (UITraitCollection) -> UIColor) { (fixed, provider) = (nil, dynamicProvider) }
  public convenience init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
    self.init(cgColor: CGColor(red: red, green: green, blue: blue, alpha: alpha))
  }
  public convenience init(white: CGFloat, alpha: CGFloat) { self.init(cgColor: CGColor(gray: white, alpha: alpha)) }
  public convenience init(displayP3Red red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
    let c = [red, green, blue, alpha]
    self.init(cgColor: CGColor(colorSpace: CGColorSpace(name: CGColorSpace.displayP3)!, components: c)!)
  }
  public convenience init(hue: CGFloat, saturation s: CGFloat, brightness v: CGFloat, alpha: CGFloat) {
    let h = (hue - hue.rounded(.down)) * 6, i = Int(h), f = h - CGFloat(i)
    let p = v * (1 - s), q = v * (1 - s * f), t = v * (1 - s * (1 - f))
    let (r, g, b) = [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)][i % 6]
    self.init(red: r, green: g, blue: b, alpha: alpha)
  }

  open var cgColor: CGColor { fixed ?? provider!(UITraitCollection.current).cgColor }
  public func resolvedColor(with traits: UITraitCollection) -> UIColor { provider.map { $0(traits).resolvedColor(with: traits) } ?? self }
  public func withAlphaComponent(_ alpha: CGFloat) -> UIColor {
    if let provider { return UIColor { provider($0).resolvedColor(with: $0).withAlphaComponent(alpha) } }
    return UIColor(cgColor: cgColor.copy(alpha: alpha)!)
  }
  @discardableResult
  public func getRed(
    _ red: UnsafeMutablePointer<CGFloat>?, green: UnsafeMutablePointer<CGFloat>?, blue: UnsafeMutablePointer<CGFloat>?,
    alpha: UnsafeMutablePointer<CGFloat>?
  ) -> Bool {
    let s = cgColor.sRGBA
    red?.pointee = CGFloat(s.x)
    green?.pointee = CGFloat(s.y)
    blue?.pointee = CGFloat(s.z)
    alpha?.pointee = CGFloat(s.w)
    return true
  }
  @discardableResult
  public func getWhite(_ white: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?) -> Bool {
    let s = cgColor.sRGBA
    guard s.x == s.y, s.y == s.z else { return false }
    white?.pointee = CGFloat(s.x)
    alpha?.pointee = CGFloat(s.w)
    return true
  }
  @discardableResult
  public func getHue(
    _ hue: UnsafeMutablePointer<CGFloat>?, saturation: UnsafeMutablePointer<CGFloat>?,
    brightness: UnsafeMutablePointer<CGFloat>?, alpha: UnsafeMutablePointer<CGFloat>?
  ) -> Bool {
    let c = cgColor.sRGBA, hi = max(c.x, c.y, c.z), lo = min(c.x, c.y, c.z), d = hi - lo
    var h: Float = 0
    if d > 0 {
      h = hi == c.x ? (c.y - c.z) / d : hi == c.y ? 2 + (c.z - c.x) / d : 4 + (c.x - c.y) / d
      h = (h / 6 + 1).truncatingRemainder(dividingBy: 1)
    }
    hue?.pointee = CGFloat(h)
    saturation?.pointee = CGFloat(hi > 0 ? d / hi : 0)
    brightness?.pointee = CGFloat(hi)
    alpha?.pointee = CGFloat(c.w)
    return true
  }
  public func set() {
    setFill()
    setStroke()
  }
  public func setFill() { UIGraphicsGetCurrentContext()?.setFillColor(cgColor) }
  public func setStroke() { UIGraphicsGetCurrentContext()?.setStrokeColor(cgColor) }

  open override func isEqual(_ object: Any?) -> Bool {
    guard let o = object as? UIColor else { return false }
    if o === self { return true }
    guard let a = fixed, let b = o.fixed else { return false }
    return a == b
  }
  open override var hash: Int { fixed?.hashValue ?? ObjectIdentifier(self).hashValue }

  private static func rgb(_ light: Int, _ dark: Int? = nil, _ a: CGFloat = 1, _ b: CGFloat? = nil) -> UIColor {
    func make(_ v: Int, _ a: CGFloat) -> UIColor {
      UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: a)
    }
    let day = make(light, a)
    guard let dark else { return day }
    let night = make(dark, b ?? a)
    return UIColor { $0.userInterfaceStyle == .dark ? night : day }
  }
  public static let black = UIColor(white: 0, alpha: 1)
  public static let darkGray = UIColor(white: 1 / 3, alpha: 1)
  public static let lightGray = UIColor(white: 2 / 3, alpha: 1)
  public static let white = UIColor(white: 1, alpha: 1)
  public static let gray = UIColor(white: 0.5, alpha: 1)
  public static let red = rgb(0xFF0000)
  public static let green = rgb(0x00FF00)
  public static let blue = rgb(0x0000FF)
  public static let cyan = rgb(0x00FFFF)
  public static let yellow = rgb(0xFFFF00)
  public static let magenta = rgb(0xFF00FF)
  public static let orange = rgb(0xFF8000)
  public static let purple = rgb(0x800080)
  public static let brown = rgb(0x996633)
  public static let clear = UIColor(white: 0, alpha: 0)

  public static let systemRed = rgb(0xFF3B30, 0xFF453A)
  public static let systemGreen = rgb(0x34C759, 0x30D158)
  public static let systemBlue = rgb(0x007AFF, 0x0A84FF)
  public static let systemOrange = rgb(0xFF9500, 0xFF9F0A)
  public static let systemYellow = rgb(0xFFCC00, 0xFFD60A)
  public static let systemPink = rgb(0xFF2D55, 0xFF375F)
  public static let systemPurple = rgb(0xAF52DE, 0xBF5AF2)
  public static let systemTeal = rgb(0x30B0C7, 0x40C8E0)
  public static let systemIndigo = rgb(0x5856D6, 0x5E5CE6)
  public static let systemBrown = rgb(0xA2845E, 0xAC8E68)
  public static let systemMint = rgb(0x00C7BE, 0x63E6E2)
  public static let systemCyan = rgb(0x32ADE6, 0x64D2FF)
  public static let systemGray = rgb(0x8E8E93)
  public static let systemGray2 = rgb(0xAEAEB2, 0x636366)
  public static let systemGray3 = rgb(0xC7C7CC, 0x48484A)
  public static let systemGray4 = rgb(0xD1D1D6, 0x3A3A3C)
  public static let systemGray5 = rgb(0xE5E5EA, 0x2C2C2E)
  public static let systemGray6 = rgb(0xF2F2F7, 0x1C1C1E)
  public static let label = rgb(0x000000, 0xFFFFFF)
  public static let secondaryLabel = rgb(0x3C3C43, 0xEBEBF5, 0.6)
  public static let tertiaryLabel = rgb(0x3C3C43, 0xEBEBF5, 0.3)
  public static let quaternaryLabel = rgb(0x3C3C43, 0xEBEBF5, 0.18, 0.16)
  public static let placeholderText = rgb(0x3C3C43, 0xEBEBF5, 0.3)
  public static let link = rgb(0x007AFF, 0x0984FF)
  public static let separator = rgb(0x3C3C43, 0x545458, 0.29, 0.6)
  public static let opaqueSeparator = rgb(0xC6C6C8, 0x38383A)
  public static let systemFill = rgb(0x787880, 0x787880, 0.2, 0.36)
  public static let secondarySystemFill = rgb(0x787880, 0x787880, 0.16, 0.32)
  public static let tertiarySystemFill = rgb(0x767680, 0x767680, 0.12, 0.24)
  public static let quaternarySystemFill = rgb(0x747480, 0x747480, 0.08, 0.18)
  public static let systemBackground = rgb(0xFFFFFF, 0x000000)
  public static let secondarySystemBackground = rgb(0xF2F2F7, 0x1C1C1E)
  public static let tertiarySystemBackground = rgb(0xFFFFFF, 0x2C2C2E)
  public static let systemGroupedBackground = rgb(0xF2F2F7, 0x000000)
  public static let secondarySystemGroupedBackground = rgb(0xFFFFFF, 0x1C1C1E)
  public static let tertiarySystemGroupedBackground = rgb(0xF2F2F7, 0x2C2C2E)
  public static let tintColor = systemBlue
}
