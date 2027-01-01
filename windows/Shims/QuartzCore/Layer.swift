import Foundation

public protocol CALayerDelegate: AnyObject {
  func display(_ layer: CALayer)
  func draw(_ layer: CALayer, in ctx: CGContext)
  func layerWillDraw(_ layer: CALayer)
  func layoutSublayers(of layer: CALayer)
  func action(for layer: CALayer, forKey event: String) -> CAAction?
}
extension CALayerDelegate {
  public func display(_ layer: CALayer) {}
  public func draw(_ layer: CALayer, in ctx: CGContext) {}
  public func layerWillDraw(_ layer: CALayer) {}
  public func layoutSublayers(of layer: CALayer) {}
  public func action(for layer: CALayer, forKey event: String) -> CAAction? { nil }
}
/// Implemented by UIView, which draws through the current-context stack.
public protocol LazyLayerDrawing: CALayerDelegate {
  func drawLayer(_ layer: CALayer, lazily context: LazyLayerContext)
}

open class CALayer: NSObject, CAMediaTiming {
  var s = LayerState()

  // Tree
  public internal(set) weak var _parent: CALayer?
  public private(set) var _children = [CALayer]()
  private var layoutWanted = false, layoutBelow = false
  private var displayWanted = false
  public weak var delegate: CALayerDelegate?
  /// Set on the layer that the host shows. Animations run only below such a layer.
  public var _isRoot = false
  /// The last frame's picture of this layer, which transitions and snapshots start from.
  var lastNode: RenderNode?
  /// Counts visible changes, so an unchanged tree need not be composited again.
  nonisolated(unsafe) public static var _changes: UInt64 = 0

  // Animations
  var animations = [(key: String, animation: CAAnimation)]()
  private weak var origin: CALayer?
  /// Kept for presentation copies, whose origin may go away first.
  private var isCopy = false
  private var committed = false

  private var extras: [String: Any]?

  // Plain storage
  public var name: String?
  public var actions: [String: CAAction]?
  public var style: [AnyHashable: Any]?
  public var beginTime: CFTimeInterval = 0
  public var duration: CFTimeInterval = .infinity
  public var speed: Float = 1
  public var timeOffset: CFTimeInterval = 0
  public var repeatCount: Float = 0
  public var repeatDuration: CFTimeInterval = 0
  public var autoreverses = false
  public var fillMode = CAMediaTimingFillMode.removed
  public var needsDisplayOnBoundsChange = false
  public var drawsAsynchronously = false
  public var isOpaque = false
  public var shouldRasterize = false
  public var rasterizationScale: CGFloat = 1
  public var allowsEdgeAntialiasing = false
  public var edgeAntialiasingMask = CAEdgeAntialiasingMask(rawValue: 15)
  public var contentsFormat = CALayerContentsFormat.RGBA8Uint
  public var minificationFilterBias: Float = 0
  public var filters: [Any]?
  public var backgroundFilters: [Any]?
  public var compositingFilter: Any?
  /// Blurs what lies behind this layer, for UIVisualEffectView. Points, zero for none.
  public var _backdropBlur: CGFloat = 0 { didSet { touch() } }

  public required override init() { super.init() }
  public init(layer: Any) {
    super.init()
    if let layer = layer as? CALayer { _copyState(from: layer) }
  }
  public required init?(coder: NSCoder) { super.init() }
  deinit {
    if !isCopy { for c in _children { c._parent = nil } }
  }

  @inline(__always) func touch() { Self._changes &+= 1 }

