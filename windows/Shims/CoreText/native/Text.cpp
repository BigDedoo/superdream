// Shaping through IDWriteTextLayout, which brings font fallback, kerning and features along. Drawing uses the
// glyphs' outlines, so text is always grayscale, unhinted and correct under any transform or blend.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d2d1.h>
#include <dwrite_3.h>
#include <wrl/client.h>
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>
#include "CTNative.h"

using Microsoft::WRL::ComPtr;

namespace {
enum { VerbMove, VerbLine, VerbQuad, VerbCubic, VerbClose };  // as in CGNative.h

struct Shared {
  ComPtr<IDWriteFactory6> factory;
  ComPtr<IDWriteFontCollection2> fonts;  // typographic families, so that variable fonts are one family
  ComPtr<IDWriteFontFallback> fallback;
  Shared() {
    HRESULT r = DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED, __uuidof(IDWriteFactory6), (IUnknown **)factory.GetAddressOf());
    if (SUCCEEDED(r)) r = factory->GetSystemFontCollection(FALSE, DWRITE_FONT_FAMILY_MODEL_TYPOGRAPHIC, &fonts);
    // Arrows, shapes and symbols such as the gender signs must not turn into boxed emoji.
    ComPtr<IDWriteFontFallbackBuilder> builder;
    ComPtr<IDWriteFontFallback> system;
    if (SUCCEEDED(r)) r = factory->GetSystemFontFallback(&system);
    if (SUCCEEDED(r)) r = factory->CreateFontFallbackBuilder(&builder);
    const DWRITE_UNICODE_RANGE ranges[] = {{0x2190, 0x21FF}, {0x2300, 0x27BF}, {0x2900, 0x297F}, {0x2B00, 0x2BFF}};
    const wchar_t *symbol = L"Segoe UI Symbol";
    if (SUCCEEDED(r)) r = builder->AddMapping(ranges, 4, &symbol, 1);
    if (SUCCEEDED(r)) r = builder->AddMappings(system.Get());
    if (SUCCEEDED(r)) r = builder->CreateFontFallback(&fallback);
    if (FAILED(r)) fprintf(stderr, "CoreText: DirectWrite is unavailable (%08lx)\n", r);
  }
};
Shared &shared() { static Shared *s = new Shared; return *s; }

struct Outline {
  std::vector<uint8_t> verbs;
  std::vector<float> points;  // in ems, y up
};

struct OutlineSink : IDWriteGeometrySink {
  Outline *out;
  float scale;
  void add(D2D1_POINT_2F p) { out->points.push_back(p.x * scale); out->points.push_back(-p.y * scale); }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void **o) override { *o = nullptr; return E_NOINTERFACE; }
  ULONG STDMETHODCALLTYPE AddRef() override { return 1; }
  ULONG STDMETHODCALLTYPE Release() override { return 1; }
  void STDMETHODCALLTYPE SetFillMode(D2D1_FILL_MODE) override {}
  void STDMETHODCALLTYPE SetSegmentFlags(D2D1_PATH_SEGMENT) override {}
  void STDMETHODCALLTYPE BeginFigure(D2D1_POINT_2F p, D2D1_FIGURE_BEGIN) override { out->verbs.push_back(VerbMove); add(p); }
  void STDMETHODCALLTYPE AddLines(const D2D1_POINT_2F *p, UINT32 n) override {
    for (UINT32 i = 0; i < n; i++) { out->verbs.push_back(VerbLine); add(p[i]); }
  }
  void STDMETHODCALLTYPE AddBeziers(const D2D1_BEZIER_SEGMENT *b, UINT32 n) override {
    for (UINT32 i = 0; i < n; i++) { out->verbs.push_back(VerbCubic); add(b[i].point1); add(b[i].point2); add(b[i].point3); }
  }
  void STDMETHODCALLTYPE EndFigure(D2D1_FIGURE_END) override { out->verbs.push_back(VerbClose); }
  HRESULT STDMETHODCALLTYPE Close() override { return S_OK; }
};

// Glyph outlines of every face in use, in ems. Faces live as long as the process.
struct Face {
  ComPtr<IDWriteFontFace5> face;
  std::unordered_map<uint16_t, std::unique_ptr<Outline>> glyphs;
};
std::mutex faceLock;
std::vector<std::unique_ptr<Face>> faces;

