import CGNative
import Foundation

public enum CGPathFillRule: Int, Sendable { case winding, evenOdd }
public enum CGPathDrawingMode: Int32, Sendable { case fill, eoFill, stroke, fillStroke, eoFillStroke }
public enum CGLineCap: Int32, Sendable { case butt, round, square }
public enum CGLineJoin: Int32, Sendable { case miter, round, bevel }

public enum CGPathElementType: Int32, Sendable {
  case moveToPoint, addLineToPoint, addQuadCurveToPoint, addCurveToPoint, closeSubpath
}
public struct CGPathElement {
  public var type: CGPathElementType
  public var points: UnsafeMutablePointer<CGPoint>
  public init(type: CGPathElementType, points: UnsafeMutablePointer<CGPoint>) { self.type = type; self.points = points }
}
public typealias CGPathApplierFunction = (UnsafeMutableRawPointer?, UnsafePointer<CGPathElement>) -> Void

/// Verbs and points. Shared by paths and by a context's current path.
struct PathData: Hashable {
  typealias Verb = CGPathElementType
  var verbs = [UInt8]()
  var points = [CGPoint]()
  private(set) var start = CGPoint.zero
  private(set) var closed = false

  static func == (a: PathData, b: PathData) -> Bool { a.verbs == b.verbs && a.points == b.points }
  func hash(into h: inout Hasher) { h.combine(verbs); h.combine(points) }

  var isEmpty: Bool { verbs.isEmpty }
  var current: CGPoint { closed ? start : points.last ?? .zero }

  mutating func move(_ p: CGPoint) {
    if verbs.last == UInt8(SDVerbMove) { points[points.count - 1] = p } else {
      verbs.append(UInt8(SDVerbMove)); points.append(p)
    }
    start = p; closed = false
  }
  private mutating func resume(_ fallback: CGPoint) {
    if verbs.isEmpty { move(fallback) } else if closed { verbs.append(UInt8(SDVerbMove)); points.append(start); closed = false }
  }
  mutating func line(_ p: CGPoint) {
    resume(p); verbs.append(UInt8(SDVerbLine)); points.append(p)
  }
  mutating func quad(_ c: CGPoint, _ p: CGPoint) {
    resume(c); verbs.append(UInt8(SDVerbQuad)); points.append(c); points.append(p)
  }
  mutating func cubic(_ a: CGPoint, _ b: CGPoint, _ p: CGPoint) {
    resume(a); verbs.append(UInt8(SDVerbCubic)); points.append(a); points.append(b); points.append(p)
  }
  mutating func close() {
    guard !verbs.isEmpty, !closed else { return }
    verbs.append(UInt8(SDVerbClose)); closed = true
  }

  mutating func rect(_ r: CGRect, _ t: CGAffineTransform) {
    guard !r.isNull else { return }
    move(CGPoint(x: r.origin.x, y: r.origin.y).applying(t))
    line(CGPoint(x: r.origin.x + r.size.width, y: r.origin.y).applying(t))
    line(CGPoint(x: r.origin.x + r.size.width, y: r.origin.y + r.size.height).applying(t))
    line(CGPoint(x: r.origin.x, y: r.origin.y + r.size.height).applying(t))
    close()
  }

  static let kappa: CGFloat = 0.5522847498307936

  mutating func ellipse(_ r: CGRect, _ t: CGAffineTransform) {
    guard !r.isNull else { return }
    let (x, y, w, h) = (r.midX, r.midY, r.size.width / 2, r.size.height / 2)
    let k = Self.kappa
    func p(_ u: CGFloat, _ v: CGFloat) -> CGPoint { CGPoint(x: x + u * w, y: y + v * h).applying(t) }
    move(p(1, 0))
    cubic(p(1, k), p(k, 1), p(0, 1))
    cubic(p(-k, 1), p(-1, k), p(-1, 0))
    cubic(p(-1, -k), p(-k, -1), p(0, -1))
    cubic(p(k, -1), p(1, -k), p(1, 0))
    close()
  }

