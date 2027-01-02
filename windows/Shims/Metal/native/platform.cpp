// The Windows half of platform.h, and windows by their HWND.
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>
#define VK_USE_PLATFORM_WIN32_KHR
#include "platform.h"
#include "metalvk.h"

namespace mvk::platform {
static PFN_vkGetInstanceProcAddr loader;

PFN_vkGetInstanceProcAddr vulkan(std::string &reason) {
  HMODULE lib = LoadLibraryW(L"vulkan-1.dll");
  if (lib) loader = (PFN_vkGetInstanceProcAddr)(void *)GetProcAddress(lib, "vkGetInstanceProcAddr");
  if (!loader) reason = "vulkan-1.dll is missing. Install a current graphics driver.";
  return loader;
}
std::vector<const char *> surfaceExtensions() { return {VK_KHR_SURFACE_EXTENSION_NAME, VK_KHR_WIN32_SURFACE_EXTENSION_NAME}; }
void findLayers() {
  namespace fs = std::filesystem;
  wchar_t exe[MAX_PATH];
  GetModuleFileNameW(nullptr, exe, MAX_PATH);
  for (fs::path start : {fs::path(exe), fs::current_path() / "x"})
    for (fs::path p = start.parent_path(); !p.empty(); p = p.parent_path()) {
      for (const char *at : {"tools/vulkan/Bin", "Bin"}) {
        std::error_code e;
        if (fs::exists(p / at / "VkLayer_khronos_validation.json", e)) {
          SetEnvironmentVariableW(L"VK_ADD_LAYER_PATH", (p / at).make_preferred().c_str());
          return;
        }
      }
      if (p == p.root_path()) break;
    }
}

const VkTimeDomainEXT clock = VK_TIME_DOMAIN_QUERY_PERFORMANCE_COUNTER_EXT;
double seconds(uint64_t stamp) {
  LARGE_INTEGER f;
  QueryPerformanceFrequency(&f);
  return double(stamp) / double(f.QuadPart);
}
double now() {
  LARGE_INTEGER t;
  QueryPerformanceCounter(&t);
  return seconds(uint64_t(t.QuadPart));
}

std::string variable(const char *name) {
  char v[256];
  DWORD n = GetEnvironmentVariableA(name, v, sizeof v);
  return n && n < sizeof v ? std::string(v, n) : std::string();
}
void nameThread(const char *name) { SetThreadDescription(GetCurrentThread(), std::wstring(name, name + strlen(name)).c_str()); }
unsigned process() { return GetCurrentProcessId(); }
std::filesystem::path cacheFile(uint32_t, uint32_t) {
  wchar_t base[MAX_PATH];
  DWORD n = GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
  if (!n || n >= MAX_PATH) return {};
  return std::filesystem::path(base) / L"SuperdreamPort" / L"pipeline.cache";
}

bool canWatch() { return true; }
uint8_t *allocate(uint64_t size) { return (uint8_t *)VirtualAlloc(nullptr, size, MEM_RESERVE | MEM_COMMIT | MEM_WRITE_WATCH, PAGE_READWRITE); }
void free(uint8_t *memory, uint64_t) { VirtualFree(memory, 0, MEM_RELEASE); }
void forget(uint8_t *memory, uint64_t size) { ResetWriteWatch(memory, size); }
bool changes(uint8_t *memory, uint64_t size, Found found, void *context) {
  void *dirty[512];
  uint64_t at = 0, from = 0, to = 0;  // the run so far
  while (at < size) {
    ULONG_PTR count = 512;
    ULONG granularity;
    if (GetWriteWatch(WRITE_WATCH_FLAG_RESET, memory + at, size - at, dirty, &count, &granularity)) return false;
    for (ULONG_PTR i = 0; i < count; i++) {
      uint64_t o = uint64_t((uint8_t *)dirty[i] - memory);
      if (o != to) {
        if (to > from) found(context, from, to - from);
        from = o;
      }
      to = o + page;
    }
    if (count < 512) break;
    at = uint64_t((uint8_t *)dirty[511] - memory) + page;
  }
  if (to > from) found(context, from, to - from);
  return true;
}
}  // namespace mvk::platform

int mvk_attach_window(void *hinstance, void *hwnd, int width, int height, char *reason, size_t capacity) {
  void *window[2] = {hinstance, hwnd};
  return mvk_attach_surface([](void *context, void *instance, uint64_t *surface) -> int {
    auto **window = static_cast<void **>(context);
    auto create = (PFN_vkCreateWin32SurfaceKHR)(void *)mvk::platform::loader((VkInstance)instance, "vkCreateWin32SurfaceKHR");
    VkWin32SurfaceCreateInfoKHR c{VK_STRUCTURE_TYPE_WIN32_SURFACE_CREATE_INFO_KHR, nullptr, 0, (HINSTANCE)window[0], (HWND)window[1]};
    VkSurfaceKHR made = VK_NULL_HANDLE;
    if (!create || create((VkInstance)instance, &c, nullptr, &made) != VK_SUCCESS) return 0;
    *surface = (uint64_t)made;
    return 1;
  }, window, width, height, reason, capacity);
}
