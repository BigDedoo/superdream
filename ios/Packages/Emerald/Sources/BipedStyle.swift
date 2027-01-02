import simd

/// Two legs, with or without arms.
struct BipedStyle: BodyStyle {
  private typealias V = SIMD3<Float>
  private typealias Q = simd_quatf
  private typealias Bone = BodyRig.Bone

  private struct Leg {
    let hip: Bone
    let knee, foot: Bone?
    let length: Float
    let pole: V
  }

  private struct Arm {
    let shoulder: Bone
    let elbow, hand: Bone?
    let upper, lower: V
    let wing, extra: Bool
  }

  /// Something that hangs or reaches out far, and about where its skin ends. The skeleton does not tell, so it is a guess.
  private struct Hang {
    let base, end: Bone
    let tip: V
    let floor: Float
  }

  private let root, chest: Bone?
  private let legs: [Leg]
  private let arms: [Arm]
  private let necks, heads, jaws, ears, tails, wings: [Bone]
  private let stride, stance, bend, lean, lift, clearance, tailScale: Float
  private let low, short: Bool
  private let train: Bone?
  private let cuffs, hems: [Bone]
  private let hangs, faces: [Hang]
  /// A tail that hangs straight down to the ground. It leaves little room to crouch.
  private let sting: Hang?
  private let tall: Float

