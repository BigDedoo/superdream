import Foundation
@_exported import Metal

public protocol CAMetalDrawable: MTLDrawable {
  var texture: MTLTexture { get }
  var layer: CAMetalLayer { get }
}

/// A presented picture. The texture stays out of the layer's ring for as long as a frame refers to it.
final class MetalFrame {
  let texture: MTLTexture
  let isOpaque: Bool
  /// Keeps the texture from being drawn into again while this frame may still be shown.
  var owner: AnyObject?
  init(_ texture: MTLTexture, isOpaque: Bool) { (self.texture, self.isOpaque) = (texture, isOpaque) }
}

/// A texture on loan from a layer's ring. It goes back when nothing shows or draws it any more.
final class TextureLease {
  let texture: MTLTexture
  private weak var layer: CAMetalLayer?
  init(_ texture: MTLTexture, _ layer: CAMetalLayer) { (self.texture, self.layer) = (texture, layer) }
  deinit { layer?.recycle(texture) }
}

final class RingDrawable: CAMetalDrawable {
  let lease: TextureLease
  var texture: MTLTexture { lease.texture }
  let layer: CAMetalLayer
  let drawableID: Int
  private let lock = NSLock()
  private var shown = false
  private var time = 0.0
  private var handlers = [(MTLDrawable) -> Void]()
  nonisolated(unsafe) private static var waiting = [RingDrawable]()
  private static let gate = NSLock()

  init(_ texture: MTLTexture, _ layer: CAMetalLayer, _ id: Int) {
    (lease, self.layer, drawableID) = (TextureLease(texture, layer), layer, id)
  }

  var presentedTime: CFTimeInterval { lock.withLock { time } }
  func present() {
    guard lock.withLock({ () -> Bool in
      defer { shown = true }
      return !shown
    }) else { return }
    layer.show(lease)
    Self.gate.withLock { Self.waiting.append(self) }
  }
  func present(at presentationTime: CFTimeInterval) { present() }
  func present(afterMinimumDuration duration: CFTimeInterval) { present() }
  func addPresentedHandler(_ block: @escaping (MTLDrawable) -> Void) { lock.withLock { handlers.append(block) } }

  /// The window has shown everything presented so far.
  static func presented(at now: Double) {
    let done = gate.withLock { () -> [RingDrawable] in
      defer { waiting = [] }
      return waiting
    }
    for d in done {
      let list = d.lock.withLock { () -> [(MTLDrawable) -> Void] in
        d.time = now
        defer { d.handlers = [] }
        return d.handlers
      }
      for h in list { h(d) }
    }
  }
}

/// Content drawn by Metal. Presenting hands the texture itself to the compositor.
public final class CAMetalLayer: CALayer {
  public var device: MTLDevice? { didSet { dropRing() } }
  public var preferredDevice: MTLDevice? { MTLCreateSystemDefaultDevice() }
  public var pixelFormat = MTLPixelFormat.bgra8Unorm { didSet { if pixelFormat != oldValue { dropRing() } } }
  public var framebufferOnly = true
  public var presentsWithTransaction = false
  public var displaySyncEnabled = true
  public var allowsNextDrawableTimeout = true
  public var maximumDrawableCount = 3
  public var colorspace: CGColorSpace?
  public var wantsExtendedDynamicRangeContent = false
  public var developerHUDProperties: [AnyHashable: Any]?

  private let lock = NSLock()
  private var wanted: CGSize?
  private var automatic = CGSize.zero
  private var free = [MTLTexture]()
  private var generation = 0
  private var issued = 0
  private var front: TextureLease?

  /// Follows the layer's size in pixels until it is set.
  public var drawableSize: CGSize {
    get { lock.withLock { wanted ?? automatic } }
    set {
      let changed = lock.withLock { () -> Bool in
        defer { wanted = newValue }
        return newValue != (wanted ?? automatic)
      }
      if changed { dropRing() }
    }
  }
  public override func _resized() {
    let size = CGSize(
      width: (bounds.width * contentsScale).rounded(), height: (bounds.height * contentsScale).rounded())
    let changed = lock.withLock { () -> Bool in
      defer { automatic = size }
      return wanted == nil && automatic != size
    }
    if changed { dropRing() }
  }
  private func dropRing() {
    lock.withLock {
      free = []
      generation += 1
    }
  }
  fileprivate func recycle(_ texture: MTLTexture) {
    lock.withLock {
      let size = wanted ?? automatic
      guard texture.width == Int(size.width), texture.height == Int(size.height),
        texture.pixelFormat == pixelFormat, free.count < max(2, maximumDrawableCount)
      else { return }
      free.append(texture)
    }
  }
  /// Never blocks. If every texture is still in use the ring grows by one for a moment.
  public func nextDrawable() -> CAMetalDrawable? {
    guard let device = device ?? MTLCreateSystemDefaultDevice() else { return nil }
    let (reused, size, id) = lock.withLock { () -> (MTLTexture?, CGSize, Int) in
      issued += 1
      // The oldest texture comes first, so the GPU has had the longest time to finish with it.
      return (free.isEmpty ? nil : free.removeFirst(), wanted ?? automatic, issued)
    }
    if let reused { return RingDrawable(reused, self, id) }
    guard size.width >= 1, size.height >= 1 else { return nil }
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: pixelFormat, width: Int(size.width), height: Int(size.height), mipmapped: false)
    d.usage = framebufferOnly ? [.renderTarget, .shaderRead] : [.renderTarget, .shaderRead, .shaderWrite]
    d.storageMode = .private
    guard let t = device.makeTexture(descriptor: d) else { return nil }
    t.label = "CAMetalLayer drawable"
    return RingDrawable(t, self, id)
  }
  fileprivate func show(_ d: TextureLease) {
    // The old front must stay alive until after unlock(), because its deinit calls recycle() and locks again.
    lock.lock()
    let old = front
    front = d
    lock.unlock()
    withExtendedLifetime(old) {}
    touch()
  }
  /// There is no bitmap to fill, so a view's draw(_:) is not called for it.
  public override func display() {}
  var shown: TextureLease? { lock.withLock { front } }
  public override func _fill(_ node: AnyObject, model: CALayer) {
    guard let front = (model as? CAMetalLayer)?.shown, let node = node as? RenderNode else { return }
    let f = MetalFrame(front.texture, isOpaque: isOpaque)
    f.owner = front
    node.content = .metal(f)
  }
  public override func _copyState(from layer: CALayer) {
    super._copyState(from: layer)
    isOpaque = layer.isOpaque
  }
}

extension Compositor {
  /// Call once the texture is on its way to the screen, which runs the handlers of the drawables in it.
  public static func presented(at now: Double) { RingDrawable.presented(at: now) }
}
