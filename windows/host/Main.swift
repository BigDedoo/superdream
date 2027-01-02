// superdream.exe
import CartridgeUI
import Emerald
import Foundation
import HostNative

@main struct Superdream {
  @MainActor static func main() {
    hostAttachConsole()
    setvbuf(stdout, nil, _IONBF, 0)
    let arguments = Array(CommandLine.arguments.dropFirst())
    if arguments.contains("--help") { print(Options.usage); return }
    var automatic = false
    do {
      let options = try Options(arguments)
      automatic = options.frames > 0
      try run(options)
    } catch {
      print("superdream: \(error.localizedDescription)")
      if !automatic { _ = ask("\(product) cannot continue", error.localizedDescription, icon: .error, ["Close"]) }
      exit(1)
    }
    exit(0)  // Background work of the title does not outlive its window.
  }

  @MainActor private static func run(_ options: Options) throws {
    let automatic = options.frames > 0
    guard hostStart() else { throw Problem("Windows video is unavailable.") }
    defer { hostEnd() }
    let name = Library.identify(Data(Library.directory.path.lowercased().utf8))
    guard hostClaim("Local\\superdream-" + name) else { throw Problem("\(product) is already running with the same saves.") }
    var launcher = Launcher(settings: .load(), automatic: automatic)
    var path = options.rom
    while let game = try launcher.cartridge(path), let content = try launcher.graphics(for: game) {
      try Resume.check(game.digest, in: Library.directory)
      // The classic player's stamp describes the state it kept. This program is about to replace that state.
      try? FileManager.default.removeItem(at: Library.directory.appendingPathComponent(game.digest + "-v1.state.sha256"))
      let player = try Player(game, content: content, options: options, settings: launcher.settings)
      let next = try player.run()
      launcher.settings = player.settings
      if !automatic { launcher.settings.save() }
      guard case .open(let other) = next else { return }
      path = other
    }
  }
}
