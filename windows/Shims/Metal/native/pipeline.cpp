// Shaders, samplers, layouts and pipelines.
#include "core.h"
#include <algorithm>

namespace mvk {
// MARK: Samplers. min, mag: 0 nearest, 1 linear. mip: 0 none, 1 nearest, 2 linear.
// address: MTLSamplerAddressMode. compare: MTLCompareFunction, or -1.

VkSampler sampler(const MVKSamplerDesc &d) {
  std::string key(reinterpret_cast<const char *>(&d), sizeof d);
  std::lock_guard hold(device.samplerLock);
  auto &s = device.samplers[key];
  if (s) return s;
  VkSamplerCreateInfo c{VK_STRUCTURE_TYPE_SAMPLER_CREATE_INFO};
  c.minFilter = d.min ? VK_FILTER_LINEAR : VK_FILTER_NEAREST;
  c.magFilter = d.mag ? VK_FILTER_LINEAR : VK_FILTER_NEAREST;
  c.mipmapMode = d.mip == 2 ? VK_SAMPLER_MIPMAP_MODE_LINEAR : VK_SAMPLER_MIPMAP_MODE_NEAREST;
  static const VkSamplerAddressMode modes[] = {VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE, VK_SAMPLER_ADDRESS_MODE_MIRROR_CLAMP_TO_EDGE, VK_SAMPLER_ADDRESS_MODE_REPEAT,
    VK_SAMPLER_ADDRESS_MODE_MIRRORED_REPEAT, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER, VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER};
  auto mode = [&](int i) { return i == 1 ? modes[0] : modes[std::clamp(i, 0, 5)]; };
  c.addressModeU = mode(d.addressS);
  c.addressModeV = mode(d.addressT);
  c.addressModeW = mode(d.addressR);
  c.borderColor = d.border == 1 ? VK_BORDER_COLOR_FLOAT_OPAQUE_BLACK : d.border == 2 ? VK_BORDER_COLOR_FLOAT_OPAQUE_WHITE : VK_BORDER_COLOR_FLOAT_TRANSPARENT_BLACK;
  c.minLod = d.lodMin;
  c.maxLod = d.mip ? std::max(d.lodMin, d.lodMax) : 0.25f;  // without a mip filter only the first level is read
  if (!d.mip) c.minLod = 0;
  if (d.compare >= 0) { c.compareEnable = VK_TRUE; c.compareOp = VkCompareOp(d.compare); }
  if (d.anisotropy > 1 && d.min && d.mag) { c.anisotropyEnable = VK_TRUE; c.maxAnisotropy = std::min(float(d.anisotropy), device.limits.maxSamplerAnisotropy); }
  if (!d.normalized) {
    c.unnormalizedCoordinates = VK_TRUE;
    c.magFilter = c.minFilter;
    c.mipmapMode = VK_SAMPLER_MIPMAP_MODE_NEAREST;
    c.minLod = c.maxLod = 0;
    c.anisotropyEnable = c.compareEnable = VK_FALSE;
    auto edge = c.addressModeU == VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_BORDER ? c.addressModeU : VK_SAMPLER_ADDRESS_MODE_CLAMP_TO_EDGE;
    c.addressModeU = c.addressModeV = c.addressModeW = edge;
  }
  check(vkCreateSampler(device.handle, &c, nullptr, &s), "vkCreateSampler");
  return s;
}

// MARK: Shaders

Shader::~Shader() {
  if (module) vkDestroyShaderModule(device.handle, module, nullptr);
  if (sampled) vkDestroyShaderModule(device.handle, sampled, nullptr);
}

static VkShaderModule compileModule(const std::vector<uint32_t> &code) {
  VkShaderModuleCreateInfo c{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO};
  c.codeSize = code.size() * 4;
  c.pCode = code.data();
  VkShaderModule m = VK_NULL_HANDLE;
  check(vkCreateShaderModule(device.handle, &c, nullptr, &m), "vkCreateShaderModule");
  return m;
}
// Metal chooses the threadgroup size at each dispatch. SPIR-V fixes it in the module, as the
// operands of an execution mode, and in a constant if the shader asks for it. Both are rewritten.
static std::vector<uint32_t> resized(const std::vector<uint32_t> &code, const uint32_t size[3]) {
  std::vector<uint32_t> out = code;
  uint32_t composite = 0, parts[3] = {};
  for (size_t i = 5; i < out.size();) {
    uint32_t op = out[i] & 0xffff, words = out[i] >> 16;
    if (!words) break;
    if (op == 16 && words == 6 && out[i + 2] == 17) std::copy(size, size + 3, &out[i + 3]);      // OpExecutionMode LocalSize
    if (op == 71 && words == 4 && out[i + 2] == 11 && out[i + 3] == 25) composite = out[i + 1];  // BuiltIn WorkgroupSize
    if (op == 44 && words == 6 && composite && out[i + 2] == composite) std::copy(&out[i + 3], &out[i + 6], parts);
    i += words;
  }
  if (!parts[0]) return out;
  // The parts may share one constant, which other code may use too. Add constants of our own.
  uint32_t type = 0, next = out[3];
  size_t at = 0;
  for (size_t i = 5; i < out.size(); i += out[i] >> 16) {
    uint32_t op = out[i] & 0xffff;
    if (op == 43 && out[i + 2] == parts[0]) type = out[i + 1];
    if (op == 44 && out[i + 2] == composite) { at = i; break; }
  }
  if (!type || !at) return out;
  std::vector<uint32_t> fresh;
  for (int k = 0; k < 3; k++) { fresh.insert(fresh.end(), {4u << 16 | 43u, type, next + k, size[k]}); out[at + 3 + k] = next + k; }
  out[3] = next + 3;
  out.insert(out.begin() + at, fresh.begin(), fresh.end());
  return out;
}

// MARK: Layouts

static Layout *layoutFor(const Shader *a, const Shader *b, std::string *reason) {
  std::map<uint32_t, VkDescriptorSetLayoutBinding> bindings;
  for (const Shader *s : {a, b}) {
    if (!s) continue;
    VkShaderStageFlags stage = s->stage == 0 ? VK_SHADER_STAGE_VERTEX_BIT : s->stage == 1 ? VK_SHADER_STAGE_FRAGMENT_BIT : VK_SHADER_STAGE_COMPUTE_BIT;
    for (auto &t : s->textures)
      bindings[t.binding] = {uint32_t(t.binding), t.storage ? VK_DESCRIPTOR_TYPE_STORAGE_IMAGE : VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 1, stage, nullptr};
    for (uint32_t m = s->fetch; m; m &= m - 1) {
      uint32_t at = 112 + __builtin_ctz(m);
      bindings[at] = {at, VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, 1, stage, nullptr};
    }
    // Not as immutable samplers: with push descriptors NVIDIA's driver reads those as zero unless they are pushed too.
    for (auto &p : s->samplers) bindings[p.binding] = {uint32_t(p.binding), VK_DESCRIPTOR_TYPE_SAMPLER, 1, stage, nullptr};
  }
  if (bindings.size() > device.maxPush) {
    std::string text = "uses " + std::to_string(bindings.size()) + " textures and samplers, the graphics card takes " + std::to_string(device.maxPush);
    logLine("%s %s", a->title.c_str(), text.c_str());
    if (reason) *reason = text;
    return nullptr;
  }
  std::string key;
  std::vector<VkDescriptorSetLayoutBinding> list;
  for (auto &[n, b] : bindings) {
    list.push_back(b);
    uint64_t part[2] = {n, uint64_t(b.descriptorType) << 32 | b.stageFlags};
    key.append(reinterpret_cast<char *>(part), sizeof part);
  }
  std::lock_guard hold(device.layoutLock);
  auto &found = device.layouts[key];
  if (found) return found.get();
  VkDescriptorSetLayoutCreateInfo c{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO};
  c.flags = VK_DESCRIPTOR_SET_LAYOUT_CREATE_PUSH_DESCRIPTOR_BIT_KHR;
  c.bindingCount = uint32_t(list.size());
  c.pBindings = list.data();
  VkDescriptorSetLayout set;
  if (!check(vkCreateDescriptorSetLayout(device.handle, &c, nullptr, &set), "vkCreateDescriptorSetLayout")) return nullptr;
  VkPushConstantRange range{VK_SHADER_STAGE_ALL, 0, 16};
  VkPipelineLayoutCreateInfo p{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO};
  p.setLayoutCount = 1;
  p.pSetLayouts = &set;
  p.pushConstantRangeCount = 1;
  p.pPushConstantRanges = &range;
  auto l = std::make_unique<Layout>();
  if (!check(vkCreatePipelineLayout(device.handle, &p, nullptr, &l->handle), "vkCreatePipelineLayout")) return nullptr;
  found = std::move(l);
  return found.get();
}

// MARK: Pipelines

Pipeline::~Pipeline() {
  for (auto &v : variants) vkDestroyPipeline(device.handle, v.handle, nullptr);
  if (vertex) vertex->release();
  if (fragment) fragment->release();
}
static VkPipelineShaderStageCreateInfo stageInfo(const Shader *s, VkSpecializationInfo &constants, VkShaderModule module) {
  constants = {uint32_t(s->entries.size()), s->entries.data(), s->data.size(), s->data.data()};
  VkPipelineShaderStageCreateInfo c{VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO};
  c.stage = s->stage == 0 ? VK_SHADER_STAGE_VERTEX_BIT : s->stage == 1 ? VK_SHADER_STAGE_FRAGMENT_BIT : VK_SHADER_STAGE_COMPUTE_BIT;
  c.module = module;
  c.pName = "main";
  c.pSpecializationInfo = s->entries.empty() ? nullptr : &constants;
  return c;
}
static VkPrimitiveTopology topologies[] = {VK_PRIMITIVE_TOPOLOGY_POINT_LIST, VK_PRIMITIVE_TOPOLOGY_LINE_LIST, VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST};

VkPipeline Pipeline::render(const Targets &t, int topology, int lines, int clamp, std::string *reason) {
  if (device.looseTopology) topology = 2;
  std::lock_guard hold(mutex);
  for (auto &v : variants) if (v.topology == topology && v.lines == lines && v.clamp == clamp && v.targets == t) return v.handle;
  VkSpecializationInfo constants[2];
  VkPipelineShaderStageCreateInfo stages[2];
  uint32_t count = 0;
  stages[count] = stageInfo(vertex, constants[0], vertex->module); count++;
  if (fragment) { stages[count] = stageInfo(fragment, constants[1], t.samples > 1 && fragment->sampled ? fragment->sampled : fragment->module); count++; }
  VkPipelineVertexInputStateCreateInfo input{VK_STRUCTURE_TYPE_PIPELINE_VERTEX_INPUT_STATE_CREATE_INFO};
  VkPipelineInputAssemblyStateCreateInfo assembly{VK_STRUCTURE_TYPE_PIPELINE_INPUT_ASSEMBLY_STATE_CREATE_INFO};
  assembly.topology = topologies[topology];
  VkPipelineViewportStateCreateInfo viewport{VK_STRUCTURE_TYPE_PIPELINE_VIEWPORT_STATE_CREATE_INFO};
  viewport.viewportCount = viewport.scissorCount = 1;
  VkPipelineRasterizationStateCreateInfo raster{VK_STRUCTURE_TYPE_PIPELINE_RASTERIZATION_STATE_CREATE_INFO};
  raster.depthClampEnable = clamp;
  raster.rasterizerDiscardEnable = !desc.rasterization;
  raster.polygonMode = lines ? VK_POLYGON_MODE_LINE : VK_POLYGON_MODE_FILL;
  raster.lineWidth = 1;
  VkPipelineMultisampleStateCreateInfo samples{VK_STRUCTURE_TYPE_PIPELINE_MULTISAMPLE_STATE_CREATE_INFO};
  samples.rasterizationSamples = VkSampleCountFlagBits(t.samples);
  samples.alphaToCoverageEnable = desc.alphaToCoverage;
  samples.alphaToOneEnable = desc.alphaToOne;
  VkPipelineDepthStencilStateCreateInfo depth{VK_STRUCTURE_TYPE_PIPELINE_DEPTH_STENCIL_STATE_CREATE_INFO};
  static const VkBlendFactor factors[] = {VK_BLEND_FACTOR_ZERO, VK_BLEND_FACTOR_ONE, VK_BLEND_FACTOR_SRC_COLOR, VK_BLEND_FACTOR_ONE_MINUS_SRC_COLOR,
    VK_BLEND_FACTOR_SRC_ALPHA, VK_BLEND_FACTOR_ONE_MINUS_SRC_ALPHA, VK_BLEND_FACTOR_DST_COLOR, VK_BLEND_FACTOR_ONE_MINUS_DST_COLOR, VK_BLEND_FACTOR_DST_ALPHA,
    VK_BLEND_FACTOR_ONE_MINUS_DST_ALPHA, VK_BLEND_FACTOR_SRC_ALPHA_SATURATE, VK_BLEND_FACTOR_CONSTANT_COLOR, VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_COLOR,
    VK_BLEND_FACTOR_CONSTANT_ALPHA, VK_BLEND_FACTOR_ONE_MINUS_CONSTANT_ALPHA, VK_BLEND_FACTOR_SRC1_COLOR, VK_BLEND_FACTOR_ONE_MINUS_SRC1_COLOR,
    VK_BLEND_FACTOR_SRC1_ALPHA, VK_BLEND_FACTOR_ONE_MINUS_SRC1_ALPHA};
  VkPipelineColorBlendAttachmentState blends[8] = {};
  for (int i = 0; i < 8; i++) {
    auto &c = desc.colors[i];
    auto &b = blends[i];
    b.blendEnable = c.blend;
    b.srcColorBlendFactor = factors[c.srcRGB % 19];
    b.dstColorBlendFactor = factors[c.dstRGB % 19];
    b.colorBlendOp = VkBlendOp(c.rgbOp);
    b.srcAlphaBlendFactor = factors[c.srcAlpha % 19];
    b.dstAlphaBlendFactor = factors[c.dstAlpha % 19];
    b.alphaBlendOp = VkBlendOp(c.alphaOp);
    // Metal: red 8, green 4, blue 2, alpha 1
    b.colorWriteMask = (c.writeMask & 8 ? 1 : 0) | (c.writeMask & 4 ? 2 : 0) | (c.writeMask & 2 ? 4 : 0) | (c.writeMask & 1 ? 8 : 0);
  }
  VkPipelineColorBlendStateCreateInfo blend{VK_STRUCTURE_TYPE_PIPELINE_COLOR_BLEND_STATE_CREATE_INFO};
  blend.attachmentCount = t.count;
  blend.pAttachments = blends;
  static const VkDynamicState states[] = {VK_DYNAMIC_STATE_VIEWPORT, VK_DYNAMIC_STATE_SCISSOR, VK_DYNAMIC_STATE_CULL_MODE, VK_DYNAMIC_STATE_FRONT_FACE,
    VK_DYNAMIC_STATE_PRIMITIVE_TOPOLOGY, VK_DYNAMIC_STATE_PRIMITIVE_RESTART_ENABLE, VK_DYNAMIC_STATE_DEPTH_TEST_ENABLE, VK_DYNAMIC_STATE_DEPTH_WRITE_ENABLE,
    VK_DYNAMIC_STATE_DEPTH_COMPARE_OP, VK_DYNAMIC_STATE_DEPTH_BIAS_ENABLE, VK_DYNAMIC_STATE_DEPTH_BIAS, VK_DYNAMIC_STATE_BLEND_CONSTANTS,
    VK_DYNAMIC_STATE_STENCIL_TEST_ENABLE, VK_DYNAMIC_STATE_STENCIL_OP, VK_DYNAMIC_STATE_STENCIL_REFERENCE, VK_DYNAMIC_STATE_STENCIL_COMPARE_MASK,
    VK_DYNAMIC_STATE_STENCIL_WRITE_MASK};
  VkPipelineDynamicStateCreateInfo dynamic{VK_STRUCTURE_TYPE_PIPELINE_DYNAMIC_STATE_CREATE_INFO};
  dynamic.dynamicStateCount = uint32_t(std::size(states));
  dynamic.pDynamicStates = states;
  VkPipelineRenderingCreateInfo formats{VK_STRUCTURE_TYPE_PIPELINE_RENDERING_CREATE_INFO};
  formats.colorAttachmentCount = t.count;
  formats.pColorAttachmentFormats = t.colors;
  formats.depthAttachmentFormat = t.depth;
  formats.stencilAttachmentFormat = t.stencil;
  VkGraphicsPipelineCreateInfo c{VK_STRUCTURE_TYPE_GRAPHICS_PIPELINE_CREATE_INFO, &formats};
  c.stageCount = count;
  c.pStages = stages;
  c.pVertexInputState = &input;
  c.pInputAssemblyState = &assembly;
  c.pViewportState = &viewport;
  c.pRasterizationState = &raster;
  c.pMultisampleState = &samples;
  c.pDepthStencilState = &depth;
  c.pColorBlendState = &blend;
  c.pDynamicState = &dynamic;
  c.layout = layout->handle;
  VkPipeline p = VK_NULL_HANDLE;
  VkResult r = vkCreateGraphicsPipelines(device.handle, device.cache, 1, &c, nullptr, &p);
  if (r != VK_SUCCESS) {
    logLine("pipeline %s: vkCreateGraphicsPipelines failed with %d", title.c_str(), r);
    if (reason) *reason = "The driver refused the pipeline (" + std::to_string(r) + ")";
    p = VK_NULL_HANDLE;
  }
  nameObject(VK_OBJECT_TYPE_PIPELINE, (uint64_t)p, title.c_str());
  device.cacheChanged++;
  variants.push_back({t, topology, lines, clamp, {}, p});
  return p;
}

VkPipeline Pipeline::kernel(const uint32_t local[3], std::string *reason) {
  std::lock_guard hold(mutex);
  for (auto &v : variants) if (!memcmp(v.local, local, sizeof v.local)) return v.handle;
  bool constant = vertex->groupConstants[0], same = constant || !memcmp(vertex->local, local, sizeof vertex->local);
  VkShaderModule module = same ? vertex->module : compileModule(resized(vertex->code, local));
  VkSpecializationInfo constants;
  VkComputePipelineCreateInfo c{VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO};
  c.stage = stageInfo(vertex, constants, module);
  auto entries = vertex->entries;
  auto data = vertex->data;
  if (constant) {
    for (int i = 0; i < 3; i++) {
      entries.push_back({vertex->groupConstants[i], uint32_t(data.size()), 4});
      auto *p = reinterpret_cast<const uint8_t *>(&local[i]);
      data.insert(data.end(), p, p + 4);
    }
    constants = {uint32_t(entries.size()), entries.data(), data.size(), data.data()};
    c.stage.pSpecializationInfo = &constants;
  }
  c.layout = layout->handle;
  // Metal code may count on SIMD groups of 32.
  VkPipelineShaderStageRequiredSubgroupSizeCreateInfo group{VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_REQUIRED_SUBGROUP_SIZE_CREATE_INFO, nullptr, 32};
  if (device.subgroupControl) c.stage.pNext = &group;
  VkPipeline p = VK_NULL_HANDLE;
  VkResult r = module ? vkCreateComputePipelines(device.handle, device.cache, 1, &c, nullptr, &p) : VK_ERROR_UNKNOWN;
  if (r != VK_SUCCESS) {
    logLine("kernel %s: vkCreateComputePipelines failed with %d", title.c_str(), r);
    if (reason) *reason = "The driver refused the kernel (" + std::to_string(r) + ")";
    p = VK_NULL_HANDLE;
  }
  if (!same && module) vkDestroyShaderModule(device.handle, module, nullptr);
  nameObject(VK_OBJECT_TYPE_PIPELINE, (uint64_t)p, title.c_str());
  device.cacheChanged++;
  Variant v{};
  std::copy(local, local + 3, v.local);
  v.handle = p;
  variants.push_back(v);
  return p;
}
}  // namespace mvk

