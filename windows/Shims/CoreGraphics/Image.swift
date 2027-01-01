import CGNative
import Foundation

public enum CGImageAlphaInfo: UInt32, Sendable {
  case none, premultipliedLast, premultipliedFirst, last, first, noneSkipLast, noneSkipFirst, alphaOnly
}
public enum CGImageByteOrderInfo: UInt32, Sendable {
  case orderMask = 0x7000
  case orderDefault = 0
  case order16Little = 0x1000
  case order32Little = 0x2000
  case order16Big = 0x3000
  case order32Big = 0x4000
}
public struct CGBitmapInfo: OptionSet, Hashable, Sendable {
  public let rawValue: UInt32
  public init(rawValue: UInt32) { self.rawValue = rawValue }
  public static let alphaInfoMask = CGBitmapInfo(rawValue: 0x1F)
  public static let floatInfoMask = CGBitmapInfo(rawValue: 0xF00)
  public static let floatComponents = CGBitmapInfo(rawValue: 0x100)
  public static let byteOrderMask = CGBitmapInfo(rawValue: 0x7000)
  public static let byteOrderDefault = CGBitmapInfo([])
  public static let byteOrder16Little = CGBitmapInfo(rawValue: 0x1000)
  public static let byteOrder32Little = CGBitmapInfo(rawValue: 0x2000)
  public static let byteOrder16Big = CGBitmapInfo(rawValue: 0x3000)
  public static let byteOrder32Big = CGBitmapInfo(rawValue: 0x4000)
  var alpha: CGImageAlphaInfo? { CGImageAlphaInfo(rawValue: rawValue & 0x1F) }
}

/// The memory layouts the backend understands.
struct PixelLayout {
  var format: Int32, alpha: Int32
  init?(bitsPerComponent: Int, bitsPerPixel: Int, gray: Bool, info: CGBitmapInfo) {
    guard bitsPerComponent == 8, !info.contains(.floatComponents), let a = info.alpha else { return nil }
    if bitsPerPixel == 8 {
      guard a == .none || a == .alphaOnly else { return nil }
      format = Int32(a == .alphaOnly ? SDFormatAlpha : SDFormatGray)
      alpha = Int32(a == .alphaOnly ? SDAlphaPremultiplied : SDAlphaNone)
      return
    }
    guard bitsPerPixel == 32, !gray else { return nil }
    let little = info.rawValue & 0x7000 == 0x2000
    switch a {
    case .premultipliedLast, .last, .noneSkipLast, .none: format = Int32(little ? SDFormatABGR : SDFormatRGBA)
    case .premultipliedFirst, .first, .noneSkipFirst: format = Int32(little ? SDFormatBGRA : SDFormatARGB)
    case .alphaOnly: return nil
    }
    switch a {
    case .premultipliedLast, .premultipliedFirst: alpha = Int32(SDAlphaPremultiplied)
    case .last, .first: alpha = Int32(SDAlphaStraight)
    default: alpha = Int32(SDAlphaNone)
    }
  }
}

public typealias CGDataProviderReleaseDataCallback =
  @convention(c) (UnsafeMutableRawPointer?, UnsafeRawPointer, Int) -> Void

public final class CGDataProvider: @unchecked Sendable {
  private let bytes: Data
  public var data: CFData? { bytes }
  public init?(data: CFData) { bytes = data }
  public init?(url: CFURL) {
    guard let d = try? Data(contentsOf: url) else { return nil }
    bytes = d
  }
  public init?(filename: String) {
    guard let d = FileManager.default.contents(atPath: filename) else { return nil }
    bytes = d
  }
  public init?(
    dataInfo info: UnsafeMutableRawPointer?, data: UnsafeRawPointer, size: Int,
    releaseData: CGDataProviderReleaseDataCallback
  ) {
    bytes = Data(bytes: data, count: size)
    releaseData(info, data, size)
  }
}

