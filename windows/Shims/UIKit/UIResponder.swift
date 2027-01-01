import Foundation

/// Accessibility properties, which Apple hangs on NSObject, live here and on UIAccessibilityElement.
/// They are kept for the game to read back. No screen reader is attached on Windows.
@preconcurrency @MainActor open class UIResponder: NSObject {
  public override init() { super.init() }

  open var next: UIResponder? { nil }
  open var canBecomeFirstResponder: Bool { false }
  open var canResignFirstResponder: Bool { true }
  static weak var first: UIResponder?
  public var isFirstResponder: Bool { Self.first === self }
  @discardableResult open func becomeFirstResponder() -> Bool {
    guard canBecomeFirstResponder else { return false }
    if let old = Self.first, old !== self, !old.resignFirstResponder() { return false }
    Self.first = self
    return true
  }
  @discardableResult open func resignFirstResponder() -> Bool {
    if isFirstResponder { Self.first = nil }
    return true
  }
  open func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) { next?.touchesBegan(touches, with: event) }
  open func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) { next?.touchesMoved(touches, with: event) }
  open func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { next?.touchesEnded(touches, with: event) }
  open func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { next?.touchesCancelled(touches, with: event) }

  // Accessibility
  open var isAccessibilityElement = false
  open var accessibilityLabel: String?
  open var accessibilityHint: String?
  open var accessibilityValue: String?
  open var accessibilityIdentifier: String?
  open var accessibilityLanguage: String?
  open var accessibilityTraits = UIAccessibilityTraits.none
  open var accessibilityElementsHidden = false
  open var accessibilityViewIsModal = false
  open var shouldGroupAccessibilityChildren = false
  open var accessibilityElements: [Any]?
  open var accessibilityCustomActions: [UIAccessibilityCustomAction]?
  open var accessibilityUserInputLabels: [String]!
  open var accessibilityNavigationStyle = 0
  var storedFrame: CGRect?
  open var accessibilityFrame: CGRect {
    get { storedFrame ?? .zero }
    set { storedFrame = newValue }
  }
  open var accessibilityPath: UIBezierPath?
  open var accessibilityActivationPoint = CGPoint.zero
  open func accessibilityActivate() -> Bool { false }
  open func accessibilityIncrement() {}
  open func accessibilityDecrement() {}
  open func accessibilityPerformEscape() -> Bool { false }
  open func accessibilityPerformMagicTap() -> Bool { false }
  open func accessibilityScroll(_ direction: UIAccessibilityScrollDirection) -> Bool { false }
  open func accessibilityElementDidBecomeFocused() {}
  open func accessibilityElementDidLoseFocus() {}
}

// MARK: - Accessibility

public struct UIAccessibilityTraits: OptionSet, Hashable, Sendable {
  public let rawValue: UInt64
  public init(rawValue: UInt64) { self.rawValue = rawValue }
  public static let none = Self([])
  public static let button = Self(rawValue: 1)
  public static let link = Self(rawValue: 1 << 1)
  public static let image = Self(rawValue: 1 << 2)
  public static let selected = Self(rawValue: 1 << 3)
  public static let playsSound = Self(rawValue: 1 << 4)
  public static let keyboardKey = Self(rawValue: 1 << 5)
  public static let staticText = Self(rawValue: 1 << 6)
  public static let summaryElement = Self(rawValue: 1 << 7)
  public static let notEnabled = Self(rawValue: 1 << 8)
  public static let updatesFrequently = Self(rawValue: 1 << 9)
  public static let searchField = Self(rawValue: 1 << 10)
  public static let startsMediaSession = Self(rawValue: 1 << 11)
  public static let adjustable = Self(rawValue: 1 << 12)
  public static let allowsDirectInteraction = Self(rawValue: 1 << 13)
  public static let causesPageTurn = Self(rawValue: 1 << 14)
  public static let header = Self(rawValue: 1 << 16)
  public static let tabBar = Self(rawValue: 1 << 15)
  public static let toggleButton = Self(rawValue: 1 << 53)
}
public enum UIAccessibilityScrollDirection: Int, Sendable { case right = 1, left, up, down, next, previous }