using namespace mvk;

MVKSampler *mvk_sampler_create(const MVKSamplerDesc *d) {
  VkSampler h = sampler(*d);
  if (!h) return nullptr;
  auto *s = new MVKSampler;
  s->handle = h;
  return s;
}
MVKDepthState *mvk_depth_state_create(const MVKDepthDesc *d) {
  auto *s = new MVKDepthState;
  s->desc = *d;
  return s;
}
MVKShader *mvk_shader_create(const MVKShaderDesc *d) {
  auto *s = new MVKShader;
  s->stage = d->stage;
  s->title = d->name ? d->name : "";
  s->code.assign(d->code, d->code + d->codeBytes / 4);
  s->buffers = d->bufferMask;
  s->writes = d->writeMask & d->bufferMask;
  s->tables = d->bufferMask ? 32 - __builtin_clz(d->bufferMask) : 0;
  s->textures.assign(d->textures, d->textures + d->textureCount);
  s->samplers.assign(d->samplers, d->samplers + d->samplerCount);
  for (auto &p : s->samplers) s->fixed.push_back(p.index < 0 ? sampler(p.state) : VK_NULL_HANDLE);
  for (int i = 0; i < d->constantCount; i++) {
    auto &c = d->constants[i];
    s->entries.push_back({c.id, uint32_t(s->data.size()), c.size});
    s->data.insert(s->data.end(), c.data, c.data + 16);
  }
  for (int i = 0; i < 3; i++) { s->local[i] = std::max(1, d->threadgroup[i]); s->groupConstants[i] = d->groupConstants[i]; }
  s->fetch = d->fetchMask & 0xff;
  if (d->sampledCode) s->sampled = compileModule({d->sampledCode, d->sampledCode + d->sampledBytes / 4});
  s->module = s->code.size() > 5 && s->code[0] == 0x07230203 ? compileModule(s->code) : VK_NULL_HANDLE;
  if (!s->module) { logLine("%s is not a shader", s->title.c_str()); s->release(); return nullptr; }
  return s;
}
static void explain(char *to, size_t capacity, const std::string &text) { if (to && capacity) snprintf(to, capacity, "%s", text.c_str()); }

