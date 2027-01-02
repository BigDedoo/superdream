// Decoding and encoding with Windows Imaging Component.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <propvarutil.h>
#include <wincodec.h>
#include <wrl/client.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <vector>
#include "CGNative.h"
#include "IIONative.h"

using Microsoft::WRL::ComPtr;

static IWICImagingFactory *factory() { return (IWICImagingFactory *)SDSharedWICFactory(); }

struct SDDecoder {
  const uint8_t *bytes;
  size_t length;
  ComPtr<IWICStream> stream;
  ComPtr<IWICBitmapDecoder> decoder;
  int type = SDImageOther;
  UINT count = 0;
};

static bool starts(const uint8_t *p, size_t n, const char *magic, size_t m) { return n >= m && !memcmp(p, magic, m); }

SDDecoder *SDDecoderCreate(const void *bytes, size_t length) {
  auto d = std::make_unique<SDDecoder>();
  d->bytes = (const uint8_t *)bytes; d->length = length;
  if (length > UINT32_MAX || FAILED(factory()->CreateStream(&d->stream)) ||
      FAILED(d->stream->InitializeFromMemory((BYTE *)bytes, DWORD(length))) ||
      FAILED(factory()->CreateDecoderFromStream(d->stream.Get(), nullptr, WICDecodeMetadataCacheOnDemand, &d->decoder))) return nullptr;
  auto p = d->bytes;
  if (starts(p, length, "\x89PNG\r\n\x1a\n", 8)) d->type = SDImagePNG;
  else if (starts(p, length, "\xff\xd8\xff", 3)) d->type = SDImageJPEG;
  else if (starts(p, length, "GIF8", 4)) d->type = SDImageGIF;
  else if (starts(p, length, "BM", 2)) d->type = SDImageBMP;
  else if (starts(p, length, "II*\0", 4) || starts(p, length, "MM\0*", 4)) d->type = SDImageTIFF;
  else if (length >= 12 && starts(p, length, "RIFF", 4) && !memcmp(p + 8, "WEBP", 4)) d->type = SDImageWebP;
  d->decoder->GetFrameCount(&d->count);
  return d.release();
}
void SDDecoderDestroy(SDDecoder *d) { delete d; }
int SDDecoderType(const SDDecoder *d) { return d->type; }
int SDDecoderCount(const SDDecoder *d) { return int(d->count); }

int SDDecoderFrame(SDDecoder *d, int index, SDFrameInfo *f) {
  ComPtr<IWICBitmapFrameDecode> frame;
  UINT w, h;
  WICPixelFormatGUID format;
  if (FAILED(d->decoder->GetFrame(UINT(index), &frame)) || FAILED(frame->GetSize(&w, &h)) || FAILED(frame->GetPixelFormat(&format))) return 0;
  *f = {};
  f->width = int(w); f->height = int(h); f->orientation = 1; f->depth = 8;
  ComPtr<IWICComponentInfo> info;
  ComPtr<IWICPixelFormatInfo2> pixel;
  if (SUCCEEDED(factory()->CreateComponentInfo(format, &info)) && SUCCEEDED(info.As(&pixel))) {
    UINT bits = 0, channels = 0;
    BOOL transparent = FALSE;
    WICPixelFormatNumericRepresentation number = WICPixelFormatNumericRepresentationUnspecified;
    pixel->GetBitsPerPixel(&bits);
    pixel->GetChannelCount(&channels);
    pixel->SupportsTransparency(&transparent);
    pixel->GetNumericRepresentation(&number);
    f->indexed = number == WICPixelFormatNumericRepresentationIndexed;
    f->gray = !f->indexed && channels == 1;
    f->hasAlpha = transparent && !f->indexed;
    f->depth = f->indexed ? int(bits) : channels ? int(bits / channels) : 8;
  }
  if (f->indexed) {
    ComPtr<IWICPalette> palette;
    BOOL alpha = FALSE;
    if (SUCCEEDED(factory()->CreatePalette(&palette)) && SUCCEEDED(frame->CopyPalette(palette.Get())) && SUCCEEDED(palette->HasAlpha(&alpha))) f->hasAlpha = alpha;
  }
  // WIC reports files without a resolution as 96 dpi.
  if (FAILED(frame->GetResolution(&f->dpiX, &f->dpiY)) || f->dpiX == 96) f->dpiX = f->dpiY = 0;
  ComPtr<IWICMetadataQueryReader> meta;
  if (d->type == SDImageJPEG && SUCCEEDED(frame->GetMetadataQueryReader(&meta))) {
    PROPVARIANT v;
    PropVariantInit(&v);
    if (SUCCEEDED(meta->GetMetadataByName(L"/app1/ifd/{ushort=274}", &v)) && v.vt == VT_UI2 && v.uiVal >= 1 && v.uiVal <= 8) f->orientation = v.uiVal;
    PropVariantClear(&v);
  }
  return 1;
}

