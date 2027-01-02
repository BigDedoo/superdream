#if canImport(ModelImport)
  import ModelImport
#endif
import simd

/// Lets any imported body play AppearanceMotion, the motion that the public roster uses.
///
/// That motion reads joint names and pivots, not joint numbers. Skeletons of other tools name the same parts in
/// their own way, so read each name as a part of a body, keep the joints that the motion moves and give them the
/// names it knows. All other joints (fingers, lids, helpers) join the nearest kept one. A body without a usable
/// skeleton gets a small one that lets it breathe, lean and look around.
nonisolated enum PersonalRoles {
  typealias V = SIMD3<Float>
  typealias Matrix = simd_float4x4

  /// Written to a model's manifest. Never run a species' own animator on such a rig: it counts on its own joints.
  static let tag = SpeciesAppearance.Pack.roles
  /// What a skin palette holds.
  static let limit = 64

  enum Part: String {
    case torso = "Chest", neck = "Neck", head = "Head", jaw = "Jaw", tail = "Tail", ear = "Ear", crest = "Crest"
    case wing = "Wing", arm = "Arm", forearm = "Elbow", hand = "Hand", thigh = "Thigh", shin = "Knee", foot = "Foot"
    case frontThigh = "FrontHip", frontShin = "FrontKnee", frontFoot = "FrontFoot", coil = "Back"

    /// Motion adds up along a chain. Keep this many joints of one.
    var most: Int {
      switch self {
      case .tail: return 4
      case .coil: return 6
      case .neck, .ear, .crest, .wing: return 2
      default: return 1
      }
    }
    var sided: Bool {
      switch self {
      case .torso, .neck, .head, .jaw, .tail, .coil: return false
      default: return true
      }
    }
  }

  // MARK: Names

  /// "004 LForeArm", "LForeArm_61", "Bip001 L Forearm" and "left_arm_02" are words with a side.
  private static func words(_ name: String) -> [String] {
    var result = [String](), word = ""
    let letters = Array(name)
    func close() { if !word.isEmpty { result.append(word.lowercased()); word = "" } }
    for (i, c) in letters.enumerated() {
      guard c.isASCII, c.isLetter else { close(); continue }
      if c.isUppercase, let last = word.last {
        // A new word starts after a small letter, and at the last capital of a run: LForeArm, TailA.
        let next = i + 1 < letters.count ? letters[i + 1] : " "
        if last.isLowercase || next.isLowercase { close() }
      }
      word.append(c)
    }
    close()
    return result
  }

  /// Joints that carry no motion of their own, whatever else their name says.
  private static let silent: Set<String> = [
    "end", "ik", "pole", "target", "twist", "roll", "helper", "ctrl", "control", "locator", "light", "camera", "skin",
    "eye", "eyes", "eyelid", "lid", "iris", "pupil", "brow", "finger", "thumb", "index", "middle", "ring", "pinky", "toe",
    "claw", "nail", "tongue", "teeth", "tooth", "nose", "upper" /* beak, jaw */, "weapon", "lod", "sub", "nub",
  ]
  private static let filler: Set<String> = [
    "bip", "bone", "joint", "jnt", "def", "rig", "armature", "pg", "pt", "pm", "mixamorig", "l", "r", "left", "right",
  ]

  /// 1 for a left joint, -1 for a right one, if its name tells.
  private static func side(_ name: String) -> Float? {
    let all = Set(words(name.split(whereSeparator: { $0 == ":" || $0 == "|" }).last.map(String.init) ?? name))
    let left = all.contains("l") || all.contains("left"), right = all.contains("r") || all.contains("right")
    return left == right ? nil : left ? 1 : -1
  }

  /// Left and right of the kept joints. A pose, a tail or a weapon to one side moves the middle of a body, so the names
  /// go first, then the joint above. Some artists name the sides as the viewer sees them.
  private static func sides(_ joints: [GLB.Joint], _ lines: [[Int]], _ parts: [Part?], _ middle: Float) -> [Float] {
    var said = joints.indices.map { parts[$0]?.sided == true ? side(joints[$0].name) : nil }
    func mean(_ s: Float) -> Float? {
      let x = joints.indices.filter { said[$0] == s }.map { joints[$0].point.x }
      return x.isEmpty ? nil : x.reduce(0, +) / Float(x.count)
    }
    var middle = middle
    if let left = mean(1), let right = mean(-1) {
      middle = (left + right) / 2
      if left < right { said = said.map { $0.map { -$0 } } }
    }
    return joints.indices.map { i in
      said[i] ?? lines[i].lazy.compactMap { said[$0] }.first ?? (joints[i].point.x < middle ? -1 : 1)
    }
  }

  static func part(_ name: String) -> Part? {
    let tail = name.split(whereSeparator: { $0 == ":" || $0 == "|" }).last.map(String.init) ?? name
    let all = words(tail)
    // "upper_arm.L" and "L UpperArm". Any other upper part is half of a beak or jaw.
    let plain = all.filter { $0.count > 1 && !filler.contains($0) }
    if plain.suffix(2) == ["upper", "arm"] { return .arm }
    if plain.suffix(2) == ["upper", "leg"] { return .thigh }
    guard silent.isDisjoint(with: all) else { return nil }
    // Single letters number the copies of a part: FeelerA, TailB.
    let key = plain.joined()
    switch key {
    case "spine", "chest", "ribs", "thorax", "torso", "body", "abdomen", "stomach", "belly": return .torso
    case "neck": return .neck
    case "head", "face": return .head
    case "jaw", "lowerjaw", "lowerbeak", "chin", "rootjaw": return .jaw
    case "tail": return .tail
    case "ear": return .ear
    case "wing": return .wing
    case "arm", "uparm", "upperarm", "humerus": return .arm
    case "forearm", "lowerarm", "elbow": return .forearm
    case "hand", "wrist", "palm": return .hand
    case "thigh", "upleg", "upperleg", "femur": return .thigh
    case "leg", "calf", "shin", "lowerleg", "knee": return .shin
    case "foot", "ankle": return .foot
    case "feeler", "hair", "antenna", "leaf", "petal", "fin", "crest", "mane", "whisker", "barbel", "tentacle", "flower",
      "bulb", "crown", "fringe", "feather", "ribbon", "scarf", "fur", "tuft": return .crest
    default: return nil
    }
  }

  // MARK: Rigs

  /// False leaves the model as it is.
  static func fit(_ model: inout PersonalGLB.Model, national: Int? = nil) -> Bool {
    let size = model.mesh.high - model.mesh.low
    guard size.min() > 0, size.max().isFinite, !model.mesh.parts.isEmpty,
      // The skin of a body that came without one has to fit into the game's largest mesh too.
      model.mesh.parts.reduce(0, { $0 + 28 * $1.vertices.count + 4 * $1.indices.count }) <= 8 << 20 else { return false }
    let ahead = facing(model.mesh)
    if let rig = named(ahead, ahead.high - ahead.low) {
      model.mesh = rig
    } else if let national, var rig = PersonalSkeleton.fit(model.mesh, national) {
      let turned = rig.high - rig.low
      if rig.joints.contains(where: { $0.name.hasSuffix("Elbow") }) {
        lowerArms(&rig, turned, [])
      }
      lay(&rig, turned, from: 3)
      model.mesh = rig
    } else {
      model.mesh = plain(model.mesh, size)
    }
    // ArtworkCheck reads a rig of 26 joints as the public Wurmple.
    if model.mesh.joints.count == 26 { model.mesh.joints.append(GLB.Joint(name: "Spare", parent: 0, point: model.mesh.joints[0].point)) }
    model.byName = true
    return true
  }

  /// Some models look to one side or back. Their limbs tell where ahead is, if the way from the tail to the head agrees.
  private static func facing(_ source: GLB.Mesh) -> GLB.Mesh {
    let joints = source.joints, parts = joints.map { part($0.name) }
    func middle(_ wanted: [Part], _ s: Float? = nil) -> V? {
      let points = joints.indices.filter { i in
        parts[i].map(wanted.contains) == true && (s == nil || side(joints[i].name) == s)
      }.map { joints[$0].point }
      return points.isEmpty ? nil : points.reduce(.zero, +) / Float(points.count)
    }
    var across = V.zero
    for p in [Part.arm, .thigh, .shin] { if let l = middle([p], 1), let r = middle([p], -1) { across += l - r } }
    guard let head = middle([.head]), let back = middle([.tail]) ?? middle([.thigh, .shin]), simd_length(across) > 0 else { return source }
    let yaw = atan2(-across.z, across.x), line = head - back
    let other = atan2(line.x, line.z), apart = abs(remainder(yaw - other, 2 * .pi))
    return abs(yaw) > 0.6 && apart < 0.6 ? PersonalSkeleton.turned(source, -yaw * 180 / .pi) : source
  }

  private static func named(_ source: GLB.Mesh, _ size: V) -> GLB.Mesh? {
    let joints = source.joints
    guard !joints.isEmpty, source.parts.allSatisfy(\.skinned),
      joints.enumerated().allSatisfy({ $0.element.parent < $0.offset }) else { return nil }
    var parts = joints.map { part($0.name) }
    func above(_ i: Int) -> [Int] {
      var result = [Int](), p = joints[i].parent
      while p >= 0 { result.append(p); p = joints[p].parent }
      return result
    }
    let lines = joints.indices.map(above)

    // A skeleton that calls the thigh a leg.
    for i in joints.indices where parts[i] == .shin && !lines[i].contains(where: { parts[$0] == .thigh || parts[$0] == .shin }) {
      parts[i] = .thigh
    }
    // The long spine of a snake crawls. Any other spine is one chest.
    let spine = joints.indices.filter { parts[$0] == .torso }
    if !parts.contains(.thigh), !parts.contains(.arm),
      spine.contains(where: { i in lines[i].filter { parts[$0] == .torso }.count >= 5 }) {
      for i in spine { parts[i] = .coil }
    }
    frontLegs(joints, lines, size, source.low.y, &parts)
    // A round body has no spine. Its waist is the chest then, and the legs stay on the ground.
    let hips = joints.indices.first { ["hips", "waist", "pelvis"].contains(words(joints[$0].name).last { $0.count > 1 } ?? "") }
    let round = !parts.contains(.torso) && !parts.contains(.coil) && hips != nil
    if round, let hips { parts[hips] = .torso }

    // Spread the kept joints evenly over each chain of one part.
    var depth = [Int](repeating: 0, count: joints.count), length = [Int](repeating: 0, count: joints.count)
    for i in joints.indices {
      guard let p = parts[i] else { continue }
      depth[i] = lines[i].filter { parts[$0] == p }.count
      for j in lines[i] + [i] where parts[j] == p { length[j] = max(length[j], depth[i] + 1) }
    }
    var kept = joints.indices.filter { i in
      guard let p = parts[i] else { return false }
      let d = depth[i], n = length[i]
      return n <= p.most ? true : d == 0 || d * p.most / n != (d - 1) * p.most / n
    }
    // Decoration goes first when a palette is full.
    for spare in [Part.crest, .ear, .wing, .tail] {
      while kept.count >= limit, let i = kept.lastIndex(where: { parts[$0] == spare }) { kept.remove(at: i) }
    }
    // Arms or ears alone do not make a body move.
    guard kept.count < limit, kept.contains(where: { [.torso, .head, .neck, .coil, .tail].contains(parts[$0]) }) else { return nil }

    var slot = [Int](repeating: 0, count: joints.count), used: Set<String> = ["Body"]
    let middle = (source.low.x + source.high.x) / 2
    var mesh = source
    mesh.joints = [GLB.Joint(name: "Body", parent: -1,
                             point: hips.map { joints[$0].point } ?? V(middle, source.low.y + 0.35 * size.y, (source.low.z + source.high.z) / 2))]
    let keep = Set(kept), sides = sides(joints, lines, parts, middle)
    for i in joints.indices {
      let parent = joints[i].parent < 0 || round && parts[i] == .thigh ? 0 : slot[joints[i].parent]
      guard keep.contains(i), let p = parts[i] else { slot[i] = parent; continue }
      // The first digit is the joint's place in its chain, for motion that travels along it.
      let stem = (p.sided ? sides[i] < 0 ? "R" : "L" : "") + p.rawValue
      let place = min(9, 1 + lines[i].filter { keep.contains($0) && parts[$0] == p }.count)
      var name = p.most > 1 ? "\(stem)\(place)" : stem, copy = 1
      while !used.insert(name).inserted { copy += 1; name = "\(stem)\(place)\(copy)" }
      slot[i] = mesh.joints.count
      mesh.joints.append(GLB.Joint(name: name, parent: parent, point: joints[i].point))
    }
    for p in mesh.parts.indices {
      for v in mesh.parts[p].vertices.indices { mesh.parts[p].vertices[v].skin = merged(mesh.parts[p].vertices[v].skin, slot) }
    }
    // An elbow and fingers tell a long arm from a wing.
    let fingers = Set(joints.indices.filter { !Set(words(joints[$0].name)).isDisjoint(with: ["finger", "thumb"]) }.map { slot[$0] })
    lowerArms(&mesh, size, parts.contains(.thigh) ? fingers : [])
    // A snake is bound standing on the tip of its tail.
    let tails = kept.filter { parts[$0] == .tail }
    if !parts.contains(where: { $0 == .thigh || $0 == .arm || $0 == .wing }), tails.count > 2, let tip = tails.last,
      let top = kept.map({ joints[$0].point.y }).max(), top - joints[tip].point.y > 0.3 * size.y { lay(&mesh, size, from: 2.5) }
    return mesh
  }

  /// Two influences that now name the same joint become one.
  private static func merged(_ skin: SIMD8<UInt8>, _ slot: [Int]) -> SIMD8<UInt8> {
    var result = SIMD8<UInt8>(repeating: 0), count = 0
    for k in 0..<4 where skin[k + 4] > 0 {
      let joint = UInt8(slot[Int(skin[k])])
      if let same = (0..<count).first(where: { result[$0] == joint }) { result[same + 4] += skin[k + 4] } else {
        (result[count], result[count + 4]) = (joint, skin[k + 4])
        count += 1
      }
    }
    return result
  }

  /// Four-legged skeletons call the front legs arms. Arms that reach the ground in front of the hind legs are legs.
  private static func frontLegs(_ joints: [GLB.Joint], _ lines: [[Int]], _ size: V, _ ground: Float, _ parts: inout [Part?]) {
    let hind = joints.indices.filter { parts[$0] == .thigh }.map { joints[$0].point.z }
    guard let back = hind.max() else { return }
    let arms = joints.indices.filter { parts[$0] == .arm }
    func stands(_ arm: Int) -> Bool {
      let limb = joints.indices.filter { lines[$0].contains(arm) }
      guard let tip = (limb + [arm]).min(by: { joints[$0].point.y < joints[$1].point.y }) else { return false }
      let drop = joints[arm].point - joints[tip].point
      return joints[tip].point.y - ground < 0.2 * size.y && drop.y > abs(drop.x) && drop.y > 0.1 * size.y
        && joints[arm].point.z - back > 0.15 * size.z
    }
    // One paw may be raised.
    let standing = arms.filter(stands), pair = arms.count == 2 && !standing.isEmpty
    for arm in pair ? arms : standing {
      let limb = joints.indices.filter { lines[$0].contains(arm) }
      parts[arm] = .frontThigh
      for i in limb {
        if parts[i] == .forearm { parts[i] = .frontShin } else if parts[i] == .hand { parts[i] = .frontFoot }
      }
    }
  }

  /// Artists bind a body with its arms stretched out to the sides. Nobody stands like that: lower them.
  private static func lowerArms(_ mesh: inout GLB.Mesh, _ size: V, _ fingers: Set<Int>) {
    var turns = [Int: Matrix]()
    for (i, joint) in mesh.joints.enumerated() where joint.name.dropFirst().hasPrefix(Part.arm.rawValue) {
      // The skin of the limb says where it ends. Hands are often not joints of their own.
      var below: Set<Int> = [i]
      for (k, other) in mesh.joints.enumerated() where below.contains(other.parent) { below.insert(k) }
      var far = joint.point
      for part in mesh.parts {
        for v in part.vertices {
          guard let k = (0..<4).max(by: { v.skin[$0 + 4] < v.skin[$1 + 4] }), below.contains(Int(v.skin[k])) else { continue }
          if simd_distance_squared(v.point, joint.point) > simd_distance_squared(far, joint.point) { far = v.point }
        }
      }
      let reach = far - joint.point, length = simd_length(reach)
      // Longer limbs are wings.
      let armed = !below.isDisjoint(with: fingers) && below.contains { mesh.joints[$0].name.contains(Part.forearm.rawValue) }
      guard length > 0.05 * size.y, length < (armed ? 0.85 : 0.75) * size.y, abs(reach.x) > 0.7 * length else { continue }
      let down = atan2(-reach.y, abs(reach.x)), goal: Float = 0.95
      guard down > -0.6, down < 0.6 else { continue }
      let turn = Matrix(simd_quatf(angle: (reach.x > 0 ? -1 : 1) * (goal - down), axis: V(0, 0, 1)))
      turns[i] = about(joint.point, turn)
    }
    guard !turns.isEmpty else { return }
    var pose = [Matrix]()
    for (i, joint) in mesh.joints.enumerated() {
      let parent = joint.parent < 0 ? matrix_identity_float4x4 : pose[joint.parent]
      pose.append(turns[i].map { parent * $0 } ?? parent)
    }
    func placed(_ m: Matrix, _ p: V, _ w: Float) -> V { let q = m * SIMD4(p, w); return V(q.x, q.y, q.z) }
    mesh.joints = mesh.joints.enumerated().map { i, j in
      GLB.Joint(name: j.name, parent: j.parent, point: placed(j.parent < 0 ? matrix_identity_float4x4 : pose[j.parent], j.point, 1))
    }
    (mesh.low, mesh.high) = (V(repeating: .infinity), V(repeating: -.infinity))
    for p in mesh.parts.indices {
      for v in mesh.parts[p].vertices.indices {
        let old = mesh.parts[p].vertices[v]
        var point = V.zero, normal = V.zero
        for k in 0..<4 where old.skin[k + 4] > 0 {
          let m = pose[Int(old.skin[k])], w = Float(old.skin[k + 4]) / 255
          point += placed(m, old.point, 1) * w
          normal += placed(m, old.normal, 0) * w
        }
        let length = simd_length(normal)
        mesh.parts[p].vertices[v].point = point
        mesh.parts[p].vertices[v].normal = length > 0 ? normal / length : old.normal
        mesh.low = simd_min(mesh.low, point)
        mesh.high = simd_max(mesh.high, point)
      }
    }
  }

  private static func about(_ p: V, _ turn: Matrix) -> Matrix {
    var m = turn
    let q = turn * SIMD4(p, 0)
    m[3] = SIMD4(p - V(q.x, q.y, q.z), 1)
    return m
  }

  /// No skeleton, or one without readable names: the feet stay, the body breathes and the top looks around.
  private static func plain(_ source: GLB.Mesh, _ size: V) -> GLB.Mesh {
    var mesh = source
    let middle = (source.low + source.high) / 2
    func at(_ y: Float) -> V { V(middle.x, source.low.y + y * size.y, middle.z) }
    mesh.joints = [
      GLB.Joint(name: "Body", parent: -1, point: at(0)), GLB.Joint(name: "Chest", parent: 0, point: at(0.25)),
      GLB.Joint(name: "Neck", parent: 1, point: at(0.6)),
    ]
    func ease(_ x: Float, _ a: Float, _ b: Float) -> Float {
      let t = min(1, max(0, (x - a) / (b - a)))
      return t * t * (3 - 2 * t)
    }
    mesh.parts = source.parts.map { part in
      let vertices = part.vertices.map { old in
        var v = old
        let y = (v.point.y - source.low.y) / size.y
        let chest = Int((255 * ease(y, 0.06, 0.5)).rounded()), neck = Int((255 * ease(y, 0.45, 0.85)).rounded())
        v.skin = SIMD8(0, 1, 2, 0, UInt8(255 - chest), UInt8(chest - min(chest, neck)), UInt8(min(chest, neck)), 0)
        return v
      }
      return GLB.Part(vertices: vertices, indices: part.indices, skinned: true, texture: part.texture)
    }
    // Nothing else is this thin: a long fish or snake.
    lay(&mesh, size, from: 3)
    return mesh
  }

  /// Bends a body that stands like a pole: the rear winds over the ground, the front rises and looks ahead.
  private static func lay(_ mesh: inout GLB.Mesh, _ size: V, from ratio: Float) {
    let slender = size.y / max(size.x, size.z), low = mesh.low.y, count = 96
    guard slender > ratio else { return }
    var axis = V.zero, total: Float = 0
    for part in mesh.parts { for v in part.vertices { axis += v.point; total += 1 } }
    axis /= max(1, total)
    func ease(_ x: Float, _ a: Float, _ b: Float) -> Float {
      let t = min(1, max(0, (x - a) / (b - a)))
      return t * t * (3 - 2 * t)
    }
    // How far the belly reaches out of the axis, so that thin and thick parts both rest on the ground.
    var belly = [Float](repeating: 0, count: count + 1)
    for part in mesh.parts {
      for v in part.vertices {
        let i = min(count, max(0, Int((v.point.y - low) / size.y * Float(count))))
        belly[i] = max(belly[i], v.point.z - axis.z)
      }
    }
    belly = belly.indices.map { i in
      let near = belly[max(0, i - 4)...min(count, i + 4)]
      return near.reduce(0, +) / Float(near.count)
    }
    let wave = min(1, max(0, 0.25 * (slender - 3)))
    var turns = [simd_quatf](), line = [V](), at = V.zero
    for i in 0...count {
      let s = Float(i) / Float(count), flat = 1 - ease(s, 0.45, 0.8)
      let turn = simd_quatf(angle: wave * (1 - ease(s, 0.4, 0.7)) * sin(3 * .pi * s), axis: V(0, 1, 0)) * simd_quatf(angle: flat * .pi / 2, axis: V(1, 0, 0))
      turns.append(turn)
      line.append(at + V(0, flat * belly[i], 0))
      at += turn.act(V(0, size.y / Float(count), 0))
    }
    func bend(_ p: V) -> (V, simd_quatf) {
      let x = min(1, max(0, (p.y - low) / size.y)) * Float(count), i = min(count - 1, Int(x)), f = x - Float(i)
      let turn = simd_slerp(turns[i], turns[i + 1], f)
      return (simd_mix(line[i], line[i + 1], V(repeating: f)) + turn.act(V(p.x - axis.x, 0, p.z - axis.z)), turn)
    }
    mesh.joints = mesh.joints.map { GLB.Joint(name: $0.name, parent: $0.parent, point: bend($0.point).0) }
    (mesh.low, mesh.high) = (V(repeating: .infinity), V(repeating: -.infinity))
    for p in mesh.parts.indices {
      for v in mesh.parts[p].vertices.indices {
        let (point, turn) = bend(mesh.parts[p].vertices[v].point)
        mesh.parts[p].vertices[v].point = point
        mesh.parts[p].vertices[v].normal = turn.act(mesh.parts[p].vertices[v].normal)
        mesh.low = simd_min(mesh.low, point)
        mesh.high = simd_max(mesh.high, point)
      }
    }
  }
}