public final class CGImage: Hashable, @unchecked Sendable {
  public let width, height, bitsPerComponent, bitsPerPixel, bytesPerRow: Int
  public let colorSpace: CGColorSpace?
  public let bitmapInfo: CGBitmapInfo
  public let shouldInterpolate: Bool
  public let renderingIntent: CGColorRenderingIntent
  public var alphaInfo: CGImageAlphaInfo { bitmapInfo.alpha ?? .none }
  public var byteOrderInfo: CGImageByteOrderInfo { CGImageByteOrderInfo(rawValue: bitmapInfo.rawValue & 0x7000) ?? .orderDefault }
  public var isMask: Bool { false }
  /// Type identifier the image was decoded from, if any.
  public internal(set) var utType: CFString?

  let storage: Data
  let offset: Int
  let layout: PixelLayout
  private let lock = NSLock()
  private var native: OpaquePointer?

  init(
    width: Int, height: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace?, info: CGBitmapInfo,
    layout: PixelLayout, storage: Data, offset: Int = 0, interpolate: Bool, intent: CGColorRenderingIntent = .defaultIntent
  ) {
    self.width = width; self.height = height; bitsPerComponent = 8
    self.bitsPerPixel = bitsPerPixel; self.bytesPerRow = bytesPerRow
    colorSpace = space; bitmapInfo = info; shouldInterpolate = interpolate; renderingIntent = intent
    self.layout = layout; self.storage = storage; self.offset = offset
  }

  public convenience init?(
    width: Int, height: Int, bitsPerComponent: Int, bitsPerPixel: Int, bytesPerRow: Int, space: CGColorSpace,
    bitmapInfo: CGBitmapInfo, provider: CGDataProvider, decode: UnsafePointer<CGFloat>?, shouldInterpolate: Bool,
    intent: CGColorRenderingIntent
  ) {
    guard width > 0, height > 0, decode == nil, let data = provider.data,
      let layout = PixelLayout(
        bitsPerComponent: bitsPerComponent, bitsPerPixel: bitsPerPixel, gray: space.isGray, info: bitmapInfo),
      bytesPerRow >= width * bitsPerPixel / 8,
      data.count >= bytesPerRow * (height - 1) + width * bitsPerPixel / 8
    else { return nil }
    self.init(
      width: width, height: height, bitsPerPixel: bitsPerPixel, bytesPerRow: bytesPerRow, space: space,
      info: bitmapInfo, layout: layout, storage: data, interpolate: shouldInterpolate, intent: intent)
  }

  /// Premultiplied RGBA, tightly packed unless `bytesPerRow` is given. Not in Apple's API: used by the decoders.
  public convenience init?(
    premultipliedRGBA data: Data, width: Int, height: Int, bytesPerRow: Int? = nil, opaque: Bool = false,
    utType: String? = nil
  ) {
    let row = bytesPerRow ?? width * 4
    let info = CGBitmapInfo(rawValue: (opaque ? CGImageAlphaInfo.noneSkipLast : .premultipliedLast).rawValue)
    guard width > 0, height > 0, row >= width * 4, data.count >= row * (height - 1) + width * 4,
      let layout = PixelLayout(bitsPerComponent: 8, bitsPerPixel: 32, gray: false, info: info)
    else { return nil }
    self.init(
      width: width, height: height, bitsPerPixel: 32, bytesPerRow: row, space: .srgbSpace, info: info,
      layout: layout, storage: data, interpolate: true)
    self.utType = utType
  }

  deinit { if let native { SDImageDestroy(native) } }

  /// The image's own bytes, rows `bytesPerRow` apart.
  public var dataProvider: CGDataProvider? {
    let count = bytesPerRow * (height - 1) + width * bitsPerPixel / 8
    if offset == 0 && storage.count <= bytesPerRow * height { return CGDataProvider(data: storage) }
    let start = storage.startIndex + offset
    return CGDataProvider(data: storage.subdata(in: start..<start + count))
  }

