// Finds the game and the graphics. Nothing here needs the 3D window.
import CartridgeUI
import Emerald
import Foundation
import HostNative

@MainActor struct Launcher {
  var settings: Settings
  let automatic: Bool

  /// An absolute path with forward slashes, as Foundation prefers.
  static func url(_ path: String) -> URL { URL(fileURLWithPath: path.replacingOccurrences(of: "\\", with: "/")).standardizedFileURL }

  private static func digest(_ url: URL) -> String? {
    guard ["gba", "gbc", "gb"].contains(url.pathExtension.lowercased()),
      let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, (192...33_554_432).contains(size),
      let data = try? Data(contentsOf: url)
    else { return nil }
    return Library.identify(data)
  }

  /// The remembered game, or the supported one beside the program or in the data folder.
  private func known() -> URL? {
    if let rom = settings.rom, FileManager.default.fileExists(atPath: rom) { return URL(fileURLWithPath: rom) }
    let places = [Bundle.main.bundleURL, Library.directory, Library.directory.appendingPathComponent("Games")]
    for place in places {
      let files = (try? FileManager.default.contentsOfDirectory(at: place, includingPropertiesForKeys: nil)) ?? []
      if let match = files.first(where: { $0.pathExtension.lowercased() == "gba" && Self.digest($0).map(EmeraldPackage.cartridgeDigests.contains) == true }) { return match }
    }
    return nil
  }

  /// Nil when the user gives up, or when the classic player took over.
  mutating func cartridge(_ path: String?) throws -> Cartridge? {
    var next = path.map(Self.url) ?? known()
    while true {
      guard let url = next else {
        let answer = ask("Choose your game", """
          \(product) plays a Game Boy Advance cartridge image that you own. Pokémon Emerald (English or French) gets 3D graphics. \
          All other Game Boy games run in the classic player.
          """, ["Choose a game file\n.gba, .gbc or .gb", "Quit"])
        guard answer == 0, let chosen = pick() else { return nil }
        next = Self.url(chosen)
        continue
      }
      guard let digest = Self.digest(url) else {
        if automatic { throw Problem("Cannot read a game from \(url.path)") }
        guard ask("This file cannot be played", "\(url.path)\n\nChoose an uncompressed .gba, .gbc or .gb file.", icon: .warning, ["Choose another…", "Quit"]) == 0
        else { return nil }
        settings.rom = nil
        next = pick().map(Self.url)
        continue
      }
      settings.rom = url.path
      if !automatic { settings.save() }
      guard EmeraldPackage.cartridgeDigests.contains(digest) else {
        try Self.classic(url)
        return nil
      }
      return Cartridge(url: url, digest: digest, title: EmeraldPackage.label)
    }
  }

  static func classic(_ rom: URL) throws {
    let classicName = product + "-classic.exe"
    let program = Bundle.main.bundleURL.appendingPathComponent(classicName).path.replacingOccurrences(of: "/", with: "\\")
    guard hostLaunch(program, rom.path.replacingOccurrences(of: "/", with: "\\")) else {
      throw Problem("\(classicName) is missing from the program's folder.")
    }
  }

  private static func size(_ offer: GraphicsPack.Offer) -> String {
    "\(offer.downloadBytes / 1_000_000) MB from the project's GitHub page. Needs \(offer.requiredBytes / 1_000_000) MB of space."
  }

  private static func download(_ offer: GraphicsPack.Offer, _ pack: GraphicsPack) throws -> URL {
    try perform("Downloading the graphics") { work in
      let total = offer.downloadBytes, start = Date()
      work.report(0, "Connecting…")
      return try await pack.install(offer) { done in
        let speed = Double(done) / max(0.1, Date().timeIntervalSince(start))
        let left = Int(Double(total - done) / max(1, speed))
        work.report(Double(done) / Double(total), done == total ? "Checking every file…"
          : "\(done / 1_000_000) of \(total / 1_000_000) MB, \(left >= 90 ? "\((left + 30) / 60) minutes" : "\(left) seconds") left")
      }
    }
  }

  /// Offers newer graphics for a running game. True when they were installed and the title has to open again.
  static func update(from content: URL) -> Bool {
    let pack = GraphicsPack(for: EmeraldPackage.self)
    do {
      let installed = try perform("Checking the graphics") { _ in try pack.installed() }
      guard installed?.standardizedFileURL.path.lowercased() == content.standardizedFileURL.path.lowercased() else {
        throw Problem("This session uses graphics from \(content.path). Only graphics that \(product) installs itself can be updated.")
      }
      guard let offer = try perform("Looking for new graphics", { _ in try await pack.update() }) else {
        _ = ask("The graphics are up to date", "New graphics appear on the superdream project's GitHub page.", ["Close"])
        return false
      }
      guard ask("New graphics are available", "Your saves and imported models stay as they are.",
        ["Download\n" + size(offer), "Not now"]) == 0 else { return false }
      _ = try download(offer, pack)
      return true
    } catch is CancellationError { return false } catch {
      _ = ask("The graphics were not updated", "\(error.localizedDescription)\n\nThe installed graphics still work.", icon: .warning, ["Close"])
      return false
    }
  }

  /// The folder with the graphics. Installs them first if the user agrees. Nil: play in the classic player, or quit.
  func graphics(for game: Cartridge) throws -> URL? {
    if let custom = ProcessInfo.processInfo.environment["SD_CONTENT"], !custom.isEmpty {
      let url = Self.url(custom)
      guard FileManager.default.fileExists(atPath: url.appendingPathComponent("scene.json").path) else {
        throw Problem("SD_CONTENT has no graphics: \(url.path)")
      }
      return url
    }
    // windows/package.py --graphics puts a verified generation beside the program.
    let bundled = Bundle.main.bundleURL.appendingPathComponent("Graphics", isDirectory: true)
    if FileManager.default.fileExists(atPath: bundled.appendingPathComponent("scene.json").path) { return bundled }
    let pack = GraphicsPack(for: EmeraldPackage.self)
    do {
      if let ready = try perform("Checking the graphics", { work in
        work.report(nil, "This takes longer after an update.")
        return try pack.installed()
      }) { return ready }
    } catch is CancellationError {
      return nil
    } catch {
      if automatic { throw error }
      guard ask("The installed graphics are damaged", "\(error.localizedDescription)\n\nInstalling them again does not touch your saves.", icon: .warning, ["Install again", "Quit"]) == 0
      else { return nil }
    }
    guard !automatic else { throw Problem("The graphics are not installed. Set SD_CONTENT or start the program once without --frames.") }
    while true {
      do {
        let offer = try? perform("Looking for the graphics") { _ in try await pack.offer() }
        let megabytes = offer.map(Self.size)
        let answer = ask("Install the 3D graphics", "They are made by the superdream project and contain nothing from the cartridge.",
          ["Download\n" + (megabytes ?? "GitHub cannot be reached at the moment. Try again."), "Use a file\nA .prismpack that you already have", "Play without them\nThe original picture, in the classic player"])
        switch answer {
        case 0:
          guard let offer else { continue }
          return try Self.download(offer, pack)
        case 1:
          guard let path = pick(pack: true) else { continue }
          let file = Self.url(path)
          return try perform("Installing the graphics") { work in
            work.report(nil, "Unpacking and checking every file. This takes about a minute.")
            return try pack.install(file: file)
          }
        case 2:
          try Self.classic(game.url)
          return nil
        default: return nil
        }
      } catch is CancellationError {
        continue
      } catch {
        guard ask("The graphics were not installed", error.localizedDescription, icon: .error, ["Try again", "Quit"]) == 0 else { return nil }
      }
    }
  }
}
