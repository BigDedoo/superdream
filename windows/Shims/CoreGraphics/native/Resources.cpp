// Factories, geometry, images and clips.
#include "Internal.h"
#include <map>
#include <tuple>

namespace sd {
static void check(HRESULT r, const char *what) {
  if (FAILED(r)) { fprintf(stderr, "CoreGraphics: %s failed (%08lx)\n", what, r); }
}

struct Shared {
  ComPtr<ID2D1Factory1> d2d;
  ComPtr<IWICImagingFactory> wic;
  uint32_t pixel = 0;
  std::unique_ptr<Surface> surface;
  Shared() {
    CO_MTA_USAGE_COOKIE cookie;
    CoIncrementMTAUsage(&cookie);  // any thread may call in without initialising COM
    check(D2D1CreateFactory(D2D1_FACTORY_TYPE_MULTI_THREADED, IID_PPV_ARGS(&d2d)), "Direct2D");
    check(CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&wic)), "WIC");
  }
};
static Shared &shared() { static Shared *s = new Shared; return *s; }  // never destroyed: threads may outlive main
ID2D1Factory1 *factory() { return shared().d2d.Get(); }
IWICImagingFactory *wic() { return shared().wic.Get(); }
ID2D1DeviceContext *resources() {
  static Surface *s = new Surface({0, 0, 1, 1}, false);
  return s->dc.Get();
}

Box mapBox(const SDAffine &m, const Box &b) {
  Point p[4] = {map(m, b.x0, b.y0), map(m, b.x1, b.y0), map(m, b.x0, b.y1), map(m, b.x1, b.y1)};
  Box r{p[0].x, p[0].y, p[0].x, p[0].y};
  for (auto &q : p) r = {std::min(r.x0, q.x), std::min(r.y0, q.y), std::max(r.x1, q.x), std::max(r.y1, q.y)};
  return r;
}
bool invert(const SDAffine &m, SDAffine &o) {
  double det = m.a * m.d - m.b * m.c;
  if (det == 0 || !std::isfinite(det)) return false;
  double k = 1 / det;
  o = {m.d * k, -m.b * k, -m.c * k, m.a * k, (m.c * m.ty - m.d * m.tx) * k, (m.b * m.tx - m.a * m.ty) * k};
  return true;
}

static int pointCount(uint8_t verb) { return verb == SDVerbClose ? 0 : verb == SDVerbQuad ? 2 : verb == SDVerbCubic ? 3 : 1; }

Box pathBounds(const SDPath *path, const SDAffine *m) {
  int n = 0;
  for (int i = 0; i < path->count; i++) n += pointCount(path->verbs[i]);
  Box r{1, 1, 0, 0};
  for (int i = 0; i < n; i++) {
    Point p = map(*m, path->points[i * 2], path->points[i * 2 + 1]);
    if (!std::isfinite(p.x) || !std::isfinite(p.y)) return {0, 0, 0, 0};
    if (i == 0) r = {p.x, p.y, p.x, p.y};
    else r = {std::min(r.x0, p.x), std::min(r.y0, p.y), std::max(r.x1, p.x), std::max(r.y1, p.y)};
  }
  return r;
}

bool pathIsRect(const SDPath *path, const SDAffine *m, Box &out) {
  static const uint8_t verbs[5] = {SDVerbMove, SDVerbLine, SDVerbLine, SDVerbLine, SDVerbClose};
  if (path->count != 5 || memcmp(path->verbs, verbs, 5)) return false;
  Point p[4];
  for (int i = 0; i < 4; i++) p[i] = map(*m, path->points[i * 2], path->points[i * 2 + 1]);
  auto same = [](double a, double b) { return std::abs(a - b) < 1e-7; };
  bool flat = same(p[0].y, p[1].y) && same(p[1].x, p[2].x) && same(p[2].y, p[3].y) && same(p[3].x, p[0].x);
  bool tall = same(p[0].x, p[1].x) && same(p[1].y, p[2].y) && same(p[2].x, p[3].x) && same(p[3].y, p[0].y);
  if (!flat && !tall) return false;
  out = {std::min(p[0].x, p[2].x), std::min(p[0].y, p[2].y), std::max(p[0].x, p[2].x), std::max(p[0].y, p[2].y)};
  return true;
}

