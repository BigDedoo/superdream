// C API between the CoreGraphics Swift module and its Direct2D backend.
// Coordinates handed to the backend are pixels with a top-left origin.
#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct { double a, b, c, d, tx, ty; } SDAffine;
typedef struct { double x, y, w, h; } SDRect;

enum { SDVerbMove, SDVerbLine, SDVerbQuad, SDVerbCubic, SDVerbClose };
typedef struct {
  const uint8_t *verbs;
  const double *points;  // x, y pairs: move 1, line 1, quad 2, cubic 3, close 0
  int count;
} SDPath;

enum { SDFormatRGBA, SDFormatBGRA, SDFormatARGB, SDFormatABGR, SDFormatGray, SDFormatAlpha };
enum { SDAlphaPremultiplied, SDAlphaStraight, SDAlphaNone };
enum { SDSampleNearest, SDSampleLinear, SDSampleHigh };

typedef struct SDCanvas SDCanvas;
typedef struct SDImage SDImage;
typedef struct SDClip SDClip;

typedef struct {
  const SDClip *clip;
  float alpha;
  int blend;      // CGBlendMode raw value
  int aliased;
  int shadow;
  float shadowX, shadowY, shadowSigma;  // pixels, y down
  float shadowColor[4];
} SDState;

typedef struct {
  double width, miter;
  int cap, join;  // CGLineCap and CGLineJoin raw values
} SDPen;

// `memory` is read and written in place. `opaque` means its alpha bytes carry no meaning.
SDCanvas *SDCanvasCreate(void *memory, int width, int height, int stride, int format, int opaque);
void SDCanvasDestroy(SDCanvas *);
void SDCanvasSync(SDCanvas *);     // finish batched drawing so memory is current

void SDCanvasFill(SDCanvas *, const SDState *, const SDPath *, const SDAffine *, int evenOdd, const float color[4]);
void SDCanvasStroke(SDCanvas *, const SDState *, const SDPath *, const SDAffine *, const SDPen *, const float color[4]);
void SDCanvasClear(SDCanvas *, const SDState *, const SDPath *, const SDAffine *);
// stops: position, straight r g b a. extend: bit 0 before start, bit 1 after end.
void SDCanvasLinear(SDCanvas *, const SDState *, const SDAffine *, const double ends[4], const float *stops, int count, int extend);
void SDCanvasRadial(SDCanvas *, const SDState *, const SDAffine *, const double circles[6], const float *stops, int count, int extend);
// `unit` maps the image's pixel space (top-left origin) to canvas pixels.
void SDCanvasImage(SDCanvas *, const SDState *, SDImage *, const SDAffine *unit, int sample);
void SDCanvasBeginLayer(SDCanvas *, const SDState *, const SDRect *bounds);  // bounds may be NULL
void SDCanvasEndLayer(SDCanvas *);

SDImage *SDImageCreate(const void *pixels, int width, int height, int stride, int format, int alpha);
SDImage *SDImageCreateRGBA(const void *premultiplied, int width, int height, int stride);
void SDImageDestroy(SDImage *);
// Any supported layout to premultiplied RGBA.
void SDConvertToRGBA(const void *from, int width, int height, int stride, int format, int alpha, void *to, int toStride);

// Clips form an immutable chain; each node retains its parent.
SDClip *SDClipRect(SDClip *parent, const SDRect *pixels);
SDClip *SDClipPath(SDClip *parent, const SDPath *, const SDAffine *, int evenOdd);
SDClip *SDClipMask(SDClip *parent, SDImage *, const SDAffine *unit, int luminance, int sample);
void SDClipRelease(SDClip *);

// Outline of a stroke in the path's own space. Free the result with SDPathFree.
typedef struct { uint8_t *verbs; double *points; int count, pointCount; } SDOwnedPath;
SDOwnedPath SDPathStroke(const SDPath *, const SDPen *, double tolerance);
// Normalized outline of the filled region (overlapping subpaths merged, no self-intersections). Free with SDPathFree.
SDOwnedPath SDPathNormalize(const SDPath *, int evenOdd, double tolerance);
void SDPathFree(SDOwnedPath);

// Process-wide COM objects for the other 2D modules (ID2D1Factory1 *, IWICImagingFactory *).
void *SDSharedD2DFactory(void);
void *SDSharedWICFactory(void);

#ifdef __cplusplus
}
#endif
