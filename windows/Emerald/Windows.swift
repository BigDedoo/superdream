// The title's connections to the Windows host. build.py compiles this into the Emerald module.
import CartridgeUI
import Foundation
import UIKit

extension GameController: HostGame {
  func hostFlip() {
    guard game != nil, presentedViewController == nil else { return }
    flip()
  }
  var hostShowsOriginal: Bool { game?.original ?? false }
  func hostPause() { pause() }
}

extension ProcessInfo {
  public var isLowPowerModeEnabled: Bool { false }
}

// Replaces the Objective-C NSString wrappers in CartridgeText.h (NS_SWIFT_NAME).
func cartridgeText(_ address: UInt32, until stop: UInt8) -> String {
  var buffer = [UInt8](repeating: 0, count: 192)
  let count = emeraldMenuText(address, stop, &buffer, buffer.count)
  guard count > 0 else { return "" }
  return String(bytes: buffer.prefix(count), encoding: .utf8) ?? ""
}

func cartridgeText(_ address: UInt32) -> String {
  cartridgeText(address, until: 0xff)
}
