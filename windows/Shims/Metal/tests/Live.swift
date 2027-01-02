import Foundation
import Metal

/// A hill of triangles, 24 bytes a vertex.
func mesh(_ n: Int) -> (MTLBuffer, MTLBuffer, Int) {
  var v = [Float](), i = [UInt16]()
  for y in 0...n { for x in 0...n {
    let (a, b) = (Float(x) / Float(n) * 2 - 1, Float(y) / Float(n) * 2 - 1)
    v += [a, b, -0.5 * (1 - a * a) * (1 - b * b), a * 0.6, b * 0.6, 0.7]
    if x < n, y < n { let k = UInt16(y * (n + 1) + x), r = UInt16(n + 1); i += [k, k + 1, k + r, k + 1, k + r + 1, k + r] }
  } }
  return (device.makeBuffer(bytes: v, length: v.count * 4, options: [])!, device.makeBuffer(bytes: i, length: i.count * 2, options: [])!, i.count)
}

final class Scene {
  let draws: Int, color, depth, map, picture: MTLTexture, out: MTLTexture
  let states: [MTLRenderPipelineState], shadow: MTLRenderPipelineState, less = depthState(.less, write: true)
  let meshes = (0..<16).map { _ in mesh(12) }, frames = (0..<3).map { _ in device.makeBuffer(length: 256, options: .storageModeShared)! }
  init(_ w: Int, _ h: Int, draws: Int) {
    self.draws = draws
    color = texture(.bgra8Unorm_srgb, w, h, .renderTarget, samples: 4); depth = texture(.depth32Float, w, h, .renderTarget, samples: 4)
    out = texture(.bgra8Unorm_srgb, w, h, mode: .private); map = texture(.depth32Float, 1024, 1024, mode: .private)
    picture = texture(.rgba8Unorm_srgb, 2, 2, .shaderRead)
    picture.replace(region: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0, withBytes: [255, 255, 255, 255, 200, 220, 255, 255, 255, 220, 200, 255, 230, 230, 230, 255] as [UInt8], bytesPerRow: 8)
    states = [false, true].map { blend in
      pipeline("stressVertex", "stressFragment", [.bgra8Unorm_srgb], depth: .depth32Float, samples: 4) { $0.colorAttachments[0].isBlendingEnabled = blend }
    }
    shadow = pipeline("stressVertex", nil, [], depth: .depth32Float)
  }
  /// Five bindings a draw: two buffers, bytes for each stage and, every eighth draw, another pipeline and texture.
  func encode(_ b: MTLCommandBuffer, _ frame: Int) {
    let constants = frames[frame % 3]
    let t = Float(frame) * 0.05
    constants.contents().bindMemory(to: F4.self, capacity: 2)[0] = F4(sin(t) * 0.5 + 0.5, 0, 0, 0)
    constants.contents().bindMemory(to: F4.self, capacity: 2)[1] = F4(0.3, 0.5, 0.8, 0)
    let shade = MTLRenderPassDescriptor()
    shade.depthAttachment.texture = map; shade.depthAttachment.loadAction = .clear; shade.depthAttachment.storeAction = .store
    let s = b.makeRenderCommandEncoder(descriptor: shade)!
    s.setRenderPipelineState(shadow)
    draw(s, draws / 5, constants, t, shadow: true); s.endEncoding()
    let p = pass(color, clear: MTLClearColorMake(0.05, 0.1, 0.2, 1))
    p.colorAttachments[0].resolveTexture = out; p.colorAttachments[0].storeAction = .multisampleResolve
    p.depthAttachment.texture = depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.storeAction = .dontCare
    let e = b.makeRenderCommandEncoder(descriptor: p)!
    e.setFragmentTexture(map, index: 1)
    draw(e, draws - draws / 5, constants, t, shadow: false); e.endEncoding()
  }
  private func draw(_ e: MTLRenderCommandEncoder, _ n: Int, _ constants: MTLBuffer, _ t: Float, shadow: Bool) {
    let side = Int(Float(n).squareRoot().rounded(.up)), size = 1 / Float(side)
    e.setDepthStencilState(less); e.setCullMode(.none)
    e.setVertexBuffer(constants, offset: 0, index: 2); if !shadow { e.setFragmentBuffer(constants, offset: 0, index: 2) }
    for i in 0..<n {
      let x = Float(i % side), y = Float(i / side), m = meshes[i % 16]
      if !shadow, i % 8 == 0 { e.setRenderPipelineState(states[i / 8 % 2]); e.setFragmentTexture(picture, index: 0) }
      e.setVertexBuffer(m.0, offset: 0, index: 0); e.setVertexBuffer(meshes[(i + 1) % 16].0, offset: 0, index: 1)
      let item = (F4((x * 2 + 1) * size - 1, (y * 2 + 1) * size - 1 + sin(t + x) * size * 0.3, 0, size * 0.9), F4(x * size, y * size, 1 - x * size, 1), F4(), F4(), F4())
      e.vertex(item, 3); if !shadow { e.fragment(item, 3) }
      e.drawIndexedPrimitives(type: .triangle, indexCount: m.2, indexType: .uint16, indexBuffer: m.1, indexBufferOffset: 0)
    }
  }
}

