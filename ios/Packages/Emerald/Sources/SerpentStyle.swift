import simd

/// A long body without legs. The back rises from the bend at the belly, the tail runs the other way.
struct SerpentStyle: BodyStyle {
  private typealias V = SIMD3<Float>
  private typealias Q = simd_quatf
  private typealias Bone = BodyRig.Bone

  private let root: Bone?
  private let spine, tail, heads, jaws, frills: [Bone]
  private let h, length, base, rear: Float
  private let crawling, swimming: Bool
  private let bendCount, segments: Int
  /// How steep each joint of the spine stands: a link that lies on the ground cannot lean into it.
  private let upright: [Int: Float]
  /// A body much longer than high has little room to nod.
  private let room: Float
  /// Points of the skin that come near the ground when the body nods: below the chin of a head that is carried low, and
  /// the breast ahead of a neck that rises from a belly on the ground.
  private let under: [(bone: Int, point: V)]

  init(_ rig: BodyRig) {
    root = rig.one(.root)
    spine = rig.all(.chest) + rig.all(.coil) + rig.all(.neck)
    bendCount = rig.one(.coil)?.count ?? 0
    segments = max(1, bendCount + (rig.one(.neck)?.count ?? 0))
    tail = rig.all(.tail)
    heads = rig.all(.head)
    jaws = rig.all(.jaw)
    frills = rig.all(.ear) + rig.all(.crest) + rig.all(.arm)
    let bend = (spine.first ?? root)?.pivot ?? .zero
    let nose = heads.first?.pivot ?? spine.last?.pivot ?? bend
    let tip = tail.last?.pivot ?? bend
    h = rig.height
    length = max(h, rig.high.z - rig.low.z)
    base = max(h * 0.4, nose.z - bend.z)
    rear = max(h * 0.5, bend.z - tip.z)
    crawling = !rig.has(.coil) && !rig.has(.neck) && nose.z - bend.z > 0.5 * h && tip.y < 0.7 * h
      && (rig.has(.foot) || tip.y > 0.85 * bend.y)
    room = min(1, 1.6 * h / length)
    var steep = [Int: Float]()
    for b in spine {
      guard let next = rig.bones.first(where: { $0.parent == b.index && ($0.part == .coil || $0.part == .neck || $0.part == .head) })
      else { continue }
      let way = next.pivot - b.pivot
      steep[b.index] = smooth(way.y / max(1e-4, simd_length(way)), 0.05, 0.6)
    }
    upright = steep
    var points = [(bone: Int, point: V)]()
    if let neck = rig.one(.neck), neck.parent >= 0, rig.bones[neck.parent].part == .coil {
      let last = rig.bones[neck.parent].pivot
      if last.y < 0.15 * h { points.append((neck.parent, V(neck.pivot.x, (last.y + neck.pivot.y) * 0.5, neck.pivot.z))) }
    }
    swimming = !crawling && (tip.y > 0.48 * h || nose.y - tip.y < 0.28 * h && !rig.has(.coil))
    if let head = heads.first, head.pivot.y < 0.7 * h, head.pivot.z - bend.z > 0.3 * h {
      points.append((head.index, V(head.pivot.x, 0.05 * h, head.pivot.z + 0.55 * h)))
    }
    under = points
  }

  /// Each angle below is the direction of a whole segment. Only the difference belongs to its joint.
  private func bend(_ b: Bone, _ p: inout BodyPose, _ pitch: Float, _ yaw: Float, _ roll: Float) {
    var parent = b.parent
    p.turn(b, pitch, yaw, roll)
    var frame = Q(angle: 0, axis: V(0, 1, 0))
    while parent >= 0 {
      frame = p.turns[parent] * frame
      parent = p.rig.bones[parent].parent
    }
    p.turn(b, frame.inverse)
  }

