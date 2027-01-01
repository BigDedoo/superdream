"""Exercise the same local autosave store used by the iOS player."""
from pathlib import Path
import subprocess
import tempfile
import unittest


class Autosaves(unittest.TestCase):
    def test_rotation_and_restore(self):
        source = Path(__file__).resolve().parents[1] / "Console/Library/SaveBackup.swift"
        with tempfile.TemporaryDirectory() as work:
            folder = Path(work)
            probe = folder / "main.swift"
            probe.write_text(r"""
import CryptoKit
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let rom = root.appendingPathComponent("game.gba")
let data = Data(repeating: 42, count: 512)
try data.write(to: rom)
let id = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
let store = try SaveBackup(root: root, rom: rom, digest: id, slot: id)
let battery = root.appendingPathComponent(id + ".sav")
let resume = root.appendingPathComponent(id + "-v1.state")
let states = (0...4).map { Data([UInt8($0)]) }
try data.write(to: battery)
let original = try FileManager.default.attributesOfItem(atPath: battery.path)[.systemFileNumber] as! NSNumber
try states[0].write(to: resume)
let previews = [nil, nil, nil, Data([33]), Data([44])]
for i in 1...4 { try store.storeAutosave(states[i], preview: previews[i]) }
let before = try store.inventory()
precondition(before.autosaves.map(\.state) == [states[4], states[3], states[2]])
precondition(before.autosaves.map(\.preview) == [previews[4], previews[3], nil])
precondition(before.current.resume == SaveBackup.Stamp(states[0]) && before.records.isEmpty)
try store.restoreAutosave(before.autosaves[1], replacing: before.current)
let after = try store.inventory()
precondition(after.current.resume == SaveBackup.Stamp(states[3]))
precondition(after.records.first?.saved == before.current)
let inode = try FileManager.default.attributesOfItem(atPath: battery.path)[.systemFileNumber] as! NSNumber
precondition(original == inode && after.current.battery == SaveBackup.Stamp(data))
do {
  try store.restoreAutosave(before.autosaves[0], replacing: before.current)
  fatalError("accepted stale revision")
} catch SaveBackup.Failure.changed {}
try data.write(to: root.appendingPathComponent("SaveBackups/\(id)/auto-1"))
let damaged = try store.inventory()
precondition(damaged.unreadable == 1 && damaged.autosaves.count == 2)
""")
            subprocess.run(["swiftc", source, probe, "-o", folder / "probe"], check=True)
            subprocess.run([folder / "probe"], cwd=folder, check=True)
