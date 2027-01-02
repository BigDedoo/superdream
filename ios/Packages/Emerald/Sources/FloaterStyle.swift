import simd

/// A planted base, a rocking shell or a body carried clear of the ground.
struct FloaterStyle: BodyStyle {
  private typealias V = SIMD3<Float>
  private typealias Q = simd_quatf
  private typealias Bone = BodyRig.Bone

  private struct Arm {
    let bone: Bone
    let up, out: Float
  }

  /// Something that hangs or reaches out far, and about where its skin ends. The skeleton does not tell, so it is a guess.
  private struct Hang {
    let base, end: Bone
    let tip: V
    let floor: Float
  }

  private let root: Bone?
  private let chests, necks, heads, mouths, skirts, tails: [Bone]
  private let arms: [Arm]
  private let hangs: [Hang]
  /// How far the lower jaw opens before what hangs on it, such as a long tongue, reaches the ground.
  private let jawRoom: Float
  private let h, hover, width, reach: Float
  private let soft, rooted, round, low, lowFace, fins, folded, anchored: Bool

  init(_ rig: BodyRig) {
    root = rig.one(.root)
    chests = rig.all(.chest)
    necks = rig.all(.neck)
    heads = rig.all(.head)
    mouths = rig.all(.jaw)
    jawRoom = rig.all(.jaw).reduce(0.68) { room, jaw in
      rig.bones.filter { $0.index != jaw.index && rig.hangs($0.index, on: jaw.index) }.reduce(room) {
        min($0, 0.45 * max(0, $1.pivot.y) / max(0.001, $1.pivot.z - jaw.pivot.z))
      }
    }
    tails = rig.all(.tail)
    skirts = rig.all(.crest) + rig.all(.ear) + rig.all(.wing)
    let middle = root?.pivot ?? .zero
    let chest = chests.first?.pivot ?? middle
    let top = rig.height
    let span = rig.high - rig.low
    let plain = rig.bones.count == 3 && !necks.isEmpty && !chests.isEmpty
    folded = plain && span.z > top * 0.25
    soft = plain && !folded
    anchored = !soft && chest.y < 0.26 * top && !heads.isEmpty && middle.y > 0.03 * top
    rooted = soft || folded || chest.y < 0.26 * top && !heads.isEmpty
    round = rig.bones.count == 2 && abs(middle.z) < 0.01 * top
    let h = soft ? top / 0.6 : max(top, 1.65 * middle.y)
    self.h = h
    width = max(1, span.x / h)
    reach = max(1, span.z / h)
    lowFace = !mouths.isEmpty && heads.contains { $0.pivot.y < 0.5 * h }
    let limbs = rig.all(.arm)
    let levelTail = tails.contains { $0.count >= 3 && abs($0.pivot.y - middle.y) < 0.1 * h && middle.z - $0.pivot.z > 0.45 * h }
    fins = levelTail && !limbs.isEmpty && limbs.allSatisfy { abs($0.pivot.y - middle.y) < 0.16 * h }
    let flat = span.z > top && (heads.first?.pivot.y ?? top) < 0.64 * top
    let broad = limbs.count > 2 && span.x > 2 * top
    low = !fins && (flat || broad || rig.has(.foot) && tails.count == 1 && necks.isEmpty || !necks.isEmpty && !rig.has(.ear))
    // The feet of the three-joint skin belong to Body. A low waist or a broad underside also carries weight.
    let clearance = rig.low.y / h
    let hanging = middle.y > 0.52 * top && skirts.contains { $0.pivot.y < middle.y * 0.65 }
    let airborne = fins || rig.has(.ear) || skirts.count > 2 && !rooted && (!rig.has(.hand) || rig.has(.foot)) || !mouths.isEmpty && !tails.isEmpty
    if rooted || low || rig.bones.count <= 2 {
      hover = 0
    } else if airborne || hanging || rig.has(.jaw) && heads.isEmpty {
      hover = 1
    } else {
      hover = smooth(clearance, 0.11, 0.32) * smooth(middle.y / top, 0.28, 0.59)
    }
    arms = (limbs + rig.all(.elbow) + rig.all(.hand)).map { b in
      let child = rig.bones.first { $0.parent == b.index && ($0.part == .elbow || $0.part == .hand) }
      let line = (child?.pivot ?? b.pivot) - b.pivot
      let direction = line / max(0.001, simd_length(line))
      return Arm(bone: b, up: direction.y, out: abs(direction.x))
    }
    let parts: [BodyRig.Part?] = [.arm, .elbow, .hand]
    hangs = (limbs + rig.all(.elbow) + rig.all(.hand)).flatMap { end -> [Hang] in
      guard end.parent >= 0, !rig.bones.contains(where: { $0.parent == end.index }) else { return [] }
      var base = end
      while base.parent >= 0, parts.contains(rig.bones[base.parent].part) { base = rig.bones[base.parent] }
      let way = end.pivot - rig.bones[end.parent].pivot, flat = simd_length(V(way.x, 0, way.z))
      var tips = [end.pivot + way * 1.4]
      if base.index == end.index, flat > 1e-4 {
        // A single joint does not tell how the arm goes on: mostly outwards and a little down. One that leaves the body
        // at a slant may also be a pair, with the other half straight ahead or back.
        let low = V(end.pivot.x, 0.35 * end.pivot.y, end.pivot.z)
        tips = [low + V(way.x, 0, way.z) * (0.75 * h / flat)]
        if abs(way.z) > 0.5 * abs(way.x) {
          tips = [V(0, 0, way.z), V(way.x, 0, 0.5 * way.z)].map { low + $0 * (0.75 * h / simd_length($0)) }
        }
      }
      return tips.map { tip in
        let y = max(0.03 * h, tip.y)
        return Hang(base: base, end: end, tip: V(tip.x, y, tip.z), floor: min(0.05 * h, y - 0.05 * h))
      }
    }
  }

