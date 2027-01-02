#if canImport(ModelImport)
  import ModelImport
#endif
import Foundation
import simd

/// An imported skeleton is untrusted. Check the fitted topology before
/// invoking a game animator, then require measurable motion on a weighted
/// joint. An empty, identity-only or non-finite palette is not animation.
nonisolated enum PersonalMotion {
  static let expected: [Int32: Int] = [
    97: 57, 130: 40, 345: 41, 406: 56, 277: 17, 280: 31, 283: 31, 288: 33,
  ].merging(PersonalSpecies.all.map { (Int32($0), $1.joints + $1.more.count) }) { own, _ in own }

  static func idle(_ id: Int32) -> Encounter {
    let event = Encounter()
    event.mode = 3
    event.duel.active = true
    event.releaseFrame = 170
    event.ally.species = id
    event.foe.species = id == 288 ? 277 : 288
    return event
  }

  static func animator(_ id: Int32) -> FighterRigs.Animator? {
    switch id {
    case 280: return TorchicRig.palette
    case 283: return MudkipRig.palette
    case 277, 288: return { RescueRig.palette($0, $1, $2) }
    default: return FighterRigs.bySpecies[id]
    }
  }

  static func supports(
    _ id: Int32, rig: [[String: Any]], parts: [GLB.Part]
  ) -> Bool {
    guard expected[id] == rig.count, let animator = animator(id) else { return false }
    return moves(id, rig, parts, singleRoot: ArtworkCheck.requiresSingleRoot(Int(id), count: rig.count), animator)
  }

  static func byName(_ motion: BodyMotion) -> FighterRigs.Animator {
    { _, _, event in motion.palette(BodyClock(time: Float(event.tick) / 60)) }
  }

  static func movesByName(_ rig: [[String: Any]], _ parts: [GLB.Part]) -> Bool {
    rig.count <= PersonalRoles.limit && moves(1, rig, parts, singleRoot: true, nil)
  }

  private static func moves(
    _ id: Int32, _ rig: [[String: Any]], _ parts: [GLB.Part], singleRoot: Bool, _ speciesAnimator: FighterRigs.Animator?
  ) -> Bool {
    guard let data = try? JSONSerialization.data(withJSONObject: rig),
      let joints = try? JSONDecoder().decode([RescueJoint].self, from: data)
    else { return false }
    for (i, joint) in joints.enumerated() {
      guard joint.parent >= -1, joint.parent < i,
        joint.parent >= 0 || i == 0 || !singleRoot
      else { return false }
    }
    var used = Set<Int>()
    for part in parts where part.skinned {
      for vertex in part.vertices {
        for i in 0..<4 where vertex.skin[i + 4] > 0 {
          let bone = Int(vertex.skin[i])
          guard bone < joints.count else { return false }
          used.insert(bone)
        }
      }
    }
    guard !used.isEmpty else { return false }
    let animator = speciesAnimator ?? byName(BodyMotion(joints))
    let event = idle(id)
    var previous: [simd_float4x4] = []
    var moving = false
    for tick in [1, 34, 91] {
      event.tick = tick
      let palette = animator(joints, id, event.performer(event.allySlot))
      guard palette.count == joints.count else { return false }
      for i in palette.indices {
        for column in 0..<4 {
          let v = palette[i][column]
          guard simd_length_squared(v).isFinite else { return false }
          if !previous.isEmpty, used.contains(i),
            simd_distance_squared(v, previous[i][column]) > 1e-7
          {
            moving = true
          }
        }
      }
      previous = palette
    }
    return moving
  }
}
