import Foundation

public protocol CAAnimationDelegate: AnyObject {
  func animationDidStart(_ anim: CAAnimation)
  func animationDidStop(_ anim: CAAnimation, finished flag: Bool)
}
extension CAAnimationDelegate {
  public func animationDidStart(_ anim: CAAnimation) {}
  public func animationDidStop(_ anim: CAAnimation, finished flag: Bool) {}
}

/// What a layer or its delegate answers for a key. `NSNull` stops the search.
public protocol CAAction {
  func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?)
}
extension NSNull: CAAction {
  public func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?) {}
}

open class CAAnimation: NSObject, CAMediaTiming, CAAction {
  public var beginTime: CFTimeInterval = 0
  public var duration: CFTimeInterval = 0
  public var speed: Float = 1
  public var timeOffset: CFTimeInterval = 0
  public var repeatCount: Float = 0
  public var repeatDuration: CFTimeInterval = 0
  public var autoreverses = false
  public var fillMode = CAMediaTimingFillMode.removed
  public var timingFunction: CAMediaTimingFunction?
  /// Strong, as on Apple platforms.
  public var delegate: CAAnimationDelegate?
  public var isRemovedOnCompletion = true
  public var preferredFrameRateRange = CAFrameRateRange.default

  /// True for the layer's own copy until the first frame that shows it.
  var unstarted = false
  var announced = false
  var finishedHook: ((Bool) -> Void)?
  var groups = [CompletionGroup]()

  public required override init() { super.init() }
  open override func copy() -> Any { _clone() }

  /// Layers keep a private copy, so later changes to the original have no effect.
  func _clone() -> CAAnimation {
    let c = type(of: self).init()
    c.beginTime = beginTime
    c.duration = duration
    c.speed = speed
    c.timeOffset = timeOffset
    c.repeatCount = repeatCount
    c.repeatDuration = repeatDuration
    c.autoreverses = autoreverses
    c.fillMode = fillMode
    c.timingFunction = timingFunction
    c.delegate = delegate
    c.isRemovedOnCompletion = isRemovedOnCompletion
    c.preferredFrameRateRange = preferredFrameRateRange
    c.finishedHook = finishedHook
    return c
  }
  public func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?) {
    (anObject as? CALayer)?.add(self, forKey: event)
  }

  enum Phase { case before, active(Double), after(Double?) }

  /// Where the animation is at a time of its parent: `active` carries eased progress through one cycle.
  func phase(at parent: Double, fallback: Double = 0.25) -> Phase {
    let span = duration > 0 ? duration : fallback
    let cycle = autoreverses ? span * 2 : span
    let total = repeatDuration > 0 ? repeatDuration : cycle * Double(repeatCount > 0 ? repeatCount : 1)
    let t = (parent - beginTime) * Double(speed) + timeOffset
    func progress(_ t: Double, end: Bool) -> Double {
      var n = (t / cycle).rounded(.down), f = t - n * cycle
      if end, f < 1e-9 * cycle, n > 0 { n -= 1; f = cycle }
      var p = f / span
      if p > 1 { p = autoreverses ? 2 - p : 1 }
      return timingFunction?._solve(p) ?? p
    }
    if t < 0 {
      guard fillMode == .backwards || fillMode == .both else { return .before }
      return .active(timingFunction?._solve(0) ?? 0)
    }
    if t >= total {
      let holds = fillMode == .forwards || fillMode == .both
      return .after(holds ? progress(total, end: true) : nil)
    }
    return .active(progress(t, end: false))
  }

  func apply(_ p: Double, to layer: CALayer, span: Double) {}
  var span: Double { duration > 0 ? duration : 0.25 }
}

open class CAPropertyAnimation: CAAnimation {
  public var keyPath: String?
  public var isAdditive = false
  public var isCumulative = false
  public convenience init(keyPath path: String?) {
    self.init()
    keyPath = path
  }
  override func _clone() -> CAAnimation {
    let c = super._clone() as! CAPropertyAnimation
    c.keyPath = keyPath
    c.isAdditive = isAdditive
    c.isCumulative = isCumulative
    return c
  }
  func store(_ v: AnimValue, on layer: CALayer) {
    guard let keyPath else { return }
    if isAdditive, let base = layer.value(forKeyPath: keyPath).flatMap(AnimValue.init) {
      layer.setValue(base.adding(v).any, forKeyPath: keyPath)
    } else {
      layer.setValue(v.any, forKeyPath: keyPath)
    }
  }
}

