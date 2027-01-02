// Runs before a cartridge opens, while nothing holds its files. The iOS console manages exports and checkpoints here.
// Windows users have the files themselves, so this keeps dated copies. The host decides whether the resume state is current.
import Foundation

enum SaveBackup {
  static let kept = 10

  /// Same layout as the classic player: SaveBackups/<sha1>/<local time>.sav, newest ten, only when the save changed.
  static func recover(_ item: Cartridge) throws { try recover(item, in: Library.directory) }

  static func recover(_ item: Cartridge, in root: URL) throws {
    guard !item.study, !item.rescuePreview else { return }
    let fm = FileManager.default
    let save = root.appendingPathComponent(item.digest + ".sav")
    guard let battery = try? Data(contentsOf: save), !battery.isEmpty else { return }
    let folder = root.appendingPathComponent("SaveBackups/" + item.digest, isDirectory: true)
    try fm.createDirectory(at: folder, withIntermediateDirectories: true)
    let old = try fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".sav") }.sorted(by: >)
    let last = old.first.flatMap { try? Data(contentsOf: folder.appendingPathComponent($0)) }
    if last != battery {
      try battery.write(to: folder.appendingPathComponent(stamp(Date()) + ".sav"), options: .atomic)
      for name in old.dropFirst(kept - 1) { try? fm.removeItem(at: folder.appendingPathComponent(name)) }
    }
  }

  private static func stamp(_ date: Date) -> String {
    let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
    return String(format: "%04d-%02d-%02d %02d-%02d-%02d", c.year!, c.month!, c.day!, c.hour!, c.minute!, c.second!)
  }
}
