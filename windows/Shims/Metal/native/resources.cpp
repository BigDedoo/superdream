// Buffers and textures.
#include "core.h"
#include <algorithm>
#include <emmintrin.h>
#include <new>
#include <smmintrin.h>

namespace mvk {
// MARK: Work on several processor cores

void parallel(int count, int grain, void (*body)(void *, int, int), void *context) {
  int cores = std::min<int>(std::max(1u, std::thread::hardware_concurrency() / 2), 8);
  int parts = std::min(cores, (count + grain - 1) / std::max(1, grain));
  if (parts <= 1) { body(context, 0, count); return; }
  std::vector<std::thread> threads;
  for (int i = 1; i < parts; i++)
    threads.emplace_back(body, context, int(int64_t(count) * i / parts), int(int64_t(count) * (i + 1) / parts));
  body(context, 0, count / parts);
  for (auto &t : threads) t.join();
}
static void copy(uint8_t *to, const uint8_t *from, uint64_t length) {
  const uint64_t piece = 4 << 20;
  if (length < 3 * piece) { memcpy(to, from, length); return; }
  struct Job { uint8_t *to; const uint8_t *from; uint64_t length; } job{to, from, length};
  parallel(int((length + piece - 1) / piece), 1, [](void *c, int a, int b) {
    auto &j = *static_cast<Job *>(c);
    uint64_t start = a * piece, end = std::min(j.length, b * piece);
    memcpy(j.to + start, j.from + start, end - start);
  }, &job);
}
// Video memory is not cached by the processor. Streaming loads read it 64 bytes at a time.
__attribute__((target("sse4.1"))) static void copyBack(uint8_t *to, const uint8_t *from, uint64_t length) {
  uint64_t i = 0;
  if (!(uintptr_t(from) & 15) && !(uintptr_t(to) & 15))
    for (; i + 64 <= length; i += 64)
      for (int j = 0; j < 64; j += 16)
        _mm_store_si128((__m128i *)(to + i + j), _mm_stream_load_si128((__m128i *)(from + i + j)));
  memcpy(to + i, from + i, length - i);
}

// MARK: Buffers
//
// The GPU reads `device`, in video memory. contents() returns ordinary memory, which is
// fast to read and write on the processor. The system notes the pages written there, and
// sync() carries them over at commit. A buffer the GPU writes uses the ordinary memory itself.
// So does any buffer that is made to be filled through contents(), on a system that cannot note pages.
// What is left there is carried over whole. A buffer made from bytes is carried over once, until contents() is called.

static const uint64_t page = platform::page, small = 16384;
static bool watching() {
  static const bool can = platform::variable("SD_NO_WATCH").empty() && platform::canWatch();
  return can;
}

Buffer::~Buffer() {
  if (hostBuffer) vkDestroyBuffer(mvk::device.handle, hostBuffer, nullptr);
  if (hostMemory) vkFreeMemory(mvk::device.handle, hostMemory, nullptr);
  if (kind == Small) ::operator delete(host, std::align_val_t(page));
  if (kind == Watched) platform::free(host, room());
  mvk::device.shared.give(device);
}
void *Buffer::contents() {
  if (exposed.load(std::memory_order_acquire)) return host;
  if (storage >= 2) return nullptr;
  std::lock_guard hold(mutex);
  if (exposed) return host;
  if (!host) {
    if (size <= small) {
      kind = Small;
      host = (uint8_t *)::operator new(room(), std::align_val_t(page), std::nothrow);
      if (host) memset(host, 0, room());
    } else {
      kind = Watched;
      host = platform::allocate(room());
    }
    if (!host) { kind = None; logLine("no memory for a buffer of %llu bytes", (unsigned long long)size); return nullptr; }
    if (!all) {
      // Video memory that is not open to the processor holds the zeros of sync(), as `host` does.
      if (device.mapped()) copyBack(host, device.mapped(), size);
      if (kind == Watched && watching()) platform::forget(host, room());
    }
  }
  exposed.store(true, std::memory_order_release);
  return host;
}
void Buffer::upload(uint64_t offset, uint64_t length) {
  if (!length) return;
  if (uint8_t *to = device.mapped()) { copy(to + offset, host + offset, length); return; }
  std::lock_guard hold(mvk::device.uploads.mutex);
  auto &up = mvk::device.uploads;
  VkCommandBuffer cmd = up.begin(nullptr);
  if (batch == up.commands->id) memoryBarrier(cmd);
  batch = up.commands->id;
  up.commands->keep(static_cast<Object *>(this));
  auto at = up.commands->arena.take(length);
  if (!at.data) return;
  copy(at.data, host + offset, length);
  VkBufferCopy c{at.offset, device.offset + offset, length};
  vkCmdCopyBuffer(cmd, at.buffer, device.block->buffer, 1, &c);
}
static void zero(Buffer *b) {
  std::lock_guard hold(device.uploads.mutex);
  VkCommandBuffer cmd = device.uploads.begin(nullptr);
  device.uploads.commands->keep(static_cast<Object *>(b));
  b->batch = device.uploads.commands->id;
  vkCmdFillBuffer(cmd, b->device.block->buffer, b->device.offset, align(b->size, 4), 0);
}
void Buffer::sync() {
  if (coherent || (!exposed && !all)) return;
  std::lock_guard hold(mutex);
  if (!exposed && !host) {  // never filled
    all = false;
    // By the processor if it can. The GPU would come to it later, when contents() may have been read and written already.
    if (uint8_t *to = device.mapped()) memset(to, 0, size);
    else zero(this);
    return;
  }
  if (all || kind == Small) {
    if (kind == Watched && watching()) platform::forget(host, room());
    all = false;
    upload(0, size);
    return;
  }
  if (kind != Watched) return;
  auto found = [](void *buffer, uint64_t offset, uint64_t length) {
    auto *b = static_cast<Buffer *>(buffer);
    if (offset < b->size) b->upload(offset, std::min(length, b->size - offset));
  };
  if (!watching() || !platform::changes(host, room(), found, this)) upload(0, size);
}
void Buffer::share() {
  if (coherent || storage >= 2 || !contents()) return;
  std::lock_guard hold(mutex);
  if (coherent) return;
  auto &d = mvk::device;
  const uint64_t room = this->room();
  VkMemoryHostPointerPropertiesEXT may{VK_STRUCTURE_TYPE_MEMORY_HOST_POINTER_PROPERTIES_EXT};
  const auto type = VK_EXTERNAL_MEMORY_HANDLE_TYPE_HOST_ALLOCATION_BIT_EXT;
  if (d.importAlignment && !(uintptr_t(host) % d.importAlignment) && !(room % d.importAlignment) && vkGetMemoryHostPointerPropertiesEXT &&
      vkGetMemoryHostPointerPropertiesEXT(d.handle, type, host, &may) == VK_SUCCESS && may.memoryTypeBits) {
    VkPhysicalDeviceMemoryProperties2 m{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_MEMORY_PROPERTIES_2};
    vkGetPhysicalDeviceMemoryProperties2(d.physical, &m);
    uint32_t index = 0;
    for (uint32_t i = 0; i < m.memoryProperties.memoryTypeCount; i++)
      if (may.memoryTypeBits >> i & 1) { index = i; if (m.memoryProperties.memoryTypes[i].propertyFlags & VK_MEMORY_PROPERTY_HOST_CACHED_BIT) break; }
    VkExternalMemoryBufferCreateInfo e{VK_STRUCTURE_TYPE_EXTERNAL_MEMORY_BUFFER_CREATE_INFO, nullptr, type};
    VkBufferCreateInfo c{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, &e};
    c.size = room;
    c.usage = VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | VK_BUFFER_USAGE_INDEX_BUFFER_BIT | VK_BUFFER_USAGE_INDIRECT_BUFFER_BIT | VK_BUFFER_USAGE_TRANSFER_SRC_BIT |
      VK_BUFFER_USAGE_TRANSFER_DST_BIT | VK_BUFFER_USAGE_SHADER_DEVICE_ADDRESS_BIT;
    VkMemoryAllocateFlagsInfo flags{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_FLAGS_INFO, nullptr, VK_MEMORY_ALLOCATE_DEVICE_ADDRESS_BIT};
    VkImportMemoryHostPointerInfoEXT from{VK_STRUCTURE_TYPE_IMPORT_MEMORY_HOST_POINTER_INFO_EXT, &flags, type, host};
    VkMemoryAllocateInfo a{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, &from, room, index};
    if (vkCreateBuffer(d.handle, &c, nullptr, &hostBuffer) == VK_SUCCESS && vkAllocateMemory(d.handle, &a, nullptr, &hostMemory) == VK_SUCCESS &&
        vkBindBufferMemory(d.handle, hostBuffer, hostMemory, 0) == VK_SUCCESS) {
      VkBufferDeviceAddressInfo at{VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO, nullptr, hostBuffer};
      hostAddress = vkGetBufferDeviceAddress(d.handle, &at);
      coherent.store(true, std::memory_order_release);
      return;
    }
  }
  static std::once_flag once;
  std::call_once(once, [] { logLine("host memory cannot be imported: GPU writes to shared buffers will not reach contents()"); });
}

// MARK: Formats

static Format make(VkFormat f, int bytes, VkFormat pair = VK_FORMAT_UNDEFINED, VkImageAspectFlags aspect = VK_IMAGE_ASPECT_COLOR_BIT, int block = 1) {
  return {f, block, block, bytes, aspect, 0, pair};
}
const Format *format(int metal) {
  static const std::unordered_map<int, Format> table = [] {
    std::unordered_map<int, Format> t;
    const auto D = VK_IMAGE_ASPECT_DEPTH_BIT, S = VK_IMAGE_ASPECT_STENCIL_BIT;
    const auto none = VK_FORMAT_UNDEFINED;
    t[10] = make(VK_FORMAT_R8_UNORM, 1); t[11] = make(VK_FORMAT_R8_SRGB, 1, VK_FORMAT_R8_UNORM);
    t[12] = make(VK_FORMAT_R8_SNORM, 1); t[13] = make(VK_FORMAT_R8_UINT, 1); t[14] = make(VK_FORMAT_R8_SINT, 1);
    t[20] = make(VK_FORMAT_R16_UNORM, 2); t[22] = make(VK_FORMAT_R16_SNORM, 2); t[23] = make(VK_FORMAT_R16_UINT, 2);
    t[24] = make(VK_FORMAT_R16_SINT, 2); t[25] = make(VK_FORMAT_R16_SFLOAT, 2);
    t[30] = make(VK_FORMAT_R8G8_UNORM, 2); t[31] = make(VK_FORMAT_R8G8_SRGB, 2, VK_FORMAT_R8G8_UNORM);
    t[32] = make(VK_FORMAT_R8G8_SNORM, 2); t[33] = make(VK_FORMAT_R8G8_UINT, 2); t[34] = make(VK_FORMAT_R8G8_SINT, 2);
    t[53] = make(VK_FORMAT_R32_UINT, 4); t[54] = make(VK_FORMAT_R32_SINT, 4); t[55] = make(VK_FORMAT_R32_SFLOAT, 4);
    t[60] = make(VK_FORMAT_R16G16_UNORM, 4); t[62] = make(VK_FORMAT_R16G16_SNORM, 4); t[63] = make(VK_FORMAT_R16G16_UINT, 4);
    t[64] = make(VK_FORMAT_R16G16_SINT, 4); t[65] = make(VK_FORMAT_R16G16_SFLOAT, 4);
    t[70] = make(VK_FORMAT_R8G8B8A8_UNORM, 4, VK_FORMAT_R8G8B8A8_SRGB); t[71] = make(VK_FORMAT_R8G8B8A8_SRGB, 4, VK_FORMAT_R8G8B8A8_UNORM);
    t[72] = make(VK_FORMAT_R8G8B8A8_SNORM, 4); t[73] = make(VK_FORMAT_R8G8B8A8_UINT, 4); t[74] = make(VK_FORMAT_R8G8B8A8_SINT, 4);
    t[80] = make(VK_FORMAT_B8G8R8A8_UNORM, 4, VK_FORMAT_B8G8R8A8_SRGB); t[81] = make(VK_FORMAT_B8G8R8A8_SRGB, 4, VK_FORMAT_B8G8R8A8_UNORM);
    t[90] = make(VK_FORMAT_A2B10G10R10_UNORM_PACK32, 4); t[91] = make(VK_FORMAT_A2B10G10R10_UINT_PACK32, 4);
    t[92] = make(VK_FORMAT_B10G11R11_UFLOAT_PACK32, 4); t[93] = make(VK_FORMAT_E5B9G9R9_UFLOAT_PACK32, 4); t[94] = make(VK_FORMAT_A2R10G10B10_UNORM_PACK32, 4);
    t[103] = make(VK_FORMAT_R32G32_UINT, 8); t[104] = make(VK_FORMAT_R32G32_SINT, 8); t[105] = make(VK_FORMAT_R32G32_SFLOAT, 8);
    t[110] = make(VK_FORMAT_R16G16B16A16_UNORM, 8); t[112] = make(VK_FORMAT_R16G16B16A16_SNORM, 8); t[113] = make(VK_FORMAT_R16G16B16A16_UINT, 8);
    t[114] = make(VK_FORMAT_R16G16B16A16_SINT, 8); t[115] = make(VK_FORMAT_R16G16B16A16_SFLOAT, 8);
    t[123] = make(VK_FORMAT_R32G32B32A32_UINT, 16); t[124] = make(VK_FORMAT_R32G32B32A32_SINT, 16); t[125] = make(VK_FORMAT_R32G32B32A32_SFLOAT, 16);
    const auto C = VK_IMAGE_ASPECT_COLOR_BIT;
    t[130] = make(VK_FORMAT_BC1_RGBA_UNORM_BLOCK, 8, VK_FORMAT_BC1_RGBA_SRGB_BLOCK, C, 4); t[131] = make(VK_FORMAT_BC1_RGBA_SRGB_BLOCK, 8, VK_FORMAT_BC1_RGBA_UNORM_BLOCK, C, 4);
    t[134] = make(VK_FORMAT_BC3_UNORM_BLOCK, 16, VK_FORMAT_BC3_SRGB_BLOCK, C, 4); t[135] = make(VK_FORMAT_BC3_SRGB_BLOCK, 16, VK_FORMAT_BC3_UNORM_BLOCK, C, 4);
    t[140] = make(VK_FORMAT_BC4_UNORM_BLOCK, 8, none, C, 4); t[142] = make(VK_FORMAT_BC5_UNORM_BLOCK, 16, none, C, 4);
    t[152] = make(VK_FORMAT_BC7_UNORM_BLOCK, 16, VK_FORMAT_BC7_SRGB_BLOCK, C, 4); t[153] = make(VK_FORMAT_BC7_SRGB_BLOCK, 16, VK_FORMAT_BC7_UNORM_BLOCK, C, 4);
    t[250] = make(VK_FORMAT_D16_UNORM, 2, none, D); t[252] = make(VK_FORMAT_D32_SFLOAT, 4, none, D);
    t[253] = make(VK_FORMAT_S8_UINT, 1, none, S); t[260] = make(VK_FORMAT_D32_SFLOAT_S8_UINT, 8, none, D | S);
    // ASTC has no support on desktop GPUs. Such textures are RGBA8, decoded as they are filled.
    const int sides[][2] = {{4, 4}, {5, 4}, {5, 5}, {6, 5}, {6, 6}, {0, 0}, {8, 5}, {8, 6}, {8, 8}, {10, 5}, {10, 6}, {10, 8}, {10, 10}, {12, 10}, {12, 12}};
    for (int i = 0; i < 15; i++) {
      if (!sides[i][0]) continue;
      int code = sides[i][0] << 4 | sides[i][1];
      t[186 + i] = {VK_FORMAT_R8G8B8A8_SRGB, sides[i][0], sides[i][1], 16, C, code, VK_FORMAT_R8G8B8A8_UNORM};
      t[204 + i] = {VK_FORMAT_R8G8B8A8_UNORM, sides[i][0], sides[i][1], 16, C, code, VK_FORMAT_R8G8B8A8_SRGB};
    }
    return t;
  }();
  auto it = table.find(metal);
  return it == table.end() ? nullptr : &it->second;
}
static bool isSRGB(VkFormat f) {
  return f == VK_FORMAT_R8G8B8A8_SRGB || f == VK_FORMAT_B8G8R8A8_SRGB || f == VK_FORMAT_R8_SRGB || f == VK_FORMAT_R8G8_SRGB;
}

// MARK: Textures

Texture::~Texture() {
  for (auto &t : targets) vkDestroyImageView(device.handle, t.view, nullptr);
  if (sampled) vkDestroyImageView(device.handle, sampled, nullptr);
  if (storageView) vkDestroyImageView(device.handle, storageView, nullptr);
  if (parent) { parent->release(); return; }
  if (image) vkDestroyImage(device.handle, image, nullptr);
  device.images.give(memory);
}
void Texture::name(const char *n) { if (!parent) nameObject(VK_OBJECT_TYPE_IMAGE, (uint64_t)image, n); }

static VkImageView makeView(const Texture *t, VkImageViewType type, int level, int levels, int slice, int slices, VkImageUsageFlags use, bool mapped) {
  VkImageViewUsageCreateInfo only{VK_STRUCTURE_TYPE_IMAGE_VIEW_USAGE_CREATE_INFO, nullptr, use};
  VkImageViewCreateInfo c{VK_STRUCTURE_TYPE_IMAGE_VIEW_CREATE_INFO, &only};
  c.image = t->image;
  c.viewType = type;
  c.format = t->fmt->vk;
  if (mapped) {
    const VkComponentSwizzle s[] = {VK_COMPONENT_SWIZZLE_ZERO, VK_COMPONENT_SWIZZLE_ONE, VK_COMPONENT_SWIZZLE_R, VK_COMPONENT_SWIZZLE_G, VK_COMPONENT_SWIZZLE_B, VK_COMPONENT_SWIZZLE_A};
    const uint8_t *w = t->desc.swizzle;
    if (w[0] || w[1] || w[2] || w[3]) c.components = {s[w[0] % 6], s[w[1] % 6], s[w[2] % 6], s[w[3] % 6]};
  }
  VkImageAspectFlags aspect = t->fmt->aspect;
  if (mapped && (aspect & VK_IMAGE_ASPECT_DEPTH_BIT)) aspect = VK_IMAGE_ASPECT_DEPTH_BIT;
  c.subresourceRange = {aspect, uint32_t(t->baseLevel + level), uint32_t(levels), uint32_t(t->baseSlice + slice), uint32_t(slices)};
  VkImageView v = VK_NULL_HANDLE;
  check(vkCreateImageView(device.handle, &c, nullptr, &v), "vkCreateImageView");
  return v;
}
static void makeViews(Texture *t) {
  static const VkImageViewType types[] = {VK_IMAGE_VIEW_TYPE_1D, VK_IMAGE_VIEW_TYPE_1D_ARRAY, VK_IMAGE_VIEW_TYPE_2D, VK_IMAGE_VIEW_TYPE_2D_ARRAY,
    VK_IMAGE_VIEW_TYPE_2D, VK_IMAGE_VIEW_TYPE_CUBE, VK_IMAGE_VIEW_TYPE_CUBE_ARRAY, VK_IMAGE_VIEW_TYPE_3D, VK_IMAGE_VIEW_TYPE_2D_ARRAY};
  auto type = types[t->desc.type];
  if (t->usage & VK_IMAGE_USAGE_SAMPLED_BIT)
    t->sampled = makeView(t, type, 0, t->desc.levels, 0, t->imageLayers(), VK_IMAGE_USAGE_SAMPLED_BIT, true);
  if ((t->usage & VK_IMAGE_USAGE_STORAGE_BIT) && !isSRGB(t->fmt->vk)) {
    bool cube = t->desc.type == 5 || t->desc.type == 6;
    t->storageView = makeView(t, cube ? VK_IMAGE_VIEW_TYPE_2D_ARRAY : type, 0, 1, 0, t->imageLayers(), VK_IMAGE_USAGE_STORAGE_BIT, false);
  }
}
VkImageView Texture::target(int level, int slice, int plane, int layers) {
  std::lock_guard hold(mutex);
  if (volume()) slice = plane;
  for (auto &t : targets) if (t.level == level && t.slice == slice && t.layers == layers) return t.view;
  auto use = (fmt->aspect & VK_IMAGE_ASPECT_COLOR_BIT) ? VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
  VkImageView v = makeView(this, layers > 1 ? VK_IMAGE_VIEW_TYPE_2D_ARRAY : VK_IMAGE_VIEW_TYPE_2D, level, 1, slice, layers, use, false);
  targets.push_back({level, slice, layers, volume(), v});
  return v;
}

static MVKTexture *createTexture(const MVKTextureDesc &d) {
  const Format *f = format(d.format);
  if (!f || d.width < 1 || d.height < 1 || d.depth < 1 || d.layers < 1 || d.levels < 1 || d.type < 0 || d.type > 8) {
    logLine("no texture of format %d, type %d, %dx%dx%d", d.format, d.type, d.width, d.height, d.depth);
    return nullptr;
  }
  auto *t = new MVKTexture;
  t->desc = d;
  t->fmt = f;
  bool color = f->aspect & VK_IMAGE_ASPECT_COLOR_BIT, compressed = f->block > 1 && !f->astc;
  VkImageCreateInfo c{VK_STRUCTURE_TYPE_IMAGE_CREATE_INFO};
  c.imageType = d.type < 2 ? VK_IMAGE_TYPE_1D : d.type == 7 ? VK_IMAGE_TYPE_3D : VK_IMAGE_TYPE_2D;
  c.format = f->vk;
  c.extent = {uint32_t(d.width), uint32_t(d.height), uint32_t(d.depth)};
  c.mipLevels = d.levels;
  c.arrayLayers = t->imageLayers();
  c.samples = VkSampleCountFlagBits(d.samples);
  const auto attachment = color ? VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT : VK_IMAGE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT;
  c.usage = VK_IMAGE_USAGE_TRANSFER_SRC_BIT | VK_IMAGE_USAGE_TRANSFER_DST_BIT;
  if (!d.usage || (d.usage & 1)) c.usage |= VK_IMAGE_USAGE_SAMPLED_BIT;
  if (d.usage & 2) c.usage |= VK_IMAGE_USAGE_STORAGE_BIT;
  if (d.usage & 4) c.usage |= attachment;
  VkFormat list[2] = {f->vk, f->pair};
  VkImageFormatListCreateInfo formats{VK_STRUCTURE_TYPE_IMAGE_FORMAT_LIST_CREATE_INFO, nullptr, 2, list};
  if (d.usage & 16) c.flags |= VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT;
  else if (f->pair) { c.flags |= VK_IMAGE_CREATE_MUTABLE_FORMAT_BIT; c.pNext = &formats; }
  if (isSRGB(f->vk) && (d.usage & 2)) c.flags |= VK_IMAGE_CREATE_EXTENDED_USAGE_BIT;
  if (d.type == 5 || d.type == 6) c.flags |= VK_IMAGE_CREATE_CUBE_COMPATIBLE_BIT;
  if (d.type == 7 && (d.usage & 4)) c.flags |= VK_IMAGE_CREATE_2D_ARRAY_COMPATIBLE_BIT;
  t->usage = c.usage;
  if (!check(vkCreateImage(device.handle, &c, nullptr, &t->image), "vkCreateImage")) { t->release(); return nullptr; }
  VkMemoryDedicatedRequirements alone{VK_STRUCTURE_TYPE_MEMORY_DEDICATED_REQUIREMENTS};
  VkMemoryRequirements2 need{VK_STRUCTURE_TYPE_MEMORY_REQUIREMENTS_2, &alone};
  VkImageMemoryRequirementsInfo2 of{VK_STRUCTURE_TYPE_IMAGE_MEMORY_REQUIREMENTS_INFO_2, nullptr, t->image};
  vkGetImageMemoryRequirements2(device.handle, &of, &need);
  auto &r = need.memoryRequirements;
  if (!(r.memoryTypeBits >> device.images.type & 1)) { logLine("texture format %d fits no video memory", d.format); t->release(); return nullptr; }
  // Small targets share blocks. Large ones get what the driver prefers.
  bool own = alone.requiresDedicatedAllocation || (alone.prefersDedicatedAllocation && r.size >= (1 << 20));
  t->memory = device.images.take(r.size, r.alignment, own ? t->image : VK_NULL_HANDLE);
  if (!t->memory) { t->release(); return nullptr; }
  vkBindImageMemory(device.handle, t->image, t->memory.block->memory, t->memory.offset);
  makeViews(t);

  std::lock_guard hold(device.uploads.mutex);
  VkCommandBuffer cmd = device.uploads.begin(t);
  VkImageMemoryBarrier2 b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2};
  b.srcStageMask = b.dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
  b.srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT;
  b.dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT;
  b.newLayout = VK_IMAGE_LAYOUT_GENERAL;
  b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
  b.image = t->image;
  b.subresourceRange = {f->aspect, 0, VK_REMAINING_MIP_LEVELS, 0, VK_REMAINING_ARRAY_LAYERS};
  VkDependencyInfo dep{VK_STRUCTURE_TYPE_DEPENDENCY_INFO};
  dep.imageMemoryBarrierCount = 1;
  dep.pImageMemoryBarriers = &b;
  vkCmdPipelineBarrier2(cmd, &dep);
  // Fresh memory on iOS is zero, and a few passes read a texture before its first write.
  if (!compressed && d.samples == 1) {
    if (color) { VkClearColorValue none{}; vkCmdClearColorImage(cmd, t->image, VK_IMAGE_LAYOUT_GENERAL, &none, 1, &b.subresourceRange); }
    else { VkClearDepthStencilValue none{}; vkCmdClearDepthStencilImage(cmd, t->image, VK_IMAGE_LAYOUT_GENERAL, &none, 1, &b.subresourceRange); }
  }
  return t;
}

