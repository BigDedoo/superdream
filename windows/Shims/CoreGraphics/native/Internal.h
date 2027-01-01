#pragma once
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d2d1_3.h>
#include <d2d1_1helper.h>
#include <wincodec.h>
#include <wrl/client.h>
#include <algorithm>
#include <atomic>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <functional>
#include <memory>
#include <mutex>
#include <vector>
#include "CGNative.h"

namespace sd {
using Microsoft::WRL::ComPtr;

ID2D1Factory1 *factory();
IWICImagingFactory *wic();
// Makes device resources. Software targets of one factory share them freely.
ID2D1DeviceContext *resources();

struct Box {
  double x0, y0, x1, y1;
  bool empty() const { return !(x1 > x0 && y1 > y0); }
  Box operator&(const Box &b) const { return {std::max(x0, b.x0), std::max(y0, b.y0), std::min(x1, b.x1), std::min(y1, b.y1)}; }
  bool contains(const Box &b) const { return x0 <= b.x0 && y0 <= b.y0 && x1 >= b.x1 && y1 >= b.y1; }
  Box grown(double d) const { return {x0 - d, y0 - d, x1 + d, y1 + d}; }
  Box outward() const { return {std::floor(x0), std::floor(y0), std::ceil(x1), std::ceil(y1)}; }
  D2D1_RECT_F rect() const { return D2D1::RectF(float(x0), float(y0), float(x1), float(y1)); }
};
struct Point { double x, y; };
inline Point map(const SDAffine &m, double x, double y) { return {m.a * x + m.c * y + m.tx, m.b * x + m.d * y + m.ty}; }
Box mapBox(const SDAffine &m, const Box &b);
bool invert(const SDAffine &m, SDAffine &out);
inline D2D1_MATRIX_3X2_F matrix(const SDAffine &m) {
  return D2D1::Matrix3x2F(float(m.a), float(m.b), float(m.c), float(m.d), float(m.tx), float(m.ty));
}
Box pathBounds(const SDPath *, const SDAffine *);
// True for an upright rectangle, whose mapped box is then `out`.
bool pathIsRect(const SDPath *, const SDAffine *, Box &out);
ComPtr<ID2D1Geometry> makeGeometry(const SDPath *, const SDAffine *, bool evenOdd, bool filled);
ComPtr<ID2D1Geometry> polygon(const Point *, int count);
ID2D1StrokeStyle *strokeStyle(const SDPen &);

// A Direct2D target over plain memory holding premultiplied RGBA or BGRA.
struct Surface {
  uint8_t *memory = nullptr;
  std::unique_ptr<uint8_t[]> own;
  int width = 0, height = 0, stride = 0;
  bool bgra = false;
  int ox = 0, oy = 0;  // canvas pixel at the surface's corner
  ComPtr<ID2D1DeviceContext> dc;
  ComPtr<ID2D1SolidColorBrush> brush;
  bool drawing = false;
  std::vector<SDClip *> pushed;

  Surface(uint8_t *memory, int width, int height, int stride, bool bgra);
  Surface(const Box &pixels, bool bgra);  // own zeroed memory
  ~Surface();
  Box bounds() const { return {double(ox), double(oy), double(ox + width), double(oy + height)}; }
  ID2D1DeviceContext *begin(const SDClip *clip);  // ready to draw inside `clip`, in canvas pixels
  void transform(const SDAffine *);               // drawing space to canvas pixels; null for identity
  ID2D1SolidColorBrush *solid(const float c[4], float alpha);
  void end();
  ComPtr<ID2D1Bitmap1> bitmap();  // a copy of the pixels; ends drawing
 private:
  void setClip(const SDClip *);
};

ComPtr<ID2D1Bitmap1> makeBitmap(const void *pixels, int width, int height, int stride, bool bgra);

// Composites `source` into `target`. Both hold premultiplied pixels in the same channel order.
// `coverage` (alpha channel) is needed by modes that change pixels where the source is clear.
bool blendNeedsCoverage(int mode);
void blendPixels(int mode, uint8_t *target, int targetStride, const uint8_t *source, int sourceStride,
                 const uint8_t *coverage, int coverageStride, int width, int height, bool opaque, bool bgra);

// Gaussian blur of a single channel, in place.
void blur(std::vector<float> &pixels, int width, int height, double sigma);
}  // namespace sd

struct SDImage {
  std::atomic<int> references{1};
  int width, height;
  Microsoft::WRL::ComPtr<ID2D1Bitmap1> bitmap;
};

struct SDClip {
  enum Kind { Rect, Path, Mask } kind;
  std::atomic<int> references{1};
  SDClip *parent;
  sd::Box box;      // this node alone
  sd::Box bounds;   // with all ancestors
  int depth;
  Microsoft::WRL::ComPtr<ID2D1Geometry> geometry;
  Microsoft::WRL::ComPtr<ID2D1Bitmap1> mask;  // covers `box`, which is whole pixels
};
inline void retain(SDClip *c) { if (c) c->references++; }
