import Foundation
import Metal

final class Box<T>: @unchecked Sendable { var v: T; let lock = NSLock(); init(_ v: T) { self.v = v } }

func memory() {
  lazy var count = try! device.makeComputePipelineState(function: library.makeFunction(name: "count")!)
  func run(_ b: MTLCommandBuffer, _ buffer: MTLBuffer, _ offset: Int, _ n: Int, _ base: UInt32, group: Int = 32) {
    let c = b.makeComputeCommandEncoder()!
    var base = base
    c.setComputePipelineState(count); c.setBuffer(buffer, offset: offset, index: 0); c.setBytes(&base, length: 4, index: 1)
    c.dispatchThreads(MTLSizeMake(n, 1, 1), threadsPerThreadgroup: MTLSizeMake(group, 1, 1)); c.endEncoding()
  }

  test("buffers: GPU writes seen by the CPU, later CPU writes, odd grids") {
    for n in [7, 1000, 50_001] {
      let b = device.makeBuffer(length: n * 4 + 16, options: .storageModeShared)!, p = b.contents().bindMemory(to: UInt32.self, capacity: n + 4)
      for i in 0..<n + 4 { p[i] = UInt32(i) }
      commands { run($0, b, 0, n, 5) }
      var q = b.contents().bindMemory(to: UInt32.self, capacity: n + 4)
      check((0..<n).allSatisfy { q[$0] == UInt32($0 * 4 + 5) } && q[n] == UInt32(n), "\(n) numbers, \(q[0]) \(q[n - 1]) \(q[n])")
      for i in 0..<n { p[i] = 1 }  // through the pointer taken before the GPU wrote
      commands { run($0, b, 0, n, 1); run($0, b, 0, n, 1) }
      q = b.contents().bindMemory(to: UInt32.self, capacity: n + 4)
      check(q == p, "contents() stays the same pointer")
      check((0..<n).allSatisfy { q[$0] == UInt32((3 + $0 + 1) * 3 + $0 + 1) }, "after a second write by the CPU")
    }
  }

  test("kernels with the threadgroup size in constants") {
    let v = MTLFunctionConstantValues()
    var extra: UInt16 = 3
    v.setConstantValue(&extra, type: .ushort, index: 5)
    for (given, rest) in [(true, UInt32(3)), (false, 7)] {
      let f = given ? try library.makeFunction(name: "sizedGrid", constantValues: v) : library.makeFunction(name: "sizedGrid")!
      let k = try device.makeComputePipelineState(function: f), b = device.makeBuffer(length: 4 * 1024, options: .storageModeShared)!
      commands {
        let c = $0.makeComputeCommandEncoder()!
        c.setComputePipelineState(k); c.setBuffer(b, offset: 0, index: 0)
        c.dispatchThreads(MTLSizeMake(21, 5, 1), threadsPerThreadgroup: MTLSizeMake(16, 2, 1))
        c.setBuffer(b, offset: 2048, index: 0)
        c.dispatchThreadgroups(MTLSizeMake(3, 2, 1), threadsPerThreadgroup: MTLSizeMake(4, 1, 1)); c.endEncoding()
      }
      let n = b.contents().bindMemory(to: UInt32.self, capacity: 1024)
      check((0..<105).allSatisfy { n[$0] == 16500 + rest } && n[105] == 0, "threads: \(n[0]) \(n[104]) \(n[105])")
      check((512..<536).allSatisfy { n[$0] == 4200 + rest } && n[536] == 0, "threadgroups: \(n[512])")
    }
  }

  test("buffers: writes through contents() reach the GPU, also by file reads and bytesNoCopy") {
    let n = 3 << 20, big = device.makeBuffer(length: n, options: .storageModeShared)!, back = device.makeBuffer(length: n, options: .storageModeShared)!
    func same(_ what: String) {
      commands { let e = $0.makeBlitCommandEncoder()!; e.copy(from: big, sourceOffset: 0, to: back, destinationOffset: 0, size: n); e.endEncoding() }
      check(memcmp(big.contents(), back.contents(), n) == 0, what)
    }
    memset(big.contents(), 7, n); same("first fill")
    for i in stride(from: 5, to: n, by: 70_001) { big.contents().storeBytes(of: 9, toByteOffset: i, as: UInt8.self) }; same("scattered bytes")
    let path = "\(folder)/numbers.bin"
    FileManager.default.createFile(atPath: path, contents: Data((0..<n).map { UInt8(truncatingIfNeeded: $0 * 31 >> 3) }))
    let file = fopen(path, "rb")!
    check(fread(big.contents(), 1, n, file) == n, "read the file"); fclose(file); same("file read into the buffer")
    try? FileManager.default.removeItem(atPath: path)
    let memory = UnsafeMutableRawPointer.allocate(byteCount: 65536, alignment: 16384), freed = Box(false)
    memset(memory, 3, 65536)
    autoreleasing {
      let b = device.makeBuffer(bytesNoCopy: memory, length: 65536, options: .storageModeShared) { p, _ in p.deallocate(); freed.v = true }!
      check(b.contents() == memory, "bytesNoCopy keeps the pointer")
      memset(memory, 4, 65536); b.didModifyRange(0..<65536)
      commands { let e = $0.makeBlitCommandEncoder()!; e.copy(from: b, sourceOffset: 0, to: back, destinationOffset: 0, size: 65536); e.endEncoding() }
      check(back.contents().load(as: UInt8.self) == 4 && back.contents().load(fromByteOffset: 65535, as: UInt8.self) == 4, "bytesNoCopy after didModifyRange")
    }
    metalWaitUntilIdle(); Thread.sleep(forTimeInterval: 0.05)
    check(freed.v, "the deallocator ran")
  }

  test("buffers: scattered pages over many commits, compared with the copy of the GPU") {
    let page = 4096, pages = 4096, n = pages * page - 100  // does not end with a page
    let big = device.makeBuffer(length: n, options: .storageModeShared)!, back = device.makeBuffer(length: n, options: .storageModeShared)!, p = big.contents()
    func same(_ what: String) {
      commands { let e = $0.makeBlitCommandEncoder()!; e.copy(from: big, sourceOffset: 0, to: back, destinationOffset: 0, size: n); e.endEncoding() }
      check(memcmp(p, back.contents(), n) == 0, what)
    }
    same("never written")
    var random = SystemRandomNumberGenerator(), value: UInt8 = 1
    for round in 0..<40 {
      value &+= 1
      for _ in 0..<Int.random(in: 0...200, using: &random) { p.storeBytes(of: value, toByteOffset: Int.random(in: 0..<n, using: &random), as: UInt8.self) }
      same("random bytes, round \(round)")
    }
    for start in [0, 1] { for i in stride(from: start, to: pages, by: 2) { p.storeBytes(of: 77, toByteOffset: i * page + 50, as: UInt8.self) }; same("every other page from \(start)") }
    memset(p + 10 * page - 1, 5, 300 * page + 2); same("a long run that begins and ends within pages")
    p.storeBytes(of: 6, toByteOffset: 0, as: UInt8.self); p.storeBytes(of: 6, toByteOffset: n - 1, as: UInt8.self); same("first and last byte")
    same("nothing changed")
    // Written by another thread while commits go on. Whatever a commit misses must come with a later one.
    let stop = Box(false), ended = DispatchSemaphore(value: 0)
    nonisolated(unsafe) let q = p
    Thread.detachNewThread {
      var i = 0
      while !stop.lock.withLock({ stop.v }) { q.storeBytes(of: UInt8(truncatingIfNeeded: i), toByteOffset: i * 7919 * 64 % n, as: UInt8.self); i += 1 }
      ended.signal()
    }
    for _ in 0..<30 { commands { let e = $0.makeBlitCommandEncoder()!; e.copy(from: big, sourceOffset: 0, to: back, destinationOffset: 0, size: n); e.endEncoding() } }
    stop.lock.withLock { stop.v = true }
    ended.wait(); same("after writes during commits")
  }

  test("buffers: first used empty, then filled through contents()") {
    for n in [64, 100_000] {
      let b = device.makeBuffer(length: n, options: .storageModeShared)!, back = device.makeBuffer(length: n, options: .storageModeShared)!
      func copy() { commands { let e = $0.makeBlitCommandEncoder()!; e.copy(from: b, sourceOffset: 0, to: back, destinationOffset: 0, size: n); e.endEncoding() } }
      memset(back.contents(), 9, n); copy()
      check((0..<n).allSatisfy { back.contents().load(fromByteOffset: $0, as: UInt8.self) == 0 }, "\(n) zeros")
      memset(b.contents(), 3, n); copy()
      check(equal(b, back, n), "\(n) bytes after the first use")
      // Filled after the command that reads it was encoded, and before the commit.
      let late = device.makeBuffer(length: n, options: .storageModeShared)!
      commands { let e = $0.makeBlitCommandEncoder()!; e.copy(from: late, sourceOffset: 0, to: back, destinationOffset: 0, size: n); e.endEncoding(); memset(late.contents(), 4, n) }
      check(equal(late, back, n), "\(n) bytes written after encoding")
    }
  }

  test("buffers: first used empty, and opened while the GPU is still busy") {
    for n in [8192, 100_000] {
      let back = (0..<2).map { _ in device.makeBuffer(length: n, options: .storageModeShared)! }, busy = device.makeBuffer(length: 4 << 20, options: .storageModePrivate)!
      func copy(_ b: MTLCommandBuffer, _ from: MTLBuffer, _ to: MTLBuffer) { let e = b.makeBlitCommandEncoder()!; e.copy(from: from, sourceOffset: 0, to: to, destinationOffset: 0, size: n); e.endEncoding() }
      // The next buffers get video memory that was used before.
      autoreleasing { let old = (0..<8).map { _ in device.makeBuffer(length: n, options: .storageModeShared)! }; commands { b in for o in old { memset(o.contents(), 0xEE, n); copy(b, o, back[0]) } } }
      metalWaitUntilIdle(); Thread.sleep(forTimeInterval: 0.05)
      let fresh = device.makeBuffer(length: n, options: .storageModeShared)!, first = queue.makeCommandBuffer()!, second = queue.makeCommandBuffer()!
      for i in 0..<(device.name.contains("llvmpipe") ? 40 : 400) { run(first, busy, 0, 1 << 20, UInt32(i)) }
      copy(first, fresh, back[0]); first.commit()
      let early = first.status != .completed, p = fresh.contents()
      check((0..<n).allSatisfy { p.load(fromByteOffset: $0, as: UInt8.self) == 0 }, "\(n) zeros, GPU \(early ? "busy" : "done")")
      memset(p, 3, n); copy(second, fresh, back[1]); second.commit(); second.waitUntilCompleted()
      check(equal(fresh, back[1], n), "\(n) bytes written while the GPU was \(early ? "busy" : "done")")
    }
  }

  test("buffers: made from bytes, changed later") {
    for n in [64, 100_000] {
      let b = device.makeBuffer(bytes: [UInt8](repeating: 8, count: n), length: n, options: .storageModeShared)!, back = device.makeBuffer(length: n, options: .storageModeShared)!
      func copy() { commands { let e = $0.makeBlitCommandEncoder()!; e.copy(from: b, sourceOffset: 0, to: back, destinationOffset: 0, size: n); e.endEncoding() } }
      copy(); copy()
      check((0..<n).allSatisfy { back.contents().load(fromByteOffset: $0, as: UInt8.self) == 8 }, "\(n) bytes as given")
      b.contents().storeBytes(of: 1, toByteOffset: n - 1, as: UInt8.self); copy()
      check(back.contents().load(fromByteOffset: n - 1, as: UInt8.self) == 1 && equal(b, back, n), "\(n) bytes after a change")
    }
  }

  test("frames in flight: a buffer written for each frame, handlers, times, order") {
    let inFlight = DispatchSemaphore(value: 3), ring = (0..<3).map { _ in device.makeBuffer(length: 4096, options: .storageModeShared)! }
    let results = (0..<60).map { _ in device.makeBuffer(length: 4096, options: .storageModeShared)! }, order = Box([Int]()), scheduled = Box(0)
    var last: MTLCommandBuffer!
    for i in 0..<60 {
      inFlight.wait()
      memset(ring[i % 3].contents(), Int32(i + 1), 4096)
      let b = queue.makeCommandBuffer()!, e = b.makeBlitCommandEncoder()!
      e.copy(from: ring[i % 3], sourceOffset: 0, to: results[i], destinationOffset: 0, size: 4096); e.endEncoding()
      b.addScheduledHandler { _ in scheduled.lock.withLock { scheduled.v += 1 } }
      b.addCompletedHandler { b in
        order.lock.withLock { order.v.append(i) }
        if b.status != .completed || b.gpuEndTime < b.gpuStartTime || abs(b.gpuEndTime - metalCurrentTime()) > 1 { order.lock.withLock { order.v.append(-1) } }
        inFlight.signal()
      }
      b.commit(); last = b
    }
    last.waitUntilCompleted()
    check((0..<60).allSatisfy { results[$0].contents().load(as: UInt8.self) == UInt8($0 + 1) }, "every frame saw its own bytes")
    check(order.v == Array(0..<60) && scheduled.v == 60, "handlers in order before waitUntilCompleted returns: \(order.v.count), \(scheduled.v)")
  }

  test("several threads, asynchronous pipelines, await completed()") {
    let bad = Box(0), vertices = device.makeBuffer(bytes: triangle, length: 72, options: [])!
    DispatchQueue.concurrentPerform(iterations: 8) { t in
      for i in 0..<20 {
        let out = texture(.rgba8Unorm, 64, 64), state = pipeline("triVertex", "triFragment", [.rgba8Unorm]), b = queue.makeCommandBuffer()!
        let e = b.makeRenderCommandEncoder(descriptor: pass(out))!
        e.setRenderPipelineState(state); e.setVertexBuffer(vertices, offset: 0, index: 0)
        e.vertex(F4(0, 0, 4, 0), 1); e.fragment(F4(Float(t), Float(i), 0, 1) / 20 * 3, 0)
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
        b.commit(); b.waitUntilCompleted()
        let v = texel(out, 32, 32)
        if i > 0 && t > 0 && (v.x == 0 || v.y == 0) || v.z != 0 { bad.lock.withLock { bad.v += 1 } }
      }
    }
    check(bad.v == 0, "\(bad.v) wrong pictures")
    let group = DispatchGroup(), made = Box(0)
    for f: MTLPixelFormat in [.rgba8Unorm, .bgra8Unorm, .rgba16Float, .rgba32Float] {
      group.enter()
      let d = MTLRenderPipelineDescriptor()
      (d.vertexFunction, d.fragmentFunction) = (library.makeFunction(name: "triVertex"), library.makeFunction(name: "triFragment"))
      d.colorAttachments[0].pixelFormat = f; d.isAlphaToCoverageEnabled = true; d.rasterSampleCount = 4
      device.makeRenderPipelineState(descriptor: d) { s, e in if s != nil, e == nil { made.lock.withLock { made.v += 1 } }; group.leave() }
    }
    group.wait()
    check(made.v == 4, "\(made.v) asynchronous pipelines")
    let done = DispatchSemaphore(value: 0)
    Task.detached {
      let b = queue.makeCommandBuffer()!, e = b.makeBlitCommandEncoder()!
      e.endEncoding(); b.commit(); await b.completed()
      b.waitUntilCompleted(); await b.completed(); await b.scheduled()  // long after the fact
      done.signal()
    }
    check(done.wait(timeout: .now() + 5) == .success, "await completed(), also when the GPU was faster")
    check((try? library.makeFunction(name: "nothing", constantValues: MTLFunctionConstantValues())) == nil && library.functionNames.contains("paint"), "names")
    let text = "#include <metal_stdlib>\nkernel void paint(texture2d<float, access::write> t [[texture(0)]]) { }"
    check((try? device.makeLibrary(source: text, options: nil))?.functionNames == ["paint"], "makeLibrary(source:)")
  }

  test("blits between textures and buffers") {
    let a = texture(.rgba8Unorm, 32, 32), b = texture(.rgba8Unorm_srgb, 32, 32), bytes = (0..<4096).map { UInt8(truncatingIfNeeded: $0 * 7) }
    let source = device.makeBuffer(bytes: bytes, length: 4096, options: [])!, back = device.makeBuffer(length: 4096 + 64, options: [])!
    commands {
      let e = $0.makeBlitCommandEncoder()!
      e.copy(from: source, sourceOffset: 0, sourceBytesPerRow: 128, sourceBytesPerImage: 4096, sourceSize: MTLSizeMake(32, 32, 1), to: a, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOriginMake(0, 0, 0))
      e.copy(from: a, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOriginMake(0, 0, 0), sourceSize: MTLSizeMake(32, 32, 1), to: b, destinationSlice: 0, destinationLevel: 0, destinationOrigin: MTLOriginMake(0, 0, 0))
      e.copy(from: b, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOriginMake(0, 0, 0), sourceSize: MTLSizeMake(32, 32, 1), to: back, destinationOffset: 64, destinationBytesPerRow: 128, destinationBytesPerImage: 4096)
      e.fill(buffer: back, range: 0..<64, value: 0xab)
      e.endEncoding()
    }
    check(memcmp(back.contents() + 64, bytes, 4096) == 0 && back.contents().load(fromByteOffset: 63, as: UInt8.self) == 0xab, "round trip")
    var whole = [UInt8](repeating: 0, count: 4096)
    a.getBytes(&whole, bytesPerRow: 128, from: MTLRegionMake2D(0, 0, 32, 32), mipmapLevel: 0)
    check(whole == bytes, "getBytes")
  }

  test("ASTC against a reference") {
    let base = folder + "/../astc"
    let kinds: [(Int, MTLPixelFormat, MTLPixelFormat)] = [(4, .astc_4x4_ldr, .astc_4x4_srgb), (5, .astc_5x5_ldr, .astc_5x5_srgb), (6, .astc_6x6_ldr, .astc_6x6_srgb),
                                                          (8, .astc_8x8_ldr, .astc_8x8_srgb), (10, .astc_10x10_ldr, .astc_10x10_srgb), (12, .astc_12x12_ldr, .astc_12x12_srgb)]
    for (side, linear, coded) in kinds { for srgb in [false, true] {
      let name = "\(side)x\(side)", suffix = srgb ? "srgb" : "ldr"
      guard let blocks = FileManager.default.contents(atPath: "\(base)/\(name).blocks"), let want = FileManager.default.contents(atPath: "\(base)/\(name).\(suffix)") else {
        print("  no data, see astc.py"); return
      }
      let n = blocks.count / 16, across = 64, w = across * side, h = n / across * side, t = texture(srgb ? coded : linear, w, h, [.shaderRead, .pixelFormatView])
      blocks.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: across * 16) }
      var got = [UInt8](repeating: 0, count: w * h * 4)
      let out = texture(.rgba8Unorm, w, h), plain = srgb ? t.makeTextureView(pixelFormat: linear)! : t
      screen(out, "textureFragment") { $0.setFragmentTexture(plain, index: 0); $0.fragment(F4(1, 1, 0, 0), 0) }
      out.getBytes(&got, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
      var wrong = [Int](), worst = 0
      for b in 0..<n {
        var off = 0
        for y in 0..<side { for x in 0..<side * 4 {
          let i = ((b / across * side + y) * w + b % across * side) * 4 + x
          off = max(off, abs(Int(got[i]) - Int(want[i])))
        } }
        if off > 1 {
          wrong.append(b)
          if wrong.count < 3 {
            func row(_ v: [UInt8]) -> [UInt8] { let i = (b / across * side * w + b % across * side) * 4; return Array(v[i..<i + 12]) }
            print("  block \(b): \(row(got)) is not \(row([UInt8](want)))")
          }
        }
        worst = max(worst, off)
      }
      print("  \(name) \(suffix): \(n) blocks, \(wrong.count) differ by more than 1, worst \(worst) \(wrong.prefix(4))")
      check(wrong.isEmpty, "\(name) \(suffix)")
    } }
  }
}
func autoreleasing(_ body: () -> Void) { body() }
