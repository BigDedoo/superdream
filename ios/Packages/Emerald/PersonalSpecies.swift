#if canImport(ModelImport)
  import ModelImport
#endif
import simd

/// Lets an imported body play the animation that was written for its species.
///
/// Those animations number the joints of one skeleton each. The solver names a few of them, and this table says how
/// many the model file brings and which ones the solver expects behind them. Never stretch another skeleton to fit:
/// a body that differs plays the shared motion of PersonalRoles.
nonisolated enum PersonalSpecies {
  typealias V = SIMD3<Float>

  struct Layout {
    let joints: Int
    /// Joints that the file lacks, in order. Lids and brows stay without skin: the face keeps its painted eyes.
    var more: [(name: String, parent: Int)] = []
    /// Two joints whose places the file mixes up.
    var swapped: (Int, Int)?
    /// Its solver turns whatever names it knows and checks none of them. Ask for the limbs here.
    var limbs = false
  }

  /// By species of the cartridge.
  static let all: [Int: Layout] = [
    25: Layout(joints: 35, limbs: true),
    32: Layout(joints: 30, more: [("Quills", 0), ("LEar3", 16), ("Brow", 13), ("Lids", 13), ("REar3", 19), ("LQuill", 0), ("RQuill", 0)]),
    66: Layout(joints: 51, more: [
      ("LUpperLid", 13), ("LLowerLid", 13), ("RUpperLid", 13), ("RLowerLid", 13), ("LBrow", 13), ("RBrow", 13), ("LPupil", 13),
      ("RPupil", 13), ("Iris", 13),
    ]),
    74: Layout(joints: 37),
    75: Layout(joints: 44, more: [("LLid", 0), ("RLid", 0)]),
    76: Layout(joints: 32, more: [("LUpperLid", 2), ("LLowerLid", 2), ("RUpperLid", 2), ("RLowerLid", 2)]),
    94: Layout(joints: 31, limbs: true),
    203: Layout(joints: 31, more: [("Grin", 11), ("UpperFangs", 11), ("LowerFangs", 12)]),
    282: Layout(joints: 53),
    289: Layout(joints: 38),
    300: Layout(joints: 55, more: [("LMane1", 2), ("LMane2", 4), ("RMane1", 2), ("RMane2", 4)]),
    337: Layout(joints: 35, more: [
      ("TailEnd", 16), ("Tongue", 29), ("Belly", 18), ("LFin", 27), ("LFinEnd", 38), ("LHackle", 6), ("LUpperLid", 25), ("LLowerLid", 25),
      ("RFin", 27), ("RFinEnd", 43), ("RHackle", 11), ("RUpperLid", 25), ("RLowerLid", 25), ("LBarb", 20), ("RBarb", 31),
    ]),
    338: Layout(joints: 39, more: [
      ("Crown", 7), ("CrownEnd", 39), ("TailEnd", 38), ("LMantle", 22), ("LCollar", 5), ("LUpperLid", 7), ("LLid", 7), ("RMantle", 22),
      ("RCollar", 5), ("RUpperLid", 7), ("RLid", 7),
    ]),
    376: Layout(joints: 48, more: [("TailTip", 15)]),
    380: Layout(joints: 58),
    384: Layout(joints: 40, more: [
      ("LGreave", 2), ("RGreave", 9), ("LCuff", 23), ("RCuff", 35), ("LBrow", 29), ("RBrow", 29), ("LUpperLid", 29), ("LLowerLid", 29),
      ("RUpperLid", 29), ("RLowerLid", 29),
    ]),
    405: Layout(joints: 56, limbs: true),
    408: Layout(joints: 30, swapped: (10, 24)),
  ]

  static func fit(_ model: inout PersonalGLB.Model, entry: [String: Any]) -> Bool {
    guard let species = entry["species"] as? Int, entry["form"] as? String == "normal", let layout = all[species],
      let height = entry["heightDm"] as? Int, model.mesh.joints.count == layout.joints, model.mesh.parts.allSatisfy(\.skinned)
    else { return false }
    if layout.limbs {
      // Pikachu's solver also reads names with a node number behind them.
      let names = Set(model.mesh.joints.map { joint in
        guard species == 25, let end = joint.name.lastIndex(of: "_"), Int(joint.name[joint.name.index(after: end)...]) != nil
        else { return joint.name }
        return String(joint.name[..<end])
      })
      guard names.isSuperset(of: ["Head", "LArm", "RArm", "LThigh", "RThigh", "LFoot", "RFoot"]) else { return false }
    }
    var mesh = model.mesh
    // The upper body is a tree of its own in these files. Its solver hangs it on the hips.
    mesh.joints = mesh.joints.enumerated().map { i, joint in
      GLB.Joint(name: joint.name.split(separator: " ").joined(separator: "_"), parent: i > 0 && joint.parent < 0 ? 0 : joint.parent, point: joint.point)
    }
    if let (a, b) = layout.swapped {
      let (left, right) = (mesh.joints[a], mesh.joints[b])
      mesh.joints[a] = GLB.Joint(name: left.name, parent: left.parent, point: right.point)
      mesh.joints[b] = GLB.Joint(name: right.name, parent: right.parent, point: left.point)
    }
    for joint in layout.more {
      mesh.joints.append(GLB.Joint(name: joint.name, parent: joint.parent, point: mesh.joints[joint.parent].point))
      if joint.name == "TailTip" { split(&mesh, joint.parent) }
    }
    let scale = PersonalGLB.Model.scale(mesh.high - mesh.low, height)
    let rig: [[String: Any]] = mesh.joints.map {
      let p = $0.point * scale
      return ["name": $0.name, "parent": $0.parent, "pivot": [p.x, p.y, p.z]]
    }
    // The solver checks the names. It does not move a skeleton that it does not know.
    guard PersonalMotion.supports(Int32(species), rig: rig, parts: mesh.parts) else { return false }
    model.mesh = mesh
    return true
  }

  /// Gives the outer half of a limb to the last joint.
  private static func split(_ mesh: inout GLB.Mesh, _ root: Int) {
    let last = mesh.joints.count - 1, start = mesh.joints[root].point
    var tip = start
    for part in mesh.parts {
      for v in part.vertices where (0..<4).contains(where: { Int(v.skin[$0]) == root && v.skin[$0 + 4] > 127 }) {
        if simd_distance_squared(v.point, start) > simd_distance_squared(tip, start) { tip = v.point }
      }
    }
    let line = tip - start, length = simd_length_squared(line)
    guard length > 0 else { return }
    mesh.joints[last] = GLB.Joint(name: mesh.joints[last].name, parent: root, point: start + line * 0.5)
    for p in mesh.parts.indices {
      for i in mesh.parts[p].vertices.indices {
        var skin = mesh.parts[p].vertices[i].skin
        guard let own = (0..<4).first(where: { Int(skin[$0]) == root && skin[$0 + 4] > 0 }) else { continue }
        let t = min(1, max(0, (simd_dot(mesh.parts[p].vertices[i].point - start, line) / length - 0.35) / 0.3))
        let moved = UInt8((Float(skin[own + 4]) * t * t * (3 - 2 * t)).rounded())
        if moved == skin[own + 4] { skin[own] = UInt8(last) } else if moved > 0, let free = (0..<4).first(where: { skin[$0 + 4] == 0 }) {
          (skin[free], skin[free + 4]) = (UInt8(last), moved)
          skin[own + 4] -= moved
        }
        mesh.parts[p].vertices[i].skin = skin
      }
    }
  }
}