  func pose(_ c: BodyClock, _ p: inout BodyPose) {
    let t = c.time, wind = c.load, hit = c.blow, cast = c.cast, hold = c.hold
    let still = 1 - 0.75 * max(max(wind, c.drive), max(cast, hold), max(c.brace, c.hurt))
    let beat = 3.1 * t + 0.32 * sin(1.7 * t)
    let glide = c.run * (1 - smooth(c.age, 139, 169))
    let shock = c.hurt * smooth(c.hit, 0, 7)
    let shake = shock - 0.44 * c.recoil
    let spring = smooth(c.age, 127, 168) * c.drive
    let strike = 0.28 * c.drive + 0.72 * spring
    let gather = wind + 0.46 * c.brace
    var back = -0.33 * gather + 0.47 * strike - 0.24 * shake
    var curve = 0.43 * gather - 0.16 * strike
    var side = 0.12 * wind - 0.12 * shake, twist = 0.14 * gather
    var nod = 0.11 * gather + 0.09 * strike - 0.18 * shake
    var jaw = 0.025 + 0.02 * sin(beat) + 0.21 * c.hurt
    var curl = 0.38 * wind + 0.10 * c.brace, whip: Float = 0, spin: Float = 0
    var rise: Float = 0, flare = wind * 0.36 + hit
    switch c.gesture {
    case .ram:
      back += 0.15 * spring + 0.07 * hit
      nod += 0.25 * strike
    case .bite:
      back += 0.2 * spring
      jaw += 0.59 * (0.6 * wind + c.drive) * (1 - smooth(c.hit, 0, 5))
      nod += 0.19 * hit - 0.2 * c.drive
    case .horn:
      back += 0.18 * c.drive - 0.38 * hit
      nod += 0.46 * c.drive - 0.78 * hit
    case .punch, .slash, .wing:
      let cut: Float = c.gesture == .slash ? 1 : c.gesture == .wing ? -0.85 : 0.65
      side += cut * (0.22 * wind - 0.45 * spring)
      twist += cut * (0.52 * wind - 0.85 * spring)
      flare += 1.4 * strike
    case .kick, .tail:
      whip = c.gesture == .tail ? 1 : -0.76
      spin = whip * (-0.52 * wind + 1.72 * c.drive)
      back -= 0.62 * strike
      twist -= 0.53 * whip * strike
    case .stomp:
      back += 0.29 * spring
      rise = 0.14 * c.drive * (1 - spring)
      nod += 0.35 * strike
    case .spin:
      spin = 2 * .pi * smooth(c.age, 87, 172) - 0.42 * wind
      curl += 0.69 * c.drive
      side -= 0.29 * strike
    case .breath:
      back += 0.13 * cast - 0.13 * hit
      curve -= 0.4 * cast
      nod -= 0.18 * cast
      jaw += 0.5 * cast
      flare += cast
    case .hurl:
      back += 0.47 * cast - 0.26 * wind
      nod += 0.29 * cast
      twist -= 0.46 * cast
      flare += cast
    case .summon:
      back += 0.46 * hit
      nod += 0.69 * hit - 0.46 * cast
      side -= 0.22 * cast
      flare += cast
    case .roar:
      nod -= 0.42 * hold
      jaw += 0.66 * hold
      side += 0.07 * sin(16 * t) * hold
      flare += hold
    case .glare:
      back += 0.24 * hold
      nod += 0.18 * hold
      side -= 0.18 * hold
      twist -= 0.26 * hold
    case .guarding:
      curl += 0.96 * hold
      curve += 0.55 * hold
      back += 0.17 * hold
      nod += 0.38 * hold
    case .boost:
      curve -= 0.43 * hold
      back -= 0.13 * hold
      nod -= 0.28 * hold
      flare += 1.3 * hold
    case .dance:
      side += 0.38 * hold * sin(6.7 * t)
      back += 0.22 * hold * cos(13.4 * t)
      twist += 0.54 * hold * sin(6.7 * t - 0.8)
      curl += 0.36 * hold
    case nil: break
    }

    let swim = sin(beat * 1.5)
    let creep = 0.5 + 0.5 * sin(c.phase - 0.4)
    let hump = h * (0.033 * (1 + sin(beat)) + 0.12 * glide * creep + 0.095 * gather)
    for b in spine {
      let i = b.place + (b.part == .neck ? bendCount : 0)
      let u = (Float(i) + 0.5) / Float(segments)
      let wave = sin(beat + 3.8 * u)
      let run = sin(c.phase + u * 3.8)
      var pitch = back + curve * sin(2 * .pi * u)
      pitch += 0.07 * still * cos(beat + 4.2 * u)
      var roll = side + 0.14 * still * wave + 0.21 * glide * run
      var yaw = twist * u + 0.12 * still * sin(beat + u * 3.8 - 1.3)
      if crawling {
        pitch = hump / base - 0.33 * max(0, -back)
        roll *= 0.18
        yaw += 0.12 * side
      } else if swimming {
        pitch *= 0.45 * room
        yaw -= 0.13 * swim
        roll *= 0.6
      } else if b.part == .coil && b.place == 0 {
        // A short, nearly horizontal first link still carries the belly.
        pitch *= 0.34
        roll *= 0.5
      }
      if !crawling && !swimming && pitch > 0 { pitch *= upright[b.index] ?? 1 }
      bend(b, &p, pitch, yaw, roll)
    }

    for b in tail {
      let u = Float(b.place + 1) / Float(b.count)
      let lag = 4.6 * u
      let wave = sin((swimming ? 1.5 : 1) * beat - lag)
      var yaw = (0.09 + 0.21 * u) * wave * still + 0.32 * glide * sin(c.phase - lag)
      let after = smooth(c.hit, 2 * u, 8 + 4 * u) * (1 - smooth(c.hit, 13, 27)) * max(c.hurt, c.recoil)
      yaw += (2.18 * curl - 0.21 * after) * u
      yaw += 0.37 * strike * sin(0.13 * max(0, c.hit) - lag)
      let lash = smooth(c.age + max(0, c.hit), 112 + 27 * u, 154 + 24 * u)
      yaw += whip * (1.53 * lash * c.drive - 0.88 * wind * u)
      var pitch: Float = 0
      if crawling {
        pitch = -hump / rear
        yaw *= 0.55
      } else if swimming {
        yaw += 0.36 * wave * u
        pitch = 0.14 * cos(beat - lag) + 0.24 * strike
      }
      bend(b, &p, pitch, yaw, 0)
    }
    let glance = 0.11 * sin(1.83 * t - 0.7) + 0.05 * sin(beat)
    for b in heads {
      bend(b, &p, (swimming ? room : 1) * nod + 0.052 * still * cos(beat - 0.8), 0.48 * twist + glance * still, side * 0.43 + 0.035 * sin(beat))
    }
    for b in jaws { p.turn(b, jaw) }
    for b in frills {
      let flutter = sin(beat - Float(b.place) * 0.8 + b.side * 0.63)
      let scale: Float = crawling ? 0.23 : 1
      p.mirror(b, scale * (0.105 * flutter - 0.22 * shake), 0.08 * twist, scale * (0.17 * flare + 0.08 * flutter))
    }

    var lift = rise * h
    if crawling { lift += hump }
    if !swimming && !crawling && bendCount == 0 { lift += h * 0.04 * max(0, back) }
    if swimming { lift += h * (0.12 + 0.045 * sin(beat) + 0.06 * strike) }
    let lateral = 0.016 * still * sin(beat - 0.2) + 0.04 * glide * sin(c.phase)
    let thrust = 0.074 * strike - 0.033 * wind - 0.025 * shake
    p.turn(root, 0, spin, 0)
    p.move(root, V(lateral * length, lift, length * thrust))
    // Carry the whole body higher instead of nodding less.
    let soft = 0.02 * h
    let gap = under.reduce(0) { max($0, 0.05 * h - p.place($1.bone, $1.point).y) }
    p.move(root, V(0, gap < 2 * soft ? gap * gap / (4 * soft) : gap - soft, 0))
  }
}