static VkBufferImageCopy region(const Texture *t, int x, int y, int z, int w, int h, int d, int level, int slice) {
  VkBufferImageCopy c{};
  VkImageAspectFlags aspect = t->fmt->aspect & VK_IMAGE_ASPECT_DEPTH_BIT ? VkImageAspectFlags(VK_IMAGE_ASPECT_DEPTH_BIT) : t->fmt->aspect;
  c.imageSubresource = {aspect, uint32_t(t->baseLevel + level), uint32_t(t->volume() ? 0 : t->baseSlice + slice), 1};
  c.imageOffset = {x, y, z};
  c.imageExtent = {uint32_t(w), uint32_t(h), uint32_t(d)};
  return c;
}
static void replace(Texture *t, int x, int y, int z, int w, int h, int d, int level, int slice, const uint8_t *bytes, uint64_t rowBytes, uint64_t imageBytes) {
  const Format *f = t->fmt;
  if (x < 0 || y < 0 || z < 0 || w < 1 || h < 1 || d < 1 || level >= t->desc.levels || slice >= t->imageLayers() ||
      x + w > t->extent(t->desc.width, level) || y + h > t->extent(t->desc.height, level) || z + d > t->extent(t->desc.depth, level)) {
    logLine("replace: %dx%dx%d at %d,%d,%d of level %d is outside of the texture", w, h, d, x, y, z, level);
    return;
  }
  bool astc = f->astc;
  uint64_t row = astc ? uint64_t(w) * 4 : uint64_t((w + f->block - 1) / f->block) * f->bytes;
  int rows = astc ? h : (h + f->blockHeight - 1) / f->blockHeight;
  uint64_t total = row * rows * d;
  if (!imageBytes) imageBytes = rowBytes * ((h + f->blockHeight - 1) / f->blockHeight);

  std::vector<uint8_t> plain;
  if (astc) {
    plain.resize(total);
    for (int k = 0; k < d; k++) decodeASTC(bytes + k * imageBytes, rowBytes, f->astc, w, h, isSRGB(f->vk), plain.data() + k * row * rows, row);
    bytes = plain.data();
    rowBytes = row;
    imageBytes = row * rows;
  }
  auto fill = [&](uint8_t *to) {
    for (int k = 0; k < d; k++) {
      uint8_t *at = to + k * row * rows;
      const uint8_t *from = bytes + k * imageBytes;
      if (rowBytes == row) memcpy(at, from, row * rows);
      else for (int j = 0; j < rows; j++) memcpy(at + j * row, from + j * rowBytes, row);
    }
  };
  // Large pictures are copied before the lock is taken, so that loaders do not wait for each other.
  Arena staging;
  staging.heap = &device.upload;
  Arena::Piece at{};
  bool large = total > (256 << 10);
  if (large) {
    at = staging.take(total, 16);
    if (!at.data) return;
    fill(at.data);
  }
  bool full;
  {
    std::lock_guard hold(device.uploads.mutex);
    VkCommandBuffer cmd = device.uploads.begin(t);
    auto &arena = device.uploads.commands->arena;
    if (large) arena.chunks.insert(arena.chunks.begin(), staging.chunks.begin(), staging.chunks.end());
    else {
      at = arena.take(total, 16);
      if (!at.data) return;
      fill(at.data);
    }
    VkBufferImageCopy c = region(t, x, y, z, w, h, d, level, slice);
    c.bufferOffset = at.offset;
    vkCmdCopyBufferToImage(cmd, at.buffer, t->image, VK_IMAGE_LAYOUT_GENERAL, 1, &c);
    device.uploads.bytes += total;
    full = device.uploads.bytes > (64 << 20);
  }
  if (full) flushUploads();
}
static bool read(Texture *t, int x, int y, int z, int w, int h, int d, int level, int slice, uint8_t *bytes, uint64_t rowBytes, uint64_t imageBytes) {
  const Format *f = t->fmt;
  if (f->astc || !(t->usage & VK_IMAGE_USAGE_TRANSFER_SRC_BIT) || level >= t->desc.levels || slice >= t->imageLayers()) return false;
  int texel = f->bytes;
  if (f->vk == VK_FORMAT_D32_SFLOAT_S8_UINT) texel = 4;
  uint64_t row = uint64_t((w + f->block - 1) / f->block) * texel;
  int rows = (h + f->blockHeight - 1) / f->blockHeight;
  if (!imageBytes) imageBytes = rowBytes * rows;
  Span span = device.readback.take(row * rows * d, 256);
  if (!span) return false;
  Commands *c = obtain();
  memoryBarrier(c->cmd);
  c->keep(t);
  VkBufferImageCopy copy = region(t, x, y, z, w, h, d, level, slice);
  copy.bufferOffset = span.offset;
  vkCmdCopyImageToBuffer(c->cmd, t->image, VK_IMAGE_LAYOUT_GENERAL, span.block->buffer, 1, &copy);
  memoryBarrier(c->cmd);
  waitFor(submit(c, nullptr, nullptr));
  for (int k = 0; k < d; k++)
    for (int j = 0; j < rows; j++) memcpy(bytes + k * imageBytes + j * rowBytes, span.mapped() + (uint64_t(k) * rows + j) * row, row);
  device.readback.give(span);
  return !device.lost;
}

