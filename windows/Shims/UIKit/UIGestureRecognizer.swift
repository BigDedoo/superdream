import Foundation

@preconcurrency @MainActor public protocol UIGestureRecognizerDelegate: AnyObject {
  func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool
  func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool
}
extension UIGestureRecognizerDelegate {
  public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool { true }
  public func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }
  public func gestureRecognizer(_ g: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool { false }
  public func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool { false }
  public func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { true }
}

@preconcurrency @MainActor open class UIGestureRecognizer: NSObject {
  public enum State: Int, Sendable {
    case possible, began, changed, ended, cancelled, failed
    public static let recognized = State.ended
  }
  public internal(set) weak var view: UIView?
  public weak var delegate: UIGestureRecognizerDelegate?
  public var isEnabled = true {
    didSet { if !isEnabled, oldValue, !touches.isEmpty { abandon() } }
  }
  public var cancelsTouchesInView = true
  public var delaysTouchesBegan = false
  public var delaysTouchesEnded = true
  public var requiresExclusiveTouchType = true
  public var allowedTouchTypes = [NSNumber]()
  public var name: String?

  private var targets = [(target: WeakBox, action: Selector)]()
  private var needs = [Weak]()
  private struct Weak { weak var g: UIGestureRecognizer? }
  private var current = State.possible
  private var waiting: State?
  var touches = [UITouch]()

  public init(target: Any?, action: Selector?) {
    super.init()
    if let target, let action { addTarget(target, action: action) }
  }
  public override convenience init() { self.init(target: nil, action: nil) }

  public func addTarget(_ target: Any, action: Selector) { targets.append((WeakBox(target as AnyObject), action)) }
  public func removeTarget(_ target: Any?, action: Selector?) {
    targets.removeAll { target == nil || $0.target.value === target as AnyObject? }
  }
  public func require(toFail other: UIGestureRecognizer) { needs.append(Weak(g: other)) }

  /// Subclasses set this, and the change may be refused or wait for another recogniser to fail.
  open var state: State {
    get { current }
    set { move(newValue) }
  }
  open var numberOfTouches: Int { touches.count }
  open func location(in view: UIView?) -> CGPoint { view?.convert(centre, from: nil) ?? centre }
  open func location(ofTouch index: Int, in view: UIView?) -> CGPoint { touches[index].location(in: view) }
  var lastCentre = CGPoint.zero
  var centre: CGPoint {
    guard !touches.isEmpty else { return lastCentre }
    let n = CGFloat(touches.count)
    return CGPoint(x: touches.reduce(0) { $0 + $1.point.x } / n, y: touches.reduce(0) { $0 + $1.point.y } / n)
  }

  // For subclasses
  open func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {}
  open func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {}
  open func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {}
  open func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { state = current == .possible ? .failed : .cancelled }
  open func reset() {}
  open func ignore(_ touch: UITouch, for event: UIEvent) { touches.removeAll { $0 === touch } }
  open func canPrevent(_ other: UIGestureRecognizer) -> Bool { true }
  open func canBePrevented(by other: UIGestureRecognizer) -> Bool { true }
  open func shouldRequireFailure(of other: UIGestureRecognizer) -> Bool { false }
  open func shouldBeRequiredToFail(by other: UIGestureRecognizer) -> Bool { false }
  /// Called each frame while the recogniser is waiting for time to pass.
  func tick(_ now: Double) {}

  var isActive: Bool { current == .began || current == .changed }
  var isOver: Bool { current == .ended || current == .cancelled || current == .failed }
  /// Whether it may still recognise something, so that one waiting for its failure must wait on.
  var undecided: Bool { current == .possible && isEnabled && (!touches.isEmpty || between) }
  /// True between the taps of a multiple tap.
  var between: Bool { false }

