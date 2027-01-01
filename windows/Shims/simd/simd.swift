// Matrices of Apple's simd module. Column-major, with Apple's memory layout: float3 columns occupy 16 bytes.
import SimdNative

public typealias float2x2 = simd_float2x2
public typealias float3x3 = simd_float3x3
public typealias float4x4 = simd_float4x4
public typealias matrix_float2x2 = simd_float2x2
public typealias matrix_float3x3 = simd_float3x3
public typealias matrix_float4x4 = simd_float4x4

@usableFromInline func simdIndexFailure() -> Never { fatalError("simd matrix column index out of range") }

// MARK: 2x2

@frozen public struct simd_float2x2: Sendable {
  public var columns: (SIMD2<Float>, SIMD2<Float>)

  @inlinable @inline(__always) public init() { columns = (.zero, .zero) }
  @inlinable @inline(__always) public init(columns: (SIMD2<Float>, SIMD2<Float>)) { self.columns = columns }
  @inlinable @inline(__always) public init(_ col0: SIMD2<Float>, _ col1: SIMD2<Float>) { columns = (col0, col1) }
  @inlinable @inline(__always) public init(_ scalar: Float) { self.init(diagonal: SIMD2(repeating: scalar)) }
  @inlinable @inline(__always) public init(diagonal: SIMD2<Float>) {
    columns = (SIMD2(diagonal.x, 0), SIMD2(0, diagonal.y))
  }
  @inlinable public init(_ columns: [SIMD2<Float>]) {
    precondition(columns.count == 2, "Requires array of 2 vectors")
    self.columns = (columns[0], columns[1])
  }
  @inlinable public init(rows: [SIMD2<Float>]) {
    precondition(rows.count == 2, "Requires array of 2 vectors")
    columns = (SIMD2(rows[0].x, rows[1].x), SIMD2(rows[0].y, rows[1].y))
  }

  @inlinable public subscript(column: Int) -> SIMD2<Float> {
    @inline(__always) get {
      switch column {
      case 0: return columns.0
      case 1: return columns.1
      default: simdIndexFailure()
      }
    }
    @inline(__always) set {
      switch column {
      case 0: columns.0 = newValue
      case 1: columns.1 = newValue
      default: simdIndexFailure()
      }
    }
  }
  @inlinable public subscript(column: Int, row: Int) -> Float {
    @inline(__always) get { self[column][row] }
    @inline(__always) set { self[column][row] = newValue }
  }

  @inlinable @inline(__always) public var transpose: simd_float2x2 {
    simd_float2x2(SIMD2(columns.0.x, columns.1.x), SIMD2(columns.0.y, columns.1.y))
  }
  @inlinable @inline(__always) public var determinant: Float { columns.0.x * columns.1.y - columns.0.y * columns.1.x }
  @inlinable public var inverse: simd_float2x2 {
    let scale = 1 / determinant
    return simd_float2x2(SIMD2(columns.1.y, -columns.0.y) * scale, SIMD2(-columns.1.x, columns.0.x) * scale)
  }

