// Installer, signature and save tests against real files. Run with tests/run.py <folder with base.prismpack, packs.json*> <scratch folder>.
import CryptoKit
import Darwin
import Foundation
import UIKit

nonisolated(unsafe) var failures = 0
func check(_ name: String, _ good: Bool) {
  print(good ? "ok    " : "FAILED", name)
  if !good { failures += 1 }
}
func hex(_ text: String) -> Data {
  let digits = Array(text.utf8).map { UInt8($0 < 58 ? $0 - 48 : $0 - 87) }
  return Data(stride(from: 0, to: digits.count, by: 2).map { digits[$0] << 4 | digits[$0 + 1] })
}
func fails(_ body: () throws -> Void) -> Bool { do { try body(); return false } catch { return true } }

@main struct Main {
  static let revision = "f3ae088181bf583e55daf962a92bb46f4f1d07b7"

  static func signatures(_ pack: URL) throws {
    // RFC 8032, section 7.1, tests 1 and 2.
    for (key, message, signature) in [
      ("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", "",
       "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"),
      ("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c", "72",
       "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00"),
    ] {
      let k = try Curve25519.Signing.PublicKey(rawRepresentation: hex(key))
      check("RFC 8032 vector", k.isValidSignature(hex(signature), for: hex(message)))
      check("RFC 8032 wrong message", !k.isValidSignature(hex(signature), for: Data([1, 2])))
    }
    guard let index = try? Data(contentsOf: pack.appendingPathComponent("packs.json")) else { return print("      no catalog to check") }
    let signature = try Data(contentsOf: pack.appendingPathComponent("packs.json.sig"))
    let key = try Curve25519.Signing.PublicKey(rawRepresentation: Data(base64Encoded: "wfqyA51vOWW5LnkB0OGNvDVgFoyLHmTCBrcvsbt3gk0=")!)
    check("catalog signature", key.isValidSignature(signature, for: index))
    var bad = index; bad[1000] ^= 1
    check("changed catalog refused", !key.isValidSignature(signature, for: bad))
    for i in [0, 31, 32, 63] {
      var bad = signature; bad[i] ^= 4
      check("changed signature byte \(i) refused", !key.isValidSignature(bad, for: index))
    }
  }