  private func move(_ new: State) {
    switch (current, new) {
    case (.possible, .began), (.possible, .ended), (.possible, .changed): begin(new == .changed ? .began : new)
    case (.possible, .failed), (.possible, .cancelled):
      current = .failed
      waiting = nil
      GestureArena.shared.settled(self)
    case (.began, .changed), (.changed, .changed):
      current = .changed
      send()
    case (.began, .ended), (.changed, .ended), (.began, .cancelled), (.changed, .cancelled), (.began, .failed), (.changed, .failed):
      current = new == .failed ? .cancelled : new
      send()
      GestureArena.shared.settled(self)
    default: break
    }
  }
  private func mustWaitFor(_ o: UIGestureRecognizer) -> Bool {
    needs.contains { $0.g === o } || shouldRequireFailure(of: o) || o.shouldBeRequiredToFail(by: self)
      || delegate?.gestureRecognizer(self, shouldRequireFailureOf: o) == true
      || o.delegate?.gestureRecognizer(o, shouldBeRequiredToFailBy: self) == true
  }
  func together(_ o: UIGestureRecognizer) -> Bool {
    delegate?.gestureRecognizer(self, shouldRecognizeSimultaneouslyWith: o) == true
      || o.delegate?.gestureRecognizer(o, shouldRecognizeSimultaneouslyWith: self) == true
  }
  private func begin(_ new: State) {
    let arena = GestureArena.shared
    if waiting == nil {
      guard view?.gestureRecognizerShouldBegin(self) != false, delegate?.gestureRecognizerShouldBegin(self) != false,
        touches.allSatisfy({ ($0.view as? UIControl)?.allows(self) != false })
      else { return move(.failed) }
    }
    let rivals = arena.rivals(of: self)
    if rivals.contains(where: {
      ($0.isActive || $0.current == .ended) && $0.canPrevent(self) && canBePrevented(by: $0) && !together($0)
    }) { return move(.failed) }
    if rivals.contains(where: { $0.undecided && mustWaitFor($0) }) {
      waiting = new
      return
    }
    waiting = nil
    current = new
    lastCentre = centre
    for r in rivals where r.current == .possible && canPrevent(r) && r.canBePrevented(by: self) && !together(r) { r.move(.failed) }
    if cancelsTouchesInView { arena.cancel(touches, by: self) }
    send()
    if new == .ended { arena.settled(self) }
  }
  /// Another recogniser has failed, which may be what this one was waiting for.
  func retry() { if let w = waiting, current == .possible { begin(w) } }
  func send() {
    for t in targets { if let o = t.target.value { t.action.action(o, self) } }
  }
  func abandon() {
    move(current == .possible ? .failed : .cancelled)
    touches = []
  }
  func restart() {
    current = .possible
    waiting = nil
    touches = []
    reset()
  }
}

/// Every recogniser that has touches, and the rules between them.
@MainActor final class GestureArena {
  static let shared = GestureArena()
  private(set) var live = [UIGestureRecognizer]()
  private var checking = false

  func enter(_ g: UIGestureRecognizer) { if !live.contains(where: { $0 === g }) { live.append(g) } }
  func rivals(of g: UIGestureRecognizer) -> [UIGestureRecognizer] {
    live.filter { o in
      o !== g && (o.touches.contains { t in g.touches.contains { $0 === t } } || related(o.view, g.view) && (o.between || g.touches.isEmpty || o.touches.isEmpty))
    }
  }
  private func related(_ a: UIView?, _ b: UIView?) -> Bool {
    guard let a, let b else { return false }
    return a.isDescendant(of: b) || b.isDescendant(of: a)
  }
  func cancel(_ touches: [UITouch], by g: UIGestureRecognizer) {
    for t in touches { t.window?.cancelDelivery(of: t) }
  }
  func settled(_ g: UIGestureRecognizer) {
    guard !checking else { return }
    checking = true
    var left = 8
    while left > 0 {
      left -= 1
      let before = live.map(\.state)
      for o in live { o.retry() }
      if live.map(\.state) == before { break }
    }
    checking = false
  }
  func tick(_ now: Double) {
    for g in live { g.tick(now) }
    clean()
  }
  /// Recognisers that are done and have no finger down go back to the start.
  func clean() {
    live.removeAll { g in
      if g.touches.contains(where: { $0.phase != .ended && $0.phase != .cancelled }) { return false }
      if g.between && g.state == .possible { g.touches = []; return false }
      if g.state == .possible {
        // Waiting for another to fail, with its touches already up.
        if live.contains(where: { $0 !== g && $0.between }) && g.hasWaiting { return false }
      }
      g.restart()
      return true
    }
  }
  var busy: Bool { !live.isEmpty }
}
extension UIGestureRecognizer {
  var hasWaiting: Bool { waiting != nil }
}

// MARK: - The common recognisers

@preconcurrency @MainActor open class UITapGestureRecognizer: UIGestureRecognizer {
  public var numberOfTapsRequired = 1
  public var numberOfTouchesRequired = 1
  private var taps = 0, lastUp = 0.0, down = 0.0, spot = CGPoint.zero, most = 0
  override var between: Bool { taps > 0 && taps < numberOfTapsRequired }
  open override func canPrevent(_ other: UIGestureRecognizer) -> Bool {
    guard let t = other as? UITapGestureRecognizer else { return true }
    return t.numberOfTapsRequired <= numberOfTapsRequired
  }
  open override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) {
    guard state == .possible else { return }
    if taps == 0 { spot = new.first!.point } else if hypot(new.first!.point.x - spot.x, new.first!.point.y - spot.y) > 45 { state = .failed }
    down = event.timestamp
    most = max(most, touches.count)
    if touches.count > numberOfTouchesRequired { state = .failed }
  }
  open override func touchesMoved(_ moved: Set<UITouch>, with event: UIEvent) {
    if moved.contains(where: { hypot($0.point.x - $0.start.x, $0.point.y - $0.start.y) > 12 }) { state = .failed }
  }
  open override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent) {
    guard state == .possible, touches.allSatisfy({ $0.phase == .ended }) else { return }
    guard most == numberOfTouchesRequired, event.timestamp - down < 1.5 || numberOfTapsRequired == 1 else {
      state = .failed
      return
    }
    taps += 1
    most = 0
    lastUp = event.timestamp
    if taps >= numberOfTapsRequired { state = .ended }
  }
  override func tick(_ now: Double) { if between, touches.isEmpty, now - lastUp > 0.35 { state = .failed } }
  open override func reset() { (taps, most) = (0, 0) }
}

