// Pictures on disk, through the Windows Imaging Component.
#include <windows.h>
#include <wincodec.h>
#include <string>
#include <vector>
#include "metalvk.h"

namespace {
template <class T> struct Ref {
  T *p = nullptr;
  ~Ref() { if (p) p->Release(); }
  T **operator&() { return &p; }
  T *operator->() { return p; }
  operator T *() { return p; }
};
std::wstring wide(const char *s) {
  int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0);
  std::wstring w(n > 0 ? n : 1, 0);
  MultiByteToWideChar(CP_UTF8, 0, s, -1, w.data(), n);
  w.resize(wcslen(w.c_str()));
  return w;
}
IWICImagingFactory *factory() {
  // The factory is free threaded. COM stays on for the threads that come here.
  thread_local HRESULT entered = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
  (void)entered;
  static IWICImagingFactory *f = [] {
    IWICImagingFactory *f = nullptr;
    CoCreateInstance(CLSID_WICImagingFactory, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&f));
    return f;
  }();
  return f;
}
}  // namespace

int mvk_png_write(const char *path, int width, int height, const void *bgra, size_t rowBytes) {
  auto *f = factory();
  Ref<IWICStream> stream;
  Ref<IWICBitmapEncoder> encoder;
  Ref<IWICBitmapFrameEncode> frame;
  Ref<IPropertyBag2> bag;
  GUID format = GUID_WICPixelFormat32bppBGRA;
  return f && SUCCEEDED(f->CreateStream(&stream)) && SUCCEEDED(stream->InitializeFromFilename(wide(path).c_str(), GENERIC_WRITE)) &&
    SUCCEEDED(f->CreateEncoder(GUID_ContainerFormatPng, nullptr, &encoder)) && SUCCEEDED(encoder->Initialize(stream, WICBitmapEncoderNoCache)) &&
    SUCCEEDED(encoder->CreateNewFrame(&frame, &bag)) && SUCCEEDED(frame->Initialize(bag)) && SUCCEEDED(frame->SetSize(width, height)) &&
    SUCCEEDED(frame->SetPixelFormat(&format)) && IsEqualGUID(format, GUID_WICPixelFormat32bppBGRA) &&
    SUCCEEDED(frame->WritePixels(height, UINT(rowBytes), UINT(rowBytes * height), (BYTE *)bgra)) && SUCCEEDED(frame->Commit()) && SUCCEEDED(encoder->Commit());
}
uint8_t *mvk_image_decode(const char *path, const void *bytes, size_t length, int *width, int *height, int *channels) {
  auto *f = factory();
  Ref<IWICStream> stream;
  Ref<IWICBitmapDecoder> decoder;
  Ref<IWICBitmapFrameDecode> frame;
  Ref<IWICFormatConverter> plain;
  UINT w = 0, h = 0;
  WICPixelFormatGUID from;
  if (!f) return nullptr;
  if (path) {
    if (FAILED(f->CreateDecoderFromFilename(wide(path).c_str(), nullptr, GENERIC_READ, WICDecodeMetadataCacheOnDemand, &decoder))) return nullptr;
  } else if (FAILED(f->CreateStream(&stream)) || FAILED(stream->InitializeFromMemory((BYTE *)bytes, DWORD(length))) ||
             FAILED(f->CreateDecoderFromStream(stream, nullptr, WICDecodeMetadataCacheOnDemand, &decoder))) return nullptr;
  if (FAILED(decoder->GetFrame(0, &frame)) || FAILED(frame->GetSize(&w, &h)) || FAILED(frame->GetPixelFormat(&from)) || !w || !h || w > 16384 || h > 16384) return nullptr;
  bool grey = IsEqualGUID(from, GUID_WICPixelFormat8bppGray);
  int n = grey ? 1 : 4;
  auto *out = (uint8_t *)malloc(size_t(w) * h * n);
  if (!out) return nullptr;
  const GUID to = grey ? GUID_WICPixelFormat8bppGray : GUID_WICPixelFormat32bppRGBA;  // alpha is not multiplied
  bool done;
  if (IsEqualGUID(from, to)) done = SUCCEEDED(frame->CopyPixels(nullptr, w * n, w * h * n, out));
  else done = SUCCEEDED(f->CreateFormatConverter(&plain)) && SUCCEEDED(plain->Initialize(frame, to, WICBitmapDitherTypeNone, nullptr, 0, WICBitmapPaletteTypeCustom)) &&
    SUCCEEDED(plain->CopyPixels(nullptr, w * n, w * h * n, out));
  if (!done) { free(out); return nullptr; }
  *width = int(w);
  *height = int(h);
  *channels = n;
  return out;
}
void mvk_free(void *p) { free(p); }