  static func files(_ folder: URL) throws {
    let file = folder.appendingPathComponent("d\u{e9}j\u{e0} vu.bin")
    try Data(count: 70_000).write(to: file)
    var info = stat(), again = stat()
    check("lstat", lstat(file.path, &info) == 0 && info.st_size == 70_000 && info.st_nlink == 1 && info.st_mode & S_IFMT == S_IFREG)
    check("lstat folder", lstat(folder.path, &again) == 0 && again.st_mode & S_IFMT == S_IFDIR)
    check("lstat missing", lstat(file.path + "x", &again) == -1 && errno == ENOENT)
    let fd = open(file.path, O_RDONLY | O_NOFOLLOW_ANY)
    let stream = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    #if os(Windows)
    let opened = stream
    #else
    let opened = fd
    #endif
    check("fstat", fstat(opened, &again) == 0 && again.st_ino == info.st_ino && again.st_ctimespec.tv_nsec == info.st_ctimespec.tv_nsec)
    try stream.close()
    Thread.sleep(forTimeInterval: 0.02)
    try Data([1]).write(to: file)
    check("change time moves", lstat(file.path, &again) == 0 && (again.st_ctimespec.tv_sec, again.st_ctimespec.tv_nsec) != (info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec))
    check("exclusive create", open(file.path, O_WRONLY | O_CREAT | O_EXCL) == -1 && errno == EEXIST)
    let other = folder.appendingPathComponent("other")
    try Data([2]).write(to: other)
    check("exclusive rename", renamex_np(other.path, file.path, UInt32(RENAME_EXCL)) == -1 && errno == EEXIST)
    let link = folder.appendingPathComponent("link"), target = folder.appendingPathComponent("target")
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
    try Data([3]).write(to: target.appendingPathComponent("f"))
    #if os(Windows)
    // A junction needs no privilege, unlike a symbolic link.
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "C:/Windows/System32/cmd.exe")
    p.arguments = ["/c", "mklink", "/J", link.path.replacingOccurrences(of: "/", with: "\\"), target.path.replacingOccurrences(of: "/", with: "\\")]
    p.standardOutput = FileHandle.nullDevice
    try p.run(); p.waitUntilExit()
    #else
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    #endif
    check("folder link is a link", lstat(link.path, &again) == 0 && again.st_mode & S_IFMT == S_IFLNK)
    check("open through folder link refused", open(link.path + "/f", O_RDONLY | O_NOFOLLOW_ANY) == -1 && errno == ELOOP)
    let real = realpath(link.path, nil)!
    check("realpath", String(cString: real).hasSuffix("/target"))
    free(real)
  }

  static func saves(_ root: URL) throws {
    let digest = String(repeating: "ab", count: 20), fm = FileManager.default
    let item = Cartridge(url: root.appendingPathComponent("x.gba"), digest: digest, title: "x")
    let save = root.appendingPathComponent(digest + ".sav"), state = root.appendingPathComponent(digest + "-v1.state")
    let folder = root.appendingPathComponent("SaveBackups/" + digest)
    try SaveBackup.recover(item, in: root)
    check("no save, no backup", !fm.fileExists(atPath: folder.path))
    try Data([1, 2, 3]).write(to: save)
    try Data([9]).write(to: state)
    try SaveBackup.recover(item, in: root)
    try SaveBackup.recover(item, in: root)
    check("one copy of an unchanged save", try fm.contentsOfDirectory(atPath: folder.path).count == 1)
    check("state left alone", fm.fileExists(atPath: state.path))
    for i in 0..<14 { try Data([7]).write(to: folder.appendingPathComponent(String(format: "2001-01-01 00-00-%02d.sav", i))) }
    try fm.removeItem(at: folder.appendingPathComponent(try fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("202") }[0]))
    try SaveBackup.recover(item, in: root)
    let left = try fm.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".sav") }.sorted()
    check("ten copies kept, oldest dropped", left.count == 10 && left[0] == "2001-01-01 00-00-05.sav")
  }

  /// Two appearances, and a conversion that only copies the file.
  struct Roster: PersonalArtwork {
    let version = "test", slots = [PersonalSlot(id: "a", name: "Mr. Box", detail: "#122"), PersonalSlot(id: "b", name: "Duck", detail: "#54 · Shiny")]
    func installedModels(in directory: URL) throws -> [InstalledModel] { [] }
    func component(for path: String) -> ArtworkComponent? { nil }
    func propose(_ path: String) -> [String] { path.hasSuffix("Box.glb") ? ["a"] : path.hasSuffix("Duck.glb") ? ["b"] : [] }
    func convert(_ bytes: Data, slot: String, to folder: URL) throws -> MotionReport {
      if bytes.count == 64 { throw ImportProblem.invalid }
      try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
      try bytes.write(to: folder.appendingPathComponent("model.bin"))
      return MotionReport(slot == "a" ? .partial : .staticPose, note: "")
    }
    func assemble(_ models: [String: URL], to folder: URL) throws {}
    func validate(_ folder: URL) throws {}
    @MainActor func preview(_ slot: String, in folder: URL) -> UIViewController? { nil }
  }

  static func glb(_ size: Int) -> Data {
    var data = Data()
    for word in [0x4654_6C67, 2, size, size - 20, 0x4E4F_534A] { withUnsafeBytes(of: UInt32(word).littleEndian) { data.append(contentsOf: $0) } }
    return data + Data(repeating: 32, count: size - 20)
  }

  static func models(_ scratch: URL, network: Bool) async throws {
    let fm = FileManager.default, root = scratch.appendingPathComponent("models ü", isDirectory: true)
    try? fm.removeItem(at: root)
    try fm.createDirectory(at: root.appendingPathComponent("in/deep"), withIntermediateDirectories: true)
    let box = root.appendingPathComponent("in/Box.glb"), duck = root.appendingPathComponent("in/deep/Duck.glb")
    try glb(4096).write(to: box)
    try glb(600_000).write(to: duck)
    try glb(4096).write(to: root.appendingPathComponent("in/Other.glb"))
    let pack = ModelPack(
      adapter: Roster(), store: ContentStore(storage: root), revision: revision, generation: "g",
      cache: PersonalCache(revision: revision, generation: "g", version: "test", root: root.appendingPathComponent("Cache")), layers: 0)
    let folder = try await pack.scan(.folder(root.appendingPathComponent("in")))
    check("folder: two matches, one stranger", folder.matches.map(\.slot) == ["a", "b"] && folder.unmatched == 1 && folder.conflicts == 0)
    check("select everything", ModelPack.select(folder.matches, " ").count == 2)
    check("select by name", ModelPack.select(folder.matches, "mr box, nobody").map(\.slot) == ["a"])
    check("select by number and range", ModelPack.select(folder.matches, "#54").map(\.slot) == ["b"] && ModelPack.select(folder.matches, "100-130").map(\.slot) == ["a"])
    let done = try await pack.convert(folder.matches, of: folder) { _, _ in }
    for item in done.skipped { print("  ", item.name, item.reason) }
    check("converted", done.moving == 1 && done.still == 1 && done.skipped.isEmpty)
    check("conversion read the whole file", try done.models.count == 2 && Data(contentsOf: done.models[1].folder.appendingPathComponent("model.bin")) == Data(contentsOf: duck))
    try glb(64).write(to: box)
    let files = try await pack.scan(.files([box, duck]))
    let partial = try await pack.convert(files.matches, of: files) { _, _ in }
    check("a bad model is skipped, the others stay", partial.skipped.map(\.name) == ["Mr. Box #122"] && partial.still == 1)
    try glb(128).write(to: box)
    let changed = try await pack.convert(files.matches, of: files) { _, _ in }
    check("a file that changed after the scan is skipped", changed.skipped.count == 1)
    let twins = root.appendingPathComponent("in/deep/Box.glb")
    try glb(4096).write(to: twins)
    let both = try await pack.scan(.folder(root.appendingPathComponent("in")))
    check("competing files are left out", both.conflicts == 2 && both.matches.map(\.slot) == ["b"])
    try fm.removeItem(at: twins)
    let zip = root.appendingPathComponent("all.zip"), p = Process()
    #if os(Windows)
    p.executableURL = URL(fileURLWithPath: "C:/Windows/System32/tar.exe")
    p.arguments = ["-a", "-cf", zip.path, "-C", root.appendingPathComponent("in").path, "deep/Duck.glb", "Box.glb"]
    #else
    let script = "import os, sys, zipfile; os.chdir(sys.argv[2]); z = zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED); [z.write(n) for n in sys.argv[3:]]; z.close()"
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    p.arguments = ["python3", "-c", script, zip.path, root.appendingPathComponent("in").path, "deep/Duck.glb", "Box.glb"]
    #endif
    try p.run(); p.waitUntilExit()
    let archive = try await pack.scan(.zip(zip))
    let unpacked = try await pack.convert(archive.matches, of: archive) { _, _ in }
    check("zip", archive.matches.count == 2 && unpacked.models.count == 2)
    check("zip content", try unpacked.models.count == 2 && Data(contentsOf: unpacked.models[1].folder.appendingPathComponent("model.bin")) == Data(contentsOf: duck))
    do { _ = try await pack.scan(.repository(URL(string: "https://example.com/a/b")!)); check("only GitHub links", false) } catch { check("only GitHub links", true) }
    guard network else { return }
    // Khronos' public glTF samples.
    let web = try await pack.scan(.repository(URL(string: "https://github.com/KhronosGroup/glTF-Sample-Assets/tree/main/Models/Duck")!))
    let loaded = try await pack.convert(web.matches, of: web) { _, _ in }
    check("GitHub folder", web.matches.count == 1 && loaded.models.count == 1 && loaded.models[0].bytes > 50_000)
  }

  @MainActor static func input() {
    var keys: Int32 = 512, taps: Int32 = 0, stick = SIMD2<Float>(0.5, 0)
    HostInput.merge(&keys, &taps, &stick)
    check("idle host leaves touch input alone", keys == 512 && taps == 0 && stick.x == 0.5)
    HostInput.set(1); HostInput.set(0)
    HostInput.merge(&keys, &taps, &stick)
    check("short press lasts one tick", keys == 513 && taps == 1)
    taps = 0
    HostInput.merge(&keys, &taps, &stick)
    check("and ends", keys == 512 && taps == 0)
    HostInput.set(64); HostInput.set(64 | 16)
    HostInput.merge(&keys, &taps, &stick)
    check("new axis leads the diagonal", stick.x > -stick.y && stick.y < 0 && abs(stick.x * stick.x + stick.y * stick.y - 1) < 0.01)
    HostInput.set(0)
    HostInput.merge(&keys, &taps, &stick)
    check("stick returns to rest", stick == .zero)
  }

  static func same(_ a: URL, _ b: URL) throws -> Bool {
    let fm = FileManager.default
    let left = try fm.subpathsOfDirectory(atPath: a.path).sorted(), right = try fm.subpathsOfDirectory(atPath: b.path).sorted()
    guard left == right, !left.isEmpty else { return false }
    for name in left {
      var directory: ObjCBool = false
      _ = fm.fileExists(atPath: a.path + "/" + name, isDirectory: &directory)
      if directory.boolValue { continue }
      // The pack keeps binaries in compressed blocks, which the game expands while loading.
      let stored = try Data(contentsOf: a.appendingPathComponent(name)), plain = try CompactAsset(stored)?.expanded() ?? stored
      guard try plain == Data(contentsOf: b.appendingPathComponent(name)) else { print("      differs:", name); return false }
    }
    print("      \(left.count) entries compared")
    return true
  }

  static func timed<T>(_ name: String, _ body: () throws -> T) rethrows -> T {
    let start = Date()
    defer { print(String(format: "      %@: %.1f s", name, Date().timeIntervalSince(start))) }
    return try body()
  }

  static func main() async throws {
    setvbuf(stdout, nil, Int32(_IONBF), 0)
    let pack = URL(fileURLWithPath: CommandLine.arguments[1]), root = URL(fileURLWithPath: CommandLine.arguments[2])
    let content = CommandLine.arguments.dropFirst(3).first { !$0.hasPrefix("--") }.map { URL(fileURLWithPath: $0) }
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    try signatures(pack)
    try files(root.appendingPathComponent("files").created())
    try saves(root.appendingPathComponent("saves").created())
    await input()
    try await models(root, network: CommandLine.arguments.contains("--network"))

    let storage = try root.appendingPathComponent("store").created()
    nonisolated(unsafe) var validations = 0
    let graphics = GraphicsPack(revision: revision, storage: storage) { url in
      validations += 1
      guard FileManager.default.fileExists(atPath: url.appendingPathComponent("scene.json").path) else { throw CocoaError(.fileReadCorruptFile) }
    }
    check("nothing installed", try graphics.installed() == nil)
    let folder = try timed("install") { try graphics.install(file: pack.appendingPathComponent("base.prismpack")) }
    check("installed", try timed("first check") { try graphics.installed() } == folder)
    let before = validations
    check("receipt spares validation", try timed("second check") { try graphics.installed() } == folder && validations == before)
    if let content { check("same files as the reference extraction", try same(folder, content)) }
    // A changed file must be noticed.
    let victim = folder.appendingPathComponent("scene.json"), good = try Data(contentsOf: victim)
    try (good + Data([32])).write(to: victim)
    _ = try? graphics.installed()
    check("changed file triggers validation", validations > before)

    if CommandLine.arguments.contains("--network") {
      do {
        let offer = try await graphics.offer()
        check("catalog from GitHub", offer.map { $0.downloadBytes > 600_000_000 } ?? false)
        if CommandLine.arguments.contains("--download"), let offer {
          let second = GraphicsPack(revision: revision, storage: try root.appendingPathComponent("store2").created()) { _ in }
          nonisolated(unsafe) var last: Int64 = 0
          let start = Date()
          let url = try await second.install(offer) { bytes in
            if bytes - last > 100_000_000 { last = bytes; print("      \(bytes / 1_000_000) MB") }
          }
          print(String(format: "      download and install: %.1f s", Date().timeIntervalSince(start)))
          if let content { check("downloaded files match the reference extraction", try same(url, content)) }
        }
      } catch { check("network: \(error)", false) }
    }
    print(failures == 0 ? "all passed" : "\(failures) failed")
    exit(failures == 0 ? 0 : 1)
  }
}

extension URL {
  func created() throws -> URL {
    try? FileManager.default.removeItem(at: self)
    try FileManager.default.createDirectory(at: self, withIntermediateDirectories: true)
    return self
  }
}