@preconcurrency @MainActor open class UILongPressGestureRecognizer: UIGestureRecognizer {
  public var numberOfTapsRequired = 0
  public var numberOfTouchesRequired = 1
  public var minimumPressDuration: TimeInterval = 0.5
  public var allowableMovement: CGFloat = 10
  private var down: Double?
  open override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) {
    guard state == .possible else { return }
    if touches.count > numberOfTouchesRequired { state = .failed; return }
    if touches.count == numberOfTouchesRequired {
      down = event.timestamp
      if minimumPressDuration <= 0 { state = .began }
    }
  }
  open override func touchesMoved(_ moved: Set<UITouch>, with event: UIEvent) {
    if state == .possible {
      tick(event.timestamp)
      if state == .possible, moved.contains(where: { hypot($0.point.x - $0.start.x, $0.point.y - $0.start.y) > allowableMovement }) {
        state = .failed
      }
    } else if isActive {
      state = .changed
    }
  }
  open override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent) { state = isActive ? .ended : .failed }
  override func tick(_ now: Double) {
    if let d = down, state == .possible, !hasWaiting, now - d >= minimumPressDuration - 1e-6 { state = .began }
  }
  open override func reset() { down = nil }
}

/// The recent speed of a finger.
struct Speed {
  private var samples = [(t: Double, p: CGPoint)]()
  mutating func add(_ p: CGPoint, _ t: Double) {
    samples.append((t, p))
    samples.removeAll { t - $0.t > 0.1 }
  }
  mutating func clear() { samples = [] }
  func velocity(at now: Double) -> CGPoint {
    guard let b = samples.last, let a = samples.first, b.t - a.t > 1e-4, now - b.t < 0.08 else { return .zero }
    let d = CGFloat(b.t - a.t)
    return CGPoint(x: (b.p.x - a.p.x) / d, y: (b.p.y - a.p.y) / d)
  }
}

@preconcurrency @MainActor open class UIPanGestureRecognizer: UIGestureRecognizer {
  public var minimumNumberOfTouches = 1
  public var maximumNumberOfTouches = Int.max
  public var allowedScrollTypesMask = 0
  private var moved = CGPoint.zero, base = CGPoint.zero, speed = Speed(), now = 0.0
  /// Which way a scroll view can go, so that a drag the other way is left to others.
  var wants: ((CGPoint) -> Bool)?
  open func translation(in view: UIView?) -> CGPoint { turned(moved, view) }
  open func setTranslation(_ t: CGPoint, in view: UIView?) {
    guard let view else { moved = t; return }
    let o = view.convert(CGPoint.zero, to: nil), p = view.convert(t, to: nil)
    moved = CGPoint(x: p.x - o.x, y: p.y - o.y)
  }
  open func velocity(in view: UIView?) -> CGPoint { turned(speed.velocity(at: now), view) }
  private func turned(_ v: CGPoint, _ view: UIView?) -> CGPoint {
    guard let view else { return v }
    let o = view.convert(CGPoint.zero, from: nil), p = view.convert(v, from: nil)
    return CGPoint(x: p.x - o.x, y: p.y - o.y)
  }
  open override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) {
    if touches.count > maximumNumberOfTouches, state == .possible { state = .failed; return }
    base = centre
    speed.clear()
    speed.add(base, event.timestamp)
    now = event.timestamp
  }
  open override func touchesMoved(_ t: Set<UITouch>, with event: UIEvent) {
    guard state == .possible || isActive else { return }
    let c = centre
    moved.x += c.x - base.x
    moved.y += c.y - base.y
    base = c
    now = event.timestamp
    speed.add(c, now)
    if isActive {
      state = .changed
    } else if touches.count >= minimumNumberOfTouches, hypot(moved.x, moved.y) >= 10 {
      if let wants, !wants(moved) { state = .failed; return }
      state = .began
    }
  }
  open override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent) {
    now = event.timestamp
    let left = touches.filter { $0.phase != .ended && $0.phase != .cancelled }
    if left.count < minimumNumberOfTouches || left.isEmpty {
      state = isActive ? .ended : .failed
    } else {
      touches = left
      base = centre
      speed.clear()
    }
  }
  open override func reset() {
    moved = .zero
    speed.clear()
  }
}
@preconcurrency @MainActor public final class UIScreenEdgePanGestureRecognizer: UIPanGestureRecognizer {
  public var edges = UIRectEdge()
  public override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) {
    super.touchesBegan(new, with: event)
    guard let w = view?.window?.bounds, let p = new.first?.point else { return }
    let hit = edges.contains(.left) && p.x < 20 || edges.contains(.right) && p.x > w.maxX - 20
      || edges.contains(.top) && p.y < 20 || edges.contains(.bottom) && p.y > w.maxY - 20
    if !hit { state = .failed }
  }
}