  /// Runs a change under the action that the layer finds for it, if any.
  @inline(__always) func change(_ key: String, _ body: () -> Void) {
    touch()
    guard !isCopy, let act = implicitAction(key) else { return body() }
    body()
    act.run(forKey: key, object: self, arguments: nil)
  }
  private func implicitAction(_ key: String) -> CAAction? {
    // Nothing that has not been shown yet can animate on its own.
    guard committed || delegate is LazyLayerDrawing, !CATransaction.disableActions() else { return nil }
    let found = action(forKey: key)
    return found is NSNull ? nil : found
  }
  open func action(forKey event: String) -> CAAction? {
    if let a = delegate?.action(for: self, forKey: event) { return a }
    if let a = actions?[event] { return a }
    if let table = style?["actions"] as? [String: CAAction], let a = table[event] { return a }
    return type(of: self).defaultAction(forKey: event, on: self)
  }
  open class func defaultAction(forKey event: String) -> CAAction? { nil }
  private class func defaultAction(forKey event: String, on layer: CALayer) -> CAAction? {
    if let a = defaultAction(forKey: event) { return a }
    if event == "contents" {
      let t = CATransition()
      t.duration = CATransaction.animationDuration()
      return t
    }
    guard layer.animatable(event) else { return nil }
    let a = CABasicAnimation(keyPath: event)
    a.fromValue = (layer.animations.isEmpty ? layer : layer.presentation() ?? layer).value(forKeyPath: event)
    a.duration = CATransaction.animationDuration()
    a.timingFunction = CATransaction.animationTimingFunction() ?? CAMediaTimingFunction(name: .default)
    return a
  }
  func animatable(_ key: String) -> Bool {
    switch key {
    case "bounds", "position", "zPosition", "anchorPoint", "anchorPointZ", "transform", "sublayerTransform",
      "opacity", "backgroundColor", "cornerRadius", "borderWidth", "borderColor", "shadowColor",
      "shadowOpacity", "shadowOffset", "shadowRadius", "contentsRect", "contentsCenter", "contentsScale":
      return true
    default: return false
    }
  }

  // MARK: Geometry

  public var bounds: CGRect {
    get { s.bounds }
    set {
      guard newValue != s.bounds else { return }
      let resized = newValue.size != s.bounds.size
      change("bounds") { s.bounds = newValue }
      guard !isCopy else { return }
      if resized {
        setNeedsLayout()
        if needsDisplayOnBoundsChange { setNeedsDisplay() }
        _resized()
      }
    }
  }
  /// A hook for layers whose storage follows their size.
  open func _resized() {}
  public var position: CGPoint {
    get { s.position }
    set { if newValue != s.position { change("position") { s.position = newValue } } }
  }
  public var zPosition: CGFloat {
    get { s.zPosition }
    set { if newValue != s.zPosition { change("zPosition") { s.zPosition = newValue } } }
  }
  public var anchorPoint: CGPoint {
    get { s.anchorPoint }
    set { if newValue != s.anchorPoint { change("anchorPoint") { s.anchorPoint = newValue } } }
  }
  public var anchorPointZ: CGFloat {
    get { s.anchorPointZ }
    set { if newValue != s.anchorPointZ { change("anchorPointZ") { s.anchorPointZ = newValue } } }
  }
  public var transform: CATransform3D {
    get { s.transform }
    set { if newValue != s.transform { change("transform") { s.transform = newValue } } }
  }
  public func affineTransform() -> CGAffineTransform { CATransform3DGetAffineTransform(s.transform) }
  public func setAffineTransform(_ m: CGAffineTransform) { transform = CATransform3DMakeAffineTransform(m) }
  public var sublayerTransform: CATransform3D {
    get { s.sublayerTransform }
    set { if newValue != s.sublayerTransform { change("sublayerTransform") { s.sublayerTransform = newValue } } }
  }
  public var frame: CGRect {
    get {
      let b = s.bounds
      if s.transform == CATransform3DIdentity {
        return CGRect(
          x: s.position.x - b.width * s.anchorPoint.x, y: s.position.y - b.height * s.anchorPoint.y,
          width: b.width, height: b.height)
      }
      return Plane(s.local).map(b)
    }
    set {
      let r = newValue.standardized
      var size = r.size
      if s.transform != CATransform3DIdentity {
        // The size whose transformed box is the wanted frame, exact for scales and quarter turns.
        let m = affineTransform()
        let a = abs(m.a), b = abs(m.b), c = abs(m.c), d = abs(m.d), det = a * d - b * c
        if abs(det) > 1e-9 {
          size = CGSize(
            width: abs((d * r.width - c * r.height) / det), height: abs((a * r.height - b * r.width) / det))
        }
      }
      if size != s.bounds.size { bounds = CGRect(origin: s.bounds.origin, size: size) }
      if s.transform == CATransform3DIdentity {
        position = CGPoint(x: r.origin.x + size.width * s.anchorPoint.x, y: r.origin.y + size.height * s.anchorPoint.y)
      } else {
        let now = frame
        position = CGPoint(x: s.position.x + r.minX - now.minX, y: s.position.y + r.minY - now.minY)
      }
    }
  }
  public var isGeometryFlipped: Bool {
    get { s.isGeometryFlipped }
    set { s.isGeometryFlipped = newValue; touch() }
  }
  public func contentsAreFlipped() -> Bool { false }

