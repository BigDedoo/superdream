// The layer compositor's two functions, written for the GPU contract in windows/INTEGRATION.md.
//
// windows/shaders/build.py compiles this file twice, after "#version 460" and "#define ca_vertex" or "#define ca_fragment",
// and adds the functions in Compositor.json to shaders.json.

#extension GL_EXT_buffer_reference : require
#extension GL_EXT_scalar_block_layout : require
#extension GL_EXT_shader_explicit_arithmetic_types_int64 : require
#extension GL_EXT_samplerless_texture_functions : require

struct Clip {
  vec4 m0, m1, m2;  // Pixels to the clip's own coordinates, as homogeneous columns
  vec4 rect;
  vec4 radii;
  vec4 extra;       // x: corner exponent
};
layout(buffer_reference, scalar, buffer_reference_align = 16) readonly buffer Draw {
  vec4 m0, m1, m2;  // Layer to pixels, as homogeneous columns
  vec4 region;      // Pixel origin and size of the render target's part of the window
  vec4 rect;        // The quad, a little larger than the shape
  vec4 shape;       // Rectangle that gives the coverage
  vec4 radii;       // minX minY, maxX minY, minX maxY, maxX maxY
  vec4 place;       // Rectangle that the texture covers, or a gradient's two points
  vec4 uv;          // Texture origin and size
  vec4 color;       // Premultiplied
  vec4 extra;       // x: border width or blur, y: corner exponent, zw: blur step or progress
  uvec4 mode;       // Kind, clip count, flags, gradient stops
  Clip clips[4];
};
layout(buffer_reference, scalar, buffer_reference_align = 16) readonly buffer Stops { vec4 color[16]; vec4 at[4]; };
layout(buffer_reference, scalar, buffer_reference_align = 8) readonly buffer Table { uint64_t at[31]; };
layout(push_constant, scalar) uniform Push { uint64_t vertexTable; uint64_t fragmentTable; } push;

#ifdef ca_vertex

layout(location = 0) out vec2 place;

void main() {
  Draw d = Draw(Table(push.vertexTable).at[0]);
  vec2 corner = vec2(gl_VertexIndex & 1, gl_VertexIndex >> 1);
  vec2 p = d.rect.xy + d.rect.zw * corner;
  vec3 h = d.m0.xyz * p.x + d.m1.xyz * p.y + d.m2.xyz;
  vec2 q = h.xy - d.region.xy * h.z;
  gl_Position = vec4(q.x / d.region.z * 2 - h.z, h.z - q.y / d.region.w * 2, 0.5 * h.z, h.z);
  place = p;
}

#endif
#ifdef ca_fragment

const uint SOLID = 0, IMAGE = 1, BORDER = 2, COVERAGE = 3, SHADOW = 4, LINEAR = 5, RADIAL = 6, CONIC = 7,
  MASKED = 8, BLUR = 9, FADE = 10;
const uint ENCODE = 1, NEAREST = 2, OPAQUE = 4;

layout(set = 0, binding = 32) uniform texture2D first;
layout(set = 0, binding = 33) uniform texture2D second;
layout(set = 0, binding = 96) uniform sampler smoothly;
layout(set = 0, binding = 97) uniform sampler nearest;
layout(location = 0) in vec2 place;
layout(location = 0) out vec4 color;

float saturate(float x) { return clamp(x, 0, 1); }
vec2 saturate(vec2 x) { return clamp(x, 0, 1); }

// Coverage of a rounded rectangle. px is the size of a pixel along each of its axes.
float cover(vec2 p, vec2 px, vec4 rect, vec4 radii, float power) {
  vec2 middle = rect.zw * 0.5, q = p - rect.xy - middle;
  float r = q.y < 0 ? (q.x < 0 ? radii.x : radii.y) : (q.x < 0 ? radii.z : radii.w);
  vec2 away = abs(q) - middle;
  if (r > 0) {
    vec2 e = away + r;
    if (e.x > 0 && e.y > 0) {
      // A superellipse stands in for the continuous corner curve. Power 2 is the plain circle.
      vec2 n = e / r;
      float f = pow(pow(n.x, power) + pow(n.y, power), 1 / power);
      vec2 g = pow(n / max(f, 1e-5), vec2(power - 1));
      float size = max(length(g * px) / max(length(g), 1e-5), 1e-6);
      return saturate(0.5 - (f - 1) * r / max(length(g), 1e-5) / size);
    }
  }
  vec2 c = saturate(0.5 - away / px);
  return c.x * c.y;
}

vec2 pixel(vec2 p) {
  return max(vec2(length(vec2(dFdx(p.x), dFdy(p.x))), length(vec2(dFdx(p.y), dFdy(p.y)))), 1e-6);
}

vec3 encode(vec3 c) {
  return mix(1.055 * pow(max(c, 1e-6), vec3(1 / 2.4)) - 0.055, c * 12.92, lessThanEqual(c, vec3(0.0031308)));
}

