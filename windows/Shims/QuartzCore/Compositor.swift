import Foundation

/// Matches Draw in shaders/Compositor.slang.
private struct DrawBlock {
  var m0 = SIMD4<Float>(), m1 = SIMD4<Float>(), m2 = SIMD4<Float>()
  var region = SIMD4<Float>()
  var rect = SIMD4<Float>(), shape = SIMD4<Float>(), radii = SIMD4<Float>()
  var place = SIMD4<Float>(0, 0, 1, 1), uv = SIMD4<Float>(0, 0, 1, 1)
  var color = SIMD4<Float>(repeating: 1)
  var extra = SIMD4<Float>(0, 2, 0, 0)
  var mode = SIMD4<UInt32>()
  var clips = (ClipBlock(), ClipBlock(), ClipBlock(), ClipBlock())
}
private struct ClipBlock {
  var m0 = SIMD4<Float>(), m1 = SIMD4<Float>(), m2 = SIMD4<Float>()
  var rect = SIMD4<Float>(), radii = SIMD4<Float>(), extra = SIMD4<Float>(2, 0, 0, 0)
}
private struct StopBlock {
  var color = [SIMD4<Float>](repeating: .zero, count: 16)
  var at = [SIMD4<Float>](repeating: .zero, count: 4)
}
private enum Kind: UInt32 {
  case solid, image, border, coverage, shadow, linear, radial, conic, masked, blur, fade
}

extension SIMD4 where Scalar == Float {
  init(_ r: CGRect) { self.init(Float(r.minX), Float(r.minY), Float(r.width), Float(r.height)) }
  /// Premultiplied, with a further opacity.
  init(_ c: CGColor, _ opacity: Float) {
    let s = c.sRGBA, a = s.w * opacity
    self.init(s.x * a, s.y * a, s.z * a, a)
  }
}

/// Corner radii and the superellipse power that draw a layer's outline.
struct Corners {
  var radii = SIMD4<Float>()
  var power: Float = 2
  var square: Bool { radii == .zero }

  init() {}
  init(_ s: LayerState, in box: CGSize) {
    let r = s.cornerRadius
    guard r > 0 else { return }
    let most = min(box.width, box.height) / 2
    var k = min(r, most)
    if s.cornerCurve == .continuous, k < most {
      // The curve starts further out and passes through the same diagonal point as the circle.
      let wide = min(r * 1.528665, most)
      power = Float(-1 / log2(1 - 0.29289322 * Double(k / wide)))
      k = wide
    }
    let m = s.maskedCorners, f = Float(k)
    radii = SIMD4(
      m.contains(.layerMinXMinYCorner) ? f : 0, m.contains(.layerMaxXMinYCorner) ? f : 0,
      m.contains(.layerMinXMaxYCorner) ? f : 0, m.contains(.layerMaxXMaxYCorner) ? f : 0)
  }
}

/// Draws render trees with Metal. All coordinates inside are window pixels, y down.
public final class Compositor {
  private struct Clip {
    var block = ClipBlock()
    var box: CGRect
    /// Needs the shader. A pixel-aligned rectangle is only a scissor.
    var shaped: Bool
  }
  private struct Item {
    var block: DrawBlock
    var stops: StopBlock?
    var first: MTLTexture?
    var second: MTLTexture?
    var scissor: CGRect
  }
  /// One render pass over part of the window.
  private final class Pass {
    let texture: MTLTexture
    let region: CGRect
    let clears: Bool
    var items = [Item]()
    init(_ texture: MTLTexture, _ region: CGRect, clears: Bool) {
      (self.texture, self.region, self.clears) = (texture, region, clears)
    }
  }
  /// A render target whose passes are split when something needs to read it midway.
  private final class Surface {
    var pass: Pass
    init(_ pass: Pass) { self.pass = pass }
  }

  public let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipeline: MTLRenderPipelineState
  private let uploads: Uploads
  private let blank: MTLTexture
  private var passes = [Pass]()
  private var pool = [MTLTexture](), lent = [MTLTexture]()
  private var targets = [MTLTexture](), turn = 0
  public private(set) var drawCalls = 0, passCount = 0
  public var uploadCount: Int { uploads.count }

