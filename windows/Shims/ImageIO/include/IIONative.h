// C API between the ImageIO Swift module and Windows Imaging Component.
#pragma once
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

typedef struct SDDecoder SDDecoder;
enum { SDImagePNG = 1, SDImageJPEG, SDImageGIF, SDImageBMP, SDImageTIFF, SDImageWebP, SDImageOther };
typedef struct {
  int width, height;
  int depth;        // bits per component in the file
  int hasAlpha, indexed, gray;
  int orientation;  // EXIF, 1...8
  double dpiX, dpiY;
} SDFrameInfo;

// `bytes` must outlive the decoder.
SDDecoder *SDDecoderCreate(const void *bytes, size_t length);
void SDDecoderDestroy(SDDecoder *);
int SDDecoderType(const SDDecoder *);
int SDDecoderCount(const SDDecoder *);
int SDDecoderFrame(SDDecoder *, int index, SDFrameInfo *);
// Premultiplied RGBA, converted to sRGB when the file embeds another profile. Nonzero on success.
int SDDecoderPixels(SDDecoder *, int index, int width, int height, int orient, void *rgba, int stride);

// Encodes premultiplied RGBA. Free the result with SDEncodedFree.
void *SDEncode(const void *rgba, int width, int height, int stride, int type, int opaque, double quality, size_t *length);
void SDEncodedFree(void *);

#ifdef __cplusplus
}
#endif