Face *findFace(IDWriteFontFace *raw) {  // faceLock held
  for (auto &f : faces) if (f->face.Get() == raw || f->face->Equals(raw)) return f.get();
  auto f = std::make_unique<Face>();
  if (FAILED(raw->QueryInterface(IID_PPV_ARGS(&f->face)))) return nullptr;
  faces.push_back(std::move(f));
  return faces.back().get();
}
const Outline &outline(Face *f, uint16_t glyph) {  // faceLock held
  auto &slot = f->glyphs[glyph];
  if (!slot) {
    slot = std::make_unique<Outline>();
    OutlineSink sink;
    sink.out = slot.get(); sink.scale = 1 / 1024.f;
    f->face->GetGlyphRunOutline(1024, &glyph, nullptr, nullptr, 1, FALSE, FALSE, &sink);
  }
  return *slot;
}

struct Placed { Face *face; uint16_t glyph; float x, y, size; };
}  // namespace

struct SDFont {
  std::wstring family;
  std::vector<DWRITE_FONT_AXIS_VALUE> axes;
  ComPtr<IDWriteTextFormat3> format;  // at 100 points
  ComPtr<IDWriteTypography> typography;
  float scale = 1;    // cap height adjustment
  float stretch = 1, slant = 0;
  SDFontMetrics metrics{};
};

struct SDRun {
  double width = 0;
  std::vector<double> offsets;
  std::vector<Placed> glyphs;
  double scaleX, scaleY, slant;
  bool drawn = false;
  std::vector<uint8_t> verbs;
  std::vector<double> points;
};

