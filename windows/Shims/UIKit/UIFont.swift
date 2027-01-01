import Foundation

public final class UIFontDescriptor: NSObject, @unchecked Sendable {
  public struct SystemDesign: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let `default` = Self(rawValue: "default")
    public static let rounded = Self(rawValue: "rounded")
    public static let serif = Self(rawValue: "serif")
    public static let monospaced = Self(rawValue: "monospaced")
  }
  public struct SymbolicTraits: OptionSet, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let traitItalic = Self(rawValue: 1)
    public static let traitBold = Self(rawValue: 2)
    public static let traitExpanded = Self(rawValue: 32)
    public static let traitCondensed = Self(rawValue: 64)
    public static let traitMonoSpace = Self(rawValue: 1024)
  }
  enum Source {
    case name(String)
    case system(CGFloat, Bool, CTFontSystemDesign, Bool)
  }
  let source: Source
  public let pointSize: CGFloat
  init(_ source: Source, _ size: CGFloat) { (self.source, pointSize) = (source, size) }
  public convenience init(name: String, size: CGFloat) { self.init(.name(name), size) }

  public var postscriptName: String { UIFont(descriptor: self, size: pointSize).fontName }
  public var symbolicTraits: SymbolicTraits { SymbolicTraits(rawValue: UIFont(descriptor: self, size: pointSize).ctTraits.rawValue) }
  public func withSize(_ size: CGFloat) -> UIFontDescriptor { UIFontDescriptor(source, size) }
  public func withDesign(_ design: SystemDesign) -> UIFontDescriptor? {
    guard case .system(let w, let i, _, let t) = source else { return nil }
    let d: CTFontSystemDesign = design == .rounded ? .rounded : design == .serif ? .serif : design == .monospaced ? .monospaced : .default
    return UIFontDescriptor(.system(w, i, d, t), pointSize)
  }
  public func withSymbolicTraits(_ traits: SymbolicTraits) -> UIFontDescriptor? {
    guard case .system(let w, _, let d, let t) = source else { return nil }
    return UIFontDescriptor(
      .system(traits.contains(.traitBold) ? max(w, UIFont.Weight.bold.rawValue) : w, traits.contains(.traitItalic), d, t), pointSize)
  }
  public static func preferredFontDescriptor(withTextStyle style: UIFont.TextStyle) -> UIFontDescriptor {
    UIFont.preferredFont(forTextStyle: style).fontDescriptor
  }
}