  mutating func roundedRect(_ box: CGRect, _ cw: CGFloat, _ ch: CGFloat, _ t: CGAffineTransform) {
    let r = box.standardized
    let rx = min(max(0, cw), r.width / 2), ry = min(max(0, ch), r.height / 2)
    guard rx > 0, ry > 0 else { return rect(r, t) }
    let (x0, y0, x1, y1) = (r.minX, r.minY, r.maxX, r.maxY)
    let (kx, ky) = (rx * (1 - Self.kappa), ry * (1 - Self.kappa))
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y).applying(t) }
    move(p(x1, (y0 + y1) / 2))
    line(p(x1, y1 - ry)); cubic(p(x1, y1 - ky), p(x1 - kx, y1), p(x1 - rx, y1))
    line(p(x0 + rx, y1)); cubic(p(x0 + kx, y1), p(x0, y1 - ky), p(x0, y1 - ry))
    line(p(x0, y0 + ry)); cubic(p(x0, y0 + ky), p(x0 + kx, y0), p(x0 + rx, y0))
    line(p(x1 - rx, y0)); cubic(p(x1 - kx, y0), p(x1, y0 + ky), p(x1, y0 + ry))
    close()
  }

  /// Angles grow from +x towards +y. `clockwise` means decreasing angles, as in Core Graphics.
  mutating func arc(_ c: CGPoint, _ r: CGFloat, _ from: CGFloat, _ to: CGFloat, _ clockwise: Bool, _ t: CGAffineTransform) {
    guard r.isFinite, from.isFinite, to.isFinite, r >= 0 else { return }
    var sweep = to - from
    let full = 2 * CGFloat.pi
    if clockwise { sweep = -sweep }
    if sweep < 0 { sweep = sweep.truncatingRemainder(dividingBy: full) + full }
    if sweep > full { sweep = full + sweep.truncatingRemainder(dividingBy: full) }
    relativeArc(c, r, from, clockwise ? -sweep : sweep, t)
  }
  mutating func relativeArc(_ c: CGPoint, _ r: CGFloat, _ from: CGFloat, _ delta: CGFloat, _ t: CGAffineTransform) {
    func at(_ a: CGFloat) -> (CGFloat, CGFloat) { (CGFloat(cos(Double(a))), CGFloat(sin(Double(a)))) }
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: c.x + r * x, y: c.y + r * y).applying(t) }
    var (x, y) = at(from)
    if verbs.isEmpty { move(p(x, y)) } else { line(p(x, y)) }
    guard delta != 0 else { return }
    let n = max(1, Int((abs(delta) / (.pi / 2) - 1e-9).rounded(.up)))
    let step = delta / CGFloat(n)
    let k = 4 / 3 * CGFloat(tan(Double(step) / 4))
    for i in 1...n {
      let (u, v) = at(from + step * CGFloat(i))
      cubic(p(x - k * y, y + k * x), p(u + k * v, v - k * u), p(u, v))
      (x, y) = (u, v)
    }
  }
  /// `here` is the current point in the caller's space.
  mutating func tangentArc(from here: CGPoint, _ a: CGPoint, _ b: CGPoint, _ r: CGFloat, _ t: CGAffineTransform) {
    let u = CGPoint(x: here.x - a.x, y: here.y - a.y), v = CGPoint(x: b.x - a.x, y: b.y - a.y)
    let lu = (u.x * u.x + u.y * u.y).squareRoot(), lv = (v.x * v.x + v.y * v.y).squareRoot()
    let cross = u.x * v.y - u.y * v.x
    guard lu > 0, lv > 0, r > 0, abs(cross) > 1e-9 * lu * lv else { return line(a.applying(t)) }
    let (ux, uy, vx, vy) = (u.x / lu, u.y / lu, v.x / lv, v.y / lv)
    let cosine = ux * vx + uy * vy
    let d = r * ((1 + cosine) / (1 - cosine)).squareRoot()  // r / tan(half angle)
    let p = CGPoint(x: a.x + ux * d, y: a.y + uy * d), q = CGPoint(x: a.x + vx * d, y: a.y + vy * d)
    // The normal to the first side, pointing into the corner.
    let side: CGFloat = cross > 0 ? 1 : -1
    let c = CGPoint(x: p.x - uy * r * side, y: p.y + ux * r * side)
    arc(
      c, r, CGFloat(atan2(Double(p.y - c.y), Double(p.x - c.x))), CGFloat(atan2(Double(q.y - c.y), Double(q.x - c.x))),
      cross > 0, t)
  }

  mutating func append(_ other: PathData, _ t: CGAffineTransform) {
    guard !other.isEmpty else { return }
    if other.verbs[0] == UInt8(SDVerbMove), verbs.last == UInt8(SDVerbMove) { verbs.removeLast(); points.removeLast() }
    verbs += other.verbs
    points += t.isIdentity ? other.points : other.points.map { $0.applying(t) }
    start = other.start.applying(t); closed = other.closed
  }
  func applying(_ t: CGAffineTransform) -> PathData {
    var p = PathData(); p.append(self, t); return p
  }

  func forEach(_ body: (UInt8, UnsafePointer<CGPoint>) -> Void) {
    points.withUnsafeBufferPointer { b in
      var origin = CGPoint.zero
      withUnsafePointer(to: &origin) { none in
        var i = 0
        for v in verbs {
          body(v, b.baseAddress.map { $0 + i } ?? none)
          i += v == UInt8(SDVerbClose) ? 0 : v == UInt8(SDVerbQuad) ? 2 : v == UInt8(SDVerbCubic) ? 3 : 1
        }
      }
    }
  }

  var controlBounds: CGRect {
    guard var lo = points.first else { return .null }
    var hi = lo
    for p in points { lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y) }
    return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
  }

  var tightBounds: CGRect {
    guard var lo = points.first else { return .null }
    var hi = lo, here = lo
    func add(_ p: CGPoint) { lo.x = min(lo.x, p.x); lo.y = min(lo.y, p.y); hi.x = max(hi.x, p.x); hi.y = max(hi.y, p.y) }
    forEach { v, p in
      switch Int(v) {
      case SDVerbMoveInt, SDVerbLineInt: add(p[0]); here = p[0]
      case SDVerbQuadInt:
        for axis in [\CGPoint.x, \CGPoint.y] {
          let (a, b, c) = (here[keyPath: axis], p[0][keyPath: axis], p[1][keyPath: axis])
          let t = (a - b) / (a - 2 * b + c)
          if t > 0, t < 1 { let s = 1 - t; add(CGPoint(
            x: s * s * here.x + 2 * s * t * p[0].x + t * t * p[1].x, y: s * s * here.y + 2 * s * t * p[0].y + t * t * p[1].y)) }
        }
        add(p[1]); here = p[1]
      case SDVerbCubicInt:
        for axis in [\CGPoint.x, \CGPoint.y] {
          let (p0, p1, p2, p3) = (here[keyPath: axis], p[0][keyPath: axis], p[1][keyPath: axis], p[2][keyPath: axis])
          let a = -p0 + 3 * p1 - 3 * p2 + p3, b = 2 * (p0 - 2 * p1 + p2), c = p1 - p0
          var roots = [CGFloat]()
          if abs(a) < 1e-12 { if b != 0 { roots = [-c / b] } } else {
            let q = b * b - 4 * a * c
            if q >= 0 { let s = q.squareRoot(); roots = [(-b + s) / (2 * a), (-b - s) / (2 * a)] }
          }
          for t in roots where t > 0 && t < 1 { add(Self.cubicAt(here, p[0], p[1], p[2], t)) }
        }
        add(p[2]); here = p[2]
      default: here = start
      }
    }
    return CGRect(x: lo.x, y: lo.y, width: hi.x - lo.x, height: hi.y - lo.y)
  }

  static func cubicAt(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint, _ t: CGFloat) -> CGPoint {
    let s = 1 - t
    let (i, j, k, l) = (s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t)
    return CGPoint(x: i * a.x + j * b.x + k * c.x + l * d.x, y: i * a.y + j * b.y + k * c.y + l * d.y)
  }

  struct Polyline { var points: [CGPoint]; var closed: Bool }

  /// Straight segments within `tolerance` of the curves.
  func flattened(tolerance: CGFloat) -> [Polyline] {
    var out = [Polyline]()
    var run = [CGPoint]()
    func flush(_ closed: Bool) { if !run.isEmpty { out.append(Polyline(points: run, closed: closed)) }; run = [] }
    forEach { v, p in
      switch Int(v) {
      case SDVerbMoveInt: flush(false); run = [p[0]]
      case SDVerbLineInt: run.append(p[0])
      case SDVerbQuadInt, SDVerbCubicInt:
        let a = run.last ?? p[0]
        let (b, c, d): (CGPoint, CGPoint, CGPoint)
        if Int(v) == SDVerbQuadInt {
          d = p[1]
          b = CGPoint(x: a.x + (p[0].x - a.x) * 2 / 3, y: a.y + (p[0].y - a.y) * 2 / 3)
          c = CGPoint(x: d.x + (p[0].x - d.x) * 2 / 3, y: d.y + (p[0].y - d.y) * 2 / 3)
        } else { (b, c, d) = (p[0], p[1], p[2]) }
        let m = max(abs(a.x - 2 * b.x + c.x), abs(a.y - 2 * b.y + c.y), abs(b.x - 2 * c.x + d.x), abs(b.y - 2 * c.y + d.y))
        let n = min(200, max(1, Int((m * 0.75 / max(tolerance, 1e-9)).squareRoot().rounded(.up))))
        for i in 1...n { run.append(i == n ? d : Self.cubicAt(a, b, c, d, CGFloat(i) / CGFloat(n))) }
      default: flush(true)
      }
    }
    flush(false)
    return out
  }

  func contains(_ p: CGPoint, evenOdd: Bool) -> Bool {
    let box = controlBounds
    guard !box.isNull, p.x >= box.minX, p.x <= box.maxX, p.y >= box.minY, p.y <= box.maxY else { return false }
    var winding = 0, crossings = 0
    for line in flattened(tolerance: max(box.width, box.height) * 1e-4) {
      var a = line.points[line.points.count - 1]
      for b in line.points {
        if (a.y <= p.y) != (b.y <= p.y) {
          let x = a.x + (p.y - a.y) / (b.y - a.y) * (b.x - a.x)
          if x > p.x { winding += b.y > a.y ? 1 : -1; crossings += 1 }
        }
        a = b
      }
    }
    return evenOdd ? crossings & 1 == 1 : winding != 0
  }

  func dashed(phase: CGFloat, lengths: [CGFloat], tolerance: CGFloat) -> PathData {
    let total = lengths.reduce(0, +) * (lengths.count & 1 == 1 ? 2 : 1)
    guard !lengths.isEmpty, total > 0, total.isFinite, lengths.allSatisfy({ $0 >= 0 }) else { return self }
    let pattern = lengths.count & 1 == 1 ? lengths + lengths : lengths
    var out = PathData()
    for line in flattened(tolerance: tolerance) {
      let points = line.closed ? line.points + [line.points[0]] : line.points
      var offset = phase.truncatingRemainder(dividingBy: total)
      if offset < 0 { offset += total }
      var index = 0
      while offset >= pattern[index], offset > 0 || pattern[index] == 0 {
        offset -= pattern[index]; index = (index + 1) % pattern.count
      }
      var left = pattern[index] - offset
      let startsOn = index & 1 == 0
      let first = out.verbs.count, firstPoint = out.points.count
      if startsOn { out.move(points[0]) }
      for (a, b) in zip(points, points.dropFirst()) {
        let length = CGFloat(hypot(Double(b.x - a.x), Double(b.y - a.y)))
        guard length > 0 else { continue }
        var at: CGFloat = 0
        while length - at > left {
          at += left
          let p = CGPoint(x: a.x + (b.x - a.x) * at / length, y: a.y + (b.y - a.y) * at / length)
          if index & 1 == 0 { out.line(p) }
          index = (index + 1) % pattern.count
          left = pattern[index]
          if index & 1 == 0 { out.move(p); if left == 0 { out.line(p) } }
        }
        left -= length - at
        if index & 1 == 0 { out.line(b) }
      }
      // A dash that runs through the seam of a closed subpath is one dash.
      if line.closed, startsOn, index & 1 == 0, out.verbs.count > first + 1 {
        let tail = out.verbs.lastIndex(of: UInt8(SDVerbMove)) ?? first
        if tail > first {
          let count = out.verbs.count - tail
          let moved = Array(out.points.suffix(count))
          var merged = PathData()
          merged.verbs = Array(out.verbs[..<first]); merged.points = Array(out.points[..<firstPoint])
          merged.move(moved[0])
          for p in moved.dropFirst() { merged.line(p) }
          merged.verbs += out.verbs[(first + 1)..<tail]
          merged.points += out.points[(firstPoint + 1)..<(out.points.count - count)]
          out = merged
        } else { out.close() }
      }
    }
    return out
  }

  func withNative<T>(_ body: (UnsafePointer<SDPath>) -> T) -> T {
    verbs.withUnsafeBufferPointer { v in
      points.withUnsafeBufferPointer { p in
        p.withMemoryRebound(to: (Double, Double).self) { q in
          var path = SDPath(
            verbs: v.baseAddress, points: UnsafeRawPointer(q.baseAddress)?.assumingMemoryBound(to: Double.self),
            count: Int32(v.count))
          return body(&path)
        }
      }
    }
  }

  func stroked(_ pen: SDPen, tolerance: CGFloat) -> PathData {
    var pen = pen
    let result = withNative { SDPathStroke($0, &pen, Double(tolerance)) }
    defer { SDPathFree(result) }
    var out = PathData()
    out.verbs = Array(UnsafeBufferPointer(start: result.verbs, count: Int(result.count)))
    out.points = (0..<Int(result.pointCount)).map { CGPoint(x: result.points[$0 * 2], y: result.points[$0 * 2 + 1]) }
    return out
  }

  func normalized(evenOdd: Bool, tolerance: CGFloat) -> PathData {
    guard !isEmpty else { return self }
    let result = withNative { SDPathNormalize($0, evenOdd ? 1 : 0, Double(tolerance)) }
    defer { SDPathFree(result) }
    var out = PathData()
    out.verbs = Array(UnsafeBufferPointer(start: result.verbs, count: Int(result.count)))
    out.points = (0..<Int(result.pointCount)).map { CGPoint(x: result.points[$0 * 2], y: result.points[$0 * 2 + 1]) }
    return out
  }
}

