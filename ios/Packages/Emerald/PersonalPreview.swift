import Foundation
import MetalCore
import MetalKit
import simd

/// A private stage for one converted model. Never mount the directory, register
/// a battler with BattleStage or borrow the running cartridge's clock.
private final class PersonalStage {
  let queue: MTLCommandQueue
  let samples: Int
  private let backdrop, body, shade: MTLRenderPipelineState
  private let depth: MTLDepthStencilState
  private let shadow: MTLTexture
  private let mesh: EvolutionMesh
  private let event: Encounter
  private let animator: FighterRigs.Animator?
  private let tiles: [SpeciesAppearance.Tiles?]
  private let fit: Fit

  init(_ device: MTLDevice, library: MTLLibrary, species: Int32, folder: URL) throws {
    let data = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
    let pack = try JSONDecoder().decode(SpeciesAppearance.Pack.self, from: data)
    guard pack.species == species, (1...439).contains(species),
      let appearance = SpeciesAppearance(pack: pack, directory: folder),
      let queue = device.makeCommandQueue()
    else { throw EvolutionFailure.pack }
    self.queue = queue
    mesh = try EvolutionMesh(
      device, root: folder, species: Int(species), shiny: pack.shiny,
      directory: folder, actor: pack.actor)
    event = PersonalMotion.idle(species)
    if mesh.joints.isEmpty {
      animator = nil
    } else if let motion = mesh.bodyMotion {
      animator = PersonalMotion.byName(motion)
    } else if mesh.usesPackRig {
      let motion = AppearanceMotion(mesh.joints)
      animator = { _, _, event in motion.palette(event, side: 1) }
    } else {
      animator = PersonalMotion.animator(species)
    }
    let rooted = ArtworkCheck.requiresSingleRoot(Int(species), count: pack.joints)
    guard mesh.joints.count == pack.joints,
      !rooted || mesh.joints.dropFirst().allSatisfy({ $0.parent >= 0 }),
      mesh.joints.allSatisfy({ $0.parent >= -1 && length_squared($0.pivot).isFinite }),
      pack.joints == 0 || ((mesh.movesByName || pack.joints == PersonalMotion.expected[species]) && animator != nil)
    else { throw EvolutionFailure.pack }
    let iris = appearance.materials.contains(where: { $0.isIris })
    tiles = mesh.parts.map { part in
      guard pack.joints > 0, let tile = appearance.material(for: part.textureIndex)?.tiles,
        !(iris && tile.feature == .eyes)
      else { return nil }
      return tile
    }
    fit = try Fit(mesh, event, animator)

    let count = device.supportsTextureSampleCount(4) ? 4 : 1
    samples = count
    func pipeline(_ vertex: String, _ fragment: String, mask: Bool = false) throws
      -> MTLRenderPipelineState
    {
      let desc = MTLRenderPipelineDescriptor()
      desc.vertexFunction = library.makeFunction(name: vertex)
      desc.fragmentFunction = library.makeFunction(name: fragment)
      desc.colorAttachments[0].pixelFormat = mask ? .r8Unorm : .bgra8Unorm_srgb
      desc.depthAttachmentPixelFormat = mask ? .invalid : .depth32Float
      desc.rasterSampleCount = mask ? 1 : count
      if mask {
        desc.colorAttachments[0].isBlendingEnabled = true
        desc.colorAttachments[0].rgbBlendOperation = .max
      }
      return try device.makeRenderPipelineState(descriptor: desc)
    }
    backdrop = try pipeline("personalCanvas", "personalBackdrop")
    body = try pipeline("personalVertex", "personalPaint")
    shade = try pipeline("personalVertex", "personalShadow", mask: true)
    let z = MTLDepthStencilDescriptor()
    z.depthCompareFunction = .less
    z.isDepthWriteEnabled = true
    let mask = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r8Unorm, width: 256, height: 256, mipmapped: false)
    mask.usage = [.renderTarget, .shaderRead]
    mask.storageMode = .private
    guard let depth = device.makeDepthStencilState(descriptor: z),
      let shadow = device.makeTexture(descriptor: mask)
    else { throw EvolutionFailure.metal }
    self.depth = depth
    self.shadow = shadow
  }

  /// Coils and folded wings can be much smaller than the bind pose. Frame the
  /// idle motion once, so breathing never changes the focal length.
  private struct Fit {
    let center, half: SIMD3<Float>
    let radius: Float
    init(_ mesh: EvolutionMesh, _ event: Encounter, _ animator: FighterRigs.Animator?) throws {
      var low = SIMD3<Float>(repeating: .infinity)
      var high = -low
      for tick in animator == nil ? [1] : [1, 34, 91, 155, 213] {
        event.tick = tick
        let pose = animator?(mesh.joints, event.ally.species, event.performer(event.allySlot)) ?? []
        guard pose.count == mesh.joints.count else { throw EvolutionFailure.pack }
        for part in mesh.parts {
          let bytes = part.buffer.contents()
          for i in 0..<part.vertices {
            let v = bytes.loadUnaligned(fromByteOffset: i * 20, as: SIMD4<Int16>.self)
            var p = SIMD3<Float>(Float(v.x), Float(v.y), Float(v.z)) / 768
            if part.skin != 0 {
              let base = part.skin + i * 8
              let joints = bytes.loadUnaligned(fromByteOffset: base, as: SIMD4<UInt8>.self)
              let weights = bytes.loadUnaligned(fromByteOffset: base + 4, as: SIMD4<UInt8>.self)
              var q = SIMD4<Float>.zero
              for j in 0..<4 where weights[j] != 0 {
                q += (pose[Int(joints[j])] * SIMD4(p, 1)) * Float(weights[j])
              }
              guard q.w > 0 else { throw EvolutionFailure.pack }
              p = SIMD3(q.x, q.y, q.z) / q.w
            }
            guard length_squared(p).isFinite else { throw EvolutionFailure.pack }
            low = simd_min(low, p)
            high = simd_max(high, p)
          }
        }
      }
      center = (high + low) / 2
      half = high - center
      radius = max(0.001, hypot(half.x, half.z))
    }
  }

  private struct Lens: FrameUniforms {
    let origin, turn, scale: SIMD4<Float>
  }

  func encode(
    _ command: MTLCommandBuffer, into pass: MTLRenderPassDescriptor,
    size: CGSize, tick: Int, yaw: Float, pitch: Float, zoom: Float
  ) -> Bool {
    guard size.width > 0, size.height > 0 else { return false }
    event.tick = tick
    let actor = event.performer(event.allySlot)
    let id = event.ally.species
    let pose = animator?(mesh.joints, id, actor) ?? [matrix_identity_float4x4]
    guard pose.count == max(1, mesh.joints.count) else { return false }
    let aspect = Float(size.width / size.height)
    let span = max(fit.half.y, fit.radius)
    let y = fit.half.y / span
    let r = fit.radius / span
    let turn = SIMD4(cos(yaw), sin(yaw), cos(pitch), sin(pitch))
    // A long tail facing away from the viewer should not force the entire
    // model into a thumbnail. Ease back as its profile comes into view.
    let across = (abs(turn.x) * fit.half.x + abs(turn.y) * fit.half.z) / span
    let width = min(r, max(0.62 * r, across))
    let scale = 0.88 * zoom / max(width / aspect, y * turn.z + r * turn.w)
    let lens = Lens(
      origin: SIMD4(fit.center, 1 / span), turn: turn,
      scale: SIMD4(scale / aspect, scale, y, r))
    // The four linked actors use a dedicated eye slot in the rescue scene.
    // Before linking, its index is local to this two-texture model.
    let eye = animator != nil && Duel.builtIn.contains(id) ? (id == 288 ? 1 : 2) : -1
    let blink = id == 283 ? MudkipRig.eyeOffset(id, actor) : actor.eyeOffset(id)
    func draw(_ encoder: MTLRenderCommandEncoder, casting: Bool) {
      encoder.setRenderPipelineState(casting ? shade : body)
      lens.bind(encoder, casting: casting)
      for (i, part) in mesh.parts.enumerated() {
        let uv =
          part.textureIndex == eye
          ? blink : tiles[i].map { actor.expression(id, tiles: $0) } ?? .zero
        var detail = SIMD4<Float>(uv.x, uv.y, part.skin == 0 ? 0 : 1, casting ? 1 : 0)
        encoder.setVertexBytes(&detail, length: MemoryLayout.size(ofValue: detail), index: 3)
        MeshSlice.bindSkin(encoder, buffer: part.buffer, offset: part.skin, joints: pose)
        encoder.setFragmentTexture(part.texture, index: 0)
        MeshSlice(
          vertices: part.buffer, offset: 0, nextOffset: 0, indices: part.buffer,
          indexOffset: part.start, count: part.count
        ).draw(encoder)
      }
      encoder.endEncoding()
    }
    let mask = MTLRenderPassDescriptor()
    mask.colorAttachments[0].texture = shadow
    mask.colorAttachments[0].loadAction = .clear
    mask.colorAttachments[0].storeAction = .store
    guard let first = command.makeRenderCommandEncoder(descriptor: mask) else { return false }
    draw(first, casting: true)
    guard let second = command.makeRenderCommandEncoder(descriptor: pass) else { return false }
    second.setRenderPipelineState(backdrop)
    lens.bind(second, casting: false)
    second.setFragmentTexture(shadow, index: 0)
    second.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    second.setDepthStencilState(depth)
    draw(second, casting: false)
    return true
  }
}

