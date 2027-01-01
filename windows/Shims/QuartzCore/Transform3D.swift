@_exported import CoreGraphics
import Foundation

public struct CATransform3D {
  public var m11, m12, m13, m14: CGFloat
  public var m21, m22, m23, m24: CGFloat
  public var m31, m32, m33, m34: CGFloat
  public var m41, m42, m43, m44: CGFloat

  public init() { self.init(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) }
  public init(
    m11: CGFloat, m12: CGFloat, m13: CGFloat, m14: CGFloat, m21: CGFloat, m22: CGFloat, m23: CGFloat,
    m24: CGFloat, m31: CGFloat, m32: CGFloat, m33: CGFloat, m34: CGFloat, m41: CGFloat, m42: CGFloat,
    m43: CGFloat, m44: CGFloat
  ) {
    self.init(m11, m12, m13, m14, m21, m22, m23, m24, m31, m32, m33, m34, m41, m42, m43, m44)
  }
  init(
    _ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ e: CGFloat, _ f: CGFloat, _ g: CGFloat,
    _ h: CGFloat, _ i: CGFloat, _ j: CGFloat, _ k: CGFloat, _ l: CGFloat, _ m: CGFloat, _ n: CGFloat,
    _ o: CGFloat, _ p: CGFloat
  ) {
    (m11, m12, m13, m14) = (a, b, c, d)
    (m21, m22, m23, m24) = (e, f, g, h)
    (m31, m32, m33, m34) = (i, j, k, l)
    (m41, m42, m43, m44) = (m, n, o, p)
  }
  /// Rows in reading order, for generic interpolation.
  var flat: [CGFloat] {
    get { [m11, m12, m13, m14, m21, m22, m23, m24, m31, m32, m33, m34, m41, m42, m43, m44] }
    set {
      let v = newValue
      self = CATransform3D(
        v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9], v[10], v[11], v[12], v[13], v[14], v[15])
    }
  }
}

extension CATransform3D: Equatable {}

public let CATransform3DIdentity = CATransform3D(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1)

public func CATransform3DIsIdentity(_ t: CATransform3D) -> Bool { t == CATransform3DIdentity }
public func CATransform3DEqualToTransform(_ a: CATransform3D, _ b: CATransform3D) -> Bool { a == b }

public func CATransform3DMakeTranslation(_ tx: CGFloat, _ ty: CGFloat, _ tz: CGFloat) -> CATransform3D {
  CATransform3D(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, tx, ty, tz, 1)
}
public func CATransform3DMakeScale(_ sx: CGFloat, _ sy: CGFloat, _ sz: CGFloat) -> CATransform3D {
  CATransform3D(sx, 0, 0, 0, 0, sy, 0, 0, 0, 0, sz, 0, 0, 0, 0, 1)
}
public func CATransform3DMakeRotation(_ angle: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat)
  -> CATransform3D
{
  let n = (x * x + y * y + z * z).squareRoot()
  guard n > 0 else { return CATransform3DIdentity }
  let (x, y, z) = (x / n, y / n, z / n)
  let c = CGFloat(Foundation.cos(Double(angle))), s = CGFloat(Foundation.sin(Double(angle))), k = 1 - c
  return CATransform3D(
    c + x * x * k, x * y * k + z * s, x * z * k - y * s, 0,
    y * x * k - z * s, c + y * y * k, y * z * k + x * s, 0,
    z * x * k + y * s, z * y * k - x * s, c + z * z * k, 0, 0, 0, 0, 1)
}
/// Row-vector convention: a is applied first, then b.
public func CATransform3DConcat(_ a: CATransform3D, _ b: CATransform3D) -> CATransform3D {
  @inline(__always) func row(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat, _ w: CGFloat)
    -> (CGFloat, CGFloat, CGFloat, CGFloat)
  {
    let r0 = x * b.m11 + y * b.m21 + z * b.m31 + w * b.m41
    let r1 = x * b.m12 + y * b.m22 + z * b.m32 + w * b.m42
    let r2 = x * b.m13 + y * b.m23 + z * b.m33 + w * b.m43
    let r3 = x * b.m14 + y * b.m24 + z * b.m34 + w * b.m44
    return (r0, r1, r2, r3)
  }
  let r1 = row(a.m11, a.m12, a.m13, a.m14), r2 = row(a.m21, a.m22, a.m23, a.m24)
  let r3 = row(a.m31, a.m32, a.m33, a.m34), r4 = row(a.m41, a.m42, a.m43, a.m44)
  return CATransform3D(
    r1.0, r1.1, r1.2, r1.3, r2.0, r2.1, r2.2, r2.3, r3.0, r3.1, r3.2, r3.3, r4.0, r4.1, r4.2, r4.3)
}
public func CATransform3DTranslate(_ t: CATransform3D, _ tx: CGFloat, _ ty: CGFloat, _ tz: CGFloat)
  -> CATransform3D
{ CATransform3DConcat(CATransform3DMakeTranslation(tx, ty, tz), t) }
public func CATransform3DScale(_ t: CATransform3D, _ sx: CGFloat, _ sy: CGFloat, _ sz: CGFloat)
  -> CATransform3D
{ CATransform3DConcat(CATransform3DMakeScale(sx, sy, sz), t) }
public func CATransform3DRotate(
  _ t: CATransform3D, _ angle: CGFloat, _ x: CGFloat, _ y: CGFloat, _ z: CGFloat
) -> CATransform3D { CATransform3DConcat(CATransform3DMakeRotation(angle, x, y, z), t) }