  init(_ rig: BodyRig) {
    let h = rig.height
    let body = rig.one(.root), torso = rig.one(.chest)
    root = body
    chest = torso
    necks = rig.all(.neck)
    heads = rig.all(.head)
    let mouths = rig.all(.jaw)
    let backJaw = mouths.first { $0.parent >= 0 && rig.bones[$0.parent].part == .crest }
    train = backJaw.flatMap { jaw in rig.all(.crest).first { $0.place == 0 && rig.hangs(jaw.index, on: $0.index) } }
    jaws = mouths.filter { $0.index != backJaw?.index }
    tails = rig.all(.tail)
    cuffs = rig.all(.crest).filter { $0.parent >= 0 && rig.bones[$0.parent].part == .thigh }
    // Where a skirt ends at the ground it lies flat, like a foot.
    let skirts = cuffs
    hems = rig.all(.crest).filter { b in b.pivot.y < 0.1 * h && skirts.contains { $0.index == b.parent } }

    func child(_ part: BodyRig.Part, of parent: Bone) -> Bone? {
      rig.all(part).first { rig.hangs($0.index, on: parent.index) }
    }
    var feet = [Leg]()
    for hip in rig.all(.thigh) {
      let knee = child(.knee, of: hip), foot = child(.foot, of: hip)
      let end = foot?.pivot ?? knee?.pivot ?? hip.pivot
      let length = simd_distance(hip.pivot, end)
      let mid = knee?.pivot ?? end
      let offset = mid - (hip.pivot + end) * 0.5
      let spread = min(0.85, max(0.12, offset.x * hip.side * 6 / max(length, 0.01)))
      let pole = V(hip.side * spread, 0, offset.z < -0.035 * length ? -1 : 1)
      feet.append(Leg(hip: hip, knee: knee, foot: foot, length: max(length, h * 0.08), pole: pole))
    }
    legs = feet
    let leg = feet.max { $0.length < $1.length }
    let span = min(leg?.length ?? h * 0.2, h * 0.48)
    let drop = (leg?.hip.pivot.y ?? 0) - (leg?.foot?.pivot.y ?? leg?.knee?.pivot.y ?? 0)
    let reach = ((rig.one(.head) ?? torso ?? body)?.pivot.z ?? 0) - (body?.pivot.z ?? 0)
    // Some skins name a fin, a sideways leg or a pair of forefeet like a biped limb.
    let sideways = feet.count > 1 && feet.allSatisfy { $0.hip.side == leg?.hip.side }
    let flat = drop < span * 0.46 || reach > h * 0.85 || reach < -h * 0.24 || sideways
    low = flat
    short = leg?.knee == nil && !flat
    stride = span
    stance = min(span * 0.52, max(span * 0.14, abs((leg?.hip.pivot.x ?? 0) - (body?.pivot.x ?? 0))))
    bend = leg?.knee == nil || leg?.foot == nil || flat ? 0 : min(1, span / (0.36 * h))
    lean = flat ? 0.12 : 1 - 0.56 * smooth(reach / h, 0.15, 0.65)
    let floating = (leg?.foot?.pivot.y ?? 0) > 0.2 * h && span < 0.38 * h
    clearance = flat ? h * 0.135 : floating ? h * 0.058 : 0
    tailScale = 1 - 0.67 * smooth(((body?.pivot.z ?? 0) - rig.low.z) / h, 0.7, 1.8)
    lift = tails.contains { $0.pivot.y < h * 0.32 } ? 0.19 : 0.04

    var limbs = [Arm]()
    for shoulder in rig.all(.arm) {
      let elbow = child(.elbow, of: shoulder), hand = child(.hand, of: shoulder)
      let upper = (elbow ?? hand)?.pivot ?? shoulder.pivot
      let lower = (hand?.pivot ?? upper) - upper
      let tip = (hand?.pivot ?? upper) - shoulder.pivot
      let wide = abs(tip.x) > 0.37 * h && tip.y > -0.19 * abs(tip.x)
      let feathers = rig.all(.crest).contains { rig.hangs($0.index, on: shoulder.index) }
      let wing = wide || (feathers && abs(tip.x) > 0.4 * h) || (tip.y < 0 && shoulder.pivot.y > 0.9 * h && reach > 0 && drop < 0.15 * h)
      let extra = limbs.contains { $0.shoulder.side == shoulder.side }
      limbs.append(Arm(shoulder: shoulder, elbow: elbow, hand: hand, upper: upper - shoulder.pivot, lower: lower, wing: wing, extra: extra))
    }
    arms = limbs
    var sails = rig.all(.wing), tips = rig.all(.ear)
    for crest in rig.all(.crest) {
      // A long paired crest growing up and out of the back is a folded wing.
      if crest.parent == torso?.index, crest.pivot.z < (torso?.pivot.z ?? 0),
        let tip = child(.crest, of: crest), abs(tip.pivot.x - crest.pivot.x) > h * 0.22, abs(tip.pivot.y - crest.pivot.y) > 0.13 * h {
        sails.append(crest)
      } else if sails.contains(where: { $0.index == crest.parent }) {
        sails.append(crest)
      } else if crest.pivot.y > 0.67 * h {
        tips.append(crest)
      }
    }
    wings = sails
    ears = tips

    tall = h
    func hang(_ base: Bone, _ end: Bone, _ tip: V) -> Hang {
      let tip = V(tip.x, max(0.05 * h, tip.y), tip.z)
      return Hang(base: base, end: end, tip: tip, floor: min(0.03 * h, tip.y - 0.03 * h))
    }
    var loose = [Hang](), noses = [Hang]()
    for end in rig.all(.ear) + rig.all(.crest) where end.place > 0 && end.place == end.count - 1 {
      var base = end
      while base.place > 0, base.parent >= 0 { base = rig.bones[base.parent] }
      let onLeg = base.parent >= 0 && rig.bones[base.parent].part == .thigh
      let tip = end.pivot + (end.pivot - rig.bones[end.parent].pivot) * (end.count > 2 ? 2 : 1), way = tip - base.pivot
      let sticksOut = simd_length(V(way.x, 0, way.z)) > -0.5 * way.y
      if base.part == end.part, !onLeg, sticksOut, tip.y < 0.6 * h, !sails.contains(where: { $0.index == end.index }) {
        loose.append(hang(base, end, tip))
      }
    }
    // A body stands centred on its skin: with nothing else ahead, the face reaches as far out as the tail does behind.
    // Without a tail nothing tells how long the face is.
    let front = 0.28 * h - rig.low.z
    for head in heads {
      guard let mouth = jaws.first(where: { rig.hangs($0.index, on: head.index) }) else { continue }
      let alone = !rig.bones.contains { $0.pivot.z > mouth.pivot.z + 0.2 * h && !rig.hangs($0.index, on: head.index) }
      let nose = max(alone ? front : 0, tails.isEmpty ? head.pivot.z + 0.9 * h : 0)
      if nose > mouth.pivot.z { noses.append(hang(head, head, V(head.pivot.x, head.pivot.y, nose))) }
      if alone, front > mouth.pivot.z + 0.5 * h { noses.append(hang(mouth, mouth, V(mouth.pivot.x, mouth.pivot.y, front))) }
    }
    for arm in limbs where !flat {
      if let hand = arm.hand {
        loose.append(hang(arm.shoulder, hand, hand.pivot + arm.lower * 0.6 - V(0, 0.08 * h, 0)))
      } else if let elbow = arm.elbow {
        loose.append(hang(arm.shoulder, elbow, elbow.pivot + arm.upper * 3))
      }
    }
    sting = tails.first { $0.place > 0 && $0.place == $0.count - 1 }.flatMap { end in
      let way = end.pivot - rig.bones[end.parent].pivot, tip = end.pivot + way
      return way.y < -3 * abs(way.z) && tip.y < 0.1 * h ? hang(end, end, tip) : nil
    }
    hangs = loose
    faces = noses
  }

