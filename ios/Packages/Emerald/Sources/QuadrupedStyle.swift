import simd

/// A stride starts at the hind feet. The shoulders follow half a beat later.
struct QuadrupedStyle: BodyStyle {
  private typealias V = SIMD3<Float>
  private typealias Q = simd_quatf
  private typealias Bone = BodyRig.Bone

  private struct Leg {
    let hip: Bone
    let knee, foot: Bone?
    let front: Bool
    let side: Float
    let print: V
    let length: Float
    let outward: Float
    let level: Q
    let fringe: Bone?
    let toe: Float

    init(_ rig: BodyRig, _ hip: Bone, _ front: Bool, _ center: Float) {
      self.hip = hip
      self.front = front
      side = hip.pivot.x < center ? -1 : 1
      let arm = hip.part == .arm
      func below(_ part: BodyRig.Part) -> Bone? { rig.all(part).first { rig.hangs($0.index, on: hip.index) } }
      let middle = below(arm ? .elbow : front ? .frontKnee : .knee)
      let end = below(arm ? .hand : front ? .frontFoot : .foot)
      foot = end
      fringe = below(.tail).flatMap { b in b.parent == middle?.index && b.place == 0 ? b : nil }
      var point = end?.pivot ?? V(hip.pivot.x, hip.pivot.y * 0.12, hip.pivot.z)
      var flat = Q(angle: 0, axis: V(1, 0, 0))
      // One paw tucked against the chest can have been read as a hand.
      if arm, let other = rig.one(.frontFoot), let middle, let end, simd_distance(end.pivot, middle.pivot) > 0.001 {
        point = V(2 * center - other.pivot.x, other.pivot.y, other.pivot.z)
        flat = Q(from: simd_normalize(end.pivot - middle.pivot), to: V(0, -1, 0))
      }
      if !front, middle == nil, let other = rig.one(.frontFoot) { point.y = min(point.y, other.pivot.y) }
      print = point
      level = flat
      let line = (middle == nil ? end?.pivot ?? point : point) - hip.pivot
      var bend: Float = 0.08
      if let middle, let end, rig.hangs(end.index, on: middle.index),
        simd_distance(hip.pivot, middle.pivot) > 0.001, simd_distance(middle.pivot, end.pivot) > 0.001 {
        knee = middle
        let upper = middle.pivot - hip.pivot
        length = simd_length(upper) + simd_distance(middle.pivot, end.pivot)
        let offset = upper - line * (simd_dot(upper, line) / max(0.00001, simd_dot(line, line)))
        // Most elbows point back. On a wide, splayed leg the bend can be almost entirely sideways.
        bend = min(1, max(0.04, side * offset.x / max(length * 0.09, simd_length(offset))))
      } else {
        knee = nil
        length = max(0.01, simd_length(line))
      }
      outward = bend
      toe = 0.2 * rig.height
    }

    func plant(_ point: V, _ curl: Float, _ p: inout BodyPose) {
      // The heel comes up before the toes dig in.
      var target = point
      target.y += max(0, toe * sin(max(0, curl)) - max(0, point.y - print.y))
      let start = p.place(hip.index, hip.pivot)
      let way = target - start
      if let knee, let foot {
        // Rotate the bend with the leg, even when the paw reaches shoulder height.
        let sagittal = V(0, way.z, -way.y) / max(0.001, simd_length(V(0, way.z, way.y)))
        let pole = V(side * outward, 0, 0) + sagittal * ((front ? -1 : 1) * (1 - outward * outward).squareRoot())
        p.reach(hip, knee, foot, to: target, pole: pole)
      } else {
        let line = (foot?.pivot ?? print) - hip.pivot
        guard simd_length(line) > 0.001, simd_length(way) > 0.001 else { return }
        let parent = hip.parent < 0 ? Q(angle: 0, axis: V(0, 1, 0)) : simd_normalize(Q(p.world(hip.parent)))
        let aim = Q(from: simd_normalize(line), to: simd_normalize(way))
        target.y += max(0, toe * simd_length(simd_cross(simd_normalize(line), simd_normalize(way))) - max(0, target.y - print.y))
        p.turn(hip, parent.inverse * aim)
        p.turn(foot, aim.inverse)
        // Without a knee to fold, the leg slides up into the body when that comes down.
        let end = p.place(foot?.index ?? hip.index, foot?.pivot ?? print)
        p.move(hip, parent.inverse.act(V(0, min(0.35 * length, max(0, target.y - end.y)), 0)))
      }
      if let foot {
        let angle = Q(angle: curl, axis: V(1, 0, 0))
        let local = p.turns[foot.index]
        p.turn(foot, local * angle * level * local.inverse)
        // Some ankle plumes hang on the shin instead of the paw.
        if let fringe { p.turn(fringe, local * Q(angle: 0.19, axis: V(1, 0, 0))) }
      }
    }
  }