  @inlinable @inline(__always) public static func * (lhs: simd_float2x2, rhs: SIMD2<Float>) -> SIMD2<Float> {
    lhs.columns.0 * rhs.x + lhs.columns.1 * rhs.y
  }
  @inlinable @inline(__always) public static func * (lhs: SIMD2<Float>, rhs: simd_float2x2) -> SIMD2<Float> {
    SIMD2(simd_dot(lhs, rhs.columns.0), simd_dot(lhs, rhs.columns.1))
  }
  @inlinable @inline(__always) public static func * (lhs: simd_float2x2, rhs: simd_float2x2) -> simd_float2x2 {
    simd_float2x2(lhs * rhs.columns.0, lhs * rhs.columns.1)
  }
  @inlinable @inline(__always) public static func * (lhs: Float, rhs: simd_float2x2) -> simd_float2x2 { rhs * lhs }
  @inlinable @inline(__always) public static func * (lhs: simd_float2x2, rhs: Float) -> simd_float2x2 {
    simd_float2x2(lhs.columns.0 * rhs, lhs.columns.1 * rhs)
  }
  @inlinable @inline(__always) public static func + (lhs: simd_float2x2, rhs: simd_float2x2) -> simd_float2x2 {
    simd_float2x2(lhs.columns.0 + rhs.columns.0, lhs.columns.1 + rhs.columns.1)
  }
  @inlinable @inline(__always) public static func - (lhs: simd_float2x2, rhs: simd_float2x2) -> simd_float2x2 {
    simd_float2x2(lhs.columns.0 - rhs.columns.0, lhs.columns.1 - rhs.columns.1)
  }
  @inlinable @inline(__always) public static prefix func - (rhs: simd_float2x2) -> simd_float2x2 { rhs * -1 }
  @inlinable @inline(__always) public static func += (lhs: inout simd_float2x2, rhs: simd_float2x2) { lhs = lhs + rhs }
  @inlinable @inline(__always) public static func -= (lhs: inout simd_float2x2, rhs: simd_float2x2) { lhs = lhs - rhs }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_float2x2, rhs: simd_float2x2) { lhs = lhs * rhs }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_float2x2, rhs: Float) { lhs = lhs * rhs }
}

// MARK: 3x3

