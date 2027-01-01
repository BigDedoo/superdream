import CTNative
@_exported import CoreGraphics
import Foundation

/// Every decision about which Windows font stands in for an Apple one is in this table.
///
/// Outlines are scaled so that capitals have the Apple font's cap height, and line metrics are the Apple
/// font's too, so layout code written against Apple's numbers keeps working. Metrics are in ems.
struct FontMapping {
  struct Metrics { var ascent, descent, leading, cap, x: CGFloat }
  var metrics: Metrics
  var families: String
  var weight: Float = 400
  var width: Float = 100
  var italic = false
  /// Extra horizontal squeeze for condensed faces Windows does not have.
  var stretch: Float = 1
  var slant: Float = 0
  var optical = false

  // SF Pro: hhea 1950 / 494 / 0 over 2048.
  static let sf = Metrics(ascent: 0.952, descent: 0.241, leading: 0, cap: 0.705, x: 0.526)
  static let avenir = Metrics(ascent: 1, descent: 0.366, leading: 0, cap: 0.708, x: 0.468)
  static let helvetica = Metrics(ascent: 0.952, descent: 0.213, leading: 0.028, cap: 0.714, x: 0.517)
  static let menlo = Metrics(ascent: 0.928, descent: 0.236, leading: 0, cap: 0.729, x: 0.547)
  static let georgia = Metrics(ascent: 0.917, descent: 0.219, leading: 0, cap: 0.692, x: 0.481)
  // Approximate: Baskerville and Snell Roundhand appear only on the diploma.
  static let baskerville = Metrics(ascent: 0.897, descent: 0.246, leading: 0, cap: 0.66, x: 0.40)
  static let snell = Metrics(ascent: 0.95, descent: 0.32, leading: 0, cap: 0.70, x: 0.33)

  static func named(_ name: String) -> FontMapping? {
    let parts = name.split(separator: "-", maxSplits: 1)
    let family = parts[0].filter { $0 != " " }, style = parts.count > 1 ? String(parts[1]) : "Regular"
    let italic = style.contains("Italic") || style.contains("Oblique")
    let weight: Float =
      style.contains("UltraLight") ? 200 : style.contains("Light") ? 300 : style.contains("Medium") ? 500
      : style.contains("DemiBold") || style.contains("Semibold") ? 600 : style.contains("Heavy") ? 800
      : style.contains("Black") ? 900 : style.contains("Bold") ? 700 : 400
    switch family {
    case "AvenirNextCondensed":
      return FontMapping(metrics: avenir, families: "Segoe UI", weight: weight >= 800 ? 900 : weight, italic: italic, stretch: 0.8)
    case "AvenirNext", "Avenir":
      return FontMapping(metrics: avenir, families: "Segoe UI", weight: weight >= 800 ? 900 : weight, italic: italic)
    case "HelveticaNeue", "Helvetica", "Arial", "ArialMT":
      // Arial has no medium; the key legends need one, so they come from the variable interface font.
      if weight == 500 { return FontMapping(metrics: helvetica, families: "Segoe UI Variable|Arial", weight: 500, italic: italic, optical: true) }
      return FontMapping(metrics: helvetica, families: "Arial", weight: weight, italic: italic)
    case "Menlo", "Courier", "CourierNew", "SFMono":
      return FontMapping(metrics: menlo, families: "Cascadia Mono|Consolas", weight: weight, italic: italic)
    case "Georgia", "TimesNewRoman", "TimesNewRomanPS":
      return FontMapping(metrics: georgia, families: "Georgia", weight: weight, italic: italic)
    case "Baskerville":
      return FontMapping(metrics: baskerville, families: "Palatino Linotype|Georgia", weight: weight, italic: italic)
    case "SnellRoundhand":
      return FontMapping(metrics: snell, families: "Segoe Script|Gabriola", weight: weight)
    default:
      return family.hasPrefix(".SF") || family.hasPrefix("SFPro") || family.hasPrefix(".AppleSystem")
        ? system(weight: weight, italic: italic) : nil
    }
  }