ComPtr<ID2D1Geometry> makeGeometry(const SDPath *path, const SDAffine *m, bool evenOdd, bool filled) {
  ComPtr<ID2D1PathGeometry> g;
  ComPtr<ID2D1GeometrySink> sink;
  if (FAILED(factory()->CreatePathGeometry(&g)) || FAILED(g->Open(&sink))) return nullptr;
  sink->SetFillMode(evenOdd ? D2D1_FILL_MODE_ALTERNATE : D2D1_FILL_MODE_WINDING);
  const double *p = path->points;
  bool open = false;
  D2D1_POINT_2F start{};
  auto at = [&](int i) {
    Point q = map(*m, p[i * 2], p[i * 2 + 1]);
    return D2D1::Point2F(float(q.x), float(q.y));
  };
  auto figure = [&] {
    if (!open) sink->BeginFigure(start, filled ? D2D1_FIGURE_BEGIN_FILLED : D2D1_FIGURE_BEGIN_HOLLOW);
    open = true;
  };
  for (int i = 0; i < path->count; i++) {
    switch (path->verbs[i]) {
      case SDVerbMove:
        if (open) sink->EndFigure(D2D1_FIGURE_END_OPEN);
        open = false;
        start = at(0);
        p += 2;
        break;
      case SDVerbLine: figure(); sink->AddLine(at(0)); p += 2; break;
      case SDVerbQuad: figure(); sink->AddQuadraticBezier({at(0), at(1)}); p += 4; break;
      case SDVerbCubic: figure(); sink->AddBezier({at(0), at(1), at(2)}); p += 6; break;
      case SDVerbClose:
        if (open) sink->EndFigure(D2D1_FIGURE_END_CLOSED);
        open = false;
        break;
    }
  }
  if (open) sink->EndFigure(D2D1_FIGURE_END_OPEN);
  if (FAILED(sink->Close())) return nullptr;
  return g;
}

ComPtr<ID2D1Geometry> polygon(const Point *p, int count) {
  ComPtr<ID2D1PathGeometry> g;
  ComPtr<ID2D1GeometrySink> sink;
  if (FAILED(factory()->CreatePathGeometry(&g)) || FAILED(g->Open(&sink))) return nullptr;
  sink->BeginFigure(D2D1::Point2F(float(p[0].x), float(p[0].y)), D2D1_FIGURE_BEGIN_FILLED);
  for (int i = 1; i < count; i++) sink->AddLine(D2D1::Point2F(float(p[i].x), float(p[i].y)));
  sink->EndFigure(D2D1_FIGURE_END_CLOSED);
  return FAILED(sink->Close()) ? nullptr : g;
}

ID2D1StrokeStyle *strokeStyle(const SDPen &pen) {
  static std::mutex lock;
  static std::map<std::tuple<int, int, float>, ComPtr<ID2D1StrokeStyle>> styles;
  std::lock_guard<std::mutex> hold(lock);
  auto &s = styles[{pen.cap, pen.join, float(pen.miter)}];
  if (!s) {
    D2D1_CAP_STYLE cap = pen.cap == 1 ? D2D1_CAP_STYLE_ROUND : pen.cap == 2 ? D2D1_CAP_STYLE_SQUARE : D2D1_CAP_STYLE_FLAT;
    D2D1_LINE_JOIN join = pen.join == 1 ? D2D1_LINE_JOIN_ROUND : pen.join == 2 ? D2D1_LINE_JOIN_BEVEL : D2D1_LINE_JOIN_MITER_OR_BEVEL;
    factory()->CreateStrokeStyle(D2D1::StrokeStyleProperties(cap, cap, cap, join, float(std::max(1.0, pen.miter))), nullptr, 0, &s);
  }
  return s.Get();
}

ComPtr<ID2D1Bitmap1> makeBitmap(const void *pixels, int width, int height, int stride, bool bgra) {
  ComPtr<ID2D1Bitmap1> b;
  auto format = bgra ? DXGI_FORMAT_B8G8R8A8_UNORM : DXGI_FORMAT_R8G8B8A8_UNORM;
  check(resources()->CreateBitmap(D2D1::SizeU(width, height), pixels, stride,
                                  D2D1::BitmapProperties1(D2D1_BITMAP_OPTIONS_NONE, D2D1::PixelFormat(format, D2D1_ALPHA_MODE_PREMULTIPLIED)), &b),
        "bitmap");
  return b;
}
}  // namespace sd

using namespace sd;

void *SDSharedD2DFactory(void) { return factory(); }
void *SDSharedWICFactory(void) { return wic(); }

// MARK: Images

