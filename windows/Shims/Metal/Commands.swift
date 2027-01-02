import MetalVK

final class VulkanQueue: MTLCommandQueue, @unchecked Sendable {
  var label: String?
  var device: MTLDevice { VulkanDevice.shared! }
  func makeCommandBuffer() -> MTLCommandBuffer? { VulkanCommands(self) }
  func makeCommandBuffer(descriptor: MTLCommandBufferDescriptor) -> MTLCommandBuffer? { VulkanCommands(self) }
  func makeCommandBufferWithUnretainedReferences() -> MTLCommandBuffer? { VulkanCommands(self) }
}

final class VulkanCommands: MTLCommandBuffer, @unchecked Sendable {
  let handle: OpaquePointer, queue: VulkanQueue
  var label: String?
  private let lock = NSCondition()
  private var state = MTLCommandBufferStatus.notEnqueued, failure: NSError?
  private var start = 0.0, end = 0.0, kernelStart = 0.0, kernelEnd = 0.0
  private var scheduledHandlers = [MTLCommandBufferHandler](), completedHandlers = [MTLCommandBufferHandler]()
  private var drawables = [() -> Void]()
  private var submitted = false, handedOver = false, scheduled = false, finished = false

  init?(_ queue: VulkanQueue) {
    guard let handle = mvk_commands_create() else { return nil }
    (self.handle, self.queue) = (handle, queue)
  }
  deinit { if !submitted { release(handle) } }
  var device: MTLDevice { VulkanDevice.shared! }
  var commandQueue: MTLCommandQueue { queue }
  var status: MTLCommandBufferStatus { lock.withLock { state } }
  var error: Error? { lock.withLock { failure } }
  var gpuStartTime: Double { lock.withLock { start } }
  var gpuEndTime: Double { lock.withLock { end } }
  var kernelStartTime: Double { lock.withLock { kernelStart } }
  var kernelEndTime: Double { lock.withLock { kernelEnd } }

  // A handler that comes too late runs at once. `await completed()` after commit() may find the GPU already done.
  func addScheduledHandler(_ block: @escaping MTLCommandBufferHandler) {
    let late = lock.withLock {
      if !handedOver { scheduledHandlers.append(block) }
      return handedOver
    }
    if late { block(self) }
  }
  func addCompletedHandler(_ block: @escaping MTLCommandBufferHandler) {
    let late = lock.withLock {
      let late = state == .completed || state == .error
      if !late { completedHandlers.append(block) }
      return late
    }
    if late { block(self) }
  }
  /// As in Metal, this is a shorthand for a scheduled handler. It runs inside of commit(), on the
  /// thread that commits, once the GPU has the commands.
  func present(_ drawable: MTLDrawable) { drawables.append { drawable.present() } }
  func present(_ drawable: MTLDrawable, atTime time: Double) { drawables.append { drawable.present(at: time) } }
  func present(_ drawable: MTLDrawable, afterMinimumDuration duration: Double) { drawables.append { drawable.present(afterMinimumDuration: duration) } }
  func enqueue() { lock.withLock { if state == .notEnqueued { state = .enqueued } } }

  func commit() {
    lock.lock()
    guard !submitted else { lock.unlock(); return }
    (submitted, state, kernelStart) = (true, .committed, mvk_now())
    lock.unlock()
    mvk_commands_commit(handle, { context, failed, start, end in
      Unmanaged<VulkanCommands>.fromOpaque(context!).takeRetainedValue().complete(failed != 0, start, end)
    }, Unmanaged.passRetained(self).toOpaque())
    lock.lock()
    if state == .committed { state = .scheduled }
    kernelEnd = mvk_now()
    let handlers = scheduledHandlers, shown = drawables
    (scheduledHandlers, drawables, handedOver) = ([], [], true)
    lock.unlock()
    for show in shown { show() }
    for handler in handlers { handler(self) }
    lock.lock()
    scheduled = true
    lock.broadcast()
    lock.unlock()
  }
  private func complete(_ failed: Bool, _ start: Double, _ end: Double) {
    lock.lock()
    (self.start, self.end) = (start, end)
    if failed {
      failure = NSError(domain: MTLCommandBufferErrorDomain, code: Int(MTLCommandBufferError.deviceRemoved.rawValue),
                        userInfo: [NSLocalizedDescriptionKey: "The graphics card stopped"])
    }
    state = failed ? .error : .completed
    let handlers = completedHandlers
    completedHandlers = []
    lock.unlock()
    for handler in handlers { handler(self) }
    lock.lock()
    finished = true
    lock.broadcast()
    lock.unlock()
  }
  func waitUntilScheduled() {
    lock.lock()
    while !scheduled { lock.wait() }
    lock.unlock()
  }
  func waitUntilCompleted() {
    lock.lock()
    while !finished { lock.wait() }
    lock.unlock()
  }