  private let root, chest, head, jaw: Bone?
  private let legs: [Leg]
  private let neck, ears, crests, tails: [Bone]
  private let rear, shoulder: V
  private let step, span, bulk, spring, tailLift, hipSet, shoulderSet, clearance, muzzle, tall, sidestep: Float
  private let snout: V

  init(_ rig: BodyRig) {
    root = rig.one(.root)
    chest = rig.one(.chest)
    head = rig.one(.head)
    jaw = rig.one(.jaw)
    neck = rig.all(.neck)
    ears = rig.all(.ear)
    let hind = rig.all(.thigh)
    var fore = rig.all(.frontThigh)
    if fore.count == 1, let other = rig.all(.arm).first(where: { abs($0.pivot.z - fore[0].pivot.z) < rig.height * 0.18 }) {
      fore.append(other)
    }
    func mean(_ bones: [Bone]) -> V {
      bones.reduce(V.zero) { $0 + $1.pivot } / Float(max(1, bones.count))
    }
    let back = hind.isEmpty ? rig.one(.root)?.pivot ?? .zero : mean(hind)
    let front = mean(fore)
    rear = back
    shoulder = front
    let limbs = hind.map { Leg(rig, $0, false, back.x) } + fore.map { Leg(rig, $0, true, front.x) }
    legs = limbs
    // Unfold seated haunches, or drop a pair of straight hind legs bound above the ground.
    let drop = limbs.map { max(0.01, min($0.length, $0.hip.pivot.y - $0.print.y)) }
    let hindSet = limbs.filter { !$0.front }.map { leg -> Float in
      let extra = (leg.foot?.pivot.y ?? leg.print.y) - leg.print.y
      let slack = leg.length - (leg.hip.pivot.y - leg.print.y)
      return max(0, 0.48 * slack - 0.16 * leg.length) - extra
    }
    hipSet = hindSet.min() ?? 0
    // A folded wrist needs space below the elbow when the body crouches.
    shoulderSet = limbs.filter { $0.front }.map { leg -> Float in
      guard let joint = leg.knee else { return 0 }
      let shin = joint.pivot - leg.print
      let tuck = 1 - smooth(shin.y / max(0.01, simd_length(shin)), 0.18, 0.54)
      return min(0.24 * leg.length, max(0, leg.length - simd_distance(leg.hip.pivot, leg.print))) * tuck
    }.min() ?? 0
    let unit = max(0.01, drop.reduce(0, +) / Float(max(1, drop.count)))
    step = unit
    span = max(front.z - back.z, unit * 0.6)
    let width = limbs.map { abs($0.print.x - back.x) }.max() ?? 0
    let stout = smooth(width / unit, 0.43, 0.94)
    let deep = smooth(unit / rig.height, 0.255, 0.37)
    bulk = max(stout, deep * 0.8)
    spring = (limbs.contains { $0.knee == nil } ? 0.37 : 1) * (1 - 0.32 * bulk)
    func onLeg(_ b: Bone) -> Bool { limbs.contains { rig.hangs(b.index, on: $0.hip.index) } }
    crests = rig.all(.crest).filter { !onLeg($0) }
    muzzle = smooth(width / unit, 0.72, 1.05)
    // A broad, short-necked head can carry a muzzle all the way to the ground.
    if let skull = rig.one(.head), let hinge = rig.one(.jaw) {
      let close = 1 - smooth((skull.pivot.z - front.z) / unit, 0.23, 0.45)
      let high = smooth((skull.pivot.y - front.y) / unit, 0.3, 0.48)
      let level = smooth((hinge.pivot.y - skull.pivot.y) / unit, -0.22, -0.05)
      clearance = (neck.isEmpty ? close * high * level : 0) * smooth(width / unit, 0.45, 0.6)
    } else {
      clearance = 0
    }
    tall = rig.height
    // The chin is a guess from the hinge. Only a head that hangs low comes near the ground with it.
    let hinge = (rig.one(.jaw) ?? rig.one(.head))?.pivot ?? .zero
    snout = hinge + V(0, -min(0.7 * hinge.y, 0.5 * rig.height), 0.4 * rig.height)
    // A broad body on short legs has to jump higher before it can sway.
    sidestep = max(0.18, 0.25 * width / unit)
    let brushes = rig.all(.tail).filter { b in
      guard !onLeg(b) else { return false }
      var base = b
      while base.parent >= 0, rig.bones[base.parent].part == .tail { base = rig.bones[base.parent] }
      return base.pivot.z < back.z + 0.2 * (front.z - back.z)
    }
    tails = brushes
    tailLift = 1 - smooth((brushes.map { $0.pivot.y }.min() ?? unit) / unit, 0.25, 0.94)
  }

