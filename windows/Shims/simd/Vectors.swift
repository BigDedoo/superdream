// Free functions of Apple's simd module for vectors. The prefixed spelling is the C API, the plain one the Swift overlay.
// The table is regular on purpose: concrete overloads, like Apple's, keep type checking fast.
@_exported import Darwin
import SimdNative

// MARK: Float scalars

@inlinable @inline(__always) public func simd_min(_ x: Float, _ y: Float) -> Float { x < y || y != y ? x : y }
@inlinable @inline(__always) public func simd_max(_ x: Float, _ y: Float) -> Float { x > y || y != y ? x : y }
@inlinable @inline(__always) public func simd_abs(_ x: Float) -> Float { x.magnitude }
@inlinable @inline(__always) public func simd_clamp(_ x: Float, _ min: Float, _ max: Float) -> Float { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: Float, _ y: Float, _ t: Float) -> Float { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: Float) -> Float { x > 0 ? 1 : x < 0 ? -1 : 0 }
@inlinable @inline(__always) public func simd_recip(_ x: Float) -> Float { 1 / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: Float) -> Float { 1 / x.squareRoot() }
@inlinable @inline(__always) public func simd_fract(_ x: Float) -> Float { simd_min(x - x.rounded(.down), 0x1.fffffep-1) }
@inlinable @inline(__always) public func simd_step(_ edge: Float, _ x: Float) -> Float { x < edge ? 0 : 1 }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), 0, 1)
  return t * t * (3 - 2 * t)
}
@inlinable @inline(__always) public func clamp(_ x: Float, min: Float, max: Float) -> Float { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func mix(_ x: Float, _ y: Float, t: Float) -> Float { simd_mix(x, y, t) }
@inlinable @inline(__always) public func sign(_ x: Float) -> Float { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: Float) -> Float { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: Float) -> Float { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: Float) -> Float { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: Float, edge: Float) -> Float { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: Float, edge0: Float, edge1: Float) -> Float { simd_smoothstep(edge0, edge1, x) }

// MARK: SIMD2<Float>

@inlinable @inline(__always) public func simd_dot(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> Float { sd_dot_float2(x, y) }
@inlinable @inline(__always) public func simd_length_squared(_ x: SIMD2<Float>) -> Float { sd_dot_float2(x, x) }
@inlinable @inline(__always) public func simd_length(_ x: SIMD2<Float>) -> Float { sd_dot_float2(x, x).squareRoot() }
@inlinable @inline(__always) public func simd_distance_squared(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> Float { simd_length_squared(x - y) }
@inlinable @inline(__always) public func simd_distance(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> Float { simd_length(x - y) }
@inlinable @inline(__always) public func simd_normalize(_ x: SIMD2<Float>) -> SIMD2<Float> { sd_normalize_float2(x) }
@inlinable @inline(__always) public func simd_min(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD2<Float> { sd_min_sd_float2(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD2<Float> { sd_max_sd_float2(x, y) }
@inlinable @inline(__always) public func simd_abs(_ x: SIMD2<Float>) -> SIMD2<Float> { sd_abs_sd_float2(x) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD2<Float>, _ min: SIMD2<Float>, _ max: SIMD2<Float>) -> SIMD2<Float> { sd_min_sd_float2(sd_max_sd_float2(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: SIMD2<Float>, _ y: SIMD2<Float>, _ t: SIMD2<Float>) -> SIMD2<Float> { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: SIMD2<Float>) -> SIMD2<Float> { sd_sign_sd_float2(x) }
@inlinable @inline(__always) public func simd_recip(_ x: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(repeating: 1) / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: SIMD2<Float>) -> SIMD2<Float> { SIMD2<Float>(repeating: 1) / sd_sqrt_sd_float2(x) }
@inlinable @inline(__always) public func simd_fract(_ x: SIMD2<Float>) -> SIMD2<Float> { sd_min_sd_float2(x - sd_floor_sd_float2(x), SIMD2<Float>(repeating: 0x1.fffffep-1)) }
@inlinable @inline(__always) public func simd_step(_ edge: SIMD2<Float>, _ x: SIMD2<Float>) -> SIMD2<Float> { sd_step_sd_float2(edge, x) }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: SIMD2<Float>, _ edge1: SIMD2<Float>, _ x: SIMD2<Float>) -> SIMD2<Float> {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), .zero, SIMD2<Float>(repeating: 1))
  return t * t * (SIMD2<Float>(repeating: 3) - t * 2)
}
@inlinable @inline(__always) public func simd_reduce_add(_ x: SIMD2<Float>) -> Float { x.x + x.y }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD2<Float>) -> Float { simd_min(x.x, x.y) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD2<Float>) -> Float { simd_max(x.x, x.y) }
@inlinable @inline(__always) public func simd_project(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD2<Float> { y * (simd_dot(x, y) / simd_dot(y, y)) }
@inlinable @inline(__always) public func simd_reflect(_ x: SIMD2<Float>, _ n: SIMD2<Float>) -> SIMD2<Float> { x - n * (2 * simd_dot(x, n)) }
@inlinable @inline(__always) public func simd_refract(_ x: SIMD2<Float>, _ n: SIMD2<Float>, _ eta: Float) -> SIMD2<Float> {
  let cosine = simd_dot(x, n), k = 1 - eta * eta * (1 - cosine * cosine)
  return k >= 0 ? x * eta - n * (eta * cosine + k.squareRoot()) : .zero
}
@inlinable @inline(__always) public func simd_floor(_ x: SIMD2<Float>) -> SIMD2<Float> { sd_floor_sd_float2(x) }
@inlinable @inline(__always) public func simd_ceil(_ x: SIMD2<Float>) -> SIMD2<Float> { sd_ceil_sd_float2(x) }
@inlinable @inline(__always) public func floor(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_floor(x) }
@inlinable @inline(__always) public func ceil(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_ceil(x) }
@inlinable @inline(__always) public func dot(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> Float { simd_dot(x, y) }
@inlinable @inline(__always) public func length_squared(_ x: SIMD2<Float>) -> Float { simd_length_squared(x) }
@inlinable @inline(__always) public func length(_ x: SIMD2<Float>) -> Float { simd_length(x) }
@inlinable @inline(__always) public func distance_squared(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> Float { simd_distance_squared(x, y) }
@inlinable @inline(__always) public func distance(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> Float { simd_distance(x, y) }
@inlinable @inline(__always) public func normalize(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_normalize(x) }
@inlinable @inline(__always) public func min(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD2<Float> { simd_min(x, y) }
@inlinable @inline(__always) public func max(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD2<Float> { simd_max(x, y) }
@inlinable @inline(__always) public func abs(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_abs(x) }
@inlinable @inline(__always) public func clamp(_ x: SIMD2<Float>, min: SIMD2<Float>, max: SIMD2<Float>) -> SIMD2<Float> { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func clamp(_ x: SIMD2<Float>, min: Float, max: Float) -> SIMD2<Float> { simd_clamp(x, SIMD2<Float>(repeating: min), SIMD2<Float>(repeating: max)) }
@inlinable @inline(__always) public func mix(_ x: SIMD2<Float>, _ y: SIMD2<Float>, t: SIMD2<Float>) -> SIMD2<Float> { simd_mix(x, y, t) }
@inlinable @inline(__always) public func mix(_ x: SIMD2<Float>, _ y: SIMD2<Float>, t: Float) -> SIMD2<Float> { x + (y - x) * t }
@inlinable @inline(__always) public func sign(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: SIMD2<Float>) -> SIMD2<Float> { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: SIMD2<Float>, edge: SIMD2<Float>) -> SIMD2<Float> { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD2<Float>, edge0: SIMD2<Float>, edge1: SIMD2<Float>) -> SIMD2<Float> { simd_smoothstep(edge0, edge1, x) }
@inlinable @inline(__always) public func reduce_add(_ x: SIMD2<Float>) -> Float { simd_reduce_add(x) }
@inlinable @inline(__always) public func reduce_min(_ x: SIMD2<Float>) -> Float { simd_reduce_min(x) }
@inlinable @inline(__always) public func reduce_max(_ x: SIMD2<Float>) -> Float { simd_reduce_max(x) }
@inlinable @inline(__always) public func project(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD2<Float> { simd_project(x, y) }
@inlinable @inline(__always) public func reflect(_ x: SIMD2<Float>, n: SIMD2<Float>) -> SIMD2<Float> { simd_reflect(x, n) }
@inlinable @inline(__always) public func refract(_ x: SIMD2<Float>, n: SIMD2<Float>, eta: Float) -> SIMD2<Float> { simd_refract(x, n, eta) }

// MARK: SIMD3<Float>

@inlinable @inline(__always) public func simd_dot(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> Float { sd_dot_float3(x, y) }
@inlinable @inline(__always) public func simd_length_squared(_ x: SIMD3<Float>) -> Float { sd_dot_float3(x, x) }
@inlinable @inline(__always) public func simd_length(_ x: SIMD3<Float>) -> Float { sd_dot_float3(x, x).squareRoot() }
@inlinable @inline(__always) public func simd_distance_squared(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> Float { simd_length_squared(x - y) }
@inlinable @inline(__always) public func simd_distance(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> Float { simd_length(x - y) }
@inlinable @inline(__always) public func simd_normalize(_ x: SIMD3<Float>) -> SIMD3<Float> { sd_normalize_float3(x) }
@inlinable @inline(__always) public func simd_min(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { sd_min_sd_float3(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { sd_max_sd_float3(x, y) }
@inlinable @inline(__always) public func simd_abs(_ x: SIMD3<Float>) -> SIMD3<Float> { sd_abs_sd_float3(x) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD3<Float>, _ min: SIMD3<Float>, _ max: SIMD3<Float>) -> SIMD3<Float> { sd_min_sd_float3(sd_max_sd_float3(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: SIMD3<Float>, _ y: SIMD3<Float>, _ t: SIMD3<Float>) -> SIMD3<Float> { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: SIMD3<Float>) -> SIMD3<Float> { sd_sign_sd_float3(x) }
@inlinable @inline(__always) public func simd_recip(_ x: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(repeating: 1) / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: SIMD3<Float>) -> SIMD3<Float> { SIMD3<Float>(repeating: 1) / sd_sqrt_sd_float3(x) }
@inlinable @inline(__always) public func simd_fract(_ x: SIMD3<Float>) -> SIMD3<Float> { sd_min_sd_float3(x - sd_floor_sd_float3(x), SIMD3<Float>(repeating: 0x1.fffffep-1)) }
@inlinable @inline(__always) public func simd_step(_ edge: SIMD3<Float>, _ x: SIMD3<Float>) -> SIMD3<Float> { sd_step_sd_float3(edge, x) }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: SIMD3<Float>, _ edge1: SIMD3<Float>, _ x: SIMD3<Float>) -> SIMD3<Float> {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), .zero, SIMD3<Float>(repeating: 1))
  return t * t * (SIMD3<Float>(repeating: 3) - t * 2)
}
@inlinable @inline(__always) public func simd_reduce_add(_ x: SIMD3<Float>) -> Float { x.x + x.y + x.z }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD3<Float>) -> Float { simd_min(simd_min(x.x, x.y), x.z) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD3<Float>) -> Float { simd_max(simd_max(x.x, x.y), x.z) }
@inlinable @inline(__always) public func simd_project(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { y * (simd_dot(x, y) / simd_dot(y, y)) }
@inlinable @inline(__always) public func simd_reflect(_ x: SIMD3<Float>, _ n: SIMD3<Float>) -> SIMD3<Float> { x - n * (2 * simd_dot(x, n)) }
@inlinable @inline(__always) public func simd_refract(_ x: SIMD3<Float>, _ n: SIMD3<Float>, _ eta: Float) -> SIMD3<Float> {
  let cosine = simd_dot(x, n), k = 1 - eta * eta * (1 - cosine * cosine)
  return k >= 0 ? x * eta - n * (eta * cosine + k.squareRoot()) : .zero
}
@inlinable @inline(__always) public func simd_floor(_ x: SIMD3<Float>) -> SIMD3<Float> { sd_floor_sd_float3(x) }
@inlinable @inline(__always) public func simd_ceil(_ x: SIMD3<Float>) -> SIMD3<Float> { sd_ceil_sd_float3(x) }
@inlinable @inline(__always) public func floor(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_floor(x) }
@inlinable @inline(__always) public func ceil(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_ceil(x) }
@inlinable @inline(__always) public func dot(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> Float { simd_dot(x, y) }
@inlinable @inline(__always) public func length_squared(_ x: SIMD3<Float>) -> Float { simd_length_squared(x) }
@inlinable @inline(__always) public func length(_ x: SIMD3<Float>) -> Float { simd_length(x) }
@inlinable @inline(__always) public func distance_squared(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> Float { simd_distance_squared(x, y) }
@inlinable @inline(__always) public func distance(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> Float { simd_distance(x, y) }
@inlinable @inline(__always) public func normalize(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_normalize(x) }
@inlinable @inline(__always) public func min(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { simd_min(x, y) }
@inlinable @inline(__always) public func max(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { simd_max(x, y) }
@inlinable @inline(__always) public func abs(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_abs(x) }
@inlinable @inline(__always) public func clamp(_ x: SIMD3<Float>, min: SIMD3<Float>, max: SIMD3<Float>) -> SIMD3<Float> { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func clamp(_ x: SIMD3<Float>, min: Float, max: Float) -> SIMD3<Float> { simd_clamp(x, SIMD3<Float>(repeating: min), SIMD3<Float>(repeating: max)) }
@inlinable @inline(__always) public func mix(_ x: SIMD3<Float>, _ y: SIMD3<Float>, t: SIMD3<Float>) -> SIMD3<Float> { simd_mix(x, y, t) }
@inlinable @inline(__always) public func mix(_ x: SIMD3<Float>, _ y: SIMD3<Float>, t: Float) -> SIMD3<Float> { x + (y - x) * t }
@inlinable @inline(__always) public func sign(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: SIMD3<Float>) -> SIMD3<Float> { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: SIMD3<Float>, edge: SIMD3<Float>) -> SIMD3<Float> { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD3<Float>, edge0: SIMD3<Float>, edge1: SIMD3<Float>) -> SIMD3<Float> { simd_smoothstep(edge0, edge1, x) }
@inlinable @inline(__always) public func reduce_add(_ x: SIMD3<Float>) -> Float { simd_reduce_add(x) }
@inlinable @inline(__always) public func reduce_min(_ x: SIMD3<Float>) -> Float { simd_reduce_min(x) }
@inlinable @inline(__always) public func reduce_max(_ x: SIMD3<Float>) -> Float { simd_reduce_max(x) }
@inlinable @inline(__always) public func project(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { simd_project(x, y) }
@inlinable @inline(__always) public func reflect(_ x: SIMD3<Float>, n: SIMD3<Float>) -> SIMD3<Float> { simd_reflect(x, n) }
@inlinable @inline(__always) public func refract(_ x: SIMD3<Float>, n: SIMD3<Float>, eta: Float) -> SIMD3<Float> { simd_refract(x, n, eta) }

// MARK: SIMD4<Float>

@inlinable @inline(__always) public func simd_dot(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> Float { sd_dot_float4(x, y) }
@inlinable @inline(__always) public func simd_length_squared(_ x: SIMD4<Float>) -> Float { sd_dot_float4(x, x) }
@inlinable @inline(__always) public func simd_length(_ x: SIMD4<Float>) -> Float { sd_dot_float4(x, x).squareRoot() }
@inlinable @inline(__always) public func simd_distance_squared(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> Float { simd_length_squared(x - y) }
@inlinable @inline(__always) public func simd_distance(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> Float { simd_length(x - y) }
@inlinable @inline(__always) public func simd_normalize(_ x: SIMD4<Float>) -> SIMD4<Float> { sd_normalize_float4(x) }
@inlinable @inline(__always) public func simd_min(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> SIMD4<Float> { sd_min_sd_float4(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> SIMD4<Float> { sd_max_sd_float4(x, y) }
@inlinable @inline(__always) public func simd_abs(_ x: SIMD4<Float>) -> SIMD4<Float> { sd_abs_sd_float4(x) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD4<Float>, _ min: SIMD4<Float>, _ max: SIMD4<Float>) -> SIMD4<Float> { sd_min_sd_float4(sd_max_sd_float4(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: SIMD4<Float>, _ y: SIMD4<Float>, _ t: SIMD4<Float>) -> SIMD4<Float> { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: SIMD4<Float>) -> SIMD4<Float> { sd_sign_sd_float4(x) }
@inlinable @inline(__always) public func simd_recip(_ x: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(repeating: 1) / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: SIMD4<Float>) -> SIMD4<Float> { SIMD4<Float>(repeating: 1) / sd_sqrt_sd_float4(x) }
@inlinable @inline(__always) public func simd_fract(_ x: SIMD4<Float>) -> SIMD4<Float> { sd_min_sd_float4(x - sd_floor_sd_float4(x), SIMD4<Float>(repeating: 0x1.fffffep-1)) }
@inlinable @inline(__always) public func simd_step(_ edge: SIMD4<Float>, _ x: SIMD4<Float>) -> SIMD4<Float> { sd_step_sd_float4(edge, x) }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: SIMD4<Float>, _ edge1: SIMD4<Float>, _ x: SIMD4<Float>) -> SIMD4<Float> {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), .zero, SIMD4<Float>(repeating: 1))
  return t * t * (SIMD4<Float>(repeating: 3) - t * 2)
}
@inlinable @inline(__always) public func simd_reduce_add(_ x: SIMD4<Float>) -> Float { x.x + x.y + x.z + x.w }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD4<Float>) -> Float { simd_min(simd_min(x.x, x.y), simd_min(x.z, x.w)) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD4<Float>) -> Float { simd_max(simd_max(x.x, x.y), simd_max(x.z, x.w)) }
@inlinable @inline(__always) public func simd_project(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> SIMD4<Float> { y * (simd_dot(x, y) / simd_dot(y, y)) }
@inlinable @inline(__always) public func simd_reflect(_ x: SIMD4<Float>, _ n: SIMD4<Float>) -> SIMD4<Float> { x - n * (2 * simd_dot(x, n)) }
@inlinable @inline(__always) public func simd_refract(_ x: SIMD4<Float>, _ n: SIMD4<Float>, _ eta: Float) -> SIMD4<Float> {
  let cosine = simd_dot(x, n), k = 1 - eta * eta * (1 - cosine * cosine)
  return k >= 0 ? x * eta - n * (eta * cosine + k.squareRoot()) : .zero
}
@inlinable @inline(__always) public func simd_floor(_ x: SIMD4<Float>) -> SIMD4<Float> { sd_floor_sd_float4(x) }
@inlinable @inline(__always) public func simd_ceil(_ x: SIMD4<Float>) -> SIMD4<Float> { sd_ceil_sd_float4(x) }
@inlinable @inline(__always) public func floor(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_floor(x) }
@inlinable @inline(__always) public func ceil(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_ceil(x) }
@inlinable @inline(__always) public func dot(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> Float { simd_dot(x, y) }
@inlinable @inline(__always) public func length_squared(_ x: SIMD4<Float>) -> Float { simd_length_squared(x) }
@inlinable @inline(__always) public func length(_ x: SIMD4<Float>) -> Float { simd_length(x) }
@inlinable @inline(__always) public func distance_squared(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> Float { simd_distance_squared(x, y) }
@inlinable @inline(__always) public func distance(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> Float { simd_distance(x, y) }
@inlinable @inline(__always) public func normalize(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_normalize(x) }
@inlinable @inline(__always) public func min(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> SIMD4<Float> { simd_min(x, y) }
@inlinable @inline(__always) public func max(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> SIMD4<Float> { simd_max(x, y) }
@inlinable @inline(__always) public func abs(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_abs(x) }
@inlinable @inline(__always) public func clamp(_ x: SIMD4<Float>, min: SIMD4<Float>, max: SIMD4<Float>) -> SIMD4<Float> { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func clamp(_ x: SIMD4<Float>, min: Float, max: Float) -> SIMD4<Float> { simd_clamp(x, SIMD4<Float>(repeating: min), SIMD4<Float>(repeating: max)) }
@inlinable @inline(__always) public func mix(_ x: SIMD4<Float>, _ y: SIMD4<Float>, t: SIMD4<Float>) -> SIMD4<Float> { simd_mix(x, y, t) }
@inlinable @inline(__always) public func mix(_ x: SIMD4<Float>, _ y: SIMD4<Float>, t: Float) -> SIMD4<Float> { x + (y - x) * t }
@inlinable @inline(__always) public func sign(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: SIMD4<Float>) -> SIMD4<Float> { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: SIMD4<Float>, edge: SIMD4<Float>) -> SIMD4<Float> { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD4<Float>, edge0: SIMD4<Float>, edge1: SIMD4<Float>) -> SIMD4<Float> { simd_smoothstep(edge0, edge1, x) }
@inlinable @inline(__always) public func reduce_add(_ x: SIMD4<Float>) -> Float { simd_reduce_add(x) }
@inlinable @inline(__always) public func reduce_min(_ x: SIMD4<Float>) -> Float { simd_reduce_min(x) }
@inlinable @inline(__always) public func reduce_max(_ x: SIMD4<Float>) -> Float { simd_reduce_max(x) }
@inlinable @inline(__always) public func project(_ x: SIMD4<Float>, _ y: SIMD4<Float>) -> SIMD4<Float> { simd_project(x, y) }
@inlinable @inline(__always) public func reflect(_ x: SIMD4<Float>, n: SIMD4<Float>) -> SIMD4<Float> { simd_reflect(x, n) }
@inlinable @inline(__always) public func refract(_ x: SIMD4<Float>, n: SIMD4<Float>, eta: Float) -> SIMD4<Float> { simd_refract(x, n, eta) }

@inlinable @inline(__always) public func simd_cross(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { sd_cross_float3(x, y) }
@inlinable @inline(__always) public func simd_cross(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD3<Float> { SIMD3<Float>(0, 0, x.x * y.y - x.y * y.x) }
@inlinable @inline(__always) public func cross(_ x: SIMD3<Float>, _ y: SIMD3<Float>) -> SIMD3<Float> { sd_cross_float3(x, y) }
@inlinable @inline(__always) public func cross(_ x: SIMD2<Float>, _ y: SIMD2<Float>) -> SIMD3<Float> { simd_cross(x, y) }

// MARK: Double scalars

@inlinable @inline(__always) public func simd_min(_ x: Double, _ y: Double) -> Double { x < y || y != y ? x : y }
@inlinable @inline(__always) public func simd_max(_ x: Double, _ y: Double) -> Double { x > y || y != y ? x : y }
@inlinable @inline(__always) public func simd_abs(_ x: Double) -> Double { x.magnitude }
@inlinable @inline(__always) public func simd_clamp(_ x: Double, _ min: Double, _ max: Double) -> Double { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: Double, _ y: Double, _ t: Double) -> Double { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: Double) -> Double { x > 0 ? 1 : x < 0 ? -1 : 0 }
@inlinable @inline(__always) public func simd_recip(_ x: Double) -> Double { 1 / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: Double) -> Double { 1 / x.squareRoot() }
@inlinable @inline(__always) public func simd_fract(_ x: Double) -> Double { simd_min(x - x.rounded(.down), 0x1.fffffffffffffp-1) }
@inlinable @inline(__always) public func simd_step(_ edge: Double, _ x: Double) -> Double { x < edge ? 0 : 1 }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: Double, _ edge1: Double, _ x: Double) -> Double {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), 0, 1)
  return t * t * (3 - 2 * t)
}
@inlinable @inline(__always) public func clamp(_ x: Double, min: Double, max: Double) -> Double { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func mix(_ x: Double, _ y: Double, t: Double) -> Double { simd_mix(x, y, t) }
@inlinable @inline(__always) public func sign(_ x: Double) -> Double { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: Double) -> Double { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: Double) -> Double { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: Double) -> Double { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: Double, edge: Double) -> Double { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: Double, edge0: Double, edge1: Double) -> Double { simd_smoothstep(edge0, edge1, x) }

// MARK: SIMD2<Double>

@inlinable @inline(__always) public func simd_dot(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> Double { sd_dot_double2(x, y) }
@inlinable @inline(__always) public func simd_length_squared(_ x: SIMD2<Double>) -> Double { sd_dot_double2(x, x) }
@inlinable @inline(__always) public func simd_length(_ x: SIMD2<Double>) -> Double { sd_dot_double2(x, x).squareRoot() }
@inlinable @inline(__always) public func simd_distance_squared(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> Double { simd_length_squared(x - y) }
@inlinable @inline(__always) public func simd_distance(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> Double { simd_length(x - y) }
@inlinable @inline(__always) public func simd_normalize(_ x: SIMD2<Double>) -> SIMD2<Double> { sd_normalize_double2(x) }
@inlinable @inline(__always) public func simd_min(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD2<Double> { sd_min_sd_double2(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD2<Double> { sd_max_sd_double2(x, y) }
@inlinable @inline(__always) public func simd_abs(_ x: SIMD2<Double>) -> SIMD2<Double> { sd_abs_sd_double2(x) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD2<Double>, _ min: SIMD2<Double>, _ max: SIMD2<Double>) -> SIMD2<Double> { sd_min_sd_double2(sd_max_sd_double2(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: SIMD2<Double>, _ y: SIMD2<Double>, _ t: SIMD2<Double>) -> SIMD2<Double> { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: SIMD2<Double>) -> SIMD2<Double> { sd_sign_sd_double2(x) }
@inlinable @inline(__always) public func simd_recip(_ x: SIMD2<Double>) -> SIMD2<Double> { SIMD2<Double>(repeating: 1) / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: SIMD2<Double>) -> SIMD2<Double> { SIMD2<Double>(repeating: 1) / sd_sqrt_sd_double2(x) }
@inlinable @inline(__always) public func simd_fract(_ x: SIMD2<Double>) -> SIMD2<Double> { sd_min_sd_double2(x - sd_floor_sd_double2(x), SIMD2<Double>(repeating: 0x1.fffffffffffffp-1)) }
@inlinable @inline(__always) public func simd_step(_ edge: SIMD2<Double>, _ x: SIMD2<Double>) -> SIMD2<Double> { sd_step_sd_double2(edge, x) }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: SIMD2<Double>, _ edge1: SIMD2<Double>, _ x: SIMD2<Double>) -> SIMD2<Double> {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), .zero, SIMD2<Double>(repeating: 1))
  return t * t * (SIMD2<Double>(repeating: 3) - t * 2)
}
@inlinable @inline(__always) public func simd_reduce_add(_ x: SIMD2<Double>) -> Double { x.x + x.y }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD2<Double>) -> Double { simd_min(x.x, x.y) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD2<Double>) -> Double { simd_max(x.x, x.y) }
@inlinable @inline(__always) public func simd_project(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD2<Double> { y * (simd_dot(x, y) / simd_dot(y, y)) }
@inlinable @inline(__always) public func simd_reflect(_ x: SIMD2<Double>, _ n: SIMD2<Double>) -> SIMD2<Double> { x - n * (2 * simd_dot(x, n)) }
@inlinable @inline(__always) public func simd_refract(_ x: SIMD2<Double>, _ n: SIMD2<Double>, _ eta: Double) -> SIMD2<Double> {
  let cosine = simd_dot(x, n), k = 1 - eta * eta * (1 - cosine * cosine)
  return k >= 0 ? x * eta - n * (eta * cosine + k.squareRoot()) : .zero
}
@inlinable @inline(__always) public func simd_floor(_ x: SIMD2<Double>) -> SIMD2<Double> { sd_floor_sd_double2(x) }
@inlinable @inline(__always) public func simd_ceil(_ x: SIMD2<Double>) -> SIMD2<Double> { sd_ceil_sd_double2(x) }
@inlinable @inline(__always) public func floor(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_floor(x) }
@inlinable @inline(__always) public func ceil(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_ceil(x) }
@inlinable @inline(__always) public func dot(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> Double { simd_dot(x, y) }
@inlinable @inline(__always) public func length_squared(_ x: SIMD2<Double>) -> Double { simd_length_squared(x) }
@inlinable @inline(__always) public func length(_ x: SIMD2<Double>) -> Double { simd_length(x) }
@inlinable @inline(__always) public func distance_squared(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> Double { simd_distance_squared(x, y) }
@inlinable @inline(__always) public func distance(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> Double { simd_distance(x, y) }
@inlinable @inline(__always) public func normalize(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_normalize(x) }
@inlinable @inline(__always) public func min(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD2<Double> { simd_min(x, y) }
@inlinable @inline(__always) public func max(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD2<Double> { simd_max(x, y) }
@inlinable @inline(__always) public func abs(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_abs(x) }
@inlinable @inline(__always) public func clamp(_ x: SIMD2<Double>, min: SIMD2<Double>, max: SIMD2<Double>) -> SIMD2<Double> { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func clamp(_ x: SIMD2<Double>, min: Double, max: Double) -> SIMD2<Double> { simd_clamp(x, SIMD2<Double>(repeating: min), SIMD2<Double>(repeating: max)) }
@inlinable @inline(__always) public func mix(_ x: SIMD2<Double>, _ y: SIMD2<Double>, t: SIMD2<Double>) -> SIMD2<Double> { simd_mix(x, y, t) }
@inlinable @inline(__always) public func mix(_ x: SIMD2<Double>, _ y: SIMD2<Double>, t: Double) -> SIMD2<Double> { x + (y - x) * t }
@inlinable @inline(__always) public func sign(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: SIMD2<Double>) -> SIMD2<Double> { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: SIMD2<Double>, edge: SIMD2<Double>) -> SIMD2<Double> { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD2<Double>, edge0: SIMD2<Double>, edge1: SIMD2<Double>) -> SIMD2<Double> { simd_smoothstep(edge0, edge1, x) }
@inlinable @inline(__always) public func reduce_add(_ x: SIMD2<Double>) -> Double { simd_reduce_add(x) }
@inlinable @inline(__always) public func reduce_min(_ x: SIMD2<Double>) -> Double { simd_reduce_min(x) }
@inlinable @inline(__always) public func reduce_max(_ x: SIMD2<Double>) -> Double { simd_reduce_max(x) }
@inlinable @inline(__always) public func project(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD2<Double> { simd_project(x, y) }
@inlinable @inline(__always) public func reflect(_ x: SIMD2<Double>, n: SIMD2<Double>) -> SIMD2<Double> { simd_reflect(x, n) }
@inlinable @inline(__always) public func refract(_ x: SIMD2<Double>, n: SIMD2<Double>, eta: Double) -> SIMD2<Double> { simd_refract(x, n, eta) }

// MARK: SIMD3<Double>

@inlinable @inline(__always) public func simd_dot(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> Double { sd_dot_double3(x, y) }
@inlinable @inline(__always) public func simd_length_squared(_ x: SIMD3<Double>) -> Double { sd_dot_double3(x, x) }
@inlinable @inline(__always) public func simd_length(_ x: SIMD3<Double>) -> Double { sd_dot_double3(x, x).squareRoot() }
@inlinable @inline(__always) public func simd_distance_squared(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> Double { simd_length_squared(x - y) }
@inlinable @inline(__always) public func simd_distance(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> Double { simd_length(x - y) }
@inlinable @inline(__always) public func simd_normalize(_ x: SIMD3<Double>) -> SIMD3<Double> { sd_normalize_double3(x) }
@inlinable @inline(__always) public func simd_min(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { sd_min_sd_double3(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { sd_max_sd_double3(x, y) }
@inlinable @inline(__always) public func simd_abs(_ x: SIMD3<Double>) -> SIMD3<Double> { sd_abs_sd_double3(x) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD3<Double>, _ min: SIMD3<Double>, _ max: SIMD3<Double>) -> SIMD3<Double> { sd_min_sd_double3(sd_max_sd_double3(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: SIMD3<Double>, _ y: SIMD3<Double>, _ t: SIMD3<Double>) -> SIMD3<Double> { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: SIMD3<Double>) -> SIMD3<Double> { sd_sign_sd_double3(x) }
@inlinable @inline(__always) public func simd_recip(_ x: SIMD3<Double>) -> SIMD3<Double> { SIMD3<Double>(repeating: 1) / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: SIMD3<Double>) -> SIMD3<Double> { SIMD3<Double>(repeating: 1) / sd_sqrt_sd_double3(x) }
@inlinable @inline(__always) public func simd_fract(_ x: SIMD3<Double>) -> SIMD3<Double> { sd_min_sd_double3(x - sd_floor_sd_double3(x), SIMD3<Double>(repeating: 0x1.fffffffffffffp-1)) }
@inlinable @inline(__always) public func simd_step(_ edge: SIMD3<Double>, _ x: SIMD3<Double>) -> SIMD3<Double> { sd_step_sd_double3(edge, x) }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: SIMD3<Double>, _ edge1: SIMD3<Double>, _ x: SIMD3<Double>) -> SIMD3<Double> {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), .zero, SIMD3<Double>(repeating: 1))
  return t * t * (SIMD3<Double>(repeating: 3) - t * 2)
}
@inlinable @inline(__always) public func simd_reduce_add(_ x: SIMD3<Double>) -> Double { x.x + x.y + x.z }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD3<Double>) -> Double { simd_min(simd_min(x.x, x.y), x.z) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD3<Double>) -> Double { simd_max(simd_max(x.x, x.y), x.z) }
@inlinable @inline(__always) public func simd_project(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { y * (simd_dot(x, y) / simd_dot(y, y)) }
@inlinable @inline(__always) public func simd_reflect(_ x: SIMD3<Double>, _ n: SIMD3<Double>) -> SIMD3<Double> { x - n * (2 * simd_dot(x, n)) }
@inlinable @inline(__always) public func simd_refract(_ x: SIMD3<Double>, _ n: SIMD3<Double>, _ eta: Double) -> SIMD3<Double> {
  let cosine = simd_dot(x, n), k = 1 - eta * eta * (1 - cosine * cosine)
  return k >= 0 ? x * eta - n * (eta * cosine + k.squareRoot()) : .zero
}
@inlinable @inline(__always) public func simd_floor(_ x: SIMD3<Double>) -> SIMD3<Double> { sd_floor_sd_double3(x) }
@inlinable @inline(__always) public func simd_ceil(_ x: SIMD3<Double>) -> SIMD3<Double> { sd_ceil_sd_double3(x) }
@inlinable @inline(__always) public func floor(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_floor(x) }
@inlinable @inline(__always) public func ceil(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_ceil(x) }
@inlinable @inline(__always) public func dot(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> Double { simd_dot(x, y) }
@inlinable @inline(__always) public func length_squared(_ x: SIMD3<Double>) -> Double { simd_length_squared(x) }
@inlinable @inline(__always) public func length(_ x: SIMD3<Double>) -> Double { simd_length(x) }
@inlinable @inline(__always) public func distance_squared(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> Double { simd_distance_squared(x, y) }
@inlinable @inline(__always) public func distance(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> Double { simd_distance(x, y) }
@inlinable @inline(__always) public func normalize(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_normalize(x) }
@inlinable @inline(__always) public func min(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { simd_min(x, y) }
@inlinable @inline(__always) public func max(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { simd_max(x, y) }
@inlinable @inline(__always) public func abs(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_abs(x) }
@inlinable @inline(__always) public func clamp(_ x: SIMD3<Double>, min: SIMD3<Double>, max: SIMD3<Double>) -> SIMD3<Double> { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func clamp(_ x: SIMD3<Double>, min: Double, max: Double) -> SIMD3<Double> { simd_clamp(x, SIMD3<Double>(repeating: min), SIMD3<Double>(repeating: max)) }
@inlinable @inline(__always) public func mix(_ x: SIMD3<Double>, _ y: SIMD3<Double>, t: SIMD3<Double>) -> SIMD3<Double> { simd_mix(x, y, t) }
@inlinable @inline(__always) public func mix(_ x: SIMD3<Double>, _ y: SIMD3<Double>, t: Double) -> SIMD3<Double> { x + (y - x) * t }
@inlinable @inline(__always) public func sign(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: SIMD3<Double>) -> SIMD3<Double> { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: SIMD3<Double>, edge: SIMD3<Double>) -> SIMD3<Double> { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD3<Double>, edge0: SIMD3<Double>, edge1: SIMD3<Double>) -> SIMD3<Double> { simd_smoothstep(edge0, edge1, x) }
@inlinable @inline(__always) public func reduce_add(_ x: SIMD3<Double>) -> Double { simd_reduce_add(x) }
@inlinable @inline(__always) public func reduce_min(_ x: SIMD3<Double>) -> Double { simd_reduce_min(x) }
@inlinable @inline(__always) public func reduce_max(_ x: SIMD3<Double>) -> Double { simd_reduce_max(x) }
@inlinable @inline(__always) public func project(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { simd_project(x, y) }
@inlinable @inline(__always) public func reflect(_ x: SIMD3<Double>, n: SIMD3<Double>) -> SIMD3<Double> { simd_reflect(x, n) }
@inlinable @inline(__always) public func refract(_ x: SIMD3<Double>, n: SIMD3<Double>, eta: Double) -> SIMD3<Double> { simd_refract(x, n, eta) }

// MARK: SIMD4<Double>

@inlinable @inline(__always) public func simd_dot(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> Double { sd_dot_double4(x, y) }
@inlinable @inline(__always) public func simd_length_squared(_ x: SIMD4<Double>) -> Double { sd_dot_double4(x, x) }
@inlinable @inline(__always) public func simd_length(_ x: SIMD4<Double>) -> Double { sd_dot_double4(x, x).squareRoot() }
@inlinable @inline(__always) public func simd_distance_squared(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> Double { simd_length_squared(x - y) }
@inlinable @inline(__always) public func simd_distance(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> Double { simd_length(x - y) }
@inlinable @inline(__always) public func simd_normalize(_ x: SIMD4<Double>) -> SIMD4<Double> { sd_normalize_double4(x) }
@inlinable @inline(__always) public func simd_min(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> SIMD4<Double> { sd_min_sd_double4(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> SIMD4<Double> { sd_max_sd_double4(x, y) }
@inlinable @inline(__always) public func simd_abs(_ x: SIMD4<Double>) -> SIMD4<Double> { sd_abs_sd_double4(x) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD4<Double>, _ min: SIMD4<Double>, _ max: SIMD4<Double>) -> SIMD4<Double> { sd_min_sd_double4(sd_max_sd_double4(x, min), max) }
@inlinable @inline(__always) public func simd_mix(_ x: SIMD4<Double>, _ y: SIMD4<Double>, _ t: SIMD4<Double>) -> SIMD4<Double> { x + t * (y - x) }
@inlinable @inline(__always) public func simd_sign(_ x: SIMD4<Double>) -> SIMD4<Double> { sd_sign_sd_double4(x) }
@inlinable @inline(__always) public func simd_recip(_ x: SIMD4<Double>) -> SIMD4<Double> { SIMD4<Double>(repeating: 1) / x }
@inlinable @inline(__always) public func simd_rsqrt(_ x: SIMD4<Double>) -> SIMD4<Double> { SIMD4<Double>(repeating: 1) / sd_sqrt_sd_double4(x) }
@inlinable @inline(__always) public func simd_fract(_ x: SIMD4<Double>) -> SIMD4<Double> { sd_min_sd_double4(x - sd_floor_sd_double4(x), SIMD4<Double>(repeating: 0x1.fffffffffffffp-1)) }
@inlinable @inline(__always) public func simd_step(_ edge: SIMD4<Double>, _ x: SIMD4<Double>) -> SIMD4<Double> { sd_step_sd_double4(edge, x) }
@inlinable @inline(__always) public func simd_smoothstep(_ edge0: SIMD4<Double>, _ edge1: SIMD4<Double>, _ x: SIMD4<Double>) -> SIMD4<Double> {
  let t = simd_clamp((x - edge0) / (edge1 - edge0), .zero, SIMD4<Double>(repeating: 1))
  return t * t * (SIMD4<Double>(repeating: 3) - t * 2)
}
@inlinable @inline(__always) public func simd_reduce_add(_ x: SIMD4<Double>) -> Double { x.x + x.y + x.z + x.w }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD4<Double>) -> Double { simd_min(simd_min(x.x, x.y), simd_min(x.z, x.w)) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD4<Double>) -> Double { simd_max(simd_max(x.x, x.y), simd_max(x.z, x.w)) }
@inlinable @inline(__always) public func simd_project(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> SIMD4<Double> { y * (simd_dot(x, y) / simd_dot(y, y)) }
@inlinable @inline(__always) public func simd_reflect(_ x: SIMD4<Double>, _ n: SIMD4<Double>) -> SIMD4<Double> { x - n * (2 * simd_dot(x, n)) }
@inlinable @inline(__always) public func simd_refract(_ x: SIMD4<Double>, _ n: SIMD4<Double>, _ eta: Double) -> SIMD4<Double> {
  let cosine = simd_dot(x, n), k = 1 - eta * eta * (1 - cosine * cosine)
  return k >= 0 ? x * eta - n * (eta * cosine + k.squareRoot()) : .zero
}
@inlinable @inline(__always) public func simd_floor(_ x: SIMD4<Double>) -> SIMD4<Double> { sd_floor_sd_double4(x) }
@inlinable @inline(__always) public func simd_ceil(_ x: SIMD4<Double>) -> SIMD4<Double> { sd_ceil_sd_double4(x) }
@inlinable @inline(__always) public func floor(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_floor(x) }
@inlinable @inline(__always) public func ceil(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_ceil(x) }
@inlinable @inline(__always) public func dot(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> Double { simd_dot(x, y) }
@inlinable @inline(__always) public func length_squared(_ x: SIMD4<Double>) -> Double { simd_length_squared(x) }
@inlinable @inline(__always) public func length(_ x: SIMD4<Double>) -> Double { simd_length(x) }
@inlinable @inline(__always) public func distance_squared(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> Double { simd_distance_squared(x, y) }
@inlinable @inline(__always) public func distance(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> Double { simd_distance(x, y) }
@inlinable @inline(__always) public func normalize(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_normalize(x) }
@inlinable @inline(__always) public func min(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> SIMD4<Double> { simd_min(x, y) }
@inlinable @inline(__always) public func max(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> SIMD4<Double> { simd_max(x, y) }
@inlinable @inline(__always) public func abs(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_abs(x) }
@inlinable @inline(__always) public func clamp(_ x: SIMD4<Double>, min: SIMD4<Double>, max: SIMD4<Double>) -> SIMD4<Double> { simd_clamp(x, min, max) }
@inlinable @inline(__always) public func clamp(_ x: SIMD4<Double>, min: Double, max: Double) -> SIMD4<Double> { simd_clamp(x, SIMD4<Double>(repeating: min), SIMD4<Double>(repeating: max)) }
@inlinable @inline(__always) public func mix(_ x: SIMD4<Double>, _ y: SIMD4<Double>, t: SIMD4<Double>) -> SIMD4<Double> { simd_mix(x, y, t) }
@inlinable @inline(__always) public func mix(_ x: SIMD4<Double>, _ y: SIMD4<Double>, t: Double) -> SIMD4<Double> { x + (y - x) * t }
@inlinable @inline(__always) public func sign(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_sign(x) }
@inlinable @inline(__always) public func recip(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_recip(x) }
@inlinable @inline(__always) public func rsqrt(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_rsqrt(x) }
@inlinable @inline(__always) public func fract(_ x: SIMD4<Double>) -> SIMD4<Double> { simd_fract(x) }
@inlinable @inline(__always) public func step(_ x: SIMD4<Double>, edge: SIMD4<Double>) -> SIMD4<Double> { simd_step(edge, x) }
@inlinable @inline(__always) public func smoothstep(_ x: SIMD4<Double>, edge0: SIMD4<Double>, edge1: SIMD4<Double>) -> SIMD4<Double> { simd_smoothstep(edge0, edge1, x) }
@inlinable @inline(__always) public func reduce_add(_ x: SIMD4<Double>) -> Double { simd_reduce_add(x) }
@inlinable @inline(__always) public func reduce_min(_ x: SIMD4<Double>) -> Double { simd_reduce_min(x) }
@inlinable @inline(__always) public func reduce_max(_ x: SIMD4<Double>) -> Double { simd_reduce_max(x) }
@inlinable @inline(__always) public func project(_ x: SIMD4<Double>, _ y: SIMD4<Double>) -> SIMD4<Double> { simd_project(x, y) }
@inlinable @inline(__always) public func reflect(_ x: SIMD4<Double>, n: SIMD4<Double>) -> SIMD4<Double> { simd_reflect(x, n) }
@inlinable @inline(__always) public func refract(_ x: SIMD4<Double>, n: SIMD4<Double>, eta: Double) -> SIMD4<Double> { simd_refract(x, n, eta) }

@inlinable @inline(__always) public func simd_cross(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { sd_cross_double3(x, y) }
@inlinable @inline(__always) public func simd_cross(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD3<Double> { SIMD3<Double>(0, 0, x.x * y.y - x.y * y.x) }
@inlinable @inline(__always) public func cross(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> { sd_cross_double3(x, y) }
@inlinable @inline(__always) public func cross(_ x: SIMD2<Double>, _ y: SIMD2<Double>) -> SIMD3<Double> { simd_cross(x, y) }

// MARK: Integers

@inlinable @inline(__always) public func simd_min(_ x: SIMD2<Int32>, _ y: SIMD2<Int32>) -> SIMD2<Int32> { sd_min_sd_int2(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD2<Int32>, _ y: SIMD2<Int32>) -> SIMD2<Int32> { sd_max_sd_int2(x, y) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD2<Int32>, _ min: SIMD2<Int32>, _ max: SIMD2<Int32>) -> SIMD2<Int32> { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD2<Int32>) -> Int32 { Swift.min(x.x, x.y) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD2<Int32>) -> Int32 { Swift.max(x.x, x.y) }

@inlinable @inline(__always) public func simd_min(_ x: SIMD3<Int32>, _ y: SIMD3<Int32>) -> SIMD3<Int32> { sd_min_sd_int3(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD3<Int32>, _ y: SIMD3<Int32>) -> SIMD3<Int32> { sd_max_sd_int3(x, y) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD3<Int32>, _ min: SIMD3<Int32>, _ max: SIMD3<Int32>) -> SIMD3<Int32> { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD3<Int32>) -> Int32 { Swift.min(x.x, x.y, x.z) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD3<Int32>) -> Int32 { Swift.max(x.x, x.y, x.z) }

@inlinable @inline(__always) public func simd_min(_ x: SIMD4<Int32>, _ y: SIMD4<Int32>) -> SIMD4<Int32> { sd_min_sd_int4(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD4<Int32>, _ y: SIMD4<Int32>) -> SIMD4<Int32> { sd_max_sd_int4(x, y) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD4<Int32>, _ min: SIMD4<Int32>, _ max: SIMD4<Int32>) -> SIMD4<Int32> { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD4<Int32>) -> Int32 { Swift.min(x.x, x.y, x.z, x.w) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD4<Int32>) -> Int32 { Swift.max(x.x, x.y, x.z, x.w) }

@inlinable @inline(__always) public func simd_min(_ x: SIMD2<UInt32>, _ y: SIMD2<UInt32>) -> SIMD2<UInt32> { sd_min_sd_uint2(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD2<UInt32>, _ y: SIMD2<UInt32>) -> SIMD2<UInt32> { sd_max_sd_uint2(x, y) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD2<UInt32>, _ min: SIMD2<UInt32>, _ max: SIMD2<UInt32>) -> SIMD2<UInt32> { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD2<UInt32>) -> UInt32 { Swift.min(x.x, x.y) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD2<UInt32>) -> UInt32 { Swift.max(x.x, x.y) }

@inlinable @inline(__always) public func simd_min(_ x: SIMD3<UInt32>, _ y: SIMD3<UInt32>) -> SIMD3<UInt32> { sd_min_sd_uint3(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD3<UInt32>, _ y: SIMD3<UInt32>) -> SIMD3<UInt32> { sd_max_sd_uint3(x, y) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD3<UInt32>, _ min: SIMD3<UInt32>, _ max: SIMD3<UInt32>) -> SIMD3<UInt32> { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD3<UInt32>) -> UInt32 { Swift.min(x.x, x.y, x.z) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD3<UInt32>) -> UInt32 { Swift.max(x.x, x.y, x.z) }

@inlinable @inline(__always) public func simd_min(_ x: SIMD4<UInt32>, _ y: SIMD4<UInt32>) -> SIMD4<UInt32> { sd_min_sd_uint4(x, y) }
@inlinable @inline(__always) public func simd_max(_ x: SIMD4<UInt32>, _ y: SIMD4<UInt32>) -> SIMD4<UInt32> { sd_max_sd_uint4(x, y) }
@inlinable @inline(__always) public func simd_clamp(_ x: SIMD4<UInt32>, _ min: SIMD4<UInt32>, _ max: SIMD4<UInt32>) -> SIMD4<UInt32> { simd_min(simd_max(x, min), max) }
@inlinable @inline(__always) public func simd_reduce_min(_ x: SIMD4<UInt32>) -> UInt32 { Swift.min(x.x, x.y, x.z, x.w) }
@inlinable @inline(__always) public func simd_reduce_max(_ x: SIMD4<UInt32>) -> UInt32 { Swift.max(x.x, x.y, x.z, x.w) }

// MARK: C names

public typealias simd_float2 = SIMD2<Float>
public typealias simd_float3 = SIMD3<Float>
public typealias simd_float4 = SIMD4<Float>
public typealias simd_double2 = SIMD2<Double>
public typealias simd_double3 = SIMD3<Double>
public typealias simd_double4 = SIMD4<Double>
public typealias simd_int2 = SIMD2<Int32>
public typealias simd_int3 = SIMD3<Int32>
public typealias simd_int4 = SIMD4<Int32>
public typealias simd_uint2 = SIMD2<UInt32>
public typealias simd_uint3 = SIMD3<UInt32>
public typealias simd_uint4 = SIMD4<UInt32>
public typealias simd_short2 = SIMD2<Int16>
public typealias simd_short3 = SIMD3<Int16>
public typealias simd_short4 = SIMD4<Int16>
public typealias simd_ushort2 = SIMD2<UInt16>
public typealias simd_ushort3 = SIMD3<UInt16>
public typealias simd_ushort4 = SIMD4<UInt16>
public typealias simd_char2 = SIMD2<Int8>
public typealias simd_char3 = SIMD3<Int8>
public typealias simd_char4 = SIMD4<Int8>
public typealias simd_uchar2 = SIMD2<UInt8>
public typealias simd_uchar3 = SIMD3<UInt8>
public typealias simd_uchar4 = SIMD4<UInt8>
public typealias simd_float1 = Float
public typealias simd_double1 = Double
