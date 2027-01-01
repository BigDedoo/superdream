// The protocols of Metal, as far as the game and its shims use them.

public protocol MTLDevice: AnyObject, Sendable {
  var name: String { get }
  var registryID: UInt64 { get }
  var hasUnifiedMemory: Bool { get }
  var maxBufferLength: Int { get }
  var recommendedMaxWorkingSetSize: UInt64 { get }
  var currentAllocatedSize: Int { get }
  var maxThreadsPerThreadgroup: MTLSize { get }
  func supportsFamily(_ family: MTLGPUFamily) -> Bool
  func supportsTextureSampleCount(_ count: Int) -> Bool
  func makeCommandQueue() -> MTLCommandQueue?
  func makeCommandQueue(maxCommandBufferCount: Int) -> MTLCommandQueue?
  func makeBuffer(length: Int, options: MTLResourceOptions) -> MTLBuffer?
  func makeBuffer(bytes: UnsafeRawPointer, length: Int, options: MTLResourceOptions) -> MTLBuffer?
  func makeBuffer(bytesNoCopy: UnsafeMutableRawPointer, length: Int, options: MTLResourceOptions, deallocator: ((UnsafeMutableRawPointer, Int) -> Void)?) -> MTLBuffer?
  func makeTexture(descriptor: MTLTextureDescriptor) -> MTLTexture?
  func makeSamplerState(descriptor: MTLSamplerDescriptor) -> MTLSamplerState?
  func makeDepthStencilState(descriptor: MTLDepthStencilDescriptor) -> MTLDepthStencilState?
  func makeDefaultLibrary() -> MTLLibrary?
  func makeDefaultLibrary(bundle: Bundle) throws -> MTLLibrary
  func makeLibrary(source: String, options: MTLCompileOptions?) throws -> MTLLibrary
  func makeLibrary(URL url: URL) throws -> MTLLibrary
  func makeRenderPipelineState(descriptor: MTLRenderPipelineDescriptor) throws -> MTLRenderPipelineState
  func makeRenderPipelineState(descriptor: MTLRenderPipelineDescriptor, completionHandler: @escaping @Sendable (MTLRenderPipelineState?, Error?) -> Void)
  func makeComputePipelineState(function: MTLFunction) throws -> MTLComputePipelineState
  func makeComputePipelineState(function: MTLFunction, completionHandler: @escaping @Sendable (MTLComputePipelineState?, Error?) -> Void)
}
extension MTLDevice {
  public func makeBuffer(length: Int) -> MTLBuffer? { makeBuffer(length: length, options: []) }
  public func makeBuffer(bytes: UnsafeRawPointer, length: Int) -> MTLBuffer? { makeBuffer(bytes: bytes, length: length, options: []) }
  public func makeBuffer(bytesNoCopy pointer: UnsafeMutableRawPointer, length: Int, options: MTLResourceOptions = []) -> MTLBuffer? {
    makeBuffer(bytesNoCopy: pointer, length: length, options: options, deallocator: nil)
  }
  public func makeComputePipelineState(descriptor: MTLComputePipelineDescriptor) throws -> MTLComputePipelineState {
    guard let f = descriptor.computeFunction else { throw MTLLibraryError(.functionNotFound, "The pipeline has no kernel") }
    return try makeComputePipelineState(function: f)
  }
  public func makeRenderPipelineState(descriptor: MTLRenderPipelineDescriptor) async throws -> MTLRenderPipelineState {
    try await withCheckedThrowingContinuation { done in
      makeRenderPipelineState(descriptor: descriptor) { state, error in
        nonisolated(unsafe) let state = state
        if let state { done.resume(returning: state) } else { done.resume(throwing: error ?? MTLLibraryError(.internal)) }
      }
    }
  }
}