  public init?(device: MTLDevice) {
    self.device = device
    guard let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary(),
      let vertex = library.makeFunction(name: "ca_vertex"), let fragment = library.makeFunction(name: "ca_fragment")
    else {
      NSLog("Compositor: ca_vertex or ca_fragment is missing from the shader library")
      return nil
    }
    let d = MTLRenderPipelineDescriptor()
    d.label = "Compositor"
    d.vertexFunction = vertex
    d.fragmentFunction = fragment
    let c = d.colorAttachments[0]!
    c.pixelFormat = .bgra8Unorm
    c.isBlendingEnabled = true
    c.sourceRGBBlendFactor = .one
    c.sourceAlphaBlendFactor = .one
    c.destinationRGBBlendFactor = .oneMinusSourceAlpha
    c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
    do { pipeline = try device.makeRenderPipelineState(descriptor: d) } catch {
      NSLog("Compositor: %@", "\(error)")
      return nil
    }
    self.queue = queue
    uploads = Uploads(device)
    guard let blank = uploads.make(1, 1, [UInt8](repeating: 255, count: 4), 4) else { return nil }
    self.blank = blank
  }

  // MARK: Frame

  /// Draws the tree of `root` over black and returns the window's picture. `scale` is pixels per point.
  public func render(_ root: CALayer, pixels: CGSize, scale: CGFloat, at now: Double) -> MTLTexture? {
    guard let target = target(Int(pixels.width), Int(pixels.height)) else { return nil }
    let node = root._node(at: now, root: true)
    guard let buffer = queue.makeCommandBuffer() else { return nil }
    buffer.label = "Compositor"
    uploads.sweep()
    passes = []
    let all = CGRect(x: 0, y: 0, width: CGFloat(target.width), height: CGFloat(target.height))
    let pass = Pass(target, all, clears: true)
    let surface = Surface(pass)
    if let node {
      var plane = Plane()
      (plane.a, plane.d) = (Double(scale), Double(scale))
      paint(node, CATransform3DIdentity, plane, [], 1, still: true, all, surface)
    }
    passes.append(surface.pass)
    encode(buffer)
    buffer.commit()
    pool += lent
    lent = []
    if pool.count > 24 { pool.removeFirst(pool.count - 24) }
    return target
  }
  private func target(_ w: Int, _ h: Int) -> MTLTexture? {
    guard w > 0, h > 0 else { return nil }
    if targets.first.map({ $0.width != w || $0.height != h }) ?? true {
      targets = (0..<2).compactMap { _ in makeTarget(w, h) }
    }
    guard targets.count == 2 else { return nil }
    turn ^= 1
    return targets[turn]
  }
  private func makeTarget(_ w: Int, _ h: Int) -> MTLTexture? {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    d.usage = [.renderTarget, .shaderRead]
    d.storageMode = .private
    return device.makeTexture(descriptor: d)
  }
  /// An offscreen surface for part of the window. The texture may be larger than the region.
  private func offscreen(_ region: CGRect) -> Surface? {
    func round(_ n: CGFloat) -> Int { (Int(n) + 63) / 64 * 64 }
    let w = round(region.width), h = round(region.height)
    let t: MTLTexture
    if let i = pool.firstIndex(where: { $0.width == w && $0.height == h }) {
      t = pool.remove(at: i)
    } else {
      guard let fresh = makeTarget(w, h) else { return nil }
      t = fresh
    }
    lent.append(t)
    return Surface(Pass(t, CGRect(x: region.minX, y: region.minY, width: CGFloat(w), height: CGFloat(h)), clears: true))
  }

