import Foundation

public enum UIUserInterfaceStyle: Int, Sendable { case unspecified, light, dark }
public enum UIUserInterfaceIdiom: Int, Sendable { case unspecified = -1, phone, pad, tv, carPlay, mac = 5, vision }
public enum UIUserInterfaceSizeClass: Int, Sendable { case unspecified, compact, regular }
public enum UIUserInterfaceLayoutDirection: Int, Sendable { case leftToRight, rightToLeft }
public enum UIAccessibilityContrast: Int, Sendable { case unspecified = -1, normal, high }
public struct UIContentSizeCategory: RawRepresentable, Hashable, Sendable {
  public let rawValue: String
  public init(rawValue: String) { self.rawValue = rawValue }
  public static let large = Self(rawValue: "UICTContentSizeCategoryL")
  public static let accessibilityMedium = Self(rawValue: "UICTContentSizeCategoryAccessibilityM")
  public static let didChangeNotification = NSNotification.Name("UIContentSizeCategoryDidChangeNotification")
  public var isAccessibilityCategory: Bool { rawValue.contains("Accessibility") }
}

public protocol UITraitDefinition {}
public enum UITraitPreferredContentSizeCategory: UITraitDefinition {}
public enum UITraitUserInterfaceStyle: UITraitDefinition {}
public enum UITraitDisplayScale: UITraitDefinition {}
public enum UITraitHorizontalSizeClass: UITraitDefinition {}
public enum UITraitVerticalSizeClass: UITraitDefinition {}
public enum UITraitUserInterfaceIdiom: UITraitDefinition {}
public enum UITraitAccessibilityContrast: UITraitDefinition {}
public final class UITraitChangeRegistration: NSObject {}

/// The idiom is the iPad's: an app there fills a window of any size and shape in either direction, as one on a desktop
/// does, and nothing may assume a notch, a home indicator or a fixed screen.
public final class UITraitCollection: NSObject, @unchecked Sendable {
  public let userInterfaceStyle: UIUserInterfaceStyle
  public let displayScale: CGFloat
  public let userInterfaceIdiom = UIUserInterfaceIdiom.pad
  public let horizontalSizeClass, verticalSizeClass: UIUserInterfaceSizeClass
  public let layoutDirection = UIUserInterfaceLayoutDirection.leftToRight
  public let preferredContentSizeCategory = UIContentSizeCategory.large
  public var accessibilityContrast: UIAccessibilityContrast { UIAccessibility.isDarkerSystemColorsEnabled ? .high : .normal }
  init(style: UIUserInterfaceStyle, scale: CGFloat, size: CGSize) {
    (userInterfaceStyle, displayScale) = (style, scale)
    horizontalSizeClass = size.width < 600 ? .compact : .regular
    verticalSizeClass = size.height < 480 ? .compact : .regular
  }
  public convenience init(userInterfaceStyle: UIUserInterfaceStyle) {
    self.init(style: userInterfaceStyle, scale: ScreenInfo.scale, size: ScreenInfo.size)
  }
  public override convenience init() { self.init(userInterfaceStyle: .unspecified) }
  nonisolated(unsafe) public static var current = UITraitCollection(
    style: ScreenInfo.dark ? .dark : .light, scale: ScreenInfo.scale, size: ScreenInfo.size)
  public func performAsCurrent(_ actions: () -> Void) {
    let was = Self.current
    Self.current = self
    actions()
    Self.current = was
  }
  public func hasDifferentColorAppearance(comparedTo o: UITraitCollection?) -> Bool { o?.userInterfaceStyle != userInterfaceStyle }
  public override func isEqual(_ object: Any?) -> Bool {
    guard let o = object as? UITraitCollection else { return false }
    return o.userInterfaceStyle == userInterfaceStyle && o.displayScale == displayScale && o.horizontalSizeClass == horizontalSizeClass
      && o.verticalSizeClass == verticalSizeClass
  }
}

// MARK: - Screen, device, application

public enum UIInterfaceOrientation: Int, Sendable {
  case unknown, portrait, portraitUpsideDown, landscapeLeft = 4, landscapeRight = 3
  public var isLandscape: Bool { self == .landscapeLeft || self == .landscapeRight }
  public var isPortrait: Bool { self == .portrait || self == .portraitUpsideDown }
}
public struct UIInterfaceOrientationMask: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let portrait = Self(rawValue: 2)
  public static let portraitUpsideDown = Self(rawValue: 4)
  public static let landscapeRight = Self(rawValue: 8)
  public static let landscapeLeft = Self(rawValue: 16)
  public static let landscape = Self(rawValue: 24)
  public static let all = Self(rawValue: 30)
  public static let allButUpsideDown = Self(rawValue: 26)
}