namespace {
const float designSize = 100;

// Collects glyph runs. x and y are layout units, y down.
struct Collector : IDWriteTextRenderer {
  std::vector<Placed> *out;
  float baseline = 0;
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID, void **o) override { *o = nullptr; return E_NOINTERFACE; }
  ULONG STDMETHODCALLTYPE AddRef() override { return 1; }
  ULONG STDMETHODCALLTYPE Release() override { return 1; }
  HRESULT STDMETHODCALLTYPE IsPixelSnappingDisabled(void *, BOOL *off) override { *off = TRUE; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetCurrentTransform(void *, DWRITE_MATRIX *m) override { *m = {1, 0, 0, 1, 0, 0}; return S_OK; }
  HRESULT STDMETHODCALLTYPE GetPixelsPerDip(void *, FLOAT *p) override { *p = 1; return S_OK; }
  HRESULT STDMETHODCALLTYPE DrawGlyphRun(void *, FLOAT x, FLOAT y, DWRITE_MEASURING_MODE, const DWRITE_GLYPH_RUN *run,
                                         const DWRITE_GLYPH_RUN_DESCRIPTION *, IUnknown *) override {
    std::lock_guard<std::mutex> hold(faceLock);
    Face *face = findFace(run->fontFace);
    if (!face) return S_OK;
    bool rightToLeft = run->bidiLevel & 1;
    for (UINT32 i = 0; i < run->glyphCount; i++) {
      float advance = run->glyphAdvances[i];
      if (rightToLeft) x -= advance;
      Placed p{face, run->glyphIndices[i], x, baseline - y, run->fontEmSize};
      if (run->glyphOffsets) { p.x += rightToLeft ? -run->glyphOffsets[i].advanceOffset : run->glyphOffsets[i].advanceOffset; p.y += run->glyphOffsets[i].ascenderOffset; }
      out->push_back(p);
      if (!rightToLeft) x += advance;
    }
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE DrawUnderline(void *, FLOAT, FLOAT, const DWRITE_UNDERLINE *, IUnknown *) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE DrawStrikethrough(void *, FLOAT, FLOAT, const DWRITE_STRIKETHROUGH *, IUnknown *) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE DrawInlineObject(void *, FLOAT, FLOAT, IDWriteInlineObject *, BOOL, BOOL, IUnknown *) override { return S_OK; }
};

bool newline(uint16_t c) { return c == '\n' || c == '\r' || c == 0x2028 || c == 0x2029 || c == 0x0B || c == 0x0C || c == 0x85; }
}  // namespace

void *SDSharedDWriteFactory(void) { return shared().factory.Get(); }

int SDFontHasFamily(const uint16_t *name) {
  UINT32 index;
  BOOL found = FALSE;
  return shared().fonts && SUCCEEDED(shared().fonts->FindFamilyName((const wchar_t *)name, &index, &found)) && found;
}

SDFont *SDFontCreate(const SDFontSpec *spec) {
  auto f = std::make_unique<SDFont>();
  std::wstring all = (const wchar_t *)spec->families;
  for (size_t at = 0; at <= all.size();) {
    size_t end = std::min(all.find(L'|', at), all.size());
    std::wstring name = all.substr(at, end - at);
    if (SDFontHasFamily((const uint16_t *)name.c_str())) { f->family = name; break; }
    at = end + 1;
  }
  if (f->family.empty()) return nullptr;
  f->axes = {{DWRITE_FONT_AXIS_TAG_WEIGHT, spec->weight}, {DWRITE_FONT_AXIS_TAG_WIDTH, spec->width}, {DWRITE_FONT_AXIS_TAG_ITALIC, spec->italic ? 1.f : 0.f}};
  if (spec->optical > 0) f->axes.push_back({DWRITE_FONT_AXIS_TAG_OPTICAL_SIZE, spec->optical});
  auto &s = shared();
  if (FAILED(s.factory->CreateTextFormat(f->family.c_str(), s.fonts.Get(), f->axes.data(), UINT32(f->axes.size()), designSize, L"en-us", &f->format))) return nullptr;
  f->format->SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP);
  f->format->SetFontFallback(s.fallback.Get());
  f->format->SetAutomaticFontAxes(DWRITE_AUTOMATIC_FONT_AXES_NONE);
  if (spec->tabular) {
    s.factory->CreateTypography(&f->typography);
    f->typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_TABULAR_FIGURES, 1});
    f->typography->AddFontFeature({DWRITE_FONT_FEATURE_TAG_KERNING, 1});
  }
  f->stretch = spec->stretch; f->slant = spec->slant;
  ComPtr<IDWriteFontFamily2> family;
  ComPtr<IDWriteFontList2> list;
  ComPtr<IDWriteFontFace5> face;
  UINT32 index;
  BOOL found;
  s.fonts->FindFamilyName(f->family.c_str(), &index, &found);
  if (FAILED(s.fonts->GetFontFamily(index, &family)) ||
      FAILED(family->GetMatchingFonts(f->axes.data(), UINT32(f->axes.size()), &list)) || list->GetFontCount() == 0) return nullptr;
  ComPtr<IDWriteFontFaceReference> reference;
  ComPtr<IDWriteFontFace3> plain;
  if (FAILED(list->GetFontFaceReference(0, &reference)) || FAILED(reference->CreateFontFace(&plain)) || FAILED(plain.As(&face))) return nullptr;
  DWRITE_FONT_METRICS m;
  face->GetMetrics(&m);
  double em = m.designUnitsPerEm;
  if (spec->capHeight > 0 && m.capHeight > 0) f->scale = float(spec->capHeight / (m.capHeight / em));
  double k = f->scale / em;
  f->metrics = {m.ascent * k, m.descent * k, m.lineGap * k, m.capHeight * k, m.xHeight * k, m.underlinePosition * k, m.underlineThickness * k};
  return f.release();
}
void SDFontDestroy(SDFont *f) { delete f; }
SDFontMetrics SDFontGetMetrics(const SDFont *f) { return f->metrics; }

