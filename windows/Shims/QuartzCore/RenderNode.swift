import Foundation

struct ShapeState {
  var path: CGPath?
  var fillColor: CGColor? = .black
  var fillRule = CAShapeLayerFillRule.nonZero
  var strokeColor: CGColor?
  var strokeStart: CGFloat = 0
  var strokeEnd: CGFloat = 1
  var lineWidth: CGFloat = 1
  var miterLimit: CGFloat = 10
  var lineCap = CAShapeLayerLineCap.butt
  var lineJoin = CAShapeLayerLineJoin.miter
  var lineDashPhase: CGFloat = 0
  var lineDashPattern: [CGFloat]?
}
struct GradientState {
  var colors = [CGColor]()
  var locations: [CGFloat]?
  var startPoint = CGPoint(x: 0.5, y: 0)
  var endPoint = CGPoint(x: 0.5, y: 1)
  var type = CAGradientLayerType.axial
}

/// One layer as one frame shows it. A tree of these is complete in itself, so an old one can
/// still be drawn while a transition runs.
final class RenderNode {
  enum Content {
    case none
    case shape(ShapeRaster)
    case gradient(GradientState)
    case metal(MetalFrame)
    case snapshot(RenderNode)
  }
  struct Transition {
    var before: RenderNode?
    var type: CATransitionType
    var subtype: CATransitionSubtype
    var progress: Double
  }
  var s: LayerState
  var content = Content.none
  var children = [RenderNode]()
  var mask: RenderNode?
  var transition: Transition?
  var blur: CGFloat = 0
  /// An animation runs on this layer, so its bitmap must not jump between whole pixels.
  var moving = false

  init(_ s: LayerState) { self.s = s }

  /// Without the transitions of the past, which would otherwise chain up when they interrupt each other.
  func trimmed() -> RenderNode {
    guard transition != nil || children.contains(where: { $0.deepTransition }) else { return self }
    let n = RenderNode(s)
    (n.content, n.mask, n.blur) = (content, mask, blur)
    n.children = children.map { $0.trimmed() }
    return n
  }
  private var deepTransition: Bool { transition != nil || children.contains { $0.deepTransition } }

  var ownBackground: CGColor? {
    guard let c = s.backgroundColor, c.sRGBA.w > 0 else { return nil }
    return c
  }
  var hasShadow: Bool { s.shadowOpacity > 0 && (s.shadowColor?.sRGBA.w ?? 0) > 0 }
  var hasBorder: Bool { s.borderWidth > 0 && (s.borderColor?.sRGBA.w ?? 0) > 0 }
  var hasContent: Bool {
    if case .none = content { return s.contents != nil }
    return true
  }
  /// How many separately blended things the node draws. Group opacity needs its own pass above one.
  var weight: Int {
    var n = (ownBackground != nil ? 1 : 0) + (hasContent ? 1 : 0) + (hasBorder ? 1 : 0) + (hasShadow ? 1 : 0)
    if case .shape(let r) = content, r.state.fillColor != nil, r.state.strokeColor != nil { n += 1 }
    if case .snapshot = content { n += 2 }
    for c in children {
      n += max(c.weight, c.children.isEmpty ? 0 : 1)
      if n > 1 { break }
    }
    return n
  }

  /// Where the contents go, and which part of them, for the layer's gravity.
  func placement(_ size: CGSize, backing: BackingStore?) -> CGRect {
    let b = s.bounds
    if let backing, backing.size == b.size {
      return CGRect(
        x: b.minX, y: b.minY, width: CGFloat(backing.width) / backing.scale, height: CGFloat(backing.height) / backing.scale)
    }
    var w = size.width, h = size.height
    guard w > 0, h > 0 else { return .null }
    switch s.contentsGravity {
    case .resize: return b
    case .resizeAspect, .resizeAspectFill:
      let x = b.width / w, y = b.height / h
      let k = s.contentsGravity == .resizeAspect ? min(x, y) : max(x, y)
      w *= k
      h *= k
      return CGRect(x: b.midX - w / 2, y: b.midY - h / 2, width: w, height: h)
    default: break
    }
    var x = b.midX - w / 2, y = b.midY - h / 2
    // UIKit's layers count y downwards, where Core Animation's "top" is the larger y.
    // These names follow what UIView's content modes ask for: top means the visual top.
    switch s.contentsGravity {
    case .left, .topLeft, .bottomLeft: x = b.minX
    case .right, .topRight, .bottomRight: x = b.maxX - w
    default: break
    }
    switch s.contentsGravity {
    case .top, .topLeft, .topRight: y = b.minY
    case .bottom, .bottomLeft, .bottomRight: y = b.maxY - h
    default: break
    }
    return CGRect(x: x, y: y, width: w, height: h)
  }
}