  /// Arm directions in the chest frame, with positive x outwards on either side.
  private struct Guard {
    var upper, lower: V
    mutating func aim(_ w: Float, _ a: V, _ b: V) {
      upper += (a - upper) * w
      lower += (b - lower) * w
    }
  }

  private struct Motion {
    var hips, ribs, look, shift: V
    var lead, rear: Guard
    var jaw: Float = 0
    var kick: Float = 0, knee: Float = 0, stamp: Float = 0
    var turn: Float = 0, whip: Float = 0, fan: Float = 0
    var dance: Float = 0, hop: Float = 0
    let run, swing, beat, rock, breath: Float

    init(_ c: BodyClock) {
      let t = c.time, age = c.age, hit = c.hit
      let wind = c.load, cast = max(c.cast, c.hold), push = max(c.drive, cast)
      let land = smooth(age, 138, 161)
      run = c.run * (1 - land)
      swing = sin(c.phase) * run
      beat = cos(2 * c.phase) * run
      let still = 1 - max(max(push, wind), max(c.brace, c.hurt))
      rock = sin(2.07 * t) * still
      breath = sin(t * 3.42 - 0.35) * (0.28 + 0.72 * still)
      let ready = max(wind, c.drive * (1 - land))
      let shock = c.gesture == nil ? smooth(hit, 0, 7) * (1 - smooth(hit, 8, 22)) : 0
      let back = 0.28 * c.hurt + 0.72 * shock, catchUp = c.recoil, brace = c.brace
      let fling = c.gesture == nil ? smooth(hit, 1, 13) * (1 - smooth(hit, 13, 30)) : 0
      let rush = c.drive * land
      hips = V(0.02 + 0.09 * run, -0.075 + 0.05 * rock + 0.16 * swing, -0.038 * rock)
      ribs = V(0.065 - 0.052 * breath + 0.15 * run, -0.11 + 0.072 * rock - 0.39 * swing, -0.045 * rock)
      look = V(-0.035 + 0.041 * sin(3.42 * t - 1.1) * still, 0.048 * sin(t * 1.72) * still, 0.025 * breath)
      // Lateral weight in half-stance widths. Vertical and forward weight in leg lengths.
      shift = V(0.24 * rock, -0.084 + 0.037 * breath - 0.095 * wind, 0.035 * rock - 0.12 * wind + 0.13 * rush)
      shift.y += (0.012 - 0.088 * beat) * run
      shift.y -= 0.075 * brace + 0.115 * catchUp
      shift.z += 0.065 * brace - 0.12 * back - 0.23 * catchUp
      shift.x += 0.15 * back - 0.24 * catchUp
      ribs.x += 0.18 * brace - 0.25 * back + 0.15 * catchUp
      ribs.y += 0.15 * back - 0.10 * catchUp
      ribs.z += 0.07 * back - 0.07 * catchUp
      look.x += 0.14 * brace - 0.26 * back + 0.24 * catchUp
      look.z += 0.11 * back
      jaw = 0.24 * back
      lead = Guard(upper: V(0.47, -0.82, 0.34 + 0.10 * rock), lower: V(-0.11, 0.37 + 0.13 * breath, 0.92))
      rear = Guard(upper: V(0.54, -0.84, -0.035), lower: V(-0.08, 0.51 - 0.10 * breath, 0.87))
      for side: Float in [1, -1] {
        var arm = side > 0 ? lead : rear
        arm.aim(run, V(0.39, -0.69, 0.85 * side * swing - 0.12), V(0.13, 0.75 * side * swing, 0.78))
        arm.aim(max(brace, shock * 0.71), V(0.54, -0.53, 0.64), V(-0.40, 0.91, 0.45))
        arm.aim(fling, V(0.85, -0.24, -0.29), V(0.82, -0.29, 0.49))
        arm.aim(0.65 * catchUp, V(0.63, -0.76, 0.25), V(0.38, -0.04, 0.93))
        if side > 0 { lead = arm } else { rear = arm }
      }
      guard let gesture = c.gesture else { return }
      let hitWeight = smooth(hit, 0, 9) * (1 - smooth(hit, 12, 31))
      let strike = max(c.drive * smooth(age, 150, 172), cast * smooth(age, 93, 136))
      let draw = max(wind, push * (1 - smooth(age, 145, 169)))
      let cock = draw * (1 - 0.73 * run) * (1 - strike)
      let through = strike + 0.18 * hitWeight
      let open = max(cast, rush)
      ribs.x += 0.12 * wind
      switch gesture {
      case .punch, .slash, .wing:
        let cut = gesture != .punch
        hips.y += 0.18 * cock - 0.19 * through
        ribs.y += 0.48 * cock - 0.35 * through
        ribs.x += 0.20 * through - 0.10 * cock
        ribs.z += 0.14 * through - 0.09 * cock
        shift.x += 0.28 * cock - 0.25 * through
        shift.z += 0.10 * through
        rear.aim(cock, V(0.42, -0.65, 0.65), V(-0.2, 0.61, 0.82))
        rear.aim(strike, V(0.51, -0.72, -0.52), V(0.02, 0.47, 0.93))
        if cut {
          lead.aim(cock, V(0.86, 0.57, -0.17), V(0.56, 0.81, 0.32))
          lead.aim(strike, V(0.73, 0.36 - 0.73 * hitWeight, 0.76), V(0.51 - 0.62 * hitWeight, -0.57 * hitWeight, 0.96))
          fan = 0.72 * cock - 0.45 * through
        } else {
          lead.aim(cock, V(0.57, -0.57, -0.59), V(0.16, 0.33, 0.93))
          lead.aim(strike, V(0.68, 0.29, 0.80), V(0.47, 0.34 - 0.13 * hitWeight, 0.86))
        }
      case .kick, .stomp:
        let high = gesture == .kick
        let up = max(c.drive * smooth(age, 116, 144), cast)
        let down = smooth(age, high ? 152 : 155, 172)
        knee = up * (1 - down) + 0.42 * hitWeight * (high ? 1 : 0)
        kick = high ? strike : 0
        stamp = high ? 0 : through
        shift.x -= 0.79 * up
        shift.y += 0.058 * up - 0.16 * stamp
        shift.z -= 0.14 * up
        hips.y -= 0.14 * up
        ribs += V(-0.23, 0.42, 0.23) * up
        ribs.x += 0.47 * stamp
        look.x += 0.13 * up
        lead.aim(up, V(0.91, -0.19, -0.42), V(0.94, -0.35, 0.15))
        rear.aim(up, V(0.55, -0.33, 0.73), V(-0.53, 0.54, 0.62))
      case .tail, .spin:
        let spin = gesture == .spin
        let wheel = smooth(age, 92, 172)
        turn = spin ? 2 * .pi * wheel : 2.38 * push * smooth(age, 111, 172)
        let coil = ready * (1 - wheel)
        ribs.y += -0.58 * coil + 0.46 * strike
        ribs.x += 0.21 * strike
        whip = spin ? -0.37 * coil : -0.40 * coil + 0.89 * push * smooth(age, 124, 172) + 0.12 * hitWeight
        hop = 0.19 * push * sin(.pi * wheel)
        let spread = spin ? push : strike
        lead.aim(spread, V(1, 0.13, 0.14), V(1, 0.32, 0))
        rear.aim(spread, V(1, -0.27, 0.12), V(1, -0.28, 0.04))
      case .bite, .horn, .ram:
        let horn = gesture == .horn
        let ram = gesture == .ram
        let tuck = max(ready, rush) * (1 - strike)
        ribs.x += (horn ? 0.42 : 0.12) * tuck + (horn ? -0.14 : 0.39) * through
        look.x += (horn ? 0.66 : -0.17) * tuck + (horn ? -0.42 : 0.15) * through
        shift.z += 0.13 * through
        shift.y += horn ? 0.08 * strike : -0.055 * strike
        if ram {
          ribs.y -= 0.57 * through
          ribs.z += 0.19 * strike
          lead.aim(strike, V(0.52, -0.68, 0.65), V(-0.23, 0.72, 0.68))
        } else {
          jaw = horn ? 0.21 * strike : 0.66 * max(ready, open) * (1 - smooth(hit, 0, 6))
          look.x += 0.14 * hitWeight
          lead.aim(strike, V(0.72, -0.46, -0.51), V(0.80, -0.55, 0.29))
        }
        rear.aim(strike, V(0.68, -0.37, -0.63), V(0.74, -0.62, 0.17))
      case .breath, .roar, .hurl, .summon:
        let voice = gesture == .roar
        let call = gesture == .summon
        let rearUp = max(wind, open) * (1 - strike)
        let release = call ? open * smooth(age, 136, 170) : through
        shift.y += 0.07 * open - 0.12 * release
        shift.z += 0.16 * release - 0.07 * rearUp
        ribs.x += (voice ? 0.11 : -0.37) * rearUp + (voice ? -0.23 : 0.28) * release
        look.x += (voice ? 0.17 : -0.35) * rearUp
        look.x += (voice ? -0.37 + 0.042 * sin(t * 27) : -0.07) * release
        jaw = (voice ? 0.74 : gesture == .breath ? 0.61 : 0.21) * open
        fan = 0.52 * open - 0.32 * release
        var a = V(0.89, -0.18, -0.37), b = V(0.88, -0.38, 0.25)
        if gesture == .hurl {
          a = V(0.23, 0.29, 0.94)
          b = V(-0.24, 0.31, 0.92)
        } else if call {
          a = V(0.81, -0.47, 0.42)
          b = V(0.31, -0.56, 0.79)
        }
        let gather = call ? open : rearUp
        let raised = gesture == .hurl || call
        let elbow = raised ? V(0.74, 0.65, -0.22) : V(0.67, -0.57, -0.49)
        let wrist = raised ? V(0.18, 0.96, 0.18) : V(0.41, 0.51, 0.76)
        lead.aim(gather, elbow, wrist)
        rear.aim(gather, elbow, wrist)
        lead.aim(min(1, release), a, b)
        rear.aim(min(1, release), a, b)
      case .glare:
        look += V(0.22, -0.31, -0.16) * wind + V(0.09, 0.11, 0.07) * strike
        ribs.x += 0.15 * strike
        shift.z += 0.14 * strike
      case .guarding, .boost:
        let guardUp = gesture == .guarding
        let close = guardUp ? open : max(wind, open - strike)
        ribs.x += 0.25 * close - (guardUp ? 0 : 0.21 * strike)
        look.x += 0.26 * close - (guardUp ? 0 : 0.23 * strike)
        shift.y -= 0.13 * close
        fan = -0.41 * close
        let spread = guardUp ? 0 : strike
        lead.aim(close, V(0.37, -0.43, 0.84), V(-0.52, 0.74, 0.51))
        rear.aim(close, V(0.36, -0.50, 0.80), V(-0.48, 0.61, 0.64))
        lead.aim(spread, V(0.87, 0.51, 0.11), V(0.34, 0.91, 0.23))
        rear.aim(spread, V(0.87, 0.51, 0.11), V(0.34, 0.91, 0.23))
      case .dance:
        dance = sin(age * 0.108) * open
        shift.x += 0.62 * dance
        hop = (0.03 - 0.08 * cos(age * 0.216)) * open
        ribs.z -= 0.35 * dance
        ribs.y += 0.41 * dance
        look.z += 0.25 * dance
        lead.aim(open, V(0.96, 0.88 * dance, 0.21), V(0.62, 0.41 + 0.83 * dance, 0.43))
        rear.aim(open, V(0.96, -0.88 * dance, 0.21), V(0.62, 0.41 - 0.83 * dance, 0.43))
      }
    }
  }

