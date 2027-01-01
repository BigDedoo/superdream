import Foundation
import Metal

/// The Windows host's side of UIKit: one window that shows a view controller. All calls are made on the main thread, sizes and
/// positions are in points from the top left, and times are seconds of CACurrentMediaTime.
@MainActor public final class HostWindow {
  public let window: UIWindow
  public private(set) var scale: CGFloat
  /// The picture that the last frame() made, ready to be saved.
  public private(set) var texture: MTLTexture?
  /// False composites without presenting, for runs without a window.
  public var presents = true
  /// What UIScreen.maximumFramesPerSecond tells the program, which limits its display links.
  public var maximumFramesPerSecond: Int {
    get { ScreenInfo.refreshRate }
    set { ScreenInfo.refreshRate = max(1, newValue) }
  }
  private let compositor: Compositor?
  private var drawn: UInt64?, pinch: (g: UIPinchGestureRecognizer, until: Double)?

  public init(rootViewController: UIViewController, size: CGSize, scale: CGFloat, device: MTLDevice? = nil) {
    self.scale = scale
    _ = UIApplication.shared
    (ScreenInfo.scale, ScreenInfo.size) = (scale, size)
    UITraitCollection.current = UITraitCollection(style: ScreenInfo.dark ? .dark : .light, scale: scale, size: size)
    compositor = (device ?? MTLCreateSystemDefaultDevice()).flatMap { Compositor(device: $0) }
    window = UIWindow(frame: CGRect(origin: .zero, size: size))
    window.layer._isRoot = true
    window.rootViewController = rootViewController
  }

  /// Parts of the window that the program must keep clear. None by default.
  public var safeAreaInsets: UIEdgeInsets {
    get { window.inset }
    set {
      guard newValue != window.inset else { return }
      window.inset = newValue
      window.safeAreaMayHaveChanged()
    }
  }
  /// The appearance that dynamic colours follow. Dark by default, as the game is.
  public var isDark: Bool {
    get { ScreenInfo.dark }
    set { if newValue != ScreenInfo.dark { ScreenInfo.dark = newValue; retrait() } }
  }
  private func retrait() {
    let old = UITraitCollection.current
    UITraitCollection.current = UITraitCollection(style: ScreenInfo.dark ? .dark : .light, scale: scale, size: ScreenInfo.size)
    if !old.isEqual(UITraitCollection.current) { window.traitsChanged(old) }
  }
  public func resize(_ size: CGSize, scale: CGFloat) {
    guard size != window.bounds.size || scale != self.scale, size.width > 0, size.height > 0 else { return }
    (self.scale, ScreenInfo.scale, ScreenInfo.size) = (scale, scale, size)
    UIView.performWithoutAnimation {
      window.frame = CGRect(origin: .zero, size: size)
      window.adoptScale(scale)
      retrait()
    }
  }
  public func resize(size: CGSize, scale: CGFloat) { resize(size, scale: scale) }

  // MARK: Frames

  /// Everything that one refresh does, in the order of a run loop turn on iOS: display links, touches that were waiting, layout,
  /// animations, drawing, compositing and presenting. In FIFO mode presenting waits for the display.
  /// The caller runs RunLoop.main between frames.
  public func frame(time now: Double) {
    CADisplayLink._fire(at: now, refresh: 1 / Double(ScreenInfo.refreshRate))
    window.tick(now)
    FrameTicker.fire(now)
    if let p = pinch, now >= p.until {
      pinch = nil
      p.g.state = .ended
      GestureArena.shared.clean()
    }
    window.layoutIfNeeded()
    CATransaction.flush()
    CALayer._advanceAnimations(to: now)
    // A completion may have changed the tree.
    window.layoutIfNeeded()
    CATransaction.flush()
    guard let compositor else { return }
    let pixels = CGSize(width: (window.bounds.width * scale).rounded(), height: (window.bounds.height * scale).rounded())
    let same = drawn == CALayer._changes && !CALayer._animating && texture?.width == Int(pixels.width) && texture?.height == Int(pixels.height)
    if !same {
      let changes = CALayer._changes
      if let t = compositor.render(window.layer, pixels: pixels, scale: scale, at: now) {
        texture = t
        drawn = changes
      }
    }
    guard presents, let texture else { return Compositor.presented(at: now) }
    metalPresent(texture)
    Compositor.presented(at: CACurrentMediaTime())
  }
  /// The window as the CPU draws it. Layers with Metal content are read back.
  public func snapshot() -> CGImage {
    window.layoutIfNeeded()
    return renderTreeToImage(window.layer, scale: scale)
  }