  // MARK: Appearance

  public var isHidden: Bool {
    get { s.isHidden }
    set { if newValue != s.isHidden { s.isHidden = newValue; touch() } }
  }
  public var isDoubleSided: Bool { get { s.isDoubleSided } set { s.isDoubleSided = newValue; touch() } }
  public var opacity: Float {
    get { s.opacity }
    set { if newValue != s.opacity { change("opacity") { s.opacity = newValue } } }
  }
  public var allowsGroupOpacity: Bool {
    get { s.allowsGroupOpacity }
    set { s.allowsGroupOpacity = newValue; touch() }
  }
  public var masksToBounds: Bool {
    get { s.masksToBounds }
    set { if newValue != s.masksToBounds { s.masksToBounds = newValue; touch() } }
  }
  public var mask: CALayer? {
    didSet {
      guard mask !== oldValue else { return }
      oldValue?._parent = nil
      if let mask {
        mask.removeFromSuperlayer()
        mask._parent = self
        if mask.layoutWanted || mask.layoutBelow {
          layoutBelow = true
          raiseLayout()
        }
      }
      touch()
    }
  }
  public var backgroundColor: CGColor? {
    get { s.backgroundColor }
    set { if newValue != s.backgroundColor { change("backgroundColor") { s.backgroundColor = newValue } } }
  }
  public var cornerRadius: CGFloat {
    get { s.cornerRadius }
    set { if newValue != s.cornerRadius { change("cornerRadius") { s.cornerRadius = newValue } } }
  }
  public var maskedCorners: CACornerMask { get { s.maskedCorners } set { s.maskedCorners = newValue; touch() } }
  public var cornerCurve: CALayerCornerCurve { get { s.cornerCurve } set { s.cornerCurve = newValue; touch() } }
  public class func cornerCurveExpansionFactor(_ curve: CALayerCornerCurve) -> CGFloat {
    curve == .continuous ? 1.528665 : 1
  }
  public var borderWidth: CGFloat {
    get { s.borderWidth }
    set { if newValue != s.borderWidth { change("borderWidth") { s.borderWidth = newValue } } }
  }
  public var borderColor: CGColor? {
    get { s.borderColor }
    set { if newValue != s.borderColor { change("borderColor") { s.borderColor = newValue } } }
  }
  public var shadowColor: CGColor? {
    get { s.shadowColor }
    set { if newValue != s.shadowColor { change("shadowColor") { s.shadowColor = newValue } } }
  }
  public var shadowOpacity: Float {
    get { s.shadowOpacity }
    set { if newValue != s.shadowOpacity { change("shadowOpacity") { s.shadowOpacity = newValue } } }
  }
  public var shadowOffset: CGSize {
    get { s.shadowOffset }
    set { if newValue != s.shadowOffset { change("shadowOffset") { s.shadowOffset = newValue } } }
  }
  public var shadowRadius: CGFloat {
    get { s.shadowRadius }
    set { if newValue != s.shadowRadius { change("shadowRadius") { s.shadowRadius = newValue } } }
  }
  public var shadowPath: CGPath? {
    get { s.shadowPath }
    set { s.shadowPath = newValue?.copy(); touch() }
  }
  public var contents: Any? {
    get { s.contents }
    set {
      if let new = newValue as? CGImage, let old = s.contents as? CGImage, new === old { return }
      if newValue == nil && s.contents == nil { return }
      change("contents") { s.contents = newValue }
    }
  }
  public var contentsRect: CGRect {
    get { s.contentsRect }
    set { if newValue != s.contentsRect { change("contentsRect") { s.contentsRect = newValue } } }
  }
  public var contentsCenter: CGRect {
    get { s.contentsCenter }
    set { if newValue != s.contentsCenter { change("contentsCenter") { s.contentsCenter = newValue } } }
  }
  public var contentsGravity: CALayerContentsGravity {
    get { s.contentsGravity }
    set { if newValue != s.contentsGravity { s.contentsGravity = newValue; touch() } }
  }
  public var contentsScale: CGFloat {
    get { s.contentsScale }
    set { if newValue != s.contentsScale { s.contentsScale = newValue; touch(); _resized() } }
  }
  public var magnificationFilter: CALayerContentsFilter {
    get { s.magnificationFilter }
    set { if newValue != s.magnificationFilter { s.magnificationFilter = newValue; touch() } }
  }
  public var minificationFilter: CALayerContentsFilter {
    get { s.minificationFilter }
    set { if newValue != s.minificationFilter { s.minificationFilter = newValue; touch() } }
  }