  private func encode(_ buffer: MTLCommandBuffer) {
    (drawCalls, passCount) = (0, passes.count)
    for pass in passes {
      let d = MTLRenderPassDescriptor()
      let c = d.colorAttachments[0]!
      c.texture = pass.texture
      c.loadAction = pass.clears ? .clear : .load
      c.storeAction = .store
      c.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
      guard let e = buffer.makeRenderCommandEncoder(descriptor: d) else { continue }
      e.setRenderPipelineState(pipeline)
      let w = pass.texture.width, h = pass.texture.height
      for var item in pass.items {
        let s = item.scissor
        let x0 = max(0, Int((s.minX - pass.region.minX).rounded(.down)))
        let y0 = max(0, Int((s.minY - pass.region.minY).rounded(.down)))
        let x1 = min(w, Int((s.maxX - pass.region.minX).rounded(.up)))
        let y1 = min(h, Int((s.maxY - pass.region.minY).rounded(.up)))
        guard x1 > x0, y1 > y0 else { continue }
        e.setScissorRect(MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
        item.block.region = SIMD4(Float(pass.region.minX), Float(pass.region.minY), Float(w), Float(h))
        withUnsafeBytes(of: &item.block) {
          e.setVertexBytes($0.baseAddress!, length: $0.count, index: 0)
          e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0)
        }
        if let stops = item.stops {
          let all = stops.color + stops.at
          all.withUnsafeBytes { e.setFragmentBytes($0.baseAddress!, length: $0.count, index: 1) }
        }
        e.setFragmentTexture(item.first ?? blank, index: 0)
        e.setFragmentTexture(item.second ?? blank, index: 1)
        e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        drawCalls += 1
      }
      e.endEncoding()
    }
    passes = []
  }

  // MARK: Painting

  private static func box(_ clips: [Clip], _ all: CGRect) -> CGRect { clips.reduce(all) { $0.intersection($1.box) } }

  /// - Parameters:
  ///   - spread: the parent's sublayer transform, already about its anchor.
  ///   - still: nothing between here and the window is moving, so bitmaps may settle on whole pixels.
  private func paint(
    _ node: RenderNode, _ spread: CATransform3D, _ parent: Plane, _ clips: [Clip], _ alpha: Float, still: Bool,
    _ visible: CGRect, _ out: Surface
  ) {
    if let t = node.transition {
      cross(node, t, spread, parent, clips, alpha, visible, out)
      return
    }
    let opacity = alpha * max(0, min(1, node.s.opacity))
    guard opacity > 0.001 else { return }
    let local = spread == CATransform3DIdentity ? node.s.local : CATransform3DConcat(node.s.local, spread)
    let plane = Plane(local).then(parent)
    let solid = node.mask == nil && clips.filter(\.shaped).count < 4
      && (opacity >= 0.999 || !node.s.allowsGroupOpacity || node.weight <= 1)
    if solid {
      fill(node, plane, clips, opacity, still: still, visible, out)
      return
    }
    let region = Self.extent(node, plane).intersection(Self.box(clips, visible)).integral
    guard !region.isNull, region.width >= 1, region.height >= 1, let group = offscreen(region) else { return }
    fill(node, plane, [], 1, still: still, region, group)
    passes.append(group.pass)
    var mask: Surface?
    if let m = node.mask {
      guard let layer = offscreen(region) else { return }
      paint(m, CATransform3DIdentity, plane, [], 1, still: still, region, layer)
      passes.append(layer.pass)
      mask = layer
    }
    put(group, mask, region, clips, opacity, visible, out)
  }

  /// Draws a finished offscreen surface back into its place.
  private func put(
    _ group: Surface, _ mask: Surface?, _ region: CGRect, _ clips: [Clip], _ opacity: Float, _ visible: CGRect,
    _ out: Surface, fade: Float? = nil
  ) {
    var b = DrawBlock()
    b.rect = SIMD4(region)
    b.shape = b.rect
    b.place = SIMD4(group.pass.region)
    b.color = SIMD4(repeating: opacity)
    b.extra.z = fade ?? 0
    add(b, mask == nil ? .image : fade != nil ? .fade : .masked, Plane(), clips, visible, out, group.pass.texture,
      mask?.pass.texture, flags: 2, grow: false)
  }

