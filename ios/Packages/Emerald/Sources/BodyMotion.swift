import simd

// Motion for imported bodies that no animator of their own species fits. PersonalRoles has given the joints names
// that this file reads. Each way to be built has a style of its own: two legs, four legs, wings, a long body, or none
// of these.
//
// A style is plain arithmetic on a BodyClock. It knows nothing of the battle, keeps no state between two frames and
// gives the same pose for the same clock, because the stage also asks for poses ahead of time.

/// What a move asks of a body.
enum Gesture: String, CaseIterable {
  case ram       // the whole body, also for anything unknown
  case bite      // head and jaw
  case horn      // head down, then up through the target
  case punch, slash, kick, stomp, tail
  case wing      // a blow with a wing
  case spin      // the whole body turns around
  case breath    // a beam, flame or spray from the mouth
  case hurl      // thrown or pushed away with both arms
  case summon    // calls something up: arms, wings or head rise, then fall on the hit
  case roar      // voice: chest out, jaw wide
  case glare     // a stare, a trick, a charm: hardly more than the head
  case guarding  // pulls everything in
  case boost     // gathers strength for itself
  case dance
}

struct BodyClock {
  /// Seconds, never stops. Idle motion runs on it.
  var time: Float = 0

  /// The gesture of this body's own move. Nil while it stands or is the target.
  var gesture: Gesture?
  /// Frames of this body's own move. It is loaded at about 90, sets off at 100 and strikes at 172. The clock can
  /// hold still before the strike for as long as the cartridge needs.
  var age: Float = 0
  /// Frames since the move hit, for both bodies. Negative until then, and always for a move that misses.
  var hit: Float = -1

  // The same as weights from 0 to 1. They are 0 for a body that only stands.
  /// Winds up, 24 to 90, and lets go until 145.
  var load: Float = 0
  /// Grows from the start to the blow, then fades with the way back. Only for moves that touch.
  var drive: Float = 0
  /// Like drive, for a move from afar: open from 42 to 99 and on until it is over.
  var cast: Float = 0
  /// Like cast, for a move on oneself or without damage.
  var hold: Float = 0
  /// Runs or flies over to the target. The stage moves the body, the style moves its limbs.
  var run: Float = 0
  /// Radians of the gait. One stride is a full turn.
  var phase: Float = 0
  /// The blow itself: 0 before the hit, 1 a few frames after it, 0 again on the way back.
  var blow: Float = 0

  /// Expects the other one's move.
  var brace: Float = 0
  /// Has just been struck: a jolt at once, then the swing back.
  var hurt: Float = 0
  var recoil: Float = 0

  /// The running move as the battle tells it.
  struct Act {
    var gesture: Gesture
    /// This body's own move, or that of the other one.
    var mine: Bool
    var age: Float
    var impact: Float
    var gallop: Float
    var gait: Float
    /// How much of the move is over.
    var resolve: Float
    var ranged: Bool
    var status: Bool
  }

  init(time: Float, act: Act? = nil) {
    self.time = time
    guard let act else { return }
    let stay = 1 - act.resolve
    hit = act.impact
    if act.mine {
      gesture = act.gesture
      age = act.age
      load = smooth(age, 24, 90) * (1 - smooth(age, 94, 145)) * stay
      if act.status {
        hold = smooth(age, 42, 99) * stay
      } else if act.ranged {
        cast = smooth(age, 42, 99) * stay
      } else {
        drive = smooth(age, 94, 167) * stay
        run = act.gallop * stay
        phase = act.gait
      }
      blow = hit < 0 ? 0 : smooth(hit, 0, 4) * (1 - smooth(hit, 9, 34))
    } else {
      brace = smooth(act.age, 67, 118) * stay * (1 - smooth(hit, 0, 6))
      if hit >= 0 {
        hurt = smooth(hit, 0, 3) * (1 - smooth(hit, 6, 20))
        recoil = smooth(hit, 7, 16) * (1 - smooth(hit, 18, 35))
      }
    }
  }
}

