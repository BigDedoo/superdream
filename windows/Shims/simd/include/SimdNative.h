// Leaf vector operations for the simd module, written with Clang vector extensions so that they
// compile to single instructions and inline into Swift callers. Semantics follow Apple's <simd/simd.h>.
#pragma once
#define SD_FN static inline __attribute__((always_inline, const, nodebug))
typedef float sd_float2 __attribute__((ext_vector_type(2)));
typedef float sd_float3 __attribute__((ext_vector_type(3)));
typedef float sd_float4 __attribute__((ext_vector_type(4)));
typedef double sd_double2 __attribute__((ext_vector_type(2)));
typedef double sd_double3 __attribute__((ext_vector_type(3)));
typedef double sd_double4 __attribute__((ext_vector_type(4)));
typedef int sd_int2 __attribute__((ext_vector_type(2)));
typedef int sd_int3 __attribute__((ext_vector_type(3)));
typedef int sd_int4 __attribute__((ext_vector_type(4)));
typedef unsigned sd_uint2 __attribute__((ext_vector_type(2)));
typedef unsigned sd_uint3 __attribute__((ext_vector_type(3)));
typedef unsigned sd_uint4 __attribute__((ext_vector_type(4)));
// Swift's Int. `long` has only 32 bits on Windows, and Swift on Linux does not take `long long` for it.
#ifdef _WIN32
typedef long long sd_int;
#else
typedef long sd_int;
#endif
typedef sd_int sd_long2 __attribute__((ext_vector_type(2)));
typedef sd_int sd_long3 __attribute__((ext_vector_type(3)));
typedef sd_int sd_long4 __attribute__((ext_vector_type(4)));

// A NaN operand loses against a number, as fmin and fmax define.
#define SD_FLOATING(V, S, M) \
SD_FN V sd_min_##V(V a, V b) { M take = (a < b) | (b != b); return (V)((take & (M)a) | (~take & (M)b)); } \
SD_FN V sd_max_##V(V a, V b) { M take = (a > b) | (b != b); return (V)((take & (M)a) | (~take & (M)b)); } \
SD_FN V sd_abs_##V(V a) { return __builtin_elementwise_abs(a); } \
SD_FN V sd_floor_##V(V a) { return __builtin_elementwise_floor(a); } \
SD_FN V sd_ceil_##V(V a) { return __builtin_elementwise_ceil(a); } \
SD_FN V sd_sqrt_##V(V a) { return __builtin_elementwise_sqrt(a); } \
SD_FN V sd_sign_##V(V a) { M some = (a < 0) | (a > 0); return (V)(some & (M)__builtin_elementwise_copysign((V)(S)1, a)); } \
SD_FN V sd_step_##V(V edge, V a) { M on = ~(a < edge); return (V)(on & (M)(V)(S)1); }

#define SD_INTEGER(V) \
SD_FN V sd_min_##V(V a, V b) { return __builtin_elementwise_min(a, b); } \
SD_FN V sd_max_##V(V a, V b) { return __builtin_elementwise_max(a, b); }

SD_FLOATING(sd_float2, float, sd_int2)
SD_FLOATING(sd_float3, float, sd_int3)
SD_FLOATING(sd_float4, float, sd_int4)
SD_FLOATING(sd_double2, double, sd_long2)
SD_FLOATING(sd_double3, double, sd_long3)
SD_FLOATING(sd_double4, double, sd_long4)
SD_INTEGER(sd_int2)
SD_INTEGER(sd_int3)
SD_INTEGER(sd_int4)
SD_INTEGER(sd_uint2)
SD_INTEGER(sd_uint3)
SD_INTEGER(sd_uint4)

SD_FN float sd_dot_float2(sd_float2 a, sd_float2 b) { sd_float2 p = a * b; return p.x + p.y; }
SD_FN float sd_dot_float3(sd_float3 a, sd_float3 b) { sd_float3 p = a * b; return p.x + p.y + p.z; }
SD_FN float sd_dot_float4(sd_float4 a, sd_float4 b) { sd_float4 p = a * b; sd_float2 h = p.xy + p.zw; return h.x + h.y; }
SD_FN double sd_dot_double2(sd_double2 a, sd_double2 b) { sd_double2 p = a * b; return p.x + p.y; }
SD_FN double sd_dot_double3(sd_double3 a, sd_double3 b) { sd_double3 p = a * b; return p.x + p.y + p.z; }
SD_FN double sd_dot_double4(sd_double4 a, sd_double4 b) { sd_double4 p = a * b; return (p.x + p.z) + (p.y + p.w); }
SD_FN sd_float3 sd_cross_float3(sd_float3 a, sd_float3 b) { return (a.zxy * b - a * b.zxy).zxy; }
SD_FN sd_double3 sd_cross_double3(sd_double3 a, sd_double3 b) { return (a.zxy * b - a * b.zxy).zxy; }

#define SD_NORMALIZE(V, S) \
SD_FN sd_##V sd_normalize_##V(sd_##V a) { return a * ((S)1 / __builtin_elementwise_sqrt(sd_dot_##V(a, a))); }
SD_NORMALIZE(float2, float)
SD_NORMALIZE(float3, float)
SD_NORMALIZE(float4, float)
SD_NORMALIZE(double2, double)
SD_NORMALIZE(double3, double)
SD_NORMALIZE(double4, double)

// Column-major matrix times vector, and the Hamilton product and rotation of quaternions stored as (ix, iy, iz, r).
SD_FN sd_float3 sd_combine3(sd_float3 c0, sd_float3 c1, sd_float3 c2, sd_float3 v) { return c0 * v.x + c1 * v.y + c2 * v.z; }
SD_FN sd_float4 sd_combine4(sd_float4 c0, sd_float4 c1, sd_float4 c2, sd_float4 c3, sd_float4 v) {
  return c0 * v.x + c1 * v.y + c2 * v.z + c3 * v.w;
}
SD_FN sd_float4 sd_quat_mul(sd_float4 p, sd_float4 q) {
  sd_float4 a = p.w * q;
  sd_float4 b = p.x * (sd_float4){q.w, -q.z, q.y, -q.x};
  sd_float4 c = p.y * (sd_float4){q.z, q.w, -q.x, -q.y};
  sd_float4 d = p.z * (sd_float4){-q.y, q.x, q.w, -q.z};
  return (a + b) + (c + d);
}
SD_FN sd_float3 sd_quat_act(sd_float4 q, sd_float3 v) {
  sd_float3 t = 2 * sd_cross_float3(q.xyz, v);
  return v + q.w * t + sd_cross_float3(q.xyz, t);
}