extension GradientState {
  /// Straight colours with their places, sorted as Core Animation expects them.
  var stops: [(SIMD4<Float>, Float)] {
    let n = colors.count
    return colors.enumerated().map { i, c in
      let at = locations.flatMap { i < $0.count ? $0[i] : nil } ?? (n > 1 ? CGFloat(i) / CGFloat(n - 1) : 0)
      return (c.sRGBA, Float(at))
    }
  }
}

/// A shape's geometry with the coverage bitmaps made from it. A new one is made when the geometry changes.
final class ShapeRaster {
  var state: ShapeState
  var fill: AnyObject?, stroke: AnyObject?
  var scale: CGFloat = 0
  var lastScale: CGFloat = 0
  /// In layer coordinates, snapped outwards to whole pixels of the raster.
  var fillBox = CGRect.null, strokeBox = CGRect.null
  /// Set when only the visible part of a very large shape was kept.
  var clip: CGRect?
  var whole = CGRect.null
  init(_ state: ShapeState) { self.state = state }

  var outline: CGPath? {
    guard let path = state.path else { return nil }
    guard state.strokeStart > 0 || state.strokeEnd < 1 else { return path }
    return path._trimmed(from: max(0, state.strokeStart), to: min(1, state.strokeEnd))
  }
  /// How far ink can reach from the path.
  var reach: CGFloat {
    let half = state.lineWidth / 2
    return state.lineJoin == .miter ? half * min(state.miterLimit, 4) : half * 1.5
  }
  func paintStroke(_ c: CGContext, _ path: CGPath) {
    c.addPath(path)
    c.setLineWidth(state.lineWidth)
    c.setLineCap(state.lineCap == .round ? .round : state.lineCap == .square ? .square : .butt)
    c.setLineJoin(state.lineJoin == .round ? .round : state.lineJoin == .bevel ? .bevel : .miter)
    c.setMiterLimit(state.miterLimit)
    if let d = state.lineDashPattern, !d.isEmpty, d.contains(where: { $0 > 0 }) {
      c.setLineDash(phase: state.lineDashPhase, lengths: d)
    }
    c.strokePath()
  }
}

extension CGPath {
  /// The part between two fractions of the whole length.
  func _trimmed(from a: CGFloat, to b: CGFloat) -> CGPath? {
    guard b > a else { return nil }
    let pieces = _legs(), starts = _legStarts()
    func length(_ p: [CGPoint]) -> Double {
      zip(p, p.dropFirst()).reduce(0) { $0 + hypot(Double($1.1.x - $1.0.x), Double($1.1.y - $1.0.y)) }
    }
    let sizes = pieces.map(length), total = sizes.reduce(0, +)
    guard total > 0 else { return nil }
    let lo = Double(a) * total, hi = Double(b) * total
    let out = CGMutablePath()
    var run = 0.0, open = false
    for (i, leg) in pieces.enumerated() {
      if starts.contains(i) { open = false }
      for (p, q) in zip(leg, leg.dropFirst()) {
        let d = hypot(Double(q.x - p.x), Double(q.y - p.y))
        defer { run += d }
        guard d > 0, run + d > lo, run < hi else { open = open && run + d <= lo ? false : open; continue }
        let u = CGFloat(max(0, (lo - run) / d)), v = CGFloat(min(1, (hi - run) / d))
        let from = CGPoint(x: p.x + (q.x - p.x) * u, y: p.y + (q.y - p.y) * u)
        if !open { out.move(to: from) }
        open = true
        out.addLine(to: CGPoint(x: p.x + (q.x - p.x) * v, y: p.y + (q.y - p.y) * v))
      }
    }
    return out
  }
  /// Indices of the legs that begin a new subpath.
  private func _legStarts() -> Set<Int> {
    var out = Set<Int>(), n = 0, at = CGPoint.zero, start = CGPoint.zero
    for e in _pieces {
      switch e.type {
      case .moveToPoint:
        out.insert(n)
        at = e.points[0]
        start = at
      case .closeSubpath:
        if at != start { n += 1 }
        at = start
      default:
        n += 1
        at = e.points.last!
      }
    }
    return out
  }
}