  private func cross(
    _ node: RenderNode, _ t: RenderNode.Transition, _ spread: CATransform3D, _ parent: Plane, _ clips: [Clip],
    _ alpha: Float, _ visible: CGRect, _ out: Surface
  ) {
    let new = RenderNode(node.s)
    (new.content, new.children, new.mask, new.blur) = (node.content, node.children, node.mask, node.blur)
    let p = max(0, min(1, t.progress)), q = CGFloat(p)
    if t.type == .fade {
      func reach(_ n: RenderNode) -> CGRect {
        let l = spread == CATransform3DIdentity ? n.s.local : CATransform3DConcat(n.s.local, spread)
        return Self.extent(n, Plane(l).then(parent))
      }
      var region = reach(new)
      if let old = t.before { region = region.union(reach(old)) }
      region = region.intersection(Self.box(clips, visible)).integral
      guard !region.isNull, region.width >= 1, region.height >= 1, let a = offscreen(region), let b = offscreen(region)
      else { return }
      if let old = t.before { paint(old, spread, parent, [], 1, still: false, region, a) }
      paint(new, spread, parent, [], 1, still: false, region, b)
      passes.append(a.pass)
      passes.append(b.pass)
      put(a, b, region, clips, alpha, visible, out, fade: Float(p))
      return
    }
    // iOS layers count y downwards, so "from top" enters at the visual bottom.
    let size = node.s.bounds.size
    let way: CGPoint
    switch t.subtype {
    case .fromRight: way = CGPoint(x: size.width, y: 0)
    case .fromTop: way = CGPoint(x: 0, y: size.height)
    case .fromBottom: way = CGPoint(x: 0, y: -size.height)
    default: way = CGPoint(x: -size.width, y: 0)
    }
    func moved(_ k: CGFloat) -> CATransform3D {
      CATransform3DConcat(CATransform3DMakeTranslation(way.x * k, way.y * k, 0), spread)
    }
    let under = t.type == .reveal
    if under { paint(new, spread, parent, clips, alpha, still: false, visible, out) }
    if let old = t.before {
      // A push fades as it slides.
      let k = t.type == .moveIn ? 0 : -q
      paint(old, moved(k), parent, clips, alpha * (t.type == .push ? Float(1 - p) : 1), still: false, visible, out)
    }
    if !under {
      paint(new, moved(1 - q), parent, clips, alpha * (t.type == .push ? Float(p) : 1), still: false, visible, out)
    }
  }

  private func add(
    _ block: DrawBlock, _ kind: Kind, _ plane: Plane, _ clips: [Clip], _ visible: CGRect, _ out: Surface,
    _ first: MTLTexture? = nil, _ second: MTLTexture? = nil, flags: UInt32 = 0, stops: StopBlock? = nil,
    count: Int = 0, grow: Bool = true
  ) {
    var b = block
    let scissor = Self.box(clips, visible).intersection(out.pass.region)
    guard !scissor.isNull, scissor.width > 0, scissor.height > 0 else { return }
    let quad = CGRect(x: CGFloat(b.rect.x), y: CGFloat(b.rect.y), width: CGFloat(b.rect.z), height: CGFloat(b.rect.w))
    guard plane.map(quad).insetBy(dx: -1, dy: -1).intersects(scissor) else { return }
    if grow {
      // Room for the soft edge, a pixel wide whatever the scale is.
      let g = Float(1.5 / max(0.05, min(plane.magnitude, 100)))
      b.rect += SIMD4(-g, -g, 2 * g, 2 * g)
    }
    b.m0 = SIMD4(Float(plane.a), Float(plane.b), Float(plane.gx), 0)
    b.m1 = SIMD4(Float(plane.c), Float(plane.d), Float(plane.gy), 0)
    b.m2 = SIMD4(Float(plane.tx), Float(plane.ty), Float(plane.gw), 0)
    let shaped = clips.filter(\.shaped).prefix(4).map(\.block)
    if shaped.count > 0 { b.clips.0 = shaped[0] }
    if shaped.count > 1 { b.clips.1 = shaped[1] }
    if shaped.count > 2 { b.clips.2 = shaped[2] }
    if shaped.count > 3 { b.clips.3 = shaped[3] }
    b.mode = SIMD4(kind.rawValue, UInt32(shaped.count), flags, UInt32(count))
    out.pass.items.append(Item(block: b, stops: stops, first: first, second: second, scissor: scissor))
  }

