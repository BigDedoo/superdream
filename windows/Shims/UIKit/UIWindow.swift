import Foundation

@preconcurrency @MainActor open class UIWindow: UIView {
  public static let didBecomeKeyNotification = NSNotification.Name("UIWindowDidBecomeKeyNotification")
  public static let didResignKeyNotification = NSNotification.Name("UIWindowDidResignKeyNotification")
  open var rootViewController: UIViewController? {
    didSet {
      guard rootViewController !== oldValue else { return }
      oldValue?.appear(false, false)
      oldValue?.viewIfLoaded?.removeFromSuperview()
      oldValue?.appeared(false, false)
      guard let c = rootViewController else { return }
      c.view.frame = bounds
      c.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      c.appear(true, false)
      insertSubview(c.view, at: 0)
      layoutIfNeeded()
      c.appeared(true, false)
    }
  }
  public internal(set) weak var windowScene: UIWindowScene?
  public var screen: UIScreen { .main }
  open var windowLevel: CGFloat = 0
  public var isKeyWindow: Bool { windowScene?.keyWindow === self }
  var inset = UIEdgeInsets.zero

  public override init(frame: CGRect) {
    super.init(frame: frame)
    attach(UIApplication.shared.scene)
  }
  public init(windowScene: UIWindowScene) {
    super.init(frame: CGRect(origin: .zero, size: ScreenInfo.size))
    attach(windowScene)
  }
  public required init?(coder: NSCoder) { super.init(coder: coder) }
  private func attach(_ s: UIWindowScene) {
    windowScene = s
    s.windows.append(self)
    isMultipleTouchEnabled = true
  }
  open func makeKeyAndVisible() { isHidden = false }
  open override var window: UIWindow? { self }
  open override var next: UIResponder? { UIApplication.shared }
  open override var safeAreaInsets: UIEdgeInsets { inset }

  // MARK: Touches

  private var active = [Int: UITouch]()
  private var lastTap = (time: -10.0, point: CGPoint.zero, count: 0)

  func touch(_ id: Int, _ phase: UITouch.Phase, _ p: CGPoint, _ now: Double) {
    // What came before must be in place for the hit test.
    layoutIfNeeded()
    switch phase {
    case .began:
      if active[id] != nil { finish(id, .cancelled, p, now) }
      begin(id, p, now)
    case .moved, .stationary: move(id, p, now)
    case .ended, .cancelled: finish(id, phase, p, now)
    default: break
    }
  }
  var hasTouches: Bool { !active.isEmpty }
  private func event(_ now: Double, with extra: UITouch? = nil) -> UIEvent {
    let e = UIEvent()
    e.timestamp = now
    e.allTouches = Set(active.values).union(extra.map { [$0] } ?? [])
    UIEvent.current = e
    return e
  }