#if canImport(UIKit)
  import UIKit

  @MainActor enum PersonalPreview {
    static func controller(species: Int32, in folder: URL) -> UIViewController? {
      guard let device = MTLCreateSystemDefaultDevice(), let library = device.makeDefaultLibrary(),
        let stage = try? PersonalStage(device, library: library, species: species, folder: folder)
      else { return nil }
      return Portrait(stage)
    }

    private final class Canvas: MTKView {
      var moved: (() -> Void)?
      override func didMoveToWindow() {
        super.didMoveToWindow()
        moved?()
      }
    }

    private final class Portrait: UIViewController, MTKViewDelegate {
      private let stage: PersonalStage
      private let canvas: Canvas
      private var visible = false
      private var previous: CFTimeInterval?
      private var elapsed: CFTimeInterval = 0
      private var yaw: Float = -0.36, pitch: Float = 0.18, zoom: Float = 1
      private var turning = true

      init(_ stage: PersonalStage) {
        self.stage = stage
        canvas = Canvas(frame: .zero, device: stage.queue.device)
        super.init(nibName: nil, bundle: nil)
        canvas.isPaused = true
        canvas.colorPixelFormat = .bgra8Unorm_srgb
        canvas.depthStencilPixelFormat = .depth32Float
        canvas.sampleCount = stage.samples
        canvas.preferredFramesPerSecond = 60
        canvas.delegate = self
        canvas.moved = { [weak self] in self?.refresh() }
        let drag = UIPanGestureRecognizer(target: self, action: #selector(orbit))
        drag.maximumNumberOfTouches = 1
        canvas.addGestureRecognizer(drag)
        canvas.addGestureRecognizer(
          UIPinchGestureRecognizer(target: self, action: #selector(magnify)))
        let reset = UITapGestureRecognizer(target: self, action: #selector(home))
        reset.numberOfTapsRequired = 2
        canvas.addGestureRecognizer(reset)
        for name in [
          UIScene.didActivateNotification, UIScene.willDeactivateNotification,
          UIAccessibility.reduceMotionStatusDidChangeNotification,
        ] {
          NotificationCenter.default.addObserver(
            self, selector: #selector(update), name: name, object: nil)
        }
      }

      required init?(coder: NSCoder) { nil }
      override func loadView() { view = canvas }

      override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visible = true
        refresh()
      }

      override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        visible = false
        refresh()
      }

      @objc private func update(_ note: Notification) {
        if let scene = note.object as? UIScene, scene !== canvas.window?.windowScene { return }
        refresh(deactivating: note.name == UIScene.willDeactivateNotification)
      }

      private func refresh(deactivating: Bool = false) {
        let active =
          visible && !deactivating
          && canvas.window?.windowScene?.activationState == .foregroundActive
        let manual = UIAccessibility.isReduceMotionEnabled
        previous = nil
        canvas.enableSetNeedsDisplay = active && manual
        canvas.isPaused = !active || manual
        if active && manual { canvas.setNeedsDisplay() }
      }

      @objc private func orbit(_ drag: UIPanGestureRecognizer) {
        turning = false
        let delta = drag.translation(in: canvas)
        let scale = Float.pi / Float(max(1, min(canvas.bounds.width, canvas.bounds.height)))
        yaw += Float(delta.x) * scale
        pitch = min(0.85, max(0.065, pitch - Float(delta.y) * scale))
        drag.setTranslation(.zero, in: canvas)
        canvas.setNeedsDisplay()
      }

      @objc private func magnify(_ pinch: UIPinchGestureRecognizer) {
        turning = false
        zoom = max(0.7, min(3, zoom * Float(pinch.scale)))
        pinch.scale = 1
        canvas.setNeedsDisplay()
      }

      @objc private func home() {
        yaw = -0.36
        pitch = 0.18
        zoom = 1
        turning = true
        canvas.setNeedsDisplay()
      }

      func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        if view.enableSetNeedsDisplay { view.setNeedsDisplay() }
      }

      func draw(in view: MTKView) {
        guard visible, view.window?.windowScene?.activationState == .foregroundActive,
          let pass = view.currentRenderPassDescriptor,
          let drawable = view.currentDrawable, let command = stage.queue.makeCommandBuffer()
        else { return }
        let now = CACurrentMediaTime()
        if !view.isPaused, let previous {
          let delta = min(0.1, now - previous)
          elapsed += delta
          if turning { yaw += 0.23 * Float(delta) }
        }
        previous = now
        if stage.encode(
          command, into: pass, size: view.drawableSize, tick: Int(elapsed * 60),
          yaw: yaw, pitch: pitch, zoom: zoom)
        {
          command.present(drawable)
          command.commit()
        }
      }
    }
  }
#endif
