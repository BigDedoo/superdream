import Foundation

/// Draws render trees through CGContext. It serves `render(in:)` and snapshots, and is the
/// reference to compare the GPU compositor against. Perspective is reduced to its affine part.
final class SoftwareRenderer {
  private let c: CGContext
  /// Linear part of the context's base CTM when painting began, so shadow offsets and blurs work
  /// identically whether `c` has a flipped/scaled base CTM (UIKit / renderTreeToImage) or identity.
  private let rootLinear: CGAffineTransform
  init(_ context: CGContext) {
    c = context
    let m = context.ctm
    rootLinear = CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: 0, ty: 0)
  }

  /// With `atOrigin` the node's own position and transform are left out, as `CALayer.render(in:)` does.
  func paint(_ node: RenderNode, atOrigin: Bool = false, spread: CATransform3D? = nil, strength: CGFloat = 1) {
    if let t = node.transition, !atOrigin { return cross(node, t, spread) }
    let alpha = CGFloat(max(0, min(1, node.s.opacity))) * strength
    guard alpha > 0.001 || atOrigin else { return }
    c.saveGState()
    defer { c.restoreGState() }
    if !atOrigin {
      let t = spread.map { CATransform3DConcat(node.s.local, $0) } ?? node.s.local
      c.concatenate(Plane(t).affine)
    }
    let layered = alpha < 0.999 && node.weight > 1
    if let mask = node.mask {
      masked(node, mask, alpha)
    } else if layered {
      c.setAlpha(alpha)
      c.beginTransparencyLayer(auxiliaryInfo: nil)
      c.setAlpha(1)
      fill(node, 1)
      c.endTransparencyLayer()
    } else {
      fill(node, atOrigin ? max(alpha, 0.001) : alpha)
    }
  }

  private func cross(_ node: RenderNode, _ t: RenderNode.Transition, _ spread: CATransform3D?) {
    let new = RenderNode(node.s)
    (new.content, new.children, new.mask, new.blur) = (node.content, node.children, node.mask, node.blur)
    let p = CGFloat(t.progress)
    let size = node.s.bounds.size
    var way = CGSize.zero
    if t.type != .fade {
      switch t.subtype {
      case .fromRight: way.width = size.width
      case .fromTop: way.height = size.height
      case .fromBottom: way.height = -size.height
      default: way.width = -size.width
      }
    }
    func draw(_ n: RenderNode?, _ k: CGFloat, _ a: CGFloat) {
      guard let n else { return }
      c.saveGState()
      c.translateBy(x: way.width * k, y: way.height * k)
      paint(n, spread: spread, strength: a)
      c.restoreGState()
    }
    let fades = t.type == .push || t.type == .fade
    if t.type == .reveal { draw(new, 0, 1) }
    draw(t.before, t.type == .moveIn ? 0 : -p, fades ? 1 - p : 1)
    if t.type != .reveal { draw(new, 1 - p, fades ? p : 1) }
  }

  /// Draws the content and its mask into bitmaps of the context's device size and multiplies them.
  private func masked(_ node: RenderNode, _ mask: RenderNode, _ alpha: CGFloat) {
    if case .shape(let r) = mask.content, mask.s.opacity == 1, mask.children.isEmpty, mask.s.contents == nil,
      mask.ownBackground == nil, r.state.strokeColor == nil, (r.state.fillColor?.sRGBA.w ?? 0) == 1, let path = r.state.path
    {
      // The usual case. A plain clip is exact.
      c.saveGState()
      let m = Plane(mask.s.local).affine
      c.concatenate(m)
      c.addPath(path)
      c.clip(using: r.state.fillRule == .evenOdd ? .evenOdd : .winding)
      c.concatenate(m.inverted())
      c.setAlpha(alpha)
      c.beginTransparencyLayer(auxiliaryInfo: nil)
      c.setAlpha(1)
      fill(node, 1)
      c.endTransparencyLayer()
      c.restoreGState()
      return
    }
    let w = c.width, h = c.height
    guard let a = makeBitmapContext(w, h), let b = makeBitmapContext(w, h) else { return fill(node, alpha) }
    a.concatenate(c.ctm)
    a.setBaseCTM(a.ctm)
    b.concatenate(c.ctm)
    b.setBaseCTM(b.ctm)
    SoftwareRenderer(a).fill(node, 1)
    SoftwareRenderer(b).paint(mask)
    guard let p = a.data?.assumingMemoryBound(to: UInt8.self), let q = b.data?.assumingMemoryBound(to: UInt8.self)
    else { return }
    let aStride = a.bytesPerRow, bStride = b.bytesPerRow
    withExtendedLifetime((a, b)) {
      for y in 0..<h {
        let u = p + y * aStride, v = q + y * bStride
        for x in 0..<w {
          let m = Int(v[x * 4 + 3])
          for k in 0..<4 { u[x * 4 + k] = UInt8((Int(u[x * 4 + k]) * m + 127) / 255) }
        }
      }
    }
    guard let image = a.makeImage() else { return }
    c.saveGState()
    c.concatenate(c.ctm.inverted())
    c.setAlpha(alpha)
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    c.restoreGState()
  }

  private func outline(_ s: LayerState, inset: CGFloat = 0) -> CGPath {
    let b = s.bounds.insetBy(dx: inset, dy: inset)
    let corners = Corners(s, in: s.bounds.size)
    if corners.square || b.isEmpty { return CGPath(rect: b, transform: nil) }
    let r = corners.radii.max() > 0 ? corners.radii : .zero
    let power = CGFloat(corners.power), i = Float(inset)
    let p = CGMutablePath()
    // Each corner follows the same superellipse as the compositor's shader.
    func corner(_ at: CGPoint, _ dx: CGFloat, _ dy: CGFloat, _ radius: Float, _ reversed: Bool) {
      let k = CGFloat(max(0, radius - i))
      if k <= 0 { return p.isEmpty ? p.move(to: at) : p.addLine(to: at) }
      let c = CGPoint(x: at.x + dx * k, y: at.y + dy * k)
      for n in 0...16 {
        let t = Double(reversed ? 16 - n : n) / 16 * .pi / 2
        let x = CGFloat(pow(max(0, cos(t)), 2 / Double(power))), y = CGFloat(pow(max(0, sin(t)), 2 / Double(power)))
        let q = CGPoint(x: c.x - dx * k * x, y: c.y - dy * k * y)
        if p.isEmpty { p.move(to: q) } else { p.addLine(to: q) }
      }
    }
    corner(CGPoint(x: b.minX, y: b.minY), 1, 1, r.x, false)
    corner(CGPoint(x: b.maxX, y: b.minY), -1, 1, r.y, true)
    corner(CGPoint(x: b.maxX, y: b.maxY), -1, -1, r.w, false)
    corner(CGPoint(x: b.minX, y: b.maxY), 1, -1, r.z, true)
    p.closeSubpath()
    return p
  }

  private func image(_ i: CGImage, in r: CGRect, _ alpha: CGFloat, nearest: Bool) {
    c.saveGState()
    c.translateBy(x: r.minX, y: r.maxY)
    c.scaleBy(x: 1, y: -1)
    c.setAlpha(alpha)
    c.interpolationQuality = nearest ? .none : .default
    c.draw(i, in: CGRect(origin: .zero, size: r.size))
    c.restoreGState()
  }

  private func fill(_ node: RenderNode, _ alpha: CGFloat) {
    let s = node.s
    c.setAlpha(1)
    let shadowed = node.hasShadow
    if shadowed, let color = s.shadowColor, s.shadowPath != nil || (node.ownBackground?.alpha ?? 0) > 0 {
      // Draw the silhouette far away in base space, so that only its shadow lands here.
      c.saveGState()
      let far: CGFloat = 20000
      let m = c.ctm
      let rel = CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: 0, ty: 0).concatenating(rootLinear.inverted())
      let k = (rel.a * rel.d - rel.b * rel.c).magnitude.squareRoot()
      let d = s.shadowOffset.applying(rel)
      let strength = alpha * CGFloat(s.shadowOpacity) * color.alpha
      c.setShadow(offset: CGSize(width: d.width + far, height: d.height), blur: s.shadowRadius * 2 * k, color: color.copy(alpha: strength))
      let shift = CGPoint(x: -far, y: 0).applying(rootLinear)
      c.concatenate(m.inverted())
      c.translateBy(x: shift.x, y: shift.y)
      c.concatenate(m)
      c.setFillColor(.black)
      c.addPath(s.shadowPath ?? outline(s))
      c.fillPath()
      c.restoreGState()
    }
    let silhouette = shadowed && s.shadowPath == nil && (node.ownBackground?.alpha ?? 0) == 0
    if silhouette, let color = s.shadowColor {
      let m = c.ctm
      let rel = CGAffineTransform(a: m.a, b: m.b, c: m.c, d: m.d, tx: 0, ty: 0).concatenating(rootLinear.inverted())
      let k = (rel.a * rel.d - rel.b * rel.c).magnitude.squareRoot()
      let d = s.shadowOffset.applying(rel)
      c.saveGState()
      c.setShadow(offset: d, blur: s.shadowRadius * 2 * k, color: color.copy(alpha: CGFloat(s.shadowOpacity) * color.alpha))
      c.setAlpha(alpha)
      c.beginTransparencyLayer(auxiliaryInfo: nil)
    }
    let a = silhouette ? 1 : alpha

    c.saveGState()
    if let color = node.ownBackground {
      c.setFillColor(color.copy(alpha: color.alpha * a) ?? color)
      c.addPath(outline(s))
      c.fillPath()
    }
    if s.masksToBounds {
      c.addPath(outline(s))
      c.clip()
    }
    switch node.content {
    case .none:
      if let b = s.contents as? BackingStore {
        if let i = b.image { image(i, in: node.placement(b.size, backing: b), a, nearest: false) }
      } else if let any = s.contents, var i = any as? CGImage {
        let r = s.contentsRect
        if r != CGRect(x: 0, y: 0, width: 1, height: 1) {
          let w = CGFloat(i.width), h = CGFloat(i.height)
          i = i.cropping(to: CGRect(x: r.minX * w, y: r.minY * h, width: r.width * w, height: r.height * h)) ?? i
        }
        let k = max(0.01, s.contentsScale)
        let size = CGSize(width: CGFloat(i.width) / k, height: CGFloat(i.height) / k)
        image(i, in: node.placement(size, backing: nil), a, nearest: s.magnificationFilter == .nearest)
      }
    case .metal(let f):
      if let i = CGImage._read(f.texture, f.texture.width, f.texture.height) { image(i, in: s.bounds, a, nearest: false) }
    case .gradient(let g): gradient(g, s, a)
    case .shape(let r):
      let st = r.state
      c.setAlpha(a)
      if let color = st.fillColor, let p = st.path {
        c.setFillColor(color)
        c.addPath(p)
        c.fillPath(using: st.fillRule == .evenOdd ? .evenOdd : .winding)
      }
      if let color = st.strokeColor, st.lineWidth > 0, let p = r.outline {
        c.saveGState()
        c.setStrokeColor(color)
        r.paintStroke(c, p)
        c.restoreGState()
      }
      c.setAlpha(1)
    case .snapshot(let old):
      c.saveGState()
      c.translateBy(x: s.bounds.minX - old.s.bounds.minX, y: s.bounds.minY - old.s.bounds.minY)
      fill(old, a)
      c.restoreGState()
    }
    let spread = s.spread
    for child in node.children { paint(child, spread: spread, strength: a) }
    c.restoreGState()
    if node.hasBorder, let color = s.borderColor {
      c.saveGState()
      c.setFillColor(color.copy(alpha: color.alpha * a) ?? color)
      c.addPath(outline(s))
      if min(s.bounds.width, s.bounds.height) > s.borderWidth * 2 { c.addPath(outline(s, inset: s.borderWidth)) }
      c.fillPath(using: .evenOdd)
      c.restoreGState()
    }
    if silhouette {
      c.endTransparencyLayer()
      c.restoreGState()
    }
  }

  private func gradient(_ g: GradientState, _ s: LayerState, _ alpha: CGFloat) {
    let stops = g.stops, b = s.bounds
    guard !b.isEmpty,
      let made = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: g.colors, locations: stops.map { CGFloat($0.1) })
    else { return }
    c.saveGState()
    c.setAlpha(alpha)
    c.addPath(outline(s))
    c.clip()
    func at(_ p: CGPoint) -> CGPoint { CGPoint(x: b.minX + p.x * b.width, y: b.minY + p.y * b.height) }
    let p = at(g.startPoint), q = at(g.endPoint)
    let ends: CGGradientDrawingOptions = [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    if g.type == .radial {
      let rx = abs(q.x - p.x), ry = abs(q.y - p.y)
      if rx > 0, ry > 0 {
        c.translateBy(x: p.x, y: p.y)
        c.scaleBy(x: rx, y: ry)
        c.drawRadialGradient(made, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: 1, options: ends)
      }
    } else {
      c.drawLinearGradient(made, start: p, end: q, options: ends)
    }
    c.restoreGState()
  }
}

/// Draws a layer tree on the CPU, with the animated values of this moment. A debugging aid that
/// needs no GPU, apart from layers whose content is a Metal texture.
public func renderTreeToImage(_ layer: CALayer) -> CGImage { renderTreeToImage(layer, scale: max(1, layer.contentsScale)) }
public func renderTreeToImage(_ layer: CALayer, scale: CGFloat) -> CGImage {
  layer.layoutIfNeeded()
  let w = max(1, Int((layer.bounds.width * scale).rounded())), h = max(1, Int((layer.bounds.height * scale).rounded()))
  let c = makeBitmapContext(w, h)!
  c.translateBy(x: 0, y: CGFloat(h))
  c.scaleBy(x: scale, y: -scale)
  c.setBaseCTM(c.ctm)
  c.translateBy(x: -layer.bounds.minX, y: -layer.bounds.minY)
  if let n = layer._node(at: CACurrentMediaTime(), root: true) { SoftwareRenderer(c).paint(n, atOrigin: true) }
  return c.makeImage()!
}