MVKPipeline *mvk_render_pipeline_create(const MVKRenderPipelineDesc *d, char *reason, size_t capacity) {
  std::string text;
  auto *p = new MVKPipeline;
  p->desc = *d;
  p->title = d->vertex->title + (d->fragment ? " + " + d->fragment->title : "");
  if (d->label && *d->label) p->title = std::string(d->label) + ": " + p->title;
  p->vertex = d->vertex; d->vertex->retain();
  p->fragment = d->fragment; if (d->fragment) d->fragment->retain();
  p->layout = layoutFor(p->vertex, p->fragment, &text);
  auto &t = p->targets;
  for (int i = 0; i < 8; i++) {
    const Format *f = d->colors[i].format ? format(d->colors[i].format) : nullptr;
    if (f) { t.colors[i] = f->vk; t.count = i + 1; }
  }
  const Format *z = d->depthFormat ? format(d->depthFormat) : nullptr, *s = d->stencilFormat ? format(d->stencilFormat) : nullptr;
  if (z) t.depth = z->vk;
  if (s) t.stencil = s->vk;
  t.samples = std::max(1, d->samples);
  if (!p->layout || !p->render(t, 2, 0, 0, &text)) { explain(reason, capacity, text); p->release(); return nullptr; }
  return p;
}
MVKPipeline *mvk_compute_pipeline_create(MVKShader *kernel, char *reason, size_t capacity) {
  std::string text;
  auto *p = new MVKPipeline;
  p->compute = true;
  p->title = kernel->title;
  p->vertex = kernel; kernel->retain();
  p->layout = layoutFor(kernel, nullptr, &text);
  if (!p->layout || !p->kernel(kernel->local, &text)) { explain(reason, capacity, text); p->release(); return nullptr; }
  return p;
}