  /// The layer's own drawing and its children, without its group opacity and mask.
  private func fill(
    _ node: RenderNode, _ plane: Plane, _ outer: [Clip], _ alpha: Float, still: Bool, _ visible: CGRect, _ out: Surface
  ) {
    let s = node.s, bounds = s.bounds
    let corners = Corners(s, in: bounds.size)
    if node.hasShadow { shade(node, corners, plane, outer, alpha, still, visible, out) }
    if node.blur > 0 { blurBehind(node, corners, plane, outer, alpha, visible, out) }

    var clips = outer
    if s.masksToBounds, let inverse = plane.inverse {
      let box = plane.map(bounds)
      let even = plane.isUpright && corners.square
        && [box.minX, box.minY, box.maxX, box.maxY].allSatisfy { abs($0 - $0.rounded()) < 0.02 }
      var c = Clip(box: even ? box.rounded() : box.insetBy(dx: -1, dy: -1), shaped: !even)
      c.block.m0 = SIMD4(Float(inverse.a), Float(inverse.b), Float(inverse.gx), 0)
      c.block.m1 = SIMD4(Float(inverse.c), Float(inverse.d), Float(inverse.gy), 0)
      c.block.m2 = SIMD4(Float(inverse.tx), Float(inverse.ty), Float(inverse.gw), 0)
      c.block.rect = SIMD4(bounds)
      c.block.radii = corners.radii
      c.block.extra.x = corners.power
      clips.append(c)
      if Self.box(clips, visible).isEmpty { return }
    }

    var b = DrawBlock()
    b.rect = SIMD4(bounds)
    b.shape = b.rect
    b.radii = corners.radii
    b.extra.y = corners.power
    if let c = node.ownBackground {
      b.color = SIMD4(c, alpha)
      add(b, .solid, plane, outer, visible, out)
    }

    switch node.content {
    case .none: contents(node, plane, clips, alpha, still, visible, out)
    case .metal(let f):
      var m = DrawBlock()
      m.rect = SIMD4(bounds)
      m.shape = m.rect
      m.place = m.rect
      m.color = SIMD4(repeating: alpha)
      let srgb = f.texture.pixelFormat == .bgra8Unorm_srgb || f.texture.pixelFormat == .rgba8Unorm_srgb
      var flags: UInt32 = (srgb ? 1 : 0) | (f.isOpaque ? 4 : 0)
      let w = Double(bounds.width) * plane.magnitude
      if abs(w - Double(f.texture.width)) < 0.5 || (w > Double(f.texture.width) && s.magnificationFilter == .nearest) {
        flags |= 2
      }
      add(m, .image, plane, clips, visible, out, f.texture, flags: flags)
    case .gradient(let g):
      let stops = g.stops.prefix(16)
      var block = StopBlock()
      for (i, stop) in stops.enumerated() {
        block.color[i] = stop.0
        block.at[i / 4][i % 4] = stop.1
      }
      func point(_ p: CGPoint) -> (Float, Float) {
        (Float(bounds.minX + p.x * bounds.width), Float(bounds.minY + p.y * bounds.height))
      }
      let (p, q) = (point(g.startPoint), point(g.endPoint))
      b.place = SIMD4(p.0, p.1, q.0, q.1)
      b.color = SIMD4(repeating: alpha)
      let kind = g.type == .radial ? Kind.radial : g.type == .conic ? .conic : .linear
      add(b, kind, plane, clips, visible, out, stops: block, count: stops.count)
    case .shape(let r): shape(r, plane, clips, alpha, visible, out)
    case .snapshot(let old):
      let o = old.s.bounds.origin
      let move = CATransform3DMakeTranslation(bounds.minX - o.x, bounds.minY - o.y, 0)
      fill(old, Plane(move).then(plane), clips, alpha, still: still, visible, out)
    }

    if !node.children.isEmpty {
      let spread = s.spread ?? CATransform3DIdentity
      for c in node.children { paint(c, spread, plane, clips, alpha, still: still && !c.moving, visible, out) }
    }
    if node.hasBorder, let c = s.borderColor {
      b.color = SIMD4(c, alpha)
      b.extra.x = Float(s.borderWidth)
      b.place = SIMD4(0, 0, 1, 1)
      add(b, .border, plane, outer, visible, out)
    }
  }