  // Distances in leg lengths. A raised paw is measured from its own shoulder.
  private struct Stance {
    var shift = V.zero
    var pelvis = V.zero
    var ribs = V.zero
    var face = V.zero
    var throat: Float = 0
    var jaw: Float = 0
    var ears: Float = 0
    var tail = V.zero
    var paw: Float = 0
    var rear: Float = 0
    var buck: Float = 0
    var reach: Float = 0
    var rake: Float = 0
    var hop: Float = 0
    var turn: Float = 0
    var dance: Float = 0
    var run: Float = 0
    var phase: Float = 0
  }

  private func idle(_ c: BodyClock, _ quiet: Float) -> Stance {
    var s = Stance()
    let time = c.time * (1 - 0.24 * bulk)
    let air = sin(3.43 * time + 0.34 * sin(1.7 * time)) * (0.28 + 0.72 * quiet)
    let shift = sin(time * 1.65) * quiet
    let watch = smooth(sin(1.22 * time - 0.54), 0.13, 0.87) - 0.8 * smooth(sin(0.91 * time - 2.4), 0.23, 0.94)
    let look = quiet * (watch + 0.14 * sin(2.4 * time))
    let paw = smooth(sin(0.83 * time - 1.7), 0.92, 0.996) * quiet
    s.paw = paw
    s.shift = V(0.056 * shift - 0.095 * paw, -0.052 + 0.021 * air, 0.048 * sin(time * 1.82) * quiet - 0.047 * paw)
    s.pelvis = V(0.016 * air, -0.022 * shift, -0.024 * shift)
    s.ribs = V(-0.032 * air - 0.022 * paw, 0.048 * look, 0.027 * shift)
    s.face = V(-0.048 * air - 0.09 * look + 0.13 * paw, 0.34 * look, 0.095 * look)
    s.tail.y = -0.14 * shift
    return s
  }

