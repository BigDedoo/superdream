// The part of MetalKit that needs UIKit. Without that module the texture loader still builds.
#if canImport(UIKit)
@_exported import QuartzCore
@_exported import UIKit

@preconcurrency @MainActor public protocol MTKViewDelegate: AnyObject {
  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize)
  func draw(in view: MTKView)
}

/// A view over a CAMetalLayer. It draws from a display link, when asked by setNeedsDisplay(), or only in draw(),
/// by isPaused and enableSetNeedsDisplay as on iOS.
@preconcurrency @MainActor open class MTKView: UIView {
  open override class var layerClass: AnyClass { CAMetalLayer.self }
  private var surface: CAMetalLayer { layer as! CAMetalLayer }

  public weak var delegate: MTKViewDelegate?
  public var device: MTLDevice? { didSet { surface.device = device; dropTargets() } }
  public var preferredDevice: MTLDevice? { MTLCreateSystemDefaultDevice() }
  public var colorPixelFormat: MTLPixelFormat {
    get { surface.pixelFormat }
    set { if newValue != surface.pixelFormat { surface.pixelFormat = newValue; drawable = nil; dropTargets() } }
  }
  public var depthStencilPixelFormat = MTLPixelFormat.invalid { didSet { if depthStencilPixelFormat != oldValue { dropTargets() } } }
  public var sampleCount = 1 { didSet { if sampleCount != oldValue { dropTargets() } } }
  public var depthStencilStorageMode = MTLStorageMode.private { didSet { dropTargets() } }
  public var depthStencilAttachmentTextureUsage = MTLTextureUsage.renderTarget { didSet { dropTargets() } }
  public var multisampleColorAttachmentTextureUsage = MTLTextureUsage.renderTarget { didSet { dropTargets() } }
  public var framebufferOnly: Bool { get { surface.framebufferOnly } set { surface.framebufferOnly = newValue } }
  public var presentsWithTransaction: Bool { get { surface.presentsWithTransaction } set { surface.presentsWithTransaction = newValue } }
  public var colorspace: CGColorSpace? { get { surface.colorspace } set { surface.colorspace = newValue } }
  public var clearColor = MTLClearColorMake(0, 0, 0, 1), clearDepth = 1.0, clearStencil: UInt32 = 0

  public var isPaused = false { didSet { schedule() } }
  public var enableSetNeedsDisplay = false { didSet { schedule() } }
  public var preferredFramesPerSecond = 60 { didSet { link?.preferredFramesPerSecond = preferredFramesPerSecond } }
  public var autoResizeDrawable = true { didSet { if autoResizeDrawable { fit() } } }

  private var drawable: CAMetalDrawable?
  private var depthTarget: MTLTexture?, colorTarget: MTLTexture?
  private var link: CADisplayLink?
  private var size = CGSize.zero
  private var wanted = false  // setNeedsDisplay() since the last frame

  // MARK: Life

  public init(frame: CGRect, device: MTLDevice?) {
    super.init(frame: frame)
    self.device = device
    surface.device = device
    fit()
  }
  public required init?(coder: NSCoder) {
    super.init(coder: coder)
    device = MTLCreateSystemDefaultDevice()
    surface.device = device
  }
  deinit { link?.invalidate() }

  open override func didMoveToWindow() {
    super.didMoveToWindow()
    fit()
    schedule()
  }
  open override func layoutSubviews() {
    super.layoutSubviews()
    fit()
  }
  open override var contentScaleFactor: CGFloat { didSet { fit() } }