  func pose(_ c: BodyClock, _ p: inout BodyPose) {
    var m = Motion(c)
    let t = c.time
    if arms.isEmpty {
      m.ribs.x += 0.19 * c.drive
      m.look.y += 0.24 * c.load - 0.27 * c.drive
    }
    let balance: Float = low ? 0.18 : 1
    let hipTurn = m.hips.y * balance
    let twist = m.ribs.y * (heads.isEmpty ? 0.65 : 1) * balance
    let tilt = m.ribs.x * lean
    let roll = m.ribs.z * balance
    let down = m.shift.y * bend + m.hop
    let bounce = short ? stride * m.run * (0.13 - 0.055 * m.beat) : 0
    let step = V(m.shift.x * stance, down * stride, m.shift.z * stride) * balance
    p.move(root, step + V(0, clearance + bounce, 0))
    p.turn(root, m.hips.x * lean, hipTurn, m.hips.z * balance)
    p.turn(chest ?? root, tilt, twist, roll)

    let nod = m.look.x - 0.65 * (tilt + m.hips.x * lean)
    let glance = m.look.y - 0.83 * (twist + hipTurn)
    let tip = m.look.z - 0.57 * roll
    let neckShare: Float = necks.isEmpty ? 0 : heads.isEmpty ? 1 : 0.39
    for neck in necks {
      let w = neckShare * balance / Float(neck.count)
      p.turn(neck, nod * w, glance * w, tip * w)
    }
    for head in heads {
      let w = (1 - neckShare) * balance
      p.turn(head, nod * w, glance * w, tip * w)
    }
    for jaw in jaws { p.turn(jaw, m.jaw * balance) }
    for face in faces { keepUp(face, &p) }
    for ear in ears {
      let wave = sin(t * 3.42 - 1.3 - Float(ear.place) * 0.67 + 0.53 * ear.side)
      let flick = max(0, sin(t * 2.19 + ear.side)) * max(0, sin(t * 8.13))
      let w: Float = ear.part == .ear ? 1 : 0.48
      p.mirror(ear, (0.068 * wave - 0.13 * c.hurt + 0.10 * m.beat) * w, 0, (0.15 * flick + 0.075 * wave) * w)
    }
    // A second jaw at the end of a long crest hangs behind the head like a train.
    if let train, train.parent >= 0 {
      let parent = simd_normalize(Q(p.world(train.parent)))
      p.turn(train, parent.inverse * Q(angle: 0.18 + 0.05 * m.breath, axis: V(1, 0, 0)))
    }
    for tail in tails {
      let phase = Float(tail.place) * 0.75
      let wave = sin(2.84 * t - phase) + 0.43 * sin(4.13 * t - phase)
      let base = tail.place == 0
      let hanging = tail.parent == chest?.index ? min(0, tilt) : 0
      let pitch = base ? lift * tailScale + 0.035 * m.run - min(0, down) * 0.44 - hanging * 0.82 : 0
      let yaw = ((0.15 * wave + 0.16 * m.swing) * tailScale + m.whip * (base ? 0.88 : 0.31)) - (base ? 0.63 * hipTurn : 0)
      p.turn(tail, pitch + 0.026 * sin(3.42 * t - phase), yaw, 0.035 * wave)
    }
    for wing in wings { flap(wing, c, m, &p) }
    for arm in arms { swing(arm, c, m, &p) }
    if let sting { p.move(root, V(0, need(sting, p.place(sting.end.index, sting.tip)), 0)) }
    for leg in legs { stepFoot(leg, c, m, &p) }
    for cuff in cuffs {
      // Let a skirt follow the thigh without poking through the floor as the knee bends.
      let q = simd_normalize(Q(p.world(cuff.parent)))
      p.turn(cuff, simd_slerp(Q(angle: 0, axis: V(1, 0, 0)), q.inverse, 0.42))
    }
    for hem in hems {
      p.turn(hem, simd_normalize(Q(p.world(hem.parent))).inverse)
    }
    if short {
      // A one-piece leg cannot shorten. Lift the hips as it passes under them.
      var floor = Float.infinity
      for leg in legs {
        if let foot = leg.foot {
          floor = min(floor, p.place(foot.index, foot.pivot).y - foot.pivot.y)
        }
      }
      if floor.isFinite { p.move(root, V(0, max(0, clearance - floor), 0)) }
    }
    for hang in hangs { keepUp(hang, &p) }
    // Turn the whole planted pose, including the feet, about the body's axis.
    p.turn(root, 0, m.turn)
  }

