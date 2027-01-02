import Metal
import simd

/// The passes that belong to takes. One for the whole app.
final class TakeStage {
  // Laid out as TakePaint in Take.metal.
  private struct Paint {
    var flash = V4.zero, dark = V4.zero, light = V4.zero, lines = V4.zero
    var origin = V4(0.5, 0.5, 0, 0), tint = V4.zero, near = V4.zero, far = V4.zero
    var streak = V4.zero, view = V4(1, 0, 0, 0)
  }
  // Laid out as TakeAir in Take.metal: way back, clip, eye and count, then four for each wave.
  private func air(_ s: Screen, _ eye: V3, _ clip: simd_float4x4) -> [V4] {
    let list = s.pulses.filter { $0.power != 0 || $0.rim > 0 }.prefix(8)
    var data = [clip.inverse, clip].flatMap { [$0.columns.0, $0.columns.1, $0.columns.2, $0.columns.3] }
    data.append(V4(eye, Float(list.count)))
    for p in list {
      let n = length(p.facing) > 0.01 ? normalize(p.facing) : .zero
      data += [V4(p.at, p.radius), V4(n, max(0.01, p.width)), V4(p.tint, p.rim), V4(Float(p.rings), p.gap, p.power, 0)]
    }
    return data + [V4](repeating: .zero, count: 41 - data.count)
  }
  private let device: MTLDevice, library: MTLLibrary, samples: Int
  private let backdrop, screen: MTLRenderPipelineState
  private let behind: MTLDepthStencilState
  private lazy var atmosphere = MoveAtmosphere(device, library)
  private var surfaces = [BattleBeat.Move: TakeSurface?]()

  init(_ device: MTLDevice, _ library: MTLLibrary, samples: Int) throws {
    (self.device, self.library, self.samples) = (device, library, samples)
    let p = MTLRenderPipelineDescriptor()
    p.vertexFunction = library.makeFunction(name: "takeVertex")
    p.fragmentFunction = library.makeFunction(name: "takeBackdrop")
    p.colorAttachments[0].pixelFormat = .bgra8Unorm_srgb
    p.depthAttachmentPixelFormat = .depth32Float
    p.rasterSampleCount = samples
    backdrop = try device.makeRenderPipelineState(descriptor: p)
    p.fragmentFunction = library.makeFunction(name: "takeScreen")
    p.depthAttachmentPixelFormat = .invalid
    p.rasterSampleCount = 1
    let color = p.colorAttachments[0]!
    color.isBlendingEnabled = true
    color.sourceRGBBlendFactor = .one
    color.destinationRGBBlendFactor = .source1Color
    color.sourceAlphaBlendFactor = .one
    color.destinationAlphaBlendFactor = .zero
    screen = try device.makeRenderPipelineState(descriptor: p)
    let d = MTLDepthStencilDescriptor()
    d.depthCompareFunction = .always
    d.isDepthWriteEnabled = false
    behind = device.makeDepthStencilState(descriptor: d)!
  }

  func reset() { surfaces.removeAll() }

  func surface(_ run: TakeRun) -> TakeSurface? {
    if let known = surfaces[run.move] { return known }
    // Both fire sequences use the same large sheets. Retain only one set.
    if run.move == .blastBurn { surfaces.removeValue(forKey: .outrage) }
    if run.move == .outrage { surfaces.removeValue(forKey: .blastBurn) }
    let made = type(of: run.take).surface(device, library, samples: samples)
    if let painter = made as? MoveCanvas.Painter { painter.atmosphere = atmosphere }
    surfaces[run.move] = .some(made)
    return made
  }

  private func paint(_ s: Screen, _ cue: Cue, _ court: Court, _ clip: simd_float4x4) -> Paint {
    var p = Paint()
    p.flash = s.flash
    p.dark = V4(s.dark, s.two)
    p.light = V4(s.light, s.wet)
    p.lines = V4(s.linesTint, s.lines)
    var from = V2(0.5, 0.5)
    if let at = s.linesFrom {
      let q = clip * V4(at, 1)
      if q.w > 0.01 { from = V2(0.5 + 0.5 * q.x / q.w, 0.5 - 0.5 * q.y / q.w) }
    }
    p.origin = V4(from.x, from.y, s.vignette, s.bars)
    p.tint = s.tint
    p.near = V4(s.ground.0, s.slant)
    p.far = V4(s.ground.1, s.rush)
    p.streak = V4(s.streak, cue.t / 60)
    p.view = V4(court.aspect, s.backdrop, 0, 0)
    return p
  }

