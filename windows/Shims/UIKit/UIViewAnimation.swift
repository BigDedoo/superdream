import Foundation

extension UIView {
  public struct AnimationOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let layoutSubviews = Self(rawValue: 1)
    public static let allowUserInteraction = Self(rawValue: 1 << 1)
    public static let beginFromCurrentState = Self(rawValue: 1 << 2)
    public static let `repeat` = Self(rawValue: 1 << 3)
    public static let autoreverse = Self(rawValue: 1 << 4)
    public static let overrideInheritedDuration = Self(rawValue: 1 << 5)
    public static let overrideInheritedCurve = Self(rawValue: 1 << 6)
    public static let allowAnimatedContent = Self(rawValue: 1 << 7)
    public static let showHideTransitionViews = Self(rawValue: 1 << 8)
    public static let overrideInheritedOptions = Self(rawValue: 1 << 9)
    public static let curveEaseInOut = Self([])
    public static let curveEaseIn = Self(rawValue: 1 << 16)
    public static let curveEaseOut = Self(rawValue: 2 << 16)
    public static let curveLinear = Self(rawValue: 3 << 16)
    public static let transitionFlipFromLeft = Self(rawValue: 1 << 20)
    public static let transitionFlipFromRight = Self(rawValue: 2 << 20)
    public static let transitionCurlUp = Self(rawValue: 3 << 20)
    public static let transitionCurlDown = Self(rawValue: 4 << 20)
    public static let transitionCrossDissolve = Self(rawValue: 5 << 20)
    public static let transitionFlipFromTop = Self(rawValue: 6 << 20)
    public static let transitionFlipFromBottom = Self(rawValue: 7 << 20)
    public static let preferredFramesPerSecond60 = Self(rawValue: 3 << 24)
    public static let preferredFramesPerSecond30 = Self(rawValue: 7 << 24)
    var curve: CAMediaTimingFunctionName {
      switch rawValue >> 16 & 3 {
      case 1: .easeIn
      case 2: .easeOut
      case 3: .linear
      default: .easeInEaseOut
      }
    }
  }
  public enum AnimationCurve: Int, Sendable { case easeInOut, easeIn, easeOut, linear }

  nonisolated(unsafe) private static var enabled = true
  public class var areAnimationsEnabled: Bool { enabled }
  public class func setAnimationsEnabled(_ on: Bool) { enabled = on }
  public class func performWithoutAnimation(_ actions: () -> Void) {
    let was = enabled
    enabled = false
    defer { enabled = was }
    actions()
  }
  public class var inheritedAnimationDuration: TimeInterval { AnimationBlock.current?.duration ?? 0 }

  public class func animate(withDuration duration: TimeInterval, animations: @escaping () -> Void) {
    run(AnimationBlock(duration, 0, []), animations, nil)
  }
  public class func animate(
    withDuration duration: TimeInterval, animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil
  ) { run(AnimationBlock(duration, 0, []), animations, completion) }
  public class func animate(
    withDuration duration: TimeInterval, delay: TimeInterval, options: AnimationOptions = [], animations: @escaping () -> Void,
    completion: ((Bool) -> Void)? = nil
  ) { run(AnimationBlock(duration, delay, options), animations, completion) }
  public class func animate(
    withDuration duration: TimeInterval, delay: TimeInterval, usingSpringWithDamping ratio: CGFloat,
    initialSpringVelocity velocity: CGFloat, options: AnimationOptions = [], animations: @escaping () -> Void,
    completion: ((Bool) -> Void)? = nil
  ) {
    // The frequency at which the swing has died down to a thousandth by the end.
    let z = Double(min(1, max(0.01, ratio))), settle = z >= 0.999 ? 9.23 : -log(0.001 * (1 - z * z).squareRoot()) / z
    let w = settle / max(0.001, duration)
    run(AnimationBlock(duration, delay, options, spring: (w * w, 2 * z * w, velocity)), animations, completion)
  }
  public class func animate(
    springDuration duration: TimeInterval = 0.5, bounce: CGFloat = 0, initialSpringVelocity velocity: CGFloat = 0, delay: TimeInterval = 0,
    options: AnimationOptions = [], animations: () -> Void, completion: ((Bool) -> Void)? = nil
  ) {
    let w = 2 * Double.pi / max(0.001, duration), z = bounce >= 0 ? 1 - Double(bounce) : 1 / (1 + Double(bounce))
    let s = CASpringAnimation()
    (s.stiffness, s.damping, s.initialVelocity) = (CGFloat(w * w), CGFloat(2 * z * w), velocity)
    run(AnimationBlock(s.settlingDuration, delay, options, spring: (w * w, 2 * z * w, velocity)), animations, completion)
  }
  private class func run(_ b: AnimationBlock, _ body: () -> Void, _ completion: ((Bool) -> Void)?) {
    guard enabled, b.duration > 0 || b.delay > 0 else {
      performWithoutAnimation(body)
      // Runs after the caller's own code, as UIKit's does.
      if let completion { RunLoop.main.perform(inModes: [.common]) { completion(true) } }
      return
    }
    b.inherit(AnimationBlock.current)
    let outer = AnimationBlock.current
    CATransaction.begin()
    var inside = true
    CATransaction.setCompletionBlock {
      guard let completion else { return }
      // With nothing to animate this runs at once, which a caller would not expect.
      if inside { RunLoop.main.perform(inModes: [.common]) { completion(true) } } else { completion(b.finished) }
    }
    AnimationBlock.current = b
    body()
    AnimationBlock.current = outer
    CATransaction.commit()
    inside = false
  }

  // MARK: Keyframes

  public struct KeyframeAnimationOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let layoutSubviews = Self(rawValue: 1)
    public static let allowUserInteraction = Self(rawValue: 2)
    public static let beginFromCurrentState = Self(rawValue: 4)
    public static let `repeat` = Self(rawValue: 8)
    public static let autoreverse = Self(rawValue: 16)
    public static let calculationModeLinear = Self([])
    public static let calculationModeDiscrete = Self(rawValue: 1 << 10)
    public static let calculationModeCubic = Self(rawValue: 3 << 10)
  }
  /// Each keyframe runs as an animation of its own part of the time.
  public class func animateKeyframes(
    withDuration duration: TimeInterval, delay: TimeInterval, options: KeyframeAnimationOptions = [], animations: @escaping () -> Void,
    completion: ((Bool) -> Void)? = nil
  ) {
    let b = AnimationBlock(duration, delay, AnimationOptions(rawValue: options.rawValue & 31).union(.curveLinear))
    b.isKeyframes = true
    run(b, animations, completion)
  }
  public class func addKeyframe(
    withRelativeStartTime start: Double, relativeDuration: Double, animations: @escaping () -> Void
  ) {
    guard let b = AnimationBlock.current, b.isKeyframes else { return animations() }
    let k = AnimationBlock(b.duration * relativeDuration, b.delay + b.duration * start, b.options)
    k.part = true
    AnimationBlock.current = k
    animations()
    AnimationBlock.current = b
  }

  // MARK: Transitions

  public class func transition(
    with view: UIView, duration: TimeInterval, options: AnimationOptions = [], animations: (() -> Void)?, completion: ((Bool) -> Void)? = nil
  ) {
    guard enabled, duration > 0, view.window != nil else {
      animations?()
      if let completion { RunLoop.main.perform(inModes: [.common]) { completion(true) } }
      return
    }
    let t = CATransition()
    t.duration = duration
    t.timingFunction = CAMediaTimingFunction(name: options.curve)
    let b = AnimationBlock(duration, 0, options)
    t._finishedFlag = { if !$0 { b.finished = false } }
    CATransaction.begin()
    CATransaction.setCompletionBlock { completion?(b.finished) }
    view.layer.add(t, forKey: kCATransition)
    if options.contains(.allowAnimatedContent) { run(b, animations ?? {}, nil) } else { performWithoutAnimation { animations?() } }
    CATransaction.commit()
  }
  public class func transition(
    from: UIView, to: UIView, duration: TimeInterval, options: AnimationOptions = [], completion: ((Bool) -> Void)? = nil
  ) {
    guard let up = from.superview else { completion?(true); return }
    transition(with: up, duration: duration, options: options, animations: {
      if options.contains(.showHideTransitionViews) {
        from.isHidden = true
        to.isHidden = false
      } else {
        up.insertSubview(to, aboveSubview: from)
        from.removeFromSuperview()
      }
    }, completion: completion)
  }
}


