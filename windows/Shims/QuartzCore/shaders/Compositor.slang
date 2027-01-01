// The layer compositor's two functions, written for the GPU contract in windows/PORTING.md.
//
// Build (from this directory):
//   slangc Compositor.slang -target spirv -profile spirv_1_6 -entry ca_vertex -stage vertex -fvk-use-entrypoint-name=false -o ca_vertex.spv
//   slangc Compositor.slang -target spirv -profile spirv_1_6 -entry ca_fragment -stage fragment -o ca_fragment.spv
// Merge Compositor.json's "functions" into shaders.json next to the .spv files. build_shaders.py here does both.

struct Push { uint64_t vertexTable; uint64_t fragmentTable; };
[[vk::push_constant]] ConstantBuffer<Push> push;

struct Clip {
  float4 m0, m1, m2;  // Pixels to the clip's own coordinates, as homogeneous columns
  float4 rect;
  float4 radii;
  float4 extra;       // x: corner exponent
};
struct Draw {
  float4 m0, m1, m2;  // Layer to pixels, as homogeneous columns
  float4 region;      // Pixel origin and size of the render target's part of the window
  float4 rect;        // The quad, a little larger than the shape
  float4 shape;       // Rectangle that gives the coverage
  float4 radii;       // minX minY, maxX minY, minX maxY, maxX maxY
  float4 place;       // Rectangle that the texture covers, or a gradient's two points
  float4 uv;          // Texture origin and size
  float4 color;       // Premultiplied
  float4 extra;       // x: border width or blur, y: corner exponent, zw: blur step or progress
  uint4 mode;         // Kind, clip count, flags, gradient stops
  Clip clips[4];
};
struct Stops { float4 color[16]; float4 at[4]; };

static const uint SOLID = 0, IMAGE = 1, BORDER = 2, COVERAGE = 3, SHADOW = 4, LINEAR = 5, RADIAL = 6, CONIC = 7,
  MASKED = 8, BLUR = 9, FADE = 10;
static const uint ENCODE = 1, NEAREST = 2, OPAQUE = 4;

[[vk::binding(32, 0)]] Texture2D<float4> first;
[[vk::binding(33, 0)]] Texture2D<float4> second;
[[vk::binding(96, 0)]] SamplerState smoothly;
[[vk::binding(97, 0)]] SamplerState nearest;

struct Varying {
  float4 position : SV_Position;
  [[vk::location(0)]] float2 at;
};

[shader("vertex")]
Varying ca_vertex(uint id : SV_VulkanVertexID) {
  Draw* d = (Draw*)(((uint64_t*)push.vertexTable)[0]);
  float2 corner = float2(id & 1, id >> 1);
  float2 p = d.rect.xy + d.rect.zw * corner;
  float3 h = d.m0.xyz * p.x + d.m1.xyz * p.y + d.m2.xyz;
  float2 q = h.xy - d.region.xy * h.z;
  Varying o;
  o.position = float4(q.x / d.region.z * 2 - h.z, h.z - q.y / d.region.w * 2, 0.5 * h.z, h.z);
  o.at = p;
  return o;
}

// Coverage of a rounded rectangle. px is the size of a pixel along each of its axes.
float cover(float2 p, float2 px, float4 rect, float4 radii, float power) {
  float2 half = rect.zw * 0.5, q = p - rect.xy - half;
  float r = q.y < 0 ? (q.x < 0 ? radii.x : radii.y) : (q.x < 0 ? radii.z : radii.w);
  float2 away = abs(q) - half;
  if (r > 0) {
    float2 e = away + r;
    if (e.x > 0 && e.y > 0) {
      // A superellipse stands in for the continuous corner curve. Power 2 is the plain circle.
      float2 n = e / r;
      float f = pow(pow(n.x, power) + pow(n.y, power), 1 / power);
      float2 g = pow(n / max(f, 1e-5), power - 1);
      float size = max(length(g * px) / max(length(g), 1e-5), 1e-6);
      return saturate(0.5 - (f - 1) * r / max(length(g), 1e-5) / size);
    }
  }
  float2 c = saturate(0.5 - away / px);
  return c.x * c.y;
}

float2 pixel(float2 p) {
  return max(float2(length(float2(ddx(p.x), ddy(p.x))), length(float2(ddx(p.y), ddy(p.y)))), 1e-6);
}

float3 encode(float3 c) {
  return select(c <= 0.0031308, c * 12.92, 1.055 * pow(max(c, 1e-6), 1 / 2.4) - 0.055);
}

float4 look(Texture2D<float4> t, float2 uv, uint flags) {
  float4 c = (flags & NEAREST) != 0 ? t.SampleLevel(nearest, uv, 0) : t.SampleLevel(smoothly, uv, 0);
  if ((flags & ENCODE) != 0) c.rgb = encode(c.rgb);
  if ((flags & OPAQUE) != 0) c.a = 1;
  return c;
}

// The integral of a Gaussian, good to a thousandth.
float2 erf2(float2 x) {
  float2 s = sign(x), a = abs(x);
  float2 t = 1 + (0.278393 + (0.230389 + 0.078108 * a * a) * a) * a;
  t *= t;
  return s - s / (t * t);
}

