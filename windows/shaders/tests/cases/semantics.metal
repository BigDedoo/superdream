#include "common.h"
#include "args.h"
// Language rules: conversions, integer arithmetic, overloads, templates, matrices, references.
enum Mode { First, Second = 5, Third };
constant int table[6] = {6, -12, 18, 9, 11, -17};
constant float2 grid[2][3] = {{{1, 2}, {3, 4}, {5, 6}}, {{7, 8}, {9, 10}, {11, 12}}};
constant float3 pair(1.5, 2.5, -3.5);
constexpr constant uint span = 5 * 5 + (1 << 3);
constant float3x3 turn = float3x3(float3(1, 2, 3), float3(4, 5, 6), float3(7, 8, 10));

kernel void integers(ARGS) {
  int4 a = int4(A * 1000.f), b = int4(B * 50.f);
  int d = b.x == 0 ? 7 : b.x;
  int2 n = int2(d, abs(b.y) + 1);
  uint u = uint(a.z) * 73856093u ^ uint(a.w) * 19349663u;
  u ^= u >> 15; u *= 0x2c1b3c6du; u ^= u >> 12;
  OUT(0) = float4(a.x % d, a.x / d, float2(a.xy % n));
  OUT(1) = float4(float(u >> 8), a.x >> 3, float((uint(a.y) >> 3) & 0xffff), (a.x & 255) | (a.y & 15));
  uchar c = uchar(a.x & 255);
  c += 200;
  short s = short(a.y * 77);
  char k = char(a.z);
  ushort h = ushort(a.w * 31);
  OUT(2) = float4(c, s, k, h);
  uchar4 v = uchar4(uint4(a) & 255u);
  v = v * uchar4(3) + uchar4(7);
  OUT(3) = float4(v) + float4(short4(a) << short4(2)) * .5f;
}
kernel void shifts(ARGS) {
  uint n = uint(abs(B.x) * 100.f);
  uint mask = 0xdeadbeefu;
  int neg = -int(abs(A.x) * 9999.f) - 1;
  OUT(0) = float4(float((mask >> (n & 31u)) & 1023u), neg >> int(n & 15u), float((1u << (n & 23u)) >> 2), (mask & (1u << (n & 31u))) != 0);
  OUT(1) = float4(span, sizeof(float3), sizeof(packed_float3), First + Second * 2 + Third);
  OUT(2) = float4(table[n % 6u], grid[n & 1u][n % 3u], as_type<float>(as_type<uint>(A.y)));
  OUT(3) = float4(as_type<int>(A.z) >> 20, float(as_type<uint>(half2(A.xy)) >> 16), float(as_type<uint>(uchar4(1, 2, 3, 4)) >> 8), n);
}
static float pick(int x) { return 1; }
static float pick(uint x) { return 2; }
static float pick(float x) { return 3; }
static float pick(float2 x) { return 4; }
static float pick(half x) { return 5; }
static float pick(float3 x, float y = 10, int z = 3) { return 6 + y * z; }
template <typename T> static T twice(T x) { return x + x; }
template <bool on, int n> static float choose(float x) { if (on) return x * n; return -x * n; }
namespace outer { namespace inner { static float deep(float x) { return x + 1; } } using namespace inner; constant float level2 = 3; }
kernel void overloads(ARGS) {
  using namespace outer;
  uchar c = 3; short s = 4; bool t = A.x > 0;
  OUT(0) = float4(pick(1), pick(1u), pick(1.f), pick(float2(1)));
  OUT(1) = float4(pick(half(1)), pick(c), pick(s), pick(t));
  OUT(2) = float4(pick(A.xyz), pick(A.xyz, 2), twice(A.x), twice(A.xyz).z);
  OUT(3) = float4(choose<true, 3>(A.x), choose<false, 2>(A.y), deep(A.z) + level2, outer::inner::deep(A.w));
}
struct Hit { float d; int m; };
static void add(thread Hit &h, float d, int m) { if (d < h.d) { h.d = d; h.m = m; } }
static void swap(thread float &a, thread float &b) { float t = a; a = b; b = t; }
kernel void statements(ARGS) {
  float total = 0;
  for (int i = 0, j = 10; i < j; ++i, j--) { if (i == 2) continue; total += i * j; }
  int k = 0;
  while (true) { if (++k > int(abs(A.x) * 5)) break; total += .5f; }
  do { k -= 2; } while (k > 0);
  float side = 0;
  switch (int(abs(B.y) * 4) % 5) { case 0: side = 1; break; case 1: case 2: side = 2; case 3: side += 10; break; default: side = -1; }
  Hit h = {1e3, First};
  add(h, abs(A.y), 4); add(h, abs(A.z), Third);
  float3 v = A.xyz;
  swap(v.x, v.z);
  v.yx += B.xy; v.zy = v.yz * 2; v[1] -= 3;
  OUT(0) = float4(total, k, side, h.m);
  OUT(1) = float4(v, h.d);
  auto f = [&](float x) { float total = x * side; return total + k; };
  OUT(2) = float4(f(2), f(A.w), A.x < 0 ? 1 : 2.5f, (A.x > B.x) == (A.y > B.y));
  float x = 1, y; y = x = A.w; x *= 2, y += 1;
  OUT(3) = float4(x, y, !any(A.xy > 0.f) ? 1.f : 0.f, all(A < 1.f) || A.x > 1.5f);
}
kernel void matrices(ARGS) {
  float2x2 r = float2x2(A.x, -A.y, A.y, A.x);
  float3x3 m = float3x3(A.xyz, B.xyz, C.xyz);
  float4x4 w = float4x4(A, B, C, D), t = transpose(w);
  OUT(0) = float4(r * B.xy, B.xy * r);
  OUT(1) = w * A + t * B + A * w;
  OUT(2) = float4(m * D.xyz, m[1][2]) + float4((m * turn)[2], turn[2][0]);
  m[2] = pair; m[0].zx = float2(5, 6);
  OUT(3) = float4((m * 2.f)[0] + m[2], (w * t)[3][1] * .25f);
}
kernel void numbers(ARGS) {
  float4 a = A * 7.f, b = B * 3.f + .01f;
  OUT(0) = fmod(a, b);
  OUT(1) = round(a) + fract(a) * .5f + rint(b) * 10.f;
  OUT(2) = float4(smoothstep(.8f, .2f, A.x), smoothstep(-.5f, .5f, A.y), step(A.x, B.x), atan2(A.x, B.y));
  OUT(3) = float4(pow(abs(A.x), 2.2f), max3(A.x, A.y, A.z), min3(B.x, B.y, B.z), sign(A.w) + saturate(B.w));
}
kernel void halves(ARGS) {
  half3 c = half3(A.xyz);
  half4 k = half4(c, 1) * 1.7h;
  c *= .5; c += half3(B.xyz) * B.w;
  half l = dot(c, half3(.3h, .55h, .15h));
  OUT(0) = float4(k);
  OUT(1) = float4(float3(mix(c, l * half3(1), .8h)), half(.1f) * 3);
  OUT(2) = float4(float3(normalize(c + half3(0, 2, 0))), 1.0 * l + .1);
  OUT(3) = float4(select(c, half3(9), c > .2h).x, half(A.x) > .1, max(l, .25h), saturate(l * 4));
}
kernel void special(ARGS) {
  float nan = as_type<float>(0x7fc00000u), big = INFINITY;
  nan += scene[id & 7u].x * 0.f;
  OUT(0) = float4(max(nan, A.x), min(A.y, nan), clamp(nan, .25f, .75f), saturate(nan));
  OUT(1) = float4(isnan(nan), isnan(A.x), A.x < big, smoothstep(.5f, .5f, .5f));
  OUT(2) = float4(pow(abs(A.x) * 0.f, 2.f), exp2(-abs(A.x) * 1e5f), nan == nan, !(nan < 1.f));
  OUT(3) = float4(reflect(normalize(A.xyz), float3(0, 1, 0)), distance_squared(A.xy, B.xy));
  OUT(3) += float4(refract(normalize(A.xyz), float3(0, 1, 0), .75f), 0);
}
struct Inner { bool flag; packed_float3 p; uchar tag; half2 h; };
struct Wide { float3 a; float b; char c; float2 d; packed_short3 e; bool2 f; Inner in[2]; uint3 g; float3x3 m; half3 k; ushort z; };
static_assert(sizeof(Inner) == 24 && sizeof(Wide) == 176, "layout");
#define WIDE const device float4 *in [[buffer(0)]], device float4 *out [[buffer(1)]], constant float4 *scene [[buffer(2)]], \
  device Wide *wide [[buffer(3)]], uint id [[thread_position_in_grid]]
