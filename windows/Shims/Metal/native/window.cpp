// The window: a swapchain that takes one finished picture per frame.
#include "core.h"
#include <algorithm>

namespace mvk {
struct Window {
  std::mutex mutex;
  VkSurfaceKHR surface = VK_NULL_HANDLE;
  VkSwapchainKHR chain = VK_NULL_HANDLE;
  VkFormat format = VK_FORMAT_UNDEFINED;
  VkExtent2D extent{};
  int width = 0, height = 0, mode = 0;
  bool stale = true;
  bool lost = false;    // the surface is gone for good
  bool waited = false;  // the last frame found no free image in time
  std::vector<VkImage> images;
  std::vector<bool> seen;
  std::vector<VkSemaphore> rendered;  // one per image: it is free again when the image is acquired
  VkSemaphore acquired[4] = {};
  uint64_t acquiredAt[4] = {};        // the submission that waited for it
  int turn = 0;
  MVKTexture *scratch = nullptr;
};
static Window &window = *new Window;

static bool rebuild() {
  auto &w = window;
  VkSurfaceCapabilitiesKHR caps;
  VkResult got = vkGetPhysicalDeviceSurfaceCapabilitiesKHR(device.physical, w.surface, &caps);
  w.lost = got == VK_ERROR_SURFACE_LOST_KHR;
  if (!check(got, "vkGetPhysicalDeviceSurfaceCapabilitiesKHR")) return false;
  VkExtent2D size = caps.currentExtent;
  if (size.width == ~0u) size = {uint32_t(w.width), uint32_t(w.height)};
  size.width = std::clamp(size.width, caps.minImageExtent.width, std::max(caps.minImageExtent.width, caps.maxImageExtent.width));
  size.height = std::clamp(size.height, caps.minImageExtent.height, std::max(caps.minImageExtent.height, caps.maxImageExtent.height));
  if (!size.width || !size.height) return false;  // minimised
  mvk_wait_idle();
  uint32_t n = 0;
  vkGetPhysicalDeviceSurfaceFormatsKHR(device.physical, w.surface, &n, nullptr);
  std::vector<VkSurfaceFormatKHR> formats(n);
  vkGetPhysicalDeviceSurfaceFormatsKHR(device.physical, w.surface, &n, formats.data());
  w.format = VK_FORMAT_UNDEFINED;
  for (auto f : {VK_FORMAT_B8G8R8A8_UNORM, VK_FORMAT_B8G8R8A8_SRGB, VK_FORMAT_R8G8B8A8_UNORM, VK_FORMAT_R8G8B8A8_SRGB})
    for (auto &o : formats) if (!w.format && o.format == f && o.colorSpace == VK_COLOR_SPACE_SRGB_NONLINEAR_KHR) w.format = f;
  if (!w.format) { logLine("the window has no 8 bit format"); return false; }
  vkGetPhysicalDeviceSurfacePresentModesKHR(device.physical, w.surface, &n, nullptr);
  std::vector<VkPresentModeKHR> modes(n);
  vkGetPhysicalDeviceSurfacePresentModesKHR(device.physical, w.surface, &n, modes.data());
  VkPresentModeKHR mode = w.mode == 1 ? VK_PRESENT_MODE_MAILBOX_KHR : w.mode == 2 ? VK_PRESENT_MODE_IMMEDIATE_KHR : VK_PRESENT_MODE_FIFO_KHR;
  if (std::find(modes.begin(), modes.end(), mode) == modes.end()) mode = VK_PRESENT_MODE_FIFO_KHR;
  VkSwapchainCreateInfoKHR c{VK_STRUCTURE_TYPE_SWAPCHAIN_CREATE_INFO_KHR};
  c.surface = w.surface;
  c.minImageCount = std::max(caps.minImageCount, 3u);
  if (caps.maxImageCount) c.minImageCount = std::min(c.minImageCount, caps.maxImageCount);
  c.imageFormat = w.format;
  c.imageColorSpace = VK_COLOR_SPACE_SRGB_NONLINEAR_KHR;
  c.imageExtent = size;
  c.imageArrayLayers = 1;
  c.imageUsage = VK_IMAGE_USAGE_TRANSFER_DST_BIT;
  c.preTransform = caps.currentTransform;
  c.compositeAlpha = VK_COMPOSITE_ALPHA_OPAQUE_BIT_KHR;
  c.presentMode = mode;
  c.clipped = VK_TRUE;
  c.oldSwapchain = w.chain;
  VkSwapchainKHR fresh = VK_NULL_HANDLE;
  VkResult r;
  {
    std::lock_guard hold(device.submit);
    vkQueueWaitIdle(device.queue);
    r = vkCreateSwapchainKHR(device.handle, &c, nullptr, &fresh);
  }
  if (w.chain) vkDestroySwapchainKHR(device.handle, w.chain, nullptr);
  w.chain = fresh;
  for (auto s : w.rendered) vkDestroySemaphore(device.handle, s, nullptr);
  w.rendered.clear();
  w.images.clear();
  if (!check(r, "vkCreateSwapchainKHR")) return false;
  vkGetSwapchainImagesKHR(device.handle, w.chain, &n, nullptr);
  w.images.resize(n);
  vkGetSwapchainImagesKHR(device.handle, w.chain, &n, w.images.data());
  w.seen.assign(n, false);
  w.rendered.resize(n);
  VkSemaphoreCreateInfo s{VK_STRUCTURE_TYPE_SEMAPHORE_CREATE_INFO};
  for (auto &x : w.rendered) vkCreateSemaphore(device.handle, &s, nullptr, &x);
  for (auto &x : w.acquired) if (!x) vkCreateSemaphore(device.handle, &s, nullptr, &x);
  w.extent = size;
  w.stale = false;
  return true;
}
static void move(VkCommandBuffer cmd, VkImage image, VkImageLayout from, VkImageLayout to) {
  VkImageMemoryBarrier2 b{VK_STRUCTURE_TYPE_IMAGE_MEMORY_BARRIER_2};
  b.srcStageMask = b.dstStageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
  b.srcAccessMask = VK_ACCESS_2_MEMORY_WRITE_BIT;
  b.dstAccessMask = VK_ACCESS_2_MEMORY_READ_BIT | VK_ACCESS_2_MEMORY_WRITE_BIT;
  b.oldLayout = from;
  b.newLayout = to;
  b.srcQueueFamilyIndex = b.dstQueueFamilyIndex = VK_QUEUE_FAMILY_IGNORED;
  b.image = image;
  b.subresourceRange = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1};
  VkDependencyInfo d{VK_STRUCTURE_TYPE_DEPENDENCY_INFO};
  d.imageMemoryBarrierCount = 1;
  d.pImageMemoryBarriers = &b;
  vkCmdPipelineBarrier2(cmd, &d);
}
// The bytes of the picture go to the window unchanged: both hold values for an sRGB screen.
// A copy does that. Another size, channel order or a float format first needs a blit
// to a picture that has the window's channel order.
static MVKTexture *fit(Commands *c, MVKTexture *t) {
  auto &w = window;
  bool blue = w.format == VK_FORMAT_B8G8R8A8_UNORM || w.format == VK_FORMAT_B8G8R8A8_SRGB;
  auto f = t->fmt->vk;
  bool same = blue ? f == VK_FORMAT_B8G8R8A8_UNORM || f == VK_FORMAT_B8G8R8A8_SRGB : f == VK_FORMAT_R8G8B8A8_UNORM || f == VK_FORMAT_R8G8B8A8_SRGB;
  if (same && t->desc.width == int(w.extent.width) && t->desc.height == int(w.extent.height)) return t;
  bool coded = f == VK_FORMAT_B8G8R8A8_UNORM || f == VK_FORMAT_R8G8B8A8_UNORM || f == VK_FORMAT_A2B10G10R10_UNORM_PACK32 || f == VK_FORMAT_A2R10G10B10_UNORM_PACK32;
  int wanted = blue ? (coded ? 80 : 81) : (coded ? 70 : 71);
  auto *&s = w.scratch;
  if (s && (s->desc.format != wanted || s->desc.width != int(w.extent.width) || s->desc.height != int(w.extent.height))) { s->release(); s = nullptr; }
  if (!s) {
    MVKTextureDesc d{2, wanted, int(w.extent.width), int(w.extent.height), 1, 1, 1, 1, 1, 2, {2, 3, 4, 5}};
    s = mvk_texture_create(&d);
    if (!s) return nullptr;
  }
  c->keep(s);
  VkImageBlit b{};
  b.srcSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, uint32_t(t->baseLevel), uint32_t(t->baseSlice), 1};
  b.dstSubresource = {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1};
  b.srcOffsets[1] = {t->desc.width, t->desc.height, 1};
  b.dstOffsets[1] = {s->desc.width, s->desc.height, 1};
  vkCmdBlitImage(c->cmd, t->image, VK_IMAGE_LAYOUT_GENERAL, s->image, VK_IMAGE_LAYOUT_GENERAL, 1, &b, VK_FILTER_LINEAR);
  memoryBarrier(c->cmd);
  return s;
}
static bool present(MVKTexture *t) {
  auto &w = window;
  std::lock_guard hold(w.mutex);
  if (!w.surface || w.lost || !w.width || !w.height || device.lost || t->desc.samples > 1) return false;  // no size: minimised
  for (int attempt = 0; attempt < 2; attempt++) {
    if (w.stale && !rebuild()) return false;
    int turn = w.turn = (w.turn + 1) % 4;
    if (w.acquiredAt[turn]) waitFor(w.acquiredAt[turn]);
    uint32_t index = 0;
    // A window that is covered may be shown nothing, for as long as it is covered. Only the first such frame waits for long.
    VkResult r = vkAcquireNextImageKHR(device.handle, w.chain, w.waited ? 20'000'000ull : 1'000'000'000ull, w.acquired[turn], VK_NULL_HANDLE, &index);
    w.waited = r == VK_TIMEOUT || r == VK_NOT_READY;
    if (r == VK_ERROR_OUT_OF_DATE_KHR) { w.stale = true; continue; }
    if (w.waited) return false;
    if (r == VK_ERROR_SURFACE_LOST_KHR) w.lost = true;
    if (!check(r, "vkAcquireNextImageKHR")) { w.stale = true; return false; }
    if (r == VK_SUBOPTIMAL_KHR) w.stale = true;  // use this image, then start over
    Commands *c = obtain();
    c->keep(t);
    memoryBarrier(c->cmd);
    MVKTexture *from = fit(c, t);
    move(c->cmd, w.images[index], VK_IMAGE_LAYOUT_UNDEFINED, VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL);
    if (from) {
      VkImageCopy copy{{VK_IMAGE_ASPECT_COLOR_BIT, uint32_t(from->baseLevel), uint32_t(from->baseSlice), 1}, {}, {VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1}, {}, {w.extent.width, w.extent.height, 1}};
      vkCmdCopyImage(c->cmd, from->image, VK_IMAGE_LAYOUT_GENERAL, w.images[index], VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, 1, &copy);
    }
    move(c->cmd, w.images[index], VK_IMAGE_LAYOUT_TRANSFER_DST_OPTIMAL, VK_IMAGE_LAYOUT_PRESENT_SRC_KHR);
    VkSemaphoreSubmitInfo wait{VK_STRUCTURE_TYPE_SEMAPHORE_SUBMIT_INFO}, signal = wait;
    wait.semaphore = w.acquired[turn];
    signal.semaphore = w.rendered[index];
    wait.stageMask = signal.stageMask = VK_PIPELINE_STAGE_2_ALL_COMMANDS_BIT;
    w.acquiredAt[turn] = submit(c, nullptr, nullptr, &wait, &signal);
    VkPresentInfoKHR p{VK_STRUCTURE_TYPE_PRESENT_INFO_KHR};
    p.waitSemaphoreCount = 1;
    p.pWaitSemaphores = &w.rendered[index];
    p.swapchainCount = 1;
    p.pSwapchains = &w.chain;
    p.pImageIndices = &index;
    {
      std::lock_guard queue(device.submit);
      r = vkQueuePresentKHR(device.queue, &p);
    }
    if (r == VK_ERROR_OUT_OF_DATE_KHR || r == VK_SUBOPTIMAL_KHR) w.stale = true;
    else if (!check(r, "vkQueuePresentKHR")) { w.stale = true; w.lost = r == VK_ERROR_SURFACE_LOST_KHR; return false; }
    return r != VK_ERROR_OUT_OF_DATE_KHR;
  }
  return false;
}
static void detach() {
  auto &w = window;
  if (!w.surface) return;
  mvk_wait_idle();
  {
    std::lock_guard hold(device.submit);
    vkQueueWaitIdle(device.queue);
  }
  if (w.scratch) w.scratch->release();
  w.scratch = nullptr;
  if (w.chain) vkDestroySwapchainKHR(device.handle, w.chain, nullptr);
  w.chain = VK_NULL_HANDLE;
  for (auto s : w.rendered) vkDestroySemaphore(device.handle, s, nullptr);
  w.rendered.clear();
  for (auto &s : w.acquired) { if (s) vkDestroySemaphore(device.handle, s, nullptr); s = VK_NULL_HANDLE; }
  std::fill(std::begin(w.acquiredAt), std::end(w.acquiredAt), 0);
  vkDestroySurfaceKHR(device.instance, w.surface, nullptr);
  w.surface = VK_NULL_HANDLE;
  w.stale = true;
  w.lost = w.waited = false;
}
}  // namespace mvk