@frozen public struct simd_float3x3: Sendable {
  public var columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)

  @inlinable @inline(__always) public init() { columns = (.zero, .zero, .zero) }
  @inlinable @inline(__always) public init(columns: (SIMD3<Float>, SIMD3<Float>, SIMD3<Float>)) { self.columns = columns }
  @inlinable @inline(__always) public init(_ col0: SIMD3<Float>, _ col1: SIMD3<Float>, _ col2: SIMD3<Float>) {
    columns = (col0, col1, col2)
  }
  @inlinable @inline(__always) public init(_ scalar: Float) { self.init(diagonal: SIMD3(repeating: scalar)) }
  @inlinable @inline(__always) public init(diagonal: SIMD3<Float>) {
    columns = (SIMD3(diagonal.x, 0, 0), SIMD3(0, diagonal.y, 0), SIMD3(0, 0, diagonal.z))
  }
  @inlinable public init(_ columns: [SIMD3<Float>]) {
    precondition(columns.count == 3, "Requires array of 3 vectors")
    self.columns = (columns[0], columns[1], columns[2])
  }
  @inlinable public init(rows: [SIMD3<Float>]) {
    precondition(rows.count == 3, "Requires array of 3 vectors")
    self = simd_float3x3(rows[0], rows[1], rows[2]).transpose
  }
  @inlinable public init(_ q: simd_quatf) {
    let v = q.vector
    columns = (
      SIMD3(1 - 2 * (v.y * v.y + v.z * v.z), 2 * (v.x * v.y + v.z * v.w), 2 * (v.x * v.z - v.y * v.w)),
      SIMD3(2 * (v.x * v.y - v.z * v.w), 1 - 2 * (v.z * v.z + v.x * v.x), 2 * (v.y * v.z + v.x * v.w)),
      SIMD3(2 * (v.z * v.x + v.y * v.w), 2 * (v.y * v.z - v.x * v.w), 1 - 2 * (v.y * v.y + v.x * v.x)))
  }

  @inlinable public subscript(column: Int) -> SIMD3<Float> {
    @inline(__always) get {
      switch column {
      case 0: return columns.0
      case 1: return columns.1
      case 2: return columns.2
      default: simdIndexFailure()
      }
    }
    @inline(__always) set {
      switch column {
      case 0: columns.0 = newValue
      case 1: columns.1 = newValue
      case 2: columns.2 = newValue
      default: simdIndexFailure()
      }
    }
  }
  @inlinable public subscript(column: Int, row: Int) -> Float {
    @inline(__always) get { self[column][row] }
    @inline(__always) set { self[column][row] = newValue }
  }

  @inlinable @inline(__always) public var transpose: simd_float3x3 {
    simd_float3x3(SIMD3(columns.0.x, columns.1.x, columns.2.x), SIMD3(columns.0.y, columns.1.y, columns.2.y),
      SIMD3(columns.0.z, columns.1.z, columns.2.z))
  }
  @inlinable @inline(__always) public var determinant: Float {
    simd_dot(columns.0, simd_cross(columns.1, columns.2))
  }
  @inlinable public var inverse: simd_float3x3 {
    let a = simd_cross(columns.1, columns.2), b = simd_cross(columns.2, columns.0), c = simd_cross(columns.0, columns.1)
    let scale = 1 / simd_dot(columns.0, a)
    return simd_float3x3(a * scale, b * scale, c * scale).transpose
  }

  @inlinable @inline(__always) public static func * (lhs: simd_float3x3, rhs: SIMD3<Float>) -> SIMD3<Float> {
    sd_combine3(lhs.columns.0, lhs.columns.1, lhs.columns.2, rhs)
  }
  @inlinable @inline(__always) public static func * (lhs: SIMD3<Float>, rhs: simd_float3x3) -> SIMD3<Float> {
    SIMD3(simd_dot(lhs, rhs.columns.0), simd_dot(lhs, rhs.columns.1), simd_dot(lhs, rhs.columns.2))
  }
  @inlinable @inline(__always) public static func * (lhs: simd_float3x3, rhs: simd_float3x3) -> simd_float3x3 {
    simd_float3x3(lhs * rhs.columns.0, lhs * rhs.columns.1, lhs * rhs.columns.2)
  }
  @inlinable @inline(__always) public static func * (lhs: Float, rhs: simd_float3x3) -> simd_float3x3 { rhs * lhs }
  @inlinable @inline(__always) public static func * (lhs: simd_float3x3, rhs: Float) -> simd_float3x3 {
    simd_float3x3(lhs.columns.0 * rhs, lhs.columns.1 * rhs, lhs.columns.2 * rhs)
  }
  @inlinable @inline(__always) public static func + (lhs: simd_float3x3, rhs: simd_float3x3) -> simd_float3x3 {
    simd_float3x3(lhs.columns.0 + rhs.columns.0, lhs.columns.1 + rhs.columns.1, lhs.columns.2 + rhs.columns.2)
  }
  @inlinable @inline(__always) public static func - (lhs: simd_float3x3, rhs: simd_float3x3) -> simd_float3x3 {
    simd_float3x3(lhs.columns.0 - rhs.columns.0, lhs.columns.1 - rhs.columns.1, lhs.columns.2 - rhs.columns.2)
  }
  @inlinable @inline(__always) public static prefix func - (rhs: simd_float3x3) -> simd_float3x3 { rhs * -1 }
  @inlinable @inline(__always) public static func += (lhs: inout simd_float3x3, rhs: simd_float3x3) { lhs = lhs + rhs }
  @inlinable @inline(__always) public static func -= (lhs: inout simd_float3x3, rhs: simd_float3x3) { lhs = lhs - rhs }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_float3x3, rhs: simd_float3x3) { lhs = lhs * rhs }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_float3x3, rhs: Float) { lhs = lhs * rhs }
}

// MARK: 4x4

