// Shared-mode, event-driven WASAPI output. See AudioNative.h.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <audioclient.h>
#include <avrt.h>
#include <mmdeviceapi.h>
#include <ksmedia.h>
#include <xmmintrin.h>
#include <atomic>
#include <initializer_list>
#include <new>
#include "AudioNative.h"

namespace {

template <class T> struct Com {
  T *p = nullptr;
  Com() = default;
  Com(const Com &) = delete;
  Com &operator=(const Com &) = delete;
  ~Com() { if (p) p->Release(); }
  T *operator->() const { return p; }
  void **out() { return reinterpret_cast<void **>(&p); }
};

/// Signals an event when the default output device becomes another one.
class Watcher final : public IMMNotificationClient {
  std::atomic<ULONG> references{1};
  HANDLE changed;
public:
  explicit Watcher(HANDLE event) : changed(event) {}
  ULONG STDMETHODCALLTYPE AddRef() override { return ++references; }
  ULONG STDMETHODCALLTYPE Release() override {
    ULONG left = --references;
    if (!left) delete this;
    return left;
  }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID id, void **out) override {
    if (id != __uuidof(IUnknown) && id != __uuidof(IMMNotificationClient)) { *out = nullptr; return E_NOINTERFACE; }
    *out = this;
    AddRef();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role, LPCWSTR) override {
    if (flow == eRender && role == eConsole) SetEvent(changed);
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR, DWORD) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override { return S_OK; }
};

} // namespace

struct sd_audio {
  double rate;
  uint32_t channels;
  sd_audio_render render;
  void *context;
  HANDLE thread = nullptr, stop = nullptr, changed = nullptr, data = nullptr, ready = nullptr;
  HRESULT first = E_FAIL;
  std::atomic<int32_t> opened{0}, playing{0}, error{0};
  std::atomic<uint32_t> bufferFrames{0};
  std::atomic<double> latency{0};
  std::atomic<uint64_t> frames{0};

  /// Plays on the current default device until it is told to stop or the device goes away.
  HRESULT play(IMMDeviceEnumerator *devices) {
    Com<IMMDevice> device;
    Com<IAudioClient> client;
    Com<IAudioRenderClient> output;
    HRESULT hr = devices->GetDefaultAudioEndpoint(eRender, eConsole, &device.p);
    if (FAILED(hr)) return hr;
    if (FAILED(hr = device->Activate(__uuidof(IAudioClient), CLSCTX_ALL, nullptr, client.out()))) return hr;
    {
      Com<IAudioClient2> modern;
      if (SUCCEEDED(client->QueryInterface(__uuidof(IAudioClient2), modern.out()))) {
        AudioClientProperties properties = {sizeof properties, FALSE, AudioCategory_GameMedia, AUDCLNT_STREAMOPTIONS_NONE};
        modern->SetClientProperties(&properties);
      }
    }
    WAVEFORMATEXTENSIBLE format = {};
    format.Format.wFormatTag = WAVE_FORMAT_EXTENSIBLE;
    format.Format.nChannels = static_cast<WORD>(channels);
    format.Format.nSamplesPerSec = static_cast<DWORD>(rate);
    format.Format.wBitsPerSample = 32;
    format.Format.nBlockAlign = static_cast<WORD>(channels * sizeof(float));
    format.Format.nAvgBytesPerSec = format.Format.nSamplesPerSec * format.Format.nBlockAlign;
    format.Format.cbSize = sizeof format - sizeof format.Format;
    format.Samples.wValidBitsPerSample = 32;
    format.dwChannelMask = channels == 1 ? SPEAKER_FRONT_CENTER : SPEAKER_FRONT_LEFT | SPEAKER_FRONT_RIGHT;
    format.SubFormat = KSDATAFORMAT_SUBTYPE_IEEE_FLOAT;
    const DWORD flags = AUDCLNT_STREAMFLAGS_EVENTCALLBACK | AUDCLNT_STREAMFLAGS_AUTOCONVERTPCM
      | AUDCLNT_STREAMFLAGS_SRC_DEFAULT_QUALITY | AUDCLNT_STREAMFLAGS_NOPERSIST;
    // A duration of zero asks for the smallest buffer that is safe with events.
    if (FAILED(hr = client->Initialize(AUDCLNT_SHAREMODE_SHARED, flags, 0, 0, &format.Format, nullptr))) return hr;
    if (FAILED(hr = client->SetEventHandle(data))) return hr;
    UINT32 size = 0;
    if (FAILED(hr = client->GetBufferSize(&size))) return hr;
    if (FAILED(hr = client->GetService(__uuidof(IAudioRenderClient), output.out()))) return hr;
    auto fill = [&]() -> HRESULT {
      UINT32 waiting = 0;
      HRESULT status = client->GetCurrentPadding(&waiting);
      if (FAILED(status) || waiting >= size) return status;
      BYTE *bytes = nullptr;
      const UINT32 count = size - waiting;
      if (FAILED(status = output->GetBuffer(count, &bytes))) return status;
      render(context, reinterpret_cast<float *>(bytes), count);
      frames += count;
      return output->ReleaseBuffer(count, 0);
    };
    if (FAILED(hr = fill())) return hr;
    if (FAILED(hr = client->Start())) return hr;
    REFERENCE_TIME delay = 0;
    client->GetStreamLatency(&delay);
    latency = static_cast<double>(delay) / 1e7 + size / rate;
    bufferFrames = size;
    ++opened;
    playing = 1;
    announce(S_OK);
    const HANDLE events[] = {stop, changed, data};
    for (;;) {
      const DWORD which = WaitForMultipleObjects(3, events, FALSE, 2000);
      if (which == WAIT_OBJECT_0 + 2) { if (FAILED(hr = fill())) break; else continue; }
      // No event for two seconds means that the device hangs. Reopen it.
      hr = which == WAIT_TIMEOUT ? AUDCLNT_E_DEVICE_INVALIDATED : S_OK;
      break;
    }
    client->Stop();
    playing = 0;
    return hr;
  }