  func makeRenderCommandEncoder(descriptor d: MTLRenderPassDescriptor) -> MTLRenderCommandEncoder? {
    var p = MVKPassDesc()
    func fill(_ a: MTLRenderPassAttachmentDescriptor, _ clear: (Double, Double, Double, Double)) -> MVKAttachment {
      MVKAttachment(texture: a.texture.map(raw), resolve: a.resolveTexture.map(raw), level: Int32(a.level), slice: Int32(a.slice), plane: Int32(a.depthPlane),
                    resolveLevel: Int32(a.resolveLevel), resolveSlice: Int32(a.resolveSlice), resolvePlane: Int32(a.resolveDepthPlane),
                    load: Int32(a.loadAction.rawValue), store: Int32(a.storeAction.rawValue), clear: clear)
    }
    withUnsafeMutableBytes(of: &p.colors) { bytes in
      let colors = bytes.bindMemory(to: MVKAttachment.self)
      for (i, a) in d.colorAttachments.items.enumerated() where a?.texture != nil {
        colors[i] = fill(a!, (a!.clearColor.red, a!.clearColor.green, a!.clearColor.blue, a!.clearColor.alpha))
      }
    }
    if let z = d.depthAttachment, z.texture != nil {
      p.depth = fill(z, (z.clearDepth, 0, 0, 0))
      p.depthResolveFilter = Int32(z.depthResolveFilter.rawValue)
    }
    if let s = d.stencilAttachment, s.texture != nil { p.stencil = fill(s, (Double(s.clearStencil), 0, 0, 0)) }
    (p.layers, p.width, p.height) = (Int32(d.renderTargetArrayLength), Int32(d.renderTargetWidth), Int32(d.renderTargetHeight))
    guard mvk_render_begin(handle, &p, label ?? "") != 0 else { return nil }
    return VulkanRenderEncoder(self)
  }
  func makeComputeCommandEncoder() -> MTLComputeCommandEncoder? {
    mvk_compute_begin(handle, label ?? "")
    return VulkanComputeEncoder(self)
  }
  func makeComputeCommandEncoder(dispatchType: MTLDispatchType) -> MTLComputeCommandEncoder? { makeComputeCommandEncoder() }
  func makeBlitCommandEncoder() -> MTLBlitCommandEncoder? {
    mvk_blit_begin(handle, label ?? "")
    return VulkanBlitEncoder(self)
  }
  func pushDebugGroup(_ string: String) { mvk_debug_group(handle, string) }
  func popDebugGroup() { mvk_debug_group(handle, nil) }
}

@inline(__always) func raw(_ t: MTLTexture) -> OpaquePointer { unsafeDowncast(t, to: VulkanTexture.self).handle }
@inline(__always) func raw(_ b: MTLBuffer) -> OpaquePointer { unsafeDowncast(b, to: VulkanBuffer.self).handle }
@inline(__always) private func raw(_ s: MTLSamplerState) -> OpaquePointer { unsafeDowncast(s, to: VulkanSampler.self).handle }

class VulkanEncoder {
  let commands: VulkanCommands, handle: OpaquePointer
  var label: String?
  private var open = true
  init(_ commands: VulkanCommands) { (self.commands, handle) = (commands, commands.handle) }
  var device: MTLDevice { VulkanDevice.shared! }
  func endEncoding() {
    guard open else { return }
    open = false
    mvk_end_encoding(handle)
  }
  func insertDebugSignpost(_ string: String) {}
  func pushDebugGroup(_ string: String) { mvk_debug_group(handle, string) }
  func popDebugGroup() { mvk_debug_group(handle, nil) }
}