  func pose(_ c: BodyClock, _ p: inout BodyPose) {
    let t = c.time, wind = c.load, hit = c.blow, cast = c.cast, hold = c.hold
    let breath = t * 3.25 + 0.3 * sin(1.7 * t), tide = 2.15 * t
    let quiet = 1 - 0.72 * max(wind, c.drive, cast, hold, c.brace)
    let beat = sin(breath) * quiet, sway = sin(tide + 0.48) * quiet
    let run = c.run * (1 - smooth(c.age, 134, 168))
    let leap = c.drive * (1 - smooth(c.age, 128, 172))
    let strike = c.drive * (0.32 + 0.68 * smooth(c.age, 128, 169))
    let flinch = c.hurt * smooth(c.hit, 0, 7) - 0.48 * c.recoil
    let tuck = wind + 0.64 * c.brace
    var pitch = 0.052 * beat - 0.21 * wind + 0.28 * strike
    pitch += 0.15 * c.brace - 0.19 * flinch
    var yaw = 0.09 * sway + 0.24 * wind - 0.16 * strike - 0.12 * flinch
    var bank = 0.06 * sin(tide - 0.72) * quiet + 0.115 * wind - 0.09 * flinch
    var look = 0.04 * sin(breath - 1.15) - 0.16 * flinch
    var gape = 0.04 + 0.03 * beat + 0.22 * c.hurt
    var squash = 0.015 * beat - 0.061 * tuck - 0.042 * flinch + 0.024 * c.recoil
    var lift = 0.13 * leap, spin: Float = 0
    var push = 0.1 * strike - 0.056 * wind - 0.05 * flinch
    var open = -0.3 * tuck + 0.32 * strike + 0.37 * flinch
    var sweep: Float = 0, throwArms: Float = 0, lash: Float = 0
    switch c.gesture {
    case .ram:
      pitch += 0.26 * strike + 0.1 * hit
      yaw -= 0.27 * strike
      push += 0.05 * strike
      squash += 0.042 * strike - 0.08 * hit
      open -= 0.56 * strike
    case .bite:
      look += 0.36 * hit - 0.24 * c.drive
      gape += (0.31 * wind + 0.55 * c.drive) * (1 - smooth(c.hit, 0, 5))
      push += 0.048 * strike
    case .horn:
      pitch += 0.28 * c.drive - 0.54 * hit
      look += 0.32 * c.drive - 0.72 * hit
      lift += 0.08 * hit + (lowFace ? 0.12 * strike * hover : 0)
    case .punch, .slash:
      sweep = c.gesture == .punch ? strike : -strike
      yaw += c.gesture == .punch ? 0.28 * wind - 0.55 * strike : -0.83 * wind + 0.96 * strike
      bank -= 0.23 * sweep
    case .kick, .tail:
      lash = c.gesture == .tail ? strike : -0.77 * strike
      yaw += 1.94 * lash - 0.67 * wind
      bank += 0.34 * lash
      pitch -= 0.44 * strike
    case .stomp:
      lift += 0.38 * leap
      squash -= 0.085 * hit
      pitch += 0.24 * hit
      open += 0.65 * leap
    case .wing:
      open += 0.78 * wind - 0.58 * strike
      throwArms = strike
      bank += 0.44 * wind - 0.59 * strike
    case .spin:
      spin = 2 * .pi * smooth(c.age, 64, 172)
      yaw -= 0.64 * wind
      bank += 0.38 * c.drive
      open += 0.53 * c.drive
      lift += 0.1 * leap
    case .breath:
      pitch += 0.21 * cast - 0.25 * hit
      look -= 0.24 * cast
      gape += 0.46 * cast
      open += 0.57 * cast
      push += 0.07 * cast
    case .hurl:
      open += 0.72 * wind
      throwArms = cast - 0.7 * wind
      pitch += 0.41 * cast
      squash += 0.068 * cast
    case .summon:
      open += 0.93 * cast - 0.88 * hit
      pitch += 0.61 * hit - 0.24 * cast
      lift += 0.088 * cast * (1 - hit)
      look -= 0.25 * cast
    case .roar:
      pitch -= 0.31 * hold
      look -= 0.21 * hold
      gape += 0.53 * hold
      open += 0.63 * hold
      yaw += 0.057 * sin(16 * t) * hold
    case .glare:
      look += 0.26 * hold
      bank -= 0.21 * hold
      push += 0.068 * hold
      yaw -= 0.29 * hold
    case .guarding:
      pitch += 0.36 * hold
      squash -= 0.056 * hold
      open -= 0.45 * hold
      throwArms = 0.48 * hold
    case .boost:
      pitch -= 0.21 * hold
      squash += 0.074 * hold
      open += 0.86 * hold
      lift += 0.069 * hold
    case .dance:
      let step = t * 7
      bank += 0.39 * sin(step) * hold
      yaw += 0.55 * cos(step) * hold
      lift += 0.065 * (1 + cos(2 * step)) * hold
      open += 0.51 * hold
    case nil: break
    }

    let swim = sin(4.65 * t)
    if fins { yaw -= 0.135 * swim }
    let hop = lift * (rooted && !soft ? 0 : 1 - 0.65 * hover)
    let bob = hover * (0.14 + 0.039 * sin(breath - 0.53) + 0.016 * cos(tide))
    let roll = round ? 0.56 * strike - 0.24 * wind : 0
    let rock: Float = low ? 0 : 0.28 + 0.36 * hover
    let tilt = rooted ? 0 : rock * pitch / reach + roll
    let lean = rooted ? 0 : rock * bank / width
    let drift = 0.046 * sway * hover + 0.024 * run * sin(c.phase)
    let slide = round ? 0.37 * roll : 0
    let floor = (0.24 + 0.09 * hover) * (abs(tilt - roll) * reach + abs(lean) * width)
    let turn = rooted ? 0 : yaw
    p.turn(root, tilt, spin + turn, lean)
    p.move(root, h * V(drift, hop + bob + floor, rooted ? 0 : push + slide))
    if spin != 0, let root {
      let offset = V(root.pivot.x, 0, root.pivot.z)
      p.move(root, simd_quatf(angle: spin, axis: V(0, 1, 0)).act(offset) - offset)
    }

    if folded {
      // The importer has laid the lower part of a long three-joint skin along the ground.
      p.turn(chests.first, 0, 0.23 * sway + 0.52 * yaw, 0)
      p.turn(necks.first, 0, -0.29 * sway + 0.28 * yaw, 0)
      p.move(root, h * V(0, 0, push))
      return
    }
    // Blend a shear into the lean. A broad, flat three-joint skin can extend far beyond its pivots.
    for b in chests where rooted {
      let delay = 0.055 * sin(breath - b.pivot.x / h * 2)
      let flex: Float = soft ? 0.12 : anchored ? 0.22 : 0.5
      let bend = flex * (pitch + delay)
      let rise = anchored ? 0.61 * (abs(bend) + abs(flex * bank)) : (soft ? 0.52 : 0.31) * squash
      p.turn(b, bend, (soft ? 0.36 : 0.57) * yaw, flex * bank)
      let leanIn: Float = soft ? 0.093 : 0.04
      p.move(b, h * V(-leanIn * bank, rise, push * 0.41 + leanIn * bend))
    }
    for b in necks {
      let share = 1 / Float(b.count)
      p.turn(b, share * (soft ? 0.38 * look - 0.07 * pitch : 0.22 * pitch), share * 0.21 * yaw, -share * 0.14 * bank)
      if soft { p.move(b, h * V(-0.08 * bank, 0.43 * squash, 0.17 * push + 0.11 * pitch)) }
    }
    for b in heads {
      let attention = 0.11 * sin(tide - 0.83 + b.pivot.x / h) * quiet
      let nod = low ? 0.14 * pitch + 0.35 * look : look - 0.37 * tilt
      p.turn(b, nod, attention - 0.32 * yaw, 0.15 * bank)
      if low { p.move(b, h * V(0, 0.55 * abs(nod), 0.25 * push)) }
    }
    for b in mouths {
      p.turn(b, min(jawRoom, gape) * (low ? 0.42 : rooted ? 0.78 : 1))
    }

    for arm in arms {
      let b = arm.bone, side = b.side
      let lag: Float = b.part == .arm ? 0 : b.part == .elbow ? 0.58 : 1.05
      let paddle = sin(breath - lag + side * 0.45 + b.pivot.z / h)
      let stroke = throwArms + max(0, side * sweep) - 0.3 * max(0, -side * sweep)
      let power: Float = b.part == .arm ? 1 : 0.46
      let wave: Float = fins ? 0.23 : 0.104
      let spread = wave * paddle + open * power + 0.21 * run * sin(c.phase + side)
      let scale: Float = low ? 0.32 : 1
      let forward = 0.97 * stroke * scale
      let flap = scale * spread * (arm.up > 0.55 ? -1 : 1)
      let support = low && arm.up < 0.5
      let raise = support ? 0.045 * (1 + paddle) + max(0, flap) : flap
      p.mirror(b, arm.up * forward + (support ? 0 : 0.09 * paddle), -arm.out * forward, raise)
    }
    for b in tails {
      let u = Float(b.place + 1) / Float(b.count)
      let kick = sin(4.65 * t - u * 3.65)
      let wag = (fins ? 0.36 : 0.14) * kick + 0.21 * run * sin(c.phase - 3 * u) / Float(b.count)
      let follow = 1.3 * lash - 0.37 * yaw + 0.28 * c.recoil
      let flick = hover * (0.09 * cos(breath - u * 3) + 0.19 * strike)
      p.turn(b, flick / Float(b.count), wag + follow / Float(b.count), 0)
    }
    for b in skirts {
      let angle = b.pivot.z / h * 3 + b.side * 0.56 - 0.85 * Float(b.place)
      let trail = sin(breath + angle) + 0.48 * cos(tide + angle * 1.6)
      let free = smooth(b.pivot.y / h, 0.09, 0.48)
      let fan = 0.084 * trail + 0.15 * open
      p.mirror(b, free * (0.08 * trail - 0.17 * pitch), -free * 0.14 * yaw, free * fan)
    }
    for hang in hangs { keepUp(hang, &p) }
  }

