@_exported import CoreGraphics
@_exported import CoreText
@_exported import Foundation
@_exported import QuartzCore

// MARK: - Insets

public struct UIEdgeInsets: Hashable, Sendable {
  public var top, left, bottom, right: CGFloat
  public static let zero = UIEdgeInsets()
  public init() { (top, left, bottom, right) = (0, 0, 0, 0) }
  public init(top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
    (self.top, self.left, self.bottom, self.right) = (top, left, bottom, right)
  }
}
public struct NSDirectionalEdgeInsets: Hashable, Sendable {
  public var top, leading, bottom, trailing: CGFloat
  public static let zero = NSDirectionalEdgeInsets()
  public init() { (top, leading, bottom, trailing) = (0, 0, 0, 0) }
  public init(top: CGFloat, leading: CGFloat, bottom: CGFloat, trailing: CGFloat) {
    (self.top, self.leading, self.bottom, self.trailing) = (top, leading, bottom, trailing)
  }
  var plain: UIEdgeInsets { UIEdgeInsets(top: top, left: leading, bottom: bottom, right: trailing) }
}
public struct UIOffset: Hashable, Sendable {
  public var horizontal, vertical: CGFloat
  public static let zero = UIOffset()
  public init() { (horizontal, vertical) = (0, 0) }
  public init(horizontal: CGFloat, vertical: CGFloat) { (self.horizontal, self.vertical) = (horizontal, vertical) }
}
public struct UIRectEdge: OptionSet, Hashable, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let top = Self(rawValue: 1)
  public static let left = Self(rawValue: 2)
  public static let bottom = Self(rawValue: 4)
  public static let right = Self(rawValue: 8)
  public static let all = Self(rawValue: 15)
}
public struct UIRectCorner: OptionSet, Hashable, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let topLeft = Self(rawValue: 1)
  public static let topRight = Self(rawValue: 2)
  public static let bottomLeft = Self(rawValue: 4)
  public static let bottomRight = Self(rawValue: 8)
  public static let allCorners = Self(rawValue: 15)
}
extension CGRect {
  public func inset(by i: UIEdgeInsets) -> CGRect {
    CGRect(x: origin.x + i.left, y: origin.y + i.top, width: width - i.left - i.right, height: height - i.top - i.bottom)
  }
}

// MARK: - Current context

/// The stack behind UIGraphicsGetCurrentContext, one for each thread.
final class ContextStack {
  enum Entry {
    case context(CGContext)
    case lazy(LazyLayerContext)
  }
  var entries = [Entry]()
  static var current: ContextStack {
    let d = Thread.current.threadDictionary
    if let s = d["UIKit.ContextStack"] as? ContextStack { return s }
    let s = ContextStack()
    d["UIKit.ContextStack"] = s
    return s
  }
  var top: CGContext? {
    switch entries.last {
    case .context(let c): return c
    case .lazy(let l): return l.context
    case nil: return nil
    }
  }
}

public func UIGraphicsGetCurrentContext() -> CGContext? { ContextStack.current.top }
public func UIGraphicsPushContext(_ context: CGContext) { ContextStack.current.entries.append(.context(context)) }
public func UIGraphicsPopContext() { _ = ContextStack.current.entries.popLast() }

public func UIRectFill(_ rect: CGRect) { UIGraphicsGetCurrentContext()?.fill(rect) }
public func UIRectFillUsingBlendMode(_ rect: CGRect, _ mode: CGBlendMode) {
  guard let c = UIGraphicsGetCurrentContext() else { return }
  c.saveGState()
  c.setBlendMode(mode)
  c.fill(rect)
  c.restoreGState()
}
public func UIRectFrame(_ rect: CGRect) { UIGraphicsGetCurrentContext()?.stroke(rect.insetBy(dx: 0.5, dy: 0.5), width: 1) }
public func UIRectClip(_ rect: CGRect) { UIGraphicsGetCurrentContext()?.clip(to: rect) }

/// A bitmap in which y grows downwards, in points.
func makeDrawingContext(_ bounds: CGRect, _ scale: CGFloat, opaque: Bool) -> CGContext? {
  let w = max(1, Int((bounds.width * scale - 0.001).rounded(.up))), h = max(1, Int((bounds.height * scale - 0.001).rounded(.up)))
  let alpha = opaque ? CGImageAlphaInfo.noneSkipFirst : .premultipliedFirst
  let info = CGBitmapInfo.byteOrder32Little.rawValue
  guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: alpha.rawValue | info)
    ?? CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | info)
  else { return nil }
  c.translateBy(x: 0, y: CGFloat(h))
  c.scaleBy(x: scale, y: -scale)
  c.setBaseCTM(c.ctm)
  c.translateBy(x: -bounds.minX, y: -bounds.minY)
  return c
}