final class VulkanRenderEncoder: VulkanEncoder, MTLRenderCommandEncoder {
  func setRenderPipelineState(_ state: MTLRenderPipelineState) { mvk_set_pipeline(handle, unsafeDowncast(state, to: VulkanRenderPipeline.self).handle) }
  func setVertexBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int) { mvk_set_bytes(handle, 0, bytes, UInt64(length), Int32(index)) }
  func setVertexBuffer(_ buffer: MTLBuffer?, offset: Int, index: Int) { mvk_set_buffer(handle, 0, buffer.map(raw), UInt64(offset), Int32(index)) }
  func setVertexBufferOffset(_ offset: Int, index: Int) { mvk_set_buffer_offset(handle, 0, UInt64(offset), Int32(index)) }
  func setVertexTexture(_ texture: MTLTexture?, index: Int) { mvk_set_texture(handle, 0, texture.map(raw), Int32(index)) }
  func setVertexSamplerState(_ sampler: MTLSamplerState?, index: Int) { mvk_set_sampler(handle, 0, sampler.map(raw), Int32(index)) }
  func setFragmentBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int) { mvk_set_bytes(handle, 1, bytes, UInt64(length), Int32(index)) }
  func setFragmentBuffer(_ buffer: MTLBuffer?, offset: Int, index: Int) { mvk_set_buffer(handle, 1, buffer.map(raw), UInt64(offset), Int32(index)) }
  func setFragmentBufferOffset(_ offset: Int, index: Int) { mvk_set_buffer_offset(handle, 1, UInt64(offset), Int32(index)) }
  func setFragmentTexture(_ texture: MTLTexture?, index: Int) { mvk_set_texture(handle, 1, texture.map(raw), Int32(index)) }
  func setFragmentSamplerState(_ sampler: MTLSamplerState?, index: Int) { mvk_set_sampler(handle, 1, sampler.map(raw), Int32(index)) }

  func setViewport(_ v: MTLViewport) { mvk_set_viewport(handle, v.originX, v.originY, v.width, v.height, v.znear, v.zfar) }
  func setScissorRect(_ r: MTLScissorRect) { mvk_set_scissor(handle, Int32(clamping: r.x), Int32(clamping: r.y), Int32(clamping: r.width), Int32(clamping: r.height)) }
  func setFrontFacing(_ winding: MTLWinding) { mvk_set_winding(handle, winding == .counterClockwise ? 1 : 0) }
  func setCullMode(_ mode: MTLCullMode) { mvk_set_cull(handle, Int32(mode.rawValue)) }
  func setDepthClipMode(_ mode: MTLDepthClipMode) { mvk_set_depth_clamp(handle, mode == .clamp ? 1 : 0) }
  func setDepthBias(_ depthBias: Float, slopeScale: Float, clamp: Float) { mvk_set_depth_bias(handle, depthBias, slopeScale, clamp) }
  func setTriangleFillMode(_ mode: MTLTriangleFillMode) { mvk_set_fill(handle, mode == .lines ? 1 : 0) }
  func setBlendColor(red: Float, green: Float, blue: Float, alpha: Float) { mvk_set_blend_color(handle, red, green, blue, alpha) }
  func setDepthStencilState(_ state: MTLDepthStencilState?) { mvk_set_depth_state(handle, state.map { unsafeDowncast($0, to: VulkanDepthState.self).handle }) }
  func setStencilReferenceValue(_ value: UInt32) { mvk_set_stencil_reference(handle, value, value) }
  func setStencilReferenceValues(front: UInt32, back: UInt32) { mvk_set_stencil_reference(handle, front, back) }

  func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, instanceCount: Int, baseInstance: Int) {
    mvk_draw(handle, Int32(type.rawValue), UInt32(vertexStart), UInt32(vertexCount), UInt32(instanceCount), UInt32(baseInstance))
  }
  func drawIndexedPrimitives(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int,
                             instanceCount: Int, baseVertex: Int, baseInstance: Int) {
    mvk_draw_indexed(handle, Int32(type.rawValue), UInt32(indexCount), indexType == .uint32 ? 1 : 0, raw(indexBuffer), UInt64(indexBufferOffset),
                     UInt32(instanceCount), Int32(baseVertex), UInt32(baseInstance))
  }
}

