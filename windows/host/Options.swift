// Command line and remembered settings.
import CartridgeUI
import Foundation
import HostNative

struct Options {
  var rom: String?
  /// Emulated frames before the program ends. Runs without a visible window on a clock of its own.
  var frames = 0
  var screenshot: String?
  var keys: String?
  var width = 0, height = 0
  var scale = 0.0
  var original = false, windowed = false, every = 0
  /// Personal models to install before the game opens: .glb files, a .zip, a folder or a GitHub link.
  var models = [String]()
  var only: String?
  var removeModels = false

  static let usage = """
    superdream [game.gba] [options]
      --frames N          end after N emulated frames, without a window or sound
      --screenshot PNG    save the last picture
      --every N           also save every Nth picture, as PNG-000N.png
      --keys TAPE         play a tape: lines of "frame KEY+KEY", or "frame -"
      --size WxH          picture size in pixels
      --scale K           pixels per point of the interface
      --original          begin with the original picture
      --windowed          run --frames in real time, in a window with sound
      --import SOURCE     install your own models: a .glb file (repeat for more), a .zip, a folder or a GitHub link
      --only LIST         with --import: only these Pokémon, such as "Treecko, 25, 255-260"
      --remove-models     remove all imported models
    Environment: SD_CONTENT (extracted graphics), SD_DATA (saves and settings), SD_SHADERS, SD_HARDWARE

    """

  init(_ arguments: [String]) throws {
    var rest = arguments[...]
    func value(_ name: String) throws -> String {
      guard let v = rest.popFirst() else { throw Problem("\(name) needs a value") }
      return v
    }
    func number(_ name: String) throws -> Int {
      guard let n = Int(try value(name)), n > 0 else { throw Problem("\(name) needs a positive number") }
      return n
    }
    while let a = rest.popFirst() {
      switch a {
      case "--frames": frames = try number(a)
      case "--screenshot": screenshot = try value(a)
      case "--every": every = try number(a)
      case "--keys": keys = try value(a)
      case "--size":
        let parts = try value(a).split(separator: "x").compactMap { Int($0) }
        guard parts.count == 2, parts.allSatisfy({ (64...8192).contains($0) }) else { throw Problem("--size needs WIDTHxHEIGHT") }
        (width, height) = (parts[0], parts[1])
      case "--scale":
        guard let k = Double(try value(a)), (0.5...8).contains(k) else { throw Problem("--scale needs a number from 0.5 to 8") }
        scale = k
      case "--original": original = true
      case "--windowed": windowed = true
      case "--import": models.append(try value(a))
      case "--only": only = try value(a)
      case "--remove-models": removeModels = true
      // The title reads some options of the iOS app itself, such as -UITest and -Touch.
      case _ where a.hasPrefix("--"): throw Problem("Unknown option \(a)")
      case _ where a.hasPrefix("-"): break
      default: rom = a
      }
    }
  }
}

/// The name that the program shows, see classic/product.h.
let product = String(cString: productName())

struct Problem: LocalizedError {
  let text: String
  init(_ text: String) { self.text = text }
  var errorDescription: String? { text }
}

struct Settings: Codable {
  var rom: String?
  var fullscreen = false
  var pauseUnfocused = true
  /// W, A, S and D walk. Otherwise A and S are the shoulder buttons.
  var letters = true
  var window: [Int]?

  private static var file: URL { Library.directory.appendingPathComponent("superdream.json") }
  static func load() -> Settings {
    (try? JSONDecoder().decode(Settings.self, from: Data(contentsOf: file))) ?? Settings()
  }
  func save() {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    try? encoder.encode(self).write(to: Self.file, options: .atomic)
  }
}
