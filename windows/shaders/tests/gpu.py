"""Headless Vulkan: runs compute shaders and small offscreen draws that follow the port's GPU contract.

SD_GPU chooses a GPU by part of its name. Without it, the first discrete one is used, or else the first."""
import os, struct
import vulkan as vk

BUFFER_ADDRESS, MEMORY_ADDRESS = 0x20000, 2      # VK_BUFFER_USAGE_ and VK_MEMORY_ALLOCATE_ DEVICE_ADDRESS bits, missing in the package


def use_layers(folder):
    """Takes the validation layer from an SDK folder that holds it, as on Windows. Otherwise the loader looks in the system's places."""
    if (folder / "VkLayer_khronos_validation.json").is_file(): os.environ["VK_LAYER_PATH"] = str(folder)


def choose(instance):
    found = [(d, vk.vkGetPhysicalDeviceProperties(d)) for d in vk.vkEnumeratePhysicalDevices(instance)]
    if wanted := os.environ.get("SD_GPU"):
        names = ", ".join(p.deviceName for _, p in found)
        found = [(d, p) for d, p in found if wanted.lower() in p.deviceName.lower()]
        if not found: raise SystemExit(f"SD_GPU: no GPU is called {wanted!r}. Found: {names}")
    return next((d for d, p in found if p.deviceType == vk.VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU), found[0][0])