  // MARK: Input

  /// A finger or a pressed mouse button. Ids tell several fingers apart and may be used again once one has ended.
  public func touch(id: Int, phase: UITouch.Phase, at point: CGPoint, time: Double = CACurrentMediaTime()) {
    window.touch(id, phase, point, time)
  }
  public func touchBegan(id: Int, point: CGPoint, time: Double = CACurrentMediaTime()) { touch(id: id, phase: .began, at: point, time: time) }
  public func touchMoved(id: Int, point: CGPoint, time: Double = CACurrentMediaTime()) { touch(id: id, phase: .moved, at: point, time: time) }
  public func touchEnded(id: Int, point: CGPoint, time: Double = CACurrentMediaTime()) { touch(id: id, phase: .ended, at: point, time: time) }
  public func touchCancelled(id: Int, point: CGPoint, time: Double = CACurrentMediaTime()) { touch(id: id, phase: .cancelled, at: point, time: time) }
  /// Call when the window loses the mouse or its focus.
  public func cancelTouches() { window.cancelTouches(CACurrentMediaTime()) }

  /// The wheel, in points of movement of the page: positive y shows what is above. The innermost scroll view that can still
  /// move takes it, and where there is none a pinch recogniser zooms. False if nothing wanted it.
  @discardableResult
  public func scroll(at point: CGPoint, by delta: CGPoint, time: Double = CACurrentMediaTime()) -> Bool {
    window.layoutIfNeeded()
    let hit = window.hitTest(point, with: nil)
    var v = hit
    while let u = v {
      if let s = u as? UIScrollView, s.wheel(delta) { return true }
      v = u.superview
    }
    return delta.y != 0 && zoom(at: point, by: exp(delta.y / 400), time: time)
  }
  /// Changes the scale of the nearest pinch recogniser, as the wheel with Control held or a touch pad does.
  @discardableResult
  public func zoom(at point: CGPoint, by factor: CGFloat, time: Double = CACurrentMediaTime()) -> Bool {
    if let p = pinch {
      p.g.lastCentre = point
      p.g.grow(to: p.g.scale * factor, time)
      pinch = (p.g, time + 0.2)
      return true
    }
    var v = window.hitTest(point, with: nil)
    while let u = v {
      for case let g as UIPinchGestureRecognizer in u.gestureRecognizers ?? [] where g.isEnabled && g.state == .possible {
        g.lastCentre = point
        GestureArena.shared.enter(g)
        g.grow(to: factor, time)
        if g.isActive { pinch = (g, time + 0.2) }
        return g.isActive
      }
      v = u.superview
    }
    return false
  }
  private var top: UIViewController? {
    var c = window.rootViewController
    while let p = c?.presentedViewController { c = p }
    return c
  }
  /// Escape. Closes an alert or a sheet. False if there is none, and the key is free for another use.
  @discardableResult public func cancel() -> Bool {
    guard let c = top, c !== window.rootViewController else { return false }
    if let a = c as? UIAlertController { a.cancelling.map(a.choose) } else { c.presentationController?.userDismiss() }
    return true
  }
  /// Return. Chooses an alert's main button. False if no alert is open.
  @discardableResult public func confirm() -> Bool {
    guard let a = top as? UIAlertController, let b = a.confirming else { return false }
    a.choose(b)
    return true
  }
}
