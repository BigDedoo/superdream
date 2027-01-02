#if canImport(ModelImport)
  import ModelImport
#endif
import simd

/// A few landmarks of a particular mesh, measured before PersonalRoles bends long bodies.
nonisolated struct PersonalSkeleton {
  typealias V = SIMD3<Float>
  typealias Skin = SIMD8<UInt8>
  let national: Int
  let vertices: Int
  let width, depth: Float
  let recipe: String
  /// Degrees about the vertical axis that make the model look forward. The recipe measures the turned body.
  let turn: Float

  init(_ national: Int, _ vertices: Int, _ width: Float, _ depth: Float, _ recipe: String, turn: Float = 0) {
    self.national = national
    self.vertices = vertices
    self.width = width
    self.depth = depth
    self.recipe = recipe
    self.turn = turn
  }

  static func fit(_ source: GLB.Mesh, _ national: Int) -> GLB.Mesh? {
    let size = source.high - source.low
    guard let entry = table(national).first(where: { $0.national == national }),
      source.parts.reduce(0, { $0 + $1.vertices.count }) == entry.vertices,
      abs(size.x / size.y - entry.width) < 0.001, abs(size.z / size.y - entry.depth) < 0.001 else { return nil }
    if entry.turn == 0 { return entry.bind(source, size) }
    let turned = turned(source, entry.turn)
    return entry.bind(turned, turned.high - turned.low)
  }

  static func turned(_ source: GLB.Mesh, _ degrees: Float) -> GLB.Mesh {
    let c = cos(degrees * .pi / 180), s = sin(degrees * .pi / 180)
    func rotate(_ p: V) -> V { V(p.x * c + p.z * s, p.y, p.z * c - p.x * s) }
    var mesh = source
    mesh.joints = source.joints.map { GLB.Joint(name: $0.name, parent: $0.parent, point: rotate($0.point)) }
    mesh.low = V(repeating: .infinity)
    mesh.high = V(repeating: -.infinity)
    mesh.parts = source.parts.map { part in
      var vertices = part.vertices
      for i in vertices.indices {
        vertices[i].point = rotate(vertices[i].point)
        vertices[i].normal = rotate(vertices[i].normal)
        mesh.low = simd_min(mesh.low, vertices[i].point)
        mesh.high = simd_max(mesh.high, vertices[i].point)
      }
      return GLB.Part(vertices: vertices, indices: part.indices, skinned: part.skinned, texture: part.texture)
    }
    return mesh
  }

  private func bind(_ source: GLB.Mesh, _ size: V) -> GLB.Mesh? {
    let center = source.low + V(size.x, 0, size.z) / 2
    var joints = [GLB.Joint](), ends = [V?](), slots = [String: Int]()
    for row in recipe.split(whereSeparator: { $0 == ";" || $0.isNewline }) {
      let fields = row.split(whereSeparator: \.isWhitespace).map(String.init)
      if fields.isEmpty { continue }
      let values = fields.dropFirst(2).compactMap { Float($0) }
      guard fields.count == values.count + 2, values.count == 3 || values.count == 6 else { return nil }
      let pair = fields[0].hasPrefix("*")
      for side in pair ? ["L", "R"] : [""] {
        let name = pair ? side + fields[0].dropFirst() : fields[0]
        let parent = joints.isEmpty && fields[1] == "-" ? -1 : slots[side + fields[1]] ?? slots[fields[1]]
        guard let parent, slots[name] == nil, joints.count < 40 else { return nil }
        func point(_ i: Int) -> V {
          let x = side == "R" ? -values[i] : values[i]
          return center + V(x, values[i + 1], values[i + 2]) * size / 100
        }
        slots[name] = joints.count
        joints.append(GLB.Joint(name: name, parent: parent, point: point(0)))
        ends.append(values.count == 6 ? point(3) : nil)
      }
    }
    guard joints.first?.name == "Body" else { return nil }
    // A joint drives the segment going OUT to the next hinge. Ignore branches off the spine.
    for j in joints where j.parent >= 0 && ends[j.parent] == nil {
      let a = joints[j.parent].name.filter(\.isLetter), b = j.name.filter(\.isLetter)
      if a == b || ["Chest", "Neck", "Head"].contains(b) || b.hasSuffix("Elbow") || b.hasSuffix("Hand")
        || b.hasSuffix("Knee") || b.hasSuffix("Foot") {
        ends[j.parent] = j.point
      }
    }
    let span = size.max()
    let bones = joints.indices.map { i in
      Segment((joints[i].point - center) / span, ((ends[i] ?? joints[i].point) - center) / span,
              ["Body", "Chest", "Head", "Neck", "Back"].contains(joints[i].name.filter(\.isLetter)))
    }
    var surface = Surface()
    for part in source.parts { surface.add(part, center, span) }
    let weights = surface.skin(bones)
    var mesh = source, offset = 0
    mesh.joints = joints
    mesh.parts = source.parts.map { part in
      var vertices = part.vertices
      for i in vertices.indices {
        vertices[i].skin = weights[surface.weld[offset]]
        offset += 1
      }
      return GLB.Part(vertices: vertices, indices: part.indices, skinned: true, texture: part.texture)
    }
    return mesh
  }

  private struct Segment {
    let start, direction: V
    let inverse: Float
    let core: Bool
    init(_ a: V, _ b: V, _ core: Bool) {
      self.core = core
      start = a
      direction = b - a
      inverse = 1 / max(1e-10, simd_length_squared(direction))
    }

    func distance(_ p: V) -> Float {
      let t = min(0.94, max(0.06, simd_dot(p - start, direction) * inverse))
      return simd_distance(p, start + t * direction)
    }
  }

  private struct Surface {
    var weld = [Int](), index = [SIMD3<Int32>: Int]()
    var points = [V](), edges = [[Int]]()

    mutating func add(_ part: GLB.Part, _ center: V, _ span: Float) {
      let base = weld.count
      for v in part.vertices {
        let p = (v.point - center) / span
        let key = SIMD3<Int32>((p * 100000).rounded(.toNearestOrAwayFromZero))
        if let i = index[key] { weld.append(i); continue }
        index[key] = points.count
        weld.append(points.count)
        edges.append([])
        points.append(p)
      }
      for t in stride(from: 0, to: part.indices.count - 2, by: 3) {
        var a = weld[base + Int(part.indices[t + 2])]
        for k in t...t + 2 {
          let b = weld[base + Int(part.indices[k])]
          if a != b && !edges[a].contains(b) { edges[a].append(b); edges[b].append(a) }
          a = b
        }
      }
    }

    func components() -> [[Int]] {
      var seen = [Bool](repeating: false, count: points.count), groups = [[Int]]()
      for i in points.indices where !seen[i] {
        var group = [i], k = 0
        seen[i] = true
        while k < group.count {
          for j in edges[group[k]] where !seen[j] { seen[j] = true; group.append(j) }
          k += 1
        }
        groups.append(group)
      }
      return groups.sorted { $0.count > $1.count }
    }

    func skin(_ bones: [Segment]) -> [Skin] {
      // Only a narrow strip at each bone seeds the surface. In particular a palm cannot seed the belly
      // behind it just because the palm is closer to that skin than the spine.
      let n = points.count, m = bones.count
      var distance = [Float](repeating: .infinity, count: n), owner = [Int](repeating: 0, count: n)
      var queue = Queue()
      for (j, bone) in bones.enumerated() {
        let steps = min(16, 1 + Int(simd_length(bone.direction) * 40))
        for k in 0..<steps {
          let sample = bone.start + bone.direction * ((Float(k) + 0.5) / Float(steps))
          var closest = Float.infinity, anchor = 0
          for i in points.indices {
            let d = simd_distance_squared(points[i], sample)
            if d < closest { closest = d; anchor = i }
          }
          let d = closest.squareRoot()
          if d < distance[anchor] {
            owner[anchor] = j
            distance[anchor] = d
            queue.push(anchor, d)
          }
        }
      }
      let groups = components()
      // The torso is much thicker than a limb. Give broad surfaces facing its axis a source of their
      // own, keeping the anchored strips on thin limbs. Leave detached ornaments for the contact pass.
      for group in groups where group.contains(where: { distance[$0].isFinite }) {
        for i in group {
          var best = Float.infinity, limb = Float.infinity, joint = 0
          for j in bones.indices {
            let d = bones[j].distance(points[i])
            if bones[j].core {
              if d < best { best = d; joint = j }
            } else { limb = min(limb, d) }
          }
          if best < 1.4 * limb + 0.004 && best * 0.65 < distance[i] {
            owner[i] = joint
            distance[i] = best * 0.65
            queue.push(i, distance[i])
          }
        }
      }
      // Multi-source shortest paths over triangle edges. Prefer travel along the bone to travel away from it.
      while let (i, d) = queue.pop() {
        if d > distance[i] { continue }
        let bone = bones[owner[i]]
        let radius = bone.distance(points[i])
        for k in edges[i] {
          let edge = simd_distance(points[k], points[i])
          let cost = d + 0.45 * edge + max(0, bone.distance(points[k]) - radius)
          if cost < distance[k] {
            owner[k] = owner[i]
            distance[k] = cost
            queue.push(k, cost)
          }
        }
      }
      // Disjoint fingers, eyes, horns and teeth take the skin at their closest contact. A large separate
      // shell with its own anchors participates in the solve above like the main body.
      var cells = [SIMD3<Int32>: [Int]]()
      func cell(_ i: Int) -> SIMD3<Int32> { SIMD3<Int32>((points[i] * 24).rounded(.toNearestOrAwayFromZero)) }
      var detached = [[Int]]()
      for group in groups {
        if !distance[group[0]].isFinite { detached.append(group); continue }
        if groups.count > 1 { for i in group { cells[cell(i), default: []].append(i) } }
      }
      var weights = [Float](repeating: 0, count: n * m)
      for i in points.indices { weights[i * m + owner[i]] = 1 }
      var next = weights
      for _ in 0..<5 {
        for i in points.indices where !edges[i].isEmpty {
          let a = i * m, factor = 0.5 / Float(edges[i].count)
          for j in 0..<m { next[a + j] = 0.5 * weights[a + j] }
          for k in edges[i] {
            for j in 0..<m { next[a + j] += factor * weights[k * m + j] }
          }
        }
        swap(&weights, &next)
      }
      var result = points.indices.map { Self.pack(weights, $0 * m, m) }
      for group in detached {
        var best = Float.infinity, contact = 0, center = V.zero
        for i in group {
          center += points[i]
          let c = cell(i)
          for x in -1...1 { for y in -1...1 { for z in -1...1 {
            guard let near = cells[c &+ SIMD3(Int32(x), Int32(y), Int32(z))] else { continue }
            for k in near {
              let d = simd_distance_squared(points[i], points[k])
              if d < best { best = d; contact = k }
            }
          } } }
        }
        center /= Float(group.count)
        let j = bones.indices.min { bones[$0].distance(center) < bones[$1].distance(center) }!
        let skin = best.isFinite ? result[contact] : Skin(UInt8(j), 0, 0, 0, 255, 0, 0, 0)
        for i in group { result[i] = skin }
      }
      return result
    }

    static func pack(_ weights: [Float], _ base: Int, _ count: Int) -> Skin {
      var top = SIMD4<Float>.zero, skin = Skin(repeating: 0)
      for j in 0..<count {
        var w = weights[base + j], id = UInt8(j)
        for k in 0..<4 where w > top[k] {
          (w, top[k]) = (top[k], w)
          (id, skin[k]) = (skin[k], id)
        }
      }
      let scale = 255 / top.sum()
      var left = 255
      for k in 1..<4 {
        let byte = Int((top[k] * scale).rounded(.toNearestOrAwayFromZero))
        skin[k + 4] = UInt8(byte)
        left -= byte
      }
      skin[4] = UInt8(left)
      return skin
    }
  }

  private struct Queue {
    var heap = [(Int, Float)]()
    mutating func push(_ index: Int, _ cost: Float) {
      var i = heap.count
      heap.append((index, cost))
      while i > 0 && heap[(i - 1) / 2].1 > cost {
        heap.swapAt(i, (i - 1) / 2)
        i = (i - 1) / 2
      }
    }
    mutating func pop() -> (Int, Float)? {
      guard let first = heap.first else { return nil }
      heap.swapAt(0, heap.count - 1)
      heap.removeLast()
      var i = 0
      while 2 * i + 1 < heap.count {
        var child = 2 * i + 1
        if child + 1 < heap.count && heap[child + 1].1 < heap[child].1 { child += 1 }
        if heap[i].1 <= heap[child].1 { break }
        heap.swapAt(i, child)
        i = child
      }
      return first
    }
  }
}