// WIC fills in the missing rows of a truncated file and reports success, so check the container itself.
static bool complete(const SDDecoder *d) {
  const uint8_t *p = d->bytes;
  size_t n = d->length;
  if (d->type == SDImagePNG) {
    for (size_t at = 8; at + 12 <= n;) {
      size_t size = size_t(p[at]) << 24 | size_t(p[at + 1]) << 16 | size_t(p[at + 2]) << 8 | p[at + 3];
      if (size > n - at - 12) return false;
      if (!memcmp(p + at + 4, "IEND", 4)) return true;
      at += size + 12;
    }
    return false;
  }
  if (d->type == SDImageJPEG) {
    for (size_t i = n; i >= 2; i--) if (p[i - 2] == 0xff && p[i - 1] == 0xd9) return true;
    return false;
  }
  return true;
}

// An embedded profile that is not sRGB, if the frame has one.
static ComPtr<IWICBitmapSource> toSRGB(IWICBitmapFrameDecode *frame) {
  UINT count = 0;
  if (FAILED(frame->GetColorContexts(0, nullptr, &count)) || count == 0) return nullptr;
  std::vector<ComPtr<IWICColorContext>> contexts(count);
  std::vector<IWICColorContext *> raw;
  for (auto &c : contexts) { if (FAILED(factory()->CreateColorContext(&c))) return nullptr; raw.push_back(c.Get()); }
  if (FAILED(frame->GetColorContexts(count, raw.data(), &count))) return nullptr;
  IWICColorContext *source = nullptr;
  for (UINT i = 0; i < count; i++) {
    WICColorContextType type;
    if (FAILED(raw[i]->GetType(&type)) || type != WICColorContextProfile) continue;
    UINT size = 0;
    raw[i]->GetProfileBytes(0, nullptr, &size);
    std::vector<BYTE> profile(size);
    if (size < 128 || FAILED(raw[i]->GetProfileBytes(size, profile.data(), &size))) continue;
    if (memcmp(&profile[16], "RGB ", 4)) return nullptr;
    // Every common sRGB profile names itself; skip the needless and slightly lossy conversion.
    for (size_t k = 128; k + 4 <= profile.size(); k++) if (!memcmp(&profile[k], "sRGB", 4)) return nullptr;
    for (size_t k = 128; k + 8 <= profile.size(); k++) if (!memcmp(&profile[k], "s\0R\0G\0B", 7)) return nullptr;
    source = raw[i];
    break;
  }
  ComPtr<IWICColorContext> srgb;
  ComPtr<IWICColorTransform> transform;
  if (!source || FAILED(factory()->CreateColorContext(&srgb)) || FAILED(srgb->InitializeFromExifColorSpace(1)) ||
      FAILED(factory()->CreateColorTransformer(&transform))) return nullptr;
  ComPtr<IWICFormatConverter> straight;
  if (FAILED(factory()->CreateFormatConverter(&straight)) ||
      FAILED(straight->Initialize(frame, GUID_WICPixelFormat32bppBGRA, WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom)) ||
      FAILED(transform->Initialize(straight.Get(), source, srgb.Get(), GUID_WICPixelFormat32bppBGRA))) return nullptr;
  return transform;
}