final class VulkanComputeEncoder: VulkanEncoder, MTLComputeCommandEncoder {
  func setComputePipelineState(_ state: MTLComputePipelineState) { mvk_set_pipeline(handle, unsafeDowncast(state, to: VulkanComputePipeline.self).handle) }
  func setBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int) { mvk_set_bytes(handle, 2, bytes, UInt64(length), Int32(index)) }
  func setBuffer(_ buffer: MTLBuffer?, offset: Int, index: Int) { mvk_set_buffer(handle, 2, buffer.map(raw), UInt64(offset), Int32(index)) }
  func setBufferOffset(_ offset: Int, index: Int) { mvk_set_buffer_offset(handle, 2, UInt64(offset), Int32(index)) }
  func setTexture(_ texture: MTLTexture?, index: Int) { mvk_set_texture(handle, 2, texture.map(raw), Int32(index)) }
  func setSamplerState(_ sampler: MTLSamplerState?, index: Int) { mvk_set_sampler(handle, 2, sampler.map(raw), Int32(index)) }
  private func dispatch(_ size: MTLSize, _ threads: MTLSize, exact: Int32) {
    withUnsafePointer(to: (UInt32(size.width), UInt32(size.height), UInt32(size.depth))) { size in
      withUnsafePointer(to: (UInt32(threads.width), UInt32(threads.height), UInt32(threads.depth))) { threads in
        mvk_dispatch(handle, UnsafeRawPointer(size).assumingMemoryBound(to: UInt32.self), UnsafeRawPointer(threads).assumingMemoryBound(to: UInt32.self), exact)
      }
    }
  }
  func dispatchThreadgroups(_ threadgroupsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize) { dispatch(threadgroupsPerGrid, threadsPerThreadgroup, exact: 0) }
  func dispatchThreads(_ threadsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize) { dispatch(threadsPerGrid, threadsPerThreadgroup, exact: 1) }
  func memoryBarrier(scope: MTLBarrierScope) { mvk_barrier(handle) }
}

final class VulkanBlitEncoder: VulkanEncoder, MTLBlitCommandEncoder {
  private func list(_ o: MTLOrigin) -> [Int32] { [Int32(o.x), Int32(o.y), Int32(o.z)] }
  private func list(_ s: MTLSize) -> [Int32] { [Int32(s.width), Int32(s.height), Int32(s.depth)] }
  func copy(from source: MTLTexture, sourceSlice: Int, sourceLevel: Int, sourceOrigin: MTLOrigin, sourceSize: MTLSize,
            to target: MTLTexture, destinationSlice: Int, destinationLevel: Int, destinationOrigin: MTLOrigin) {
    mvk_copy_texture(handle, raw(source), Int32(sourceSlice), Int32(sourceLevel), list(sourceOrigin), list(sourceSize),
                     raw(target), Int32(destinationSlice), Int32(destinationLevel), list(destinationOrigin))
  }
  func copy(from source: MTLTexture, to target: MTLTexture) {
    for slice in 0..<min(source.arrayLength, target.arrayLength) * (source.textureType == .typeCube ? 6 : 1) {
      for level in 0..<min(source.mipmapLevelCount, target.mipmapLevelCount) {
        let size = MTLSize(width: max(1, source.width >> level), height: max(1, source.height >> level), depth: max(1, source.depth >> level))
        copy(from: source, sourceSlice: slice, sourceLevel: level, sourceOrigin: MTLOrigin(), sourceSize: size,
             to: target, destinationSlice: slice, destinationLevel: level, destinationOrigin: MTLOrigin())
      }
    }
  }
  func copy(from source: MTLBuffer, sourceOffset: Int, to target: MTLBuffer, destinationOffset: Int, size: Int) {
    mvk_copy_buffer(handle, raw(source), UInt64(sourceOffset), raw(target), UInt64(destinationOffset), UInt64(size))
  }
  func copy(from source: MTLBuffer, sourceOffset: Int, sourceBytesPerRow: Int, sourceBytesPerImage: Int, sourceSize: MTLSize,
            to target: MTLTexture, destinationSlice: Int, destinationLevel: Int, destinationOrigin: MTLOrigin) {
    mvk_copy_buffer_texture(handle, raw(source), UInt64(sourceOffset), UInt64(sourceBytesPerRow), UInt64(sourceBytesPerImage), list(sourceSize),
                            raw(target), Int32(destinationSlice), Int32(destinationLevel), list(destinationOrigin), 0)
  }
  func copy(from source: MTLTexture, sourceSlice: Int, sourceLevel: Int, sourceOrigin: MTLOrigin, sourceSize: MTLSize,
            to target: MTLBuffer, destinationOffset: Int, destinationBytesPerRow: Int, destinationBytesPerImage: Int) {
    mvk_copy_buffer_texture(handle, raw(target), UInt64(destinationOffset), UInt64(destinationBytesPerRow), UInt64(destinationBytesPerImage), list(sourceSize),
                            raw(source), Int32(sourceSlice), Int32(sourceLevel), list(sourceOrigin), 1)
  }
  func fill(buffer: MTLBuffer, range: Range<Int>, value: UInt8) { mvk_fill(handle, raw(buffer), UInt64(range.lowerBound), UInt64(range.count), value) }
  func generateMipmaps(for texture: MTLTexture) { mvk_generate_mipmaps(handle, raw(texture)) }
}