  // MARK: Tree

  public var superlayer: CALayer? { isCopy ? origin?._parent?.presentation() : _parent }
  public var sublayers: [CALayer]? {
    get { _children.isEmpty ? nil : _children }
    set {
      let wanted = newValue ?? []
      for c in _children where !wanted.contains(where: { $0 === c }) { c.removeFromSuperlayer() }
      for c in wanted { addSublayer(c) }
    }
  }
  public func addSublayer(_ layer: CALayer) { place(layer, at: nil) }
  public func insertSublayer(_ layer: CALayer, at idx: UInt32) { place(layer, at: Int(idx)) }
  public func insertSublayer(_ layer: CALayer, below sibling: CALayer?) {
    layer.removeFromSuperlayer()
    place(layer, at: _children.firstIndex { $0 === sibling } ?? 0)
  }
  public func insertSublayer(_ layer: CALayer, above sibling: CALayer?) {
    layer.removeFromSuperlayer()
    place(layer, at: _children.firstIndex { $0 === sibling }.map { $0 + 1 })
  }
  public func replaceSublayer(_ oldLayer: CALayer, with newLayer: CALayer) {
    guard let i = _children.firstIndex(where: { $0 === oldLayer }), oldLayer !== newLayer else { return }
    oldLayer.removeFromSuperlayer()
    place(newLayer, at: i)
  }
  private func place(_ layer: CALayer, at index: Int?) {
    layer.removeFromSuperlayer()
    layer._parent = self
    if let index, index < _children.count { _children.insert(layer, at: max(0, index)) } else { _children.append(layer) }
    if layer.layoutWanted || layer.layoutBelow {
      layoutBelow = true
      raiseLayout()
    }
    setNeedsLayout()
    touch()
  }
  public func removeFromSuperlayer() {
    guard let p = _parent else { return }
    _parent = nil
    if p.mask === self { p.mask = nil; return }
    if let i = p._children.firstIndex(where: { $0 === self }) { p._children.remove(at: i) }
    p.touch()
  }

  // MARK: Layout

  public func setNeedsLayout() {
    guard !isCopy else { return }
    layoutWanted = true
    raiseLayout()
  }
  private func raiseLayout() {
    var p = _parent
    while let q = p, !q.layoutBelow {
      q.layoutBelow = true
      p = q._parent
    }
  }
  public func needsLayout() -> Bool { layoutWanted }
  public func layoutIfNeeded() {
    // Begins at the highest ancestor that is waiting, because its layout may move this layer.
    var top = self, p = _parent
    while let q = p {
      if q.layoutWanted { top = q }
      p = q._parent
    }
    top.layoutTree(0)
  }
  private func layoutTree(_ depth: Int) {
    guard depth < 200 else { return }
    var rounds = 0
    while layoutWanted || layoutBelow, rounds < 12 {
      rounds += 1
      if layoutWanted {
        layoutWanted = false
        layoutSublayers()
      }
      if layoutBelow {
        layoutBelow = false
        for c in _children { c.layoutTree(depth + 1) }
        mask?.layoutTree(depth + 1)
      }
    }
  }
  open func layoutSublayers() { delegate?.layoutSublayers(of: self) }
  public func preferredFrameSize() -> CGSize { s.bounds.size }

