import Foundation

/// Textures for bitmaps that come from the CPU: backing stores, images, shape coverage and soft shadows.
final class Uploads {
  let device: MTLDevice
  private struct Entry {
    weak var image: CGImage?
    var texture: MTLTexture
  }
  private var images = [ObjectIdentifier: Entry]()
  private struct ShadowKey: Hashable {
    var path: CGPath
    var sigma: CGFloat
  }
  final class Shadow {
    let texture: MTLTexture
    let box: CGRect  // In layer coordinates
    var used = 0
    init(_ texture: MTLTexture, _ box: CGRect) { (self.texture, self.box) = (texture, box) }
  }
  private var shadows = [ShadowKey: Shadow]()
  private var scratch: CGContext?
  private var frame = 0
  private(set) var count = 0

  init(_ device: MTLDevice) { self.device = device }

  func sweep() {
    frame += 1
    guard frame % 64 == 0 else { return }
    images = images.filter { $0.value.image != nil }
    shadows = shadows.filter { frame - $0.value.used < 240 }
  }

  func make(_ w: Int, _ h: Int, _ bytes: UnsafeRawPointer, _ stride: Int, _ format: MTLPixelFormat = .bgra8Unorm)
    -> MTLTexture?
  {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
    d.usage = .shaderRead
    d.storageMode = .shared
    guard let t = device.makeTexture(descriptor: d) else { return nil }
    t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: bytes, bytesPerRow: stride)
    count += 1
    return t
  }

  func texture(_ b: BackingStore) -> MTLTexture? {
    if let t = b.texture { return t as? MTLTexture }
    guard let c = b.context, let p = c.data,
      let t = withExtendedLifetime(c, { make(b.width, b.height, p, c.bytesPerRow) })
    else { return nil }
    b.texture = t
    let (w, h) = (b.width, b.height)
    b.readback = { CGImage._read(t, w, h) }
    return t
  }

  func texture(_ image: CGImage) -> MTLTexture? {
    let id = ObjectIdentifier(image)
    if let e = images[id], e.image === image { return e.texture }
    let info = image.bitmapInfo
    let order = info.rawValue & CGBitmapInfo.byteOrderMask.rawValue
    var t: MTLTexture?
    if image.bitsPerPixel == 32, image.bitsPerComponent == 8, info.rawValue & 0xF00 == 0,
      order == 0 || order == CGBitmapInfo.byteOrder32Big.rawValue,
      image.alphaInfo == .premultipliedLast, image.colorSpace?.model == .rgb,
      image.colorSpace?.isWideGamutRGB != true, let data = image.dataProvider?.data,
      data.count >= image.bytesPerRow * image.height
    {
      t = data.withUnsafeBytes { make(image.width, image.height, $0.baseAddress!, image.bytesPerRow, .rgba8Unorm) }
    } else {
      let data = image.premultipliedRGBA()
      t = data.withUnsafeBytes { make(image.width, image.height, $0.baseAddress!, image.width * 4, .rgba8Unorm) }
    }
    if let t { images[id] = Entry(image: image, texture: t) }
    return t
  }

  /// A cleared context of at least this size, in which y grows downwards from the first row.
  private func canvas(_ w: Int, _ h: Int) -> CGContext? {
    if scratch.map({ $0.width < w || $0.height < h }) ?? true {
      let side = { (n: Int, old: Int) in max((n + 255) / 256 * 256, old) }
      scratch = makeBitmapContext(side(w, scratch?.width ?? 0), side(h, scratch?.height ?? 0))
    }
    guard let c = scratch else { return nil }
    c.clear(CGRect(x: 0, y: CGFloat(c.height - h), width: CGFloat(w), height: CGFloat(h)))
    return c
  }

  /// White ink on nothing. `box` is in the coordinates that `draw` uses, and lands on the first pixels.
  func coverage(_ box: CGRect, _ scale: CGFloat, _ draw: (CGContext) -> Void) -> MTLTexture? {
    let w = Int((box.width * scale).rounded()), h = Int((box.height * scale).rounded())
    guard w > 0, h > 0, w <= 16384, h <= 16384, let c = canvas(w, h) else { return nil }
    c.saveGState()
    c.translateBy(x: 0, y: CGFloat(c.height))
    c.scaleBy(x: scale, y: -scale)
    c.translateBy(x: -box.minX, y: -box.minY)
    c.clip(to: box)
    c.setFillColor(.white)
    c.setStrokeColor(.white)
    draw(c)
    c.restoreGState()
    guard let p = c.data else { return nil }
    return withExtendedLifetime(c) { make(w, h, p, c.bytesPerRow) }
  }

  /// Rasterises a shape's fill and stroke when it has none at this size.
  /// `visible` bounds what very large shapes keep.
  func prepare(_ r: ShapeRaster, scale wanted: CGFloat, visible: CGRect) {
    // While a shape is being scaled it keeps its bitmap. It is made anew once the size holds still.
    let steady = abs(r.lastScale - wanted) < 1e-4 * wanted
    r.lastScale = wanted
    let ratio = r.scale > 0 ? r.scale / wanted : 0
    let clipped = !r.fillBox.isNull && r.clip.map { !$0.contains(visible.intersection(r.whole)) } ?? false
    if !clipped, abs(ratio - 1) < 1e-4 || (!steady && ratio > 0.6 && ratio < 1.7) { return }
    r.scale = wanted
    (r.fill, r.stroke, r.clip) = (nil, nil, nil)
    (r.fillBox, r.strokeBox) = (.null, .null)
    let st = r.state
    guard let path = st.path else { return }
    func snap(_ b: CGRect) -> CGRect {
      var b = b
      if b.width * b.height * wanted * wanted > 3_000_000 {
        r.whole = b
        let keep = visible.insetBy(dx: -visible.width * 0.1, dy: -visible.height * 0.1)
        b = b.intersection(keep)
        r.clip = keep
        if b.isNull { return b }
      }
      let x0 = (b.minX * wanted - 1).rounded(.down), y0 = (b.minY * wanted - 1).rounded(.down)
      let x1 = (b.maxX * wanted + 1).rounded(.up), y1 = (b.maxY * wanted + 1).rounded(.up)
      return CGRect(x: x0 / wanted, y: y0 / wanted, width: (x1 - x0) / wanted, height: (y1 - y0) / wanted)
    }
    if st.fillColor != nil, !path.isRect(nil) {
      let b = path.boundingBoxOfPath
      if !b.isNull, b.width > 0, b.height > 0 {
        r.fillBox = snap(b)
        r.fill = coverage(r.fillBox, wanted) { c in
          c.addPath(path)
          c.fillPath(using: st.fillRule == .evenOdd ? .evenOdd : .winding)
        }
      }
    }
    if st.strokeColor != nil, st.lineWidth > 0, let line = r.outline {
      let b = line.boundingBoxOfPath
      if !b.isNull {
        r.strokeBox = snap(b.insetBy(dx: -r.reach, dy: -r.reach))
        r.stroke = coverage(r.strokeBox, wanted) { r.paintStroke($0, line) }
      }
    }
  }

  /// A blurred silhouette, kept small because a blur holds no detail.
  private func soften(_ box: CGRect, _ sigma: CGFloat, _ scale: CGFloat, _ draw: (CGContext) -> Void) -> Shadow? {
    let s = min(scale, sigma > 0 ? 4 / sigma : scale)
    let pad = sigma * 3 + 1 / s
    let b = box.insetBy(dx: -pad, dy: -pad)
    let w = Int((b.width * s).rounded(.up)), h = Int((b.height * s).rounded(.up))
    guard w > 0, h > 0, w <= 4096, h <= 4096, let c = canvas(w, h) else { return nil }
    let whole = CGRect(x: b.minX, y: b.minY, width: CGFloat(w) / s, height: CGFloat(h) / s)
    c.saveGState()
    c.translateBy(x: 0, y: CGFloat(c.height))
    c.scaleBy(x: s, y: -s)
    c.translateBy(x: -whole.minX, y: -whole.minY)
    c.setFillColor(.white)
    draw(c)
    c.restoreGState()
    guard let p = c.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
    var a = [Float](repeating: 0, count: w * h)
    let stride = c.bytesPerRow
    withExtendedLifetime(c) {
      for y in 0..<h {
        let row = p + y * stride + 3
        for x in 0..<w { a[y * w + x] = Float(row[x * 4]) }
      }
    }
    gaussian(&a, w, h, Float(sigma * s))
    var out = [UInt8](repeating: 0, count: w * h * 4)
    for i in 0..<w * h {
      let v = UInt8(min(255, a[i] + 0.5))
      (out[i * 4], out[i * 4 + 1], out[i * 4 + 2], out[i * 4 + 3]) = (v, v, v, v)
    }
    return make(w, h, out, w * 4).map { Shadow($0, whole) }
  }
  func shadow(_ path: CGPath, sigma: CGFloat, scale: CGFloat) -> Shadow? {
    let key = ShadowKey(path: path, sigma: sigma)
    if let s = shadows[key] {
      s.used = frame
      return s
    }
    let b = path.boundingBoxOfPath
    guard !b.isNull, b.width > 0 || b.height > 0 else { return nil }
    let s = soften(b, sigma, scale) { c in
      c.addPath(path)
      c.fillPath()
    }
    s?.used = frame
    shadows[key] = s
    return s
  }
  /// The shadow of a layer's own bitmap, made while that bitmap is still in memory. Nil sends it to the GPU.
  func shadow(_ b: BackingStore, in place: CGRect, sigma: CGFloat) -> Shadow? {
    if let (s, key) = b.shadow as? (Shadow, ShadowPlace), key == ShadowPlace(box: place, sigma: sigma) { return s }
    guard let image = b.image else { return nil }
    let s = soften(place, sigma, b.scale) { c in
      c.translateBy(x: place.minX, y: place.maxY)
      c.scaleBy(x: 1, y: -1)
      c.draw(image, in: CGRect(origin: .zero, size: place.size))
    }
    if let s { b.shadow = (s, ShadowPlace(box: place, sigma: sigma)) }
    return s
  }
  struct ShadowPlace: Equatable {
    var box: CGRect
    var sigma: CGFloat
  }
}