  private func gallop(_ c: BodyClock, _ s: inout Stance) {
    let gather = c.load * (1 - smooth(c.age, 86, 109))
    let run = c.run * (1 - smooth(c.age, 139, 165))
    let phase = c.phase * (1 - 0.27 * bulk)
    let open = cos(phase - 2.44)
    let flight = smooth(open, 0.8, 1)
    let push = sin(phase - 0.83)
    s.run = run
    s.phase = phase
    s.shift.y -= 0.115 * gather + (0.105 - 0.045 * open) * (1 - 0.8 * bulk) * run
    s.shift.z -= 0.17 * gather
    s.hop += (0.33 - 0.15 * bulk) * flight * run
    s.pelvis.x += 0.085 * gather + (0.18 * open - 0.08 * push) * run
    s.ribs.x += (-0.12 * gather - 0.22 * open * run)
    s.throat += 0.14 * gather + 0.13 * run
    s.face.x += 0.08 * gather + 0.09 * push * run
    s.tail.x += 0.14 * gather + (0.13 + 0.16 * sin(phase - 1.4)) * run
    s.ears += 0.55 * gather + 0.9 * run
  }

  private func attack(_ g: Gesture, _ c: BodyClock, _ s: inout Stance) {
    let age = c.age, hit = c.blow
    let weight = max(c.drive, max(c.hold, c.cast))
    let lift = smooth(age, 121, 152) * weight
    let strike = smooth(age, 149, 172) * weight
    let wind = c.load * (1 - smooth(age, 90, 130))
    let finish = smooth(age, 118, 163) * weight
    let cast = smooth(age, 88, 123) * weight
    let follow = c.hit < 0 ? 0 : smooth(c.hit, 0, 10) * weight
    s.shift.z += 0.13 * finish
    switch g {
    case .ram, .horn:
      let horn = g == .horn
      let rise = (horn ? 0.54 : 0.23) * strike
      s.shift.y -= 0.12 * lift - 0.12 * strike
      s.shift.z += 0.16 * strike - 0.09 * follow
      s.ribs.x += 0.12 * lift - 0.15 * strike
      s.throat += 0.24 * lift + 0.15 * strike
      s.face.x += (horn ? 0.52 : 0.38) * lift - rise - 0.19 * hit
      s.rear = (horn ? 0.33 : 0.12) * (strike - 0.65 * follow)
      s.tail.x += 0.27 * lift
      s.ears += lift
    case .bite:
      let close = c.hit < 0 ? 0 : smooth(c.hit, 0, 5)
      let shake = sin(max(0, c.hit - 3) * 0.41) * follow
      s.shift.z += 0.23 * strike - 0.14 * follow
      s.throat += 0.54 * strike - 0.22 * lift
      s.face += V(-0.28 * lift + 0.43 * strike, 0.25 * shake, -0.15 * shake)
      s.jaw = (0.66 * lift + 0.1 * wind) * (1 - close)
      s.ribs.y += 0.09 * shake
      s.ears += lift
    case .slash, .punch, .wing:
      let sweep = g == .punch ? Float(0.18) : 1
      s.shift.x -= 0.17 * lift
      s.shift.z += 0.13 * strike
      s.ribs += V(-0.08 * lift, 0.24 * lift - 0.49 * strike, 0.16 * lift - 0.12 * follow)
      s.face.y += 0.13 * lift - 0.32 * strike
      s.paw += lift
      s.reach = strike - 0.28 * follow
      s.rake = sweep * (0.48 * lift - 0.68 * strike - 0.16 * follow)
      s.tail.y += 0.45 * lift - 0.69 * strike
    case .kick:
      s.buck = strike - 0.25 * follow
      s.shift.y -= 0.15 * lift
      s.shift.z += 0.08 * lift
      s.face.x += 0.29 * lift
      s.face.y -= 0.35 * lift
      s.tail.x += 0.42 * lift
    case .stomp, .hurl, .summon:
      let stamp = g == .stomp
      let up = stamp ? smooth(age, 108, 143) * weight : smooth(age, 55, 107) * weight
      let down = smooth(age, stamp ? 149 : 133, 171) * weight
      s.rear = (up - down) * (stamp ? 1 : g == .hurl ? 0.65 : 0.41)
      s.shift.z -= 0.26 * (up - down)
      s.shift.y -= 0.115 * hit
      s.ribs.x += 0.11 * hit
      s.face.x -= (stamp ? 0.22 : 0.52) * (up - down) - 0.23 * hit
      s.throat += 0.31 * down
      s.jaw += 0.32 * (up - down)
      s.tail.x += 0.24 * down
    case .tail:
      let lash = smooth(age, 124, 172) * weight
      let swing = 0.29 * wind + 0.36 * weight - 1.23 * lash
      s.turn = swing
      s.hop += 0.21 * (weight - 0.85 * follow)
      s.pelvis.y += 0.14 * swing
      s.ribs.y -= 0.28 * swing
      s.tail += V(0.24 * lift, 0.35 * weight - 1.09 * lash - 0.24 * follow, 0)
      s.face.y -= 0.53 * swing
    case .spin:
      let turn = smooth(age, 80, 172)
      let air = 4 * turn * (1 - turn)
      s.turn = 2 * .pi * turn - 0.25 * wind
      s.hop += 0.46 * air
      s.ribs.z -= 0.26 * air
      s.face.y += 0.41 * air
      s.tail.y -= 0.63 * air
      s.ears += air
    case .breath:
      s.shift += V(0, -0.135, 0.085) * cast
      s.throat += 0.54 * cast - 0.19 * wind
      s.face.x -= 0.4 * wind + 0.08 * cast
      s.ribs.x += 0.068 * cast
      s.jaw = 0.19 * wind + 0.54 * cast
      s.ears += 0.9 * cast
      s.tail.x += 0.23 * cast
    case .roar, .boost:
      let shout = smooth(age, 78, 114) * weight
      s.rear = (g == .roar ? 0.31 : 0.57) * shout
      s.face.x -= (g == .roar ? 0.59 : 0.31) * shout
      s.face.z += 0.078 * sin(age * 0.23) * shout
      s.jaw = (g == .roar ? 0.68 : 0.26) * shout
      s.ears += shout
      s.tail.x += 0.35 * shout
    case .glare, .guarding:
      let guardUp = g == .guarding
      s.shift.y -= (guardUp ? 0.17 : 0.12) * weight
      s.shift.z += (guardUp ? -0.16 : 0.09) * weight
      s.ribs.x += 0.09 * weight
      s.throat += (guardUp ? -0.15 : 0.33) * weight
      s.face += V(guardUp ? 0.53 : 0.21, 0, guardUp ? 0 : 0.19) * weight
      s.ears += weight
      s.tail.y += (guardUp ? 0.69 : -0.24) * weight
    case .dance:
      let sway = sin((age - 53) * 0.118) * weight
      s.dance = sway
      s.shift.x -= 0.19 * sway
      s.ribs.z += 0.21 * sway
      s.face += V(-0.17 * weight, 0.35 * sway, -0.31 * sway)
      s.tail.y += 0.56 * sway
      s.hop += sidestep * sway * sway
    }
  }