public protocol MTLLibrary: AnyObject, Sendable {
  var label: String? { get set }
  var device: MTLDevice { get }
  var functionNames: [String] { get }
  func makeFunction(name: String) -> MTLFunction?
  func makeFunction(name: String, constantValues: MTLFunctionConstantValues) throws -> MTLFunction
}
extension MTLLibrary {
  public func makeFunction(name: String, constantValues: MTLFunctionConstantValues, completionHandler: @escaping @Sendable (MTLFunction?, Error?) -> Void) {
    nonisolated(unsafe) let values = constantValues.copy() as! MTLFunctionConstantValues
    DispatchQueue.global(qos: .userInitiated).async {
      do { completionHandler(try self.makeFunction(name: name, constantValues: values), nil) } catch { completionHandler(nil, error) }
    }
  }
}
public protocol MTLFunction: AnyObject, Sendable {
  var label: String? { get set }
  var name: String { get }
  var device: MTLDevice { get }
  var functionType: MTLFunctionType { get }
}
public protocol MTLRenderPipelineState: AnyObject, Sendable {
  var label: String? { get }
  var device: MTLDevice { get }
}
public protocol MTLComputePipelineState: AnyObject, Sendable {
  var label: String? { get }
  var device: MTLDevice { get }
  var threadExecutionWidth: Int { get }
  var maxTotalThreadsPerThreadgroup: Int { get }
}
public protocol MTLDepthStencilState: AnyObject, Sendable {
  var label: String? { get }
  var device: MTLDevice { get }
}
public protocol MTLSamplerState: AnyObject, Sendable {
  var label: String? { get }
  var device: MTLDevice { get }
}

public protocol MTLResource: AnyObject, Sendable {
  var label: String? { get set }
  var device: MTLDevice { get }
  var storageMode: MTLStorageMode { get }
  var cpuCacheMode: MTLCPUCacheMode { get }
  var resourceOptions: MTLResourceOptions { get }
  var allocatedSize: Int { get }
  @discardableResult func setPurgeableState(_ state: MTLPurgeableState) -> MTLPurgeableState
}
extension MTLResource {
  public var cpuCacheMode: MTLCPUCacheMode { .defaultCache }
  public var resourceOptions: MTLResourceOptions { MTLResourceOptions(rawValue: storageMode.rawValue << 4) }
  @discardableResult public func setPurgeableState(_ state: MTLPurgeableState) -> MTLPurgeableState { .nonVolatile }
}
public protocol MTLBuffer: MTLResource {
  var length: Int { get }
  var gpuAddress: UInt64 { get }
  func contents() -> UnsafeMutableRawPointer
  func didModifyRange(_ range: Range<Int>)
}
public protocol MTLTexture: MTLResource {
  var parent: MTLTexture? { get }
  var textureType: MTLTextureType { get }
  var pixelFormat: MTLPixelFormat { get }
  var width: Int { get }
  var height: Int { get }
  var depth: Int { get }
  var mipmapLevelCount: Int { get }
  var sampleCount: Int { get }
  var arrayLength: Int { get }
  var usage: MTLTextureUsage { get }
  var isFramebufferOnly: Bool { get }
  func replace(region: MTLRegion, mipmapLevel: Int, slice: Int, withBytes: UnsafeRawPointer, bytesPerRow: Int, bytesPerImage: Int)
  func getBytes(_ bytes: UnsafeMutableRawPointer, bytesPerRow: Int, bytesPerImage: Int, from region: MTLRegion, mipmapLevel: Int, slice: Int)
  func makeTextureView(pixelFormat: MTLPixelFormat) -> MTLTexture?
  func makeTextureView(pixelFormat: MTLPixelFormat, textureType: MTLTextureType, levels: Range<Int>, slices: Range<Int>) -> MTLTexture?
}
extension MTLTexture {
  public func replace(region: MTLRegion, mipmapLevel level: Int, withBytes bytes: UnsafeRawPointer, bytesPerRow: Int) {
    replace(region: region, mipmapLevel: level, slice: 0, withBytes: bytes, bytesPerRow: bytesPerRow, bytesPerImage: 0)
  }
  public func getBytes(_ bytes: UnsafeMutableRawPointer, bytesPerRow: Int, from region: MTLRegion, mipmapLevel level: Int) {
    getBytes(bytes, bytesPerRow: bytesPerRow, bytesPerImage: 0, from: region, mipmapLevel: level, slice: 0)
  }
}

// MARK: Commands

public protocol MTLDrawable: AnyObject {
  var drawableID: Int { get }
  var presentedTime: Double { get }
  func present()
  func present(at presentationTime: Double)
  func present(afterMinimumDuration duration: Double)
  func addPresentedHandler(_ block: @escaping @Sendable (MTLDrawable) -> Void)
}
public typealias MTLCommandBufferHandler = @Sendable (MTLCommandBuffer) -> Void
public typealias MTLDrawablePresentedHandler = @Sendable (MTLDrawable) -> Void