/// The settings of a running UIView.animate call. Layers ask for them as their values change.
final class AnimationBlock {
  nonisolated(unsafe) static var current: AnimationBlock?
  var duration, delay: Double
  var options: UIView.AnimationOptions
  var spring: (stiffness: Double, damping: Double, velocity: CGFloat)?
  var timing: CAMediaTimingFunction?
  var finished = true, isKeyframes = false, part = false
  init(
    _ duration: Double, _ delay: Double, _ options: UIView.AnimationOptions,
    spring: (stiffness: Double, damping: Double, velocity: CGFloat)? = nil
  ) { (self.duration, self.delay, self.options, self.spring) = (duration, delay, options, spring) }

  func inherit(_ outer: AnimationBlock?) {
    guard let outer else { return }
    if !options.contains(.overrideInheritedDuration) { (duration, delay) = (outer.duration, delay + outer.delay) }
    if !options.contains(.overrideInheritedCurve) {
      spring = outer.spring
      timing = outer.timing
      options = UIView.AnimationOptions(rawValue: options.rawValue & ~(3 << 16) | outer.options.rawValue & 3 << 16)
    }
  }
  private static let keys: Set<String> = [
    "bounds", "position", "zPosition", "anchorPoint", "transform", "sublayerTransform", "opacity", "backgroundColor", "cornerRadius",
    "borderWidth", "borderColor", "shadowColor", "shadowOpacity", "shadowOffset", "shadowRadius", "contentsRect", "path", "fillColor",
    "strokeColor", "strokeStart", "strokeEnd", "lineWidth", "colors", "locations", "startPoint", "endPoint",
  ]
  func action(for layer: CALayer, _ key: String) -> CAAction? {
    guard Self.keys.contains(key) else { return nil }
    let a: CABasicAnimation
    if let spring {
      let s = CASpringAnimation(keyPath: key)
      (s.stiffness, s.damping, s.initialVelocity) = (CGFloat(spring.stiffness), CGFloat(spring.damping), spring.velocity)
      a = s
    } else {
      a = CABasicAnimation(keyPath: key)
      a.timingFunction = timing ?? CAMediaTimingFunction(name: options.curve)
    }
    let moving = layer.animation(forKey: key) != nil
    // Starting from what is on screen keeps a redirected animation from jumping.
    a.fromValue = (moving && !part ? layer.presentation() ?? layer : layer).value(forKeyPath: key)
    a.duration = max(1e-4, duration)
    if delay > 0 {
      a.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
      a.fillMode = .backwards
    }
    if options.contains(.repeat) { a.repeatCount = .infinity }
    a.autoreverses = options.contains(.autoreverse)
    a._finishedFlag = { [weak self] in if !$0 { self?.finished = false } }
    return KeyedAction(a, part ? "\(key)#\(delay)" : key)
  }
}
/// Adds an animation under a key of its own choosing.
private final class KeyedAction: CAAction {
  let animation: CAAnimation, key: String
  init(_ a: CAAnimation, _ k: String) { (animation, key) = (a, k) }
  func run(forKey event: String, object anObject: Any, arguments dict: [AnyHashable: Any]?) {
    (anObject as? CALayer)?.add(animation, forKey: key)
  }
}