/// The window's area, which is all of the display that the program has.
@preconcurrency @MainActor public final class UIScreen: NSObject {
  public static let main = UIScreen()
  public static var screens: [UIScreen] { [main] }
  public var bounds: CGRect { CGRect(origin: .zero, size: ScreenInfo.size) }
  public var scale: CGFloat { ScreenInfo.scale }
  public var nativeScale: CGFloat { ScreenInfo.scale }
  public var nativeBounds: CGRect { CGRect(x: 0, y: 0, width: bounds.width * scale, height: bounds.height * scale) }
  public var maximumFramesPerSecond: Int { ScreenInfo.refreshRate }
  public var brightness: CGFloat = 1
  public var isCaptured: Bool { false }
  public var traitCollection: UITraitCollection { .current }
}

@preconcurrency @MainActor public final class UIDevice: NSObject {
  public static let current = UIDevice()
  public var name: String { "PC" }
  public var model: String { "PC" }
  public var localizedModel: String { model }
  public var systemName: String { "Windows" }
  public var systemVersion: String {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
  }
  public var userInterfaceIdiom: UIUserInterfaceIdiom { .pad }
  public var isMultitaskingSupported: Bool { true }
}

open class UIScene: NSObject {
  public enum ActivationState: Int, Sendable { case unattached = -1, foregroundActive, foregroundInactive, background }
  public static let didActivateNotification = NSNotification.Name("UISceneDidActivateNotification")
  public static let willDeactivateNotification = NSNotification.Name("UISceneWillDeactivateNotification")
  public static let didEnterBackgroundNotification = NSNotification.Name("UISceneDidEnterBackgroundNotification")
  public static let willEnterForegroundNotification = NSNotification.Name("UISceneWillEnterForegroundNotification")
  @preconcurrency @MainActor public var activationState: ActivationState {
    [.foregroundActive, .foregroundInactive, .background][UIApplication.shared.applicationState.rawValue]
  }
}
@preconcurrency @MainActor open class UIWindowScene: UIScene {
  public internal(set) var windows = [UIWindow]()
  public var keyWindow: UIWindow? { windows.first }
  public var screen: UIScreen { .main }
  public var interfaceOrientation: UIInterfaceOrientation { ScreenInfo.size.width >= ScreenInfo.size.height ? .landscapeRight : .portrait }
  public var traitCollection: UITraitCollection { .current }
}

/// Its state follows the life-cycle notifications, which the host posts.
@preconcurrency @MainActor public final class UIApplication: UIResponder {
  public enum State: Int, Sendable { case active, inactive, background }
  public static let shared = UIApplication()
  public private(set) var applicationState = State.active
  public let scene = UIWindowScene()
  public var connectedScenes: Set<UIScene> { [scene] }
  public var windows: [UIWindow] { scene.windows }
  public var keyWindow: UIWindow? { scene.keyWindow }
  /// Kept for the host, which may want to hold off the screen saver.
  public var isIdleTimerDisabled = false
  public var preferredContentSizeCategory: UIContentSizeCategory { .large }
  public var userInterfaceLayoutDirection: UIUserInterfaceLayoutDirection { .leftToRight }
  private var tokens = [NSObjectProtocol]()

  nonisolated public static let didBecomeActiveNotification = NSNotification.Name("UIApplicationDidBecomeActiveNotification")
  nonisolated public static let willResignActiveNotification = NSNotification.Name("UIApplicationWillResignActiveNotification")
  nonisolated public static let didEnterBackgroundNotification = NSNotification.Name("UIApplicationDidEnterBackgroundNotification")
  nonisolated public static let willEnterForegroundNotification = NSNotification.Name("UIApplicationWillEnterForegroundNotification")
  nonisolated public static let willTerminateNotification = NSNotification.Name("UIApplicationWillTerminateNotification")
  nonisolated public static let didReceiveMemoryWarningNotification = NSNotification.Name("UIApplicationDidReceiveMemoryWarningNotification")
  nonisolated public static let didFinishLaunchingNotification = NSNotification.Name("UIApplicationDidFinishLaunchingNotification")
  nonisolated public static let openSettingsURLString = "ms-settings:"

  private override init() {
    super.init()
    for (name, state, scene) in [
      (Self.didBecomeActiveNotification, State.active, UIScene.didActivateNotification),
      (Self.willResignActiveNotification, .inactive, UIScene.willDeactivateNotification),
      (Self.didEnterBackgroundNotification, .background, UIScene.didEnterBackgroundNotification),
      (Self.willEnterForegroundNotification, .inactive, UIScene.willEnterForegroundNotification),
    ] {
      // First in line, because other observers ask for the state.
      tokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
        MainActor.assumeIsolated {
          self?.applicationState = state
          NotificationCenter.default.post(name: scene, object: self?.scene)
        }
      })
    }
  }
  public func canOpenURL(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme ?? "") }
  public func open(_ url: URL, options: [AnyHashable: Any] = [:], completionHandler: ((Bool) -> Void)? = nil) {
    completionHandler?(canOpenURL(url) && SystemSettings.open(url.absoluteString))
  }
}
