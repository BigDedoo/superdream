import Foundation

open class UIBezierPath: NSObject {
  private var made = CGMutablePath()
  public var lineWidth: CGFloat = 1
  public var lineCapStyle = CGLineCap.butt
  public var lineJoinStyle = CGLineJoin.miter
  public var miterLimit: CGFloat = 10
  public var flatness: CGFloat = 0.6
  public var usesEvenOddFillRule = false
  private var dash = (phase: CGFloat(0), lengths: [CGFloat]())

  public override init() { super.init() }
  public convenience init(cgPath: CGPath) {
    self.init()
    made = cgPath.mutableCopy() ?? CGMutablePath()
  }
  public convenience init(rect: CGRect) {
    self.init()
    made.addRect(rect)
  }
  public convenience init(ovalIn rect: CGRect) {
    self.init()
    made.addEllipse(in: rect)
  }
  public convenience init(roundedRect rect: CGRect, cornerRadius r: CGFloat) {
    self.init()
    let k = min(max(0, r), min(rect.width, rect.height) / 2)
    made.addRoundedRect(in: rect, cornerWidth: k, cornerHeight: k)
  }
  public convenience init(roundedRect rect: CGRect, byRoundingCorners corners: UIRectCorner, cornerRadii: CGSize) {
    self.init()
    let w = min(cornerRadii.width, rect.width / 2), h = min(cornerRadii.height, rect.height / 2), k: CGFloat = 0.5522847
    func has(_ c: UIRectCorner) -> Bool { corners.contains(c) }
    let (x0, y0, x1, y1) = (rect.minX, rect.minY, rect.maxX, rect.maxY)
    made.move(to: CGPoint(x: x0 + (has(.topLeft) ? w : 0), y: y0))
    made.addLine(to: CGPoint(x: x1 - (has(.topRight) ? w : 0), y: y0))
    func curve(_ on: Bool, _ c: CGPoint, _ from: CGPoint, _ to: CGPoint) {
      guard on else { return }
      made.addCurve(
        to: to, control1: CGPoint(x: from.x + (c.x - from.x) * k, y: from.y + (c.y - from.y) * k),
        control2: CGPoint(x: to.x + (c.x - to.x) * k, y: to.y + (c.y - to.y) * k))
    }
    curve(has(.topRight), CGPoint(x: x1, y: y0), CGPoint(x: x1 - w, y: y0), CGPoint(x: x1, y: y0 + h))
    made.addLine(to: CGPoint(x: x1, y: y1 - (has(.bottomRight) ? h : 0)))
    curve(has(.bottomRight), CGPoint(x: x1, y: y1), CGPoint(x: x1, y: y1 - h), CGPoint(x: x1 - w, y: y1))
    made.addLine(to: CGPoint(x: x0 + (has(.bottomLeft) ? w : 0), y: y1))
    curve(has(.bottomLeft), CGPoint(x: x0, y: y1), CGPoint(x: x0 + w, y: y1), CGPoint(x: x0, y: y1 - h))
    made.addLine(to: CGPoint(x: x0, y: y0 + (has(.topLeft) ? h : 0)))
    curve(has(.topLeft), CGPoint(x: x0, y: y0), CGPoint(x: x0, y: y0 + h), CGPoint(x: x0 + w, y: y0))
    made.closeSubpath()
  }
  /// UIKit measures angles in its own flipped space, so "clockwise" here is clockwise on screen.
  public convenience init(arcCenter center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {
    self.init()
    addArc(withCenter: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: clockwise)
  }
  public required init?(coder: NSCoder) { super.init() }

  public var cgPath: CGPath {
    get { made.copy() ?? made }
    set { made = newValue.mutableCopy() ?? CGMutablePath() }
  }
  public var isEmpty: Bool { made.isEmpty }
  public var bounds: CGRect { made.boundingBoxOfPath }
  public var currentPoint: CGPoint { made.currentPoint }
  public func move(to p: CGPoint) { made.move(to: p) }
  public func addLine(to p: CGPoint) { made.addLine(to: p) }
  public func addCurve(to end: CGPoint, controlPoint1: CGPoint, controlPoint2: CGPoint) {
    made.addCurve(to: end, control1: controlPoint1, control2: controlPoint2)
  }
  public func addQuadCurve(to end: CGPoint, controlPoint: CGPoint) { made.addQuadCurve(to: end, control: controlPoint) }
  public func addArc(withCenter center: CGPoint, radius: CGFloat, startAngle: CGFloat, endAngle: CGFloat, clockwise: Bool) {
    // Core Graphics names the directions for a y-up space.
    made.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: !clockwise)
  }
  public func close() { made.closeSubpath() }
  public func removeAllPoints() { made = CGMutablePath() }
  public func append(_ path: UIBezierPath) { made.addPath(path.made) }
  public func apply(_ t: CGAffineTransform) {
    var t = t
    made = made.mutableCopy(using: &t) ?? made
  }
  public func reversing() -> UIBezierPath { UIBezierPath(cgPath: made) }
  public func contains(_ p: CGPoint) -> Bool { made.contains(p, using: usesEvenOddFillRule ? .evenOdd : .winding) }
  public func setLineDash(_ pattern: UnsafePointer<CGFloat>?, count: Int, phase: CGFloat) {
    dash = (phase, pattern.map { p in (0..<count).map { p[$0] } } ?? [])
  }
  private func prepare(_ c: CGContext) {
    c.setLineWidth(lineWidth)
    c.setLineCap(lineCapStyle)
    c.setLineJoin(lineJoinStyle)
    c.setMiterLimit(miterLimit)
    if !dash.lengths.isEmpty { c.setLineDash(phase: dash.phase, lengths: dash.lengths) }
  }
  public func fill() { fill(with: .normal, alpha: 1) }
  public func stroke() { stroke(with: .normal, alpha: 1) }
  public func fill(with mode: CGBlendMode, alpha: CGFloat) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    c.saveGState()
    if mode != .normal { c.setBlendMode(mode) }
    if alpha != 1 { c.setAlpha(alpha) }
    c.addPath(made)
    c.fillPath(using: usesEvenOddFillRule ? .evenOdd : .winding)
    c.restoreGState()
  }
  public func stroke(with mode: CGBlendMode, alpha: CGFloat) {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    c.saveGState()
    if mode != .normal { c.setBlendMode(mode) }
    if alpha != 1 { c.setAlpha(alpha) }
    prepare(c)
    c.addPath(made)
    c.strokePath()
    c.restoreGState()
  }
  public func addClip() {
    guard let c = UIGraphicsGetCurrentContext() else { return }
    c.addPath(made)
    c.clip(using: usesEvenOddFillRule ? .evenOdd : .winding)
  }
}
