// Windows mixes the sound of all programs and has no session to negotiate, so the game's policy only needs recording.

public final class AVAudioSession: @unchecked Sendable {
  public struct Category: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let ambient = Category(rawValue: "AVAudioSessionCategoryAmbient")
    public static let soloAmbient = Category(rawValue: "AVAudioSessionCategorySoloAmbient")
    public static let playback = Category(rawValue: "AVAudioSessionCategoryPlayback")
  }
  public struct Mode: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let `default` = Mode(rawValue: "AVAudioSessionModeDefault")
  }
  public struct CategoryOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let mixWithOthers = CategoryOptions(rawValue: 1)
    public static let duckOthers = CategoryOptions(rawValue: 2)
  }
  public struct SetActiveOptions: OptionSet, Sendable {
    public let rawValue: UInt
    public init(rawValue: UInt) { self.rawValue = rawValue }
    public static let notifyOthersOnDeactivation = SetActiveOptions(rawValue: 1)
  }

  private static let shared = AVAudioSession()
  private let lock = NSLock()
  private var policy = (category: Category.soloAmbient, mode: Mode.default, options: CategoryOptions())
  private init() {}

  public static func sharedInstance() -> AVAudioSession { shared }
  public var category: Category { lock.withLock { policy.category } }
  public var mode: Mode { lock.withLock { policy.mode } }
  public var categoryOptions: CategoryOptions { lock.withLock { policy.options } }

  public func setCategory(_ category: Category, mode: Mode = .default, options: CategoryOptions = []) throws {
    lock.withLock { policy = (category, mode, options) }
  }
  public func setActive(_ active: Bool, options: SetActiveOptions = []) throws {}
}
