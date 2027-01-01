import Foundation

/// The locations a SPIR-V module declares for one storage class (1 input, 3 output), with their types.
func interface(_ path: String, _ storage: UInt32) -> [UInt32: String] {
  guard let data = FileManager.default.contents(atPath: path) else { return [:] }
  let w = data.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
  var at = [UInt32: UInt32](), types = [UInt32: String](), to = [UInt32: UInt32](), out = [UInt32: String]()
  var i = 5
  while i < w.count, w[i] >> 16 > 0 {
    switch w[i] & 0xffff {
    case 71 where w[i + 2] == 30: at[w[i + 1]] = w[i + 3]
    case 21: types[w[i + 1]] = "i\(w[i + 2])\(w[i + 3])"
    case 22: types[w[i + 1]] = "f\(w[i + 2])"
    case 23: types[w[i + 1]] = (types[w[i + 2]] ?? "?") + "x\(w[i + 3])"
    case 28: types[w[i + 1]] = "array of " + (types[w[i + 2]] ?? "?")
    case 32: to[w[i + 1]] = w[i + 3]
    case 59 where w[i + 3] == storage: if let n = at[w[i + 2]], let p = to[w[i + 1]] { out[n] = types[p] ?? "?" }
    default: break
    }
    i += Int(w[i] >> 16)
  }
  return out
}