@frozen public struct simd_float4x4: Sendable {
  public var columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)

  @inlinable @inline(__always) public init() { columns = (.zero, .zero, .zero, .zero) }
  @inlinable @inline(__always) public init(columns: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)) {
    self.columns = columns
  }
  @inlinable @inline(__always) public init(
    _ col0: SIMD4<Float>, _ col1: SIMD4<Float>, _ col2: SIMD4<Float>, _ col3: SIMD4<Float>
  ) { columns = (col0, col1, col2, col3) }
  @inlinable @inline(__always) public init(_ scalar: Float) { self.init(diagonal: SIMD4(repeating: scalar)) }
  @inlinable @inline(__always) public init(diagonal: SIMD4<Float>) {
    columns = (SIMD4(diagonal.x, 0, 0, 0), SIMD4(0, diagonal.y, 0, 0), SIMD4(0, 0, diagonal.z, 0), SIMD4(0, 0, 0, diagonal.w))
  }
  @inlinable public init(_ columns: [SIMD4<Float>]) {
    precondition(columns.count == 4, "Requires array of 4 vectors")
    self.columns = (columns[0], columns[1], columns[2], columns[3])
  }
  @inlinable public init(rows: [SIMD4<Float>]) {
    precondition(rows.count == 4, "Requires array of 4 vectors")
    self = simd_float4x4(rows[0], rows[1], rows[2], rows[3]).transpose
  }
  @inlinable public init(_ q: simd_quatf) {
    let r = simd_float3x3(q)
    columns = (SIMD4(r.columns.0, 0), SIMD4(r.columns.1, 0), SIMD4(r.columns.2, 0), SIMD4(0, 0, 0, 1))
  }

  @inlinable public subscript(column: Int) -> SIMD4<Float> {
    @inline(__always) get {
      switch column {
      case 0: return columns.0
      case 1: return columns.1
      case 2: return columns.2
      case 3: return columns.3
      default: simdIndexFailure()
      }
    }
    @inline(__always) set {
      switch column {
      case 0: columns.0 = newValue
      case 1: columns.1 = newValue
      case 2: columns.2 = newValue
      case 3: columns.3 = newValue
      default: simdIndexFailure()
      }
    }
  }
  @inlinable public subscript(column: Int, row: Int) -> Float {
    @inline(__always) get { self[column][row] }
    @inline(__always) set { self[column][row] = newValue }
  }

  @inlinable @inline(__always) public var transpose: simd_float4x4 {
    let a = columns.0, b = columns.1, c = columns.2, d = columns.3
    return simd_float4x4(SIMD4(a.x, b.x, c.x, d.x), SIMD4(a.y, b.y, c.y, d.y), SIMD4(a.z, b.z, c.z, d.z), SIMD4(a.w, b.w, c.w, d.w))
  }

  /// The 2x2 minors of the upper and lower halves, from which determinant and inverse follow.
  @inlinable @inline(__always) var minors: (SIMD4<Float>, SIMD2<Float>, SIMD4<Float>, SIMD2<Float>) {
    let a = columns.0, b = columns.1, c = columns.2, d = columns.3
    return (
      SIMD4(a.x * b.y - a.y * b.x, a.x * b.z - a.z * b.x, a.x * b.w - a.w * b.x, a.y * b.z - a.z * b.y),
      SIMD2(a.y * b.w - a.w * b.y, a.z * b.w - a.w * b.z),
      SIMD4(c.x * d.y - c.y * d.x, c.x * d.z - c.z * d.x, c.x * d.w - c.w * d.x, c.y * d.z - c.z * d.y),
      SIMD2(c.y * d.w - c.w * d.y, c.z * d.w - c.w * d.z))
  }
  @inlinable public var determinant: Float {
    let (s, u, c, v) = minors
    let first = s.x * v.y - s.y * v.x + s.z * c.w
    return first + s.w * c.z - u.x * c.y + u.y * c.x
  }
  @inlinable public var inverse: simd_float4x4 {
    let (s, u, t, v) = minors
    let first = s.x * v.y - s.y * v.x + s.z * t.w
    let scale = 1 / (first + s.w * t.z - u.x * t.y + u.y * t.x)
    let a = columns.0, b = columns.1, c = columns.2, d = columns.3
    let c0x = b.y * v.y - b.z * v.x + b.w * t.w
    let c0y = -a.y * v.y + a.z * v.x - a.w * t.w
    let c0z = d.y * u.y - d.z * u.x + d.w * s.w
    let c0w = -c.y * u.y + c.z * u.x - c.w * s.w
    let c1x = -b.x * v.y + b.z * t.z - b.w * t.y
    let c1y = a.x * v.y - a.z * t.z + a.w * t.y
    let c1z = -d.x * u.y + d.z * s.z - d.w * s.y
    let c1w = c.x * u.y - c.z * s.z + c.w * s.y
    let c2x = b.x * v.x - b.y * t.z + b.w * t.x
    let c2y = -a.x * v.x + a.y * t.z - a.w * t.x
    let c2z = d.x * u.x - d.y * s.z + d.w * s.x
    let c2w = -c.x * u.x + c.y * s.z - c.w * s.x
    let c3x = -b.x * t.w + b.y * t.y - b.z * t.x
    let c3y = a.x * t.w - a.y * t.y + a.z * t.x
    let c3z = -d.x * s.w + d.y * s.y - d.z * s.x
    let c3w = c.x * s.w - c.y * s.y + c.z * s.x
    return simd_float4x4(
      SIMD4(c0x, c0y, c0z, c0w) * scale, SIMD4(c1x, c1y, c1z, c1w) * scale,
      SIMD4(c2x, c2y, c2z, c2w) * scale, SIMD4(c3x, c3y, c3z, c3w) * scale)
  }

  @inlinable @inline(__always) public static func * (lhs: simd_float4x4, rhs: SIMD4<Float>) -> SIMD4<Float> {
    sd_combine4(lhs.columns.0, lhs.columns.1, lhs.columns.2, lhs.columns.3, rhs)
  }
  @inlinable @inline(__always) public static func * (lhs: SIMD4<Float>, rhs: simd_float4x4) -> SIMD4<Float> {
    SIMD4(simd_dot(lhs, rhs.columns.0), simd_dot(lhs, rhs.columns.1), simd_dot(lhs, rhs.columns.2), simd_dot(lhs, rhs.columns.3))
  }
  @inlinable @inline(__always) public static func * (lhs: simd_float4x4, rhs: simd_float4x4) -> simd_float4x4 {
    simd_float4x4(lhs * rhs.columns.0, lhs * rhs.columns.1, lhs * rhs.columns.2, lhs * rhs.columns.3)
  }
  @inlinable @inline(__always) public static func * (lhs: Float, rhs: simd_float4x4) -> simd_float4x4 { rhs * lhs }
  @inlinable @inline(__always) public static func * (lhs: simd_float4x4, rhs: Float) -> simd_float4x4 {
    simd_float4x4(lhs.columns.0 * rhs, lhs.columns.1 * rhs, lhs.columns.2 * rhs, lhs.columns.3 * rhs)
  }
  @inlinable @inline(__always) public static func + (lhs: simd_float4x4, rhs: simd_float4x4) -> simd_float4x4 {
    simd_float4x4(lhs.columns.0 + rhs.columns.0, lhs.columns.1 + rhs.columns.1,
      lhs.columns.2 + rhs.columns.2, lhs.columns.3 + rhs.columns.3)
  }
  @inlinable @inline(__always) public static func - (lhs: simd_float4x4, rhs: simd_float4x4) -> simd_float4x4 {
    simd_float4x4(lhs.columns.0 - rhs.columns.0, lhs.columns.1 - rhs.columns.1,
      lhs.columns.2 - rhs.columns.2, lhs.columns.3 - rhs.columns.3)
  }
  @inlinable @inline(__always) public static prefix func - (rhs: simd_float4x4) -> simd_float4x4 { rhs * -1 }
  @inlinable @inline(__always) public static func += (lhs: inout simd_float4x4, rhs: simd_float4x4) { lhs = lhs + rhs }
  @inlinable @inline(__always) public static func -= (lhs: inout simd_float4x4, rhs: simd_float4x4) { lhs = lhs - rhs }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_float4x4, rhs: simd_float4x4) { lhs = lhs * rhs }
  @inlinable @inline(__always) public static func *= (lhs: inout simd_float4x4, rhs: Float) { lhs = lhs * rhs }
}