void mipmaps(VkCommandBuffer cmd, Texture *t) {
  VkFormatProperties p;
  vkGetPhysicalDeviceFormatProperties(device.physical, t->fmt->vk, &p);
  const auto needed = VK_FORMAT_FEATURE_BLIT_SRC_BIT | VK_FORMAT_FEATURE_BLIT_DST_BIT | VK_FORMAT_FEATURE_SAMPLED_IMAGE_FILTER_LINEAR_BIT;
  if ((p.optimalTilingFeatures & needed) != VkFormatFeatureFlags(needed) || !(t->fmt->aspect & VK_IMAGE_ASPECT_COLOR_BIT)) {
    logLine("generateMipmaps: format %d cannot be filtered", t->desc.format);
    return;
  }
  for (int i = 1; i < t->desc.levels; i++) {
    if (i > 1) memoryBarrier(cmd);
    VkImageBlit b{};
    uint32_t layers = t->volume() ? 1 : t->imageLayers();
    auto side = [&](int l) { return VkOffset3D{t->extent(t->desc.width, l), t->extent(t->desc.height, l), t->volume() ? t->extent(t->desc.depth, l) : 1}; };
    b.srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, uint32_t(t->baseLevel + i - 1), uint32_t(t->baseSlice), layers};
    b.dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, uint32_t(t->baseLevel + i), uint32_t(t->baseSlice), layers};
    b.srcOffsets[1] = side(i - 1);
    b.dstOffsets[1] = side(i);
    vkCmdBlitImage(cmd, t->image, VK_IMAGE_LAYOUT_GENERAL, t->image, VK_IMAGE_LAYOUT_GENERAL, 1, &b, VK_FILTER_LINEAR);
  }
}
}  // namespace mvk

