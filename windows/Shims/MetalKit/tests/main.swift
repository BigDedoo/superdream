// Checks MetalKit against a window tree without a window. tests/build.py links it, with a small stand-in for UIKit if asked.
import Foundation
import ImageIO
import MetalKit

var failures = 0, checks = 0
func check(_ good: Bool, _ what: String) { checks += 1; if !good { failures += 1; print("FAILED: \(what)") } }
// MetalKit re-exports simd (as on Apple platforms).
let simdCheck: simd_float4x4 = simd_float4x4(simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0)))
check(simd_length(simdCheck.columns.0) == 1, "simd re-exported by MetalKit")
let device = MTLCreateSystemDefaultDevice()!, queue = device.makeCommandQueue()!, loader = MTKTextureLoader(device: device)
func texel(_ t: MTLTexture, _ x: Int, _ y: Int, _ level: Int = 0) -> [UInt8] {
  var v = [UInt8](repeating: 0, count: 4)
  t.getBytes(&v, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: level)
  return v
}

// A picture with half transparent colour, written by our own encoder.
let path = NSTemporaryDirectory() + "metalkit-test.png", url = URL(fileURLWithPath: path)
let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 4, height: 4, mipmapped: false)
let source = device.makeTexture(descriptor: d)!
var bytes = [UInt8]()
for y in 0..<4 { for x in 0..<4 { bytes += [(x + y) % 2 == 0 ? 255 : 0, 200, UInt8(y * 60), y == 0 ? 128 : 255] } }
source.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, withBytes: bytes, bytesPerRow: 16)
check(metalSavePNG(source, to: path, alpha: true), "write")

let a = try loader.newTexture(URL: url, options: [.SRGB: true, .generateMipmaps: true, .textureStorageMode: MTLStorageMode.private.rawValue, .textureUsage: MTLTextureUsage.shaderRead.rawValue])
check(a.pixelFormat == .rgba8Unorm_srgb && a.mipmapLevelCount == 3 && a.storageMode == .private && a.usage == .shaderRead, "options")
check(texel(a, 0, 0) == [255, 200, 0, 128] && texel(a, 1, 2) == [0, 200, 120, 255], "alpha is not multiplied: \(texel(a, 0, 0)) \(texel(a, 1, 2))")
check(abs(Int(texel(a, 0, 0, 2)[0]) - 188) < 3, "mips in linear light: \(texel(a, 0, 0, 2))")
let b = try loader.newTexture(URL: url, options: [.SRGB: false, .generateMipmaps: true])
check(b.pixelFormat == .rgba8Unorm && abs(Int(texel(b, 0, 0, 2)[0]) - 128) < 3, "linear: \(texel(b, 0, 0, 2))")
let c = try loader.newTexture(data: try Data(contentsOf: url), options: [.origin: MTKTextureLoader.Origin.bottomLeft])
check(c.mipmapLevelCount == 1 && texel(c, 0, 3) == [255, 200, 0, 128], "turned over")
check((try? loader.newTexture(URL: url.appendingPathExtension("no"), options: nil)) == nil, "a missing file throws")

let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
context.setFillColor(CGColor(red: 1, green: 0.5, blue: 0, alpha: 0.5))
context.fill(CGRect(x: 0, y: 2, width: 4, height: 2))
let image = context.makeImage()!, e = try loader.newTexture(cgImage: image, options: [.SRGB: false, .origin: MTKTextureLoader.Origin.topLeft])
check(abs(Int(texel(e, 1, 0)[0]) - 128) < 2 && abs(Int(texel(e, 1, 0)[1]) - 64) < 2 && texel(e, 1, 3) == [0, 0, 0, 0], "CGImage, premultiplied, first row on top: \(texel(e, 1, 0)) \(texel(e, 1, 3))")
let decoded = CGImageSourceCreateImageAtIndex(CGImageSourceCreateWithURL(url as CFURL, nil)!, 0, nil)!
let f = try loader.newTexture(cgImage: decoded, options: [.SRGB: true])
print("a CGImage from a PNG gives \(texel(f, 0, 0)), alpha info \(decoded.alphaInfo)")
DispatchQueue.concurrentPerform(iterations: 64) { _ in
  if (try? loader.newTexture(URL: url, options: [.generateMipmaps: true])).map({ texel($0, 0, 0) }) != [255, 200, 0, 128] { check(false, "threads") }
}
try? FileManager.default.removeItem(at: url)