public func CATransform3DInvert(_ t: CATransform3D) -> CATransform3D {
  // Gauss-Jordan with partial pivoting. A singular matrix is returned unchanged, as Apple does.
  var a = t.flat.map(Double.init), b = CATransform3DIdentity.flat.map(Double.init)
  for c in 0..<4 {
    var p = c
    for r in c..<4 where abs(a[r * 4 + c]) > abs(a[p * 4 + c]) { p = r }
    guard abs(a[p * 4 + c]) > 1e-12 else { return t }
    if p != c {
      for k in 0..<4 {
        a.swapAt(p * 4 + k, c * 4 + k)
        b.swapAt(p * 4 + k, c * 4 + k)
      }
    }
    let d = 1 / a[c * 4 + c]
    for k in 0..<4 {
      a[c * 4 + k] *= d
      b[c * 4 + k] *= d
    }
    for r in 0..<4 where r != c {
      let f = a[r * 4 + c]
      if f == 0 { continue }
      for k in 0..<4 {
        a[r * 4 + k] -= f * a[c * 4 + k]
        b[r * 4 + k] -= f * b[c * 4 + k]
      }
    }
  }
  var out = t
  out.flat = b.map { CGFloat($0) }
  return out
}

public func CATransform3DMakeAffineTransform(_ m: CGAffineTransform) -> CATransform3D {
  CATransform3D(m.a, m.b, 0, 0, m.c, m.d, 0, 0, 0, 0, 1, 0, m.tx, m.ty, 0, 1)
}
public func CATransform3DIsAffine(_ t: CATransform3D) -> Bool {
  t.m13 == 0 && t.m14 == 0 && t.m23 == 0 && t.m24 == 0 && t.m31 == 0 && t.m32 == 0 && t.m33 == 1
    && t.m34 == 0 && t.m43 == 0 && t.m44 == 1
}
public func CATransform3DGetAffineTransform(_ t: CATransform3D) -> CGAffineTransform {
  CGAffineTransform(a: t.m11, b: t.m12, c: t.m21, d: t.m22, tx: t.m41, ty: t.m42)
}

/// Translation, Euler rotation, scale and the shears needed for key paths such as `transform.scale.x`.
struct TransformParts {
  var translation = (x: CGFloat(0), y: CGFloat(0), z: CGFloat(0))
  var rotation = (x: CGFloat(0), y: CGFloat(0), z: CGFloat(0))
  var scale = (x: CGFloat(1), y: CGFloat(1), z: CGFloat(1))
  var shear = (xy: CGFloat(0), xz: CGFloat(0), yz: CGFloat(0))
  var perspective = (x: CGFloat(0), y: CGFloat(0), z: CGFloat(0), w: CGFloat(1))

  init(_ t: CATransform3D) {
    typealias V = SIMD3<Double>
    func dot(_ a: V, _ b: V) -> Double { (a * b).sum() }
    func cross(_ a: V, _ b: V) -> V {
      V(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x)
    }
    translation = (t.m41, t.m42, t.m43)
    perspective = (t.m14, t.m24, t.m34, t.m44)
    var a = V(Double(t.m11), Double(t.m12), Double(t.m13))
    var b = V(Double(t.m21), Double(t.m22), Double(t.m23))
    var c = V(Double(t.m31), Double(t.m32), Double(t.m33))
    let sx = dot(a, a).squareRoot()
    if sx > 0 { a /= sx }
    var xy = dot(a, b)
    b -= a * xy
    var sy = dot(b, b).squareRoot()
    if sy > 0 { b /= sy; xy /= sy }
    var xz = dot(a, c)
    c -= a * xz
    var yz = dot(b, c)
    c -= b * yz
    var sz = dot(c, c).squareRoot()
    if sz > 0 { c /= sz; xz /= sz; yz /= sz }
    // A plane layer that was scaled to nothing still has a direction.
    if sx == 0 { a = sy > 0 ? cross(b, V(0, 0, 1)) : V(1, 0, 0) }
    if sy == 0 { b = cross(V(0, 0, 1), a) }
    if sz == 0 { c = cross(a, b) }
    if dot(a, cross(b, c)) < 0 {
      // Keep the sign on one axis, so an ordinary flip reads as a negative y scale.
      b = -b
      sy = -sy
      xy = -xy
      yz = -yz
      if dot(a, cross(b, c)) < 0 { c = -c; sz = -sz }
    }
    scale = (CGFloat(sx), CGFloat(sy), CGFloat(sz))
    shear = (CGFloat(xy), CGFloat(xz), CGFloat(yz))
    // Rows are the rotated axes: R = Rx * Ry * Rz in row-vector order.
    let y = asin(max(-1, min(1, -a.z)))
    if abs(a.z) < 0.999999 {
      rotation = (CGFloat(atan2(b.z, c.z)), CGFloat(y), CGFloat(atan2(a.y, a.x)))
    } else {
      rotation = (CGFloat(atan2(-c.y, b.y)), CGFloat(y), 0)
    }
  }

  var matrix: CATransform3D {
    var r = CATransform3DIdentity
    if shear.xy != 0 || shear.xz != 0 || shear.yz != 0 {
      r = CATransform3D(1, 0, 0, 0, shear.xy, 1, 0, 0, shear.xz, shear.yz, 1, 0, 0, 0, 0, 1)
    }
    r = CATransform3DConcat(CATransform3DMakeScale(scale.x, scale.y, scale.z), r)
    if rotation.x != 0 { r = CATransform3DConcat(r, CATransform3DMakeRotation(rotation.x, 1, 0, 0)) }
    if rotation.y != 0 { r = CATransform3DConcat(r, CATransform3DMakeRotation(rotation.y, 0, 1, 0)) }
    if rotation.z != 0 { r = CATransform3DConcat(r, CATransform3DMakeRotation(rotation.z, 0, 0, 1)) }
    (r.m41, r.m42, r.m43) = translation
    (r.m14, r.m24, r.m34, r.m44) = perspective
    return r
  }
}