open class CABasicAnimation: CAPropertyAnimation {
  public var fromValue: Any? { didSet { ends = nil } }
  public var toValue: Any? { didSet { ends = nil } }
  public var byValue: Any? { didSet { ends = nil } }
  private var ends: (AnimValue?, AnimValue?, AnimValue?)?

  override func _clone() -> CAAnimation {
    let c = super._clone() as! CABasicAnimation
    c.fromValue = fromValue
    c.toValue = toValue
    c.byValue = byValue
    return c
  }
  func ease(_ p: Double, span: Double) -> Double { p }

  override func apply(_ p: Double, to layer: CALayer, span: Double) {
    guard let keyPath else { return }
    if ends == nil {
      ends = (
        fromValue.flatMap(AnimValue.init), toValue.flatMap(AnimValue.init), byValue.flatMap(AnimValue.init)
      )
    }
    let now = { layer.value(forKeyPath: keyPath).flatMap(AnimValue.init) }
    let a: AnimValue?, b: AnimValue?
    switch ends! {
    case (let f?, let t?, _): (a, b) = (f, t)
    case (let f?, nil, let by?): (a, b) = (f, f.adding(by))
    case (nil, let t?, let by?): (a, b) = (t.adding(by.scaled(-1)), t)
    case (let f?, nil, nil): (a, b) = (f, now())
    case (nil, let t?, nil): (a, b) = (now(), t)
    case (nil, nil, let by?):
      a = now()
      b = a?.adding(by)
    default: return
    }
    guard let a, let b else {
      if let only = a ?? b { store(only, on: layer) }
      return
    }
    store(a.mixed(b, ease(p, span: span)), on: layer)
  }
}

open class CASpringAnimation: CABasicAnimation {
  public var mass: CGFloat = 1
  public var stiffness: CGFloat = 100
  public var damping: CGFloat = 10
  public var initialVelocity: CGFloat = 0
  public var allowsOverdamping = false

  override func _clone() -> CAAnimation {
    let c = super._clone() as! CASpringAnimation
    c.mass = mass
    c.stiffness = stiffness
    c.damping = damping
    c.initialVelocity = initialVelocity
    c.allowsOverdamping = allowsOverdamping
    return c
  }
  /// The time until the spring stays within a thousandth of its rest position.
  public var settlingDuration: CFTimeInterval {
    let m = Double(mass), k = Double(stiffness), c = Double(damping)
    guard m > 0, k > 0, c > 0 else { return 100 }
    let w = (k / m).squareRoot(), z = c / (2 * (k * m).squareRoot())
    let v = Double(initialVelocity)
    let rate = z < 1 || !allowsOverdamping ? min(z, 1) * w : w * (z - (z * z - 1).squareRoot())
    let amplitude: Double
    if z < 1 {
      let wd = w * (1 - z * z).squareRoot(), b = (z * w - v) / wd
      amplitude = (1 + b * b).squareRoot()
    } else {
      amplitude = 1 + abs(w - v)
    }
    return max(0.05, log(max(amplitude, 1e-3) / 0.001) / rate)
  }
  /// Displacement from start (0) to rest (1). The velocity is in units of the whole distance per second.
  static func value(_ t: Double, mass m: Double, stiffness k: Double, damping c: Double, velocity v: Double,
    overdamped: Bool = false) -> Double
  {
    guard t > 0, m > 0, k > 0 else { return 0 }
    let w = (k / m).squareRoot(), z = c / (2 * (k * m).squareRoot())
    if z < 1 {
      let wd = w * (1 - z * z).squareRoot()
      return 1 - exp(-z * w * t) * (cos(wd * t) + (z * w - v) / wd * sin(wd * t))
    }
    if z == 1 || !overdamped { return 1 - exp(-w * t) * (1 + (w - v) * t) }
    let s = (z * z - 1).squareRoot(), r1 = -w * (z - s), r2 = -w * (z + s)
    let a = (v + r2) / (r2 - r1), b = 1 - a  // x(0) = 0 and x'(0) = v
    return 1 - (a * exp(r1 * t) + b * exp(r2 * t))
  }
  override func ease(_ p: Double, span: Double) -> Double {
    Self.value(
      p * span, mass: Double(mass), stiffness: Double(stiffness), damping: Double(damping),
      velocity: Double(initialVelocity), overdamped: allowsOverdamping)
  }
}