  private func begin(_ id: Int, _ p: CGPoint, _ now: Double) {
    let probe = event(now)
    guard let hit = hitTest(p, with: probe) else { return }
    let others = active.values.compactMap(\.view)
    if others.contains(where: { $0 !== hit && $0.isExclusiveTouch }) || hit.isExclusiveTouch && others.contains(where: { $0 !== hit }) { return }
    let t = UITouch(id: id)
    (t.point, t.before, t.start, t.timestamp, t.window, t.view) = (p, p, p, now, self, hit)
    let again = now - lastTap.time < 0.35 && hypot(p.x - lastTap.point.x, p.y - lastTap.point.y) < 45
    t.tapCount = again ? lastTap.count + 1 : 1
    lastTap = (now, p, t.tapCount)
    for o in active.values where o.phase != .stationary { o.phase = .stationary }
    active[id] = t
    let e = event(now)

    var found = [UIGestureRecognizer](), scrolls = [UIScrollView](), v: UIView? = hit
    while let u = v {
      for g in u.gestureRecognizers ?? [] where g.isEnabled && !g.isOver && g.delegate?.gestureRecognizer(g, shouldReceive: t) != false {
        found.append(g)
        g.touches.append(t)
        GestureArena.shared.enter(g)
      }
      if let s = u as? UIScrollView { scrolls.append(s) }
      v = u.superview
    }
    t.gestureRecognizers = found
    let coasting = scrolls.contains { $0.isDecelerating }
    for s in scrolls { s.fingerLanded() }
    for g in found where !g.isOver { g.touchesBegan([t], with: e) }
    guard t.phase != .cancelled else { return }
    // A finger that stops a moving page does not press what is under it.
    if coasting { return }
    if !hit.isMultipleTouchEnabled, active.values.contains(where: { $0 !== t && $0.view === hit && $0.delivered }) { return }
    if let s = scrolls.first(where: { $0.isScrollEnabled && $0.delaysContentTouches && $0.panGestureRecognizer.state == .possible }), s !== hit || s is UITableView {
      t.heldUntil = now + 0.1
    } else {
      deliver(t, e)
    }
    GestureArena.shared.clean()
  }
  private func deliver(_ t: UITouch, _ e: UIEvent) {
    t.heldUntil = nil
    guard let v = t.view, v.window === self else { return }
    var up = v.superview
    while let u = up { if let s = u as? UIScrollView, !s.touchesShouldBegin([t], with: e, in: v) { return } else { up = u.superview } }
    t.delivered = true
    v.touchesBegan([t], with: e)
  }
  private func move(_ id: Int, _ p: CGPoint, _ now: Double) {
    guard let t = active[id], p != t.point else { return }
    for o in active.values where o !== t { o.phase = .stationary }
    (t.before, t.point, t.phase, t.timestamp) = (t.point, p, .moved, now)
    let e = event(now)
    for g in t.gestureRecognizers ?? [] where !g.isOver { g.touchesMoved([t], with: e) }
    if t.delivered { t.view?.touchesMoved([t], with: e) }
  }
  private func finish(_ id: Int, _ phase: UITouch.Phase, _ p: CGPoint, _ now: Double) {
    guard let t = active[id] else { return }
    if phase == .ended, p != t.point { move(id, p, now) }
    (t.phase, t.timestamp) = (phase, now)
    let e = event(now)
    for g in t.gestureRecognizers ?? [] where !g.isOver {
      if phase == .ended { g.touchesEnded([t], with: e) } else { g.touchesCancelled([t], with: e) }
    }
    // A tap too quick for the scroll view's delay reaches the view all at once.
    if t.heldUntil != nil, phase == .ended { t.phase = .began; deliver(t, e); t.phase = .ended }
    t.heldUntil = nil
    if t.delivered {
      t.delivered = false
      if phase == .ended { t.view?.touchesEnded([t], with: e) } else { t.view?.touchesCancelled([t], with: e) }
    }
    active[id] = nil
    var v = t.view
    while let u = v { if let s = u as? UIScrollView { s.fingerLifted() }; v = u.superview }
    GestureArena.shared.clean()
  }
  /// A recogniser has claimed the touch.
  func cancelDelivery(of t: UITouch) {
    t.heldUntil = nil
    guard t.delivered else { return }
    t.delivered = false
    let was = t.phase
    t.phase = .cancelled
    t.view?.touchesCancelled([t], with: UIEvent.current)
    t.phase = was
  }
  /// A view leaves the window with fingers on it.
  func forget(_ v: UIView) {
    for g in v.gestureRecognizers ?? [] where !g.touches.isEmpty { g.abandon() }
    for t in active.values where t.view === v { cancelDelivery(of: t) }
  }
  func cancelTouches(_ now: Double) { for (id, t) in active { finish(id, .cancelled, t.point, now) } }

  func tick(_ now: Double) {
    for t in active.values { if let h = t.heldUntil, now >= h { deliver(t, event(now)) } }
    if GestureArena.shared.busy {
      _ = event(now)
      GestureArena.shared.tick(now)
    }
  }
}

/// Work that UIKit itself does on every frame: coasting pages, fading bars.
@MainActor enum FrameTicker {
  final class Token {
    fileprivate let step: (Double) -> Void
    fileprivate init(_ s: @escaping (Double) -> Void) { step = s }
  }
  private struct Entry { weak var token: Token? }
  private static var entries = [Entry]()
  /// Runs until the token is let go.
  static func add(_ step: @escaping (Double) -> Void) -> Token {
    let t = Token(step)
    entries.append(Entry(token: t))
    return t
  }
  static func fire(_ now: Double) {
    entries.removeAll { $0.token == nil }
    for t in entries.compactMap(\.token) { t.step(now) }
  }
  static var busy: Bool { entries.contains { $0.token != nil } }
}
