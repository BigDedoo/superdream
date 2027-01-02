// Personal models for the title: the dialogs around CartridgeUI's ModelPack, and the same steps from the command line.
import CartridgeUI
import Emerald
import Foundation

@MainActor struct Importer {
  let game: Cartridge
  /// The folder that the title plays from.
  let content: URL

  private static func open(_ game: Cartridge, _ content: URL) throws -> ModelPack {
    let graphics = GraphicsPack(for: EmeraldPackage.self), rom = game.url
    let (pack, installed) = try perform("Reading the installed graphics") { _ in
      (try ModelPack(for: EmeraldPackage.self, pack: graphics, rom: rom), try graphics.installed())
    }
    guard installed?.standardizedFileURL.path.lowercased() == content.standardizedFileURL.path.lowercased() else {
      throw Problem("""
        This session uses graphics from \(content.path). Models can only be added to the graphics that \(product) installs itself. \
        Start it without SD_CONTENT, or use a copy without a Graphics folder beside the program.
        """)
    }
    return pack
  }

  static func source(_ paths: [String]) throws -> ModelPack.Source {
    guard let first = paths.first else { throw Problem("Choose at least one model.") }
    if first.lowercased().hasPrefix("http") {
      guard let url = URL(string: first) else { throw Problem("This is not a link: \(first)") }
      return .repository(url)
    }
    let urls = paths.map(Launcher.url)
    if paths.count == 1 {
      var folder: ObjCBool = false
      guard FileManager.default.fileExists(atPath: urls[0].path, isDirectory: &folder) else { throw Problem("\(first) does not exist.") }
      if folder.boolValue { return .folder(urls[0]) }
      if urls[0].pathExtension.lowercased() == "zip" { return .zip(urls[0]) }
    }
    return .files(urls)
  }

  private func scan(_ source: ModelPack.Source, _ pack: ModelPack) throws -> ModelPack.Scan {
    try perform("Looking for models") { work in
      work.report(nil, "Comparing the file names with the Pokémon of this game…")
      return try await pack.scan(source)
    }
  }

  private func convert(_ matches: [ModelPack.Match], _ scan: ModelPack.Scan, _ pack: ModelPack) throws -> ModelPack.Converted {
    try perform("Preparing the models") { work in
      try await pack.convert(matches, of: scan) { done, title in work.report(done, title) }
    }
  }

  private func install(_ converted: ModelPack.Converted, onlyMoving: Bool, _ pack: ModelPack) throws {
    try perform("Installing the models") { work in
      try pack.install(converted, onlyMoving: onlyMoving) { done, title in work.report(done, title) }
    }
  }

  private static func list(_ skipped: [ModelPack.Converted.Skipped]) -> String {
    let lines = skipped.prefix(6).map { "\($0.name): \($0.reason)" }
    return (lines + (skipped.count > 6 ? ["and \(skipped.count - 6) more"] : [])).joined(separator: "\n")
  }

  // MARK: Dialogs

  /// True when the graphics changed and the title has to open again.
  func run() -> Bool {
    do {
      let pack = try Self.open(game, content)
      while true {
        do { if let changed = try choose(pack) { return changed } } catch is CancellationError { continue } catch {
          guard ask("The models were not imported", error.localizedDescription, icon: .error, ["Try again", "Close"]) == 0 else { return false }
        }
      }
    } catch is CancellationError { return false } catch {
      _ = ask("Models cannot be imported", error.localizedDescription, icon: .warning, ["Close"])
      return false
    }
  }