  private func flinch(_ c: BodyClock, _ s: inout Stance) {
    let snap = smooth(c.hit, 0, 7) * (1 - smooth(c.hit, 8, 20))
    let brace = c.brace, jolt = 0.29 * c.hurt + 0.71 * snap, rock = c.recoil
    s.shift += V(0, -0.13, -0.09) * brace + V(0.08, -0.07, -0.2) * jolt + V(-0.07, -0.13, -0.24) * rock
    s.pelvis += V(-0.06, 0.09, -0.05) * jolt
    s.ribs += V(0.065 * brace - 0.09 * jolt + 0.11 * rock, 0.12 * jolt, -0.09 * rock)
    s.face += V(0.13 * brace - 0.245 * jolt + 0.19 * rock, 0.19 * jolt - 0.11 * rock, 0.095 * jolt)
    s.jaw += 0.32 * jolt
    s.ears += 0.6 * brace + jolt
    s.tail += V(0.17 * rock, -0.27 * jolt + 0.23 * rock, 0)
  }

  // The straight part of each paw's path passes under the body at the same speed.
  // Leave the ground at that speed, fold under, then reach past the next print.
  private func stride(_ leg: Leg, _ s: Stance) -> V {
    guard s.run > 0 else { return .zero }
    let cycle = s.phase / (2 * .pi) - (leg.front ? 0.5 : 0) - 0.036 * leg.side
    let t = cycle - cycle.rounded(.down)
    let stance: Float = 0.26 + 0.035 * bulk
    let swing = max(0, (t - stance) / (1 - stance))
    let travel = stance * 0.5 - t + smooth(swing, 0, 1)
    let lift = sin(.pi * swing)
    let fold = smooth(swing, 0.12, 0.5) * (1 - smooth(swing, 0.55, 0.94))
    let speed = min(2.42, 1.65 * span / step) * (1 - 0.24 * bulk)
    let air = leg.front ? 1 - swing : swing
    let extended = smooth(air, 0, 0.2) * (1 - smooth(air, 0.2, 0.62))
    let open = extended * (1 - 0.35 * bulk)
    let high = 0.11 * lift * lift + 0.22 * fold + 0.2 * open
    return V(0.06 * leg.side * fold, high, speed * travel + (leg.front ? 0.54 : -0.54) * open) * s.run
  }