// MARK: - Property animator

public enum UIViewAnimatingState: Int, Sendable { case inactive, active, stopped }
public enum UIViewAnimatingPosition: Int, Sendable { case end, start, current }
public protocol UITimingCurveProvider {}
public final class UICubicTimingParameters: NSObject, UITimingCurveProvider {
  let curve: CAMediaTimingFunction
  public init(animationCurve c: UIView.AnimationCurve) {
    curve = CAMediaTimingFunction(name: [.easeInEaseOut, .easeIn, .easeOut, .linear][c.rawValue])
  }
  public init(controlPoint1 a: CGPoint, controlPoint2 b: CGPoint) {
    curve = CAMediaTimingFunction(controlPoints: Float(a.x), Float(a.y), Float(b.x), Float(b.y))
  }
}
/// Runs to its end, and can be stopped. Scrubbing and reversing are not provided.
@preconcurrency @MainActor public final class UIViewPropertyAnimator: NSObject {
  public let duration: TimeInterval
  private let timing: CAMediaTimingFunction
  private var bodies = [() -> Void](), ends = [(UIViewAnimatingPosition) -> Void]()
  public private(set) var state = UIViewAnimatingState.inactive
  public var isRunning: Bool { state == .active }
  public init(duration: TimeInterval, curve: UIView.AnimationCurve, animations: (() -> Void)? = nil) {
    (self.duration, timing) = (duration, UICubicTimingParameters(animationCurve: curve).curve)
    if let animations { bodies.append(animations) }
  }
  public func addAnimations(_ a: @escaping () -> Void) { bodies.append(a) }
  public func addCompletion(_ c: @escaping (UIViewAnimatingPosition) -> Void) { ends.append(c) }
  public func startAnimation() { startAnimation(afterDelay: 0) }
  public func startAnimation(afterDelay delay: TimeInterval) {
    guard state == .inactive else { return }
    state = .active
    let b = AnimationBlock(duration, delay, [])
    b.timing = timing
    let outer = AnimationBlock.current
    CATransaction.begin()
    CATransaction.setCompletionBlock { [self] in
      guard state == .active else { return }
      state = .inactive
      for e in ends { e(.end) }
    }
    AnimationBlock.current = b
    for f in bodies { f() }
    AnimationBlock.current = outer
    CATransaction.commit()
  }
  public func stopAnimation(_ withoutFinishing: Bool) { state = withoutFinishing ? .inactive : .stopped }
}