public struct CAAnimationCalculationMode: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let linear = Self(rawValue: "linear")
  public static let discrete = Self(rawValue: "discrete")
  public static let paced = Self(rawValue: "paced")
  public static let cubic = Self(rawValue: "cubic")
  public static let cubicPaced = Self(rawValue: "cubicPaced")
}
public struct CAAnimationRotationMode: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let rotateAuto = Self(rawValue: "auto")
  public static let rotateAutoReverse = Self(rawValue: "auto-reverse")
}

open class CAKeyframeAnimation: CAPropertyAnimation {
  public var values: [Any]? { didSet { keys = nil } }
  public var path: CGPath? { didSet { keys = nil } }
  public var keyTimes: [NSNumber]?
  public var timingFunctions: [CAMediaTimingFunction]?
  public var calculationMode = CAAnimationCalculationMode.linear { didSet { keys = nil } }
  public var rotationMode: CAAnimationRotationMode?
  public var tensionValues: [NSNumber]?
  public var continuityValues: [NSNumber]?
  public var biasValues: [NSNumber]?

  private var keys: [AnimValue]?
  private var legs = [[CGPoint]]()  // Flattened path segments, when a path is given
  private var pace = [Double]()

  override func _clone() -> CAAnimation {
    let c = super._clone() as! CAKeyframeAnimation
    c.values = values
    c.path = path
    c.keyTimes = keyTimes
    c.timingFunctions = timingFunctions
    c.calculationMode = calculationMode
    c.rotationMode = rotationMode
    c.tensionValues = tensionValues
    c.continuityValues = continuityValues
    c.biasValues = biasValues
    return c
  }

  private func prepare() {
    guard keys == nil else { return }
    if let path {
      legs = path._legs()
      var points = legs.first?.first.map { [$0] } ?? []
      points += legs.compactMap(\.last)
      keys = points.map { .init(point: $0) }
    } else {
      legs = []
      keys = (values ?? []).compactMap(AnimValue.init)
    }
    pace = []
    guard calculationMode == .paced || calculationMode == .cubicPaced, let keys, keys.count > 1 else { return }
    var sum = 0.0
    pace = [0]
    for i in 1..<keys.count {
      sum += legs.isEmpty ? keys[i - 1].distance(keys[i]) : Self.length(legs[i - 1])
      pace.append(sum)
    }
    pace = sum > 0 ? pace.map { $0 / sum } : (0..<keys.count).map { Double($0) / Double(keys.count - 1) }
  }
  private static func length(_ leg: [CGPoint]) -> Double {
    zip(leg, leg.dropFirst()).reduce(0) { $0 + hypot(Double($1.1.x - $1.0.x), Double($1.1.y - $1.0.y)) }
  }
  /// The point a fraction of the way along one flattened leg, by length.
  private static func along(_ leg: [CGPoint], _ f: Double) -> (CGPoint, Double) {
    let want = length(leg) * f
    var run = 0.0, angle = 0.0
    for (a, b) in zip(leg, leg.dropFirst()) {
      let dx = Double(b.x - a.x), dy = Double(b.y - a.y), d = hypot(dx, dy)
      if d > 0 { angle = atan2(dy, dx) }
      if d > 0, run + d >= want {
        let u = CGFloat((want - run) / d)
        return (CGPoint(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u), angle)
      }
      run += d
    }
    return (leg.last ?? .zero, angle)
  }