  private func feet(_ s: Stance, _ p: inout BodyPose) {
    for leg in legs {
      let side = leg.side, front = leg.front
      let foot = leg.print
      let start = p.place(leg.hip.index, leg.hip.pivot)
      let drop = min(leg.length, max(0.01, leg.hip.pivot.y - foot.y))
      let stride = stride(leg, s)
      var point = foot + V(0, s.hop, 0) * step + stride * step
      let stretch = smooth(abs(stride.z), 0.23, 0.79)
      var curl = (front ? 0.63 : -0.45) * stride.y + (front ? -0.57 : 0.98) * stretch
      let prance = max(0, s.dance * (front ? side : -side))
      point += V(0.12 * side, 0.45, 0.22) * (prance * drop)
      if front {
        let raised = side > 0 ? s.paw : 0
        let up = max(raised, s.rear)
        let reach = side > 0 ? s.reach : 0
        let sweep = side > 0 ? s.rake : 0
        let out = (foot.x - leg.hip.pivot.x) + 0.17 * drop * side
        let target = start + V(out, -0.57 * drop, 0.29 * drop)
        point += (target - point) * up
        point += V(sweep * drop, 0.43 * drop * reach, 0.72 * leg.length * reach)
        curl += 0.37 * up - 0.64 * reach
      } else {
        let kick = start + V(foot.x - leg.hip.pivot.x, -0.16 * drop, -leg.length)
        point += (kick - point) * s.buck
        curl += 0.82 * s.buck
      }
      leg.plant(point, curl, &p)
    }
  }

  private func details(_ c: BodyClock, _ s: Stance, _ quiet: Float, _ p: inout BodyPose) {
    let t = c.time * (1 - 0.27 * bulk)
    for ear in ears {
      let beat = 5.3 * t + 0.4 * Float(ear.place) + ear.side
      let flick = smooth(sin(beat), 0.69, 1) * smooth(sin(1.47 * t + ear.side), 0.46, 1)
      let back = 0.29 * s.ears + 0.39 * flick + 0.07 * sin(beat) * quiet
      p.mirror(ear, -back / Float(ear.count), -0.12 * flick, -0.13 * flick)
    }
    for crest in crests {
      let flutter = 0.045 * sin(4.2 * t - Float(crest.place) + 0.55 * crest.side)
      p.mirror(crest, (flutter - 0.105 * s.ears + 0.12 * c.recoil) / Float(crest.count), 0, 0.4 * flutter)
    }
    for bone in tails {
      let link = Float(bone.place), count = Float(bone.count)
      let lag = 0.74 * link + 0.72 * (bone.pivot.x - rear.x) / step
      let wave = 0.29 * sin(3.43 * t - lag) + 0.18 * sin(1.69 * t - 0.55 * lag)
      let wag = (0.32 + 0.68 * quiet) * wave + 0.09 * s.run * sin(s.phase - lag)
      var rise = 0.12 * sin(2.84 * t - lag) + s.tail.x
      if bone.place == 0 {
        rise += count * (0.3 * tailLift - s.pelvis.x - 0.14 * s.buck)
      }
      p.turn(bone, rise / count, (s.tail.y + wag) / count, 0.12 * wag / count)
    }
  }

