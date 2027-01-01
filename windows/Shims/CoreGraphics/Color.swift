import Foundation

public enum CGColorSpaceModel: Int32 {
  case unknown = -1, monochrome, rgb, cmyk, lab, deviceN, indexed, pattern, XYZ
}

public enum CGColorRenderingIntent: Int32 {
  case defaultIntent, absoluteColorimetric, relativeColorimetric, perceptual, saturation
}

public final class CGColorSpace: Hashable, @unchecked Sendable {
  public static let sRGB: CFString = "kCGColorSpaceSRGB"
  public static let extendedSRGB: CFString = "kCGColorSpaceExtendedSRGB"
  public static let linearSRGB: CFString = "kCGColorSpaceLinearSRGB"
  public static let extendedLinearSRGB: CFString = "kCGColorSpaceExtendedLinearSRGB"
  public static let displayP3: CFString = "kCGColorSpaceDisplayP3"
  public static let extendedDisplayP3: CFString = "kCGColorSpaceExtendedDisplayP3"
  public static let genericRGBLinear: CFString = "kCGColorSpaceGenericRGBLinear"
  public static let genericGrayGamma2_2: CFString = "kCGColorSpaceGenericGrayGamma2_2"
  public static let extendedGray: CFString = "kCGColorSpaceExtendedGray"
  public static let linearGray: CFString = "kCGColorSpaceLinearGray"

  enum Kind { case srgb, linear, p3, gray, linearGray }
  let kind: Kind
  public let name: CFString?

  public init?(name: CFString) {
    switch name {
    case Self.sRGB, Self.extendedSRGB, "kCGColorSpaceDeviceRGB": kind = .srgb
    case Self.linearSRGB, Self.extendedLinearSRGB, Self.genericRGBLinear: kind = .linear
    case Self.displayP3, Self.extendedDisplayP3: kind = .p3
    case Self.genericGrayGamma2_2, Self.extendedGray, "kCGColorSpaceDeviceGray": kind = .gray
    case Self.linearGray: kind = .linearGray
    default: return nil
    }
    self.name = name
  }

  static let deviceRGB = CGColorSpace(name: "kCGColorSpaceDeviceRGB")!
  static let deviceGray = CGColorSpace(name: "kCGColorSpaceDeviceGray")!
  static let srgbSpace = CGColorSpace(name: sRGB)!

  public var model: CGColorSpaceModel { isGray ? .monochrome : .rgb }
  public var numberOfComponents: Int { isGray ? 1 : 3 }
  public var isWideGamutRGB: Bool { kind == .p3 }
  var isGray: Bool { kind == .gray || kind == .linearGray }

  public static func == (a: CGColorSpace, b: CGColorSpace) -> Bool { a.name == b.name }
  public func hash(into hasher: inout Hasher) { hasher.combine(name) }

  static func encode(_ v: CGFloat) -> CGFloat {
    let m = abs(v)
    let e = m <= 0.0031308 ? m * 12.92 : 1.055 * CGFloat(pow(Double(m), 1 / 2.4)) - 0.055
    return v < 0 ? -e : e
  }
  static func decode(_ v: CGFloat) -> CGFloat {
    let m = abs(v)
    let e = m <= 0.04045 ? m / 12.92 : CGFloat(pow((Double(m) + 0.055) / 1.055, 2.4))
    return v < 0 ? -e : e
  }

  /// Gamma-encoded sRGB, unclamped, for components in this space.
  func toSRGB(_ c: [CGFloat]) -> (CGFloat, CGFloat, CGFloat) {
    switch kind {
    case .gray: return (c[0], c[0], c[0])
    case .linearGray: let v = Self.encode(c[0]); return (v, v, v)
    case .srgb: return (c[0], c[1], c[2])
    case .linear: return (Self.encode(c[0]), Self.encode(c[1]), Self.encode(c[2]))
    case .p3:
      let (r, g, b) = (Self.decode(c[0]), Self.decode(c[1]), Self.decode(c[2]))
      return (
        Self.encode(1.2249401762805598 * r - 0.2249401762805598 * g),
        Self.encode(-0.04205695470968816 * r + 1.0420569547096882 * g),
        Self.encode(-0.01963755459033443 * r - 0.07863604555063188 * g + 1.0982736001409663 * b)
      )
    }
  }
  func fromSRGB(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> [CGFloat] {
    switch kind {
    case .srgb: return [r, g, b]
    case .linear: return [Self.decode(r), Self.decode(g), Self.decode(b)]
    case .gray, .linearGray:
      let y = 0.2126 * Self.decode(r) + 0.7152 * Self.decode(g) + 0.0722 * Self.decode(b)
      return [kind == .gray ? Self.encode(y) : y]
    case .p3:
      let (r, g, b) = (Self.decode(r), Self.decode(g), Self.decode(b))
      return [
        Self.encode(0.8224619687143623 * r + 0.1775380312856377 * g),
        Self.encode(0.033194198850150174 * r + 0.9668058011498498 * g),
        Self.encode(0.017082630721900716 * r + 0.07239744066396346 * g + 0.9105199286141359 * b),
      ]
    }
  }
}

public func CGColorSpaceCreateDeviceRGB() -> CGColorSpace { .deviceRGB }
public func CGColorSpaceCreateDeviceGray() -> CGColorSpace { .deviceGray }

/// Lets UIColor be accepted wherever a CGColor attribute or gradient stop is expected.
public protocol CGColorConvertible { var cgColor: CGColor { get } }

public final class CGColor: Hashable, CGColorConvertible, @unchecked Sendable {
  public let colorSpace: CGColorSpace?
  let values: [CGFloat]
  /// Straight (not premultiplied) gamma-encoded sRGB and alpha. Not clamped. Not in Apple's API.
  public let sRGBA: SIMD4<Float>