open class UIAccessibilityCustomAction: NSObject {
  public typealias Handler = (UIAccessibilityCustomAction) -> Bool
  public var name: String
  public var image: UIImage?
  public var actionHandler: Handler?
  public weak var target: AnyObject?
  public var selector: Selector?
  public init(name: String, actionHandler: Handler?) { (self.name, self.actionHandler) = (name, actionHandler) }
  public init(name: String, image: UIImage?, actionHandler: Handler?) {
    (self.name, self.image, self.actionHandler) = (name, image, actionHandler)
  }
  public init(name: String, target: Any?, selector: Selector) {
    (self.name, self.target, self.selector) = (name, target as AnyObject?, selector)
  }
}

@preconcurrency @MainActor open class UIAccessibilityElement: UIResponder {
  public weak var accessibilityContainer: AnyObject?
  public var accessibilityFrameInContainerSpace = CGRect.zero
  public init(accessibilityContainer container: Any) {
    accessibilityContainer = container as AnyObject
    super.init()
    isAccessibilityElement = true
  }
  open override var accessibilityFrame: CGRect {
    get {
      if let storedFrame { return storedFrame }
      guard let v = accessibilityContainer as? UIView else { return accessibilityFrameInContainerSpace }
      return UIAccessibility.convertToScreenCoordinates(accessibilityFrameInContainerSpace, in: v)
    }
    set { storedFrame = newValue }
  }
}

public enum UIAccessibility {
  public struct Notification: RawRepresentable, Hashable, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }
    public static let screenChanged = Self(rawValue: 1000)
    public static let layoutChanged = Self(rawValue: 1001)
    public static let announcement = Self(rawValue: 1008)
    public static let pageScrolled = Self(rawValue: 1009)
  }
  public static let isVoiceOverRunning = false
  public static let isSwitchControlRunning = false
  public static let isGuidedAccessEnabled = false
  public static let isInvertColorsEnabled = false
  public static let isGrayscaleEnabled = false
  public static let isReduceTransparencyEnabled = false
  public static let isBoldTextEnabled = false
  public static let isOnOffSwitchLabelsEnabled = false
  public static let shouldDifferentiateWithoutColor = false
  public static let isShakeToUndoEnabled = true
  /// Settings > Accessibility > Visual effects > Animation effects.
  public static var isReduceMotionEnabled: Bool { _reduceMotion ?? SystemSettings.current.reduceMotion }
  /// A contrast theme.
  public static var isDarkerSystemColorsEnabled: Bool { _darkerColors ?? SystemSettings.current.highContrast }
  /// Set by the host to override what Windows says.
  nonisolated(unsafe) public static var _reduceMotion: Bool?
  nonisolated(unsafe) public static var _darkerColors: Bool?

  public static let voiceOverStatusDidChangeNotification = NSNotification.Name("UIAccessibilityVoiceOverStatusDidChangeNotification")
  public static let reduceMotionStatusDidChangeNotification = NSNotification.Name("UIAccessibilityReduceMotionStatusDidChangeNotification")
  public static let darkerSystemColorsStatusDidChangeNotification = NSNotification.Name("UIAccessibilityDarkerSystemColorsStatusDidChangeNotification")
  public static let reduceTransparencyStatusDidChangeNotification = NSNotification.Name("UIAccessibilityReduceTransparencyStatusDidChangeNotification")
  public static let boldTextStatusDidChangeNotification = NSNotification.Name("UIAccessibilityBoldTextStatusDidChangeNotification")
  public static let announcementDidFinishNotification = NSNotification.Name("UIAccessibilityAnnouncementDidFinishNotification")

  public static func post(notification: Notification, argument: Any?) {}
  @preconcurrency @MainActor public static func convertToScreenCoordinates(_ rect: CGRect, in view: UIView) -> CGRect { view.convert(rect, to: nil) }
  @preconcurrency @MainActor public static func convertToScreenCoordinates(_ path: UIBezierPath, in view: UIView) -> UIBezierPath {
    let p = UIBezierPath(cgPath: path.cgPath), o = view.convert(CGPoint.zero, to: nil)
    p.apply(CGAffineTransform(translationX: o.x, y: o.y))
    return p
  }
}

// MARK: - Touches and events

