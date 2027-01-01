import Foundation
import Metal

// Counter-clockwise as seen on screen: red bottom left, green bottom right, blue top.
let triangle: [Float] = [-1, -1, 0, 1, 0, 0, 1, -1, 0, 0, 1, 0, 0, 1, 0, 0, 0, 1]
typealias F4 = SIMD4<Float>

func drawing() {
  let vertices = device.makeBuffer(bytes: triangle, length: 72, options: .storageModeShared)!
  let white = F4(1, 1, 1, 1)

  test("triangle: MSAA, resolve, depth, culling, setBytes") {
    let w = 256, h = 192
    let color = texture(.bgra8Unorm_srgb, w, h, .renderTarget, samples: 4), depth = texture(.depth32Float, w, h, .renderTarget, samples: 4)
    let out = texture(.bgra8Unorm_srgb, w, h), flat = texture(.depth32Float, w, h)
    let state = pipeline("triVertex", "triFragment", [.bgra8Unorm_srgb], depth: .depth32Float, samples: 4)
    commands { b in
      let p = pass(color, clear: MTLClearColorMake(0.2, 0.2, 0.2, 1))
      p.colorAttachments[0].resolveTexture = out; p.colorAttachments[0].storeAction = .multisampleResolve
      p.depthAttachment.texture = depth; p.depthAttachment.resolveTexture = flat
      p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .multisampleResolve
      p.depthAttachment.depthResolveFilter = .min
      let e = b.makeRenderCommandEncoder(descriptor: p)!
      e.setRenderPipelineState(state); e.setDepthStencilState(depthState(.less, write: true))
      e.setVertexBuffer(vertices, offset: 0, index: 0)
      e.setFrontFacing(.counterClockwise); e.setCullMode(.back)
      e.vertex(F4(-0.3, -0.3, 0.6, 0.25), 1); e.fragment(white, 0)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      e.vertex(F4(0.3, 0.3, 0.6, 0.5), 1); e.fragment(F4(1, 1, 0, 1), 0)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      e.setFrontFacing(.clockwise)  // the same triangle now shows its back
      e.vertex(F4(0, 0, 1, 0), 1)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      e.endEncoding()
    }
    save(out, "triangle"); save(flat, "triangle-depth")
    check(near(texel(out, 2, 2), (124, 124, 124, 255)), "clear colour coded as sRGB: \(texel(out, 2, 2))")
    let corner = texel(out, 20, 178)
    check(corner.z > 200 && corner.x < 90, "red corner is at the bottom left: \(corner)")
    check(abs(number(flat, 90, 130) - 0.25) < 1e-6 && number(flat, 2, 2) == 1, "depth resolve: \(number(flat, 90, 130))")
    check(abs(number(flat, 170, 60) - 0.5) < 1e-6, "second depth")
  }

  test("function constants, indexed, instanced, baseVertex, baseInstance, scissor") {
    let out = texture(.rgba8Unorm, 256, 64)
    func values(_ invert: Bool, _ shift: UInt32, _ gain: Float) -> MTLFunctionConstantValues {
      let v = MTLFunctionConstantValues()
      var (invert, shift, gain) = (invert, shift, gain)
      v.setConstantValue(&invert, type: .bool, index: 0); v.setConstantValue(&shift, type: .uint, index: 3); v.setConstantValue(&gain, type: .float, index: 4)
      return v
    }
    let indices = device.makeBuffer(bytes: [UInt16](arrayLiteral: 9, 9, 0, 1, 2), length: 10, options: [])!
    let wide = device.makeBuffer(bytes: [UInt32](arrayLiteral: 7, 8, 9), length: 12, options: [])!
    let solid = device.makeBuffer(bytes: [Float]([Float](repeating: 9, count: 42) + [-1, -1, 0, 1, 0.5, 0, 3, -1, 0, 1, 0.5, 0, -1, 3, 0, 1, 0.5, 0]), length: 240, options: [])!
    let places = (0..<8).map { F4(Float($0) * 0.25 - 0.875, 0, 0.12, 0) }
    commands { b in
      let e = b.makeRenderCommandEncoder(descriptor: pass(out))!
      let cases: [(Bool, UInt32, Float)] = [(false, 0, 1), (true, 0, 1), (false, 1, 1), (false, 0, 0.5)]
      e.fragment(white, 0)
      e.setVertexBuffer(solid, offset: 0, index: 0)
      e.setVertexBytes(places, length: 128, index: 1)
      for (i, c) in cases.enumerated() {
        e.setRenderPipelineState(pipeline("triVertex", "triFragment", [.rgba8Unorm], constants: values(c.0, c.1, c.2)))
        e.setScissorRect(MTLScissorRect(x: i * 32, y: 0, width: 32, height: 64))
        if i % 2 == 0 {
          e.drawIndexedPrimitives(type: .triangle, indexCount: 3, indexType: .uint16, indexBuffer: indices, indexBufferOffset: 4, instanceCount: 1, baseVertex: 7, baseInstance: i)
        } else {
          e.drawIndexedPrimitives(type: .triangle, indexCount: 3, indexType: .uint32, indexBuffer: wide, indexBufferOffset: 0, instanceCount: 1, baseVertex: 0, baseInstance: i)
        }
      }
      e.setScissorRect(MTLScissorRect(x: 128, y: 0, width: 128, height: 64))
      e.setVertexBuffer(vertices, offset: 0, index: 0)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3, instanceCount: 4, baseInstance: 4)
      e.endEncoding()
    }
    save(out, "constants")
    for (i, want) in [(255, 128, 0, 255), (0, 127, 255, 255), (128, 0, 255, 255), (128, 64, 0, 255)].enumerated() {
      check(near(texel(out, i * 32 + 15, 32), want), "case \(i): \(texel(out, i * 32 + 15, 32)) is not \(want)")
    }
    for i in 4..<8 { check(texel(out, i * 32 + 16, 34) != SIMD4(0, 0, 0, 255), "instance \(i)") }
  }

  test("textures: mips, samplers, sRGB, views, swizzle") {
    let size = 128
    let picture = texture(.rgba8Unorm_srgb, size, size, [.shaderRead, .pixelFormatView], mips: true)
    var bytes = [UInt8](repeating: 255, count: size * size * 4)
    for y in 0..<size { for x in 0..<size {
      let on = (x / 8 + y / 8) % 2 == 0
      bytes.replaceSubrange((y * size + x) * 4..<(y * size + x) * 4 + 3, with: on ? [255, UInt8(x * 2), 0] : [0, 0, UInt8(y * 2)])
    } }
    picture.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: bytes, bytesPerRow: size * 4)
    commands { b in let e = b.makeBlitCommandEncoder()!; e.generateMipmaps(for: picture); e.endEncoding() }
    // Half red and half black in linear light is 188, not 128.
    let small = texel(picture, 0, 0, level: 7)
    check(abs(Int(small.x) - 188) <= 2, "last level averaged in linear light: \(small)")
    let out = texture(.bgra8Unorm_srgb, 256, 256)
    screen(out, "textureFragment") { $0.setFragmentTexture(picture, index: 0); $0.fragment(F4(8, 8, 0, -1), 0) }
    save(out, "mips")
    screen(out, "textureFragment") { $0.setFragmentTexture(picture, index: 0); $0.fragment(F4(1, 1, 0, 0), 0) }
    save(out, "picture")
    check(near(texel(out, 6, 6), (0, 6, 255, 255), 8), "top left is the first row: \(texel(out, 6, 6))")
    let view = picture.makeTextureView(pixelFormat: .rgba8Unorm)!, plain = texture(.rgba8Unorm, 128, 128)
    screen(plain, "textureFragment") { $0.setFragmentTexture(view, index: 0); $0.fragment(F4(1, 1, 0, 0), 0) }
    check(texel(plain, 17, 1) == texel(picture, 17, 1), "a view as plain bytes: \(texel(plain, 17, 1)) \(texel(picture, 17, 1))")
    let level = picture.makeTextureView(pixelFormat: .rgba8Unorm_srgb, textureType: .type2D, levels: 7..<8, slices: 0..<1)!
    screen(plain, "textureFragment") { $0.setFragmentTexture(level, index: 0); $0.fragment(F4(1, 1, 0, 0), 0) }
    check(abs(Int(texel(plain, 3, 3).x) - 128) <= 3, "a view of one level reads linear light: \(texel(plain, 3, 3))")
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: 1, height: 1, mipmapped: false)
    d.swizzle = MTLTextureSwizzleChannels(red: .one, green: .red, blue: .zero, alpha: .one)
    let grey = device.makeTexture(descriptor: d)!
    grey.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [UInt8(77)], bytesPerRow: 1)
    screen(plain, "textureFragment") { $0.setFragmentTexture(grey, index: 0); $0.fragment(F4(1, 1, 0, 0), 0) }
    check(near(texel(plain, 3, 3), (255, 77, 0, 255), 0), "swizzle: \(texel(plain, 3, 3))")
    let s = MTLSamplerDescriptor()
    s.sAddressMode = .clampToEdge; s.tAddressMode = .mirrorRepeat
    let nearest = device.makeSamplerState(descriptor: s)!
    screen(out, "apiSampler") { $0.setFragmentTexture(picture, index: 1); $0.setFragmentSamplerState(nearest, index: 1) }
    save(out, "sampler")
    screen(plain, "textureFragment") { $0.fragment(F4(1, 1, 0, 0), 0) }
    check(texel(plain, 3, 3) == SIMD4(0, 0, 0, 0), "a texture that is not bound reads as zero: \(texel(plain, 3, 3))")
    let fresh = texture(.rgba8Unorm, 64, 64)
    check(texel(fresh, 9, 9) == SIMD4(0, 0, 0, 0), "a new texture is zero")
  }

  test("arrays, cubes, integer textures, replace of a region") {
    let d = MTLTextureDescriptor()
    d.textureType = .type2DArray; d.pixelFormat = .rgba8Unorm; (d.width, d.height, d.arrayLength) = (4, 4, 3)
    let layers = device.makeTexture(descriptor: d)!
    for i in 0..<3 {
      var b = [UInt8](repeating: 0, count: 64)
      for t in 0..<16 { b[t * 4 + i] = 255; b[t * 4 + 3] = 255 }
      layers.replace(region: MTLRegionMake2D(0, 0, 4, 4), mipmapLevel: 0, slice: i, withBytes: b, bytesPerRow: 16, bytesPerImage: 64)
    }
    layers.replace(region: MTLRegionMake2D(1, 2, 2, 1), mipmapLevel: 0, slice: 1, withBytes: [UInt8](repeating: 255, count: 8), bytesPerRow: 8, bytesPerImage: 8)
    let cube = device.makeTexture(descriptor: .textureCubeDescriptor(pixelFormat: .rgba8Unorm, size: 2, mipmapped: false))!
    let faces: [[UInt8]] = [[255, 0, 0], [0, 255, 0], [0, 0, 255], [255, 255, 0], [255, 0, 255], [0, 255, 255]]
    for (i, f) in faces.enumerated() {
      cube.replace(region: MTLRegionMake2D(0, 0, 2, 2), mipmapLevel: 0, slice: i, withBytes: [[UInt8]](repeating: f + [255], count: 4).flatMap { $0 }, bytesPerRow: 8, bytesPerImage: 16)
    }
    let whole = texture(.rg8Sint, 1, 1, .shaderRead)
    whole.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [Int8(-50), 25], bytesPerRow: 2)
    let out = texture(.rgba8Unorm, 96, 96)
    screen(out, "arrayFragment") { $0.setFragmentTextures([layers, cube, whole], range: 0..<3) }
    save(out, "arrays")
    check(near(texel(out, 10, 3), (255, 0, 0, 255)) && near(texel(out, 92, 3), (0, 0, 255, 255)), "layers")
    check(near(texel(out, 80, 80), (128, 64, 0, 255)), "signed integers: \(texel(out, 80, 80))")
    check(texel(layers, 1, 2, slice: 1) == SIMD4(255, 255, 255, 255) && texel(layers, 3, 2, slice: 1) == SIMD4(0, 255, 0, 255), "region")
    check(near(texel(out, 6, 60), (255, 0, 0, 255)) && near(texel(out, 24, 60), (0, 255, 0, 255)) && near(texel(out, 44, 60), (255, 0, 255, 255)),
          "cube faces +x -x +z: \(texel(out, 6, 60)) \(texel(out, 24, 60)) \(texel(out, 44, 60))")
  }

  test("depth-only shadow pass, comparison sampling, depth bias") {
    let map = texture(.depth32Float, 128, 128, mode: .private), out = texture(.rgba8Unorm, 128, 128), look = texture(.rgba8Unorm, 128, 128)
    commands { b in
      let p = MTLRenderPassDescriptor()
      p.depthAttachment.texture = map; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .store
      let e = b.makeRenderCommandEncoder(descriptor: p)!
      e.setRenderPipelineState(pipeline("triVertex", nil, [], depth: .depth32Float))
      e.setDepthStencilState(depthState(.lessEqual, write: true))
      e.setVertexBuffer(vertices, offset: 0, index: 0); e.vertex(F4(-0.4, 0, 0.5, 0.25), 1)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      e.setDepthBias(1_048_576, slopeScale: 0, clamp: 0)  // at 0.25 one unit is 2^-25, so this moves it by 2^-5
      e.vertex(F4(0.5, 0, 0.4, 0.25), 1)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
      e.endEncoding()
      let s = b.makeRenderCommandEncoder(descriptor: pass(out))!
      s.setRenderPipelineState(pipeline("screenVertex", "shadowFragment", [.rgba8Unorm])); s.setFragmentTexture(map, index: 0)
      s.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); s.endEncoding()
      let t = b.makeRenderCommandEncoder(descriptor: pass(look))!
      t.setRenderPipelineState(pipeline("screenVertex", "depthFragment", [.rgba8Unorm])); t.setFragmentTexture(map, index: 0)
      t.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); t.endEncoding()
    }
    save(out, "shadow"); save(look, "shadow-map")
    check(texel(out, 38, 70).x == 0 && texel(out, 2, 2).x == 255, "shadow \(texel(out, 38, 70)) light \(texel(out, 2, 2))")
    check(abs(number(map, 38, 70) - 0.25) < 1e-6 && abs(number(map, 96, 70) - 0.28125) < 1e-5, "depth \(number(map, 38, 70)), with bias \(number(map, 96, 70))")
  }

  test("blending, dual source, write mask, MRT, fragment atomics, slices") {
    let out = texture(.rgba8Unorm, 64, 64)
    commands { b in
      let e = b.makeRenderCommandEncoder(descriptor: pass(out, clear: MTLClearColorMake(1, 0.5, 1, 1)))!
      e.setRenderPipelineState(pipeline("screenVertex", "dualFragment", [.rgba8Unorm]) {
        let c = $0.colorAttachments[0]!
        c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .source1Color
      })
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
    }
    save(out, "dual")
    check(near(texel(out, 5, 5), (255, 128, 255, 255)) && near(texel(out, 60, 60), (0, 0, 255, 255)) && near(texel(out, 60, 5), (0, 128, 255, 255)), "dual source")
    commands { b in
      let e = b.makeRenderCommandEncoder(descriptor: pass(out, clear: MTLClearColorMake(0, 0, 0.5, 0)))!
      e.setVertexBytes(triangle, length: 72, index: 0); e.vertex(F4(0, 0, 3, 0), 1); e.fragment(F4(1, 1, 1, 0.25), 0)
      e.setRenderPipelineState(pipeline("triVertex", "triFragment", [.rgba8Unorm]) {
        let c = $0.colorAttachments[0]!
        c.writeMask = [.blue, .alpha]; c.isBlendingEnabled = true; c.sourceRGBBlendFactor = .blendAlpha; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
        c.alphaBlendOperation = .max
      })
      e.setBlendColor(red: 0, green: 0, blue: 0, alpha: 0)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
    }
    check(near(texel(out, 32, 32), (0, 0, 96, 64)), "blend constant, mask and max: \(texel(out, 32, 32))")
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 32, height: 32, mipmapped: true)
    d.textureType = .type2DArray; d.arrayLength = 2; d.usage = [.renderTarget, .shaderRead]; d.storageMode = .private
    let deep = device.makeTexture(descriptor: d)!, one = texture(.rgba8Unorm, 16, 16), marks = device.makeBuffer(length: 256, options: .storageModePrivate)!
    let seen = device.makeBuffer(length: 256, options: .storageModeShared)!, peak = device.makeBuffer(length: 16 * 16 * 8, options: .storageModeShared)!
    commands { b in
      let fill = b.makeBlitCommandEncoder()!; fill.fill(buffer: marks, range: 0..<256, value: 0); fill.endEncoding()
      let p = pass(one)
      p.colorAttachments[1].texture = deep; p.colorAttachments[1].level = 1; p.colorAttachments[1].slice = 1
      p.colorAttachments[1].loadAction = .clear; p.colorAttachments[1].storeAction = .store
      let e = b.makeRenderCommandEncoder(descriptor: p)!
      e.setRenderPipelineState(pipeline("screenVertex", "pairFragment", [.rgba8Unorm, .rgba16Float])); e.setFragmentBuffer(marks, offset: 0, index: 1)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
      let copy = b.makeBlitCommandEncoder()!
      copy.copy(from: marks, sourceOffset: 0, to: seen, destinationOffset: 0, size: 256)
      copy.copy(from: deep, sourceSlice: 1, sourceLevel: 1, sourceOrigin: MTLOriginMake(0, 0, 0), sourceSize: MTLSizeMake(16, 16, 1),
                to: peak, destinationOffset: 0, destinationBytesPerRow: 128, destinationBytesPerImage: 2048)
      copy.endEncoding()
    }
    let counts = seen.contents().bindMemory(to: UInt32.self, capacity: 64)
    check((0..<16).allSatisfy { counts[$0] == 16 } && counts[16] == 0, "atomics in a fragment shader: \(counts[0]), \(counts[15])")
    check(peak.contents().load(fromByteOffset: 2, as: UInt16.self) == 0x4400, "second target keeps 4.0 in half floats")
    check(near(texel(one, 15, 0), (247, 8, 0, 255)), "first target \(texel(one, 15, 0))")
  }

  test("framebuffer fetch, with and without MSAA") {
    for samples in [1, 4] {
      let out = texture(.rgba8Unorm, 64, 64), many = samples > 1 ? texture(.rgba8Unorm, 64, 64, .renderTarget, samples: samples, mode: .memoryless) : out
      let depth = texture(.depth32Float, 64, 64, .renderTarget, samples: samples)
      commands { b in
        let p = pass(many, clear: MTLClearColorMake(1, 0.5, 0, 1))
        if samples > 1 { p.colorAttachments[0].resolveTexture = out; p.colorAttachments[0].storeAction = .multisampleResolve }
        p.depthAttachment.texture = depth; p.depthAttachment.loadAction = .clear; p.depthAttachment.clearDepth = 1; p.depthAttachment.storeAction = .dontCare
        let e = b.makeRenderCommandEncoder(descriptor: p)!, tri = pipeline("triVertex", "triFragment", [.rgba8Unorm], depth: .depth32Float, samples: samples)
        let turn = pipeline("screenVertex", "fetchFragment", [.rgba8Unorm], depth: .depth32Float, samples: samples)
        e.setVertexBuffer(vertices, offset: 0, index: 0); e.fragment(F4(0, 0, 1, 1), 0)
        e.setRenderPipelineState(tri); e.setDepthStencilState(depthState(.less, write: true))
        e.vertex(F4(0, 0, 0.9, 0.3), 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.setRenderPipelineState(turn); e.setDepthStencilState(depthState(.always, write: false))
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        // Depth has to survive the interruption: this green one lies behind the blue one, red by now.
        e.setRenderPipelineState(tri); e.setDepthStencilState(depthState(.less, write: true)); e.fragment(F4(0, 1, 0, 1), 0)
        e.vertex(F4(0, 0, 0.9, 0.6), 1); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        e.endEncoding()
      }
      save(out, "fetch\(samples)")
      check(near(texel(out, 2, 2), (0, 255, 128, 255)), "\(samples) samples, twice round: \(texel(out, 2, 2))")
      let m = texel(out, 32, 12)
      check(m.x > 150 && m.y == 0 && m.z == 0, "\(samples) samples, drawn before: \(m)")
    }
  }

  test("3D textures, compute write then sample") {
    let d = MTLTextureDescriptor()
    d.textureType = .type3D; d.pixelFormat = .rgba16Float; (d.width, d.height, d.depth) = (16, 16, 16); d.usage = [.shaderRead, .shaderWrite]; d.storageMode = .private
    let volume = device.makeTexture(descriptor: d)!, board = texture(.rgba8Unorm, 100, 60, [.shaderRead, .shaderWrite], mode: .private)
    let out = texture(.bgra8Unorm_srgb, 256, 256), flat = texture(.rgba8Unorm, 100, 60)
    let cloud = try device.makeComputePipelineState(function: library.makeFunction(name: "cloud")!), paint = try device.makeComputePipelineState(function: library.makeFunction(name: "paint")!)
    commands { b in
      let c = b.makeComputeCommandEncoder()!
      c.setComputePipelineState(cloud); c.setTexture(volume, index: 0)
      c.dispatchThreadgroups(MTLSizeMake(4, 4, 4), threadsPerThreadgroup: MTLSizeMake(4, 4, 4))
      c.setComputePipelineState(paint); c.setTexture(board, index: 0)
      var red: Float = 0.5
      c.setBytes(&red, length: 4, index: 0)
      c.dispatchThreads(MTLSizeMake(100, 60, 1), threadsPerThreadgroup: MTLSizeMake(8, 8, 1))
      c.endEncoding()
      let e = b.makeRenderCommandEncoder(descriptor: pass(out))!
      e.setRenderPipelineState(pipeline("screenVertex", "volumeFragment", [.bgra8Unorm_srgb])); e.setFragmentTexture(volume, index: 0)
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
      let f = b.makeRenderCommandEncoder(descriptor: pass(flat))!
      f.setRenderPipelineState(pipeline("screenVertex", "textureFragment", [.rgba8Unorm])); f.setFragmentTexture(board, index: 0); f.fragment(F4(1, 1, 0, 0), 0)
      f.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); f.endEncoding()
    }
    save(out, "volume"); save(flat, "compute")
    check(near(texel(flat, 2, 2), (128, 64, 0, 255)) && near(texel(flat, 20, 2), (0, 128, 255, 255)) && near(texel(flat, 99, 59), (0, 128, 255, 255)), "compute picture to its last texel \(texel(flat, 99, 59))")
  }
}
