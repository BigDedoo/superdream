"""Writes a small C++ metal_stdlib so that Metal code can run on the CPU as the reference for the GPU tests.

It is deliberately independent of the translator: plain C++ classes, compiled by clang, with C++ doing the
overload resolution, promotions and struct layout.
"""
import itertools, re

HEAD = r'''#pragma once
// no <cmath>: its global overloads would compete with Metal's
#include <type_traits>
#ifdef _WIN32
#define EXPORT __declspec(dllexport)
#else
#define EXPORT
#endif
#define constant const
#define device
#define thread
#define kernel
#define vertex
#define fragment
// Set to a few ulp by run.py to see what a differently rounded product does to fract() and dot(), the core of every hash,
// and, in half precision, to a division, for which Vulkan allows 2.5 ulp
extern "C" EXPORT float jitter = 0;
namespace metal {
typedef unsigned char uchar; typedef unsigned short ushort; typedef unsigned int uint; typedef _Float16 half;
template <class T> constexpr bool num = std::is_arithmetic_v<T> || std::is_same_v<T, half> || std::is_enum_v<T>;
template <class T, int N> struct vec;
template <class T, int N> struct packed;
template <class T, int N, int... I> struct swz;
template <class A> struct comps { static constexpr int n = num<A> ? 1 : 0; template <class T> static void put(T *&o, const A &a) { *o++ = T(a); } };
template <class A, int N> struct comps<vec<A, N>> { static constexpr int n = N; template <class T> static void put(T *&o, const vec<A, N> &a) { for (int i = 0; i < N; i++) *o++ = T(a.d[i]); } };
template <class A, int N> struct comps<packed<A, N>> { static constexpr int n = N; template <class T> static void put(T *&o, const packed<A, N> &a) { for (int i = 0; i < N; i++) *o++ = T(a.d[i]); } };
template <class A, int N, int... I> struct comps<swz<A, N, I...>> { static constexpr int n = sizeof...(I); template <class T> static void put(T *&o, const swz<A, N, I...> &a) { ((*o++ = T(a.d[I])), ...); } };
#define OPS(X) X(+) X(-) X(*) X(/) X(%) X(&) X(|) X(^) X(<<) X(>>)
#define CMPS(X) X(<) X(>) X(<=) X(>=) X(==) X(!=) X(&&) X(||)
template <class T, int N, int... I> struct swz {
  T d[N]; static constexpr int M = sizeof...(I); typedef vec<T, M> V;
  operator V() const { V v; int k = 0; ((v.d[k++] = d[I]), ...); return v; }
  swz &operator=(const V &v) { V c = v; int k = 0; ((d[I] = c.d[k++]), ...); return *this; }
  swz &operator=(const swz &o) { return *this = V(o); }
#define X(op) friend V operator op(const swz &a, const V &b) { return V(a) op b; } template <class S, class = std::enable_if_t<num<S>>> friend V operator op(S a, const swz &b) { return V(a) op V(b); } \
  swz &operator op##=(const V &b) { return *this = V(*this) op b; }
  OPS(X)
#undef X
#define X(op) friend vec<bool, M> operator op(const swz &a, const V &b) { return V(a) op b; }
  CMPS(X)
#undef X
  V operator-() const { return -V(*this); } V operator+() const { return *this; }
};
'''
VEC = r'''template <class T> struct alignas(sizeof(T) * %(A)d) vec<T, %(N)d> {
  static constexpr int N = %(N)d;
  union { T d[N]; struct { T %(xyzw)s; }; struct { T %(rgba)s; };
%(swz)s
  };
  constexpr vec() : d{} {}
  template <class S, class = std::enable_if_t<num<S>>> vec(S s) { for (int i = 0; i < N; i++) d[i] = T(s); }
  vec(const vec &o) { for (int i = 0; i < N; i++) d[i] = o.d[i]; }
  vec(const packed<T, N> &o) { for (int i = 0; i < N; i++) d[i] = o.d[i]; }
  template <class S, int M, int... I, class = std::enable_if_t<sizeof...(I) == N && !std::is_same_v<S, T>>> explicit vec(const swz<S, M, I...> &o) : vec(vec<S, N>(o)) {}
  template <class S, class = std::enable_if_t<!std::is_same_v<S, T>>> explicit vec(const vec<S, N> &o) { for (int i = 0; i < N; i++) d[i] = T(o.d[i]); }
  template <class S, class = std::enable_if_t<!std::is_same_v<S, T>>> explicit vec(const packed<S, N> &o) { for (int i = 0; i < N; i++) d[i] = T(o.d[i]); }
  template <class A, class B, class... C, class = std::enable_if_t<comps<A>::n + comps<B>::n + (0 + ... + comps<C>::n) == N>>
  vec(const A &a, const B &b, const C &...c) { T *o = d; comps<A>::put(o, a); comps<B>::put(o, b); (comps<C>::put(o, c), ...); }
  vec &operator=(const vec &o) { for (int i = 0; i < N; i++) d[i] = o.d[i]; return *this; }
  T &operator[](int i) { return d[i]; } const T &operator[](int i) const { return d[i]; }
  vec operator-() const { vec r; for (int i = 0; i < N; i++) r.d[i] = T(-d[i]); return r; }
  vec operator~() const { vec r; for (int i = 0; i < N; i++) r.d[i] = T(~d[i]); return r; }
  vec<bool, N> operator!() const { vec<bool, N> r; for (int i = 0; i < N; i++) r.d[i] = !d[i]; return r; }
#define X(op) friend vec operator op(const vec &a, const vec &b) { vec r; for (int i = 0; i < N; i++) { r.d[i] = T(a.d[i] op b.d[i]); if constexpr (std::is_same_v<T, half> && #op[0] == '/') r.d[i] += T(r.d[i] * jitter * 8192.f); } return r; } \
  vec &operator op##=(const vec &b) { return *this = *this op b; }
  OPS(X)
#undef X
#define X(op) friend vec<bool, N> operator op(const vec &a, const vec &b) { vec<bool, N> r; for (int i = 0; i < N; i++) r.d[i] = a.d[i] op b.d[i]; return r; }
  CMPS(X)
#undef X
};
template <class T> struct packed<T, %(N)d> { union { T d[%(N)d]; struct { T %(xyzw)s; }; }; packed() = default; template <int M, int... I, class = std::enable_if_t<sizeof...(I) == %(N)d>> packed(const swz<T, M, I...> &v) : packed(vec<T, %(N)d>(v)) {} packed(const vec<T, %(N)d> &v) { for (int i = 0; i < %(N)d; i++) d[i] = v.d[i]; }
  template <class S, class = std::enable_if_t<num<S>>> friend vec<T, %(N)d> operator*(const packed &a, S b) { return vec<T, %(N)d>(a) * b; } };
'''
TAIL = r'''
template <class T, int C, int R> struct mat {
  typedef vec<T, R> V; V c[C];
  mat() {}
  explicit mat(T s) { for (int i = 0; i < C; i++) for (int j = 0; j < R; j++) c[i].d[j] = i == j ? s : T(0); }
  template <class A, class B, class... D> mat(const A &a, const B &b, const D &...r) {
    static_assert(comps<A>::n + comps<B>::n + (0 + ... + comps<D>::n) == C * R);
    T f[C * R], *o = f; comps<A>::put(o, a); comps<B>::put(o, b); (comps<D>::put(o, r), ...);
    for (int i = 0; i < C * R; i++) c[i / R].d[i % R] = f[i]; }
  V &operator[](int i) { return c[i]; } const V &operator[](int i) const { return c[i]; }
  friend V operator*(const mat &m, const vec<T, C> &v) { V r(T(0)); for (int i = 0; i < C; i++) r += m.c[i] * v.d[i]; return r; }
  friend vec<T, C> operator*(const V &v, const mat &m) { vec<T, C> r; for (int i = 0; i < C; i++) { T s = 0; for (int j = 0; j < R; j++) s += v.d[j] * m.c[i].d[j]; r.d[i] = s; } return r; }
  friend mat operator*(const mat &m, T s) { mat r; for (int i = 0; i < C; i++) r.c[i] = m.c[i] * s; return r; }
  friend mat operator*(T s, const mat &m) { return m * s; }
  friend mat operator+(const mat &a, const mat &b) { mat r; for (int i = 0; i < C; i++) r.c[i] = a.c[i] + b.c[i]; return r; }
  template <int K> friend mat<T, K, R> operator*(const mat &a, const mat<T, K, C> &b) { mat<T, K, R> r; for (int i = 0; i < K; i++) r.c[i] = a * b.c[i]; return r; }
};
template <class T, int C, int R> mat<T, R, C> transpose(const mat<T, C, R> &m) { mat<T, R, C> r; for (int i = 0; i < C; i++) for (int j = 0; j < R; j++) r.c[j].d[i] = m.c[i].d[j]; return r; }
#define ONE(name, expr) inline float s_##name(float x) { return expr; }
#define TWO(name, expr) inline float s_##name(float x, float y) { return expr; }
#define TRI(name, expr) inline float s_##name(float x, float y, float z) { return expr; }
ONE(sin, __builtin_sinf(x)) ONE(cos, __builtin_cosf(x)) ONE(tan, __builtin_tanf(x)) ONE(asin, __builtin_asinf(x)) ONE(acos, __builtin_acosf(x)) ONE(atan, __builtin_atanf(x))
ONE(sinh, __builtin_sinhf(x)) ONE(cosh, __builtin_coshf(x)) ONE(tanh, __builtin_tanhf(x)) ONE(exp, __builtin_expf(x)) ONE(exp2, __builtin_exp2f(x)) ONE(log, __builtin_logf(x)) ONE(log2, __builtin_log2f(x))
ONE(sqrt, __builtin_sqrtf(x)) ONE(rsqrt, 1.f / __builtin_sqrtf(x)) ONE(floor, __builtin_floorf(x)) ONE(ceil, __builtin_ceilf(x)) ONE(trunc, __builtin_truncf(x)) ONE(round, __builtin_roundf(x)) ONE(rint, __builtin_nearbyintf(x))
ONE(fract, (x += x * jitter, x - __builtin_floorf(x))) ONE(abs, __builtin_fabsf(x)) ONE(fabs, __builtin_fabsf(x)) ONE(sign, x > 0 ? 1.f : x < 0 ? -1.f : 0.f) ONE(saturate, __builtin_fminf(__builtin_fmaxf(x, 0.f), 1.f))
ONE(dfdx, 0) ONE(dfdy, 0) ONE(fwidth, 0)
TWO(min, __builtin_fminf(x, y)) TWO(max, __builtin_fmaxf(x, y)) TWO(pow, __builtin_powf(x, y)) TWO(powr, __builtin_powf(x, y)) TWO(fmod, __builtin_fmodf(x, y)) TWO(atan2, __builtin_atan2f(x, y)) TWO(step, y < x ? 0.f : 1.f)
TRI(clamp, __builtin_fminf(__builtin_fmaxf(x, y), z)) TRI(mix, x + (y - x) * z) TRI(fma, x * y + z)
inline float s_smoothstep(float a, float b, float x) { float t = s_saturate((x - a) / (b - a)); return t * t * (3 - 2 * t); }
#define V1(T, N, n) inline vec<T, N> n(const vec<T, N> &x) { vec<T, N> r; for (int i = 0; i < N; i++) r.d[i] = T(s_##n(x.d[i])); return r; }
#define V2(T, N, n) inline vec<T, N> n(const vec<T, N> &x, const vec<T, N> &y) { vec<T, N> r; for (int i = 0; i < N; i++) r.d[i] = T(s_##n(x.d[i], y.d[i])); return r; }
#define V3(T, N, n) inline vec<T, N> n(const vec<T, N> &x, const vec<T, N> &y, const vec<T, N> &z) { vec<T, N> r; for (int i = 0; i < N; i++) r.d[i] = T(s_##n(x.d[i], y.d[i], z.d[i])); return r; }
#define D1(n) inline float n(float x) { return s_##n(x); } inline half n(half x) { return half(s_##n(x)); } template <class I, class = std::enable_if_t<std::is_integral_v<I>>> float n(I x) { return s_##n(float(x)); } \
  V1(float, 2, n) V1(float, 3, n) V1(float, 4, n) V1(half, 2, n) V1(half, 3, n) V1(half, 4, n)
#define MIXED2(n) template <class A, class B, class = std::enable_if_t<num<A> && num<B> && !(std::is_integral_v<A> && std::is_integral_v<B>)>> auto n(A a, B b) { typedef decltype(a + b) R; return R(s_##n(float(a), float(b))); }
#define MIXED3(n) template <class A, class B, class C, class = std::enable_if_t<num<A> && num<B> && num<C> && !(std::is_integral_v<A> && std::is_integral_v<B> && std::is_integral_v<C>)>> auto n(A a, B b, C c) { typedef decltype(a + b + c) R; return R(s_##n(float(a), float(b), float(c))); }
#define D2(n) MIXED2(n) V2(float, 2, n) V2(float, 3, n) V2(float, 4, n) V2(half, 2, n) V2(half, 3, n) V2(half, 4, n)
#define D3(n) MIXED3(n) V3(float, 2, n) V3(float, 3, n) V3(float, 4, n) V3(half, 2, n) V3(half, 3, n) V3(half, 4, n)
D1(sin) D1(cos) D1(tan) D1(asin) D1(acos) D1(atan) D1(sinh) D1(cosh) D1(tanh) D1(exp) D1(exp2) D1(log) D1(log2) D1(sqrt) D1(rsqrt) D1(floor) D1(ceil) D1(trunc) D1(round) D1(rint) D1(fract) D1(fabs) D1(sign) D1(saturate)
D1(dfdx) D1(dfdy) D1(fwidth)
inline float abs(float x) { return __builtin_fabsf(x); } inline half abs(half x) { return half(__builtin_fabsf(float(x))); } inline int abs(int x) { return x < 0 ? -x : x; }
V1(float, 2, abs) V1(float, 3, abs) V1(float, 4, abs) V1(half, 2, abs) V1(half, 3, abs) V1(half, 4, abs)
D2(min) D2(max) D2(pow) D2(powr) D2(fmod) D2(atan2) D2(step) D3(clamp) D3(mix) D3(fma) D3(smoothstep)
#define INTS(T) inline T min(T a, T b) { return a < b ? a : b; } inline T max(T a, T b) { return a > b ? a : b; } inline T clamp(T x, T a, T b) { return min(max(x, a), b); } INTV(T, 2) INTV(T, 3) INTV(T, 4)
#define INTV(T, N) inline vec<T, N> min(const vec<T, N> &a, const vec<T, N> &b) { vec<T, N> r; for (int i = 0; i < N; i++) r.d[i] = min(a.d[i], b.d[i]); return r; } \
  inline vec<T, N> max(const vec<T, N> &a, const vec<T, N> &b) { vec<T, N> r; for (int i = 0; i < N; i++) r.d[i] = max(a.d[i], b.d[i]); return r; } \
  inline vec<T, N> clamp(const vec<T, N> &x, const vec<T, N> &a, const vec<T, N> &b) { return min(max(x, a), b); }
INTS(int) INTS(uint)
template <class A> auto max3(A a, A b, A c) { return max(a, max(b, c)); } template <class A> auto min3(A a, A b, A c) { return min(a, min(b, c)); }
#define GEO(T, N) inline T dot(const vec<T, N> &a, const vec<T, N> &b) { T s = 0; for (int i = 0; i < N; i++) s += a.d[i] * b.d[i]; return s + T(s * jitter * (sizeof(T) == 2 ? 8192.f : 1.f)); } \
  inline T length(const vec<T, N> &a) { return T(__builtin_sqrtf(float(dot(a, a)))); } inline T length_squared(const vec<T, N> &a) { return dot(a, a); } \
  inline T distance(const vec<T, N> &a, const vec<T, N> &b) { return length(a - b); } inline T distance_squared(const vec<T, N> &a, const vec<T, N> &b) { return dot(a - b, a - b); } \
  inline vec<T, N> normalize(const vec<T, N> &a) { return a / length(a); } inline vec<T, N> reflect(const vec<T, N> &i, const vec<T, N> &n) { return i - T(2) * dot(n, i) * n; } \
  inline vec<T, N> refract(const vec<T, N> &i, const vec<T, N> &n, T e) { T k = T(1) - e * e * (T(1) - dot(n, i) * dot(n, i)); return k < 0 ? vec<T, N>(0) : e * i - (e * dot(n, i) + T(__builtin_sqrtf(float(k)))) * n; } \
  inline vec<T, N> select(const vec<T, N> &a, const vec<T, N> &b, const vec<bool, N> &c) { vec<T, N> r; for (int i = 0; i < N; i++) r.d[i] = c.d[i] ? b.d[i] : a.d[i]; return r; }
GEO(float, 2) GEO(float, 3) GEO(float, 4) GEO(half, 2) GEO(half, 3) GEO(half, 4)
#define CROSS(T) inline vec<T, 3> cross(const vec<T, 3> &a, const vec<T, 3> &b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
CROSS(float) CROSS(half)
inline bool any(bool a) { return a; } inline bool all(bool a) { return a; }
template <int N> bool any(const vec<bool, N> &a) { bool r = false; for (int i = 0; i < N; i++) r |= a.d[i]; return r; }
template <int N> bool all(const vec<bool, N> &a) { bool r = true; for (int i = 0; i < N; i++) r &= a.d[i]; return r; }
inline bool isnan(float x) { return x != x; }
template <class T, class A> T as_type(const A &a) { static_assert(sizeof(T) == sizeof(A)); T t; __builtin_memcpy((void *)&t, &a, sizeof t); return t; }
inline void discard_fragment() {}
template <class T> bool is_function_constant_defined(T) { return false; }
// Textures are black; the tests only need them to be passed along.
enum class access { sample, read, write, read_write };
struct lod { explicit lod(float) {} };
inline lod level(float x) { return lod(x); } inline lod bias(float x) { return lod(x); } inline lod gradient2d(vec<float, 2>, vec<float, 2>) { return lod(0); }
namespace coord { enum e { normalized, pixel }; } namespace filter { enum e { nearest, linear }; } namespace mip_filter { enum e { none, nearest, linear }; }
namespace address { enum e { clamp_to_edge, repeat, mirrored_repeat, clamp_to_zero }; } namespace compare_func { enum e { never, less, less_equal, greater, greater_equal }; }
constexpr int max_anisotropy(int n) { return n; }
struct sampler { template <class... A> constexpr sampler(A...) {} };
template <class T, int Z> struct tex { template <class... A> vec<T, 4> sample(A...) const { return vec<T, 4>(0); } template <class... A> vec<T, 4> read(A...) const { return vec<T, 4>(0); } template <class... A> void write(A...) const {}
  template <class... A> vec<T, 4> gather(A...) const { return vec<T, 4>(0); } uint get_width(int = 0) const { return 1; } uint get_height(int = 0) const { return 1; } uint get_depth(int = 0) const { return 1; } };
template <class T, access A = access::sample> struct texture2d : tex<T, 2> {}; template <class T, access A = access::sample> struct texture3d : tex<T, 3> {}; template <class T, access A = access::sample> struct texture2d_array : tex<T, 4> {};
template <class T, access A = access::sample> struct depth2d : tex<T, 2> { template <class... B> T sample(B...) const { return 0; } template <class... B> T read(B...) const { return 0; } template <class... B> T sample_compare(B...) const { return 1; } };
struct atomic_uint { uint v; }; enum memory_order { memory_order_relaxed };
template <class... A> uint atomic_fetch_or_explicit(atomic_uint *p, uint x, A...) { uint o = p->v; p->v |= x; return o; }
'''