  private func contents(
    _ node: RenderNode, _ plane: Plane, _ clips: [Clip], _ alpha: Float, _ still: Bool, _ visible: CGRect,
    _ out: Surface
  ) {
    let s = node.s
    var plane = plane
    let texture: MTLTexture?, size: CGSize, backing: BackingStore?
    var flags: UInt32 = 0
    if let b = s.contents as? BackingStore {
      guard plane.map(s.bounds).intersects(Self.box(clips, visible)) else { return }
      (texture, size, backing) = (uploads.texture(b), b.size, b)
      if still, plane.isUpright, abs(plane.a - Double(b.scale)) < 1e-3, abs(plane.d - Double(b.scale)) < 1e-3 {
        // Text that is not moving sits on whole pixels at every display scale.
        let o = plane.map(s.bounds.origin)
        plane.tx += Double(o.x.rounded() - o.x)
        plane.ty += Double(o.y.rounded() - o.y)
        flags = 2
      }
    } else if let any = s.contents, let image = any as? CGImage {
      let k = max(0.01, s.contentsScale)
      (texture, backing) = (uploads.texture(image), nil)
      size = CGSize(
        width: CGFloat(image.width) * s.contentsRect.width / k, height: CGFloat(image.height) * s.contentsRect.height / k)
    } else {
      return
    }
    guard let texture else { return }
    let place = node.placement(size, backing: backing)
    guard place.width > 0, place.height > 0 else { return }
    var b = DrawBlock()
    b.rect = SIMD4(place)
    b.shape = b.rect
    b.place = b.rect
    b.uv = SIMD4(s.contentsRect)
    b.color = SIMD4(repeating: alpha)
    if Double(place.width) * plane.magnitude > Double(texture.width) * Double(s.contentsRect.width),
      s.magnificationFilter == .nearest
    { flags |= 2 }
    let center = s.contentsCenter
    guard center != CGRect(x: 0, y: 0, width: 1, height: 1), backing == nil else {
      add(b, .image, plane, clips, visible, out, texture, flags: flags, grow: flags & 2 == 0)
      return
    }
    // Nine parts: the corners keep their size and the middle stretches.
    let k = s.contentsScale, w = CGFloat(texture.width), h = CGFloat(texture.height)
    let us = [0, center.minX, center.maxX, 1], vs = [0, center.minY, center.maxY, 1]
    let left = us[1] * w / k, right = (1 - us[2]) * w / k, top = vs[1] * h / k, bottom = (1 - vs[2]) * h / k
    let sx = min(1, place.width / max(left + right, 1e-3)), sy = min(1, place.height / max(top + bottom, 1e-3))
    let xs = [place.minX, place.minX + left * sx, place.maxX - right * sx, place.maxX]
    let ys = [place.minY, place.minY + top * sy, place.maxY - bottom * sy, place.maxY]
    for j in 0..<3 {
      for i in 0..<3 where xs[i + 1] > xs[i] && ys[j + 1] > ys[j] {
        b.rect = SIMD4(CGRect(x: xs[i], y: ys[j], width: xs[i + 1] - xs[i], height: ys[j + 1] - ys[j]))
        b.place = b.rect
        b.uv = SIMD4(Float(us[i]), Float(vs[j]), Float(us[i + 1] - us[i]), Float(vs[j + 1] - vs[j]))
        add(b, .image, plane, clips, visible, out, texture, flags: flags, grow: false)
      }
    }
  }

  private func shape(
    _ r: ShapeRaster, _ plane: Plane, _ clips: [Clip], _ alpha: Float, _ visible: CGRect, _ out: Surface
  ) {
    let st = r.state
    if let c = st.fillColor, c.sRGBA.w > 0, let path = st.path {
      var box = CGRect.zero
      if path.isRect(&box) {
        var b = DrawBlock()
        b.rect = SIMD4(box)
        b.shape = b.rect
        b.color = SIMD4(c, alpha)
        add(b, .solid, plane, clips, visible, out)
      }
    }
    let seen = Self.box(clips, visible)
    guard let inverse = plane.inverse, !seen.isEmpty else { return }
    let scale = CGFloat(max(0.05, min(plane.magnitude, 64)))
    uploads.prepare(r, scale: scale, visible: inverse.map(seen))
    var b = DrawBlock()
    if let c = st.fillColor, c.sRGBA.w > 0, let t = r.fill as? MTLTexture {
      b.rect = SIMD4(r.fillBox)
      b.place = b.rect
      b.color = SIMD4(c, alpha)
      add(b, .coverage, plane, clips, visible, out, t, grow: false)
    }
    if let c = st.strokeColor, c.sRGBA.w > 0, let t = r.stroke as? MTLTexture {
      b.rect = SIMD4(r.strokeBox)
      b.place = b.rect
      b.color = SIMD4(c, alpha)
      add(b, .coverage, plane, clips, visible, out, t, grow: false)
    }
  }