using namespace mvk;

MVKBuffer *mvk_buffer_create(const void *bytes, uint64_t length, int storage, void *external) {
  auto *b = new MVKBuffer;
  b->size = length;
  b->storage = storage;
  if (!bytes && !external && storage < 2 && length > small && !watching()) {
    b->all = true;
    b->share();
    if (b->coherent) return b;
  }
  b->device = device.shared.take(length + 16, 256);
  if (!b->device) { b->release(); return nullptr; }
  if (external) {
    b->kind = Buffer::External;
    b->host = (uint8_t *)external;
    b->exposed = true;
    b->upload(0, length);
  } else if (bytes) {
    if (uint8_t *to = b->device.mapped()) copy(to, (const uint8_t *)bytes, length);
    else {
      b->all = true;
      if (void *to = b->contents()) memcpy(to, bytes, length);
      b->exposed = false;  // nobody has the pointer yet
    }
  } else if (storage >= 2) zero(b);
  else b->all = true;
  return b;
}
void *mvk_buffer_contents(MVKBuffer *b) { return b->contents(); }
void mvk_buffer_did_modify(MVKBuffer *b, uint64_t offset, uint64_t length) {
  if (b->kind != Buffer::External || b->coherent || offset >= b->size) return;
  std::lock_guard hold(b->mutex);
  b->upload(offset, std::min(length, b->size - offset));
}
uint64_t mvk_buffer_address(MVKBuffer *b) { return b->address(); }
uint64_t mvk_buffer_allocated(MVKBuffer *b) { return b->device ? b->device.size : b->room(); }

