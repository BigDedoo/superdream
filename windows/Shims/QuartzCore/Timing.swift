import Foundation
import Synchronization
#if os(Windows)
import WinSDK
#else
import Glibc
#endif

/// Stand-in for the Objective-C selector: a closure that receives the target and the sender.
public struct Selector {
  public let action: (AnyObject, Any?) -> Void
  public init(_ action: @escaping (AnyObject, Any?) -> Void) { self.action = action }
  public init(action: @escaping (AnyObject, Any?) -> Void) { self.action = action }
}

#if os(Windows)
private let counterRate: Double = {
  var f = LARGE_INTEGER()
  QueryPerformanceFrequency(&f)
  return Double(f.QuadPart)
}()
#endif

// The audio thread reads the clock while the main thread sets it, so both values are atomic. NaN stands for nil.
private let frozen = Atomic<UInt64>(Double.nan.bitPattern)
private let ahead = Atomic<UInt64>(0)

/// Tests may freeze the media clock. Nil follows the performance counter, or CLOCK_MONOTONIC.
public var _caMediaTimeOverride: Double? {
  get {
    let t = Double(bitPattern: frozen.load(ordering: .relaxed))
    return t.isNaN ? nil : t
  }
  set { frozen.store((newValue ?? .nan).bitPattern, ordering: .relaxed) }
}
/// Seconds that the media clock is ahead of the system's. A host that adds to it runs the program faster.
public var _caMediaTimeOffset: Double {
  get { Double(bitPattern: ahead.load(ordering: .relaxed)) }
  set { ahead.store(newValue.bitPattern, ordering: .relaxed) }
}

public func CACurrentMediaTime() -> CFTimeInterval {
  if let t = _caMediaTimeOverride { return t }
  #if os(Windows)
  var c = LARGE_INTEGER()
  QueryPerformanceCounter(&c)
  return Double(c.QuadPart) / counterRate + _caMediaTimeOffset
  #else
  var t = timespec()
  clock_gettime(CLOCK_MONOTONIC, &t)
  return Double(t.tv_sec) + Double(t.tv_nsec) * 1e-9 + _caMediaTimeOffset
  #endif
}

public struct CAMediaTimingFillMode: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let forwards = Self(rawValue: "forwards")
  public static let backwards = Self(rawValue: "backwards")
  public static let both = Self(rawValue: "both")
  public static let removed = Self(rawValue: "removed")
}

public struct CAMediaTimingFunctionName: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let linear = Self(rawValue: "linear")
  public static let easeIn = Self(rawValue: "easeIn")
  public static let easeOut = Self(rawValue: "easeOut")
  public static let easeInEaseOut = Self(rawValue: "easeInEaseOut")
  public static let `default` = Self(rawValue: "default")
}

public final class CAMediaTimingFunction: NSObject {
  let x1, y1, x2, y2: Double
  public init(controlPoints c1x: Float, _ c1y: Float, _ c2x: Float, _ c2y: Float) {
    (x1, y1, x2, y2) = (Double(c1x), Double(c1y), Double(c2x), Double(c2y))
  }
  public convenience init(name: CAMediaTimingFunctionName) {
    switch name {
    case .linear: self.init(controlPoints: 0, 0, 1, 1)
    case .easeIn: self.init(controlPoints: 0.42, 0, 1, 1)
    case .easeOut: self.init(controlPoints: 0, 0, 0.58, 1)
    case .easeInEaseOut: self.init(controlPoints: 0.42, 0, 0.58, 1)
    default: self.init(controlPoints: 0.25, 0.1, 0.25, 1)
    }
  }
  public func getControlPoint(at index: Int, values: UnsafeMutablePointer<Float>) {
    let p = [(0, 0), (x1, y1), (x2, y2), (1, 1)][index]
    values[0] = Float(p.0)
    values[1] = Float(p.1)
  }
  /// Progress for a normalised time. Solves the Bézier's x by Newton's method, then bisection.
  public func _solve(_ x: Double) -> Double {
    if x <= 0 { return 0 }
    if x >= 1 { return 1 }
    if x1 == y1 && x2 == y2 { return x }
    func bez(_ a: Double, _ b: Double, _ t: Double) -> Double {
      let u = 1 - t
      return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t
    }
    func slope(_ a: Double, _ b: Double, _ t: Double) -> Double {
      let u = 1 - t
      return 3 * u * u * a + 6 * u * t * (b - a) + 3 * t * t * (1 - b)
    }
    var t = x
    for _ in 0..<8 {
      let e = bez(x1, x2, t) - x
      if abs(e) < 1e-7 { return bez(y1, y2, t) }
      let d = slope(x1, x2, t)
      if abs(d) < 1e-6 { break }
      t -= e / d
    }
    var lo = 0.0, hi = 1.0
    t = x
    for _ in 0..<40 {
      if bez(x1, x2, t) < x { lo = t } else { hi = t }
      t = (lo + hi) / 2
    }
    return bez(y1, y2, t)
  }
}

public protocol CAMediaTiming {
  var beginTime: CFTimeInterval { get set }
  var duration: CFTimeInterval { get set }
  var speed: Float { get set }
  var timeOffset: CFTimeInterval { get set }
  var repeatCount: Float { get set }
  var repeatDuration: CFTimeInterval { get set }
  var autoreverses: Bool { get set }
  var fillMode: CAMediaTimingFillMode { get set }
}