  /// First thing in the scene pass. The creature is drawn over it as usual.
  func open(_ e: MTLRenderCommandEncoder, _ s: Screen, _ cue: Cue, _ court: Court) {
    var p = paint(s, cue, court, matrix_identity_float4x4)
    e.setDepthStencilState(behind)
    e.setRenderPipelineState(backdrop)
    e.setFragmentBytes(&p, length: MemoryLayout<Paint>.stride, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
  }

  /// Last, over the finished picture.
  func close(_ e: MTLRenderCommandEncoder, _ picture: MTLTexture?, _ depth: MTLTexture?, _ s: Screen, _ cue: Cue, _ court: Court,
             _ view: TakeView) {
    let clip = view.clip, waves = depth == nil ? 0 : s.pulses.count
    guard s.flash.w > 0 || s.two > 0 || s.lines > 0 || s.vignette > 0 || s.tint.w > 0 || s.bars > 0 || s.wet > 0 || waves > 0
    else { return }
    var p = paint(s, cue, court, clip)
    e.setRenderPipelineState(screen)
    e.setFragmentBytes(&p, length: MemoryLayout<Paint>.stride, index: 0)
    e.setFragmentTexture(picture, index: 0)
    var data = air(s, view.eye, clip)
    if depth == nil { data[8].w = 0 }
    e.setFragmentBytes(data, length: 16 * data.count, index: 1)
    e.setFragmentTexture(depth, index: 1)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
  }
}

extension Lens {
  /// Perspective and view in one, with the depth range of the battle camera.
  func clip(_ aspect: Float) -> simd_float4x4 {
    let t = 1 / tan(fov * .pi / 360)
    let c = cos(roll), s = sin(roll)
    let z = normalize(eye - look)
    let x = normalize(cross(V3(0, 1, 0), z)), y = cross(z, x)
    let view = simd_float4x4(rows: [
      V4(x, -dot(x, eye)), V4(y, -dot(y, eye)), V4(z, -dot(z, eye)), V4(0, 0, 0, 1),
    ])
    return simd_float4x4(rows: [
      V4(c * t / aspect, -s * t / aspect, 0, 0), V4(s * t, c * t, 0, 0),
      V4(0, 0, -1.002, -0.1), V4(0, 0, -1, 0),
    ]) * view
  }
}

extension BattleStage {
  /// Tiles from the origin of a model to the middle between its feet.
  static func stance(_ event: Encounter, _ slot: Int32) -> Float {
    guard event.duel.costumes[slot]?.pack.movesByName != true else { return 0 }
    return (slot == event.allySlot ? event.ally.species : event.foe.species) == 334 ? 0.95 : 0
  }

  /// Where the two stand, for a take. `poses` are the placed ones, before acting.
  func court(_ event: Encounter, _ poses: [Int32: Pose], side: Float, aspect: Float) -> Court {
    let own = event.allySlot, other = event.foeSlot
    func feet(_ slot: Int32) -> V3? { poses[slot].map { V3($0.position.x, 0, $0.position.y) } }
    let a = Self.resting(own, event.ally.species, event.duel.costumes[own])
    let b = Self.resting(other, event.foe.species, event.duel.costumes[other])
    var c = Court()
    // Some models stand well in front of their own origin.
    let lead = V2(Self.stance(event, own), Self.stance(event, other))
    var ally = feet(own) ?? c.user, foe = feet(other) ?? c.target
    let lane = normalize(foe - ally)
    ally += lane * lead.x
    foe -= lane * lead.y
    c.side = side
    c.aspect = aspect
    c.ground = event.ground
    c.user = side > 0 ? ally : foe
    c.target = side > 0 ? foe : ally
    c.userBody = side > 0 ? a : b
    c.targetBody = side > 0 ? b : a
    c.userTop = side > 0 ? a.top.y : b.top.y
    c.targetTop = side > 0 ? b.top.y : a.top.y
    c.userFront = side > 0 ? a.front - lead.x : b.front - lead.y
    c.targetFront = side > 0 ? b.front - lead.y : a.front - lead.x
    // Only use custom performance tracks and named bone offsets for the rig
    // they were authored against. Replacement models retain their own motion.
    let allyRig = event.duel.costumes[own]?.pack.movesByName == true ? 0 : event.ally.species
    let foeRig = event.duel.costumes[other]?.pack.movesByName == true ? 0 : event.foe.species
    c.userSpecies = side > 0 ? allyRig : foeRig
    c.targetSpecies = side > 0 ? foeRig : allyRig
    return c
  }
}

/// What the renderer needs of a running take for one frame.
struct TakeFrame {
  let run: TakeRun
  var court: Court, screen: Screen, lens: Lens
  var user, target: Act
  var view = TakeView()
  let userSlot, targetSlot: Int32
  var cue: Cue { run.cue }