public class UIFont: CTFont, @unchecked Sendable {
  public struct Weight: RawRepresentable, Hashable, Sendable {
    public let rawValue: CGFloat
    public init(rawValue: CGFloat) { self.rawValue = rawValue }
    public init(_ rawValue: CGFloat) { self.rawValue = rawValue }
    public static let ultraLight = Self(rawValue: -0.8)
    public static let thin = Self(rawValue: -0.6)
    public static let light = Self(rawValue: -0.4)
    public static let regular = Self(rawValue: 0)
    public static let medium = Self(rawValue: 0.23)
    public static let semibold = Self(rawValue: 0.3)
    public static let bold = Self(rawValue: 0.4)
    public static let heavy = Self(rawValue: 0.56)
    public static let black = Self(rawValue: 0.62)
  }
  public struct TextStyle: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let extraLargeTitle = Self(rawValue: "extraLargeTitle")
    public static let largeTitle = Self(rawValue: "largeTitle")
    public static let title1 = Self(rawValue: "title1")
    public static let title2 = Self(rawValue: "title2")
    public static let title3 = Self(rawValue: "title3")
    public static let headline = Self(rawValue: "headline")
    public static let subheadline = Self(rawValue: "subheadline")
    public static let body = Self(rawValue: "body")
    public static let callout = Self(rawValue: "callout")
    public static let footnote = Self(rawValue: "footnote")
    public static let caption1 = Self(rawValue: "caption1")
    public static let caption2 = Self(rawValue: "caption2")
  }

  private let source: UIFontDescriptor.Source

  private init(_ source: UIFontDescriptor.Source, _ size: CGFloat) {
    self.source = source
    switch source {
    case .name(let n): super.init(name: n, size: size)
    case .system(let w, let i, let d, let t): super.init(systemSize: size, weight: w, italic: i, design: d, tabularDigits: t)
    }
  }
  /// Nil for a font that has no stand-in, so that a caller's fallback applies.
  @_nonoverride public convenience init?(name fontName: String, size fontSize: CGFloat) {
    guard CTFont.ctIsAvailable(fontName) else { return nil }
    self.init(.name(fontName), fontSize)
  }
  public convenience init(descriptor: UIFontDescriptor, size: CGFloat) {
    self.init(descriptor.source, size > 0 ? size : descriptor.pointSize)
  }

  public class func systemFont(ofSize size: CGFloat) -> UIFont { systemFont(ofSize: size, weight: .regular) }
  public class func systemFont(ofSize size: CGFloat, weight: Weight) -> UIFont {
    UIFont(.system(weight.rawValue, false, .default, false), size)
  }
  public class func boldSystemFont(ofSize size: CGFloat) -> UIFont { systemFont(ofSize: size, weight: .bold) }
  public class func italicSystemFont(ofSize size: CGFloat) -> UIFont { UIFont(.system(0, true, .default, false), size) }
  public class func monospacedDigitSystemFont(ofSize size: CGFloat, weight: Weight) -> UIFont {
    UIFont(.system(weight.rawValue, false, .default, true), size)
  }
  public class func monospacedSystemFont(ofSize size: CGFloat, weight: Weight) -> UIFont {
    UIFont(.system(weight.rawValue, false, .monospaced, false), size)
  }
  public class func preferredFont(forTextStyle style: TextStyle) -> UIFont {
    let (size, weight): (CGFloat, Weight) =
      switch style {
      case .extraLargeTitle: (36, .bold)
      case .largeTitle: (34, .regular)
      case .title1: (28, .regular)
      case .title2: (22, .regular)
      case .title3: (20, .regular)
      case .headline: (17, .semibold)
      case .subheadline: (15, .regular)
      case .callout: (16, .regular)
      case .footnote: (13, .regular)
      case .caption1: (12, .regular)
      case .caption2: (11, .regular)
      default: (17, .regular)
      }
    return systemFont(ofSize: size, weight: weight)
  }
  public class var labelFontSize: CGFloat { 17 }
  public class var buttonFontSize: CGFloat { 18 }
  public class var smallSystemFontSize: CGFloat { 12 }
  public class var systemFontSize: CGFloat { 14 }

  public var fontName: String { ctPostScriptName }
  public var familyName: String { ctFamilyName }
  public var pointSize: CGFloat { ctSize }
  public var ascender: CGFloat { CTFontGetAscent(self) }
  public var descender: CGFloat { -CTFontGetDescent(self) }
  public var leading: CGFloat { CTFontGetLeading(self) }
  public var lineHeight: CGFloat { CTFontGetAscent(self) + CTFontGetDescent(self) }
  public var capHeight: CGFloat { CTFontGetCapHeight(self) }
  public var xHeight: CGFloat { CTFontGetXHeight(self) }
  public var fontDescriptor: UIFontDescriptor { UIFontDescriptor(source, ctSize) }
  public func withSize(_ size: CGFloat) -> UIFont { UIFont(source, size) }
}

/// Windows has no text size setting that maps onto Dynamic Type, so the standard size applies.
public final class UIFontMetrics: NSObject, @unchecked Sendable {
  public static let `default` = UIFontMetrics(forTextStyle: .body)
  nonisolated(unsafe) public static var _factor: CGFloat = 1
  public init(forTextStyle textStyle: UIFont.TextStyle) {}
  public func scaledValue(for value: CGFloat) -> CGFloat { value * Self._factor }
  public func scaledValue(for value: CGFloat, compatibleWith traits: UITraitCollection?) -> CGFloat { scaledValue(for: value) }
  public func scaledFont(for font: UIFont) -> UIFont { font.withSize(scaledValue(for: font.pointSize)) }
  public func scaledFont(for font: UIFont, maximumPointSize: CGFloat) -> UIFont {
    font.withSize(min(maximumPointSize, scaledValue(for: font.pointSize)))
  }
}