  // MARK: Display

  public func setNeedsDisplay() {
    displayWanted = true
    touch()
  }
  public func setNeedsDisplay(_ r: CGRect) { setNeedsDisplay() }
  public func needsDisplay() -> Bool { displayWanted }
  public func displayIfNeeded() {
    guard displayWanted, s.bounds.width > 0, s.bounds.height > 0 else { return }
    displayWanted = false
    display()
  }
  open class func needsDisplay(forKey key: String) -> Bool { false }
  open func draw(in ctx: CGContext) { delegate?.draw(self, in: ctx) }
  open func display() {
    let old = s.contents as? BackingStore
    // The old bitmap's memory can be drawn over once the GPU has its copy.
    var spare: CGContext?
    if let old, old.texture != nil, old.scale == s.contentsScale, old.size == s.bounds.size {
      spare = old.context
      old.context = nil
    }
    let lazy = LazyLayerContext(bounds: s.bounds, scale: s.contentsScale, recycled: spare)
    if let view = delegate as? LazyLayerDrawing {
      view.drawLayer(self, lazily: lazy)
    } else {
      delegate?.display(self)
      if let c = lazy.context {
        delegate?.layerWillDraw(self)
        draw(in: c)
      }
    }
    let new = lazy.finish()
    if new != nil || old != nil { s.contents = new }
    touch()
  }
  /// Draws this layer and its sublayers, as they are set now, in the layer's own coordinates.
  public func render(in ctx: CGContext) {
    layoutIfNeeded()
    guard let node = _node(at: nil, root: true) else { return }
    SoftwareRenderer(ctx).paint(node, atOrigin: true)
  }

  // MARK: Coordinates

  /// To the parent's coordinates, including the parent's sublayer transform.
  var toParent: Plane {
    var t = s.local
    if let spread = superlayer?.s.spread { t = CATransform3DConcat(t, spread) }
    return Plane(t)
  }
  private var toRoot: (Plane, CALayer) {
    var p = Plane(), l = self
    while let up = l.superlayer {
      p = p.then(l.toParent)
      l = up
    }
    return (p, l)
  }
  private static func bridge(_ a: CALayer?, _ b: CALayer?) -> Plane {
    if let a, let b, a._parent === b, !a.isCopy, !b.isCopy { return a.toParent }
    let p = a?.toRoot.0 ?? Plane(), q = b?.toRoot.0.inverse ?? Plane()
    return p.then(q)
  }
  public func convert(_ p: CGPoint, from l: CALayer?) -> CGPoint { Self.bridge(l, self).map(p) }
  public func convert(_ p: CGPoint, to l: CALayer?) -> CGPoint { Self.bridge(self, l).map(p) }
  public func convert(_ r: CGRect, from l: CALayer?) -> CGRect { Self.bridge(l, self).map(r) }
  public func convert(_ r: CGRect, to l: CALayer?) -> CGRect { Self.bridge(self, l).map(r) }
  public func convertTime(_ t: CFTimeInterval, from l: CALayer?) -> CFTimeInterval {
    localTime(l?.globalTime(t) ?? t)
  }
  public func convertTime(_ t: CFTimeInterval, to l: CALayer?) -> CFTimeInterval {
    l?.localTime(globalTime(t)) ?? globalTime(t)
  }
  func localTime(_ t: Double) -> Double {
    let up = _parent?.localTime(t) ?? t
    return speed == 1 && timeOffset == 0 && beginTime == 0 ? up : (up - beginTime) * Double(speed) + timeOffset
  }
  private func globalTime(_ t: Double) -> Double {
    let up = speed != 0 ? (t - timeOffset) / Double(speed) + beginTime : beginTime
    return _parent?.globalTime(up) ?? up
  }
  open func contains(_ p: CGPoint) -> Bool { s.bounds.contains(p) }
  /// The point is in the superlayer's coordinates.
  open func hitTest(_ p: CGPoint) -> CALayer? {
    guard !s.isHidden, s.opacity > 0, let inside = toParent.inverse?.map(p) else { return nil }
    if s.masksToBounds && !contains(inside) { return nil }
    for c in Self.ordered(_children).reversed() {
      if let hit = c.hitTest(inside) { return hit }
    }
    return contains(inside) ? self : nil
  }
  static func ordered(_ layers: [CALayer]) -> [CALayer] {
    guard layers.contains(where: { $0.s.zPosition != 0 }) else { return layers }
    return layers.enumerated().sorted {
      ($0.element.s.zPosition, $0.offset) < ($1.element.s.zPosition, $1.offset)
    }.map(\.element)
  }

