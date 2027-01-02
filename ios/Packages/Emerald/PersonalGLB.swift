#if canImport(ModelImport)
  import ModelImport
#endif
// A self-contained binary glTF becomes one native costume. The caller owns
// species matching, opening dependencies, the catalog and overlay transaction.
import CryptoKit
import Foundation
import simd

nonisolated enum PersonalGLB {
  struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
  }

  static let mib = 1 << 20
  typealias XYZ = SIMD3<Float>

  /// The title owns stage scale, expression sheets and portrait framing.
  struct Model {
    var mesh = GLB.Mesh()
    var fitted = false
    /// PersonalRoles named the joints.
    var byName = false
    var portrait: PersonalFinish.Frame?
    var sheets: [Int: PersonalFinish.Sheet] = [:]
  }

  /// Call off the main thread. The destination is a new directory for one
  /// model. Publish nothing until the complete model and its portrait exist.
  typealias MotionCheck = ([[String: Any]], [GLB.Part]) -> Bool

  static func convert(
    _ data: Data, entry: [String: Any], directory: URL,
    prepare: ((inout Model) throws -> Void)? = nil, motion: MotionCheck? = nil
  ) throws -> [String: Any] {
    try Task.checkCancellation()
    let fm = FileManager.default
    guard directory.isFileURL, !fm.fileExists(atPath: directory.path),
      let height = entry["heightDm"] as? Int, (1...4096).contains(height),
      let actor = entry["actor"] as? Int, (256...399).contains(actor),
      let source = entry["source"] as? String, source.hasSuffix(".glb"),
      !source.contains(":"), !source.hasPrefix("/"), !source.contains("..")
    else { throw Failure("Expected a new model folder and a compatible personal slot.") }
    let parent = directory.deletingLastPathComponent()
    let staging = parent.appendingPathComponent(".model-" + UUID().uuidString, isDirectory: true)
    try fm.createDirectory(at: staging, withIntermediateDirectories: false)
    defer { try? fm.removeItem(at: staging) }
    let input = try GLB.Input(data)
    var model = Model(mesh: try input.model())
    try prepare?(&model)
    var compatible = try PersonalGLBRetarget.prepare(&model, entry: entry)
    if !compatible, motion != nil { compatible = PersonalSpecies.fit(&model, entry: entry) }
    // Without a title callback this is the raw asset converter. In the
    // game, never offer an incompatible skeleton to an indexed animator.
    // The shared motion goes by names and takes all others.
    if !compatible, motion != nil, !PersonalRoles.fit(&model, national: entry["national"] as? Int) { model.mesh.joints.removeAll() }
    var row = entry.filter {
      ["key", "species", "national", "actor", "heightDm", "form", "shiny", "source"].contains(
        $0.key)
    }
    try model.write(input, actor: actor, height: height, row: &row, to: staging, motion: motion)
    try Task.checkCancellation()
    try fm.moveItem(at: staging, to: directory)
    return row
  }

}

