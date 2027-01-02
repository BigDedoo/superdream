import Foundation
import Metal

let device = MTLCreateSystemDefaultDevice()!
let queue = device.makeCommandQueue()!
let library = device.makeDefaultLibrary()!
let folder = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().path + "/out"
var failures = 0, checks = 0

func check(_ good: Bool, _ what: String) {
  checks += 1
  if !good { failures += 1; print("  FAILED: \(what)") }
}
func near(_ a: SIMD4<UInt8>, _ b: (Int, Int, Int, Int), _ slack: Int = 2) -> Bool {
  abs(Int(a.x) - b.0) <= slack && abs(Int(a.y) - b.1) <= slack && abs(Int(a.z) - b.2) <= slack && abs(Int(a.w) - b.3) <= slack
}
func save(_ t: MTLTexture, _ name: String, level: Int = 0, slice: Int = 0) { check(metalSavePNG(t, to: "\(folder)/\(name).png", level: level, slice: slice), "PNG \(name)") }

func texture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ usage: MTLTextureUsage = [.shaderRead, .renderTarget], mips: Bool = false, samples: Int = 1,
             mode: MTLStorageMode = .shared) -> MTLTexture {
  let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: mips)
  d.usage = usage; d.storageMode = mode
  if samples > 1 { d.textureType = .type2DMultisample; d.sampleCount = samples; d.storageMode = .private }
  return device.makeTexture(descriptor: d)!
}
/// The four bytes of a texel as they lie in memory.
func texel(_ t: MTLTexture, _ x: Int, _ y: Int, level: Int = 0, slice: Int = 0) -> SIMD4<UInt8> {
  var v = SIMD4<UInt8>()
  t.getBytes(&v, bytesPerRow: 4, bytesPerImage: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: level, slice: slice)
  return v
}
func number(_ t: MTLTexture, _ x: Int, _ y: Int) -> Float {
  var v: Float = -1
  t.getBytes(&v, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
  return v
}
func pipeline(_ vertex: String, _ fragment: String?, _ formats: [MTLPixelFormat], depth: MTLPixelFormat = .invalid, samples: Int = 1,
              constants: MTLFunctionConstantValues? = nil, _ edit: (MTLRenderPipelineDescriptor) -> Void = { _ in }) -> MTLRenderPipelineState {
  let d = MTLRenderPipelineDescriptor()
  d.label = "\(vertex) \(fragment ?? "-")"
  d.vertexFunction = library.makeFunction(name: vertex)
  if let fragment { d.fragmentFunction = constants.map { try! library.makeFunction(name: fragment, constantValues: $0) } ?? library.makeFunction(name: fragment) }
  for (i, f) in formats.enumerated() { d.colorAttachments[i].pixelFormat = f }
  d.depthAttachmentPixelFormat = depth
  d.rasterSampleCount = samples
  edit(d)
  do { return try device.makeRenderPipelineState(descriptor: d) } catch { fatalError("\(d.label!): \(error)") }
}
func depthState(_ compare: MTLCompareFunction, write: Bool) -> MTLDepthStencilState {
  let d = MTLDepthStencilDescriptor()
  d.depthCompareFunction = compare; d.isDepthWriteEnabled = write
  return device.makeDepthStencilState(descriptor: d)!
}
func pass(_ color: MTLTexture?, clear: MTLClearColor = MTLClearColorMake(0, 0, 0, 1)) -> MTLRenderPassDescriptor {
  let p = MTLRenderPassDescriptor()
  if let color { p.colorAttachments[0].texture = color; p.colorAttachments[0].loadAction = .clear; p.colorAttachments[0].clearColor = clear; p.colorAttachments[0].storeAction = .store }
  return p
}
/// Holds on to both buffers: after its last use, Swift may free one while its bytes are still compared.
func equal(_ a: MTLBuffer, _ b: MTLBuffer, _ n: Int) -> Bool { withExtendedLifetime((a, b)) { memcmp(a.contents(), b.contents(), n) == 0 } }
func commands(_ body: (MTLCommandBuffer) -> Void) {
  let b = queue.makeCommandBuffer()!
  body(b)
  b.commit(); b.waitUntilCompleted()
  check(b.status == .completed && b.error == nil, "command buffer: \(String(describing: b.error))")
}
func screen(_ target: MTLTexture, _ fragment: String, _ formats: [MTLPixelFormat]? = nil, _ bind: (MTLRenderCommandEncoder) -> Void) {
  commands { b in
    let e = b.makeRenderCommandEncoder(descriptor: pass(target))!
    e.setRenderPipelineState(pipeline("screenVertex", fragment, [target.pixelFormat]))
    bind(e)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.endEncoding()
  }
}
extension MTLRenderCommandEncoder {
  func vertex<T>(_ v: T, _ index: Int) { withUnsafeBytes(of: v) { setVertexBytes($0.baseAddress!, length: $0.count, index: index) } }
  func fragment<T>(_ v: T, _ index: Int) { withUnsafeBytes(of: v) { setFragmentBytes($0.baseAddress!, length: $0.count, index: index) } }
}
func test(_ name: String, _ body: () throws -> Void) {
  if CommandLine.arguments.count > 1, !CommandLine.arguments[1...].contains(where: { name.contains($0) }) { return }
  let errors = metalValidationErrorCount, before = failures, start = metalCurrentTime()
  print(name)
  do { try body() } catch { check(false, "\(error)") }
  check(metalValidationErrorCount == errors, "\(metalValidationErrorCount - errors) validation errors")
  print("  \(failures == before ? "passed" : "failed") in \(Int((metalCurrentTime() - start) * 1000)) ms")
}