// A blurred rounded rectangle: exact across, sampled along.
float softBox(float2 p, float4 rect, float r, float sigma) {
  float2 half = rect.zw * 0.5, q = p - rect.xy - half;
  float low = q.y - half.y, high = q.y + half.y;
  float start = clamp(-3 * sigma, low, high), end = clamp(3 * sigma, low, high);
  float step = (end - start) / 8, y = start + step * 0.5, sum = 0;
  for (int i = 0; i < 8; i++) {
    float d = min(half.y - r - abs(q.y - y), 0);
    float curved = half.x - r + sqrt(max(0, r * r - d * d));
    float2 side = 0.5 + 0.5 * erf2((q.x + float2(-curved, curved)) * (0.70710678 / sigma));
    sum += (side.y - side.x) * exp(-y * y / (2 * sigma * sigma)) / (2.50662827 * sigma) * step;
    y += step;
  }
  return saturate(sum);
}

float4 gradient(float t, Stops* s, uint n) {
  float4 c = s.color[0];
  for (uint i = 1; i < n; i++) {
    float a = s.at[(i - 1) / 4][(i - 1) % 4], b = s.at[i / 4][i % 4];
    if (t >= a) c = lerp(s.color[i - 1], s.color[i], b > a ? saturate((t - a) / (b - a)) : 1);
  }
  return float4(c.rgb * c.a, c.a);  // Mixed straight, as Core Animation does
}

[shader("fragment")]
float4 ca_fragment(Varying i) : SV_Target0 {
  Draw* d = (Draw*)(((uint64_t*)push.fragmentTable)[0]);
  uint kind = d.mode.x, flags = d.mode.z;
  float2 p = i.at, px = pixel(p);
  float2 uv = d.uv.xy + (p - d.place.xy) / d.place.zw * d.uv.zw;
  float4 c = d.color;
  switch (kind) {
  case SOLID:
    c *= cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  case IMAGE:
    c *= look(first, uv, flags) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  case BORDER: {
    float w = d.extra.x;
    float4 inner = float4(d.shape.xy + w, d.shape.zw - 2 * w);
    float hole = min(inner.z, inner.w) > 0 ? cover(p, px, inner, max(d.radii - w, 0), d.extra.y) : 0;
    c *= max(0, cover(p, px, d.shape, d.radii, d.extra.y) - hole);
    break;
  }
  case COVERAGE:
    c *= look(first, uv, flags).a;
    break;
  case SHADOW:
    c *= softBox(p, d.shape, max(max(d.radii.x, d.radii.y), max(d.radii.z, d.radii.w)), d.extra.x);
    break;
  case LINEAR: {
    float2 v = d.place.zw - d.place.xy;
    float t = dot(p - d.place.xy, v) / max(dot(v, v), 1e-9);
    c *= gradient(t, (Stops*)(((uint64_t*)push.fragmentTable)[1]), d.mode.w) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  }
  case RADIAL: {
    float2 v = (p - d.place.xy) / max(abs(d.place.zw - d.place.xy), 1e-6);
    c *= gradient(length(v), (Stops*)(((uint64_t*)push.fragmentTable)[1]), d.mode.w) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  }
  case CONIC: {
    float2 v = p - d.place.xy, e = d.place.zw - d.place.xy;
    float t = frac((atan2(v.y, v.x) - atan2(e.y, e.x)) / 6.28318531 + 1);
    c *= gradient(t, (Stops*)(((uint64_t*)push.fragmentTable)[1]), d.mode.w) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  }
  case MASKED:
    c *= look(first, uv, flags) * look(second, uv, flags).a;
    break;
  case BLUR: {
    // One direction of a Gaussian, two texels to a tap.
    float sigma = d.extra.x;
    float4 sum = first.SampleLevel(smoothly, uv, 0);
    float total = 1;
    int reach = min(int(ceil(sigma * 3)), 96);
    for (int k = 1; k <= reach; k += 2) {
      float a = exp(-float(k * k) / (2 * sigma * sigma)), b = exp(-float((k + 1) * (k + 1)) / (2 * sigma * sigma));
      float w = a + b, o = k + b / max(w, 1e-9);
      sum += w * (first.SampleLevel(smoothly, uv + d.extra.zw * o, 0) + first.SampleLevel(smoothly, uv - d.extra.zw * o, 0));
      total += 2 * w;
    }
    c *= sum / total;
    break;
  }
  case FADE:
    c *= lerp(look(first, uv, flags), look(second, uv, flags), d.extra.z);
    break;
  }
  float2 at = i.position.xy + d.region.xy;
  for (uint k = 0; k < d.mode.y; k++) {
    Clip* clip = &d.clips[k];
    float3 h = clip.m0.xyz * at.x + clip.m1.xyz * at.y + clip.m2.xyz;
    float2 q = h.xy / h.z;
    c *= cover(q, pixel(q), clip.rect, clip.radii, clip.extra.x);
  }
  return c;
}
