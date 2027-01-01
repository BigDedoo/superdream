// simd_quatf, following the formulas of Apple's <simd/quaternion.h>. Stored as (ix, iy, iz, r).
import Darwin
import SimdNative

@frozen public struct simd_quatf: Sendable {
  public var vector: SIMD4<Float>

  @inlinable @inline(__always) public init() { vector = .zero }
  @inlinable @inline(__always) public init(vector: SIMD4<Float>) { self.vector = vector }
  @inlinable @inline(__always) public init(ix: Float, iy: Float, iz: Float, r: Float) { vector = SIMD4(ix, iy, iz, r) }
  @inlinable @inline(__always) public init(real: Float, imag: SIMD3<Float>) { vector = SIMD4(imag, real) }

  /// The axis must have unit length, as on Apple platforms.
  @inlinable public init(angle: Float, axis: SIMD3<Float>) {
    vector = SIMD4(axis * sinf(angle / 2), cosf(angle / 2))
  }

  /// The shortest rotation between two unit vectors.
  @inlinable public init(from: SIMD3<Float>, to: SIMD3<Float>) {
    if simd_dot(from, to) >= 0 {
      self = simd_quatf.reduced(from, to)
      return
    }
    // More than 90 degrees apart: rotate in two stages through the half vector.
    var half = simd_normalize(from) + simd_normalize(to)
    if simd_length_squared(half) <= 0x1p-46 {
      let size = simd_abs(from)
      let side: SIMD3<Float>
      if size.x <= size.y && size.x <= size.z { side = SIMD3(1, 0, 0) }
      else if size.y <= size.z { side = SIMD3(0, 1, 0) }
      else { side = SIMD3(0, 0, 1) }
      self.init(real: 0, imag: simd_normalize(simd_cross(from, side)))
      return
    }
    half = simd_normalize(half)
    self = simd_quatf.reduced(from, half) * simd_quatf.reduced(half, to)
  }

  @inlinable static func reduced(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> simd_quatf {
    let half = simd_normalize(from + to)
    return simd_quatf(real: simd_dot(from, half), imag: simd_cross(from, half))
  }

  /// The rotation of an orthonormal, right-handed matrix.
  @inlinable public init(_ m: simd_float3x3) {
    let a = m.columns.0, b = m.columns.1, c = m.columns.2
    let trace = a.x + b.y + c.z
    if trace >= 0 {
      let r = 2 * (1 + trace).squareRoot(), i = 1 / r
      vector = SIMD4(i * (b.z - c.y), i * (c.x - a.z), i * (a.y - b.x), r / 4)
    } else if a.x >= b.y && a.x >= c.z {
      let r = 2 * (1 - b.y - c.z + a.x).squareRoot(), i = 1 / r
      vector = SIMD4(r / 4, i * (a.y + b.x), i * (a.z + c.x), i * (b.z - c.y))
    } else if b.y >= c.z {
      let r = 2 * (1 - a.x - c.z + b.y).squareRoot(), i = 1 / r
      vector = SIMD4(i * (a.y + b.x), r / 4, i * (b.z + c.y), i * (c.x - a.z))
    } else {
      let r = 2 * (1 - a.x - b.y + c.z).squareRoot(), i = 1 / r
      vector = SIMD4(i * (a.z + c.x), i * (b.z + c.y), r / 4, i * (a.y - b.x))
    }
  }

  /// The rotation of the upper left 3x3 part.
  @inlinable public init(_ m: simd_float4x4) {
    let a = m.columns.0, b = m.columns.1, c = m.columns.2
    self.init(simd_float3x3(SIMD3(a.x, a.y, a.z), SIMD3(b.x, b.y, b.z), SIMD3(c.x, c.y, c.z)))
  }

  @inlinable @inline(__always) public var real: Float {
    get { vector.w }
    set { vector.w = newValue }
  }
  @inlinable @inline(__always) public var imag: SIMD3<Float> {
    get { SIMD3(vector.x, vector.y, vector.z) }
    set { vector = SIMD4(newValue, vector.w) }
  }
  @inlinable public var angle: Float { 2 * atan2f(simd_length(imag), vector.w) }
  @inlinable public var axis: SIMD3<Float> { simd_normalize(imag) }
  @inlinable @inline(__always) public var conjugate: simd_quatf {
    simd_quatf(vector: SIMD4(-vector.x, -vector.y, -vector.z, vector.w))
  }
  @inlinable public var inverse: simd_quatf {
    simd_quatf(vector: conjugate.vector * (1 / simd_length_squared(vector)))
  }
  @inlinable public var normalized: simd_quatf {
    let square = simd_length_squared(vector)
    return square == 0 ? simd_quatf(ix: 0, iy: 0, iz: 0, r: 1) : simd_quatf(vector: vector * (1 / square.squareRoot()))
  }
  @inlinable public var length: Float { simd_length(vector) }

  @inlinable @inline(__always) public func act(_ vector: SIMD3<Float>) -> SIMD3<Float> { sd_quat_act(self.vector, vector) }

  @inlinable @inline(__always) public static func * (lhs: simd_quatf, rhs: simd_quatf) -> simd_quatf {
    simd_quatf(vector: sd_quat_mul(lhs.vector, rhs.vector))
  }
  @inlinable @inline(__always) public static func * (lhs: Float, rhs: simd_quatf) -> simd_quatf { simd_quatf(vector: rhs.vector * lhs) }
  @inlinable @inline(__always) public static func * (lhs: simd_quatf, rhs: Float) -> simd_quatf { simd_quatf(vector: lhs.vector * rhs) }
  @inlinable public static func / (lhs: simd_quatf, rhs: simd_quatf) -> simd_quatf { lhs * rhs.inverse }
  @inlinable @inline(__always) public static func / (lhs: simd_quatf, rhs: Float) -> simd_quatf { simd_quatf(vector: lhs.vector / rhs) }
  @inlinable @inline(__always) public static func + (lhs: simd_quatf, rhs: simd_quatf) -> simd_quatf {
    simd_quatf(vector: lhs.vector + rhs.vector)
  }
  @inlinable @inline(__always) public static func - (lhs: simd_quatf, rhs: simd_quatf) -> simd_quatf {
    simd_quatf(vector: lhs.vector - rhs.vector)
  }
  @inlinable @inline(__always) public static prefix func - (rhs: simd_quatf) -> simd_quatf { simd_quatf(vector: -rhs.vector) }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_quatf, rhs: simd_quatf) { lhs = lhs * rhs }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_quatf, rhs: Float) { lhs = lhs * rhs }
  @inlinable public static func /= (lhs: inout simd_quatf, rhs: simd_quatf) { lhs = lhs / rhs }
  @inlinable @inline(__always) public static func /= (lhs: inout simd_quatf, rhs: Float) { lhs = lhs / rhs }
  @inlinable @inline(__always) public static func += (lhs: inout simd_quatf, rhs: simd_quatf) { lhs = lhs + rhs }
  @inlinable @inline(__always) public static func -= (lhs: inout simd_quatf, rhs: simd_quatf) { lhs = lhs - rhs }
}