  private func shade(
    _ node: RenderNode, _ corners: Corners, _ plane: Plane, _ clips: [Clip], _ alpha: Float, _ still: Bool,
    _ visible: CGRect, _ out: Surface
  ) {
    let s = node.s
    guard let color = s.shadowColor else { return }
    let sigma = max(0, s.shadowRadius), k = alpha * s.shadowOpacity
    let moved = Plane(CATransform3DMakeTranslation(s.shadowOffset.width, s.shadowOffset.height, 0)).then(plane)
    var b = DrawBlock()
    func soft(_ shadow: Uploads.Shadow) {
      b.rect = SIMD4(shadow.box)
      b.place = b.rect
      b.color = SIMD4(color, k)
      add(b, .coverage, moved, clips, visible, out, shadow.texture, grow: false)
    }
    func box(_ rect: CGRect, _ radii: SIMD4<Float>, _ power: Float, _ strength: Float) {
      b.shape = SIMD4(rect)
      b.radii = radii
      b.color = SIMD4(color, k * strength)
      b.extra = SIMD4(Float(sigma), power, 0, 0)
      b.rect = SIMD4(rect.insetBy(dx: -sigma * 3, dy: -sigma * 3))
      add(b, sigma > 0.01 ? .shadow : .solid, moved, clips, visible, out)
    }
    if let path = s.shadowPath {
      var rect = CGRect.zero
      if path.isRect(&rect) {
        box(rect, .zero, 2, 1)
      } else if let shadow = uploads.shadow(path, sigma: sigma, scale: CGFloat(plane.magnitude)) {
        soft(shadow)
      }
      return
    }
    if let c = node.ownBackground, c.sRGBA.w > 0.99 || !node.hasContent {
      return box(s.bounds, corners.radii, corners.power, c.sRGBA.w)
    }
    if case .none = node.content, node.children.isEmpty, let store = s.contents as? BackingStore,
      let shadow = uploads.shadow(store, in: node.placement(store.size, backing: store), sigma: sigma)
    {
      return soft(shadow)
    }
    // Anything else casts the outline of all that it draws.
    let pixels = sigma * CGFloat(plane.magnitude)
    let bare = RenderNode(s)
    (bare.content, bare.children) = (node.content, node.children)
    bare.s.shadowOpacity = 0
    let pad = ceil(pixels * 3) + 2
    let o = moved.map(s.bounds.origin), p = plane.map(s.bounds.origin)
    let dx = o.x - p.x, dy = o.y - p.y
    let wanted = Self.box(clips, visible).offsetBy(dx: -dx, dy: -dy).insetBy(dx: -pad, dy: -pad)
    let region = Self.extent(bare, plane).insetBy(dx: -pad, dy: -pad).intersection(wanted).integral
    guard !region.isNull, region.width >= 1, region.height >= 1, let a = offscreen(region) else { return }
    fill(bare, plane, [], 1, still: still, region, a)
    passes.append(a.pass)
    guard let blurred = blur(a, region, pixels) else { return }
    b.rect = SIMD4(region)
    b.place = SIMD4(blurred.pass.region)
    b.color = SIMD4(color, k)
    add(b, .coverage, Plane(CATransform3DMakeTranslation(dx, dy, 0)), clips, visible, out, blurred.pass.texture, grow: false)
  }

  /// Two passes of a Gaussian, finished and ready to be sampled.
  private func blur(_ source: Surface, _ region: CGRect, _ sigma: CGFloat) -> Surface? {
    guard sigma > 0.1 else { return source }
    var from = source
    for axis in 0..<2 {
      guard let to = offscreen(region) else { return nil }
      var b = DrawBlock()
      b.rect = SIMD4(region)
      b.place = SIMD4(from.pass.region)
      let t = from.pass.texture
      b.extra = SIMD4(Float(sigma), 2, axis == 0 ? 1 / Float(t.width) : 0, axis == 1 ? 1 / Float(t.height) : 0)
      add(b, .blur, Plane(), [], region, to, t, grow: false)
      passes.append(to.pass)
      from = to
    }
    return from
  }