  /// A link runs while frames are due by themselves, or for the one frame setNeedsDisplay() asked for.
  private func schedule() {
    guard window != nil else {
      link?.invalidate()
      link = nil
      return
    }
    let run = enableSetNeedsDisplay ? wanted : !isPaused
    if link == nil, run {
      // Through a weak reference: a display link keeps its target.
      final class Weak { weak var view: MTKView?; init(_ v: MTKView) { view = v } }
      let l = CADisplayLink(target: Weak(self), selector: Selector(action: { target, _ in
        MainActor.assumeIsolated { (target as? Weak)?.view?.tick() }
      }))
      l.preferredFramesPerSecond = preferredFramesPerSecond
      l.add(to: .main, forMode: .common)
      link = l
    }
    link?.isPaused = !run
  }
  private func tick() {
    guard window != nil, enableSetNeedsDisplay ? wanted : !isPaused else { return schedule() }
    wanted = false
    draw()
    if enableSetNeedsDisplay { schedule() }
  }
  open override func setNeedsDisplay() {
    guard enableSetNeedsDisplay else { return }
    wanted = true
    schedule()
  }
  open override func setNeedsDisplay(_ rect: CGRect) { setNeedsDisplay() }

  // MARK: Size

  public var preferredDrawableSize: CGSize {
    CGSize(width: (bounds.width * contentScaleFactor).rounded(), height: (bounds.height * contentScaleFactor).rounded())
  }
  public var drawableSize: CGSize {
    get { size }
    set {
      guard newValue != size else { return }
      size = newValue
      surface.drawableSize = newValue
      drawable = nil
      dropTargets()
      delegate?.mtkView(self, drawableSizeWillChange: newValue)
      if enableSetNeedsDisplay { setNeedsDisplay() }
    }
  }
  private func fit() { if autoResizeDrawable { drawableSize = preferredDrawableSize } }

  // MARK: A frame

  /// Draws one frame now. Everything the frame was given is let go at its end.
  open func draw() {
    fit()
    if let delegate { delegate.draw(in: self) } else { draw(bounds) }
    drawable = nil
  }
  public func releaseDrawables() { drawable = nil; dropTargets() }

  public var currentDrawable: CAMetalDrawable? {
    if drawable == nil, size.width >= 1, size.height >= 1 { drawable = surface.nextDrawable() }
    return drawable
  }
  public var depthStencilTexture: MTLTexture? {
    if depthTarget == nil, depthStencilPixelFormat != .invalid { depthTarget = target(depthStencilPixelFormat, depthStencilAttachmentTextureUsage) }
    return depthTarget
  }
  public var multisampleColorTexture: MTLTexture? {
    if colorTarget == nil, sampleCount > 1 { colorTarget = target(colorPixelFormat, multisampleColorAttachmentTextureUsage) }
    return colorTarget
  }
  /// A pass that clears and then shows the current drawable. Nil if there is none.
  public var currentRenderPassDescriptor: MTLRenderPassDescriptor? {
    guard let drawable = currentDrawable else { return nil }
    let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
    color.loadAction = .clear
    color.clearColor = clearColor
    if sampleCount > 1 {
      color.texture = multisampleColorTexture
      color.resolveTexture = drawable.texture
      color.storeAction = .multisampleResolve
    } else {
      color.texture = drawable.texture
      color.storeAction = .store
    }
    if let depth = depthStencilTexture {
      if depthStencilPixelFormat != .stencil8 {
        pass.depthAttachment.texture = depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = clearDepth
        pass.depthAttachment.storeAction = .dontCare
      }
      if depthStencilPixelFormat == .depth32Float_stencil8 || depthStencilPixelFormat == .stencil8 {
        pass.stencilAttachment.texture = depth
        pass.stencilAttachment.loadAction = .clear
        pass.stencilAttachment.clearStencil = clearStencil
        pass.stencilAttachment.storeAction = .dontCare
      }
    }
    return pass
  }
  private func dropTargets() { (depthTarget, colorTarget) = (nil, nil) }
  private func target(_ format: MTLPixelFormat, _ usage: MTLTextureUsage) -> MTLTexture? {
    guard let device = device ?? preferredDevice, size.width >= 1, size.height >= 1 else { return nil }
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Int(size.width), height: Int(size.height), mipmapped: false)
    if sampleCount > 1 { d.textureType = .type2DMultisample; d.sampleCount = sampleCount }
    d.usage = usage
    d.storageMode = .private
    return device.makeTexture(descriptor: d)
  }
}
#endif