@preconcurrency @MainActor public final class UITouch: NSObject {
  public enum Phase: Int, Sendable { case began, moved, stationary, ended, cancelled, regionEntered, regionMoved, regionExited }
  public enum TouchType: Int, Sendable { case direct, indirect, pencil, indirectPointer }

  public internal(set) var phase = Phase.began
  public internal(set) var timestamp: TimeInterval = 0
  public internal(set) var tapCount = 1
  public internal(set) weak var window: UIWindow?
  public internal(set) weak var view: UIView?
  public internal(set) var gestureRecognizers: [UIGestureRecognizer]?
  public let type = TouchType.direct
  public var force: CGFloat { 1 }
  public var maximumPossibleForce: CGFloat { 1 }
  public var majorRadius: CGFloat { 20 }
  public var majorRadiusTolerance: CGFloat { 5 }
  let id: Int
  var point = CGPoint.zero, before = CGPoint.zero, start = CGPoint.zero
  /// Whether the view hears of this touch now.
  var delivered = false
  /// Waiting in a scroll view to learn whether the finger will drag.
  var heldUntil: Double?

  init(id: Int) { self.id = id }
  public func location(in view: UIView?) -> CGPoint { view?.convert(point, from: nil) ?? point }
  public func previousLocation(in view: UIView?) -> CGPoint { view?.convert(before, from: nil) ?? before }
  public func preciseLocation(in view: UIView?) -> CGPoint { location(in: view) }
  public func precisePreviousLocation(in view: UIView?) -> CGPoint { previousLocation(in: view) }
}

@preconcurrency @MainActor public final class UIEvent: NSObject {
  public enum EventType: Int, Sendable { case touches, motion, remoteControl, presses, scroll = 10, hover, transform = 14 }
  public enum EventSubtype: Int, Sendable { case none }
  public let type = EventType.touches
  private static var latest = UIEvent()
  /// The event being delivered, or an empty one between events. For actions that take an event beside their sender.
  public internal(set) static var current: UIEvent! { get { latest } set { latest = newValue } }
  public let subtype = EventSubtype.none
  public internal(set) var timestamp: TimeInterval = 0
  public internal(set) var allTouches: Set<UITouch>?
  public func touches(for view: UIView) -> Set<UITouch>? { found { $0.view === view } }
  public func touches(for window: UIWindow) -> Set<UITouch>? { found { $0.window === window } }
  public func touches(for gesture: UIGestureRecognizer) -> Set<UITouch>? {
    found { $0.gestureRecognizers?.contains { $0 === gesture } == true }
  }
  /// The host reports every position, so there is nothing to add between frames.
  public func coalescedTouches(for touch: UITouch) -> [UITouch]? { [touch] }
  public func predictedTouches(for touch: UITouch) -> [UITouch]? { [] }
  private func found(_ test: (UITouch) -> Bool) -> Set<UITouch>? {
    let s = (allTouches ?? []).filter(test)
    return s.isEmpty ? nil : s
  }
}

// MARK: - Feedback, which a PC cannot give

@preconcurrency @MainActor open class UIFeedbackGenerator: NSObject {
  public override init() { super.init() }
  public init(view: UIView) { super.init() }
  open func prepare() {}
}
@preconcurrency @MainActor public final class UIImpactFeedbackGenerator: UIFeedbackGenerator {
  public enum FeedbackStyle: Int, Sendable { case light, medium, heavy, soft, rigid }
  public override init() { super.init() }
  public init(style: FeedbackStyle) { super.init() }
  public init(style: FeedbackStyle, view: UIView) { super.init() }
  public func impactOccurred() {}
  public func impactOccurred(intensity: CGFloat) {}
  public func impactOccurred(at location: CGPoint) {}
  public func impactOccurred(intensity: CGFloat, at location: CGPoint) {}
}
@preconcurrency @MainActor public final class UISelectionFeedbackGenerator: UIFeedbackGenerator {
  public func selectionChanged() {}
  public func selectionChanged(at location: CGPoint) {}
}
@preconcurrency @MainActor public final class UINotificationFeedbackGenerator: UIFeedbackGenerator {
  public enum FeedbackType: Int, Sendable { case success, warning, error }
  public func notificationOccurred(_ type: FeedbackType) {}
  public func notificationOccurred(_ type: FeedbackType, at location: CGPoint) {}
}