  /// How much higher an end has to come. Sets in softly, just above the ground.
  private func need(_ hang: Hang, _ now: V) -> Float {
    let soft = 0.04 * h, gap = max(0, hang.floor + soft - now.y)
    return gap < 2 * soft ? gap * gap / (4 * soft) : gap - soft
  }

  /// Turns the base of a hanging part so that its end does not go through the ground.
  private func keepUp(_ hang: Hang, _ p: inout BodyPose) {
    let now = p.place(hang.end.index, hang.tip), up = need(hang, now)
    guard up > 0 else { return }
    let way = now - p.place(hang.base.index, hang.base.pivot), long = simd_length(way)
    // A limb that hangs straight down gives way outwards.
    let side = V(way.x + 0.1 * long * hang.base.side, 0, way.z), flat = simd_length(side)
    guard flat > 1e-4 else { return }
    let angle = asin(min(0.9, (way.y + up) / long)) - asin(max(-1, min(1, way.y / long)))
    let raise = Q(angle: min(0.9, max(0, angle)) * min(1, flat / (0.15 * long)), axis: V(-side.z, 0, side.x) / flat)
    let parent = hang.base.parent < 0 ? Q(angle: 0, axis: V(0, 1, 0)) : simd_normalize(Q(p.world(hang.base.parent)))
    p.turn(hang.base, parent.inverse * raise * parent)
  }
}