  override func apply(_ p: Double, to layer: CALayer, span: Double) {
    prepare()
    guard let keys, let first = keys.first else { return }
    let n = keys.count
    if calculationMode == .discrete {
      // One more time than values: each value is held from its own time to the next one.
      let times = keyTimes?.map(\.doubleValue) ?? (0...n).map { Double($0) / Double(n) }
      let i = (times.prefix(n).lastIndex { $0 <= p + 1e-9 } ?? 0)
      return store(keys[i], on: layer)
    }
    guard n > 1 else { return store(first, on: layer) }
    var times = (0..<n).map { Double($0) / Double(n - 1) }
    if !pace.isEmpty {
      times = pace
    } else if let given = keyTimes?.map(\.doubleValue), given.count == n {
      times = given
    }
    if p <= times[0] { return store(first, on: layer) }
    if p >= times[n - 1] { return place(n - 2, 1, keys, layer) }
    let i = times.dropLast().lastIndex { $0 <= p } ?? 0
    let d = times[i + 1] - times[i]
    var f = d > 0 ? (p - times[i]) / d : 1
    if let curves = timingFunctions, i < curves.count { f = curves[i]._solve(f) }
    place(i, f, keys, layer)
  }
  private func place(_ i: Int, _ f: Double, _ keys: [AnimValue], _ layer: CALayer) {
    if !legs.isEmpty {
      let (point, angle) = Self.along(legs[i], f)
      store(.init(point: point), on: layer)
      if let rotationMode {
        let turn = angle + (rotationMode == .rotateAutoReverse ? .pi : 0)
        layer.transform = CATransform3DConcat(
          CATransform3DMakeRotation(CGFloat(turn), 0, 0, 1), layer.transform)
      }
      return
    }
    guard calculationMode == .cubic || calculationMode == .cubicPaced else {
      return store(keys[i].mixed(keys[i + 1], f), on: layer)
    }
    // Catmull-Rom, as Core Animation uses with zero tension, continuity and bias.
    let a = keys[max(0, i - 1)], b = keys[i], c = keys[i + 1], d = keys[min(keys.count - 1, i + 2)]
    guard let v = AnimValue.spline(a, b, c, d, f) else { return store(b.mixed(c, f), on: layer) }
    store(v, on: layer)
  }
}

open class CAAnimationGroup: CAAnimation {
  public var animations: [CAAnimation]?
  override func _clone() -> CAAnimation {
    let c = super._clone() as! CAAnimationGroup
    c.animations = animations?.map { $0._clone() }
    return c
  }
  override func apply(_ p: Double, to layer: CALayer, span: Double) {
    for a in animations ?? [] {
      let own = a.duration > 0 ? a.duration : span
      switch a.phase(at: p * span, fallback: span) {
      case .active(let q): a.apply(q, to: layer, span: own)
      case .after(let q?): a.apply(q, to: layer, span: own)
      default: break
      }
    }
  }
}

public struct CATransitionType: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let fade = Self(rawValue: "fade")
  public static let moveIn = Self(rawValue: "moveIn")
  public static let push = Self(rawValue: "push")
  public static let reveal = Self(rawValue: "reveal")
}
public struct CATransitionSubtype: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let fromRight = Self(rawValue: "fromRight")
  public static let fromLeft = Self(rawValue: "fromLeft")
  public static let fromTop = Self(rawValue: "fromTop")
  public static let fromBottom = Self(rawValue: "fromBottom")
}

open class CATransition: CAAnimation {
  public var type = CATransitionType.fade
  public var subtype: CATransitionSubtype?
  public var startProgress: Float = 0
  public var endProgress: Float = 1
  /// The layer as the last frame showed it.
  var before: RenderNode?
  var progress: Double?

  override func _clone() -> CAAnimation {
    let c = super._clone() as! CATransition
    c.type = type
    c.subtype = subtype
    c.startProgress = startProgress
    c.endProgress = endProgress
    return c
  }
}

// MARK: - Values

/// A value in the form that can be interpolated, and converted back to what the layer stores.
struct AnimValue {
  enum Kind { case scalar, point, size, rect, transform, color, scalars, colors, path(CGPath), object(Any) }
  var kind: Kind
  var v = [Double]()

  init(kind: Kind, _ v: [Double] = []) { (self.kind, self.v) = (kind, v) }
  init(point p: CGPoint) { self.init(kind: .point, [Double(p.x), Double(p.y)]) }

  static func number(_ any: Any) -> Double? {
    switch any {
    case let x as CGFloat: return Double(x)
    case let x as Double: return x
    case let x as Float: return Double(x)
    case let x as Int: return Double(x)
    case let x as Bool: return x ? 1 : 0
    case let x as NSNumber: return x.doubleValue
    case let x as any BinaryInteger: return Double(Int(x))
    default: return nil
    }
  }
  private static func rgba(_ c: CGColor) -> [Double] {
    let s = c.sRGBA
    return [Double(s.x), Double(s.y), Double(s.z), Double(s.w)]
  }