public protocol MTLCommandQueue: AnyObject, Sendable {
  var label: String? { get set }
  var device: MTLDevice { get }
  func makeCommandBuffer() -> MTLCommandBuffer?
  func makeCommandBuffer(descriptor: MTLCommandBufferDescriptor) -> MTLCommandBuffer?
  func makeCommandBufferWithUnretainedReferences() -> MTLCommandBuffer?
}
public protocol MTLCommandBuffer: AnyObject {
  var label: String? { get set }
  var device: MTLDevice { get }
  var commandQueue: MTLCommandQueue { get }
  var status: MTLCommandBufferStatus { get }
  var error: Error? { get }
  var gpuStartTime: Double { get }
  var gpuEndTime: Double { get }
  var kernelStartTime: Double { get }
  var kernelEndTime: Double { get }
  func makeRenderCommandEncoder(descriptor: MTLRenderPassDescriptor) -> MTLRenderCommandEncoder?
  func makeComputeCommandEncoder() -> MTLComputeCommandEncoder?
  func makeComputeCommandEncoder(dispatchType: MTLDispatchType) -> MTLComputeCommandEncoder?
  func makeBlitCommandEncoder() -> MTLBlitCommandEncoder?
  func addScheduledHandler(_ block: @escaping MTLCommandBufferHandler)
  func addCompletedHandler(_ block: @escaping MTLCommandBufferHandler)
  func present(_ drawable: MTLDrawable)
  func present(_ drawable: MTLDrawable, atTime presentationTime: Double)
  func present(_ drawable: MTLDrawable, afterMinimumDuration duration: Double)
  func enqueue()
  func commit()
  func waitUntilScheduled()
  func waitUntilCompleted()
  func pushDebugGroup(_ string: String)
  func popDebugGroup()
}
extension MTLCommandBuffer {
  public func completed() async {
    await withCheckedContinuation { done in addCompletedHandler { _ in done.resume() } }
  }
  public func scheduled() async {
    await withCheckedContinuation { done in addScheduledHandler { _ in done.resume() } }
  }
}

