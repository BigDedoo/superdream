import MetalVK

// Objects behind the protocols. Each owns one reference to an object of the Vulkan core.

func text(_ body: (UnsafeMutablePointer<CChar>, Int) -> Void) -> String {
  withUnsafeTemporaryAllocation(of: CChar.self, capacity: 1024) { p in
    p[0] = 0
    body(p.baseAddress!, 1024)
    return String(cString: p.baseAddress!)
  }
}
@inline(__always) func release(_ handle: OpaquePointer) { mvk_release(UnsafeMutableRawPointer(handle)) }
func name(_ handle: OpaquePointer, _ label: String?) { if let label { mvk_set_label(UnsafeMutableRawPointer(handle), label) } }

final class VulkanBuffer: MTLBuffer, @unchecked Sendable {
  let handle: OpaquePointer, length: Int, storageMode: MTLStorageMode
  var label: String?
  private let deallocator: (() -> Void)?
  var device: MTLDevice { VulkanDevice.shared! }
  init(_ handle: OpaquePointer, _ length: Int, _ mode: MTLStorageMode, _ deallocator: (() -> Void)? = nil) {
    (self.handle, self.length, self.storageMode, self.deallocator) = (handle, length, mode, deallocator)
  }
  deinit {
    // Bytes of the caller were copied. The GPU never reads them, so they can go at once.
    release(handle)
    deallocator?()
  }
  var gpuAddress: UInt64 { mvk_buffer_address(handle) }
  var allocatedSize: Int { Int(mvk_buffer_allocated(handle)) }
  func contents() -> UnsafeMutableRawPointer {
    guard let p = mvk_buffer_contents(handle) else { fatalError("contents() of a private buffer, or out of memory") }
    return p
  }
  func didModifyRange(_ range: Range<Int>) { mvk_buffer_did_modify(handle, UInt64(range.lowerBound), UInt64(range.count)) }
}

final class VulkanTexture: MTLTexture, @unchecked Sendable {
  let handle: OpaquePointer, parent: MTLTexture?
  let textureType: MTLTextureType, pixelFormat: MTLPixelFormat, usage: MTLTextureUsage, storageMode: MTLStorageMode
  let width, height, depth, mipmapLevelCount, sampleCount, arrayLength: Int
  var label: String? { didSet { name(handle, label) } }
  var device: MTLDevice { VulkanDevice.shared! }
  var isFramebufferOnly: Bool { false }
  var allocatedSize: Int { Int(mvk_texture_allocated(handle)) }
  init?(_ d: MTLTextureDescriptor) {
    let layered = d.textureType == .type2DArray || d.textureType == .type1DArray || d.textureType == .typeCubeArray || d.textureType == .type2DMultisampleArray
    let samples = d.textureType == .type2DMultisample || d.textureType == .type2DMultisampleArray ? max(1, d.sampleCount) : 1
    var c = MVKTextureDesc()
    (c.type, c.format) = (Int32(d.textureType.rawValue), Int32(d.pixelFormat.rawValue))
    (c.width, c.height, c.depth) = (Int32(clamping: d.width), Int32(clamping: d.height), Int32(clamping: d.textureType == .type3D ? d.depth : 1))
    (c.layers, c.levels, c.samples) = (Int32(clamping: layered ? d.arrayLength : 1), Int32(clamping: d.mipmapLevelCount), Int32(clamping: samples))
    (c.usage, c.storage) = (Int32(d.usage.rawValue), Int32(d.storageMode.rawValue))
    c.swizzle = (d.swizzle.red.rawValue, d.swizzle.green.rawValue, d.swizzle.blue.rawValue, d.swizzle.alpha.rawValue)
    guard let handle = mvk_texture_create(&c) else { return nil }
    (self.handle, parent, textureType, pixelFormat, usage, storageMode) = (handle, nil, d.textureType, d.pixelFormat, d.usage, d.storageMode)
    (width, height, depth) = (d.width, d.height, Int(c.depth))
    (mipmapLevelCount, sampleCount, arrayLength) = (d.mipmapLevelCount, samples, Int(c.layers))
  }
  init?(view of: VulkanTexture, _ format: MTLPixelFormat, _ type: MTLTextureType, _ levels: Range<Int>, _ slices: Range<Int>) {
    guard let handle = mvk_texture_view(of.handle, Int32(format.rawValue), Int32(type.rawValue), Int32(levels.lowerBound), Int32(levels.count),
                                        Int32(slices.lowerBound), Int32(slices.count)) else { return nil }
    (self.handle, parent, textureType, pixelFormat, usage, storageMode) = (handle, of, type, format, of.usage, of.storageMode)
    func side(_ n: Int) -> Int { max(1, n >> levels.lowerBound) }
    (width, height, depth) = (side(of.width), side(of.height), side(of.depth))
    (mipmapLevelCount, sampleCount) = (levels.count, of.sampleCount)
    arrayLength = type == .typeCube || type == .type3D ? 1 : type == .typeCubeArray ? slices.count / 6 : slices.count
  }
  deinit { release(handle) }

  func replace(region r: MTLRegion, mipmapLevel: Int, slice: Int, withBytes bytes: UnsafeRawPointer, bytesPerRow: Int, bytesPerImage: Int) {
    mvk_texture_replace(handle, Int32(r.origin.x), Int32(r.origin.y), Int32(r.origin.z), Int32(r.size.width), Int32(r.size.height), Int32(r.size.depth),
                        Int32(mipmapLevel), Int32(slice), bytes, UInt64(bytesPerRow), UInt64(bytesPerImage))
  }
  func getBytes(_ bytes: UnsafeMutableRawPointer, bytesPerRow: Int, bytesPerImage: Int, from r: MTLRegion, mipmapLevel: Int, slice: Int) {
    let done = mvk_texture_read(handle, Int32(r.origin.x), Int32(r.origin.y), Int32(r.origin.z), Int32(r.size.width), Int32(r.size.height), Int32(r.size.depth),
                                Int32(mipmapLevel), Int32(slice), bytes, UInt64(bytesPerRow), UInt64(bytesPerImage))
    if done == 0 { NSLog("Metal: getBytes cannot read this texture (%@)", label ?? "\(pixelFormat)") }
  }
  func makeTextureView(pixelFormat: MTLPixelFormat) -> MTLTexture? {
    let slices = textureType == .typeCube ? 6 : textureType == .typeCubeArray ? arrayLength * 6 : arrayLength
    return VulkanTexture(view: self, pixelFormat, textureType, 0..<mipmapLevelCount, 0..<slices)
  }
  func makeTextureView(pixelFormat: MTLPixelFormat, textureType: MTLTextureType, levels: Range<Int>, slices: Range<Int>) -> MTLTexture? {
    VulkanTexture(view: self, pixelFormat, textureType, levels, slices)
  }
}

class VulkanState: @unchecked Sendable {
  let handle: OpaquePointer, label: String?
  var device: MTLDevice { VulkanDevice.shared! }
  init(_ handle: OpaquePointer, _ label: String?) { (self.handle, self.label) = (handle, label) }
  deinit { release(handle) }
}
final class VulkanSampler: VulkanState, MTLSamplerState, @unchecked Sendable {}
final class VulkanDepthState: VulkanState, MTLDepthStencilState, @unchecked Sendable {}
final class VulkanRenderPipeline: VulkanState, MTLRenderPipelineState, @unchecked Sendable {}
final class VulkanComputePipeline: VulkanState, MTLComputePipelineState, @unchecked Sendable {
  var threadExecutionWidth: Int { VulkanDevice.shared!.subgroup }
  var maxTotalThreadsPerThreadgroup: Int { 1024 }
}