using namespace mvk;

int mvk_attach_surface(MVKMakeSurface make, void *context, int width, int height, char *reason, size_t capacity) {
  auto fail = [&](const std::string &why) { if (reason && capacity) snprintf(reason, capacity, "%s", why.c_str()); return 0; };
  if (auto why = openInstance(); !why.empty()) return fail(why);
  auto &w = window;
  std::lock_guard hold(w.mutex);
  detach();
  uint64_t made = 0;
  if (!vkDestroySurfaceKHR || !make(context, device.instance, &made) || !made) return fail("Vulkan cannot draw in this window.");
  auto surface = (VkSurfaceKHR)made;
  std::string why = openDevice(surface);
  VkBool32 can = VK_FALSE;
  if (why.empty() && (vkGetPhysicalDeviceSurfaceSupportKHR(device.physical, device.family, surface, &can) != VK_SUCCESS || !can))
    why = std::string(device.info.name) + " cannot draw in this window.";
  if (!why.empty()) { vkDestroySurfaceKHR(device.instance, surface, nullptr); return fail(why); }
  w.surface = surface;
  w.width = width;
  w.height = height;
  w.stale = true;
  return 1;
}
void mvk_detach_window(void) {
  std::lock_guard hold(window.mutex);
  detach();
}
void mvk_resize_window(int width, int height) {
  std::lock_guard hold(window.mutex);
  if (width == window.width && height == window.height) return;
  window.width = width;
  window.height = height;
  window.stale = true;
}
void mvk_set_present_mode(int mode) {
  std::lock_guard hold(window.mutex);
  if (mode != window.mode) { window.mode = mode; window.stale = true; }
}
int mvk_present(MVKTexture *t) { return present(t); }