def header(text):
    """The library with only the swizzles that occur in text: all of them make clang take minutes."""
    used = set(re.findall(r"\.([xyzw]{2,4}|[rgba]{2,4})\b", text + HEAD + TAIL))
    out = [HEAD]
    for n in (2, 3, 4):
        members = []
        for names in ("xyzw", "rgba"):
            for k in (2, 3, 4):
                for ids in itertools.product(range(n), repeat=k):
                    name = "".join(names[i] for i in ids)
                    if name in used: members.append(f"swz<T, {n}, {', '.join(map(str, ids))}> {name};")
        out.append(VEC % {"N": n, "A": 4 if n == 3 else n, "xyzw": ", ".join("xyzw"[:n]), "rgba": ", ".join("rgba"[:n]),
                          "swz": "\n".join("    " + " ".join(members[i:i + 12]) for i in range(0, len(members), 12))})
    out.append(TAIL)
    for t, name in (("float", "float"), ("half", "half"), ("int", "int"), ("uint", "uint"), ("short", "short"), ("ushort", "ushort"),
                    ("signed char", "char"), ("uchar", "uchar"), ("bool", "bool")):
        for n in (2, 3, 4): out.append(f"typedef vec<{t}, {n}> {name}{n}; typedef packed<{t}, {n}> packed_{name}{n};\n")
    for t in ("float", "half"):
        for c in (2, 3, 4):
            for r in (2, 3, 4): out.append(f"typedef mat<{t}, {c}, {r}> {t}{c}x{r};\n")
    out.append("}\ninline _Float16 operator\"\"h(long double x) { return _Float16(x); }\ninline _Float16 operator\"\"h(unsigned long long x) { return _Float16(x); }\n")
    return "".join(out)
