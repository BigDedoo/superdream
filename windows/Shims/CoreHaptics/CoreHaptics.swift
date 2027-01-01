// Core Haptics for a machine without haptic hardware. Descriptions of patterns are kept, engines cannot be made,
// exactly as on an iPad: capabilities say so, and CHHapticEngine() throws.
@_exported import Foundation

public let CHHapticTimeImmediate: TimeInterval = 0

public struct CHHapticError: Error, Equatable, Sendable {
  public enum Code: Int, Sendable { case notSupported = -4809 }
  public let code: Code
  public static var notSupported: Code { .notSupported }
}

public protocol CHHapticDeviceCapability {
  var supportsHaptics: Bool { get }
  var supportsAudio: Bool { get }
}

private struct NoHaptics: CHHapticDeviceCapability {
  let supportsHaptics = false, supportsAudio = false
}

public final class CHHapticEventParameter {
  public struct ID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let hapticIntensity = ID(rawValue: "HapticIntensity"), hapticSharpness = ID(rawValue: "HapticSharpness")
  }
  public let parameterID: ID
  public var value: Float
  public init(parameterID: ID, value: Float) { (self.parameterID, self.value) = (parameterID, value) }
}

public final class CHHapticDynamicParameter {
  public struct ID: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let hapticIntensityControl = ID(rawValue: "HapticIntensityControl")
    public static let hapticSharpnessControl = ID(rawValue: "HapticSharpnessControl")
  }
  public let parameterID: ID
  public var value: Float
  public var relativeTime: TimeInterval
  public init(parameterID: ID, value: Float, relativeTime: TimeInterval) {
    (self.parameterID, self.value, self.relativeTime) = (parameterID, value, relativeTime)
  }
}

public final class CHHapticParameterCurve {
  public final class ControlPoint {
    public var relativeTime: TimeInterval
    public var value: Float
    public init(relativeTime: TimeInterval, value: Float) { (self.relativeTime, self.value) = (relativeTime, value) }
  }
  public let parameterID: CHHapticDynamicParameter.ID
  public let controlPoints: [ControlPoint]
  public var relativeTime: TimeInterval
  public init(parameterID: CHHapticDynamicParameter.ID, controlPoints: [ControlPoint], relativeTime: TimeInterval) {
    (self.parameterID, self.controlPoints, self.relativeTime) = (parameterID, controlPoints, relativeTime)
  }
}

public final class CHHapticEvent {
  public struct EventType: RawRepresentable, Hashable, Sendable {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }
    public static let hapticTransient = EventType(rawValue: "HapticTransient")
    public static let hapticContinuous = EventType(rawValue: "HapticContinuous")
  }
  public let type: EventType
  public let eventParameters: [CHHapticEventParameter]
  public var relativeTime: TimeInterval
  public var duration: TimeInterval
  public init(eventType: EventType, parameters: [CHHapticEventParameter], relativeTime: TimeInterval, duration: TimeInterval = 0) {
    (type, eventParameters, self.relativeTime, self.duration) = (eventType, parameters, relativeTime, duration)
  }
}

public final class CHHapticPattern {
  public let duration: TimeInterval
  public init(events: [CHHapticEvent], parameters: [CHHapticDynamicParameter]) throws {
    duration = events.map { $0.relativeTime + $0.duration }.max() ?? 0
  }
  public init(events: [CHHapticEvent], parameterCurves: [CHHapticParameterCurve]) throws {
    duration = events.map { $0.relativeTime + $0.duration }.max() ?? 0
  }
}

public protocol CHHapticPatternPlayer: AnyObject {
  var isMuted: Bool { get set }
  func start(atTime time: TimeInterval) throws
  func stop(atTime time: TimeInterval) throws
  func cancel() throws
}

public final class CHHapticEngine {
  public enum StoppedReason: Int, Sendable {
    case audioSessionInterrupt = 1, applicationSuspended, idleTimeout, notifyWhenFinished, engineDestroyed, gameControllerDisconnect
    case systemError = -1
  }
  public typealias CompletionHandler = ((any Error)?) -> Void

  public var playsHapticsOnly = false
  public var isAutoShutdownEnabled = false
  public var isMutedForHaptics = false
  public var stoppedHandler: (StoppedReason) -> Void = { _ in }
  public var resetHandler: () -> Void = {}
  public var currentTime: TimeInterval { ProcessInfo.processInfo.systemUptime }

  public init() throws { throw CHHapticError(code: .notSupported) }
  public static func capabilitiesForHardware() -> any CHHapticDeviceCapability { NoHaptics() }

  public func start() throws { throw CHHapticError(code: .notSupported) }
  public func start(completionHandler: CompletionHandler? = nil) { completionHandler?(CHHapticError(code: .notSupported)) }
  public func stop(completionHandler: CompletionHandler? = nil) { completionHandler?(nil) }
  public func makePlayer(with pattern: CHHapticPattern) throws -> any CHHapticPatternPlayer {
    throw CHHapticError(code: .notSupported)
  }
}