  // MARK: Animations

  nonisolated(unsafe) private static var running = [ObjectIdentifier: Weak]()
  private struct Weak { weak var layer: CALayer? }

  public func add(_ anim: CAAnimation, forKey key: String?) {
    let a = anim._clone()
    let key = a is CATransition ? "transition" : key ?? "_\(UInt(bitPattern: ObjectIdentifier(a).hashValue))"
    if a.duration == 0 { a.duration = CATransaction.animationDuration() }
    a.unstarted = a.beginTime == 0
    if let t = a as? CATransition {
      t.before = lastNode?.trimmed()
    }
    a.groups = CATransaction.openGroups
    for g in a.groups { g.enter() }
    drop(key, finished: false)
    animations.append((key, a))
    Self.running[ObjectIdentifier(self)] = Weak(layer: self)
    touch()
  }
  public func animation(forKey key: String) -> CAAnimation? { animations.first { $0.key == key }?.animation }
  public func animationKeys() -> [String]? { animations.isEmpty ? nil : animations.map(\.key) }
  public func removeAnimation(forKey key: String) { drop(key, finished: false) }
  public func removeAllAnimations() {
    for k in animations.map(\.key) { drop(k, finished: false) }
  }
  private func drop(_ key: String, finished: Bool) {
    guard let i = animations.firstIndex(where: { $0.key == key }) else { return }
    let a = animations.remove(at: i).animation
    touch()
    finish(a, finished)
  }
  private func finish(_ a: CAAnimation, _ finished: Bool) {
    guard !a.announced else { return }
    a.announced = true
    a._finishedFlag?(finished)
    a.delegate?.animationDidStop(a, finished: finished)
    let groups = a.groups
    a.groups = []
    for g in groups { g.leave() }
  }

  /// Starts waiting animations and retires those that have ended. Called once per frame.
  public static func _advanceAnimations(to now: Double) {
    for (id, box) in running {
      guard let layer = box.layer, !layer.animations.isEmpty else {
        running[id] = nil
        continue
      }
      var root = layer
      while let p = root._parent { root = p }
      guard root._isRoot else {
        layer.removeAllAnimations()
        continue
      }
      layer.advance(layer.localTime(now))
    }
  }
  public static var _animating: Bool { !running.isEmpty }
  private func advance(_ t: Double) {
    for (key, a) in animations {
      if a.unstarted {
        a.unstarted = false
        a.beginTime = t
        a.delegate?.animationDidStart(a)
      }
      guard case .after = a.phase(at: t, fallback: a.span) else { continue }
      if a.isRemovedOnCompletion {
        if animations.contains(where: { $0.key == key && $0.animation === a }) { drop(key, finished: true) }
      } else {
        finish(a, true)
      }
    }
  }

  /// A copy with the animated values of this moment.
  public func presentation() -> Self? {
    if isCopy { return self }
    return presentation(at: CACurrentMediaTime())
  }
  func presentation(at now: Double) -> Self {
    let c = type(of: self).init()
    c._copyState(from: self)
    c.origin = self
    c.isCopy = true
    c._children = _children
    let t = localTime(now)
    for (_, a) in animations {
      let p: Double
      switch a.unstarted ? .active(a.timingFunction?._solve(0) ?? 0) : a.phase(at: t, fallback: a.span) {
      case .active(let q): p = q
      case .after(let q?): p = q
      default: continue
      }
      a.apply(p, to: c, span: a.span)
      (a as? CATransition)?.progress = p
    }
    return c
  }
  public func model() -> Self { (origin as? Self) ?? self }
  open func _copyState(from layer: CALayer) {
    s = layer.s
    name = layer.name
    _backdropBlur = layer._backdropBlur
  }
  var isPresentation: Bool { isCopy }