  /// How much higher an end has to come. Sets in softly, just above the ground.
  private func need(_ hang: Hang, _ now: V) -> Float {
    let soft = 0.03 * tall, gap = max(0, hang.floor + soft - now.y)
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

  private func flap(_ bone: Bone, _ c: BodyClock, _ m: Motion, _ p: inout BodyPose) {
    let wave = sin(3.72 * c.time - 0.84 * Float(bone.place) + 0.26 * bone.side)
    let sweep = 0.16 * wave + 0.29 * m.run + m.fan + 0.13 * c.hurt
    let w: Float = bone.place == 0 ? 0.86 : 0.43
    p.mirror(bone, -0.07 * wave, -0.43 * sweep * w, sweep * w)
  }

  private func swing(_ arm: Arm, _ c: BodyClock, _ m: Motion, _ p: inout BodyPose) {
    let shoulder = arm.shoulder, s = shoulder.side
    if arm.wing {
      flap(shoulder, c, m, &p)
      p.mirror(arm.elbow, 0, 0.21 * m.run, 0.13 * sin(3.72 * c.time - 1.1))
      return
    }
    if low || simd_length(arm.upper) < 0.001 {
      p.mirror(shoulder, -0.09 * m.breath - 0.24 * c.drive - 0.14 * c.cast, 0.06 * m.rock, 0.12 * c.hold)
      return
    }
    var guardArm = s > 0 ? m.lead : m.rear
    if arm.extra { guardArm.aim(0.55, V(0.87, 0.12, -0.41), V(0.62, 0.77, 0.14)) }
    let single = arm.elbow == nil || arm.hand == nil
    if arm.hand == nil { guardArm.upper.y += 0.33 * m.run }
    let upper = single ? guardArm.upper + guardArm.lower * 0.78 : guardArm.upper
    func rotate(_ from: V, _ to: V) -> Q {
      Q(from: simd_normalize(from), to: simd_normalize(V(to.x * s, to.y, to.z)))
    }
    let q = rotate(arm.upper, upper)
    p.turn(shoulder, q)
    if simd_length(arm.lower) > 0.001 {
      let elbow = rotate(q.act(arm.lower), guardArm.lower)
      p.turn(arm.elbow, q.inverse * elbow * q)
    } else {
      p.mirror(arm.elbow, -0.58 + 0.33 * c.drive, 0.47, 0.28 + 0.07 * m.breath + 0.28 * m.run)
    }
    p.mirror(arm.hand, -0.10 + 0.08 * sin(c.time * 3.42 - s) + 0.18 * c.blow, -0.10 * c.load, 0.09 * m.swing)
  }

  private func stepFoot(_ leg: Leg, _ c: BodyClock, _ m: Motion, _ p: inout BodyPose) {
    let s = leg.hip.side, first = s > 0
    let kick = first ? m.kick : 0, knee = first ? m.knee : 0
    let retreat = first || c.gesture != nil ? 0 : smooth(c.hit, 0, 13) * (1 - smooth(c.hit, 19, 35))
    let pass = s * cos(c.phase)
    let raise = (1 - smooth(pass, -1, 0.42)) * 0.47 * m.run + 0.25 * max(0, -s * m.dance)
    let up = raise + 0.48 * knee + 0.12 * sin(.pi * retreat) + max(0, m.hop)
    let ahead = -0.55 * s * m.swing + 0.21 * knee - 0.31 * retreat + (first ? 0.22 * m.stamp : 0)
    if low || leg.foot == nil {
      p.turn(leg.hip, (0.29 * s * m.swing - 0.55 * kick - 0.26 * knee), 0, 0.11 * s * raise)
      p.turn(leg.knee, 0.51 * raise)
      return
    }
    guard let foot = leg.foot else { return }
    let length = leg.length
    var target = foot.pivot + V(0, up, ahead) * length
    let hip = p.place(leg.hip.index, leg.hip.pivot)
    // Swing the knee pole with the kick so it never flips as the toe passes hip height.
    let arc = Q(angle: -1.65 * kick, axis: V(1, 0, 0))
    let extended = hip + arc.act(V(0.11, -0.99, 0)) * length
    target += (extended - target) * kick
    if let joint = leg.knee {
      p.reach(leg.hip, joint, foot, to: target, pole: arc.act(leg.pole))
    } else {
      let here = p.place(foot.index, foot.pivot) - hip
      guard simd_length(here) > 0.001, simd_length(target - hip) > 0.001 else { return }
      guard leg.hip.parent >= 0, foot.parent >= 0 else { return }
      let parent = simd_normalize(Q(p.world(leg.hip.parent)))
      let q = Q(from: simd_normalize(here), to: simd_normalize(target - hip))
      p.turn(leg.hip, parent.inverse * q * parent)
      p.turn(foot, simd_normalize(Q(p.world(foot.parent))).inverse)
    }
    p.turn(foot, Q(angle: 0.28 * raise - 0.31 * kick, axis: V(1, 0, 0)))
  }
}