extension PersonalGLB.Model {
  private func json(_ value: [String: Any], name: String, at directory: URL) throws {
    let body = try JSONSerialization.data(
      withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
    guard body.count <= 65536 else {
      throw PersonalGLB.Failure("Too many draws or joints for this model.")
    }
    try body.write(to: directory.appendingPathComponent(name), options: .withoutOverwriting)
  }

  /// How large the game shows a body of this height.
  static func scale(_ size: PersonalGLB.XYZ, _ height: Int) -> Float {
    let tall = min(2.65, 1.12 * pow(Float(height) / 4, 0.43))
    return min(tall / size.y, max(2.55, tall * 1.85) / max(size.x, size.z))
  }

  func write(
    _ input: GLB.Input, actor: Int, height: Int, row: inout [String: Any], to folder: URL,
    motion: PersonalGLB.MotionCheck?
  ) throws {
    typealias XYZ = PersonalGLB.XYZ
    let size = mesh.high - mesh.low
    let scale: Float = fitted ? 1 : Self.scale(size, height)
    guard size.min() > 0, scale > 0, scale.isFinite else {
      throw PersonalGLB.Failure("Expected a three-dimensional model in its standing pose.")
    }
    let center = XYZ((mesh.low.x + mesh.high.x) / 2, mesh.low.y, (mesh.low.z + mesh.high.z) / 2)
    // Only animators that index a parent directly require a single tree.
    // Pivots are absolute, so connecting additional roots to bone zero
    // preserves the bind pose, existing child links and weight indices.
    let connect =
      mesh.joints.count <= 64
      && (row["species"] as? Int).map {
        ArtworkCheck.requiresSingleRoot($0, count: mesh.joints.count)
      } == true
    var rig: [[String: Any]] = try mesh.joints.enumerated().map { i, joint in
      let p = (joint.point - center) * scale
      guard abs(p.x) < 4096, abs(p.y) < 4096, abs(p.z) < 4096 else {
        throw PersonalGLB.Failure("A bone pivot is outside the model range.")
      }
      let parent = connect && i > 0 && joint.parent == -1 ? 0 : joint.parent
      return ["name": joint.name, "parent": parent, "pivot": [p.x, p.y, p.z]]
    }
    // Keep the source bind mesh when the title cannot safely animate it.
    // A detached skeleton must not accidentally select a species animator.
    if let motion, !rig.isEmpty, !(byName ? PersonalMotion.movesByName(rig, mesh.parts) : motion(rig, mesh.parts)) { rig.removeAll() }
    if byName, !rig.isEmpty { row["motion"] = PersonalRoles.tag }
    var geometry = Data()
    var chunks = [[String: Int]]()
    func fixed(_ x: Float, _ rate: Float) throws -> Int16 {
      guard let n = Int16(exactly: (x * rate + 0.5).rounded(.down)) else {
        throw PersonalGLB.Failure("Position or texture coordinates exceed the game’s range.")
      }
      return n
    }
    var low = XYZ(repeating: .infinity)
    var high = XYZ(repeating: -.infinity)
    for part in mesh.parts {
      try Task.checkCancellation()
      let start = geometry.count
      var bytes = [UInt8](repeating: 0, count: part.vertices.count * 20)
      func put(_ offset: Int, _ value: Int16) {
        bytes[offset] = UInt8(truncatingIfNeeded: value)
        bytes[offset + 1] = UInt8(truncatingIfNeeded: value >> 8)
      }
      for (i, vertex) in part.vertices.enumerated() {
        let j = 20 * i
        let p = (vertex.point - center) * scale
        for a in 0..<3 {
          let q = try fixed(p[a], 768)
          put(j + 2 * a, q)
          low[a] = min(low[a], Float(q) / 768)
          high[a] = max(high[a], Float(q) / 768)
          bytes[j + 10 + a] = UInt8(max(0, min(255, (128 + 127 * vertex.normal[a]).rounded())))
          bytes[j + 14 + a] = UInt8(max(0, min(255, (160 * sqrt(vertex.color[a])).rounded())))
        }
        put(j + 6, try fixed(vertex.uv.x, 1024))
        put(j + 8, try fixed(vertex.uv.y, 1024))
      }
      geometry.append(contentsOf: bytes)
      var chunk = [
        "vertex": start, "start": geometry.count, "count": part.indices.count,
        "stride": bytes.count,
        "poses": 1, "tex": part.texture, "actor": actor, "material": 8,
        "left": -20, "right": 36, "near": -20, "far": 36, "top": 20,
      ]
      // iOS and the host validator are both little-endian.
      part.indices.withUnsafeBytes { geometry.append(contentsOf: $0) }
      if part.skinned && !rig.isEmpty {
        chunk["skin"] = geometry.count
        let skin = part.vertices.map(\.skin)
        skin.withUnsafeBytes { geometry.append(contentsOf: $0) }
      }
      chunks.append(chunk)
    }
    guard (high - low).min() > 0 else {
      throw PersonalGLB.Failure("The mesh collapses at the game’s scale.")
    }
    let inline = (1...64).contains(rig.count)
    let scene: [String: Any] = [
      "bytes": geometry.count, "textures": mesh.textures.count + 1, "chunks": chunks,
      "rigs": inline ? [String(actor): rig] : [:],
    ]
    row["geometry"] = SHA256.hash(data: geometry).map { String(format: "%02x", $0) }.joined()
    row["bounds"] = [[low.x, low.y, low.z], [high.x, high.y, high.z]]
    row["joints"] = rig.count
    var detail = row
    detail["bounds"] = nil  // The runtime stores bounds in the catalog only.
    if rig.count > 64 { detail["bufferRig"] = rig }
    detail["rotation"] = [0, 0, 0]
    detail["atlases"] = try render(input, to: folder)
    try geometry.write(to: folder.appendingPathComponent("scene.bin"), options: .withoutOverwriting)
    try json(scene, name: "scene.json", at: folder)
    try json(detail, name: "manifest.json", at: folder)
  }
}
