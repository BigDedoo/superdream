import Foundation
import WinSDK

/// What Windows is set to, read again at most once a second.
struct SystemSettings {
  var reduceMotion = false, highContrast = false
  nonisolated(unsafe) private static var cached: (at: UInt64, value: SystemSettings)?
  private static let lock = NSLock()

  static var current: SystemSettings {
    lock.withLock {
      let now = GetTickCount64()
      if let c = cached, now - c.at < 1000 { return c.value }
      var s = SystemSettings()
      var animate = WindowsBool(true)
      if SystemParametersInfoW(UINT(SPI_GETCLIENTAREAANIMATION), 0, &animate, 0) { s.reduceMotion = !animate.boolValue }
      var h = HIGHCONTRASTW()
      h.cbSize = UINT(MemoryLayout<HIGHCONTRASTW>.size)
      if SystemParametersInfoW(UINT(SPI_GETHIGHCONTRAST), h.cbSize, &h, 0) { s.highContrast = h.dwFlags & DWORD(HCF_HIGHCONTRASTON) != 0 }
      cached = (now, s)
      return s
    }
  }
  /// Only for web addresses, in the user's browser.
  static func open(_ address: String) -> Bool {
    let r = address.withCString(encodedAs: UTF16.self) { a in "open".withCString(encodedAs: UTF16.self) { ShellExecuteW(nil, $0, a, nil, nil, SW_SHOWNORMAL) } }
    return Int(bitPattern: r) > 32
  }
}
