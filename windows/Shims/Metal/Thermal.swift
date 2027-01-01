// Foundation on Windows has no thermal state. It lives here because Rendering/MetalCore, which
// lowers its resolution on a hot phone, sees only Foundation, Metal and simd. A PC cools itself.
extension ProcessInfo {
  public enum ThermalState: Int, Sendable { case nominal, fair, serious, critical }
  public var thermalState: ThermalState { .nominal }
}