  init?(_ any: Any) {
    if let n = Self.number(any) {
      self.init(kind: .scalar, [n])
      return
    }
    switch any {
    case let p as CGPoint: self.init(point: p)
    case let s as CGSize: self.init(kind: .size, [Double(s.width), Double(s.height)])
    case let r as CGRect:
      self.init(kind: .rect, [Double(r.minX), Double(r.minY), Double(r.width), Double(r.height)])
    case let t as CATransform3D: self.init(kind: .transform, t.flat.map { Double($0) })
    case let t as CGAffineTransform:
      self.init(kind: .transform, CATransform3DMakeAffineTransform(t).flat.map { Double($0) })
    case let p as CGPath: self.init(kind: .path(p))
    case let c as CGColorConvertible: self.init(kind: .color, Self.rgba(c.cgColor))
    case let a as [Any] where !a.isEmpty:
      let n = a.compactMap(Self.number)
      if n.count == a.count {
        self.init(kind: .scalars, n)
      } else {
        let c = a.compactMap { ($0 as? CGColorConvertible)?.cgColor }
        guard c.count == a.count else { return nil }
        self.init(kind: .colors, c.flatMap(Self.rgba))
      }
    default: self.init(kind: .object(any))
    }
  }

  private static func color(_ s: ArraySlice<Double>) -> CGColor {
    let b = s.startIndex
    return CGColor(red: CGFloat(s[b]), green: CGFloat(s[b + 1]), blue: CGFloat(s[b + 2]), alpha: CGFloat(s[b + 3]))
  }
  var any: Any {
    switch kind {
    case .scalar: return CGFloat(v[0])
    case .point: return CGPoint(x: v[0], y: v[1])
    case .size: return CGSize(width: v[0], height: v[1])
    case .rect: return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
    case .transform:
      var t = CATransform3DIdentity
      t.flat = v.map { CGFloat($0) }
      return t
    case .color: return Self.color(v[...])
    case .scalars: return v.map { NSNumber(value: $0) }
    case .colors: return stride(from: 0, to: v.count, by: 4).map { Self.color(v[$0..<$0 + 4]) }
    case .path(let p): return p
    case .object(let o): return o
    }
  }

  func mixed(_ o: AnimValue, _ f: Double) -> AnimValue {
    switch (kind, o.kind) {
    case (.path(let a), .path(let b)):
      guard let p = a._mixed(b, CGFloat(f)) else { return f < 1 ? self : o }
      return AnimValue(kind: .path(p))
    case (.object, _), (_, .object): return f < 0.5 ? self : o
    case (.transform, .transform):
      guard f != 0 else { return self }
      guard f != 1 else { return o }
      var a = CATransform3DIdentity, b = a
      a.flat = v.map { CGFloat($0) }
      b.flat = o.v.map { CGFloat($0) }
      var p = TransformParts(a)
      let q = TransformParts(b), g = CGFloat(f)
      func m(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * g }
      func turn(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        var d = (y - x).truncatingRemainder(dividingBy: 2 * .pi)
        if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
        return x + d * g
      }
      p.translation = (m(p.translation.x, q.translation.x), m(p.translation.y, q.translation.y), m(p.translation.z, q.translation.z))
      p.rotation = (turn(p.rotation.x, q.rotation.x), turn(p.rotation.y, q.rotation.y), turn(p.rotation.z, q.rotation.z))
      p.scale = (m(p.scale.x, q.scale.x), m(p.scale.y, q.scale.y), m(p.scale.z, q.scale.z))
      p.shear = (m(p.shear.xy, q.shear.xy), m(p.shear.xz, q.shear.xz), m(p.shear.yz, q.shear.yz))
      p.perspective = (
        m(p.perspective.x, q.perspective.x), m(p.perspective.y, q.perspective.y),
        m(p.perspective.z, q.perspective.z), m(p.perspective.w, q.perspective.w)
      )
      return AnimValue(kind: .transform, p.matrix.flat.map { Double($0) })
    default:
      guard v.count == o.v.count else { return f < 1 ? self : o }
      return AnimValue(kind: kind, zip(v, o.v).map { $0 + ($1 - $0) * f })
    }
  }
  /// Sums, except that transforms are concatenated.
  func adding(_ o: AnimValue) -> AnimValue {
    if case .transform = kind, case .transform = o.kind {
      var a = CATransform3DIdentity, b = a
      a.flat = v.map { CGFloat($0) }
      b.flat = o.v.map { CGFloat($0) }
      return AnimValue(kind: .transform, CATransform3DConcat(b, a).flat.map { Double($0) })
    }
    guard v.count == o.v.count, !v.isEmpty else { return o }
    return AnimValue(kind: kind, zip(v, o.v).map { $0 + $1 })
  }
  func scaled(_ f: Double) -> AnimValue { AnimValue(kind: kind, v.map { $0 * f }) }
  func distance(_ o: AnimValue) -> Double {
    guard v.count == o.v.count, !v.isEmpty else { return 1 }
    return zip(v, o.v).reduce(0) { $0 + ($1.1 - $1.0) * ($1.1 - $1.0) }.squareRoot()
  }
  static func spline(_ a: AnimValue, _ b: AnimValue, _ c: AnimValue, _ d: AnimValue, _ t: Double) -> AnimValue? {
    let n = b.v.count
    guard n > 0, a.v.count == n, c.v.count == n, d.v.count == n else { return nil }
    return AnimValue(kind: b.kind, (0..<n).map { i in
      let p0 = a.v[i], p1 = b.v[i], p2 = c.v[i], p3 = d.v[i]
      let m1 = (p2 - p0) / 2, m2 = (p3 - p1) / 2, t2 = t * t, t3 = t2 * t
      return (2 * t3 - 3 * t2 + 1) * p1 + (t3 - 2 * t2 + t) * m1 + (3 * t2 - 2 * t3) * p2 + (t3 - t2) * m2
    })
  }
}