SDRun *SDRunCreate(SDFont *font, const uint16_t *text, int length, double size, double spacing) {
  auto run = std::make_unique<SDRun>();
  run->offsets.assign(size_t(length) + 1, 0);
  double unit = size * font->scale / designSize;
  run->scaleY = unit; run->scaleX = unit * font->stretch; run->slant = font->slant;
  if (length == 0) return run.release();
  // A line has no breaks in it: control characters keep their index but take no space.
  std::wstring copy((const wchar_t *)text, size_t(length));
  for (auto &c : copy) if (newline(c)) c = 0x200B;
  ComPtr<IDWriteTextLayout> layout;
  if (FAILED(shared().factory->CreateTextLayout(copy.c_str(), UINT32(length), font->format.Get(), 1e7f, 1e6f, &layout))) return nullptr;
  if (font->typography) layout->SetTypography(font->typography.Get(), {0, UINT32(length)});
  UINT32 count = 0;
  layout->GetClusterMetrics(nullptr, 0, &count);
  std::vector<DWRITE_CLUSTER_METRICS> clusters(count);
  if (FAILED(layout->GetClusterMetrics(clusters.data(), count, &count))) return nullptr;
  // Extra spacing follows every cluster, including the last, as Core Text's kern attribute does.
  std::vector<std::pair<float, double>> shifts;  // start of each cluster in layout units, spacing before it
  double x = 0;
  float raw = 0;
  size_t at = 0;
  for (size_t i = 0; i < clusters.size(); i++) {
    auto &c = clusters[i];
    shifts.push_back({raw, spacing * double(i)});
    double advance = c.width * run->scaleX + spacing;
    for (int k = 0; k < c.length && at < size_t(length); k++) run->offsets[at++] = x + (advance - spacing) * k / c.length;
    x += advance;
    raw += c.width;
  }
  while (at <= size_t(length)) run->offsets[at++] = x;
  run->width = x;
  Collector collector;
  collector.out = &run->glyphs;
  DWRITE_LINE_METRICS line;
  UINT32 lines;
  layout->GetLineMetrics(&line, 1, &lines);
  collector.baseline = line.baseline;
  layout->Draw(nullptr, &collector, 0, 0);
  if (spacing != 0) {
    for (auto &g : run->glyphs) {
      auto it = std::upper_bound(shifts.begin(), shifts.end(), g.x + 0.01f, [](float v, const std::pair<float, double> &s) { return v < s.first; });
      if (it != shifts.begin()) g.x += float((it - 1)->second / run->scaleX);
    }
  }
  return run.release();
}
void SDRunDestroy(SDRun *r) { delete r; }
double SDRunWidth(const SDRun *r) { return r->width; }
const double *SDRunOffsets(const SDRun *r) { return r->offsets.data(); }

void SDRunOutline(SDRun *r, const uint8_t **verbs, int *verbCount, const double **points, int *pointCount) {
  if (!r->drawn) {
    std::lock_guard<std::mutex> hold(faceLock);
    for (auto &g : r->glyphs) {
      const Outline &o = outline(g.face, g.glyph);
      r->verbs.insert(r->verbs.end(), o.verbs.begin(), o.verbs.end());
      for (size_t i = 0; i < o.points.size(); i += 2) {
        double y = o.points[i + 1] * g.size + g.y, x = o.points[i] * g.size + g.x;
        r->points.push_back(x * r->scaleX + y * r->scaleY * r->slant);
        r->points.push_back(y * r->scaleY);
      }
    }
    r->drawn = true;
  }
  *verbs = r->verbs.data(); *verbCount = int(r->verbs.size());
  *points = r->points.data(); *pointCount = int(r->points.size() / 2);
}

void SDTextBreaks(const uint16_t *text, int length, uint8_t *flags) {
  memset(flags, 0, size_t(length));
  if (length == 0) return;
  auto &s = shared();
  ComPtr<IDWriteTextFormat> format;
  ComPtr<IDWriteTextLayout> layout;
  UINT32 count = 0;
  if (FAILED(s.factory->CreateTextFormat(L"Segoe UI", nullptr, DWRITE_FONT_WEIGHT_NORMAL, DWRITE_FONT_STYLE_NORMAL, DWRITE_FONT_STRETCH_NORMAL, 10, L"en-us", &format)) ||
      FAILED(s.factory->CreateTextLayout((const wchar_t *)text, UINT32(length), format.Get(), 1e7f, 1e6f, &layout))) return;
  layout->GetClusterMetrics(nullptr, 0, &count);
  std::vector<DWRITE_CLUSTER_METRICS> clusters(count);
  if (FAILED(layout->GetClusterMetrics(clusters.data(), count, &count))) return;
  int at = 0;
  for (auto &c : clusters) {
    at += c.length;
    if (at > length) break;
    if (c.canWrapLineAfter) flags[at - 1] |= 1;
    for (int i = at - c.length; i < at; i++) if (c.isWhitespace || c.isNewline) flags[i] |= 2;
    if (c.isNewline) flags[at - 1] |= 4;
  }
}