void SDConvertToRGBA(const void *from, int width, int height, int stride, int format, int alpha, void *to, int toStride) {
  for (int y = 0; y < height; y++) {
    const uint8_t *s = (const uint8_t *)from + size_t(y) * stride;
    uint8_t *d = (uint8_t *)to + size_t(y) * toStride;
    if (format == SDFormatRGBA && alpha == SDAlphaPremultiplied) { memcpy(d, s, size_t(width) * 4); continue; }
    for (int x = 0; x < width; x++, d += 4) {
      unsigned r, g, b, a;
      switch (format) {
        case SDFormatGray: r = g = b = *s++; a = 255; break;
        case SDFormatAlpha: r = g = b = 0; a = *s++; break;
        case SDFormatBGRA: b = s[0]; g = s[1]; r = s[2]; a = s[3]; s += 4; break;
        case SDFormatARGB: a = s[0]; r = s[1]; g = s[2]; b = s[3]; s += 4; break;
        case SDFormatABGR: a = s[0]; b = s[1]; g = s[2]; r = s[3]; s += 4; break;
        default: r = s[0]; g = s[1]; b = s[2]; a = s[3]; s += 4; break;
      }
      if (alpha == SDAlphaNone) a = 255;
      if (alpha == SDAlphaStraight && a < 255) { r = (r * a + 127) / 255; g = (g * a + 127) / 255; b = (b * a + 127) / 255; }
      d[0] = uint8_t(r); d[1] = uint8_t(g); d[2] = uint8_t(b); d[3] = uint8_t(a);
    }
  }
}

SDImage *SDImageCreateRGBA(const void *pixels, int width, int height, int stride) {
  auto bitmap = makeBitmap(pixels, width, height, stride, false);
  if (!bitmap) return nullptr;
  auto *i = new SDImage;
  i->width = width; i->height = height; i->bitmap = bitmap;
  return i;
}
SDImage *SDImageCreate(const void *pixels, int width, int height, int stride, int format, int alpha) {
  if (format == SDFormatRGBA && alpha == SDAlphaPremultiplied) return SDImageCreateRGBA(pixels, width, height, stride);
  std::unique_ptr<uint8_t[]> rgba(new uint8_t[size_t(width) * height * 4]);
  SDConvertToRGBA(pixels, width, height, stride, format, alpha, rgba.get(), width * 4);
  return SDImageCreateRGBA(rgba.get(), width, height, width * 4);
}
void SDImageDestroy(SDImage *i) { if (i && --i->references == 0) delete i; }

// MARK: Clips

static SDClip *node(SDClip *parent, SDClip::Kind kind, Box box) {
  auto *c = new SDClip;
  c->kind = kind; c->parent = parent; c->box = box;
  c->bounds = parent ? box & parent->bounds : box;
  c->depth = parent ? parent->depth + 1 : 1;
  retain(parent);
  return c;
}
void SDClipRelease(SDClip *c) {
  while (c && --c->references == 0) { SDClip *up = c->parent; delete c; c = up; }
}
SDClip *SDClipRect(SDClip *parent, const SDRect *r) { return node(parent, SDClip::Rect, {r->x, r->y, r->x + r->w, r->y + r->h}); }
SDClip *SDClipPath(SDClip *parent, const SDPath *path, const SDAffine *m, int evenOdd) {
  Box box;
  if (pathIsRect(path, m, box)) return node(parent, SDClip::Rect, box);
  box = pathBounds(path, m);
  auto *c = node(parent, box.empty() ? SDClip::Rect : SDClip::Path, box);
  if (c->kind == SDClip::Path) c->geometry = makeGeometry(path, m, evenOdd, true);
  return c;
}
SDClip *SDClipMask(SDClip *parent, SDImage *image, const SDAffine *unit, int luminance, int sample) {
  Box box = mapBox(*unit, {0, 0, double(image->width), double(image->height)}).outward();
  Box area = (parent ? box & parent->bounds : box).outward() & Box{-16384, -16384, 32768, 32768};
  if (area.empty() || area.x1 - area.x0 > 16384 || area.y1 - area.y0 > 16384) return node(parent, SDClip::Rect, {0, 0, 0, 0});
  auto *c = node(parent, SDClip::Mask, area);
  Surface s(area, false);
  SDState plain{};
  plain.alpha = 1;
  auto *dc = s.begin(nullptr);
  s.transform(unit);
  auto r = D2D1::RectF(0, 0, float(image->width), float(image->height));
  dc->DrawBitmap(image->bitmap.Get(), &r, 1,
                 sample == SDSampleNearest ? D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR
                 : sample == SDSampleHigh ? D2D1_INTERPOLATION_MODE_HIGH_QUALITY_CUBIC : D2D1_INTERPOLATION_MODE_LINEAR);
  s.end();
  if (luminance) {
    for (int y = 0; y < s.height; y++) {
      uint8_t *p = s.memory + size_t(y) * s.stride;
      for (int x = 0; x < s.width; x++, p += 4) p[3] = uint8_t((p[0] * 54 + p[1] * 183 + p[2] * 19 + 128) >> 8);
    }
  }
  c->mask = s.bitmap();
  return c;
}

