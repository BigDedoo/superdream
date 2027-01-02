import MetalKit
import simd

private struct TradeLens {
  var area, flow: SIMD4<Float>
  var place = SIMD4<Float>.zero, origin = SIMD4<Float>.zero
}

final class NPCTradeScene {
  private let meadow: EvolutionRenderer
  private let poseActor: (EvolutionMesh, EvolutionAct) -> [simd_float4x4]
  private let shell: EvolutionMesh
  private let gate, model: MTLRenderPipelineState
  private let solid: MTLDepthStencilState
  private var depth: MTLTexture?

  init(
    _ device: MTLDevice, root: URL, page: NPCTradePage, library: MTLLibrary? = nil,
    actor: @escaping (EvolutionMesh, EvolutionAct) -> [simd_float4x4]
  ) throws {
    guard let library = library ?? device.makeDefaultLibrary() else { throw EvolutionFailure.metal }
    poseActor = { mesh, act in
      let body = actor(mesh, act)
      guard mesh.species == 52 || mesh.species == 353, !mesh.movesByName,
        mesh.joints.count == body.count
      else { return body }
      // These two arrivals have spread-arm binds. Fold both paws forward
      // from their own shoulders, opening the elbows in the launch.
      var posed = body
      let breath = sin(Float(act.tick) * 0.044)
      let jump = act.leap.map { sin(.pi * min(1, $0 / 70)) } ?? 0
      for (i, joint) in mesh.joints.enumerated() {
        let parent = joint.parent
        guard parent >= 0 else { continue }
        let name = joint.name
        let arm = name.hasSuffix("LArm") || name.hasSuffix("RArm")
        let elbow = name.hasSuffix("LForeArm") || name.hasSuffix("RForeArm")
        if arm || elbow {
          let side: Float = joint.pivot.x > 0 ? 1 : -1
          let drop: Float = arm ? 1.12 + 0.06 * breath - 0.65 * jump : -0.48
          let turn: Float = arm ? 0.42 : 0.96
          let q =
            simd_quatf(angle: -side * drop, axis: SIMD3(0, 0, 1))
            * simd_quatf(angle: -side * turn, axis: SIMD3(0, 1, 0))
          var bend = simd_float4x4(q)
          bend.columns.3 = SIMD4(joint.pivot - q.act(joint.pivot), 1)
          posed[i] = posed[parent] * body[parent].inverse * body[i] * bend
        } else if posed[parent] != body[parent] {
          posed[i] = posed[parent] * body[parent].inverse * body[i]
        }
      }
      return posed
    }
    var pair = EvolutionState()
    pair.source = page.state.source
    pair.target = page.state.target
    pair.shiny = page.state.shiny
    meadow = try EvolutionRenderer(
      device, root: root, state: pair, library: library,
      targetShiny: page.state.receivedShiny, actor: poseActor)
    // The same shell thrown by Capture and Wally.
    shell = try EvolutionMesh(
      device, root: root, species: 401, shiny: false,
      directory: root.appendingPathComponent("rescue"), actor: 401)
    func pipeline(_ vertex: String, _ fragment: String, blend: Bool) throws
      -> MTLRenderPipelineState
    {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = library.makeFunction(name: vertex)
      d.fragmentFunction = library.makeFunction(name: fragment)
      d.depthAttachmentPixelFormat = .depth32Float
      let color = d.colorAttachments[0]!
      color.pixelFormat = .bgra8Unorm_srgb
      color.isBlendingEnabled = blend
      color.writeMask = [.red, .green, .blue]
      color.sourceRGBBlendFactor = .sourceAlpha
      color.destinationRGBBlendFactor = .oneMinusSourceAlpha
      return try device.makeRenderPipelineState(descriptor: d)
    }
    gate = try pipeline("tradePaper", "tradeGate", blend: true)
    model = try pipeline("tradeModel", "tradePigment", blend: false)
    let d = MTLDepthStencilDescriptor()
    d.depthCompareFunction = .less
    d.isDepthWriteEnabled = true
    guard let solid = device.makeDepthStencilState(descriptor: d) else {
      throw EvolutionFailure.metal
    }
    self.solid = solid
  }

