import MetalVK

/// The one device. Nil, with the reason in the log, if no Vulkan 1.3 driver is present.
public func MTLCreateSystemDefaultDevice() -> MTLDevice? { VulkanDevice.shared }
public func MTLCopyAllDevices() -> [MTLDevice] { VulkanDevice.shared.map { [$0] } ?? [] }

final class VulkanDevice: MTLDevice, @unchecked Sendable {
  static let shared = VulkanDevice()
  let name: String, subgroup: Int
  private let info: MVKDeviceInfo
  private let lock = NSLock()
  private var library: VulkanLibrary?

  private init?() {
    guard mvk_init(nil, 0) != 0 else { return nil }
    var info = MVKDeviceInfo()
    mvk_device_info(&info)
    self.info = info
    name = withUnsafeBytes(of: &info.name) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    subgroup = Int(info.subgroup)
  }
  var registryID: UInt64 { UInt64(info.vendor) }
  var hasUnifiedMemory: Bool { false }
  var maxBufferLength: Int { Int(info.maxBuffer) }
  var recommendedMaxWorkingSetSize: UInt64 { info.budget }
  var currentAllocatedSize: Int { Int(mvk_allocated_bytes()) }
  var maxThreadsPerThreadgroup: MTLSize { MTLSize(width: 1024, height: 1024, depth: 1024) }
  func supportsFamily(_ family: MTLGPUFamily) -> Bool {
    switch family {
    case .mac1, .mac2, .common1, .common2, .common3, .metal3: true
    default: false  // no tile memory, no ASTC
    }
  }
  func supportsTextureSampleCount(_ count: Int) -> Bool { count > 0 && count <= 64 && count.nonzeroBitCount == 1 && info.sampleCounts & UInt32(count) != 0 }

  func makeCommandQueue() -> MTLCommandQueue? { VulkanQueue() }
  func makeCommandQueue(maxCommandBufferCount: Int) -> MTLCommandQueue? { VulkanQueue() }

  func makeBuffer(length: Int, options: MTLResourceOptions) -> MTLBuffer? {
    guard length > 0, length <= maxBufferLength else { return nil }
    return mvk_buffer_create(nil, UInt64(length), Int32(options.storage.rawValue), nil).map { VulkanBuffer($0, length, options.storage) }
  }
  func makeBuffer(bytes: UnsafeRawPointer, length: Int, options: MTLResourceOptions) -> MTLBuffer? {
    guard length > 0, length <= maxBufferLength else { return nil }
    return mvk_buffer_create(bytes, UInt64(length), Int32(options.storage.rawValue), nil).map { VulkanBuffer($0, length, options.storage) }
  }
  /// The GPU gets a copy of the bytes as they are now. contents() is the caller's memory. Changes to it
  /// need didModifyRange. The deallocator runs when the last reference to the buffer goes.
  func makeBuffer(bytesNoCopy pointer: UnsafeMutableRawPointer, length: Int, options: MTLResourceOptions, deallocator: ((UnsafeMutableRawPointer, Int) -> Void)?) -> MTLBuffer? {
    guard length > 0, length <= maxBufferLength, options.storage != .private else { return nil }
    guard let handle = mvk_buffer_create(nil, UInt64(length), Int32(options.storage.rawValue), pointer) else { return nil }
    return VulkanBuffer(handle, length, options.storage, deallocator.map { free in { free(pointer, length) } })
  }
  func makeTexture(descriptor: MTLTextureDescriptor) -> MTLTexture? { VulkanTexture(descriptor) }

  func makeSamplerState(descriptor d: MTLSamplerDescriptor) -> MTLSamplerState? {
    var s = MVKSamplerDesc()
    (s.min, s.mag, s.mip) = (Int32(d.minFilter.rawValue), Int32(d.magFilter.rawValue), Int32(d.mipFilter.rawValue))
    (s.addressS, s.addressT, s.addressR) = (Int32(d.sAddressMode.rawValue), Int32(d.tAddressMode.rawValue), Int32(d.rAddressMode.rawValue))
    (s.compare, s.anisotropy) = (d.compareFunction == .never ? -1 : Int32(d.compareFunction.rawValue), Int32(d.maxAnisotropy))
    (s.normalized, s.border) = (d.normalizedCoordinates ? 1 : 0, Int32(d.borderColor.rawValue))
    (s.lodMin, s.lodMax) = (d.lodMinClamp, min(1000, d.lodMaxClamp))
    return mvk_sampler_create(&s).map { VulkanSampler($0, d.label) }
  }
  func makeDepthStencilState(descriptor d: MTLDepthStencilDescriptor) -> MTLDepthStencilState? {
    func face(_ s: MTLStencilDescriptor?) -> MVKStencil {
      let s = s ?? MTLStencilDescriptor()
      return MVKStencil(compare: Int32(s.stencilCompareFunction.rawValue), fail: Int32(s.stencilFailureOperation.rawValue), depthFail: Int32(s.depthFailureOperation.rawValue),
                        pass: Int32(s.depthStencilPassOperation.rawValue), readMask: s.readMask, writeMask: s.writeMask)
    }
    var z = MVKDepthDesc(compare: Int32(d.depthCompareFunction.rawValue), write: d.isDepthWriteEnabled ? 1 : 0,
                         stencil: d.frontFaceStencil == nil && d.backFaceStencil == nil ? 0 : 1, front: face(d.frontFaceStencil), back: face(d.backFaceStencil))
    return mvk_depth_state_create(&z).map { VulkanDepthState($0, d.label) }
  }