/// A true Gaussian in two passes. The images are small and the radius is at most a dozen pixels.
func gaussian(_ a: inout [Float], _ w: Int, _ h: Int, _ sigma: Float) {
  guard sigma > 0.05 else { return }
  let n = Int((sigma * 3).rounded(.up))
  var k = (0...n).map { exp(-Float($0 * $0) / (2 * sigma * sigma)) }
  let sum = k[0] + 2 * k.dropFirst().reduce(0, +)
  k = k.map { $0 / sum }
  var b = [Float](repeating: 0, count: w * h)
  a.withUnsafeMutableBufferPointer { a in
    b.withUnsafeMutableBufferPointer { b in
      for y in 0..<h {
        for x in 0..<w {
          var s = a[y * w + x] * k[0]
          for i in 1...n {
            if x >= i { s += a[y * w + x - i] * k[i] }
            if x + i < w { s += a[y * w + x + i] * k[i] }
          }
          b[y * w + x] = s
        }
      }
      for y in 0..<h {
        for x in 0..<w { a[y * w + x] = b[y * w + x] * k[0] }
        for i in 1...n {
          if y >= i { for x in 0..<w { a[y * w + x] += b[(y - i) * w + x] * k[i] } }
          if y + i < h { for x in 0..<w { a[y * w + x] += b[(y + i) * w + x] * k[i] } }
        }
      }
    }
  }
}

extension CGImage {
  /// Copies a BGRA or RGBA texture back to the CPU. For debugging and for redrawing an old picture.
  static func _read(_ t: MTLTexture, _ w: Int, _ h: Int) -> CGImage? {
    var bytes = Data(count: w * h * 4)
    bytes.withUnsafeMutableBytes {
      t.getBytes($0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    }
    let bgra = t.pixelFormat == .bgra8Unorm || t.pixelFormat == .bgra8Unorm_srgb
    let info = bgra
      ? CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
      : CGImageAlphaInfo.premultipliedLast.rawValue
    guard let p = CGDataProvider(data: bytes) else { return nil }
    return CGImage(
      width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: info), provider: p, decode: nil,
      shouldInterpolate: true, intent: .defaultIntent)
  }
}