/// The joints of a body by what they are. All points are those of the bind pose: +Y up, +Z ahead, +X to its left.
struct BodyRig {
  typealias V = SIMD3<Float>

  /// The names of PersonalRoles without side and number.
  enum Part: String, CaseIterable {
    case root = "Body", chest = "Chest", neck = "Neck", head = "Head", jaw = "Jaw", tail = "Tail", ear = "Ear", crest = "Crest"
    case wing = "Wing", arm = "Arm", elbow = "Elbow", hand = "Hand", thigh = "Thigh", knee = "Knee", foot = "Foot"
    case frontThigh = "FrontHip", frontKnee = "FrontKnee", frontFoot = "FrontFoot", coil = "Back"
  }

  struct Bone {
    let index: Int
    /// -1 at the root.
    let parent: Int
    let part: Part?
    /// 1 on its left, -1 on its right, 0 for what has no side.
    let side: Float
    /// Place in a chain of the same part, 0 nearest to the body, and the length of that chain.
    let place: Int
    let count: Int
    let pivot: V
  }

  let bones: [Bone]
  let height: Float
  let low: V
  let high: V
  private let byPart: [Part: [Int]]

  init(_ joints: [RescueJoint]) {
    var parts = [Part?](), places = [Int](), sides = [Float]()
    for joint in joints {
      var name = joint.name.filter(\.isLetter), side: Float = 0
      if Part(rawValue: name) == nil, let first = name.first, first == "L" || first == "R" {
        side = first == "L" ? 1 : -1
        name.removeFirst()
      }
      let part = Part(rawValue: name)
      var place = 0, parent = joint.parent
      while parent >= 0 {
        if part != nil, parts[parent] == part { place += 1 }
        parent = joints[parent].parent
      }
      parts.append(part); places.append(place); sides.append(side)
    }
    var counts = places.map { $0 + 1 }
    for i in joints.indices.reversed() {
      var parent = joints[i].parent
      while parent >= 0 {
        if parts[parent] == parts[i] { counts[parent] = max(counts[parent], counts[i]) }
        parent = joints[parent].parent
      }
    }
    bones = joints.indices.map {
      Bone(index: $0, parent: joints[$0].parent, part: parts[$0], side: sides[$0], place: places[$0], count: counts[$0], pivot: joints[$0].pivot)
    }
    var table = [Part: [Int]]()
    for (i, part) in parts.enumerated() { if let part { table[part, default: []].append(i) } }
    byPart = table
    low = joints.reduce(V(repeating: .infinity)) { simd_min($0, $1.pivot) }
    high = joints.reduce(V(repeating: -.infinity)) { simd_max($0, $1.pivot) }
    height = max(0.01, high.y)
  }

  /// Every joint of a part, from the body outwards.
  func all(_ part: Part) -> [Bone] { (byPart[part] ?? []).map { bones[$0] } }
  func has(_ part: Part) -> Bool { byPart[part] != nil }
  /// The first joint of a part on one side.
  func one(_ part: Part, _ side: Float = 0) -> Bone? {
    byPart[part]?.first { side == 0 || bones[$0].side == side }.map { bones[$0] }
  }
  /// Whether `bone` hangs, at any depth, on `other`.
  func hangs(_ bone: Int, on other: Int) -> Bool {
    var i = bones[bone].parent
    while i >= 0 { if i == other { return true }; i = bones[i].parent }
    return false
  }
}

/// A pose in the making. Turns are about a joint's own pivot and carry everything that hangs on it.
struct BodyPose {
  typealias V = SIMD3<Float>
  typealias Q = simd_quatf
  typealias Matrix = simd_float4x4

  let rig: BodyRig
  private(set) var turns: [Q]
  private(set) var shifts: [V]