  /// Nil: ask again.
  private func choose(_ pack: ModelPack) throws -> Bool? {
    var buttons = [
      "Files\n.glb models, or a .zip file with models", "A folder\nIncluding the folders in it", "A GitHub link\nA public repository, or a folder in one"]
    if pack.layers > 0 { buttons.append("Remove imported models\nBack to the public graphics") }
    let answer = ask("Import Pokémon models", """
      Replaces Pokémon of the public graphics with your own .glb models. Use models that you made or have permission to use. They stay on this PC.
      Name each file after the Pokémon or its National Pokédex number, for example 252.glb or Treecko.glb, and 252-shiny.glb for the shiny one.
      """, buttons)
    let source: ModelPack.Source
    switch answer {
    case 0:
      let files = pickModels()
      guard !files.isEmpty else { return nil }
      source = try Self.source(files)
    case 1:
      guard let folder = pickFolder("Choose the folder with your models") else { return nil }
      source = try Self.source([folder])
    case 2:
      guard let link = prompt("GitHub link", "Paste the link to a public GitHub repository, or to a folder in it. Only the models that you choose next are downloaded.", accept: "Look"),
        !link.isEmpty
      else { return nil }
      guard link.lowercased().hasPrefix("https://github.com/") else { throw Problem("The link has to start with https://github.com/") }
      source = try Self.source([link])
    case 3:
      guard ask("Remove all imported models?", "The public graphics come back. Your model files are not touched.", ["Remove", "Cancel"]) == 0 else { return nil }
      try perform("Removing the models") { _ in try pack.removeAll() }
      return true
    default: return false
    }
    let scan = try scan(source, pack)
    guard let matches = pick(scan), !matches.isEmpty else { return nil }
    let converted = try convert(matches, scan, pack)
    let ready = converted.moving + converted.still
    guard ready > 0 else {
      _ = ask("None of the models can be used", Self.list(converted.skipped), icon: .warning, ["Close"])
      return nil
    }
    var choices = ["Install \(ready == 1 ? "it" : "all \(ready)")\nThe game continues from the same place"]
    if converted.moving > 0, converted.still > 0 { choices.append("Only the \(converted.moving) that move\nThe others keep the public model") }
    choices.append("Cancel")
    var text = "\(converted.moving) move in battle. \(converted.still) have no matching skeleton and stay in one pose."
    if !converted.skipped.isEmpty { text += "\n\nNot usable:\n" + Self.list(converted.skipped) }
    guard let install = ask(ready == 1 ? "1 model is ready" : "\(ready) models are ready", text, choices), install < choices.count - 1 else { return nil }
    try self.install(converted, onlyMoving: install == 1, pack)
    return true
  }

  private func pick(_ scan: ModelPack.Scan) -> [ModelPack.Match]? {
    guard !scan.matches.isEmpty else {
      _ = ask("No model fits", """
        Looked in \(scan.name). Files that match no Pokémon of this game: \(scan.unmatched). Files that compete for the same Pokémon: \(scan.conflicts).
        Name the files after the Pokémon or its National Pokédex number.
        """, icon: .warning, ["Close"])
      return nil
    }
    var matches = scan.matches
    while true {
      let names = matches.prefix(8).map { "\($0.name) \($0.detail)" }.joined(separator: ", ") + (matches.count > 8 ? ", …" : "")
      var text = names + "\n\n\(max(1, matches.reduce(0) { $0 + $1.bytes } / 1_000_000)) MB of models."
      if scan.unmatched > 0 { text += "\nFiles that match no Pokémon of this game: \(scan.unmatched)." }
      if scan.conflicts > 0 { text += "\nFiles left out because several compete for the same Pokémon: \(scan.conflicts)." }
      switch ask(matches.count == 1 ? "1 Pokémon found" : "\(matches.count) Pokémon found, counting shiny ones", text,
        ["Prepare \(matches.count == 1 ? "it" : "all \(matches.count)")\nChecks and converts them. Nothing is installed yet", "Choose Pokémon…\nBy name or number", "Cancel"]) {
      case 0: return matches
      case 1:
        guard let text = prompt("Choose Pokémon", "Names or National Pokédex numbers, separated by commas. Ranges work too. For example: Treecko, 25, 255-260", accept: "Choose") else { continue }
        let chosen = ModelPack.select(scan.matches, text)
        if chosen.isEmpty { _ = ask("None of them was found", "Check the spelling, or use the National Pokédex number.", icon: .warning, ["Close"]) } else { matches = chosen }
      default: return nil
      }
    }
  }

  // MARK: Command line

  func run(_ options: Options) throws {
    let pack = try Self.open(game, content)
    if options.removeModels {
      if pack.layers > 0 { try perform("Removing the models") { _ in try pack.removeAll() } }
      print("models: removed \(pack.layers) packs")
    }
    guard !options.models.isEmpty else { return }
    let current = options.removeModels ? try Self.open(game, try Self.installed()) : pack
    let scan = try scan(Self.source(options.models), current)
    let matches = ModelPack.select(scan.matches, options.only ?? "")
    print("models: \(scan.matches.count) matches, \(scan.unmatched) unknown, \(scan.conflicts) competing, \(matches.count) chosen")
    guard !matches.isEmpty else { throw Problem("No model fits.") }
    let converted = try convert(matches, scan, current)
    for item in converted.skipped { print("models: skipped \(item.name): \(item.reason)") }
    guard converted.moving + converted.still > 0 else { throw Problem("None of the models can be used.") }
    try install(converted, onlyMoving: false, current)
    print("models: installed \(converted.moving) that move and \(converted.still) in one pose")
  }

  static func installed() throws -> URL {
    let graphics = GraphicsPack(for: EmeraldPackage.self)
    guard let url = try perform("Checking the graphics", { _ in try graphics.installed() }) else { throw Problem("The graphics are not installed.") }
    return url
  }
}