// MARK: - What Apple's Foundation adds for the Objective-C runtime

/// Observers registered with a selector. They are held weakly, as on Apple's platforms.
private final class Observers: @unchecked Sendable {
  struct Entry { weak var owner: AnyObject?; let id: ObjectIdentifier, name: NSNotification.Name?, token: NSObjectProtocol, center: NotificationCenter }
  static let shared = Observers()
  let lock = NSLock()
  var entries = [Entry]()
  func add(_ e: Entry) {
    lock.withLock {
      for dead in entries where dead.owner == nil { dead.center.removeObserver(dead.token) }
      entries.removeAll { $0.owner == nil }
      entries.append(e)
    }
  }
  func remove(_ owner: AnyObject, _ name: NSNotification.Name?, _ center: NotificationCenter) {
    let id = ObjectIdentifier(owner)
    lock.withLock {
      entries.removeAll {
        guard $0.id == id, $0.center === center, name == nil || $0.name == name else { return false }
        center.removeObserver($0.token)
        return true
      }
    }
  }
}
extension NotificationCenter {
  public func addObserver(_ observer: AnyObject, selector: Selector, name: NSNotification.Name?, object: Any?) {
    let box = WeakBox(observer)
    let token = addObserver(forName: name, object: object, queue: nil) { note in
      if let o = box.value { selector.action(o, note) }
    }
    Observers.shared.add(.init(owner: observer, id: ObjectIdentifier(observer), name: name, token: token, center: self))
  }
  /// For an observer added with a selector. Foundation's own method takes the token of a closure.
  @_disfavoredOverload public func removeObserver(_ observer: AnyObject) { Observers.shared.remove(observer, nil, self) }
  public func removeObserver(_ observer: AnyObject, name: NSNotification.Name?, object: Any?) {
    Observers.shared.remove(observer, name, self)
  }
}
final class WeakBox: @unchecked Sendable {
  weak var value: AnyObject?
  init(_ v: AnyObject) { value = v }
}

extension NSObject {
  /// Runs on the next pass of the main run loop after the delay, keeping the receiver until then.
  public func perform(_ selector: Selector, with argument: Any?, afterDelay delay: TimeInterval) {
    let me = self
    let t = Timer(timeInterval: max(0, delay), repeats: false) { t in
      Delayed.drop(t)
      selector.action(me, argument)
    }
    Delayed.add(t, me)
    RunLoop.main.add(t, forMode: .common)
  }
  /// A Selector cannot be compared here, so this cancels every waiting call to the object.
  public class func cancelPreviousPerformRequests(withTarget target: Any) { Delayed.cancel(target as AnyObject) }
  public class func cancelPreviousPerformRequests(withTarget target: Any, selector: Selector, object: Any?) {
    Delayed.cancel(target as AnyObject)
  }
  @discardableResult public func perform(_ selector: Selector) -> Int { selector.action(self, nil); return 0 }
  @discardableResult public func perform(_ selector: Selector, with object: Any?) -> Int { selector.action(self, object); return 0 }
}
private enum Delayed {
  nonisolated(unsafe) static var waiting = [(timer: Timer, target: AnyObject)]()
  static func add(_ t: Timer, _ o: AnyObject) { waiting.append((t, o)) }
  static func drop(_ t: Timer) { waiting.removeAll { $0.timer === t } }
  static func cancel(_ o: AnyObject) {
    for w in waiting where w.target === o { w.timer.invalidate() }
    waiting.removeAll { $0.target === o }
  }
}

extension NSCoder {
  private static func list(_ v: [CGFloat]) -> String { "{" + v.map { "\(NSNumber(value: Double($0)))" }.joined(separator: ", ") + "}" }
  public class func string(for p: CGPoint) -> String { list([p.x, p.y]) }
  public class func string(for s: CGSize) -> String { list([s.width, s.height]) }
  public class func string(for r: CGRect) -> String { "{" + string(for: r.origin) + ", " + string(for: r.size) + "}" }
  public class func string(for i: UIEdgeInsets) -> String { list([i.top, i.left, i.bottom, i.right]) }
}