  init(_ rig: BodyRig) {
    self.rig = rig
    turns = Array(repeating: Q(angle: 0, axis: V(0, 1, 0)), count: rig.bones.count)
    shifts = Array(repeating: .zero, count: rig.bones.count)
  }

  /// Radians about the bind axes: x nods forward, y turns to its left, z tips to its right. Several calls add up.
  mutating func turn(_ bone: BodyRig.Bone?, _ x: Float = 0, _ y: Float = 0, _ z: Float = 0) {
    guard let bone else { return }
    turn(bone, Q(angle: y, axis: V(0, 1, 0)) * Q(angle: x, axis: V(1, 0, 0)) * Q(angle: z, axis: V(0, 0, 1)))
  }
  mutating func turn(_ bone: BodyRig.Bone?, _ q: Q) {
    guard let bone else { return }
    turns[bone.index] = simd_normalize(q * turns[bone.index])
  }
  /// The same for a left and a right limb: a positive y turns it inwards across the chest, a positive z lifts it
  /// away from the body.
  mutating func mirror(_ bone: BodyRig.Bone?, _ x: Float = 0, _ y: Float = 0, _ z: Float = 0) {
    guard let bone else { return }
    turn(bone, x, -bone.side * y, bone.side * z)
  }
  /// Moves a joint and what hangs on it, in the units of the model.
  mutating func move(_ bone: BodyRig.Bone?, _ v: V) {
    guard let bone else { return }
    shifts[bone.index] += v
  }

  private func local(_ i: Int) -> Matrix {
    let p = rig.bones[i].pivot
    var m = Matrix(turns[i])
    m.columns.3 = SIMD4(p - turns[i].act(p) + shifts[i], 1)
    return m
  }
  /// Where a joint's frame is now.
  func world(_ i: Int) -> Matrix {
    var m = local(i), parent = rig.bones[i].parent
    while parent >= 0 { m = local(parent) * m; parent = rig.bones[parent].parent }
    return m
  }
  /// Where a point of the bind pose that is fixed to a joint is now.
  func place(_ i: Int, _ point: V) -> V { let q = world(i) * SIMD4(point, 1); return V(q.x, q.y, q.z) }

  /// Bends a limb of two parts so that its end stands at a point of the world, whatever the body above does.
  /// Call it last, after everything that moves the body. `pole` is where the knee or elbow points, `level` how much
  /// the end keeps the direction it has in the bind pose.
  mutating func reach(_ top: BodyRig.Bone?, _ middle: BodyRig.Bone?, _ end: BodyRig.Bone?, to target: V, pole: V, weight: Float = 1, level: Float = 1) {
    guard let top, let middle, let end, weight > 0, rig.hangs(middle.index, on: top.index), rig.hangs(end.index, on: middle.index) else { return }
    let before = (turns[top.index], turns[middle.index], turns[end.index])
    let root = place(top.index, top.pivot), a = simd_distance(top.pivot, middle.pivot), b = simd_distance(middle.pivot, end.pivot)
    guard a > 1e-4, b > 1e-4 else { return }
    let way = target - root, far = simd_length(way)
    guard far > 1e-4 else { return }
    let d = min(max(far, abs(a - b) + 1e-3), (a + b) * 0.999), ahead = way / far
    // The knee lies on a circle around the line from hip to foot, at the side of the pole.
    var out = pole - ahead * simd_dot(pole, ahead)
    out = simd_length(out) > 1e-4 ? simd_normalize(out) : V(0, 0, 1)
    let along = (a * a - b * b + d * d) / (2 * d), off = max(0, a * a - along * along).squareRoot()
    let knee = root + ahead * along + out * off, foot = root + ahead * d
    aim(top.index, from: top.pivot, over: middle.pivot, at: knee)
    aim(middle.index, from: middle.pivot, over: end.pivot, at: foot)
    if level > 0 {
      let parent = rig.bones[end.index].parent
      let flat = simd_normalize(simd_quatf(world(parent))).inverse
      turns[end.index] = simd_slerp(turns[end.index], flat, level)
    }
    if weight < 1 {
      turns[top.index] = simd_slerp(before.0, turns[top.index], weight)
      turns[middle.index] = simd_slerp(before.1, turns[middle.index], weight)
      turns[end.index] = simd_slerp(before.2, turns[end.index], weight)
    }
  }
  /// Turns joint `i` so that the bind point `over`, fixed to it, comes to lie in the direction of `goal`.
  private mutating func aim(_ i: Int, from pivot: V, over: V, at goal: V) {
    let now = place(i, over) - place(i, pivot), want = goal - place(i, pivot)
    guard simd_length(now) > 1e-5, simd_length(want) > 1e-5 else { return }
    let spin = simd_quatf(from: simd_normalize(now), to: simd_normalize(want))
    guard spin.vector.x.isFinite, spin.vector.w.isFinite else { return }
    let parent = rig.bones[i].parent, frame = parent < 0 ? Q(angle: 0, axis: V(0, 1, 0)) : simd_normalize(simd_quatf(world(parent)))
    turns[i] = simd_normalize(frame.inverse * spin * frame * turns[i])
  }