  static func system(weight: Float, italic: Bool) -> FontMapping {
    // Segoe UI Variable stops at 700, so heavier weights use the static Segoe UI Black.
    weight > 700
      ? FontMapping(metrics: sf, families: "Segoe UI", weight: 900, italic: italic)
      : FontMapping(metrics: sf, families: "Segoe UI Variable|Segoe UI", weight: weight, italic: italic, optical: true)
  }
}

public struct CTFontSymbolicTraits: OptionSet, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let traitItalic = CTFontSymbolicTraits(rawValue: 1)
  public static let traitBold = CTFontSymbolicTraits(rawValue: 2)
  public static let traitExpanded = CTFontSymbolicTraits(rawValue: 32)
  public static let traitCondensed = CTFontSymbolicTraits(rawValue: 64)
  public static let traitMonoSpace = CTFontSymbolicTraits(rawValue: 1024)
}

public enum CTFontSystemDesign: Sendable { case `default`, rounded, serif, monospaced }

/// Loaded faces are shared by every size of a font.
final class Typeface {
  let native: OpaquePointer
  let metrics: SDFontMetrics
  private init?(_ spec: inout SDFontSpec) {
    guard let p = SDFontCreate(&spec) else { return nil }
    native = p
    metrics = SDFontGetMetrics(p)
  }
  private static let lock = NSLock()
  private static var loaded = [String: Typeface]()

  static func load(_ m: FontMapping, tabular: Bool, size: CGFloat) -> Typeface {
    // Optical size axis: 8 to 36 points. A few steps are enough.
    let optical: Float = m.optical ? (size < 11 ? 8 : size < 16 ? 13 : size < 26 ? 20 : 36) : 0
    let key = "\(m.families)/\(m.weight)/\(m.width)/\(m.italic)/\(m.stretch)/\(m.slant)/\(optical)/\(m.metrics.cap)/\(tabular)"
    lock.lock(); defer { lock.unlock() }
    if let t = loaded[key] { return t }
    func make(_ families: String) -> Typeface? {
      var names = Array(families.utf16) + [0]
      return names.withUnsafeMutableBufferPointer { p in
        var spec = SDFontSpec(
          families: p.baseAddress, weight: m.weight, width: m.width, optical: optical, italic: m.italic ? 1 : 0,
          stretch: m.stretch, slant: m.slant, capHeight: Float(m.metrics.cap), tabular: tabular ? 1 : 0)
        return Typeface(&spec)
      }
    }
    guard let t = make(m.families) ?? make("Segoe UI") ?? make("Arial") else { fatalError("CoreText: no usable font") }
    loaded[key] = t
    return t
  }
}

/// Open so that UIFont can be a subclass, which makes `uiFont as CTFont` and CTFont attributes work as on Apple's
/// systems. Members are prefixed with `ct` to leave UIFont's own names free.
open class CTFont: NSObject, @unchecked Sendable {
  public let ctSize: CGFloat
  public let ctPostScriptName: String
  public let ctFamilyName: String
  public let ctTabularDigits: Bool
  let mapping: FontMapping
  let face: Typeface

  /// An unknown name gives the system font, as CTFontCreateWithName substitutes one.
  public init(name: String, size: CGFloat) {
    ctSize = size > 0 ? size : 12
    ctPostScriptName = name
    ctFamilyName = String(name.split(separator: "-").first ?? "")
    ctTabularDigits = false
    mapping = FontMapping.named(name) ?? .system(weight: 400, italic: false)
    face = .load(mapping, tabular: false, size: ctSize)
  }

  /// `weight` is in UIFont.Weight units: -0.8 ultra light, 0 regular, 0.3 semibold, 0.4 bold, 0.56 heavy, 0.62 black.
  public init(
    systemSize size: CGFloat, weight: CGFloat = 0, italic: Bool = false, design: CTFontSystemDesign = .default,
    tabularDigits: Bool = false
  ) {
    ctSize = size > 0 ? size : 12
    let steps: [(CGFloat, Float, String)] = [
      (-0.7, 100, "Ultralight"), (-0.5, 200, "Thin"), (-0.2, 300, "Light"), (0.115, 400, "Regular"), (0.265, 500, "Medium"),
      (0.35, 600, "Semibold"), (0.48, 700, "Bold"), (0.59, 800, "Heavy"), (2, 900, "Black"),
    ]
    let step = steps.first { weight < $0.0 } ?? steps[3]
    ctFamilyName = ".AppleSystemUIFont"
    ctTabularDigits = tabularDigits
    switch design {
    case .monospaced:
      ctPostScriptName = ".SFMono-\(step.2)"
      mapping = FontMapping.named("Menlo-\(step.2)")!
    case .serif:
      ctPostScriptName = ".NewYork-\(step.2)"
      mapping = FontMapping.named("Georgia-\(step.2)")!
    case .default, .rounded:
      // Windows has no rounded interface face; the normal one is the closest in proportions.
      ctPostScriptName = (design == .rounded ? ".SFUIRounded-" : ".SFUI-") + step.2 + (italic ? "Italic" : "")
      mapping = .system(weight: step.1, italic: italic)
    }
    face = .load(mapping, tabular: tabularDigits, size: ctSize)
  }