  // MARK: Libraries

  func makeDefaultLibrary() -> MTLLibrary? {
    lock.withLock {
      if library == nil {
        do { library = try VulkanLibrary(VulkanLibrary.standard) } catch { NSLog("Metal: %@", "\(error)") }
      }
      return library
    }
  }
  func makeDefaultLibrary(bundle: Bundle) throws -> MTLLibrary {
    guard let l = makeDefaultLibrary() else { throw MTLLibraryError(.fileNotFound, "No shaders in \(VulkanLibrary.standard.path)") }
    return l
  }
  /// A folder with shaders.json.
  func makeLibrary(URL url: URL) throws -> MTLLibrary { try VulkanLibrary(url) }
  /// There is no compiler for Metal source here. Such source is compiled ahead of time with the rest.
  func makeLibrary(source: String, options: MTLCompileOptions?) throws -> MTLLibrary {
    guard let all = makeDefaultLibrary() as? VulkanLibrary else { throw MTLLibraryError(.fileNotFound, "No shaders in \(VulkanLibrary.standard.path)") }
    return try VulkanLibrary(all, source: source)
  }

  // MARK: Pipelines

  func makeRenderPipelineState(descriptor d: MTLRenderPipelineDescriptor) throws -> MTLRenderPipelineState {
    guard let vertex = d.vertexFunction as? VulkanFunction else { throw MTLLibraryError(.functionNotFound, "The pipeline \(d.label ?? "") has no vertex function") }
    guard vertex.functionType == .vertex, d.fragmentFunction.map({ $0.functionType == .fragment }) ?? true else {
      throw MTLLibraryError(.unsupported, "The functions of \(d.label ?? vertex.name) are of the wrong type")
    }
    var p = MVKRenderPipelineDesc()
    p.vertex = vertex.handle
    p.fragment = (d.fragmentFunction as? VulkanFunction)?.handle
    withUnsafeMutableBytes(of: &p.colors) { raw in
      for (i, c) in raw.bindMemory(to: MVKColorDesc.self).indices.map({ ($0, d.colorAttachments.items[$0]) }) {
        guard let c else { continue }
        raw.bindMemory(to: MVKColorDesc.self)[i] = MVKColorDesc(
          format: Int32(c.pixelFormat.rawValue), blend: c.isBlendingEnabled ? 1 : 0, rgbOp: Int32(c.rgbBlendOperation.rawValue), alphaOp: Int32(c.alphaBlendOperation.rawValue),
          srcRGB: Int32(c.sourceRGBBlendFactor.rawValue), dstRGB: Int32(c.destinationRGBBlendFactor.rawValue),
          srcAlpha: Int32(c.sourceAlphaBlendFactor.rawValue), dstAlpha: Int32(c.destinationAlphaBlendFactor.rawValue), writeMask: Int32(c.writeMask.rawValue))
      }
    }
    (p.depthFormat, p.stencilFormat) = (Int32(d.depthAttachmentPixelFormat.rawValue), Int32(d.stencilAttachmentPixelFormat.rawValue))
    (p.samples, p.alphaToCoverage, p.alphaToOne) = (Int32(d.rasterSampleCount), d.isAlphaToCoverageEnabled ? 1 : 0, d.isAlphaToOneEnabled ? 1 : 0)
    p.rasterization = d.isRasterizationEnabled ? 1 : 0
    var handle: OpaquePointer?
    let reason = text { at, size in
      (d.label ?? "").withCString { label in
        p.label = label
        handle = mvk_render_pipeline_create(&p, at, size)
      }
    }
    guard let handle else { throw MTLLibraryError(.internal, "\(vertex.name) + \(d.fragmentFunction?.name ?? "nothing"): \(reason)") }
    return VulkanRenderPipeline(handle, d.label)
  }
  func makeComputePipelineState(function: MTLFunction) throws -> MTLComputePipelineState {
    guard let kernel = function as? VulkanFunction, kernel.functionType == .kernel else { throw MTLLibraryError(.unsupported, "\(function.name) is not a kernel") }
    var handle: OpaquePointer?
    let reason = text { handle = mvk_compute_pipeline_create(kernel.handle, $0, $1) }
    guard let handle else { throw MTLLibraryError(.internal, "\(function.name): \(reason)") }
    return VulkanComputePipeline(handle, function.label)
  }
  func makeRenderPipelineState(descriptor: MTLRenderPipelineDescriptor, completionHandler: @escaping @Sendable (MTLRenderPipelineState?, Error?) -> Void) {
    nonisolated(unsafe) let d = descriptor
    DispatchQueue.global(qos: .userInitiated).async {
      do { completionHandler(try self.makeRenderPipelineState(descriptor: d), nil) } catch { completionHandler(nil, error) }
    }
  }
  func makeComputePipelineState(function: MTLFunction, completionHandler: @escaping @Sendable (MTLComputePipelineState?, Error?) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
      do { completionHandler(try self.makeComputePipelineState(function: function), nil) } catch { completionHandler(nil, error) }
    }
  }
}
