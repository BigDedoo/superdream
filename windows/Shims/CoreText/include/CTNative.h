// C API between the CoreText Swift module and DirectWrite.
#pragma once
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct SDFont SDFont;
typedef struct SDRun SDRun;

typedef struct {
  const uint16_t *families;  // names separated by '|', best first
  float weight, width;       // 1...999, and percent of normal
  float optical;             // optical size in points, 0 to leave it alone
  int italic;
  float stretch;             // extra horizontal scale applied to outlines and advances
  float slant;               // extra synthetic slant, tan(angle)
  float capHeight;           // wanted cap height in ems, 0 keeps the font's own
  int tabular;               // equal-width digits
} SDFontSpec;

typedef struct { double ascent, descent, leading, capHeight, xHeight, underline, thickness; } SDFontMetrics;

SDFont *SDFontCreate(const SDFontSpec *);
void SDFontDestroy(SDFont *);
SDFontMetrics SDFontGetMetrics(const SDFont *);   // in ems, after the cap height adjustment
int SDFontHasFamily(const uint16_t *name);

// Shapes one line. Positions are in points, y up, from the start of the baseline.
SDRun *SDRunCreate(SDFont *, const uint16_t *text, int length, double size, double spacing);
void SDRunDestroy(SDRun *);
double SDRunWidth(const SDRun *);
// x of the leading edge of every UTF-16 unit, then the end: length + 1 values.
const double *SDRunOffsets(const SDRun *);
// Outline of all glyphs: verbs and point pairs as in CGNative.h. Owned by the run.
void SDRunOutline(SDRun *, const uint8_t **verbs, int *verbCount, const double **points, int *pointCount);

// Bit 0: a line may end after this unit. Bit 1: white space. Bit 2: a line must end after it.
void SDTextBreaks(const uint16_t *text, int length, uint8_t *flags);

// Process-wide IDWriteFactory *.
void *SDSharedDWriteFactory(void);

#ifdef __cplusplus
}
#endif