func live() {
  test("stress: many draws a frame") {
    // On a processor that plays the GPU, the times mean nothing. Fewer frames are still many draws.
    let software = device.name.contains("llvmpipe"), (w, h) = software ? (320, 180) : (1280, 720)
    for draws in [2000, 5000, 10000] {
      let scene = Scene(w, h, draws: draws), inFlight = DispatchSemaphore(value: 3), gpu = Box([Double]())
      var encode = [Double](), commit = [Double]()
      let frames = software ? 40 : 200, start = metalCurrentTime()
      for f in 0..<frames {
        inFlight.wait()
        let a = metalCurrentTime(), b = queue.makeCommandBuffer()!
        scene.encode(b, f)
        b.addCompletedHandler { b in gpu.lock.withLock { gpu.v.append(b.gpuEndTime - b.gpuStartTime) }; inFlight.signal() }
        let c = metalCurrentTime()
        b.commit()
        encode.append(c - a); commit.append(metalCurrentTime() - c)
      }
      metalWaitUntilIdle()
      let total = metalCurrentTime() - start
      func middle(_ v: [Double]) -> String { String(format: "%.2f ms (worst %.2f)", v.sorted()[v.count / 2] * 1000, v.dropFirst(10).max()! * 1000) }
      print("  \(draws) draws: encode \(middle(encode)), commit \(middle(commit)), GPU \(middle(gpu.v)), \(Int(Double(frames) / total)) frames a second")
      if draws == 2000 { save(scene.out, "stress") }
    }
  }

  test("the game's shaders") {
    let folder = ProcessInfo.processInfo.environment["SD_SHADERS"] ?? "", all = library
    guard !folder.isEmpty, !all.functionNames.contains("triVertex") else { print("  skipped: needs SD_SHADERS with the game's shaders"); return }
    var count = [0, 0, 0]
    let screen = all.functionNames.compactMap { all.makeFunction(name: $0) }.filter { $0.functionType == .vertex }.map { ($0, interface("\(folder)/\($0.name).spv", 3)) }
    for name in all.functionNames {
      guard let f = all.makeFunction(name: name) else { check(false, name); continue }
      do {
        switch f.functionType {
        case .kernel: _ = try device.makeComputePipelineState(function: f); count[2] += 1
        case .vertex:
          let d = MTLRenderPipelineDescriptor()
          d.vertexFunction = f; d.depthAttachmentPixelFormat = .depth32Float
          _ = try device.makeRenderPipelineState(descriptor: d); count[0] += 1
        default:
          let d = MTLRenderPipelineDescriptor()
          let needs = interface("\(folder)/\(name).spv", 1)
          guard let v = screen.first(where: { v in needs.allSatisfy { v.1[$0.key] == $0.value } }) else { print("  nothing feeds \(name) \(needs)"); continue }
          (d.vertexFunction, d.fragmentFunction) = (v.0, f)
          d.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb; d.depthAttachmentPixelFormat = .depth32Float; d.rasterSampleCount = 4
          _ = try device.makeRenderPipelineState(descriptor: d); count[1] += 1
        }
      } catch { check(false, "\(name): \(error)") }
    }
    // The one piece of Metal source the game compiles itself, as written in the repository.
    // SD_SOURCE is for a program that was built elsewhere.
    let file = (ProcessInfo.processInfo.environment["SD_SOURCE"] ?? (0..<5).reduce(URL(fileURLWithPath: #filePath)) { u, _ in u.deletingLastPathComponent() }.path) + "/ios/Packages/Emerald/Sources/HallStage.swift"
    if let text = (try? String(contentsOfFile: file, encoding: .utf8))?.replacingOccurrences(of: "\r\n", with: "\n"), let start = text.range(of: "inductionMetal = \"\"\"\n"), let end = text.range(of: "\n\"\"\"", range: start.upperBound..<text.endIndex) {
      let l = try device.makeLibrary(source: String(text[start.upperBound..<end.lowerBound]), options: nil)
      check(l.functionNames.count == 8 && l.functionNames.allSatisfy { l.makeFunction(name: $0) != nil }, "Hall of Fame: \(l.functionNames)")
    } else { check(false, "inductionMetal is not where it was: \(file)") }
    print("  \(count[0]) vertex, \(count[1]) fragment and \(count[2]) kernel functions")
  }

  test("loading pictures") {
    guard let root = ProcessInfo.processInfo.environment["SD_CONTENT"], let all = FileManager.default.enumerator(atPath: root) else { print("  skipped: needs SD_CONTENT"); return }
    let files = all.compactMap { $0 as? String }.filter { $0.hasSuffix(".png") }.sorted().prefix(400).map { "\(root)/\($0)" }
    var kept = [MTLTexture](), texels = 0, decode = 0.0
    let start = metalCurrentTime()
    for f in files {
      let t0 = metalCurrentTime()
      guard let p = MetalImage(path: f) else { check(false, f); continue }
      decode += metalCurrentTime() - t0
      guard p.channels == 4 else { continue }
      let t = texture(.rgba8Unorm_srgb, p.width, p.height, .shaderRead, mips: true, mode: .private)
      p.bytes.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, p.width, p.height), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: p.width * 4) }
      metalMakeMipmaps(t); kept.append(t); texels += p.width * p.height
    }
    commands { let e = $0.makeBlitCommandEncoder()!; e.endEncoding() }
    print(String(format: "  %d pictures, %.1f million texels: %.0f ms, %.0f of them in the decoder", kept.count, Double(texels) / 1e6, (metalCurrentTime() - start) * 1000, decode * 1000))
  }

  test("cost of watching memory") {
    let big = device.makeBuffer(length: 190 << 20, options: .storageModeShared)!
    var t = metalCurrentTime()
    memset(big.contents(), 1, 190 << 20)
    print("  fill 190 MB: \(Int((metalCurrentTime() - t) * 1000)) ms"); t = metalCurrentTime()
    func touch() -> Double {
      let b = queue.makeCommandBuffer()!, e = b.makeComputeCommandEncoder()!
      e.setComputePipelineState(try! device.makeComputePipelineState(function: library.makeFunction(name: "paint")!))
      e.setBuffer(big, offset: 0, index: 0); e.setTexture(texture(.rgba8Unorm, 8, 8, .shaderWrite), index: 0)
      e.dispatchThreads(MTLSizeMake(8, 8, 1), threadsPerThreadgroup: MTLSizeMake(8, 8, 1)); e.endEncoding()
      let t = metalCurrentTime(); b.commit(); let d = metalCurrentTime() - t
      b.waitUntilCompleted(); return d * 1000
    }
    print(String(format: "  commit with all of it changed %.1f ms, with nothing changed %.3f ms", touch(), touch()))
    big.contents().storeBytes(of: 5, toByteOffset: 100 << 20, as: UInt8.self)
    print(String(format: "  with one byte changed %.3f ms", touch()))
    let path = "\(folder)/big.bin"
    FileManager.default.createFile(atPath: path, contents: Data(count: 190 << 20))
    let mapped = try Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped)
    t = metalCurrentTime()
    mapped.withUnsafeBytes { p in
      _ = device.makeBuffer(bytesNoCopy: UnsafeMutableRawPointer(mutating: p.baseAddress!), length: p.count, options: .storageModeShared)!
      print("  bytesNoCopy of a mapped file of 190 MB: \(Int((metalCurrentTime() - t) * 1000)) ms")
    }
    metalWaitUntilIdle()
    try? FileManager.default.removeItem(atPath: path)
  }

  test("window: 120 frames, resize, minimise, mailbox") { try window() }
}