  func encode(
    _ page: NPCTradePage, layout: EvolutionLayout, reduced: Bool,
    into image: MTLTexture
  ) -> MTLCommandBuffer? {
    let s = page.state
    let p = s.phase
    let time = reduced ? 0 : Float(s.frame % 65536) / 60
    let size = CGSize(width: image.width, height: image.height)
    let opening = p == 167
    let release: Float
    switch p {
    case 167: release = max(0, Float(s.timer) - 15)
    case 267: release = 46 + page.age
    case 68: release = 62 + Float(s.timer)
    case 69: release = 312 + Float(s.timer)
    default: release = 372
    }
    // Borrow the evolution meadow and its reveal, without running the
    // metamorphosis. Flight between portraits is driven by the trade OBJs.
    var pose = EvolutionState()
    pose.phase = 2
    pose.element = s.element
    let sealed = opening && s.timer < 15
    if page.receiving && page.portrait && !sealed {
      pose.transformed = true
      pose.phase = 9
      pose.effect = 672 + Int32(release)
    }
    var shot = EvolutionShot(
      EvolutionPage(pose, previous: nil), layout: layout,
      cast: meadow.cast, size: size, reduced: reduced)
    shot.frame.eye.w = time
    shot.frame.beat.w = time
    shot.frame.screen.z = 1.04
    shot.before.tick = Int(s.frame)
    shot.after.tick = Int(s.frame)
    shot.before.cry = p == 11 ? Float(s.timer) * 2 : nil
    let recall = p == 12 ? min(1, max(0, -Float(s.lift) / 12)) : 0
    // Keep the full silhouette clear of the ink, even on the short deck.
    let zoom: Float = !pose.transformed && !reduced ? 0.64 : 0.89
    let l = layout.lens
    var crop = matrix_identity_float4x4
    crop.columns.0.x = zoom
    crop.columns.1.y = zoom
    crop.columns.3.x = l.x * (1 - zoom)
    crop.columns.3.y = l.y * (1 - zoom)
    shot.frame.clip = crop * shot.frame.clip
    shot.frame.lens.z *= zoom
    shot.frame.lens.w *= zoom
    if !page.portrait || (p == 0 && !s.returning) || sealed {
      shot.frame.old.fit.x = 0
      shot.frame.mood.y = 0.68
    } else if p == 1 && !reduced {
      shot.frame.old.fit.y -= Float(s.entry) / (160 * meadow.cast.old.scale)
    } else if p == 12 {
      shot.frame.old.fit.x *= 1 - recall
      shot.frame.old.fit.w = recall * meadow.cast.old.height
      shot.frame.old.look.y = recall
    }
    if s.returning { shot.frame.screen.z *= max(0, 1 - page.age / 18) }
    guard let command = meadow.encode(shot, into: image) else { return nil }
    if page.portrait && p != 12 && !(opening && s.timer < 24) { return command }

    if depth?.width != image.width || depth?.height != image.height {
      let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .depth32Float,
        width: image.width, height: image.height, mipmapped: false)
      d.storageMode = .private
      d.usage = .renderTarget
      depth = image.device.makeTexture(descriptor: d)
    }
    guard let depth else { return nil }
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = image
    pass.colorAttachments[0].loadAction = .load
    pass.colorAttachments[0].storeAction = .store
    pass.depthAttachment.texture = depth
    pass.depthAttachment.loadAction = .clear
    pass.depthAttachment.clearDepth = 1
    guard let e = command.makeRenderCommandEncoder(descriptor: pass) else { return nil }
    let arriving = page.receiving
    let light = opening ? min(1, (24 - Float(s.timer)) / 9) : p == 12 ? recall : 1
    // Expand into the shaft with the affine background. As the camera
    // scrolls to the midpoint, the two ends of the passage come together.
    let aperture: Float
    switch p {
    case 14, 20...22, 52, 60...64: aperture = 0
    case 23, 51: aperture = max(0, min(1, (1024 - Float(s.zoom)) / 896))
    default: aperture = 1
    }
    let travel: Float
    switch p {
    case 26...28, 47, 144...146, 46: travel = (348 - Float(s.scroll)) / 182
    case 29...43, 200: travel = 1
    default: travel = 0
    }
    let radius = reduced ? 0.72 : 0.44 + aperture * 0.23 + 0.14 * travel + 0.04 * sin(time * 3)
    var lens = TradeLens(
      area: layout.lens, flow: SIMD4(time * 1.6, radius, arriving ? -1 : 1, light))
    lens.place.x = page.portrait || reduced ? 0 : aperture
    lens.place.y = travel
    let bytes = MemoryLayout<TradeLens>.stride
    e.setRenderPipelineState(gate)
    e.setVertexBytes(&lens, length: bytes, index: 1)
    e.setFragmentBytes(&lens, length: bytes, index: 1)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.setRenderPipelineState(model)
    e.setDepthStencilState(solid)
    func draw(_ mesh: EvolutionMesh, _ x: Float, _ y: Float, _ scale: Float, _ yaw: Float) {
      lens.place = SIMD4(x, y, scale, yaw)
      lens.origin.y = mesh.species == 401 ? 0 : mesh.extent.y * 0.5
      let bones =
        mesh.joints.isEmpty
        ? [matrix_identity_float4x4] : poseActor(mesh, EvolutionAct(tick: Int(s.frame)))
      bones.withUnsafeBytes { e.setVertexBytes($0.baseAddress!, length: $0.count, index: 3) }
      for part in mesh.parts {
        lens.origin.w = part.skin > 0 ? 1 : 0
        e.setVertexBytes(&lens, length: bytes, index: 1)
        e.setVertexBuffer(part.buffer, offset: part.skin, index: 2)
        e.setVertexBuffer(part.buffer, offset: 0, index: 0)
        e.setFragmentTexture(part.texture, index: 0)
        e.drawIndexedPrimitives(
          type: .triangle, indexCount: part.count, indexType: .uint32,
          indexBuffer: part.buffer, indexBufferOffset: part.start)
      }
    }
    if p == 38 {
      func cross(_ mesh: EvolutionMesh, _ y: Int32, _ side: Float) {
        let height = (80 - Float(y)) / 118
        let scale = 0.74 / max(mesh.extent.y, 2 * mesh.extent.x, 2 * mesh.extent.z)
        draw(mesh, side * 0.41, reduced ? 0 : height, scale, -side * 0.46)
      }
      cross(meadow.source, s.outgoingY, -1)
      cross(meadow.target, s.incomingY, 1)
    } else {
      let y: Float
      switch p {
      case 12: y = 0.46
      case 13: y = (61 - Float(s.shellY)) / 64
      case 65: y = (45 - Float(s.shellY)) / 64
      case 167, 66, 67: y = -0.48
      case 14, 20: y = max(0, 1 - page.age / 20)
      case 62: y = min(0.71, page.age / 30)
      case 63, 64: y = 0.71
      case 200, 43: y = (80 - Float(s.outgoingY)) / 122
      case 29, 30: y = 0.74
      case 41, 42: y = 0.82
      default: y = 0.18 * sin(time * 2.5)
      }
      let spin: Float = reduced ? 0 : (arriving ? -1 : 1) * time * 2.8
      let scale = page.portrait ? 1.25 : 1.25 + 0.7 * aperture
      if (32...39).contains(p) {
        // Opposing streams converge, then split after the crossing.
        draw(shell, -0.36, reduced ? 0 : (80 - Float(s.outgoingY)) / 110, 1.24, spin)
        draw(shell, 0.36, reduced ? 0 : (80 - Float(s.incomingY)) / 110, 1.24, -spin)
      } else if p != 40 {
        draw(shell, 0, reduced ? 0 : y, scale * (opening ? light : 1), spin)
      }
    }
    e.endEncoding()
    return command
  }
}