extension CGPath {
  struct Piece {
    var type: CGPathElementType
    var points: [CGPoint]
  }
  var _pieces: [Piece] {
    var out = [Piece]()
    applyWithBlock { e in
      let n: Int
      switch e.pointee.type {
      case .moveToPoint, .addLineToPoint: n = 1
      case .addQuadCurveToPoint: n = 2
      case .addCurveToPoint: n = 3
      default: n = 0
      }
      out.append(Piece(type: e.pointee.type, points: (0..<n).map { e.pointee.points[$0] }))
    }
    return out
  }
  /// Each drawn segment as a polyline.
  func _legs() -> [[CGPoint]] {
    var legs = [[CGPoint]](), at = CGPoint.zero, start = CGPoint.zero
    for e in _pieces {
      switch e.type {
      case .moveToPoint:
        at = e.points[0]
        start = at
      case .addLineToPoint:
        legs.append([at, e.points[0]])
        at = e.points[0]
      case .addQuadCurveToPoint:
        let (a, b, c) = (at, e.points[0], e.points[1])
        legs.append((0...24).map {
          let t = CGFloat($0) / 24, u = 1 - t
          return CGPoint(
            x: u * u * a.x + 2 * u * t * b.x + t * t * c.x, y: u * u * a.y + 2 * u * t * b.y + t * t * c.y)
        })
        at = c
      case .addCurveToPoint:
        let (a, b, c, d) = (at, e.points[0], e.points[1], e.points[2])
        legs.append((0...24).map {
          let t = CGFloat($0) / 24, u = 1 - t
          let w = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
          let x = w.0 * a.x + w.1 * b.x + w.2 * c.x + w.3 * d.x
          let y = w.0 * a.y + w.1 * b.y + w.2 * c.y + w.3 * d.y
          return CGPoint(x: x, y: y)
        })
        at = d
      default:
        if at != start { legs.append([at, start]) }
        at = start
      }
    }
    return legs
  }
  /// Nil when the two paths are built from different elements.
  func _mixed(_ o: CGPath, _ f: CGFloat) -> CGPath? {
    if f <= 0 { return self }
    if f >= 1 { return o }
    let a = _pieces, b = o._pieces
    guard a.count == b.count, zip(a, b).allSatisfy({ $0.type == $1.type }) else { return nil }
    let out = CGMutablePath()
    for (p, q) in zip(a, b) {
      let m = zip(p.points, q.points).map { CGPoint(x: $0.x + ($1.x - $0.x) * f, y: $0.y + ($1.y - $0.y) * f) }
      switch p.type {
      case .moveToPoint: out.move(to: m[0])
      case .addLineToPoint: out.addLine(to: m[0])
      case .addQuadCurveToPoint: out.addQuadCurve(to: m[1], control: m[0])
      case .addCurveToPoint: out.addCurve(to: m[2], control1: m[0], control2: m[1])
      default: out.closeSubpath()
      }
    }
    return out
  }
}

public let kCATransition = "transition"