public protocol MTLCommandEncoder: AnyObject {
  var label: String? { get set }
  var device: MTLDevice { get }
  func endEncoding()
  func insertDebugSignpost(_ string: String)
  func pushDebugGroup(_ string: String)
  func popDebugGroup()
}
public protocol MTLRenderCommandEncoder: MTLCommandEncoder {
  func setRenderPipelineState(_ state: MTLRenderPipelineState)
  func setVertexBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int)
  func setVertexBuffer(_ buffer: MTLBuffer?, offset: Int, index: Int)
  func setVertexBufferOffset(_ offset: Int, index: Int)
  func setVertexTexture(_ texture: MTLTexture?, index: Int)
  func setVertexSamplerState(_ sampler: MTLSamplerState?, index: Int)
  func setFragmentBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int)
  func setFragmentBuffer(_ buffer: MTLBuffer?, offset: Int, index: Int)
  func setFragmentBufferOffset(_ offset: Int, index: Int)
  func setFragmentTexture(_ texture: MTLTexture?, index: Int)
  func setFragmentSamplerState(_ sampler: MTLSamplerState?, index: Int)
  func setViewport(_ viewport: MTLViewport)
  func setScissorRect(_ rect: MTLScissorRect)
  func setFrontFacing(_ winding: MTLWinding)
  func setCullMode(_ mode: MTLCullMode)
  func setDepthClipMode(_ mode: MTLDepthClipMode)
  func setDepthBias(_ depthBias: Float, slopeScale: Float, clamp: Float)
  func setTriangleFillMode(_ mode: MTLTriangleFillMode)
  func setBlendColor(red: Float, green: Float, blue: Float, alpha: Float)
  func setDepthStencilState(_ state: MTLDepthStencilState?)
  func setStencilReferenceValue(_ value: UInt32)
  func setStencilReferenceValues(front: UInt32, back: UInt32)
  func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, instanceCount: Int, baseInstance: Int)
  func drawIndexedPrimitives(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int,
                             instanceCount: Int, baseVertex: Int, baseInstance: Int)
}
extension MTLRenderCommandEncoder {
  public func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int) {
    drawPrimitives(type: type, vertexStart: vertexStart, vertexCount: vertexCount, instanceCount: 1, baseInstance: 0)
  }
  public func drawPrimitives(type: MTLPrimitiveType, vertexStart: Int, vertexCount: Int, instanceCount: Int) {
    drawPrimitives(type: type, vertexStart: vertexStart, vertexCount: vertexCount, instanceCount: instanceCount, baseInstance: 0)
  }
  public func drawIndexedPrimitives(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int) {
    drawIndexedPrimitives(type: type, indexCount: indexCount, indexType: indexType, indexBuffer: indexBuffer, indexBufferOffset: indexBufferOffset,
                          instanceCount: 1, baseVertex: 0, baseInstance: 0)
  }
  public func drawIndexedPrimitives(type: MTLPrimitiveType, indexCount: Int, indexType: MTLIndexType, indexBuffer: MTLBuffer, indexBufferOffset: Int, instanceCount: Int) {
    drawIndexedPrimitives(type: type, indexCount: indexCount, indexType: indexType, indexBuffer: indexBuffer, indexBufferOffset: indexBufferOffset,
                          instanceCount: instanceCount, baseVertex: 0, baseInstance: 0)
  }
  // Every resource an encoder can reach is bound to it, so these have nothing to do.
  public func useResource(_ resource: MTLResource, usage: MTLResourceUsage, stages: MTLRenderStages) {}
  public func setVertexBuffers(_ buffers: [MTLBuffer?], offsets: [Int], range: Range<Int>) {
    for (i, index) in range.enumerated() { setVertexBuffer(buffers[i], offset: offsets[i], index: index) }
  }
  public func setFragmentBuffers(_ buffers: [MTLBuffer?], offsets: [Int], range: Range<Int>) {
    for (i, index) in range.enumerated() { setFragmentBuffer(buffers[i], offset: offsets[i], index: index) }
  }
  public func setVertexTextures(_ textures: [MTLTexture?], range: Range<Int>) {
    for (i, index) in range.enumerated() { setVertexTexture(textures[i], index: index) }
  }
  public func setFragmentTextures(_ textures: [MTLTexture?], range: Range<Int>) {
    for (i, index) in range.enumerated() { setFragmentTexture(textures[i], index: index) }
  }
}
public protocol MTLComputeCommandEncoder: MTLCommandEncoder {
  func setComputePipelineState(_ state: MTLComputePipelineState)
  func setBytes(_ bytes: UnsafeRawPointer, length: Int, index: Int)
  func setBuffer(_ buffer: MTLBuffer?, offset: Int, index: Int)
  func setBufferOffset(_ offset: Int, index: Int)
  func setTexture(_ texture: MTLTexture?, index: Int)
  func setSamplerState(_ sampler: MTLSamplerState?, index: Int)
  func dispatchThreadgroups(_ threadgroupsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize)
  func dispatchThreads(_ threadsPerGrid: MTLSize, threadsPerThreadgroup: MTLSize)
  func memoryBarrier(scope: MTLBarrierScope)
}
public protocol MTLBlitCommandEncoder: MTLCommandEncoder {
  func copy(from sourceTexture: MTLTexture, sourceSlice: Int, sourceLevel: Int, sourceOrigin: MTLOrigin, sourceSize: MTLSize,
            to destinationTexture: MTLTexture, destinationSlice: Int, destinationLevel: Int, destinationOrigin: MTLOrigin)
  func copy(from sourceTexture: MTLTexture, to destinationTexture: MTLTexture)
  func copy(from sourceBuffer: MTLBuffer, sourceOffset: Int, to destinationBuffer: MTLBuffer, destinationOffset: Int, size: Int)
  func copy(from sourceBuffer: MTLBuffer, sourceOffset: Int, sourceBytesPerRow: Int, sourceBytesPerImage: Int, sourceSize: MTLSize,
            to destinationTexture: MTLTexture, destinationSlice: Int, destinationLevel: Int, destinationOrigin: MTLOrigin)
  func copy(from sourceTexture: MTLTexture, sourceSlice: Int, sourceLevel: Int, sourceOrigin: MTLOrigin, sourceSize: MTLSize,
            to destinationBuffer: MTLBuffer, destinationOffset: Int, destinationBytesPerRow: Int, destinationBytesPerImage: Int)
  func fill(buffer: MTLBuffer, range: Range<Int>, value: UInt8)
  func generateMipmaps(for texture: MTLTexture)
}
extension MTLBlitCommandEncoder {
  public func optimizeContentsForGPUAccess(texture: MTLTexture) {}
  public func optimizeContentsForCPUAccess(texture: MTLTexture) {}
  public func synchronize(resource: MTLResource) {}
}