let SDVerbMoveInt = 0, SDVerbLineInt = 1, SDVerbQuadInt = 2, SDVerbCubicInt = 3

public class CGPath: Hashable, @unchecked Sendable {
  var content: PathData
  init(content: PathData) { self.content = content }

  public convenience init(rect: CGRect, transform: UnsafePointer<CGAffineTransform>?) {
    self.init(content: PathData()); content.rect(rect.standardized, transform?.pointee ?? .identity)
  }
  public convenience init(ellipseIn rect: CGRect, transform: UnsafePointer<CGAffineTransform>?) {
    self.init(content: PathData()); content.ellipse(rect, transform?.pointee ?? .identity)
  }
  public convenience init(
    roundedRect rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: UnsafePointer<CGAffineTransform>?
  ) {
    self.init(content: PathData())
    content.roundedRect(rect, cornerWidth, cornerHeight, transform?.pointee ?? .identity)
  }

  public static func == (a: CGPath, b: CGPath) -> Bool { a === b || a.content == b.content }
  public func hash(into hasher: inout Hasher) { hasher.combine(content) }

  public var isEmpty: Bool { content.isEmpty }
  public var currentPoint: CGPoint { content.current }
  /// Includes control points.
  public var boundingBox: CGRect { content.controlBounds }
  public var boundingBoxOfPath: CGRect { content.tightBounds }