MVKTexture *mvk_texture_create(const MVKTextureDesc *d) { return createTexture(*d); }
MVKTexture *mvk_texture_view(MVKTexture *t, int pixels, int type, int level, int levels, int slice, int slices) {
  const Format *f = format(pixels);
  if (!f || level < 0 || slice < 0 || level + levels > t->desc.levels || slice + slices > t->imageLayers()) return nullptr;
  auto *v = new MVKTexture;
  t->retain();
  v->parent = t;
  v->desc = t->desc;
  v->desc.format = pixels;
  v->desc.type = type;
  v->desc.width = t->extent(t->desc.width, level);
  v->desc.height = t->extent(t->desc.height, level);
  v->desc.depth = t->extent(t->desc.depth, level);
  v->desc.levels = levels;
  v->desc.layers = type == 5 || type == 6 ? std::max(1, slices / 6) : type == 7 ? 1 : slices;
  v->fmt = f;
  v->image = t->image;
  v->usage = t->usage;
  v->baseLevel = t->baseLevel + level;
  v->baseSlice = t->baseSlice + slice;
  makeViews(v);
  return v;
}
void mvk_texture_replace(MVKTexture *t, int x, int y, int z, int w, int h, int d, int level, int slice, const void *bytes, uint64_t rowBytes, uint64_t imageBytes) {
  replace(t, x, y, z, w, h, d, level, slice, (const uint8_t *)bytes, rowBytes, imageBytes);
}
int mvk_texture_read(MVKTexture *t, int x, int y, int z, int w, int h, int d, int level, int slice, void *bytes, uint64_t rowBytes, uint64_t imageBytes) {
  return read(t, x, y, z, w, h, d, level, slice, (uint8_t *)bytes, rowBytes, imageBytes);
}
void mvk_texture_make_mipmaps(MVKTexture *t) {
  if (t->desc.levels < 2) return;
  std::lock_guard hold(device.uploads.mutex);
  mipmaps(device.uploads.begin(t), t);
}
uint64_t mvk_texture_allocated(MVKTexture *t) {
  Texture *r = t;
  while (r->parent) r = r->parent;
  return r->memory.size;
}
int mvk_format_supported(int f) { const Format *p = format(f); return p && !p->astc; }
int mvk_format_bytes(int f, int *blockWidth, int *blockHeight) {
  const Format *p = format(f);
  if (!p) return 0;
  if (blockWidth) *blockWidth = p->block;
  if (blockHeight) *blockHeight = p->blockHeight;
  return p->bytes;
}
