// Drawing. Operations batch inside one BeginDraw/EndDraw until somebody needs the pixels.
#include "Internal.h"

namespace sd {
namespace {
// Lets Direct2D render straight into memory we do not own.
struct Memory final : IWICBitmap, IWICBitmapLock {
  std::atomic<ULONG> count{1};
  uint8_t *bytes;
  UINT width, height, stride;
  GUID format;
  WICRect area;
  Memory(uint8_t *b, UINT w, UINT h, UINT s, GUID f) : bytes(b), width(w), height(h), stride(s), format(f), area{0, 0, INT(w), INT(h)} {}
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void **out) override {
    if (id == __uuidof(IUnknown) || id == __uuidof(IWICBitmap) || id == __uuidof(IWICBitmapSource)) *out = static_cast<IWICBitmap *>(this);
    else if (id == __uuidof(IWICBitmapLock)) *out = static_cast<IWICBitmapLock *>(this);
    else { *out = nullptr; return E_NOINTERFACE; }
    AddRef();
    return S_OK;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++count; }
  ULONG STDMETHODCALLTYPE Release() override { ULONG n = --count; if (!n) delete this; return n; }
  HRESULT STDMETHODCALLTYPE GetSize(UINT *w, UINT *h) override { *w = width; *h = height; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetPixelFormat(WICPixelFormatGUID *f) override { *f = format; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetResolution(double *x, double *y) override { *x = *y = 96; return S_OK; }
  HRESULT STDMETHODCALLTYPE CopyPalette(IWICPalette *) override { return WINCODEC_ERR_PALETTEUNAVAILABLE; }
  HRESULT STDMETHODCALLTYPE CopyPixels(const WICRect *r, UINT s, UINT, BYTE *out) override {
    WICRect a = r ? *r : WICRect{0, 0, INT(width), INT(height)};
    for (int y = 0; y < a.Height; y++) memcpy(out + size_t(y) * s, bytes + size_t(a.Y + y) * stride + a.X * 4, size_t(a.Width) * 4);
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE Lock(const WICRect *r, DWORD, IWICBitmapLock **out) override {
    area = r ? *r : WICRect{0, 0, INT(width), INT(height)};
    *out = this;
    AddRef();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE SetPalette(IWICPalette *) override { return E_NOTIMPL; }
  HRESULT STDMETHODCALLTYPE SetResolution(double, double) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE GetStride(UINT *s) override { *s = stride; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetDataPointer(UINT *n, WICInProcPointer *p) override {
    *p = bytes + size_t(area.Y) * stride + area.X * 4;
    *n = stride * (area.Height - 1) + area.Width * 4;
    return S_OK;
  }
};
}  // namespace

Surface::Surface(uint8_t *m, int w, int h, int s, bool b) : memory(m), width(w), height(h), stride(s), bgra(b) {
  ComPtr<Memory> target;
  target.Attach(new Memory(m, w, h, s, b ? GUID_WICPixelFormat32bppPBGRA : GUID_WICPixelFormat32bppPRGBA));
  ComPtr<ID2D1RenderTarget> rt;
  auto format = D2D1::PixelFormat(b ? DXGI_FORMAT_B8G8R8A8_UNORM : DXGI_FORMAT_R8G8B8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED);
  HRESULT r = factory()->CreateWicBitmapRenderTarget(target.Get(), D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_SOFTWARE, format, 96, 96), &rt);
  if (SUCCEEDED(r)) r = rt.As(&dc);
  if (FAILED(r)) fprintf(stderr, "CoreGraphics: no render target for %d x %d (%08lx)\n", w, h, r);
}
static uint8_t *zeroed(size_t n) { return new uint8_t[n](); }
Surface::Surface(const Box &p, bool b)
    : Surface(zeroed(size_t(p.x1 - p.x0) * size_t(p.y1 - p.y0) * 4), int(p.x1 - p.x0), int(p.y1 - p.y0), int(p.x1 - p.x0) * 4, b) {
  own.reset(memory);
  ox = int(p.x0); oy = int(p.y0);
}
Surface::~Surface() { end(); }

void Surface::transform(const SDAffine *m) {
  auto t = m ? matrix(*m) : D2D1::Matrix3x2F::Identity();
  t.dx = float((m ? m->tx : 0) - ox); t.dy = float((m ? m->ty : 0) - oy);
  dc->SetTransform(t);
}
ID2D1SolidColorBrush *Surface::solid(const float c[4], float alpha) {
  D2D1_COLOR_F color{c[0], c[1], c[2], c[3] * alpha};
  if (!brush) dc->CreateSolidColorBrush(color, &brush); else brush->SetColor(color);
  return brush.Get();
}

static void pop(ID2D1DeviceContext *dc, SDClip *c) {
  if (c->kind == SDClip::Rect) dc->PopAxisAlignedClip(); else dc->PopLayer();
  SDClipRelease(c);
}
void Surface::setClip(const SDClip *clip) {
  int depth = clip ? clip->depth : 0;
  std::vector<SDClip *> chain(depth);
  for (const SDClip *c = clip; c; c = c->parent) chain[c->depth - 1] = const_cast<SDClip *>(c);
  size_t same = 0;
  while (same < pushed.size() && same < chain.size() && pushed[same] == chain[same]) same++;
  while (pushed.size() > same) { pop(dc.Get(), pushed.back()); pushed.pop_back(); }
  if (same == chain.size()) return;
  transform(nullptr);
  dc->SetAntialiasMode(D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
  for (size_t i = same; i < chain.size(); i++) {
    SDClip *c = chain[i];
    Box b = c->bounds.empty() ? Box{0, 0, 0, 0} : c->box;
    if (c->kind == SDClip::Rect) {
      dc->PushAxisAlignedClip(b.rect(), D2D1_ANTIALIAS_MODE_PER_PRIMITIVE);
    } else {
      auto p = D2D1::LayerParameters1((c->bounds.outward() & bounds()).rect());
      ComPtr<ID2D1BitmapBrush1> mask;
      if (c->kind == SDClip::Path) p.geometricMask = c->geometry.Get();
      else {
        dc->CreateBitmapBrush(c->mask.Get(), &mask);
        mask->SetInterpolationMode1(D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
        mask->SetTransform(D2D1::Matrix3x2F::Translation(float(b.x0), float(b.y0)));
        p.opacityBrush = mask.Get();
      }
      dc->PushLayer(p, nullptr);
    }
    retain(c);
    pushed.push_back(c);
  }
}
ID2D1DeviceContext *Surface::begin(const SDClip *clip) {
  if (!drawing) { dc->BeginDraw(); drawing = true; }
  setClip(clip);
  transform(nullptr);
  return dc.Get();
}
void Surface::end() {
  if (!drawing) return;
  while (!pushed.empty()) { pop(dc.Get(), pushed.back()); pushed.pop_back(); }
  HRESULT r = dc->EndDraw();
  drawing = false;
  if (FAILED(r)) fprintf(stderr, "CoreGraphics: drawing failed (%08lx)\n", r);
}
ComPtr<ID2D1Bitmap1> Surface::bitmap() { end(); return makeBitmap(memory, width, height, stride, bgra); }
}  // namespace sd

using namespace sd;

// Draws one operation. With `coverage` set it paints its shape in opaque white instead.
typedef std::function<void(Surface &, ID2D1DeviceContext *, float alpha, bool coverage)> Painter;

struct Layer {
  Surface surface;
  SDState state;
  Box bounds;
};

struct SDCanvas {
  uint8_t *user;
  int width, height, stride, format;
  bool opaque;
  std::unique_ptr<uint8_t[]> work;  // RGBA stand-in for layouts Direct2D cannot target
  std::unique_ptr<Surface> root;
  std::vector<std::unique_ptr<Layer>> layers;
  bool dirty = false;

  Surface &top() { return layers.empty() ? *root : layers.back()->surface; }
  // The caller may have changed its memory since the last sync.
  void load() {
    if (!work || dirty) return;
    dirty = true;
    if (format == SDFormatGray || format == SDFormatAlpha) {
      for (int y = 0; y < height; y++) {
        const uint8_t *s = user + size_t(y) * stride;
        uint8_t *d = work.get() + size_t(y) * width * 4;
        for (int x = 0; x < width; x++, d += 4) { d[0] = d[1] = d[2] = s[x]; d[3] = format == SDFormatGray ? 255 : s[x]; }
      }
    } else SDConvertToRGBA(user, width, height, stride, format, SDAlphaPremultiplied, work.get(), width * 4);
  }
  void store() {
    if (!work || !dirty) return;
    dirty = false;
    for (int y = 0; y < height; y++) {
      uint8_t *d = user + size_t(y) * stride;
      const uint8_t *s = work.get() + size_t(y) * width * 4;
      for (int x = 0; x < width; x++, s += 4) {
        switch (format) {
          case SDFormatGray: d[x] = uint8_t((s[0] * 54 + s[1] * 183 + s[2] * 19 + 128) >> 8); break;
          case SDFormatAlpha: d[x] = s[3]; break;
          case SDFormatARGB: d[x * 4] = s[3]; d[x * 4 + 1] = s[0]; d[x * 4 + 2] = s[1]; d[x * 4 + 3] = s[2]; break;
          default: d[x * 4] = s[3]; d[x * 4 + 1] = s[2]; d[x * 4 + 2] = s[1]; d[x * 4 + 3] = s[0]; break;
        }
      }
    }
  }

  void shadow(Surface &, const SDState &, const Box &bounds, const Painter &);
  void paint(const SDState &, const Box &bounds, const Painter &);
};

void SDCanvas::shadow(Surface &target, const SDState &state, const Box &bounds, const Painter &painter) {
  double sigma = state.shadowSigma, reach = std::ceil(sigma * 3) + 1;
  Box visible = target.bounds();
  if (state.clip) visible = visible & state.clip->bounds;
  // Only what can reach the visible area, in the unshifted shape's position.
  Box from{visible.x0 - state.shadowX, visible.y0 - state.shadowY, visible.x1 - state.shadowX, visible.y1 - state.shadowY};
  Box source = (bounds & from.grown(reach)).outward();
  if (source.empty()) return;
  Surface shape(source, target.bgra);
  painter(shape, shape.begin(nullptr), state.alpha, false);
  shape.end();
  // Wide blurs lose nothing at reduced resolution.
  int f = sigma > 6 ? std::min(8, int(sigma / 3)) : 1;
  int pad = int(std::ceil(reach / f)) + 1;
  int w = (shape.width + f - 1) / f + 2 * pad, h = (shape.height + f - 1) / f + 2 * pad;
  std::vector<float> a(size_t(w) * h);
  for (int y = 0; y < shape.height; y++) {
    const uint8_t *s = shape.memory + size_t(y) * shape.stride + 3;
    float *d = &a[size_t(y / f + pad) * w + pad];
    for (int x = 0; x < shape.width; x++) d[x / f] += s[x * 4];
  }
  blur(a, w, h, sigma / f);
  const float *c = state.shadowColor;
  float scale = c[3] / (f * f);
  std::unique_ptr<uint8_t[]> pixels(new uint8_t[size_t(w) * h * 4]);
  for (size_t i = 0; i < a.size(); i++) {
    float v = std::min(255.f, a[i] * scale);
    uint8_t *p = &pixels[i * 4];
    for (int k = 0; k < 3; k++) p[k] = uint8_t(std::min(1.f, std::max(0.f, c[k])) * v + 0.5f);
    p[3] = uint8_t(v + 0.5f);
  }
  auto bitmap = makeBitmap(pixels.get(), w, h, w * 4, false);
  auto *dc = target.begin(state.clip);
  float x = float(source.x0 - pad * f + state.shadowX), y = float(source.y0 - pad * f + state.shadowY);
  dc->DrawBitmap(bitmap.Get(), D2D1::RectF(x, y, x + w * f, y + h * f), 1, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR);
}

void SDCanvas::paint(const SDState &state, const Box &bounds, const Painter &painter) {
  Surface &s = top();
  if (!s.dc) return;
  if (layers.empty()) load();
  Box visible = s.bounds();
  if (state.clip) visible = visible & state.clip->bounds;
  if (visible.empty() || bounds.x1 < bounds.x0) return;
  if (state.shadow) shadow(s, state, bounds, painter);
  Box area = (bounds & visible).outward() & s.bounds();
  if (area.empty()) return;
  auto mode = state.aliased ? D2D1_ANTIALIAS_MODE_ALIASED : D2D1_ANTIALIAS_MODE_PER_PRIMITIVE;
  if (state.blend == 0) {
    auto *dc = s.begin(state.clip);
    dc->SetAntialiasMode(mode);
    painter(s, dc, state.alpha, false);
    return;
  }
  Surface source(area, s.bgra);
  auto *dc = source.begin(state.clip);
  dc->SetAntialiasMode(mode);
  painter(source, dc, state.alpha, false);
  source.end();
  std::unique_ptr<Surface> cover;
  if (blendNeedsCoverage(state.blend)) {
    cover = std::make_unique<Surface>(area, s.bgra);
    dc = cover->begin(state.clip);
    dc->SetAntialiasMode(mode);
    painter(*cover, dc, 1, true);
    cover->end();
  }
  s.end();
  blendPixels(state.blend, s.memory + size_t(source.oy - s.oy) * s.stride + size_t(source.ox - s.ox) * 4, s.stride,
              source.memory, source.stride, cover ? cover->memory : nullptr, source.stride, source.width, source.height,
              layers.empty() && opaque, s.bgra);
}

static const float white[4] = {1, 1, 1, 1};

SDCanvas *SDCanvasCreate(void *memory, int width, int height, int stride, int format, int opaque) {
  auto c = std::make_unique<SDCanvas>();
  c->user = (uint8_t *)memory;
  c->width = width; c->height = height; c->stride = stride; c->format = format; c->opaque = opaque;
  if (format == SDFormatRGBA || format == SDFormatBGRA) {
    c->root = std::make_unique<Surface>(c->user, width, height, stride, format == SDFormatBGRA);
  } else {
    c->work.reset(new uint8_t[size_t(width) * height * 4]);
    c->root = std::make_unique<Surface>(c->work.get(), width, height, width * 4, false);
  }
  return c->root->dc ? c.release() : nullptr;
}
void SDCanvasSync(SDCanvas *c) { c->root->end(); c->store(); }
void SDCanvasDestroy(SDCanvas *c) {
  while (!c->layers.empty()) SDCanvasEndLayer(c);
  SDCanvasSync(c);
  delete c;
}

// An innermost path clip that the operation covers completely is the shape to fill, which saves a layer.
static const SDClip *coveredPath(const SDState *s, const Box &region) {
  const SDClip *c = s->clip;
  return c && c->kind == SDClip::Path && !s->shadow && !s->aliased && c->geometry && region.contains(c->bounds) ? c : nullptr;
}

void SDCanvasFill(SDCanvas *c, const SDState *state, const SDPath *path, const SDAffine *m, int evenOdd, const float color[4]) {
  Box box;
  if (pathIsRect(path, m, box)) {
    if (box.empty()) return;
    if (auto *clip = coveredPath(state, box)) {
      SDState s = *state;
      s.clip = clip->parent;
      return c->paint(s, clip->box, [&](Surface &t, ID2D1DeviceContext *dc, float alpha, bool cover) {
        dc->FillGeometry(clip->geometry.Get(), cover ? t.solid(white, 1) : t.solid(color, alpha));
      });
    }
    return c->paint(*state, box, [&](Surface &t, ID2D1DeviceContext *dc, float alpha, bool cover) {
      dc->FillRectangle(box.rect(), cover ? t.solid(white, 1) : t.solid(color, alpha));
    });
  }
  box = pathBounds(path, m);
  if (box.empty()) return;
  Box seen = c->top().bounds();
  if (state->clip) seen = seen & state->clip->bounds;
  if (!state->shadow && (box & seen).empty()) return;
  auto g = makeGeometry(path, m, evenOdd, true);
  if (!g) return;
  c->paint(*state, box, [&](Surface &t, ID2D1DeviceContext *dc, float alpha, bool cover) {
    dc->FillGeometry(g.Get(), cover ? t.solid(white, 1) : t.solid(color, alpha));
  });
}

void SDCanvasStroke(SDCanvas *c, const SDState *state, const SDPath *path, const SDAffine *m, const SDPen *pen, const float color[4]) {
  SDAffine identity{1, 0, 0, 1, 0, 0};
  Box box = pathBounds(path, &identity);
  if (box.x1 < box.x0 || !(pen->width > 0)) return;
  double grow = pen->width / 2 * (pen->join == 0 ? std::max(1.5, pen->miter) : 1.5);
  box = mapBox(*m, box.grown(grow)).grown(1);
  Box seen = c->top().bounds();
  if (state->clip) seen = seen & state->clip->bounds;
  if (!state->shadow && (box & seen).empty()) return;
  auto g = makeGeometry(path, &identity, false, false);
  if (!g) return;
  c->paint(*state, box, [&](Surface &t, ID2D1DeviceContext *dc, float alpha, bool cover) {
    t.transform(m);
    dc->DrawGeometry(g.Get(), cover ? t.solid(white, 1) : t.solid(color, alpha), float(pen->width), strokeStyle(*pen));
  });
}

void SDCanvasClear(SDCanvas *c, const SDState *state, const SDPath *path, const SDAffine *m) {
  SDState s = *state;
  s.alpha = 1; s.shadow = 0; s.blend = 16;
  Surface &t = c->top();
  Box box;
  bool rect = pathIsRect(path, m, box);
  // Whole surface without a clip: no need to go through coverage.
  if (rect && !s.clip && box.contains(t.bounds())) {
    t.end();
    if (c->layers.empty()) c->dirty = true;
    for (int y = 0; y < t.height; y++) memset(t.memory + size_t(y) * t.stride, 0, size_t(t.width) * 4);
    if (c->layers.empty() && c->format == SDFormatGray)
      for (size_t i = 0; i < size_t(c->width) * c->height; i++) t.memory[i * 4 + 3] = 255;
    return;
  }
  SDCanvasFill(c, &s, path, m, 0, white);
}

// MARK: Gradients

static ComPtr<ID2D1GradientStopCollection1> collection(const float *stops, int count) {
  std::vector<D2D1_GRADIENT_STOP> list(count);
  for (int i = 0; i < count; i++, stops += 5) list[i] = {stops[0], {stops[1], stops[2], stops[3], stops[4]}};
  ComPtr<ID2D1GradientStopCollection1> out;
  // Core Graphics interpolates colours before multiplying by alpha.
  resources()->CreateGradientStopCollection(list.data(), count, D2D1_COLOR_SPACE_SRGB, D2D1_COLOR_SPACE_SRGB, D2D1_BUFFER_PRECISION_16BPC_FLOAT,
                                            D2D1_EXTEND_MODE_CLAMP, D2D1_COLOR_INTERPOLATION_MODE_STRAIGHT, &out);
  return out;
}

// Fills `shape` (canvas pixels; null means everything visible) with a gradient brush.
static void gradient(SDCanvas *c, const SDState *state, ID2D1Brush *brush, ID2D1Geometry *shape, Box box) {
  Box seen = c->top().bounds();
  if (state->clip) seen = seen & state->clip->bounds;
  SDState s = *state;
  const SDClip *clip = shape ? nullptr : coveredPath(state, {-1e30, -1e30, 1e30, 1e30});
  if (clip) { shape = clip->geometry.Get(); s.clip = clip->parent; box = clip->box; }
  else if (!shape) box = seen.outward();  // whole pixels, since the clip already softens its own edges
  c->paint(s, box, [&](Surface &t, ID2D1DeviceContext *dc, float alpha, bool cover) {
    ID2D1Brush *b = cover ? (ID2D1Brush *)t.solid(white, 1) : brush;
    if (!cover) brush->SetOpacity(alpha);
    if (shape) dc->FillGeometry(shape, b); else dc->FillRectangle(box.rect(), b);
  });
}

void SDCanvasLinear(SDCanvas *c, const SDState *state, const SDAffine *m, const double e[4], const float *stops, int count, int extend) {
  double dx = e[2] - e[0], dy = e[3] - e[1], length2 = dx * dx + dy * dy;
  SDAffine back;
  if (!(length2 > 0) || !invert(*m, back)) return;
  Box seen = c->top().bounds();
  if (state->clip) seen = seen & state->clip->bounds;
  if (seen.empty()) return;
  auto list = collection(stops, count);
  ComPtr<ID2D1LinearGradientBrush> brush;
  if (!list || FAILED(resources()->CreateLinearGradientBrush(
        D2D1::LinearGradientBrushProperties(D2D1::Point2F(float(e[0]), float(e[1])), D2D1::Point2F(float(e[2]), float(e[3]))),
        D2D1::BrushProperties(1, matrix(*m)), list.Get(), &brush))) return;
  // Extent of the visible area along (t) and across (u) the gradient.
  double t0 = 1e300, t1 = -1e300, u0 = 1e300, u1 = -1e300;
  for (int i = 0; i < 4; i++) {
    Point p = map(back, i & 1 ? seen.x1 : seen.x0, i & 2 ? seen.y1 : seen.y0);
    double t = ((p.x - e[0]) * dx + (p.y - e[1]) * dy) / length2, u = ((p.y - e[1]) * dx - (p.x - e[0]) * dy) / length2;
    t0 = std::min(t0, t); t1 = std::max(t1, t); u0 = std::min(u0, u); u1 = std::max(u1, u);
  }
  const double slack = 1e-6;
  bool cutStart = !(extend & 1) && t0 < -slack, cutEnd = !(extend & 2) && t1 > 1 + slack;
  if (!cutStart && !cutEnd) return gradient(c, state, brush.Get(), nullptr, seen);
  double from = cutStart ? 0 : t0 - 1, to = cutEnd ? 1 : t1 + 1;
  u0 -= 1; u1 += 1;
  if (to <= from) return;
  auto at = [&](double t, double u) { return map(*m, e[0] + t * dx - u * dy, e[1] + t * dy + u * dx); };
  Point p[4] = {at(from, u0), at(to, u0), at(to, u1), at(from, u1)};
  Box box{1e300, 1e300, -1e300, -1e300};
  for (auto &q : p) box = {std::min(box.x0, q.x), std::min(box.y0, q.y), std::max(box.x1, q.x), std::max(box.y1, q.y)};
  auto shape = polygon(p, 4);
  if (shape) gradient(c, state, brush.Get(), shape.Get(), box);
}

static ComPtr<ID2D1Geometry> circle(double x, double y, double r, const SDAffine &m, double hole) {
  ComPtr<ID2D1EllipseGeometry> outer, inner;
  ComPtr<ID2D1TransformedGeometry> out;
  auto ring = [&](double q) { return D2D1::Ellipse(D2D1::Point2F(float(x), float(y)), float(q), float(q)); };
  factory()->CreateEllipseGeometry(ring(r), &outer);
  if (hole <= 0) { factory()->CreateTransformedGeometry(outer.Get(), matrix(m), &out); return out; }
  factory()->CreateEllipseGeometry(ring(hole), &inner);
  ID2D1Geometry *both[2] = {outer.Get(), inner.Get()};
  ComPtr<ID2D1GeometryGroup> group;
  factory()->CreateGeometryGroup(D2D1_FILL_MODE_ALTERNATE, both, 2, &group);
  factory()->CreateTransformedGeometry(group.Get(), matrix(m), &out);
  return out;
}

static void sampleStops(const float *stops, int count, double t, float out[4]) {
  const float *p = stops, *last = stops + (count - 1) * 5;
  if (t <= p[0]) { memcpy(out, p + 1, 16); return; }
  while (p < last && p[5] <= t) p += 5;
  if (p == last) { memcpy(out, p + 1, 16); return; }
  float k = float((t - p[0]) / (p[5] - p[0]));
  for (int i = 0; i < 4; i++) out[i] = p[1 + i] + (p[6 + i] - p[1 + i]) * k;
}

// Two unrelated circles: evaluated per pixel, which Direct2D's brush cannot express.
static void conical(SDCanvas *c, const SDState *state, const SDAffine *m, const double k[6], const float *stops, int count, int extend) {
  Box seen = c->top().bounds();
  if (state->clip) seen = seen & state->clip->bounds;
  seen = seen.outward() & c->top().bounds();
  SDAffine back;
  if (seen.empty() || !invert(*m, back)) return;
  int w = int(seen.x1 - seen.x0), h = int(seen.y1 - seen.y0);
  std::vector<uint8_t> pixels(size_t(w) * h * 4);
  double cx = k[3] - k[0], cy = k[4] - k[1], dr = k[5] - k[2], a = cx * cx + cy * cy - dr * dr;
  for (int y = 0; y < h; y++) {
    for (int x = 0; x < w; x++) {
      Point p = map(back, seen.x0 + x + 0.5, seen.y0 + y + 0.5);
      double px = p.x - k[0], py = p.y - k[1], b = px * cx + py * cy + k[2] * dr, q = px * px + py * py - k[2] * k[2];
      double roots[2];
      int n = 0;
      if (std::abs(a) < 1e-12) { if (b != 0) roots[n++] = q / (2 * b); }
      else {
        double disc = b * b - a * q;
        if (disc < 0) continue;
        double s = std::sqrt(disc);
        roots[0] = (b + s) / a; roots[1] = (b - s) / a; n = 2;
        if (roots[0] < roots[1]) std::swap(roots[0], roots[1]);
      }
      for (int i = 0; i < n; i++) {
        double t = roots[i];
        if (k[2] + t * dr < 0 || (t < 0 && !(extend & 1)) || (t > 1 && !(extend & 2))) continue;
        float v[4];
        sampleStops(stops, count, t, v);
        uint8_t *d = &pixels[(size_t(y) * w + x) * 4];
        for (int j = 0; j < 3; j++) d[j] = uint8_t(std::min(1.f, std::max(0.f, v[j])) * v[3] * 255 + 0.5f);
        d[3] = uint8_t(v[3] * 255 + 0.5f);
        break;
      }
    }
  }
  auto bitmap = makeBitmap(pixels.data(), w, h, w * 4, false);
  c->paint(*state, seen, [&](Surface &, ID2D1DeviceContext *dc, float alpha, bool) {
    dc->DrawBitmap(bitmap.Get(), seen.rect(), alpha, D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
  });
}

void SDCanvasRadial(SDCanvas *c, const SDState *state, const SDAffine *m, const double k[6], const float *stops, int count, int extend) {
  double r0 = std::max(0.0, k[2]), r1 = std::max(0.0, k[5]), big = std::max(r0, r1);
  double apart = std::hypot(k[3] - k[0], k[4] - k[1]);
  if (!(big > 0)) return;
  bool concentric = apart < big * 1e-6;
  if (concentric && std::abs(r1 - r0) < big * 1e-9) return;
  if (!concentric && !(r0 == 0 && apart < r1 * 0.999)) return conical(c, state, m, k, stops, count, extend);
  Box seen = c->top().bounds();
  if (state->clip) seen = seen & state->clip->bounds;
  if (seen.empty()) return;
  std::vector<float> moved(stops, stops + count * 5);
  double hole = 0;
  bool outside = extend & 2;
  if (concentric) {
    for (int i = 0; i < count; i++) moved[i * 5] = float((r0 + stops[i * 5] * (r1 - r0)) / big);
    if (r0 > r1) {
      std::vector<float> turned;
      for (int i = count - 1; i >= 0; i--) turned.insert(turned.end(), moved.begin() + i * 5, moved.begin() + i * 5 + 5);
      moved = turned;
      outside = extend & 1;
    }
    bool inside = r0 > r1 ? extend & 2 : extend & 1;
    hole = inside ? 0 : std::min(r0, r1);
  }
  auto list = collection(moved.data(), count);
  ComPtr<ID2D1RadialGradientBrush> brush;
  auto offset = concentric ? D2D1::Point2F(0, 0) : D2D1::Point2F(float(k[0] - k[3]), float(k[1] - k[4]));
  if (!list || FAILED(resources()->CreateRadialGradientBrush(
        D2D1::RadialGradientBrushProperties(D2D1::Point2F(float(k[3]), float(k[4])), offset, float(big), float(big)),
        D2D1::BrushProperties(1, matrix(*m)), list.Get(), &brush))) return;
  if (outside && hole <= 0) return gradient(c, state, brush.Get(), nullptr, seen);
  double r = big;
  if (outside) {  // a ring out to beyond every visible corner
    SDAffine back;
    if (!invert(*m, back)) return;
    for (int i = 0; i < 4; i++) {
      Point p = map(back, i & 1 ? seen.x1 : seen.x0, i & 2 ? seen.y1 : seen.y0);
      r = std::max(r, std::hypot(p.x - k[3], p.y - k[4]) + big);
    }
  }
  auto shape = circle(k[3], k[4], r, *m, hole);
  if (shape) gradient(c, state, brush.Get(), shape.Get(), mapBox(*m, {k[3] - r, k[4] - r, k[3] + r, k[4] + r}));
}

// MARK: Images and layers

void SDCanvasImage(SDCanvas *c, const SDState *state, SDImage *image, const SDAffine *unit, int sample) {
  auto r = D2D1::RectF(0, 0, float(image->width), float(image->height));
  auto mode = sample == SDSampleNearest ? D2D1_INTERPOLATION_MODE_NEAREST_NEIGHBOR
              : sample == SDSampleHigh ? D2D1_INTERPOLATION_MODE_HIGH_QUALITY_CUBIC : D2D1_INTERPOLATION_MODE_LINEAR;
  c->paint(*state, mapBox(*unit, {0, 0, double(image->width), double(image->height)}),
           [&](Surface &t, ID2D1DeviceContext *dc, float alpha, bool cover) {
             t.transform(unit);
             if (cover) dc->FillRectangle(r, t.solid(white, 1));
             else dc->DrawBitmap(image->bitmap.Get(), &r, alpha, mode);
           });
}

void SDCanvasBeginLayer(SDCanvas *c, const SDState *state, const SDRect *r) {
  Box b = c->top().bounds();
  if (r) b = b & Box{r->x, r->y, r->x + r->w, r->y + r->h}.outward();
  if (b.empty()) b = {b.x0, b.y0, b.x0 + 1, b.y0 + 1};
  if (c->layers.empty()) c->load();
  retain(const_cast<SDClip *>(state->clip));
  c->layers.emplace_back(new Layer{Surface(b, c->top().bgra), *state, b});
}
void SDCanvasEndLayer(SDCanvas *c) {
  if (c->layers.empty()) return;
  auto layer = std::move(c->layers.back());
  c->layers.pop_back();
  auto bitmap = layer->surface.bitmap();
  c->paint(layer->state, layer->bounds, [&](Surface &t, ID2D1DeviceContext *dc, float alpha, bool cover) {
    if (cover) dc->FillRectangle(layer->bounds.rect(), t.solid(white, 1));
    else dc->DrawBitmap(bitmap.Get(), layer->bounds.rect(), alpha, D2D1_BITMAP_INTERPOLATION_MODE_NEAREST_NEIGHBOR);
  });
  SDClipRelease(const_cast<SDClip *>(layer->state.clip));
}
