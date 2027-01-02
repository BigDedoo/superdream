import simd

/// Wings in place of arms. A perched bird jumps into the same glide that a hovering one enters on the wing.
struct WingedStyle: BodyStyle {
  private typealias V = SIMD3<Float>
  private typealias Bone = BodyRig.Bone

  private struct Wing {
    let shoulder: Bone
    let elbow, tip: Bone?
    let side, level: Float
    let feathers: [Bone]
  }

  private struct Leg {
    let hip: Bone
    let knee, foot: Bone?
    let pole: V
  }

  private let root, chest, head, jaw: Bone?
  private let neck, tail, plumes: [Bone]
  private let wings: [Wing], legs: [Leg]
  private let perched, fan: Bool
  private let size, rate, clearance, fold, crouch, stoop: Float

  // Some files call both the antennae and the wings feelers. Only the wings grow in pairs
  // from the ribs behind the head, with long outer joints or three pairs of legs below.
  private static func backPlumes(_ rig: BodyRig) -> [Bone] {
    guard rig.has(.thigh), !rig.has(.frontThigh), !rig.has(.arm), !rig.has(.wing),
      let chest = rig.one(.chest), let head = rig.one(.head) else { return [] }
    let crests = rig.all(.crest)
    let roots = crests.filter { $0.parent == chest.index && $0.pivot.z < head.pivot.z - 0.075 * rig.height }
    guard roots.count >= 2 else { return [] }
    let long = crests.filter { tip in
      roots.contains { base in tip.parent == base.index && abs(tip.pivot.x - base.pivot.x) > 0.19 * rig.height }
    }
    guard long.count >= 2 || (roots.count == 4 && rig.all(.thigh).count == 6) else { return [] }
    return roots
  }

  static func hasWingPlumes(_ rig: BodyRig) -> Bool { !backPlumes(rig).isEmpty }

  init(_ rig: BodyRig) {
    root = rig.one(.root)
    chest = rig.one(.chest)
    head = rig.one(.head)
    jaw = rig.one(.jaw)
    neck = rig.all(.neck)
    tail = rig.all(.tail)
    let h = rig.height
    let back = Self.backPlumes(rig)
    let base = rig.has(.wing) ? rig.all(.wing).filter { $0.place == 0 } : rig.all(.arm)
    let hinged = back.filter { $0.count > 1 }
    let shoulders = back.isEmpty ? base : (hinged.isEmpty ? back : hinged)
    let ends = back.isEmpty ? (rig.has(.wing) ? rig.all(.wing) : rig.all(.hand)) : rig.all(.crest)
    var reach: Float = 0, shoulderHeight: Float = 0
    var pairs = [Wing]()
    for arm in shoulders {
      let elbow = rig.all(.elbow).first { rig.hangs($0.index, on: arm.index) }
      let tip = ends.first { rig.hangs($0.index, on: arm.index) }
      let span = (tip ?? elbow ?? arm).pivot - arm.pivot
      // A wrist can be bound below the shoulder, or two moth wings can start at the very same point.
      let side: Float = abs(span.x) > 0.05 * h ? (span.x > 0 ? 1 : -1) : arm.side
      let slope = atan2(-span.y, max(0.08 * h, abs(span.x)))
      // A gentle rise to the wrist is the arch of a spread wing, which comes down again beyond. Only a steep one is held up.
      let level = min(0.9, max(rig.has(.knee) ? -0.07 : -0.46 * smooth(-slope, 0.41, 0.48), slope))
      let feathers = back.filter { $0.count == 1 && $0.side == side && arm.count > 1 }
      pairs.append(Wing(shoulder: arm, elbow: elbow, tip: tip, side: side, level: level, feathers: feathers))
      reach = max(reach, abs(span.x))
      shoulderHeight = max(shoulderHeight, arm.pivot.y)
    }
    wings = pairs
    plumes = (rig.all(.ear) + rig.all(.crest)).filter { b in
      !back.contains { b.index == $0.index } && !shoulders.contains { rig.hangs(b.index, on: $0.index) }
    }
    // A fan of upright wings on the back closes like a book. A bird beats across the horizon.
    fan = shoulders.count >= 4 && shoulders.allSatisfy { abs($0.pivot.x) < 0.04 * h } && reach > h * 0.15
    var limbs = [Leg](), bend = h * 0.045
    for hip in rig.all(.thigh) {
      let knee = rig.all(.knee).first { rig.hangs($0.index, on: hip.index) }
      let foot = rig.all(.foot).first { rig.hangs($0.index, on: hip.index) }
      var pole = V(0, 0, -1)
      if let knee, let foot {
        let axis = foot.pivot - hip.pivot, middle = knee.pivot - hip.pivot
        let off = middle - axis * (simd_dot(axis, middle) / max(0.00001, simd_dot(axis, axis)))
        if simd_length(off) > 0.004 * h { pole = simd_normalize(off) }
        bend = min(bend, 0.24 * min(simd_length(middle), simd_length(axis - middle)))
      }
      limbs.append(Leg(hip: hip, knee: knee, foot: foot, pole: pole))
    }
    legs = limbs
    perched = limbs.count <= 2 && limbs.contains { leg in
      guard leg.knee != nil, let foot = leg.foot else { return false }
      return foot.pivot.y < 0.18 * h && leg.hip.pivot.y - foot.pivot.y > 0.12 * h
    }
    crouch = bend
    let radius = max(0.45 * h, 1.95 * reach)
    size = max(h, radius * 0.53)
    rate = 8.3 + 12 * (1 - smooth(radius, 0.36, 1.5))
    // A long neck that bends at the hips carries the beak a long way down.
    stoop = min(1, 0.3 * h / max(0.01, (head?.pivot.z ?? 0) - (chest?.pivot.z ?? 0)))
    clearance = max(0.14 * size, 0.44 * radius - 0.55 * shoulderHeight)
    fold = min(0.32, 0.19 * shoulderHeight / radius)
  }