  // MARK: Key paths

  open func value(forKeyPath key: String) -> Any? { baseValue(key) ?? extra[key] }
  open func setValue(_ value: Any?, forKeyPath key: String) {
    if Self.known(key) { setBaseValue(value, key) } else { extra[key] = value }
  }
  public func value(forKey key: String) -> Any? { value(forKeyPath: key) }
  public func setValue(_ value: Any?, forKey key: String) { setValue(value, forKeyPath: key) }
  /// Layers accept any key, as Apple's do.
  private var extra: [String: Any] {
    get { extras ?? [:] }
    set { extras = newValue }
  }
  private static func known(_ key: String) -> Bool {
    let head = key.prefix { $0 != "." }
    return ["hidden", "masksToBounds", "shadowPath", "contents"].contains(head)
      || ["bounds", "position", "zPosition", "anchorPoint", "anchorPointZ", "transform", "sublayerTransform",
        "opacity", "backgroundColor", "cornerRadius", "borderWidth", "borderColor", "shadowColor",
        "shadowOpacity", "shadowOffset", "shadowRadius", "contentsRect", "contentsScale"].contains(head)
  }

  // MARK: Render tree

  /// Describes this layer and everything below it. With no time, animations are ignored.
  func _node(at now: Double?, root: Bool = false) -> RenderNode? {
    if now != nil { committed = true }
    if !root {
      if s.isHidden || (s.opacity <= 0 && animations.isEmpty) {
        lastNode = nil
        return nil
      }
    }
    displayIfNeeded()
    let shown = now.map { animations.isEmpty ? self : presentation(at: $0) } ?? self
    let n = RenderNode(shown.s)
    n.blur = _backdropBlur
    n.moving = now != nil && !animations.isEmpty
    shown._fill(n, model: self)
    if !_children.isEmpty {
      n.children.reserveCapacity(_children.count)
      var sorted = true, z = -CGFloat.infinity
      for c in _children {
        guard let k = c._node(at: now) else { continue }
        if k.s.zPosition < z { sorted = false }
        z = max(z, k.s.zPosition)
        n.children.append(k)
      }
      if !sorted {
        n.children = n.children.enumerated().sorted {
          ($0.element.s.zPosition, $0.offset) < ($1.element.s.zPosition, $1.offset)
        }.map(\.element)
      }
    }
    if let mask { n.mask = mask._node(at: now, root: true) }
    if now != nil {
      for (_, a) in animations {
        if let t = a as? CATransition, let p = t.progress {
          n.transition = .init(
            before: t.before, type: t.type, subtype: t.subtype ?? .fromLeft,
            progress: Double(t.startProgress) + p * Double(t.endProgress - t.startProgress))
        }
      }
      lastNode = n
    }
    return n
  }
  /// Subclasses add their own content.
  open func _fill(_ node: AnyObject, model: CALayer) {}

  public func _forgetNode() { lastNode = nil }
  /// A layer that shows this one's last frame, or its present state, as a still picture.
  public func _snapshot(afterUpdates: Bool) -> CALayer {
    let copy = SnapshotLayer()
    if afterUpdates || lastNode == nil { layoutIfNeeded() }
    copy.node = afterUpdates ? _node(at: nil, root: true) : lastNode?.trimmed() ?? _node(at: nil, root: true)
    copy.bounds = CGRect(origin: .zero, size: s.bounds.size)
    return copy
  }
}

extension CAAnimation {
  /// UIView's completion handlers want to know whether the animation ran to its end.
  public var _finishedFlag: ((Bool) -> Void)? {
    get { finishedHook }
    set { finishedHook = newValue }
  }
}

final class SnapshotLayer: CALayer {
  var node: RenderNode?
  override func _copyState(from layer: CALayer) {
    super._copyState(from: layer)
    node = (layer as? SnapshotLayer)?.node
  }
  override func _fill(_ n: AnyObject, model: CALayer) {
    guard let n = n as? RenderNode, let node else { return }
    n.content = .snapshot(node)
  }
}