  public func copy() -> CGPath? { CGPath(content: content) }
  public func mutableCopy() -> CGMutablePath? { CGMutablePath(content: content) }
  public func copy(using transform: UnsafePointer<CGAffineTransform>?) -> CGPath? {
    CGPath(content: content.applying(transform?.pointee ?? .identity))
  }
  public func mutableCopy(using transform: UnsafePointer<CGAffineTransform>?) -> CGMutablePath? {
    CGMutablePath(content: content.applying(transform?.pointee ?? .identity))
  }
  public func copy(
    strokingWithWidth lineWidth: CGFloat, lineCap: CGLineCap, lineJoin: CGLineJoin, miterLimit: CGFloat,
    transform: CGAffineTransform = .identity
  ) -> CGPath {
    let pen = SDPen(width: Double(lineWidth), miter: Double(miterLimit), cap: lineCap.rawValue, join: lineJoin.rawValue)
    let box = content.controlBounds
    let size = box.isNull ? 1 : max(box.width, box.height, lineWidth)
    return CGPath(content: content.stroked(pen, tolerance: max(size * 1e-4, 1e-6)).applying(transform))
  }
  public func copy(
    dashingWithPhase phase: CGFloat, lengths: [CGFloat], transform: CGAffineTransform = .identity
  ) -> CGPath {
    let box = content.controlBounds
    let size = box.isNull ? 1 : max(box.width, box.height)
    return CGPath(content: content.dashed(phase: phase, lengths: lengths, tolerance: size * 1e-4).applying(transform))
  }
  public func normalized(using rule: CGPathFillRule = .winding) -> CGPath {
    let box = content.controlBounds
    let size = box.isNull ? 1 : max(box.width, box.height)
    return CGPath(content: content.normalized(evenOdd: rule == .evenOdd, tolerance: max(size * 1e-4, 1e-6)))
  }

