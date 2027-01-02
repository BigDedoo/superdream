// What the iOS console does before a packaged player opens: drop a quick resume that is older than the in-game save.
import Foundation
import PlatformKit

@MainActor enum Resume {
  /// An outdated state moves to SaveBackups/<sha1>/replaced-v1.state instead of being deleted.
  static func check(_ slot: String, in root: URL) throws {
    let fm = FileManager.default
    let resume = root.appendingPathComponent(slot + "-v1.state"), copy = resume.appendingPathExtension("outdated")
    guard fm.fileExists(atPath: resume.path) else { return }
    try? fm.removeItem(at: copy)
    try fm.copyItem(at: resume, to: copy)
    defer { try? fm.removeItem(at: copy) }
    try PlatformKit.Library(directory: root, adapters: []).discardOutdatedResume(slot)
    guard !fm.fileExists(atPath: resume.path) else { return }
    let folder = root.appendingPathComponent("SaveBackups/" + slot, isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let retired = folder.appendingPathComponent("replaced-v1.state")
    try? fm.removeItem(at: retired)
    try fm.moveItem(at: copy, to: retired)
  }
}