  /// The same font at another size.
  public init(font: CTFont, size: CGFloat) {
    ctSize = size > 0 ? size : font.ctSize
    ctPostScriptName = font.ctPostScriptName; ctFamilyName = font.ctFamilyName; ctTabularDigits = font.ctTabularDigits
    mapping = font.mapping
    face = .load(mapping, tabular: ctTabularDigits, size: ctSize)
  }

  /// Whether `name` is an Apple font this module has a stand-in for. UIFont(name:size:) returns nil otherwise.
  public static func ctIsAvailable(_ name: String) -> Bool { FontMapping.named(name) != nil }

  public var ctTraits: CTFontSymbolicTraits {
    var t: CTFontSymbolicTraits = []
    if mapping.italic || mapping.slant != 0 { t.insert(.traitItalic) }
    if mapping.weight >= 600 { t.insert(.traitBold) }
    if mapping.stretch < 1 || mapping.width < 100 { t.insert(.traitCondensed) }
    if ctPostScriptName.contains("Menlo") || ctPostScriptName.contains("Mono") { t.insert(.traitMonoSpace) }
    return t
  }

  open override func isEqual(_ object: Any?) -> Bool {
    guard let o = object as? CTFont else { return false }
    return o === self || (o.ctSize == ctSize && o.face === face && o.ctPostScriptName == ctPostScriptName)
  }
  open override var hash: Int {
    var h = Hasher(); h.combine(ctSize); h.combine(ObjectIdentifier(face)); return h.finalize()
  }
}

public func CTFontCreateWithName(_ name: CFString, _ size: CGFloat, _ matrix: UnsafePointer<CGAffineTransform>?) -> CTFont {
  CTFont(name: name, size: size)
}
public func CTFontCreateCopyWithAttributes(
  _ font: CTFont, _ size: CGFloat, _ matrix: UnsafePointer<CGAffineTransform>?, _ attributes: CFDictionary?
) -> CTFont { CTFont(font: font, size: size) }

public func CTFontGetSize(_ font: CTFont) -> CGFloat { font.ctSize }
public func CTFontGetAscent(_ font: CTFont) -> CGFloat { font.mapping.metrics.ascent * font.ctSize }
public func CTFontGetDescent(_ font: CTFont) -> CGFloat { font.mapping.metrics.descent * font.ctSize }
public func CTFontGetLeading(_ font: CTFont) -> CGFloat { font.mapping.metrics.leading * font.ctSize }
public func CTFontGetCapHeight(_ font: CTFont) -> CGFloat { CGFloat(font.face.metrics.capHeight) * font.ctSize }
public func CTFontGetXHeight(_ font: CTFont) -> CGFloat { CGFloat(font.face.metrics.xHeight) * font.ctSize }
public func CTFontGetUnderlinePosition(_ font: CTFont) -> CGFloat { CGFloat(font.face.metrics.underline) * font.ctSize }
public func CTFontGetUnderlineThickness(_ font: CTFont) -> CGFloat { CGFloat(font.face.metrics.thickness) * font.ctSize }
public func CTFontGetSymbolicTraits(_ font: CTFont) -> CTFontSymbolicTraits { font.ctTraits }
public func CTFontCopyPostScriptName(_ font: CTFont) -> CFString { font.ctPostScriptName }
public func CTFontCopyFamilyName(_ font: CTFont) -> CFString { font.ctFamilyName }