vec4 look(texture2D t, vec2 uv, uint flags) {
  vec4 c = (flags & NEAREST) != 0 ? textureLod(sampler2D(t, nearest), uv, 0) : textureLod(sampler2D(t, smoothly), uv, 0);
  if ((flags & ENCODE) != 0) c.rgb = encode(c.rgb);
  if ((flags & OPAQUE) != 0) c.a = 1;
  return c;
}

// The integral of a Gaussian, good to a thousandth.
vec2 erf2(vec2 x) {
  vec2 s = sign(x), a = abs(x);
  vec2 t = 1 + (0.278393 + (0.230389 + 0.078108 * a * a) * a) * a;
  t *= t;
  return s - s / (t * t);
}

// A blurred rounded rectangle: exact across, sampled along.
float softBox(vec2 p, vec4 rect, float r, float sigma) {
  vec2 middle = rect.zw * 0.5, q = p - rect.xy - middle;
  float low = q.y - middle.y, high = q.y + middle.y;
  float start = clamp(-3 * sigma, low, high), end = clamp(3 * sigma, low, high);
  float stride = (end - start) / 8, y = start + stride * 0.5, sum = 0;
  for (int i = 0; i < 8; i++) {
    float d = min(middle.y - r - abs(q.y - y), 0);
    float curved = middle.x - r + sqrt(max(0, r * r - d * d));
    vec2 side = 0.5 + 0.5 * erf2((q.x + vec2(-curved, curved)) * (0.70710678 / sigma));
    sum += (side.y - side.x) * exp(-y * y / (2 * sigma * sigma)) / (2.50662827 * sigma) * stride;
    y += stride;
  }
  return saturate(sum);
}

vec4 gradient(float t, uint n) {
  Stops s = Stops(Table(push.fragmentTable).at[1]);
  vec4 c = s.color[0];
  for (uint i = 1; i < n; i++) {
    float a = s.at[(i - 1) / 4][(i - 1) % 4], b = s.at[i / 4][i % 4];
    if (t >= a) c = mix(s.color[i - 1], s.color[i], b > a ? saturate((t - a) / (b - a)) : 1);
  }
  return vec4(c.rgb * c.a, c.a);  // Mixed straight, as Core Animation does
}

void main() {
  Draw d = Draw(Table(push.fragmentTable).at[0]);
  uint kind = d.mode.x, flags = d.mode.z;
  vec2 p = place, px = pixel(p);
  vec2 uv = d.uv.xy + (p - d.place.xy) / d.place.zw * d.uv.zw;
  vec4 c = d.color;
  switch (kind) {
  case SOLID:
    c *= cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  case IMAGE:
    c *= look(first, uv, flags) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  case BORDER: {
    float w = d.extra.x;
    vec4 inner = vec4(d.shape.xy + w, d.shape.zw - 2 * w);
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
    vec2 v = d.place.zw - d.place.xy;
    float t = dot(p - d.place.xy, v) / max(dot(v, v), 1e-9);
    c *= gradient(t, d.mode.w) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  }
  case RADIAL: {
    vec2 v = (p - d.place.xy) / max(abs(d.place.zw - d.place.xy), 1e-6);
    c *= gradient(length(v), d.mode.w) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  }
  case CONIC: {
    vec2 v = p - d.place.xy, e = d.place.zw - d.place.xy;
    float t = fract((atan(v.y, v.x) - atan(e.y, e.x)) / 6.28318531 + 1);
    c *= gradient(t, d.mode.w) * cover(p, px, d.shape, d.radii, d.extra.y);
    break;
  }
  case MASKED:
    c *= look(first, uv, flags) * look(second, uv, flags).a;
    break;
  case BLUR: {
    // One direction of a Gaussian, two texels to a tap.
    float sigma = d.extra.x;
    vec4 sum = textureLod(sampler2D(first, smoothly), uv, 0);
    float total = 1;
    int reach = min(int(ceil(sigma * 3)), 96);
    for (int k = 1; k <= reach; k += 2) {
      float a = exp(-float(k * k) / (2 * sigma * sigma)), b = exp(-float((k + 1) * (k + 1)) / (2 * sigma * sigma));
      float w = a + b, o = k + b / max(w, 1e-9);
      sum += w * (textureLod(sampler2D(first, smoothly), uv + d.extra.zw * o, 0) + textureLod(sampler2D(first, smoothly), uv - d.extra.zw * o, 0));
      total += 2 * w;
    }
    c *= sum / total;
    break;
  }
  case FADE:
    c *= mix(look(first, uv, flags), look(second, uv, flags), d.extra.z);
    break;
  }
  vec2 at = gl_FragCoord.xy + d.region.xy;
  for (uint k = 0; k < d.mode.y; k++) {
    vec3 h = d.clips[k].m0.xyz * at.x + d.clips[k].m1.xyz * at.y + d.clips[k].m2.xyz;
    vec2 q = h.xy / h.z;
    c *= cover(q, pixel(q), d.clips[k].rect, d.clips[k].radii, d.clips[k].extra.x);
  }
  color = c;
}

#endif
