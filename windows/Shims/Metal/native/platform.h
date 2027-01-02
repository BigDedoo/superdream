// What the Vulkan core needs from the operating system. platform.cpp beside this file is for Windows.
// Every other file of the core is free of system calls.
#pragma once
#include <cstddef>
#include <cstdint>
#include <filesystem>
#include <string>
#include <vector>
#ifndef VK_NO_PROTOTYPES
#define VK_NO_PROTOTYPES
#endif
#include "vulkan/vulkan.h"

namespace mvk::platform {
// The Vulkan loader. Null, with a reason for the player, if there is none.
PFN_vkGetInstanceProcAddr vulkan(std::string &reason);
// Instance extensions for every kind of window this system has. Those the loader does not offer are left out.
std::vector<const char *> surfaceExtensions();
// Helps the loader find the validation layer, if it is not installed for the whole system.
void findLayers();

// The clock of gpuStartTime, which is also that of CACurrentMediaTime.
extern const VkTimeDomainEXT clock;
double seconds(uint64_t stamp);  // of a time stamp that Vulkan took from that clock
double now();

std::string variable(const char *name);  // of the environment. Empty if it is not set
void nameThread(const char *name);
unsigned process();
// Where the pipeline cache of a graphics card is kept. Empty if there is no place.
std::filesystem::path cacheFile(uint32_t vendor, uint32_t device);

// Memory of whole pages, zero at first, whose changed pages the system can name.
const uint64_t page = 4096;
bool canWatch();
uint8_t *allocate(uint64_t size);
void free(uint8_t *memory, uint64_t size);
void forget(uint8_t *memory, uint64_t size);  // counts all pages as unchanged
// Calls `found` with runs of pages written since the last call, in order, and counts them as unchanged from then on. A page that is
// written during the call is named now or the next time. False if the system cannot tell: then any page may have changed.
typedef void (*Found)(void *context, uint64_t offset, uint64_t length);
bool changes(uint8_t *memory, uint64_t size, Found found, void *context);
}  // namespace mvk::platform