public struct CAFrameRateRange: Equatable, Sendable {
  public var minimum: Float
  public var maximum: Float
  public var preferred: Float?
  public init(minimum: Float, maximum: Float, preferred: Float? = nil) {
    (self.minimum, self.maximum, self.preferred) = (minimum, maximum, preferred)
  }
  public init(minimum: Float, maximum: Float, __preferred: Float) {
    (self.minimum, self.maximum, self.preferred) = (minimum, maximum, __preferred)
  }
  public static let `default` = CAFrameRateRange(minimum: 0, maximum: 0, preferred: 0)
}

// MARK: - Display link

/// Driven by the host's frame loop through `CADisplayLink._fire`. As on iOS, a running link keeps its target.
public final class CADisplayLink: NSObject {
  private var target: AnyObject?
  private let selector: Selector
  private var due: Double?
  private var added = false
  public private(set) var timestamp: CFTimeInterval = 0
  public private(set) var targetTimestamp: CFTimeInterval = 0
  public private(set) var duration: CFTimeInterval = 1 / 60
  public var isPaused = false { didSet { if isPaused { due = nil } } }
  public var preferredFramesPerSecond = 0 { didSet { due = nil } }
  public var preferredFrameRateRange = CAFrameRateRange.default { didSet { due = nil } }

  nonisolated(unsafe) private static var links = [CADisplayLink]()

  public init(target: Any, selector: Selector) {
    self.target = target as AnyObject
    self.selector = selector
  }
  public func add(to runloop: RunLoop, forMode mode: RunLoop.Mode) {
    guard !added, target != nil else { return }
    added = true
    Self.links.append(self)
  }
  public func remove(from runloop: RunLoop, forMode mode: RunLoop.Mode) {
    added = false
    Self.links.removeAll { $0 === self }
  }
  public func invalidate() {
    added = false
    Self.links.removeAll { $0 === self }
    target = nil
  }
  private func rate(_ display: Double) -> Double {
    let wanted = Double(preferredFrameRateRange.preferred ?? preferredFrameRateRange.maximum)
    let asked = wanted > 0 ? wanted : Double(preferredFramesPerSecond)
    return asked > 0 ? min(asked, display) : display
  }
  private func step(_ now: Double, _ refresh: Double) {
    guard !isPaused, let target else { return }
    let interval = 1 / rate(1 / refresh)
    // A slower link skips refreshes, yet keeps its average rate on any display.
    if let next = due {
      if now < next - refresh * 0.5 { return }
      due = next + interval < now - interval ? now + interval : next + interval
    } else {
      due = now + interval
    }
    timestamp = now
    duration = refresh
    targetTimestamp = now + interval
    selector.action(target, self)
  }
  /// Called once per display refresh by the host window.
  public static func _fire(at now: Double, refresh: Double) {
    for link in links where link.added { link.step(now, refresh) }
  }
  public static var _active: Bool { links.contains { !$0.isPaused } }
}

// MARK: - Transactions

/// Counts the animations that a transaction started. Its block runs once all of them have ended.
final class CompletionGroup {
  var block: (() -> Void)?
  var pending = 0
  var closed = false
  init(_ block: @escaping () -> Void) { self.block = block }
  func enter() { pending += 1 }
  func leave() {
    pending -= 1
    settle()
  }
  func settle() {
    guard closed, pending == 0, let b = block else { return }
    block = nil
    b()
  }
}

public class CATransaction: NSObject {
  struct Frame {
    var disabled: Bool
    var duration: Double?
    var timing: CAMediaTimingFunction?
    var group: CompletionGroup?
    var groups = [CompletionGroup]()
  }
  nonisolated(unsafe) static var stack = [Frame]()
  nonisolated(unsafe) static var base = Frame(disabled: false)
  static var top: Frame {
    get { stack.last ?? base }
    set { if stack.isEmpty { base = newValue } else { stack[stack.count - 1] = newValue } }
  }

  public class func begin() {
    let t = top
    stack.append(Frame(disabled: t.disabled, duration: t.duration, timing: t.timing, group: nil))
  }
  public class func commit() {
    guard let t = stack.popLast() else { return flush() }
    for g in t.groups {
      g.closed = true
      g.settle()
    }
  }
  /// Ends the implicit transaction that every run loop turn has.
  public class func flush() {
    let t = base
    base = Frame(disabled: false)
    for g in t.groups {
      g.closed = true
      g.settle()
    }
  }
  public class func setDisableActions(_ flag: Bool) { top.disabled = flag }
  public class func disableActions() -> Bool { top.disabled }
  public class func setAnimationDuration(_ dur: CFTimeInterval) { top.duration = dur }
  public class func animationDuration() -> CFTimeInterval { top.duration ?? 0.25 }
  public class func setAnimationTimingFunction(_ function: CAMediaTimingFunction?) { top.timing = function }
  public class func animationTimingFunction() -> CAMediaTimingFunction? { top.timing }
  public class func setCompletionBlock(_ block: (() -> Void)?) {
    if let old = top.group {
      old.closed = true
      old.settle()
    }
    guard let block else { top.group = nil; return }
    let g = CompletionGroup(block)
    top.group = g
    top.groups.append(g)
  }
  public class func completionBlock() -> (() -> Void)? { top.group?.block }
  /// Every open group that a new animation belongs to, outermost first.
  static var openGroups: [CompletionGroup] {
    stack.isEmpty ? base.group.map { [$0] } ?? [] : stack.compactMap(\.group)
  }
  public class func lock() {}
  public class func unlock() {}
}