  func palette() -> [Matrix] {
    var result = [Matrix]()
    result.reserveCapacity(rig.bones.count)
    for bone in rig.bones { result.append(bone.parent < 0 ? local(bone.index) : result[bone.parent] * local(bone.index)) }
    return result
  }
}

protocol BodyStyle {
  init(_ rig: BodyRig)
  func pose(_ clock: BodyClock, _ pose: inout BodyPose)
}

final class BodyMotion {
  enum Build: String { case biped, quadruped, winged, serpent, floater }

  let rig: BodyRig
  let build: Build
  private let style: any BodyStyle

  init(_ joints: [RescueJoint]) {
    let rig = BodyRig(joints)
    self.rig = rig
    build = Self.build(rig)
    switch build {
    case .biped: style = BipedStyle(rig)
    case .quadruped: style = QuadrupedStyle(rig)
    case .winged: style = WingedStyle(rig)
    case .serpent: style = SerpentStyle(rig)
    case .floater: style = FloaterStyle(rig)
    }
  }

  static func build(_ rig: BodyRig) -> Build {
    if rig.has(.frontThigh) { return .quadruped }
    // Dragons stand on two legs and have arms. Birds have wings in place of them.
    if rig.has(.wing), !rig.has(.arm) { return .winged }
    // Some files name the joints of spread wings after an arm: a long way out, and not hanging down.
    if !rig.has(.wing), rig.has(.tail), let arm = rig.one(.arm, 1), let hand = rig.one(.hand, 1),
      rig.hangs(hand.index, on: arm.index), hand.pivot.x - arm.pivot.x > 0.37 * rig.height,
      hand.pivot.y > arm.pivot.y - 0.15 * rig.height || rig.has(.neck)
    {
      return .winged
    }
    if WingedStyle.hasWingPlumes(rig) { return .winged }
    if swims(rig) { return .floater }
    if rig.has(.thigh) { return .biped }
    if rig.has(.coil) || !rig.has(.arm) && rig.all(.tail).contains(where: { $0.count > 2 }) { return .serpent }
    return .floater
  }

  /// The fins of a fish are named like arms and legs, but they have no elbow or knee and point back.
  private static func swims(_ rig: BodyRig) -> Bool {
    guard rig.has(.tail), rig.has(.arm), !rig.has(.elbow), !rig.has(.knee),
      let thigh = rig.one(.thigh, 1), let foot = rig.one(.foot, 1) else { return false }
    let fin = foot.pivot - thigh.pivot
    return -fin.y < simd_length(SIMD2(fin.x, fin.z))
  }

  func palette(_ clock: BodyClock) -> [simd_float4x4] {
    var pose = BodyPose(rig)
    style.pose(clock, &pose)
    return pose.palette()
  }
}