@preconcurrency @MainActor open class UIPinchGestureRecognizer: UIGestureRecognizer {
  public var scale: CGFloat = 1 { didSet { (base, from) = (spread, scale) } }
  public private(set) var velocity: CGFloat = 0
  private var base: CGFloat = 0, from: CGFloat = 1, updating = false, last = (t: 0.0, s: CGFloat(1))
  private var spread: CGFloat {
    guard touches.count >= 2 else { return base }
    let c = centre
    return max(1, touches.reduce(0) { $0 + hypot($1.point.x - c.x, $1.point.y - c.y) } / CGFloat(touches.count) * 2)
  }
  open override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) {
    if touches.count >= 2 { (base, from) = (spread, scale) }
  }
  open override func touchesMoved(_ t: Set<UITouch>, with event: UIEvent) {
    guard touches.count >= 2, base > 0 else { return }
    if state == .possible, abs(spread - base) < 8 { return }
    grow(to: from * spread / base, event.timestamp)
  }
  /// Also how a wheel turned with Control held arrives.
  func grow(to s: CGFloat, _ t: Double) {
    let (b, f) = (base, from)
    if t > last.t { velocity = (s - last.s) / CGFloat(t - last.t) }
    last = (t, s)
    scale = s
    (base, from) = (b, f)
    state = state == .possible ? .began : .changed
  }
  open override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent) {
    let left = touches.filter { $0.phase != .ended && $0.phase != .cancelled }
    if left.count < 2 { state = isActive ? .ended : left.isEmpty ? .failed : state }
  }
  open override func reset() {
    scale = 1
    velocity = 0
    last = (0, 1)
  }
}
@preconcurrency @MainActor open class UIRotationGestureRecognizer: UIGestureRecognizer {
  public var rotation: CGFloat = 0
  public private(set) var velocity: CGFloat = 0
  private var angle: CGFloat?
  private var now: CGFloat? {
    touches.count < 2 ? nil : atan2(touches[1].point.y - touches[0].point.y, touches[1].point.x - touches[0].point.x)
  }
  open override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) { angle = now }
  open override func touchesMoved(_ t: Set<UITouch>, with event: UIEvent) {
    guard let a = angle, let b = now else { return }
    let d = remainder(b - a, 2 * .pi)
    if state == .possible, abs(d) < 0.08 { return }
    rotation += d
    angle = b
    state = state == .possible ? .began : .changed
  }
  open override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent) { state = isActive ? .ended : .failed }
  open override func reset() { (rotation, angle) = (0, nil) }
}

@preconcurrency @MainActor open class UISwipeGestureRecognizer: UIGestureRecognizer {
  public struct Direction: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let right = Self(rawValue: 1)
    public static let left = Self(rawValue: 2)
    public static let up = Self(rawValue: 4)
    public static let down = Self(rawValue: 8)
  }
  public var direction = Direction.right
  public var numberOfTouchesRequired = 1
  private var down = 0.0
  open override func touchesBegan(_ new: Set<UITouch>, with event: UIEvent) {
    down = event.timestamp
    if touches.count > numberOfTouchesRequired { state = .failed }
  }
  open override func touchesMoved(_ t: Set<UITouch>, with event: UIEvent) {
    guard state == .possible, let f = touches.first else { return }
    if event.timestamp - down > 0.5 { state = .failed; return }
    let x = f.point.x - f.start.x, y = f.point.y - f.start.y
    let along = max(direction.contains(.right) ? x : 0, direction.contains(.left) ? -x : 0, direction.contains(.down) ? y : 0, direction.contains(.up) ? -y : 0)
    let across = along == abs(x) ? abs(y) : abs(x)
    if across > 20, across > along * 0.6 { state = .failed } else if along >= 50, touches.count == numberOfTouchesRequired { state = .ended }
  }
  open override func touchesEnded(_ ended: Set<UITouch>, with event: UIEvent) { if state == .possible { state = .failed } }
}