@MainActor final class Painter: MTKViewDelegate {
  var sizes = [CGSize](), frames = 0, last: MTLTexture?, shown = 0
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
    check(view.drawableSize == size, "drawableSize updated before delegate callback")
    sizes.append(size)
  }
  func draw(in view: MTKView) {
    guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let b = queue.makeCommandBuffer(), let e = b.makeRenderCommandEncoder(descriptor: pass) else { return check(false, "a frame") }
    check(drawable === view.currentDrawable, "one drawable a frame")
    e.endEncoding()
    b.present(drawable); b.commit(); b.waitUntilCompleted()
    (frames, last) = (frames + 1, drawable.texture)
  }
}
@MainActor func views() {
  let painter = Painter(), window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 300))
  let v = MTKView(frame: CGRect(x: 0, y: 0, width: 100, height: 50), device: device)
  v.colorPixelFormat = .bgra8Unorm_srgb; v.depthStencilPixelFormat = .depth32Float; v.sampleCount = 4
  v.clearColor = MTLClearColorMake(1, 0, 0, 1); v.delegate = painter
  let scale = v.contentScaleFactor
  check(v.drawableSize == CGSize(width: 100 * scale, height: 50 * scale), "size \(v.drawableSize)")
  CADisplayLink._fire(at: 1, refresh: 1 / 60)
  check(painter.frames == 0, "nothing is drawn without a window")
  window.addSubview(v)
  for i in 0..<6 { CADisplayLink._fire(at: 2 + Double(i) / 60, refresh: 1 / 60) }
  check(painter.frames == 6, "six refreshes, \(painter.frames) frames")
  check(painter.last.map { texel($0, 5, 5) } == [0, 0, 255, 255] && painter.last?.width == Int(100 * scale), "red in BGRA")
  v.isPaused = true
  CADisplayLink._fire(at: 3, refresh: 1 / 60); v.setNeedsDisplay(); CADisplayLink._fire(at: 3.1, refresh: 1 / 60)
  check(painter.frames == 6, "paused")
  v.draw(); check(painter.frames == 7, "draw()")
  v.enableSetNeedsDisplay = true
  CADisplayLink._fire(at: 4, refresh: 1 / 60); check(painter.frames == 7, "waits to be asked")
  v.setNeedsDisplay(); v.setNeedsDisplay()
  for i in 1..<4 { CADisplayLink._fire(at: 4 + Double(i), refresh: 1 / 60) }
  check(painter.frames == 8, "asked twice, drawn once: \(painter.frames)")
  v.bounds = CGRect(x: 0, y: 0, width: 80, height: 40); v.draw()
  check(painter.sizes.last == CGSize(width: 80 * scale, height: 40 * scale) && painter.last?.width == Int(80 * scale), "a new size")
  v.autoResizeDrawable = false; v.drawableSize = CGSize(width: 33, height: 44); v.draw()
  check(painter.last?.width == 33 && painter.last?.height == 44, "a size of its own")
  v.depthStencilPixelFormat = .stencil8
  if let sp = v.currentRenderPassDescriptor {
    check(sp.depthAttachment.texture == nil && sp.stencilAttachment.texture != nil, "stencil8 pass only binds stencil")
  } else { check(false, "stencil8 pass") }
  v.releaseDrawables()
  weak var gone: MTKView?
  do { let w = MTKView(frame: .zero, device: device); window.addSubview(w); gone = w; w.removeFromSuperview() }
  check(gone == nil, "the display link does not keep the view")
}
MainActor.assumeIsolated { views() }
check(metalValidationErrorCount == 0, "\(metalValidationErrorCount) validation errors")
print(failures == 0 ? "MetalKit passed (\(checks) checks, \(metalValidationErrorCount) validation errors)" : "\(failures) of \(checks) failed")
exit(failures == 0 ? 0 : 1)