  public func contains(
    _ point: CGPoint, using rule: CGPathFillRule = .winding, transform: CGAffineTransform = .identity
  ) -> Bool {
    let p = transform.isIdentity ? point : point.applying(transform)
    return content.contains(p, evenOdd: rule == .evenOdd)
  }

  public func applyWithBlock(_ block: (UnsafePointer<CGPathElement>) -> Void) {
    content.forEach { v, p in
      var e = CGPathElement(type: CGPathElementType(rawValue: Int32(v))!, points: UnsafeMutablePointer(mutating: p))
      block(&e)
    }
  }
  public func apply(info: UnsafeMutableRawPointer?, function: CGPathApplierFunction) {
    applyWithBlock { function(info, $0) }
  }
  public func isRect(_ rect: UnsafeMutablePointer<CGRect>?) -> Bool {
    guard content.verbs == [0, 1, 1, 1, 4] else { return false }
    let p = content.points
    let ok = (p[0].y == p[1].y && p[1].x == p[2].x && p[2].y == p[3].y && p[3].x == p[0].x)
      || (p[0].x == p[1].x && p[1].y == p[2].y && p[2].x == p[3].x && p[3].y == p[0].y)
    if ok { rect?.pointee = content.controlBounds }
    return ok
  }
}

public final class CGMutablePath: CGPath, @unchecked Sendable {
  public init() { super.init(content: PathData()) }
  override init(content: PathData) { super.init(content: content) }