  public static let black = CGColor(gray: 0, alpha: 1)
  public static let white = CGColor(gray: 1, alpha: 1)
  public static let clear = CGColor(gray: 0, alpha: 0)

  init(space: CGColorSpace, values: [CGFloat]) {
    colorSpace = space
    self.values = values
    let (r, g, b) = space.toSRGB(values)
    sRGBA = SIMD4(Float(r), Float(g), Float(b), Float(min(1, max(0, values[values.count - 1]))))
  }
  public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
    colorSpace = .srgbSpace
    values = [red, green, blue, alpha]
    sRGBA = SIMD4(Float(red), Float(green), Float(blue), Float(min(1, max(0, alpha))))
  }
  public convenience init(srgbRed red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) {
    self.init(red: red, green: green, blue: blue, alpha: alpha)
  }
  public init(gray: CGFloat, alpha: CGFloat) {
    colorSpace = .deviceGray
    values = [gray, alpha]
    sRGBA = SIMD4(Float(gray), Float(gray), Float(gray), Float(min(1, max(0, alpha))))
  }
  public convenience init(genericGrayGamma2_2Gray gray: CGFloat, alpha: CGFloat) { self.init(gray: gray, alpha: alpha) }
  public convenience init?(colorSpace space: CGColorSpace, components: UnsafePointer<CGFloat>) {
    self.init(space: space, values: (0...space.numberOfComponents).map { components[$0] })
  }

  public var numberOfComponents: Int { values.count }
  public var components: [CGFloat]? { values }
  public var alpha: CGFloat { values[values.count - 1] }
  public var cgColor: CGColor { self }

  public func copy() -> CGColor? { self }
  public func copy(alpha: CGFloat) -> CGColor? {
    CGColor(space: colorSpace!, values: values.dropLast() + [alpha])
  }
  public func converted(to space: CGColorSpace, intent: CGColorRenderingIntent, options: CFDictionary?) -> CGColor? {
    let c = sRGBA
    return CGColor(space: space, values: space.fromSRGB(CGFloat(c.x), CGFloat(c.y), CGFloat(c.z)) + [alpha])
  }

  public static func == (a: CGColor, b: CGColor) -> Bool {
    a === b || (a.values == b.values && a.colorSpace == b.colorSpace)
  }
  public func hash(into hasher: inout Hasher) { hasher.combine(values) }
}

public struct CGGradientDrawingOptions: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let drawsBeforeStartLocation = CGGradientDrawingOptions(rawValue: 1)
  public static let drawsAfterEndLocation = CGGradientDrawingOptions(rawValue: 2)
}

public final class CGGradient: @unchecked Sendable {
  public let colorSpace: CGColorSpace?
  /// Five floats a stop: position, then straight sRGB and alpha. Sorted by position.
  let stops: [Float]
  var count: Int { stops.count / 5 }

  init?(space: CGColorSpace?, colors: [SIMD4<Float>], locations: [CGFloat]?) {
    guard !colors.isEmpty else { return nil }
    colorSpace = space
    let n = colors.count
    var all = colors.enumerated().map { i, c in
      (Float(locations.map { min(1, max(0, $0[i])) } ?? (n == 1 ? 0 : CGFloat(i) / CGFloat(n - 1))), i, c)
    }
    all.sort { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
    stops = all.flatMap { [$0.0, $0.2.x, $0.2.y, $0.2.z, $0.2.w] }
  }
  public convenience init?(colorsSpace space: CGColorSpace?, colors: CFArray, locations: UnsafePointer<CGFloat>?) {
    let list = colors.compactMap { ($0 as? CGColorConvertible)?.cgColor.sRGBA }
    guard list.count == colors.count else { return nil }
    self.init(space: space, colors: list, locations: locations.map { p in list.indices.map { p[$0] } })
  }
  public convenience init?(
    colorSpace space: CGColorSpace, colorComponents components: UnsafePointer<CGFloat>,
    locations: UnsafePointer<CGFloat>?, count: Int
  ) {
    let n = space.numberOfComponents + 1
    let list = (0..<count).map { i in CGColor(space: space, values: (0..<n).map { components[i * n + $0] }).sRGBA }
    self.init(space: space, colors: list, locations: locations.map { p in (0..<count).map { p[$0] } })
  }
}