  /// The image as premultiplied RGBA with no row padding. Not in Apple's API: for texture uploads and encoders.
  public func premultipliedRGBA() -> Data {
    var out = Data(count: width * height * 4)
    out.withUnsafeMutableBytes { to in
      withPixels { from in
        SDConvertToRGBA(from, Int32(width), Int32(height), Int32(bytesPerRow), layout.format, layout.alpha, to.baseAddress, Int32(width * 4))
      }
    }
    return out
  }

  func withPixels<T>(_ body: (UnsafeRawPointer) -> T) -> T {
    storage.withUnsafeBytes { body($0.baseAddress! + offset) }
  }

  /// Backend image, made on first use. The image owns it.
  func backend() -> OpaquePointer? {
    lock.lock(); defer { lock.unlock() }
    if let native { return native }
    // Wide gamut and linear data are converted here; everything else is sRGB already.
    if let space = colorSpace, space.kind == .p3 || space.kind == .linear || space.kind == .linearGray {
      var rgba = premultipliedRGBA()
      Self.convert(&rgba, from: space)
      native = rgba.withUnsafeBytes { SDImageCreateRGBA($0.baseAddress!, Int32(width), Int32(height), Int32(width * 4)) }
    } else {
      native = withPixels {
        SDImageCreate($0, Int32(width), Int32(height), Int32(bytesPerRow), layout.format, layout.alpha)
      }
    }
    return native
  }

  private static func convert(_ rgba: inout Data, from space: CGColorSpace) {
    rgba.withUnsafeMutableBytes { p in
      var last: UInt32?
      var mapped: UInt32 = 0
      let words = p.bindMemory(to: UInt32.self)
      for i in words.indices {
        let v = words[i]
        if v != last {
          last = v
          let a = CGFloat(v >> 24)
          if a == 0 { mapped = 0 } else {
            let c = [CGFloat(v & 255) / a, CGFloat(v >> 8 & 255) / a, CGFloat(v >> 16 & 255) / a]
            let (r, g, b) = space.toSRGB(space.isGray ? [c[0]] : c)
            func q(_ x: CGFloat) -> UInt32 { UInt32((min(1, max(0, x)) * a).rounded()) }
            mapped = q(r) | q(g) << 8 | q(b) << 16 | v & 0xff00_0000
          }
        }
        words[i] = mapped
      }
    }
  }

  public func copy() -> CGImage? { self }
  public func copy(colorSpace: CGColorSpace) -> CGImage? {
    guard colorSpace.isGray == (self.colorSpace?.isGray ?? false) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerPixel: bitsPerPixel, bytesPerRow: bytesPerRow, space: colorSpace,
      info: bitmapInfo, layout: layout, storage: storage, offset: offset, interpolate: shouldInterpolate)
  }

  /// Top-left origin, in pixels. Shares the original's memory.
  public func cropping(to rect: CGRect) -> CGImage? {
    let r = rect.integral.intersection(CGRect(x: 0, y: 0, width: width, height: height))
    guard !r.isNull, r.width >= 1, r.height >= 1 else { return nil }
    return CGImage(
      width: Int(r.width), height: Int(r.height), bitsPerPixel: bitsPerPixel, bytesPerRow: bytesPerRow,
      space: colorSpace, info: bitmapInfo, layout: layout, storage: storage,
      offset: offset + Int(r.minY) * bytesPerRow + Int(r.minX) * bitsPerPixel / 8, interpolate: shouldInterpolate,
      intent: renderingIntent)
  }

  /// True when the image itself carries coverage, so a mask made from it uses alpha and not brightness.
  var hasAlpha: Bool { layout.alpha != Int32(SDAlphaNone) }

  public static func == (a: CGImage, b: CGImage) -> Bool { a === b }
  public func hash(into hasher: inout Hasher) { hasher.combine(ObjectIdentifier(self)) }
}