nonisolated(unsafe) private var imageScales = [CGFloat]()
public func UIGraphicsBeginImageContextWithOptions(_ size: CGSize, _ opaque: Bool, _ scale: CGFloat) {
  let s = scale > 0 ? scale : ScreenInfo.scale
  guard let c = makeDrawingContext(CGRect(origin: .zero, size: size), s, opaque: opaque) else { return }
  imageScales.append(s)
  UIGraphicsPushContext(c)
}
public func UIGraphicsBeginImageContext(_ size: CGSize) { UIGraphicsBeginImageContextWithOptions(size, false, 1) }
public func UIGraphicsGetImageFromCurrentImageContext() -> UIImage? {
  UIGraphicsGetCurrentContext()?.makeImage().map { UIImage(cgImage: $0, scale: imageScales.last ?? 1, orientation: .up) }
}
public func UIGraphicsEndImageContext() {
  _ = imageScales.popLast()
  UIGraphicsPopContext()
}

// MARK: - Image renderer

open class UIGraphicsRendererFormat: NSObject {
  public internal(set) var bounds = CGRect.zero
  public class func `default`() -> Self { self.init() }
  public class func preferred() -> Self { self.init() }
  public required override init() { super.init() }
}
open class UIGraphicsImageRendererFormat: UIGraphicsRendererFormat {
  public enum Range: Int, Sendable { case automatic = -1, extended = 1, standard = 2, unspecified = 0 }
  public var scale = ScreenInfo.scale
  public var opaque = false
  public var preferredRange = Range.automatic
  public var prefersExtendedRange = false
  public required init() { super.init() }
}
open class UIGraphicsRendererContext: NSObject {
  public let cgContext: CGContext
  public let format: UIGraphicsRendererFormat
  init(_ c: CGContext, _ f: UIGraphicsRendererFormat) { (cgContext, format) = (c, f) }
  public func fill(_ rect: CGRect) { cgContext.fill(rect) }
  public func fill(_ rect: CGRect, blendMode: CGBlendMode) { UIRectFillUsingBlendMode(rect, blendMode) }
  public func stroke(_ rect: CGRect) { cgContext.stroke(rect.insetBy(dx: 0.5, dy: 0.5), width: 1) }
  public func clip(to rect: CGRect) { cgContext.clip(to: rect) }
}
public final class UIGraphicsImageRendererContext: UIGraphicsRendererContext {
  public var currentImage: UIImage {
    let s = (format as? UIGraphicsImageRendererFormat)?.scale ?? 1
    return cgContext.makeImage().map { UIImage(cgImage: $0, scale: s, orientation: .up) } ?? UIImage()
  }
}
open class UIGraphicsImageRenderer: NSObject {
  public typealias DrawingActions = (UIGraphicsImageRendererContext) -> Void
  public let format: UIGraphicsImageRendererFormat
  public let bounds: CGRect
  public init(bounds: CGRect, format: UIGraphicsImageRendererFormat) { (self.bounds, self.format) = (bounds, format) }
  public convenience init(bounds: CGRect) { self.init(bounds: bounds, format: UIGraphicsImageRendererFormat()) }
  public convenience init(size: CGSize) { self.init(bounds: CGRect(origin: .zero, size: size)) }
  public convenience init(size: CGSize, format: UIGraphicsImageRendererFormat) {
    self.init(bounds: CGRect(origin: .zero, size: size), format: format)
  }
  public func image(actions: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
    let s = format.scale > 0 ? format.scale : ScreenInfo.scale
    guard bounds.width > 0, bounds.height > 0, let c = makeDrawingContext(bounds, s, opaque: format.opaque) else { return UIImage() }
    UIGraphicsPushContext(c)
    actions(UIGraphicsImageRendererContext(c, format))
    UIGraphicsPopContext()
    return c.makeImage().map { UIImage(cgImage: $0, scale: s, orientation: .up) } ?? UIImage()
  }
  public func pngData(actions: (UIGraphicsImageRendererContext) -> Void) -> Data { image(actions: actions).pngData() ?? Data() }
  public func jpegData(withCompressionQuality quality: CGFloat, actions: (UIGraphicsImageRendererContext) -> Void) -> Data {
    image(actions: actions).jpegData(compressionQuality: quality) ?? Data()
  }
}

/// What the host told us about the display. Plain values, so that background drawing may read them.
enum ScreenInfo {
  nonisolated(unsafe) static var scale: CGFloat = 2
  nonisolated(unsafe) static var refreshRate = 60
  nonisolated(unsafe) static var size = CGSize(width: 1280, height: 720)
  nonisolated(unsafe) static var dark = true
}