  void announce(HRESULT hr) {
    if (WaitForSingleObject(ready, 0) == WAIT_OBJECT_0) return;
    first = hr;
    SetEvent(ready);
  }

  void run() {
    const HRESULT apartment = CoInitializeEx(nullptr, COINIT_MULTITHREADED);
    _mm_setcsr(_mm_getcsr() | 0x8040);  // flush denormals, like Core Audio's threads
    {
      Com<IMMDeviceEnumerator> devices;
      HRESULT hr = CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL, __uuidof(IMMDeviceEnumerator), devices.out());
      if (FAILED(hr)) {
        error = hr;
        announce(hr);
      } else {
        auto *watcher = new (std::nothrow) Watcher(changed);
        if (watcher) devices->RegisterEndpointNotificationCallback(watcher);
        DWORD task = 0;
        HANDLE boost = AvSetMmThreadCharacteristicsW(L"Pro Audio", &task);
        while (WaitForSingleObject(stop, 0) != WAIT_OBJECT_0) {
          ResetEvent(changed);
          if (FAILED(hr = play(devices.p))) {
            error = hr;
            announce(S_FALSE);
            const HANDLE events[] = {stop, changed};
            WaitForMultipleObjects(2, events, FALSE, hr == AUDCLNT_E_DEVICE_INVALIDATED ? 50 : 1000);
          }
        }
        if (boost) AvRevertMmThreadCharacteristics(boost);
        if (watcher) {
          devices->UnregisterEndpointNotificationCallback(watcher);
          watcher->Release();
        }
      }
    }
    if (SUCCEEDED(apartment)) CoUninitialize();
  }

  ~sd_audio() {
    for (HANDLE h : {thread, stop, changed, data, ready}) if (h) CloseHandle(h);
  }
};

static DWORD WINAPI audio_thread(void *audio) {
  static_cast<sd_audio *>(audio)->run();
  return 0;
}

extern "C" sd_audio *sd_audio_start(double rate, uint32_t channels, sd_audio_render render, void *context, int32_t *result) {
  *result = E_INVALIDARG;
  if (!(rate >= 8000 && rate <= 384000) || channels < 1 || channels > 2) return nullptr;
  auto *audio = new (std::nothrow) sd_audio{rate, channels, render, context};
  *result = E_OUTOFMEMORY;
  if (!audio) return nullptr;
  audio->stop = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  audio->ready = CreateEventW(nullptr, TRUE, FALSE, nullptr);
  audio->changed = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  audio->data = CreateEventW(nullptr, FALSE, FALSE, nullptr);
  if (audio->stop && audio->ready && audio->changed && audio->data)
    audio->thread = CreateThread(nullptr, 0, audio_thread, audio, 0, nullptr);
  if (!audio->thread) { delete audio; return nullptr; }
  WaitForSingleObject(audio->ready, INFINITE);
  *result = audio->first;
  if (FAILED(audio->first)) { sd_audio_stop(audio); return nullptr; }
  return audio;
}

extern "C" void sd_audio_stop(sd_audio *audio) {
  SetEvent(audio->stop);
  WaitForSingleObject(audio->thread, INFINITE);
  delete audio;
}

extern "C" sd_audio_status sd_audio_state(sd_audio *audio) {
  return {audio->opened, audio->playing, audio->error, audio->bufferFrames, audio->latency, audio->frames};
}