  init?(_ event: Encounter, _ poses: inout [Int32: Pose], aspect: Float) {
    guard let run = event.take else { return nil }
    self.run = run
    userSlot = run.side > 0 ? event.allySlot : event.foeSlot
    targetSlot = run.side > 0 ? event.foeSlot : event.allySlot
    court = event.stage.court(event, poses, side: run.side, aspect: aspect)
    screen = run.take.screen(run.cue, court)
    lens = run.lens(court)
    user = run.take.act(.user, run.cue, court)
    target = run.take.act(.target, run.cue, court)
    for (slot, act, facing) in [(userSlot, user, Float(1)), (targetSlot, target, Float(-1))] {
      guard var p = poses[slot] else { continue }
      let move = court.near * act.offset.x + court.forward * act.offset.z
      p.position += V2(move.x, move.z)
      p.lift += act.offset.y
      // Turn about the feet, wherever the model has its origin.
      let foot = V3(0, 0, BattleStage.stance(event, slot))
      func set(_ p: Pose) -> V3 { (simd_quatf(angle: p.yaw, axis: V3(0, 1, 0)) * simd_quatf(angle: p.tilt, axis: V3(1, 0, 0))).act(foot) }
      let before = set(p)
      p.tilt += act.pitch
      // Both turn towards the audience for a positive turn.
      p.yaw -= act.turn * facing * run.side
      let slip = before - set(p)
      p.position += V2(slip.x, slip.z)
      p.lift += slip.y
      p.scale *= act.scale
      p.flash = act.flash
      p.action = V4(act.squash, act.stretch, act.bank, 0)
      poses[slot] = p
      if slot == userSlot { view.user = p } else { view.target = p }
    }
    if screen.backdrop > 0 {
      let keep = screen.solo == .user ? userSlot : targetSlot
      poses = poses.filter { $0.key == keep }
    } else if !screen.cast {
      poses = poses.filter { $0.key == userSlot || $0.key == targetSlot }
    }
    view.eye = lens.eye
    view.look = lens.look
    view.clip = lens.clip(aspect)
    view.tick = Float(event.tick)
  }

  /// Mixes the battle's own camera into the lens, by `screen.home`.
  mutating func lean(on clip: simd_float4x4, _ eye: V3, _ aspect: Float) {
    let k = screen.home, rows = clip.transpose
    let ahead = normalize(V3(rows.columns.3.x, rows.columns.3.y, rows.columns.3.z))
    let up = V3(rows.columns.1.x, rows.columns.1.y, rows.columns.1.z)
    var own = Lens(eye: eye, look: eye + ahead * length(lens.look - lens.eye), fov: 360 / .pi * atan(1 / length(up)))
    let side = normalize(cross(ahead, V3(0, 1, 0)))
    own.roll = asin(max(-1, min(1, dot(normalize(up), side))))
    lens.eye += (own.eye - lens.eye) * k
    lens.look += (own.look - lens.look) * k
    lens.fov += (own.fov - lens.fov) * k
    lens.roll += (own.roll - lens.roll) * k
    view.eye = lens.eye
    view.look = lens.look
    view.clip = lens.clip(aspect)
  }

  /// Skinned creatures take squash and bank through their joints.
  func shape(_ palettes: inout [Int32: [simd_float4x4]]) {
    for (slot, act) in [(userSlot, user), (targetSlot, target)] {
      guard act.squash != 0 || act.stretch != 0 || act.bank != 0, let joints = palettes[slot] else { continue }
      let tall = 1 - act.squash + act.stretch, wide = 1 + 0.45 * act.squash - 0.35 * act.stretch
      let c = cos(act.bank), s = sin(act.bank)
      let m = simd_float4x4(rows: [
        V4(c * wide, -s * tall, 0, 0), V4(s * wide, c * tall, 0, 0), V4(0, 0, wide, 0), V4(0, 0, 0, 1),
      ])
      palettes[slot] = joints.map { m * $0 }
    }
  }

  var lamp: BattleInk.Impact {
    guard let l = run.take.lamp(cue, court) else { return BattleInk.Impact() }
    return BattleInk.Impact(source: V4(l.at, 100 + l.radius), impulse: V4(0, 1, 0, l.strength),
                            tint: V4(l.color, max(0.001, l.ambient)))
  }
}