  func pose(_ c: BodyClock, _ p: inout BodyPose) {
    let busy = max(max(c.load, c.run), max(c.drive, max(c.hold, c.cast)))
    let quiet = 1 - max(busy, max(c.brace, max(c.hurt, c.recoil)))
    var s = idle(c, quiet)
    if let gesture = c.gesture {
      gallop(c, &s)
      attack(gesture, c, &s)
    }
    flinch(c, &s)

    // Rear about the hind feet, buck about the forefeet. Limit the rise by the length of the back.
    let flex = min(1, step / span) * spring
    let rearUp = min(0.69, 0.91 * step / span) * s.rear * (1 - 0.3 * bulk)
    let buck = min(0.44, 0.61 * step / span) * s.buck
    s.shift.y = s.shift.y * spring + s.hop + sin(buck) * span / step
    s.pelvis.x = s.pelvis.x * flex - rearUp + buck + atan2(hipSet - shoulderSet, span)
    s.shift.y += hipSet / step
    s.ribs.x *= flex
    s.ribs.z *= spring
    s.pelvis.z *= spring
    p.turn(root, s.pelvis.x, s.pelvis.y, s.pelvis.z)
    if let root { p.move(root, rear - p.place(root.index, rear) + s.shift * step) }
    p.turn(chest, s.ribs.x, s.ribs.y, s.ribs.z)

    // Keep the muzzle on target as the back bends. The throat can lead without pitching the whole skull down.
    let body = s.pelvis + s.ribs
    let face = s.face - body * 0.77
    let bend = neck.isEmpty ? V.zero : face * 0.38 + V(s.throat, 0, 0)
    for joint in neck {
      let a = bend / Float(neck.count)
      p.turn(joint, a.x, a.y, a.z)
    }
    var nod = face - bend
    if let head {
      let drop = (head.pivot.y - p.place(head.index, head.pivot).y) / step
      let limit = 0.51 - 0.53 * drop - 0.27 * s.jaw - body.x - muzzle * (0.21 + 0.37 * s.jaw)
      let trunk = -0.065 - 0.53 * drop - body.x
      nod.x = min(nod.x, limit + clearance * (trunk - limit))
    }
    p.turn(head, nod.x, nod.y, nod.z)
    if let head {
      // Throw the head back before the chin, or the open jaw, meets the ground.
      let chin = p.place(head.index, snout), ahead = snout.z - head.pivot.z, open = jaw == nil ? 0 : 0.4 * s.jaw * tall
      let deep = 0.5 * snout.y - chin.y + open, soft = 0.03 * tall
      let back = deep > soft ? deep : deep > -soft ? (deep + soft) * (deep + soft) / (4 * soft) : 0
      p.turn(head, -min(0.7, back / max(0.15 * tall, ahead)))
    }
    p.turn(jaw, head == nil ? 0.14 * s.jaw : s.jaw)
    details(c, s, quiet, &p)
    feet(s, &p)

    // Spin the finished pose so that the knees and the prints turn together.
    if s.turn != 0, let root {
      let center = (rear + shoulder) * 0.5
      let pivot = p.place(root.index, center)
      p.turn(root, Q(angle: s.turn, axis: V(0, 1, 0)))
      p.move(root, pivot - p.place(root.index, center))
    }
  }
}