  public func move(to point: CGPoint, transform: CGAffineTransform = .identity) { content.move(point.applying(transform)) }
  public func addLine(to point: CGPoint, transform: CGAffineTransform = .identity) { content.line(point.applying(transform)) }
  public func addLines(between points: [CGPoint], transform: CGAffineTransform = .identity) {
    guard let first = points.first else { return }
    content.move(first.applying(transform))
    for p in points.dropFirst() { content.line(p.applying(transform)) }
  }
  public func addQuadCurve(to end: CGPoint, control: CGPoint, transform: CGAffineTransform = .identity) {
    content.quad(control.applying(transform), end.applying(transform))
  }
  public func addCurve(to end: CGPoint, control1: CGPoint, control2: CGPoint, transform: CGAffineTransform = .identity) {
    content.cubic(control1.applying(transform), control2.applying(transform), end.applying(transform))
  }
  public func closeSubpath() { content.close() }
  public func addRect(_ rect: CGRect, transform: CGAffineTransform = .identity) { content.rect(rect, transform) }
  public func addRects(_ rects: [CGRect], transform: CGAffineTransform = .identity) {
    for r in rects { content.rect(r, transform) }
  }
  public func addEllipse(in rect: CGRect, transform: CGAffineTransform = .identity) { content.ellipse(rect, transform) }
  public func addRoundedRect(
    in rect: CGRect, cornerWidth: CGFloat, cornerHeight: CGFloat, transform: CGAffineTransform = .identity
  ) { content.roundedRect(rect, cornerWidth, cornerHeight, transform) }
  public func addArc(
    center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool,
    transform: CGAffineTransform = .identity
  ) { content.arc(center, radius, startAngle, endAngle, clockwise, transform) }
  public func addRelativeArc(
    center: CGPoint, radius: CGFloat, startAngle: CGFloat, delta: CGFloat, transform: CGAffineTransform = .identity
  ) { content.relativeArc(center, radius, startAngle, delta, transform) }
  public func addArc(
    tangent1End: CGPoint, tangent2End: CGPoint, radius: CGFloat, transform: CGAffineTransform = .identity
  ) {
    content.tangentArc(from: content.current.applying(transform.inverted()), tangent1End, tangent2End, radius, transform)
  }
  public func addPath(_ path: CGPath, transform: CGAffineTransform = .identity) { content.append(path.content, transform) }
}

extension CGPath {
  /// Verbs are CGPathElementType raw values, points x, y pairs. Not in Apple's API: for glyph outlines.
  public convenience init(
    verbs: UnsafeBufferPointer<UInt8>, points: UnsafeBufferPointer<Double>, dx: CGFloat = 0, dy: CGFloat = 0
  ) {
    var p = PathData()
    p.verbs = Array(verbs)
    p.points = (0..<points.count / 2).map { CGPoint(x: CGFloat(points[$0 * 2]) + dx, y: CGFloat(points[$0 * 2 + 1]) + dy) }
    self.init(content: p)
  }
}
