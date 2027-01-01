// What Direct2D does not do on a plain software target: blend modes and blurs.
#include "Internal.h"

namespace sd {
namespace {
struct C { float r, g, b; };
float lum(C c) { return 0.3f * c.r + 0.59f * c.g + 0.11f * c.b; }
C clipColor(C c) {
  float l = lum(c), n = std::min({c.r, c.g, c.b}), x = std::max({c.r, c.g, c.b});
  auto f = [&](float v) {
    if (n < 0) v = l + (v - l) * l / (l - n);
    return v;
  };
  auto h = [&](float v) {
    if (x > 1) v = l + (v - l) * (1 - l) / (x - l);
    return v;
  };
  if (n < 0) c = {f(c.r), f(c.g), f(c.b)};
  if (x > 1) c = {h(c.r), h(c.g), h(c.b)};
  return c;
}
C setLum(C c, float l) { float d = l - lum(c); return clipColor({c.r + d, c.g + d, c.b + d}); }
float sat(C c) { return std::max({c.r, c.g, c.b}) - std::min({c.r, c.g, c.b}); }
C setSat(C c, float s) {
  float n = std::min({c.r, c.g, c.b}), x = std::max({c.r, c.g, c.b});
  if (x <= n) return {0, 0, 0};
  float k = s / (x - n);
  return {(c.r - n) * k, (c.g - n) * k, (c.b - n) * k};
}
float channel(int mode, float b, float s) {
  switch (mode) {
    case 1: return b * s;
    case 2: return b + s - b * s;
    case 3: return channel(9, s, b);
    case 4: return std::min(b, s);
    case 5: return std::max(b, s);
    case 6: return b <= 0 ? 0 : s >= 1 ? 1 : std::min(1.f, b / (1 - s));
    case 7: return b >= 1 ? 1 : s <= 0 ? 0 : 1 - std::min(1.f, (1 - b) / s);
    case 8: {
      if (s <= 0.5f) return b - (1 - 2 * s) * b * (1 - b);
      float d = b <= 0.25f ? ((16 * b - 12) * b + 4) * b : std::sqrt(b);
      return b + (2 * s - 1) * (d - b);
    }
    case 9: return s <= 0.5f ? b * 2 * s : channel(2, b, 2 * s - 1);
    case 10: return std::abs(b - s);
    case 11: return b + s - 2 * b * s;
    default: return s;
  }
}
C mix(int mode, C b, C s) {
  switch (mode) {
    case 12: return setLum(setSat(s, sat(b)), lum(b));
    case 13: return setLum(setSat(b, sat(s)), lum(b));
    case 14: return setLum(s, lum(b));
    case 15: return setLum(b, lum(s));
    default: return {channel(mode, b.r, s.r), channel(mode, b.g, s.g), channel(mode, b.b, s.b)};
  }
}
enum { Clear = 16, Copy, SourceIn, SourceOut, SourceAtop, DestOver, DestIn, DestOut, DestAtop, Xor, PlusDarker, PlusLighter };
}  // namespace

bool blendNeedsCoverage(int m) { return m == Clear || m == Copy || m == SourceIn || m == SourceOut || m == DestIn || m == DestAtop; }

void blendPixels(int mode, uint8_t *target, int targetStride, const uint8_t *source, int sourceStride,
                 const uint8_t *coverage, int coverageStride, int width, int height, bool opaque, bool bgra) {
  const float k = 1 / 255.f;
  for (int y = 0; y < height; y++) {
    uint8_t *d = target + size_t(y) * targetStride;
    const uint8_t *s = source + size_t(y) * sourceStride;
    const uint8_t *v = coverage ? coverage + size_t(y) * coverageStride : nullptr;
    for (int x = 0; x < width; x++, d += 4, s += 4) {
      float cover = 0;
      if (v) { cover = v[x * 4 + 3] * k; if (cover == 0) continue; }
      else if (s[3] == 0) continue;
      float S[4] = {s[0] * k, s[1] * k, s[2] * k, s[3] * k};
      float D[4] = {d[0] * k, d[1] * k, d[2] * k, opaque ? 1 : d[3] * k};
      float R[4];
      float sa = S[3], da = D[3];
      if (mode >= 1 && mode <= 15) {
        C cs{S[0] / sa, S[1] / sa, S[2] / sa}, cd = da > 0 ? C{D[0] / da, D[1] / da, D[2] / da} : C{0, 0, 0};
        if (bgra) { std::swap(cs.r, cs.b); std::swap(cd.r, cd.b); }
        C m = mix(mode, cd, cs);
        if (bgra) std::swap(m.r, m.b);
        float f = sa * da;
        R[0] = S[0] * (1 - da) + D[0] * (1 - sa) + f * m.r;
        R[1] = S[1] * (1 - da) + D[1] * (1 - sa) + f * m.g;
        R[2] = S[2] * (1 - da) + D[2] * (1 - sa) + f * m.b;
        R[3] = sa + da - f;
      } else {
        for (int i = 0; i < 4; i++) {
          switch (mode) {
            case Clear: R[i] = D[i] * (1 - cover); break;
            case Copy: R[i] = D[i] * (1 - cover) + S[i]; break;
            case SourceIn: R[i] = D[i] * (1 - cover) + S[i] * da; break;
            case SourceOut: R[i] = D[i] * (1 - cover) + S[i] * (1 - da); break;
            case DestIn: R[i] = D[i] * (1 - cover) + D[i] * sa; break;
            case DestAtop: R[i] = D[i] * (1 - cover) + S[i] * (1 - da) + D[i] * sa; break;
            case SourceAtop: R[i] = S[i] * da + D[i] * (1 - sa); break;
            case DestOver: R[i] = S[i] * (1 - da) + D[i]; break;
            case DestOut: R[i] = D[i] * (1 - sa); break;
            case Xor: R[i] = S[i] * (1 - da) + D[i] * (1 - sa); break;
            case PlusLighter: R[i] = S[i] + D[i]; break;
            case PlusDarker: R[i] = i == 3 ? sa + da : std::min(1.f, sa + da) - ((da - D[i]) + (sa - S[i])); break;
            default: R[i] = S[i] + D[i] * (1 - sa); break;
          }
        }
      }
      float a = std::min(1.f, std::max(0.f, R[3]));
      for (int i = 0; i < 3; i++) d[i] = uint8_t(std::min(a, std::max(0.f, R[i])) * 255 + 0.5f);
      d[3] = opaque ? 255 : uint8_t(a * 255 + 0.5f);
    }
  }
}

static void gaussianRows(const float *in, float *out, int w, int h, const std::vector<float> &kernel) {
  int r = int(kernel.size()) - 1;
  // Writes transposed so that two calls blur both axes.
  for (int y = 0; y < h; y++) {
    const float *s = in + size_t(y) * w;
    for (int x = 0; x < w; x++) {
      float v = s[x] * kernel[0];
      for (int i = 1; i <= r; i++) {
        if (x >= i) v += s[x - i] * kernel[i];
        if (x + i < w) v += s[x + i] * kernel[i];
      }
      out[size_t(x) * h + y] = v;
    }
  }
}

void blur(std::vector<float> &pixels, int width, int height, double sigma) {
  if (sigma < 0.05) return;
  int r = std::max(1, int(std::ceil(sigma * 3)));
  std::vector<float> kernel(r + 1);
  double sum = 0;
  for (int i = 0; i <= r; i++) { double v = std::exp(-i * i / (2 * sigma * sigma)); kernel[i] = float(v); sum += i ? 2 * v : v; }
  for (auto &v : kernel) v = float(v / sum);
  std::vector<float> other(pixels.size());
  gaussianRows(pixels.data(), other.data(), width, height, kernel);
  gaussianRows(other.data(), pixels.data(), height, width, kernel);
}
}  // namespace sd
