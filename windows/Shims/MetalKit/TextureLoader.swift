@_exported import CoreGraphics
@_exported import Metal
@_exported import simd

public let MTKTextureLoaderErrorDomain = "MTKTextureLoaderErrorDomain"

/// Loads pictures the way MetalKit does: channels as they are in the file, with alpha not multiplied, and
/// .SRGB choosing between the two kinds of one format. Files are decoded by Windows Imaging.
public class MTKTextureLoader {
  public struct Option: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let SRGB = Self(rawValue: "MTKTextureLoaderOptionSRGB")
    public static let generateMipmaps = Self(rawValue: "MTKTextureLoaderOptionGenerateMipmaps")
    public static let allocateMipmaps = Self(rawValue: "MTKTextureLoaderOptionAllocateMipmaps")
    public static let textureUsage = Self(rawValue: "MTKTextureLoaderOptionTextureUsage")
    public static let textureStorageMode = Self(rawValue: "MTKTextureLoaderOptionTextureStorageMode")
    public static let textureCPUCacheMode = Self(rawValue: "MTKTextureLoaderOptionTextureCPUCacheMode")
    public static let origin = Self(rawValue: "MTKTextureLoaderOptionOrigin")
  }
  public struct Origin: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let topLeft = Self(rawValue: "MTKTextureLoaderOriginTopLeft")
    public static let bottomLeft = Self(rawValue: "MTKTextureLoaderOriginBottomLeft")
    public static let flippedVertically = Self(rawValue: "MTKTextureLoaderOriginFlippedVertically")
  }
  public typealias Callback = (MTLTexture?, Error?) -> Void

  public let device: MTLDevice
  public init(device: MTLDevice) { self.device = device }

  public func newTexture(URL url: URL, options: [Option: Any]? = nil) throws -> MTLTexture {
    guard url.isFileURL, let image = MetalImage(path: url.path) else { throw Self.error("\(url.path) cannot be read as a picture") }
    return try make(image.width, image.height, image.channels, image.bytes, options, url.lastPathComponent)
  }
  public func newTexture(data: Data, options: [Option: Any]? = nil) throws -> MTLTexture {
    guard let image = MetalImage(data: data) else { throw Self.error("The data is not a picture") }
    return try make(image.width, image.height, image.channels, image.bytes, options, nil)
  }
  /// Takes the image's bytes as they are, so a picture from a graphics context stays premultiplied.
  public func newTexture(cgImage: CGImage, options: [Option: Any]? = nil) throws -> MTLTexture {
    guard let pixels = Self.pixels(cgImage) else { throw Self.error("The CGImage has a layout that is not supported") }
    return try make(cgImage.width, cgImage.height, 4, pixels, options, nil)
  }
  public func newTexture(URL url: URL, options: [Option: Any]? = nil, completionHandler: @escaping Callback) {
    later(completionHandler) { try self.newTexture(URL: url, options: options) }
  }
  public func newTexture(data: Data, options: [Option: Any]? = nil, completionHandler: @escaping Callback) {
    later(completionHandler) { try self.newTexture(data: data, options: options) }
  }
  public func newTexture(cgImage: CGImage, options: [Option: Any]? = nil, completionHandler: @escaping Callback) {
    later(completionHandler) { try self.newTexture(cgImage: cgImage, options: options) }
  }

  private func later(_ done: @escaping Callback, _ work: @escaping () throws -> MTLTexture) {
    nonisolated(unsafe) let (done, work) = (done, work)
    DispatchQueue.global(qos: .userInitiated).async {
      do { done(try work(), nil) } catch { done(nil, error) }
    }
  }
  private static func error(_ text: String) -> NSError {
    NSError(domain: MTKTextureLoaderErrorDomain, code: 0, userInfo: [NSLocalizedDescriptionKey: text])
  }

  private func make(_ w: Int, _ h: Int, _ channels: Int, _ bytes: Data, _ options: [Option: Any]?, _ label: String?) throws -> MTLTexture {
    func flag(_ o: Option) -> Bool? { options?[o].flatMap { $0 as? Bool ?? ($0 as? NSNumber)?.boolValue } }
    func number(_ o: Option) -> UInt? { options?[o].flatMap { $0 as? UInt ?? ($0 as? Int).map(UInt.init) ?? ($0 as? NSNumber)?.uintValue } }
    let fill = flag(.generateMipmaps) ?? false
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: flag(.SRGB) ?? true ? .rgba8Unorm_srgb : .rgba8Unorm, width: w, height: h,
                                                     mipmapped: fill || flag(.allocateMipmaps) ?? false)
    d.usage = number(.textureUsage).map(MTLTextureUsage.init(rawValue:)) ?? .shaderRead
    d.storageMode = number(.textureStorageMode).flatMap(MTLStorageMode.init(rawValue:)) ?? .shared
    guard let t = device.makeTexture(descriptor: d) else { throw Self.error("No texture of \(w) x \(h) texels") }
    t.label = label
    var pixels = bytes
    if channels == 1 {
      pixels = Data(count: w * h * 4)
      pixels.withUnsafeMutableBytes { to in bytes.withUnsafeBytes { from in
        let to = to.bindMemory(to: UInt32.self)
        for i in 0..<w * h { to[i] = UInt32(from[i]) * 0x010101 | 0xff00_0000 }
      } }
    }
    let origin = options?[.origin] as? Origin ?? (options?[.origin] as? String).map(Origin.init(rawValue:))
    if origin == .bottomLeft || origin == .flippedVertically {
      var turned = Data(capacity: w * h * 4)
      for y in (0..<h).reversed() { turned.append(pixels.subdata(in: pixels.startIndex + y * w * 4..<pixels.startIndex + (y + 1) * w * 4)) }
      pixels = turned
    }
    pixels.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 4) }
    if fill, t.mipmapLevelCount > 1 { metalMakeMipmaps(t) }
    return t
  }

  /// RGBA in rows without padding.
  private static func pixels(_ image: CGImage) -> Data? {
    guard image.bitsPerComponent == 8, image.width > 0, image.height > 0, let data = image.dataProvider?.data as Data? else { return nil }
    let (w, h, row, size) = (image.width, image.height, image.bytesPerRow, image.bitsPerPixel / 8), kind = image.alphaInfo
    guard size == 1 || size == 4, data.count >= row * (h - 1) + w * size else { return nil }
    // Places of red, green, blue and alpha in memory.
    var at = [0, 1, 2, 3]
    if [.premultipliedFirst, .first, .noneSkipFirst].contains(kind) { at = [1, 2, 3, 0] }
    if size == 4, image.bitmapInfo.rawValue & 0x7000 == 0x2000 { at = at.map { 3 - $0 } }
    let opaque = [.none, .noneSkipFirst, .noneSkipLast].contains(kind)
    var out = Data(count: w * h * 4)
    out.withUnsafeMutableBytes { to in data.withUnsafeBytes { from in
      if size == 4, at == [0, 1, 2, 3], !opaque {
        for y in 0..<h { memcpy(to.baseAddress! + y * w * 4, from.baseAddress! + y * row, w * 4) }
        return
      }
      for y in 0..<h { for x in 0..<w {
        let p = y * row + x * size, q = (y * w + x) * 4
        if size == 1 {
          let v = from[p]
          (to[q], to[q + 1], to[q + 2], to[q + 3]) = kind == .alphaOnly ? (0, 0, 0, v) : (v, v, v, 255)
        } else {
          (to[q], to[q + 1], to[q + 2], to[q + 3]) = (from[p + at[0]], from[p + at[1]], from[p + at[2]], opaque ? 255 : from[p + at[3]])
        }
      } }
    } }
    return out
  }
}