  // Pitch of the feathers, reach towards the opponent, elevation. The two sides can take different poses.
  private struct Stroke {
    var both = V.zero, difference = V.zero
    var weight: Float = 0
    var curl: Float = 0
  }

  func pose(_ c: BodyClock, _ p: inout BodyPose) {
    let t = c.time, phase = rate * t + 0.24 * sin(2.4 * t)
    let wave = sin(3.4 * t), sway = sin(2.17 * t + 1.1)
    let act = max(c.drive, max(c.cast, c.hold)), fly = max(c.run, c.drive)
    let quiet = 1 - max(max(c.load, act), max(fly, max(c.brace, max(c.hurt, c.recoil))))
    let scan = t.truncatingRemainder(dividingBy: 6.7)
    func mark(_ a: Float, _ b: Float, _ d: Float, _ e: Float) -> Float {
      (smooth(scan, a, b) - smooth(scan, d, e)) * quiet
    }
    let look = 0.44 * mark(0.34, 0.47, 1.25, 1.43) - 0.36 * mark(2.66, 2.81, 3.47, 3.66) + 0.19 * mark(4.9, 5.01, 5.62, 5.77)
    let hop = perched ? mark(3.7, 3.87, 3.88, 4.07) : 0
    let dip = perched ? mark(3.47, 3.61, 3.65, 3.78) + mark(3.97, 4.08, 4.09, 4.31) : 0
    let flinch = c.gesture == nil ? smooth(c.hit, 0, 10) - smooth(c.hit, 11, 25) : 0
    let hit = c.hurt, back = c.recoil, load = c.load, brace = c.brace
    let strike = smooth(c.age, 139, 172) * act, snap = c.blow
    let rise = smooth(c.age, 96, 123) * (1 - smooth(c.age, 123, 170)) * fly
    var air = max(fly, hop)
    var lift = 0.22 * fly + 0.12 * rise + 0.075 * hop + 0.05 * back + 0.026 * hit
    var body = V(0.31 * fly - 0.07 * hit + 0.045 * back, 0, 0.05 * hit)
    var ribs = V(0.034 * wave + 0.16 * load + 0.12 * brace - 0.08 * hit, 0.16 * look, 0.023 * sway)
    var gaze = V(0.08 * mark(0.43, 0.55, 0.84, 1.05) - 0.16 * load, look, -0.22 * look)
    var mouth: Float = 0, rudder: Float = 0, talons: Float = 0, stomp: Float = 0
    var stroke = Stroke()
    if !perched {
      lift += (clearance / size + 0.032 * sway - 0.045 * sin(phase - 0.32)) * (1 - 0.4 * fly)
      body.x += 0.045 * cos(phase) * (1 - fly)
      body.z += 0.036 * sway
    }
    // The wings load high. Keep the attacking side back until the last part of the approach.
    switch c.gesture {
    case .wing, .punch:
      body.y += 0.46 * (load + c.drive) - 1.02 * strike - 0.13 * snap
      body.z -= 0.085 * strike
      stroke.weight = act
      stroke.both = V(-0.14, -0.55 + 0.68 * strike, 0.29)
      stroke.difference = V(-0.2 * strike, 0.68 * strike, 0.35 - 0.61 * strike)
      stroke.curl = -0.23 * (1 - strike)
    case .bite:
      ribs.x += 0.19 * strike + 0.085 * snap
      lift += 0.16 * strike
      gaze.x += -0.17 * c.drive + 0.48 * strike + 0.17 * snap
      mouth = 0.62 * max(load, c.drive) * (1 - 0.94 * max(strike, snap))
    case .horn:
      ribs.x += 0.32 * c.drive - 0.52 * strike
      gaze.x += 0.46 * max(load, c.drive) - 0.85 * strike
      lift += 0.13 * strike
    case .ram:
      body.x += 0.21 * strike
      gaze.x += 0.23 * strike
      body.z += 0.19 * c.drive
    case .slash, .kick, .stomp:
      talons = smooth(c.age, 126, 169) * act
      stomp = c.gesture == .stomp ? talons : 0
      body.x -= 0.68 * talons - 0.19 * stomp
      body.z += (c.gesture == .slash ? -0.36 : 0.11) * talons
      lift += 0.15 * talons - 0.12 * stomp
      stroke.weight = talons
      stroke.both = V(-0.37, -0.25, 0.68 - 0.43 * snap)
      stroke.difference.z = 0.19
    case .spin:
      body.y += 2 * .pi * smooth(c.age, 97, 144)
      body.z += 0.34 * c.drive
      if !perched { lift += 0.07 * c.drive }
      stroke.weight = c.drive
      stroke.both = V(0.11, -0.58, 0.16)
    case .tail:
      body.y -= 2.66 * strike
      rudder = -0.65 * load + 0.96 * strike
      lift += 0.14 * strike + 0.3 * strike * (1 - strike)
    case .breath, .roar:
      let voice = c.gesture == .roar
      let open = voice ? act : strike
      ribs.x -= 0.31 * act - 0.46 * (voice ? 0 : strike)
      gaze.x -= (voice ? 0.47 : 0.14) * act
      mouth = (0.62 + 0.06 * sin(25 * t)) * open
      stroke.weight = act
      stroke.both = V(-0.32, -0.33, 0.54 - 0.35 * open)
    case .hurl, .summon:
      let gust = c.gesture == .hurl
      stroke.weight = act
      stroke.both = V(-0.36, -0.48 + (gust ? 1.56 : 0.55) * strike, (gust ? 0.66 : 0.97) - 0.69 * strike)
      stroke.curl = 0.25 - 0.45 * strike
      ribs.x += -0.29 * act + 0.57 * strike
      gaze.x -= 0.26 * (act - strike)
      lift += 0.09 * act
      air = max(air, act)
    case .glare:
      gaze += V(0.23, -0.31, 0.17) * act
      ribs += V(0.21, 0.24, 0) * act
    case .guarding:
      ribs.x += 0.29 * stoop * act
      gaze.x += 0.31 * act
      stroke.weight = act
      stroke.both = V(-0.49, 1.04, 0.23)
      stroke.curl = -0.16
    case .boost:
      let flare = smooth(c.age, 101, 130) * act
      ribs.x += 0.2 * act - 0.46 * flare
      gaze.x -= 0.29 * flare
      lift += 0.12 * flare
      air = max(air, flare)
      stroke.weight = act
      stroke.both = V(-0.22, 0.45 - 0.64 * flare, 0.94 * flare)
    case .dance:
      let step = sin(9 * t)
      air = max(air, act * step * step)
      lift += 0.13 * air
      body.z += 0.18 * step * act
      ribs.y += 0.44 * cos(9 * t) * act
      gaze.z += 0.24 * step * act
      stroke.weight = act
      stroke.both = V(-0.19, 0.24 * cos(9 * t), 0.43)
      stroke.difference.z = 0.32 * step
    case nil: break
    }

    let sink = perched ? crouch * (0.32 * (1 - wave) + 0.51 * load + 0.72 * dip + 0.7 * brace) * (1 - air) : 0
    let travel = V(0.019 * sway, lift - sink / size, -0.057 * load + 0.081 * strike - 0.09 * hit + 0.04 * back)
    p.move(root, travel * size)
    p.turn(root, body.x, body.y, body.z)
    p.turn(chest, ribs.x, ribs.y, ribs.z)
    gaze.x += -0.69 * (body.x + ribs.x) - 0.19 * hit + 0.16 * back
    gaze.z -= 0.46 * body.z
    let share: Float = head == nil ? 1 : neck.isEmpty ? 0 : 0.44
    for bone in neck {
      let turn = gaze * (share / Float(bone.count))
      p.turn(bone, turn.x, turn.y, turn.z)
    }
    let face = gaze * (1 - share)
    p.turn(head, face.x, face.y, face.z)
    p.turn(jaw, mouth + 0.24 * hit)

    for wing in wings {
      let s = wing.side, timing = phase + 0.065 * s
      var angles = V(-0.15, -0.75 + 0.06 * sway, -fold + 0.044 * sin(3.4 * t + s))
      var tip = V(0, -0.29, -0.02)
      if !perched {
        let stroke = sin(timing)
        angles = V(-0.14 * cos(timing), -0.14 - 0.18 * cos(timing), 0.27 + 0.49 * stroke)
        tip = V(0.11 * stroke, -0.08, 0.35 * (sin(timing - 0.82) - stroke))
        if fan {
          angles = V(0.04 * stroke, -0.63 - 0.55 * stroke, 0.05 * stroke)
          tip = V(0, 0.26 * cos(timing), 0)
        }
      }
      func blend(_ weight: Float, _ target: V, _ bend: V) {
        angles += (target - angles) * weight
        tip += (bend - tip) * weight
      }
      blend(hop, V(0, -0.16, 0.48), V(0, 0, -0.22))
      blend(load, V(-0.21, -0.42, 0.67 + 0.095 * s), V(0, -0.16, -0.24))
      blend(fly, V(-0.1, -0.73, 0.16 + 0.09 * s * sin(c.phase)), V(0.07, -0.22, -0.09))
      blend(stroke.weight, stroke.both + stroke.difference * s, V(0.03, -0.08, stroke.curl))
      blend(max(brace, 0.88 * hit), V(-0.2, -0.08, 0.22), V(0, 0.06, -0.11))
      blend(flinch, V(0.12, -0.32, 0.79 + 0.13 * s), V(0, -0.22, -0.27))
      blend(back, V(-0.2, 0.12, 0.38 + 0.24 * sin(0.46 * c.hit + 0.25 * s)), V(0, 0.12, -0.21 * cos(0.46 * c.hit)))
      // Keep the edge clear of the ground when the chest tips into a forward sweep.
      angles.z += (body.x + ribs.x) * max(0, sin(angles.y)) * 0.92
      if fan {
        angles.z *= 0.22
        angles.x *= 0.35
        tip.z *= 0.24
      }
      let lift = angles.z + (fan ? 0 : wing.level)
      p.turn(wing.shoulder, angles.x, -s * angles.y, s * lift)
      // When the flight feathers are siblings of the shoulder, carry them about its pivot.
      for feather in wing.feathers {
        let q = p.turns[wing.shoulder.index], offset = feather.pivot - wing.shoulder.pivot
        p.turn(feather, q)
        p.move(feather, q.act(offset) - offset)
      }
      if let elbow = wing.elbow {
        p.turn(elbow, 0, -s * tip.y * 0.32, s * tip.z * 0.36)
        tip *= 0.64
      }
      p.turn(wing.tip, tip.x, -s * tip.y, s * tip.z)
    }

    for bone in tail {
      let lag = 0.46 * Float(bone.place)
      let pitch = 0.063 * sin(t * 3.4 - lag) + 0.19 * load + 0.13 * hit + 0.17 * talons
      p.turn(bone, pitch / Float(bone.count), (rudder + 0.16 * sin(2.6 * t - lag)) / Float(bone.count))
    }
    for bone in plumes {
      let drag = sin(4.2 * t - Float(bone.place) * 0.71 + 0.28 * bone.side)
      p.turn(bone, (0.059 * drag - 0.15 * fly + 0.22 * hit - 0.12 * back) / Float(bone.count))
    }
    for leg in legs {
      let s = leg.hip.side
      let rake = talons * (c.gesture == .kick && s < 0 ? 0.17 : 1)
      let tuck = fly + 0.33 * hop
      p.turn(leg.hip, 0.52 * tuck - 1.43 * rake + 0.88 * stomp + 0.1 * hit, 0, s * 0.13 * rake)
      p.turn(leg.knee, 0.38 * tuck - 0.56 * rake)
      p.turn(leg.foot, 0.27 * tuck - 0.46 * rake)
      if perched, let foot = leg.foot {
        p.reach(leg.hip, leg.knee, foot, to: foot.pivot, pole: leg.pole, weight: 1 - air)
      }
    }
  }
}