// MARK: Conformances and C names

extension simd_float2x2: Equatable, CustomDebugStringConvertible {
  @inlinable public static func == (lhs: simd_float2x2, rhs: simd_float2x2) -> Bool {
    lhs.columns.0 == rhs.columns.0 && lhs.columns.1 == rhs.columns.1
  }
  public var debugDescription: String { "simd_float2x2(\([columns.0, columns.1]))" }
}

extension simd_float3x3: Equatable, CustomDebugStringConvertible {
  @inlinable public static func == (lhs: simd_float3x3, rhs: simd_float3x3) -> Bool {
    lhs.columns.0 == rhs.columns.0 && lhs.columns.1 == rhs.columns.1 && lhs.columns.2 == rhs.columns.2
  }
  public var debugDescription: String { "simd_float3x3(\([columns.0, columns.1, columns.2]))" }
}

extension simd_float4x4: Equatable, CustomDebugStringConvertible {
  @inlinable public static func == (lhs: simd_float4x4, rhs: simd_float4x4) -> Bool {
    lhs.columns.0 == rhs.columns.0 && lhs.columns.1 == rhs.columns.1
      && lhs.columns.2 == rhs.columns.2 && lhs.columns.3 == rhs.columns.3
  }
  public var debugDescription: String { "simd_float4x4(\([columns.0, columns.1, columns.2, columns.3]))" }
}