// MARK: Stroke outlines

namespace {
struct Collector : ID2D1SimplifiedGeometrySink {
  std::vector<uint8_t> verbs;
  std::vector<double> points;
  void add(D2D1_POINT_2F p) { points.push_back(p.x); points.push_back(p.y); }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void **o) override { *o = nullptr; return E_NOINTERFACE; }
  ULONG STDMETHODCALLTYPE AddRef() override { return 1; }
  ULONG STDMETHODCALLTYPE Release() override { return 1; }
  void STDMETHODCALLTYPE SetFillMode(D2D1_FILL_MODE) override {}
  void STDMETHODCALLTYPE SetSegmentFlags(D2D1_PATH_SEGMENT) override {}
  void STDMETHODCALLTYPE BeginFigure(D2D1_POINT_2F p, D2D1_FIGURE_BEGIN) override { verbs.push_back(SDVerbMove); add(p); }
  void STDMETHODCALLTYPE AddLines(const D2D1_POINT_2F *p, UINT32 n) override {
    for (UINT32 i = 0; i < n; i++) { verbs.push_back(SDVerbLine); add(p[i]); }
  }
  void STDMETHODCALLTYPE AddBeziers(const D2D1_BEZIER_SEGMENT *b, UINT32 n) override {
    for (UINT32 i = 0; i < n; i++) { verbs.push_back(SDVerbCubic); add(b[i].point1); add(b[i].point2); add(b[i].point3); }
  }
  void STDMETHODCALLTYPE EndFigure(D2D1_FIGURE_END) override { verbs.push_back(SDVerbClose); }
  HRESULT STDMETHODCALLTYPE Close() override { return S_OK; }
};
}  // namespace

static SDOwnedPath collect(const Collector &c) {
  SDOwnedPath out{};
  out.count = int(c.verbs.size());
  out.pointCount = int(c.points.size() / 2);
  out.verbs = (uint8_t *)malloc(c.verbs.size() + 1);
  out.points = (double *)malloc(c.points.size() * sizeof(double) + 1);
  if (!c.verbs.empty()) memcpy(out.verbs, c.verbs.data(), c.verbs.size());
  if (!c.points.empty()) memcpy(out.points, c.points.data(), c.points.size() * sizeof(double));
  return out;
}

SDOwnedPath SDPathStroke(const SDPath *path, const SDPen *pen, double tolerance) {
  SDAffine identity{1, 0, 0, 1, 0, 0};
  SDOwnedPath out{};
  if (!(pen->width > 0)) return out;
  auto g = makeGeometry(path, &identity, false, false);
  // Widening leaves overlapping pieces; outlining their union gives one clean boundary for any fill rule.
  ComPtr<ID2D1PathGeometry> wide;
  ComPtr<ID2D1GeometrySink> sink;
  if (!g || FAILED(factory()->CreatePathGeometry(&wide)) || FAILED(wide->Open(&sink))) return out;
  sink->SetFillMode(D2D1_FILL_MODE_WINDING);
  if (FAILED(g->Widen(float(pen->width), strokeStyle(*pen), nullptr, float(tolerance), sink.Get())) || FAILED(sink->Close())) return out;
  Collector c;
  if (FAILED(wide->Outline(nullptr, float(tolerance), &c))) return out;
  return collect(c);
}

SDOwnedPath SDPathNormalize(const SDPath *path, int evenOdd, double tolerance) {
  SDAffine identity{1, 0, 0, 1, 0, 0};
  SDOwnedPath out{};
  auto g = makeGeometry(path, &identity, evenOdd != 0, true);
  if (!g) return out;
  Collector c;
  if (FAILED(g->Outline(nullptr, float(tolerance), &c))) return out;
  return collect(c);
}
void SDPathFree(SDOwnedPath p) { free(p.verbs); free(p.points); }