kernel void reading(WIDE) {
  const device Wide &w = wide[id];
  Wide v = wide[id];
  const device Inner *second = &w.in[1];
  constant float4 &corner = scene[3];
  OUT(0) = float4(float3(short3(w.e)), float(w.c)) + float4(v.in[1].tag, v.z, w.g.z >> 24, v.g.y >> 20);
  OUT(1) = float4(w.f.x, v.f.y, second->flag, v.in[0].flag) + corner;
  OUT(2) = float4(as_type<uint3>(v.m[2]) >> 16, as_type<uint>(w.m[1][2]) >> 16) + float4(as_type<uint4>(float4(w.in[1].p, w.b)) >> 20);
  OUT(3) = float4(as_type<ushort>(v.k.z), as_type<ushort>(second->h.y), as_type<uint>(v.a.z) >> 16, as_type<uint>((second - 1)->p.y) >> 16);
}
kernel void writing(WIDE) {
  Wide v = wide[id];
  v.a = A.xyz; v.c = char(id); v.e = packed_short3(short3(A.xyz * 100.f)); v.in[0].h = half2(B.xy); v.in[1].flag = A.x > 0;
  v.m[1] = B.xyz; v.k = half3(C.xyz); v.f = A.xy > 0.f; v.g = uint3(id, 2, 3); v.d = D.xy; v.b = id;
  device Wide *w = wide + id;
  if (id & 1) *w = v;
  else { w->a = v.a; w->m[2].yz = C.xy; w->in[id % 2u].p = B.xyz; w->in[1].flag = true; w->z += 300; w->e.y = -5; w->c -= 100; w->k.x *= 2; w->g[1] ^= 0xffu; (*w).in[1].tag++; }
  OUT(0) = float4(w->a, id);
}