public let matrix_identity_float2x2 = simd_float2x2(1)
public let matrix_identity_float3x3 = simd_float3x3(1)
public let matrix_identity_float4x4 = simd_float4x4(1)

@inlinable @inline(__always) public func simd_mul(_ x: simd_float2x2, _ y: simd_float2x2) -> simd_float2x2 { x * y }
@inlinable @inline(__always) public func simd_mul(_ x: simd_float3x3, _ y: simd_float3x3) -> simd_float3x3 { x * y }
@inlinable @inline(__always) public func simd_mul(_ x: simd_float4x4, _ y: simd_float4x4) -> simd_float4x4 { x * y }
@inlinable @inline(__always) public func simd_mul(_ x: simd_float2x2, _ y: SIMD2<Float>) -> SIMD2<Float> { x * y }
@inlinable @inline(__always) public func simd_mul(_ x: simd_float3x3, _ y: SIMD3<Float>) -> SIMD3<Float> { x * y }
@inlinable @inline(__always) public func simd_mul(_ x: simd_float4x4, _ y: SIMD4<Float>) -> SIMD4<Float> { x * y }
@inlinable public func simd_inverse(_ x: simd_float2x2) -> simd_float2x2 { x.inverse }
@inlinable public func simd_inverse(_ x: simd_float3x3) -> simd_float3x3 { x.inverse }
@inlinable public func simd_inverse(_ x: simd_float4x4) -> simd_float4x4 { x.inverse }
@inlinable public func simd_transpose(_ x: simd_float2x2) -> simd_float2x2 { x.transpose }
@inlinable public func simd_transpose(_ x: simd_float3x3) -> simd_float3x3 { x.transpose }
@inlinable public func simd_transpose(_ x: simd_float4x4) -> simd_float4x4 { x.transpose }
@inlinable public func simd_determinant(_ x: simd_float2x2) -> Float { x.determinant }
@inlinable public func simd_determinant(_ x: simd_float3x3) -> Float { x.determinant }
@inlinable public func simd_determinant(_ x: simd_float4x4) -> Float { x.determinant }
@inlinable public func simd_matrix3x3(_ q: simd_quatf) -> simd_float3x3 { simd_float3x3(q) }
@inlinable public func simd_matrix4x4(_ q: simd_quatf) -> simd_float4x4 { simd_float4x4(q) }