class Gpu:
    def __init__(self, validate=False):
        app = vk.VkApplicationInfo(pApplicationName="shader-tests", apiVersion=vk.VK_MAKE_VERSION(1, 3, 0))
        layers = ["VK_LAYER_KHRONOS_validation"] if validate else []
        self.messages = []          # validation errors and warnings
        self._keep = []             # keep python-vulkan CFFI wrappers and buffers alive across pipeline creation
        report = ["VK_EXT_debug_utils"] if validate else []
        self.instance = vk.vkCreateInstance(vk.VkInstanceCreateInfo(pApplicationInfo=app, ppEnabledLayerNames=layers, ppEnabledExtensionNames=report), None)
        if validate:
            self.heard = lambda severity, kind, data, user: self.messages.append(vk.ffi.string(data.pMessage).decode() if not isinstance(data.pMessage, str) else data.pMessage) or 0
            info = vk.VkDebugUtilsMessengerCreateInfoEXT(messageSeverity=vk.VK_DEBUG_UTILS_MESSAGE_SEVERITY_ERROR_BIT_EXT | vk.VK_DEBUG_UTILS_MESSAGE_SEVERITY_WARNING_BIT_EXT,
                                                         messageType=vk.VK_DEBUG_UTILS_MESSAGE_TYPE_VALIDATION_BIT_EXT, pfnUserCallback=self.heard)
            self.messenger = vk.vkGetInstanceProcAddr(self.instance, "vkCreateDebugUtilsMessengerEXT")(self.instance, info, None)
        self.physical = choose(self.instance)
        self.name = vk.vkGetPhysicalDeviceProperties(self.physical).deviceName
        families = vk.vkGetPhysicalDeviceQueueFamilyProperties(self.physical)
        family = next(i for i, f in enumerate(families) if f.queueFlags & vk.VK_QUEUE_GRAPHICS_BIT and f.queueFlags & vk.VK_QUEUE_COMPUTE_BIT)
        f13 = vk.VkPhysicalDeviceVulkan13Features(dynamicRendering=True, synchronization2=True, maintenance4=True, shaderDemoteToHelperInvocation=True)
        f12 = vk.VkPhysicalDeviceVulkan12Features(pNext=f13, bufferDeviceAddress=True, scalarBlockLayout=True, shaderFloat16=True, shaderInt8=True, storageBuffer8BitAccess=True)
        f11 = vk.VkPhysicalDeviceVulkan11Features(pNext=f12, storageBuffer16BitAccess=True)
        core = vk.VkPhysicalDeviceFeatures(shaderInt64=True, shaderInt16=True, fragmentStoresAndAtomics=True, shaderStorageImageWriteWithoutFormat=True, samplerAnisotropy=True, dualSrcBlend=True, sampleRateShading=True)
        queue = vk.VkDeviceQueueCreateInfo(queueFamilyIndex=family, pQueuePriorities=[1.0])
        self.device = vk.vkCreateDevice(self.physical, vk.VkDeviceCreateInfo(pNext=vk.VkPhysicalDeviceFeatures2(pNext=f11, features=core), pQueueCreateInfos=[queue]), None)
        self.queue = vk.vkGetDeviceQueue(self.device, family, 0)
        self.pool = vk.vkCreateCommandPool(self.device, vk.VkCommandPoolCreateInfo(queueFamilyIndex=family), None)
        self.memory = vk.vkGetPhysicalDeviceMemoryProperties(self.physical)

    def allocate(self, need, flags, address=False):
        for i in range(self.memory.memoryTypeCount):
            if need.memoryTypeBits >> i & 1 and self.memory.memoryTypes[i].propertyFlags & flags == flags:
                extra = vk.VkMemoryAllocateFlagsInfo(flags=MEMORY_ADDRESS, deviceMask=0) if address else None
                return vk.vkAllocateMemory(self.device, vk.VkMemoryAllocateInfo(pNext=extra, allocationSize=need.size, memoryTypeIndex=i), None)
        raise RuntimeError("no suitable memory type")

    def buffer(self, data):
        """(buffer, memory, device address, size) filled with bytes."""
        usage = vk.VK_BUFFER_USAGE_STORAGE_BUFFER_BIT | BUFFER_ADDRESS | vk.VK_BUFFER_USAGE_TRANSFER_SRC_BIT | vk.VK_BUFFER_USAGE_TRANSFER_DST_BIT
        b = vk.vkCreateBuffer(self.device, vk.VkBufferCreateInfo(size=len(data), usage=usage, sharingMode=vk.VK_SHARING_MODE_EXCLUSIVE), None)
        m = self.allocate(vk.vkGetBufferMemoryRequirements(self.device, b), vk.VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | vk.VK_MEMORY_PROPERTY_HOST_COHERENT_BIT, True)
        vk.vkBindBufferMemory(self.device, b, m, 0)
        p = vk.vkMapMemory(self.device, m, 0, len(data), 0)
        p[:len(data)] = data
        vk.vkUnmapMemory(self.device, m)
        # the package's wrapper drops the returned address, so call the loader itself
        info = vk.ffi.new("VkBufferDeviceAddressInfo *", {"sType": vk.VK_STRUCTURE_TYPE_BUFFER_DEVICE_ADDRESS_INFO, "buffer": b})
        return b, m, vk.lib.vkGetBufferDeviceAddress(self.device, info), len(data)

    def read(self, buffer):
        p = vk.vkMapMemory(self.device, buffer[1], 0, buffer[3], 0)
        data = bytes(p[:buffer[3]])
        vk.vkUnmapMemory(self.device, buffer[1])
        return data

    def stage(self, path, bit, constants=None):
        code = path.read_bytes()
        module = vk.vkCreateShaderModule(self.device, vk.VkShaderModuleCreateInfo(codeSize=len(code), pCode=code), None)
        info = None
        if constants:
            entries = [vk.VkSpecializationMapEntry(constantID=k, offset=4 * i, size=4) for i, k in enumerate(constants)]
            raw = bytearray(struct.pack(f"{len(constants)}I", *(int(v) & 0xffffffff for v in constants.values())))
            data = vk.ffi.from_buffer(raw)
            info = vk.VkSpecializationInfo(pMapEntries=entries, dataSize=4 * len(constants), pData=data)
            self._keep.append((entries, raw, data, info))
        s = vk.VkPipelineShaderStageCreateInfo(stage=bit, module=module, pName="main", pSpecializationInfo=info)
        self._keep.append(s)
        return s

    def layout(self):
        every = vk.VK_SHADER_STAGE_ALL
        return vk.vkCreatePipelineLayout(self.device, vk.VkPipelineLayoutCreateInfo(pPushConstantRanges=[vk.VkPushConstantRange(stageFlags=every, offset=0, size=16)]), None)

    def submit(self, record):
        cmd = vk.vkAllocateCommandBuffers(self.device, vk.VkCommandBufferAllocateInfo(commandPool=self.pool, level=vk.VK_COMMAND_BUFFER_LEVEL_PRIMARY, commandBufferCount=1))[0]
        vk.vkBeginCommandBuffer(cmd, vk.VkCommandBufferBeginInfo(flags=vk.VK_COMMAND_BUFFER_USAGE_ONE_TIME_SUBMIT_BIT))
        record(cmd)
        vk.vkEndCommandBuffer(cmd)
        vk.vkQueueSubmit(self.queue, 1, [vk.VkSubmitInfo(pCommandBuffers=[cmd])], vk.VK_NULL_HANDLE)
        vk.vkQueueWaitIdle(self.queue)

    def push(self, cmd, layout, a, b):
        vk.vkCmdPushConstants(cmd, layout, vk.VK_SHADER_STAGE_ALL, 0, 16, vk.ffi.from_buffer(bytearray(struct.pack("QQ", a, b))))

    def table(self, buffers):
        slots = [0] * 31
        for n, b in buffers.items(): slots[n] = b[2]
        return self.buffer(struct.pack("31Q", *slots))

    def compute(self, path, buffers, grid, group, constants=None):
        """Runs a kernel like dispatchThreads; buffers is {index: bytes}. Returns {index: bytes} afterwards."""
        made = {n: self.buffer(d) for n, d in buffers.items()}
        table, layout = self.table(made), self.layout()
        stage = self.stage(path, vk.VK_SHADER_STAGE_COMPUTE_BIT, {2000: group[0], 2001: group[1], 2002: group[2], **(constants or {})})
        pipe = vk.vkCreateComputePipelines(self.device, vk.VK_NULL_HANDLE, 1, [vk.VkComputePipelineCreateInfo(stage=stage, layout=layout)], None)[0]
        def record(cmd):
            vk.vkCmdBindPipeline(cmd, vk.VK_PIPELINE_BIND_POINT_COMPUTE, pipe)
            self.push(cmd, layout, table[2], grid[0] | grid[1] << 21 | grid[2] << 42)
            vk.vkCmdDispatch(cmd, *((g + n - 1) // n for g, n in zip(grid, group)))
            vk.vkCmdPipelineBarrier(cmd, vk.VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, vk.VK_PIPELINE_STAGE_HOST_BIT, 0, 1,
                                    [vk.VkMemoryBarrier(srcAccessMask=vk.VK_ACCESS_SHADER_WRITE_BIT, dstAccessMask=vk.VK_ACCESS_HOST_READ_BIT)], 0, None, 0, None)
        self.submit(record)
        return {n: self.read(b) for n, b in made.items()}

    def draw(self, vs, fs, vertices, size, vertex_buffers, cull=None, winding=None, targets=1):
        """Draws into RGBA32F targets with the runtime's negative-height viewport; returns the pixels of each target as bytes."""
        W = H = size
        fmt = vk.VK_FORMAT_R32G32B32A32_SFLOAT
        images, views = [], []
        for _ in range(targets):
            image = vk.vkCreateImage(self.device, vk.VkImageCreateInfo(imageType=vk.VK_IMAGE_TYPE_2D, format=fmt, extent=vk.VkExtent3D(W, H, 1), mipLevels=1, arrayLayers=1,
                                     samples=vk.VK_SAMPLE_COUNT_1_BIT, tiling=vk.VK_IMAGE_TILING_OPTIMAL, usage=vk.VK_IMAGE_USAGE_COLOR_ATTACHMENT_BIT | vk.VK_IMAGE_USAGE_TRANSFER_SRC_BIT,
                                     sharingMode=vk.VK_SHARING_MODE_EXCLUSIVE, initialLayout=vk.VK_IMAGE_LAYOUT_UNDEFINED), None)
            vk.vkBindImageMemory(self.device, image, self.allocate(vk.vkGetImageMemoryRequirements(self.device, image), vk.VK_MEMORY_PROPERTY_DEVICE_LOCAL_BIT), 0)
            images.append(image)
            views.append(vk.vkCreateImageView(self.device, vk.VkImageViewCreateInfo(image=image, viewType=vk.VK_IMAGE_VIEW_TYPE_2D, format=fmt, components=vk.VkComponentMapping(),
                                     subresourceRange=vk.VkImageSubresourceRange(vk.VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1)), None))
        made = {n: self.buffer(d) for n, d in vertex_buffers.items()}
        table, layout = self.table(made), self.layout()
        viewport = vk.VkViewport(0, H, W, -H, 0, 1)
        rendering = vk.VkPipelineRenderingCreateInfo(viewMask=0, colorAttachmentCount=targets, pColorAttachmentFormats=[fmt] * targets)
        stages = [self.stage(vs, vk.VK_SHADER_STAGE_VERTEX_BIT), self.stage(fs, vk.VK_SHADER_STAGE_FRAGMENT_BIT)]
        info = vk.VkGraphicsPipelineCreateInfo(
            pNext=rendering,
            pStages=stages,
            pVertexInputState=vk.VkPipelineVertexInputStateCreateInfo(),
            pInputAssemblyState=vk.VkPipelineInputAssemblyStateCreateInfo(topology=vk.VK_PRIMITIVE_TOPOLOGY_TRIANGLE_LIST, primitiveRestartEnable=False),
            pViewportState=vk.VkPipelineViewportStateCreateInfo(pViewports=[viewport], pScissors=[vk.VkRect2D(vk.VkOffset2D(0, 0), vk.VkExtent2D(W, H))]),
            pRasterizationState=vk.VkPipelineRasterizationStateCreateInfo(polygonMode=vk.VK_POLYGON_MODE_FILL, cullMode=cull or vk.VK_CULL_MODE_NONE,
                frontFace=vk.VK_FRONT_FACE_CLOCKWISE if winding is None else winding, lineWidth=1.0),
            pMultisampleState=vk.VkPipelineMultisampleStateCreateInfo(rasterizationSamples=vk.VK_SAMPLE_COUNT_1_BIT),
            pColorBlendState=vk.VkPipelineColorBlendStateCreateInfo(pAttachments=[vk.VkPipelineColorBlendAttachmentState(blendEnable=False, colorWriteMask=15)] * targets, blendConstants=[0.0] * 4),
            layout=layout, renderPass=vk.VK_NULL_HANDLE)
        pipe = vk.vkCreateGraphicsPipelines(self.device, vk.VK_NULL_HANDLE, 1, [info], None)[0]
        outs = [self.buffer(bytes(W * H * 16)) for _ in range(targets)]
        whole = vk.VkImageSubresourceRange(vk.VK_IMAGE_ASPECT_COLOR_BIT, 0, 1, 0, 1)
        def barrier(cmd, a, b, sa, da, src, dst):
            vk.vkCmdPipelineBarrier(cmd, src, dst, 0, 0, None, 0, None, targets, [vk.VkImageMemoryBarrier(srcAccessMask=sa, dstAccessMask=da, oldLayout=a, newLayout=b,
                srcQueueFamilyIndex=vk.VK_QUEUE_FAMILY_IGNORED, dstQueueFamilyIndex=vk.VK_QUEUE_FAMILY_IGNORED, image=i, subresourceRange=whole) for i in images])
        def record(cmd):
            color, source = vk.VK_IMAGE_LAYOUT_COLOR_ATTACHMENT_OPTIMAL, vk.VK_IMAGE_LAYOUT_TRANSFER_SRC_OPTIMAL
            barrier(cmd, vk.VK_IMAGE_LAYOUT_UNDEFINED, color, 0, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, vk.VK_PIPELINE_STAGE_TOP_OF_PIPE_BIT, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT)
            clear = vk.VkClearValue(color=vk.VkClearColorValue(float32=[-1.0] * 4))
            attachments = [vk.VkRenderingAttachmentInfo(imageView=v, imageLayout=color, loadOp=vk.VK_ATTACHMENT_LOAD_OP_CLEAR, storeOp=vk.VK_ATTACHMENT_STORE_OP_STORE, clearValue=clear) for v in views]
            vk.vkCmdBeginRendering(cmd, vk.VkRenderingInfo(renderArea=vk.VkRect2D(vk.VkOffset2D(0, 0), vk.VkExtent2D(W, H)), layerCount=1, viewMask=0, pColorAttachments=attachments))
            vk.vkCmdBindPipeline(cmd, vk.VK_PIPELINE_BIND_POINT_GRAPHICS, pipe)
            self.push(cmd, layout, table[2], table[2])
            vk.vkCmdDraw(cmd, vertices, 1, 0, 0)
            vk.vkCmdEndRendering(cmd)
            barrier(cmd, color, source, vk.VK_ACCESS_COLOR_ATTACHMENT_WRITE_BIT, vk.VK_ACCESS_TRANSFER_READ_BIT, vk.VK_PIPELINE_STAGE_COLOR_ATTACHMENT_OUTPUT_BIT, vk.VK_PIPELINE_STAGE_TRANSFER_BIT)
            for i, b in zip(images, outs):
                vk.vkCmdCopyImageToBuffer(cmd, i, source, b[0], 1, [vk.VkBufferImageCopy(imageSubresource=vk.VkImageSubresourceLayers(vk.VK_IMAGE_ASPECT_COLOR_BIT, 0, 0, 1), imageExtent=vk.VkExtent3D(W, H, 1))])
        self.submit(record)
        return [self.read(b) for b in outs]