int SDDecoderPixels(SDDecoder *d, int index, int width, int height, int orient, void *rgba, int stride) {
  ComPtr<IWICBitmapFrameDecode> frame;
  if (!complete(d) || FAILED(d->decoder->GetFrame(UINT(index), &frame))) return 0;
  ComPtr<IWICBitmapSource> source = toSRGB(frame.Get());
  if (!source) source = frame;
  auto convert = [&](const GUID &format) {
    ComPtr<IWICFormatConverter> c;
    if (FAILED(factory()->CreateFormatConverter(&c)) ||
        FAILED(c->Initialize(source.Get(), format, WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom))) return false;
    source = c;
    return true;
  };
  UINT w, h;
  if (FAILED(source->GetSize(&w, &h))) return 0;
  bool turned = orient > 4;
  UINT tw = UINT(turned ? height : width), th = UINT(turned ? width : height);
  if (tw != w || th != h) {
    if (!convert(GUID_WICPixelFormat32bppPBGRA)) return 0;  // what the scaler produces whatever it is given
    ComPtr<IWICBitmapScaler> scaler;
    if (FAILED(factory()->CreateBitmapScaler(&scaler)) ||
        FAILED(scaler->Initialize(source.Get(), tw, th, WICBitmapInterpolationModeFant))) return 0;
    source = scaler;
  }
  if (!convert(GUID_WICPixelFormat32bppPRGBA)) return 0;
  if (orient > 1) {
    static const WICBitmapTransformOptions options[9] = {
        WICBitmapTransformRotate0, WICBitmapTransformRotate0, WICBitmapTransformFlipHorizontal, WICBitmapTransformRotate180,
        WICBitmapTransformFlipVertical, WICBitmapTransformOptions(WICBitmapTransformRotate90 | WICBitmapTransformFlipHorizontal),
        WICBitmapTransformRotate90, WICBitmapTransformOptions(WICBitmapTransformRotate270 | WICBitmapTransformFlipHorizontal),
        WICBitmapTransformRotate270};
    ComPtr<IWICBitmap> cached;  // rotating a stream decoder row by row is very slow
    ComPtr<IWICBitmapFlipRotator> rotator;
    if (FAILED(factory()->CreateBitmapFromSource(source.Get(), WICBitmapCacheOnLoad, &cached)) ||
        FAILED(factory()->CreateBitmapFlipRotator(&rotator)) || FAILED(rotator->Initialize(cached.Get(), options[orient]))) return 0;
    source = rotator;
  }
  return SUCCEEDED(source->CopyPixels(nullptr, UINT(stride), UINT(stride) * UINT(height), (BYTE *)rgba));
}

void *SDEncode(const void *rgba, int width, int height, int stride, int type, int opaque, double quality, size_t *length) {
  // Straight BGRA or BGR, which both encoders take as is.
  int bytes = opaque || type == SDImageJPEG ? 3 : 4;
  std::vector<uint8_t> pixels(size_t(width) * height * bytes);
  for (int y = 0; y < height; y++) {
    const uint8_t *s = (const uint8_t *)rgba + size_t(y) * stride;
    uint8_t *o = &pixels[size_t(y) * width * bytes];
    for (int x = 0; x < width; x++, s += 4, o += bytes) {
      unsigned a = bytes == 4 ? s[3] : 255;
      auto straight = [&](unsigned v) { return uint8_t(a == 255 || a == 0 ? v : std::min(255u, (v * 255 + a / 2) / a)); };
      o[0] = straight(s[2]); o[1] = straight(s[1]); o[2] = straight(s[0]);
      if (bytes == 4) o[3] = uint8_t(a);
    }
  }
  ComPtr<IStream> stream;
  ComPtr<IWICBitmapEncoder> encoder;
  ComPtr<IWICBitmapFrameEncode> frame;
  ComPtr<IPropertyBag2> options;
  WICPixelFormatGUID format = bytes == 4 ? GUID_WICPixelFormat32bppBGRA : GUID_WICPixelFormat24bppBGR, wanted = format;
  if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) ||
      FAILED(factory()->CreateEncoder(type == SDImageJPEG ? GUID_ContainerFormatJpeg : GUID_ContainerFormatPng, nullptr, &encoder)) ||
      FAILED(encoder->Initialize(stream.Get(), WICBitmapEncoderNoCache)) || FAILED(encoder->CreateNewFrame(&frame, &options))) return nullptr;
  if (type == SDImageJPEG) {
    PROPBAG2 name{};
    name.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
    VARIANT v;
    VariantInit(&v);
    v.vt = VT_R4; v.fltVal = float(quality);
    options->Write(1, &name, &v);
  }
  if (FAILED(frame->Initialize(options.Get())) || FAILED(frame->SetSize(UINT(width), UINT(height))) || FAILED(frame->SetPixelFormat(&format)) ||
      !IsEqualGUID(format, wanted) || FAILED(frame->WritePixels(UINT(height), UINT(width * bytes), UINT(pixels.size()), pixels.data())) ||
      FAILED(frame->Commit()) || FAILED(encoder->Commit())) return nullptr;
  STATSTG stat{};
  stream->Stat(&stat, STATFLAG_NONAME);
  size_t n = size_t(stat.cbSize.QuadPart);
  void *out = malloc(n ? n : 1);
  LARGE_INTEGER zero{};
  ULONG got = 0;
  stream->Seek(zero, STREAM_SEEK_SET, nullptr);
  if (FAILED(stream->Read(out, ULONG(n), &got)) || got != n) { free(out); return nullptr; }
  *length = n;
  return out;
}
void SDEncodedFree(void *p) { free(p); }