  private func blurBehind(
    _ node: RenderNode, _ corners: Corners, _ plane: Plane, _ clips: [Clip], _ alpha: Float, _ visible: CGRect,
    _ out: Surface
  ) {
    let sigma = node.blur * CGFloat(plane.magnitude)
    let area = plane.map(node.s.bounds).intersection(Self.box(clips, visible)).integral
    guard !area.isNull, area.width >= 1, area.height >= 1 else { return }
    // End the surface's pass so that what it holds can be read, then go on with a new one over it.
    let done = out.pass
    passes.append(done)
    out.pass = Pass(done.texture, done.region, clears: false)
    let pad = ceil(sigma * 3)
    let region = area.insetBy(dx: -pad, dy: -pad).intersection(done.region).integral
    guard let soft = blur(Surface(Pass(done.texture, done.region, clears: false)), region, sigma) else { return }
    var b = DrawBlock()
    b.rect = SIMD4(node.s.bounds)
    b.shape = b.rect
    b.radii = corners.radii
    b.extra.y = corners.power
    b.color = SIMD4(repeating: alpha)
    // The picture is fixed to the window, not to the layer.
    let o = plane.map(node.s.bounds), r = soft.pass.region
    b.place = b.rect
    b.uv = SIMD4(
      Float((o.minX - r.minX) / r.width), Float((o.minY - r.minY) / r.height), Float(o.width / r.width),
      Float(o.height / r.height))
    add(b, .image, plane, clips, visible, out, soft.pass.texture)
  }

  // MARK: Extent

  /// The pixels that a node can touch, with its shadow and everything below it.
  private static func extent(_ node: RenderNode, _ plane: Plane) -> CGRect {
    let s = node.s
    var box = CGRect.null
    func add(_ r: CGRect, _ p: Plane) { if !r.isNull { box = box.union(p.map(r).insetBy(dx: -1.5, dy: -1.5)) } }
    if node.ownBackground != nil || node.hasBorder || node.blur > 0 { add(s.bounds, plane) }
    switch node.content {
    case .none:
      if let b = s.contents as? BackingStore {
        add(node.placement(b.size, backing: b), plane)
      } else if let any = s.contents, let i = any as? CGImage {
        let k = max(0.01, s.contentsScale)
        add(node.placement(CGSize(width: CGFloat(i.width) * s.contentsRect.width / k, height: CGFloat(i.height) * s.contentsRect.height / k), backing: nil), plane)
      }
    case .shape(let r):
      if let b = r.state.path?.boundingBoxOfPath, !b.isNull {
        add(r.state.strokeColor == nil ? b : b.insetBy(dx: -r.reach, dy: -r.reach), plane)
      }
    case .snapshot(let old):
      let o = old.s.bounds.origin
      let move = CATransform3DMakeTranslation(s.bounds.minX - o.x, s.bounds.minY - o.y, 0)
      box = box.union(extent(old, Plane(move).then(plane)))
    default: add(s.bounds, plane)
    }
    let spread = s.spread
    for c in node.children {
      var t = c.s.local
      if let spread { t = CATransform3DConcat(t, spread) }
      box = box.union(extent(c, Plane(t).then(plane)))
      if let old = c.transition?.before { box = box.union(extent(old, Plane(old.s.local).then(plane))) }
      if let t = c.transition, t.type != .fade { box = box.insetBy(dx: -box.width, dy: -box.height) }
    }
    if s.masksToBounds { box = box.intersection(plane.map(s.bounds).insetBy(dx: -1, dy: -1)) }
    if node.hasShadow {
      let k = CGFloat(plane.magnitude), r = s.shadowRadius * 3 * k + 2
      var cast = box
      if let p = s.shadowPath { cast = plane.map(p.boundingBoxOfPath) }
      if !cast.isNull {
        let d = CGSize(width: s.shadowOffset.width, height: s.shadowOffset.height)
        let a = plane.map(s.bounds.origin), b = plane.map(CGPoint(x: s.bounds.minX + d.width, y: s.bounds.minY + d.height))
        box = box.union(cast.offsetBy(dx: b.x - a.x, dy: b.y - a.y).insetBy(dx: -r, dy: -r))
      }
    }
    return box
  }
}

extension CGRect {
  fileprivate func rounded() -> CGRect {
    CGRect(x: minX.rounded(), y: minY.rounded(), width: maxX.rounded() - minX.rounded(), height: maxY.rounded() - minY.rounded())
  }
}