extension simd_quatf: Equatable, CustomDebugStringConvertible {
  @inlinable public static func == (lhs: simd_quatf, rhs: simd_quatf) -> Bool { lhs.vector == rhs.vector }
  public var debugDescription: String { "simd_quatf(real: \(real), imag: \(imag))" }
}

@inlinable @inline(__always) func simdSinc(_ x: Float) -> Float { x == 0 ? 1 : sinf(x) / x }

@inlinable func simdSlerp(_ a: SIMD4<Float>, _ b: SIMD4<Float>, _ t: Float) -> simd_quatf {
  let s = 1 - t, angle = 2 * atan2f(simd_length(a - b), simd_length(a + b))
  let scale = 1 / simdSinc(angle)
  let near = simdSinc(s * angle) * scale * s, far = simdSinc(t * angle) * scale * t
  return simd_quatf(vector: a * near + b * far).normalized
}

/// Spherical interpolation along the shorter arc.
@inlinable public func simd_slerp(_ q0: simd_quatf, _ q1: simd_quatf, _ t: Float) -> simd_quatf {
  simd_dot(q0.vector, q1.vector) >= 0 ? simdSlerp(q0.vector, q1.vector, t) : simdSlerp(q0.vector, -q1.vector, t)
}
@inlinable public func simd_slerp_longest(_ q0: simd_quatf, _ q1: simd_quatf, _ t: Float) -> simd_quatf {
  simd_dot(q0.vector, q1.vector) >= 0 ? simdSlerp(q0.vector, -q1.vector, t) : simdSlerp(q0.vector, q1.vector, t)
}
@inlinable public func simd_quaternion(_ angle: Float, _ axis: SIMD3<Float>) -> simd_quatf { simd_quatf(angle: angle, axis: axis) }
@inlinable public func simd_quaternion(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> simd_quatf { simd_quatf(from: from, to: to) }
@inlinable public func simd_quaternion(_ m: simd_float3x3) -> simd_quatf { simd_quatf(m) }
@inlinable public func simd_quaternion(_ m: simd_float4x4) -> simd_quatf { simd_quatf(m) }
@inlinable public func simd_quaternion(_ v: SIMD4<Float>) -> simd_quatf { simd_quatf(vector: v) }
@inlinable public func simd_quaternion(_ ix: Float, _ iy: Float, _ iz: Float, _ r: Float) -> simd_quatf {
  simd_quatf(ix: ix, iy: iy, iz: iz, r: r)
}
@inlinable public func simd_normalize(_ q: simd_quatf) -> simd_quatf { q.normalized }
@inlinable public func simd_inverse(_ q: simd_quatf) -> simd_quatf { q.inverse }
@inlinable public func simd_conjugate(_ q: simd_quatf) -> simd_quatf { q.conjugate }
@inlinable public func simd_length(_ q: simd_quatf) -> Float { q.length }
@inlinable public func simd_dot(_ p: simd_quatf, _ q: simd_quatf) -> Float { simd_dot(p.vector, q.vector) }
@inlinable public func simd_mul(_ p: simd_quatf, _ q: simd_quatf) -> simd_quatf { p * q }
@inlinable public func simd_act(_ q: simd_quatf, _ v: SIMD3<Float>) -> SIMD3<Float> { q.act(v) }
@inlinable public func simd_angle(_ q: simd_quatf) -> Float { q.angle }
@inlinable public func simd_axis(_ q: simd_quatf) -> SIMD3<Float> { q.axis }
@inlinable public func simd_real(_ q: simd_quatf) -> Float { q.real }
@inlinable public func simd_imag(_ q: simd_quatf) -> SIMD3<Float> { q.imag }
