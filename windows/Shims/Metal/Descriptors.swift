// Descriptors. They are plain classes here; copy() gives an independent one, as NSCopying does for Apple's.

public class MTLTextureDescriptor {
  public var textureType = MTLTextureType.type2D, pixelFormat = MTLPixelFormat.rgba8Unorm
  public var width = 1, height = 1, depth = 1, mipmapLevelCount = 1, sampleCount = 1, arrayLength = 1
  public var usage = MTLTextureUsage.shaderRead, storageMode = MTLStorageMode.shared
  public var cpuCacheMode = MTLCPUCacheMode.defaultCache, hazardTrackingMode = MTLHazardTrackingMode.default
  public var swizzle = MTLTextureSwizzleChannels(), allowGPUOptimizedContents = true
  public init() {}
  public var resourceOptions: MTLResourceOptions {
    get { MTLResourceOptions(rawValue: storageMode.rawValue << 4 | cpuCacheMode.rawValue) }
    set { (storageMode, cpuCacheMode) = (newValue.storage, newValue.contains(.cpuCacheModeWriteCombined) ? .writeCombined : .defaultCache) }
  }
  public class func texture2DDescriptor(pixelFormat: MTLPixelFormat, width: Int, height: Int, mipmapped: Bool) -> MTLTextureDescriptor {
    let d = MTLTextureDescriptor()
    (d.pixelFormat, d.width, d.height) = (pixelFormat, width, height)
    if mipmapped { d.mipmapLevelCount = Int.bitWidth - max(1, width, height).leadingZeroBitCount }
    return d
  }
  public class func textureCubeDescriptor(pixelFormat: MTLPixelFormat, size: Int, mipmapped: Bool) -> MTLTextureDescriptor {
    let d = texture2DDescriptor(pixelFormat: pixelFormat, width: size, height: size, mipmapped: mipmapped)
    d.textureType = .typeCube
    return d
  }
  public func copy() -> Any {
    let d = MTLTextureDescriptor()
    (d.textureType, d.pixelFormat, d.width, d.height, d.depth) = (textureType, pixelFormat, width, height, depth)
    (d.mipmapLevelCount, d.sampleCount, d.arrayLength, d.usage, d.storageMode) = (mipmapLevelCount, sampleCount, arrayLength, usage, storageMode)
    (d.cpuCacheMode, d.hazardTrackingMode, d.swizzle, d.allowGPUOptimizedContents) = (cpuCacheMode, hazardTrackingMode, swizzle, allowGPUOptimizedContents)
    return d
  }
}

public class MTLSamplerDescriptor {
  public var minFilter = MTLSamplerMinMagFilter.nearest, magFilter = MTLSamplerMinMagFilter.nearest, mipFilter = MTLSamplerMipFilter.notMipmapped
  public var sAddressMode = MTLSamplerAddressMode.clampToEdge, tAddressMode = MTLSamplerAddressMode.clampToEdge, rAddressMode = MTLSamplerAddressMode.clampToEdge
  public var borderColor = MTLSamplerBorderColor.transparentBlack, maxAnisotropy = 1, normalizedCoordinates = true
  public var lodMinClamp: Float = 0, lodMaxClamp = Float.greatestFiniteMagnitude, compareFunction = MTLCompareFunction.never, label: String?
  public init() {}
}

public class MTLStencilDescriptor {
  public var stencilCompareFunction = MTLCompareFunction.always, stencilFailureOperation = MTLStencilOperation.keep
  public var depthFailureOperation = MTLStencilOperation.keep, depthStencilPassOperation = MTLStencilOperation.keep
  public var readMask = UInt32.max, writeMask = UInt32.max
  public init() {}
}
public class MTLDepthStencilDescriptor {
  public var depthCompareFunction = MTLCompareFunction.always, isDepthWriteEnabled = false, label: String?
  public var frontFaceStencil: MTLStencilDescriptor?, backFaceStencil: MTLStencilDescriptor?
  public init() {}
}

// MARK: Render passes

public class MTLRenderPassAttachmentDescriptor {
  public var texture: MTLTexture?, level = 0, slice = 0, depthPlane = 0
  public var resolveTexture: MTLTexture?, resolveLevel = 0, resolveSlice = 0, resolveDepthPlane = 0
  public var loadAction = MTLLoadAction.dontCare, storeAction = MTLStoreAction.dontCare
  public init() {}
  fileprivate func fill(from o: MTLRenderPassAttachmentDescriptor) {
    (texture, level, slice, depthPlane, loadAction, storeAction) = (o.texture, o.level, o.slice, o.depthPlane, o.loadAction, o.storeAction)
    (resolveTexture, resolveLevel, resolveSlice, resolveDepthPlane) = (o.resolveTexture, o.resolveLevel, o.resolveSlice, o.resolveDepthPlane)
  }
}
public final class MTLRenderPassColorAttachmentDescriptor: MTLRenderPassAttachmentDescriptor {
  public var clearColor = MTLClearColorMake(0, 0, 0, 1)
  public override init() { super.init(); storeAction = .store }
}
public final class MTLRenderPassDepthAttachmentDescriptor: MTLRenderPassAttachmentDescriptor {
  public var clearDepth = 1.0, depthResolveFilter = MTLMultisampleDepthResolveFilter.sample0
}
public final class MTLRenderPassStencilAttachmentDescriptor: MTLRenderPassAttachmentDescriptor {
  public var clearStencil: UInt32 = 0, stencilResolveFilter = MTLMultisampleStencilResolveFilter.sample0
}
public final class MTLRenderPassColorAttachmentDescriptorArray {
  var items = [MTLRenderPassColorAttachmentDescriptor?](repeating: nil, count: 8)
  public subscript(index: Int) -> MTLRenderPassColorAttachmentDescriptor! {
    get {
      if let item = items[index] { return item }
      let item = MTLRenderPassColorAttachmentDescriptor()
      items[index] = item
      return item
    }
    set { items[index] = newValue }
  }
}
public class MTLRenderPassDescriptor {
  public let colorAttachments: MTLRenderPassColorAttachmentDescriptorArray! = MTLRenderPassColorAttachmentDescriptorArray()
  public var depthAttachment: MTLRenderPassDepthAttachmentDescriptor! = MTLRenderPassDepthAttachmentDescriptor()
  public var stencilAttachment: MTLRenderPassStencilAttachmentDescriptor! = MTLRenderPassStencilAttachmentDescriptor()
  public var renderTargetArrayLength = 0, renderTargetWidth = 0, renderTargetHeight = 0, defaultRasterSampleCount = 0
  public init() {}
  public func copy() -> Any {
    let d = MTLRenderPassDescriptor()
    for (i, item) in colorAttachments.items.enumerated() {
      guard let item else { continue }
      d.colorAttachments[i].fill(from: item)
      d.colorAttachments[i].clearColor = item.clearColor
    }
    if let z = depthAttachment {
      d.depthAttachment.fill(from: z)
      (d.depthAttachment.clearDepth, d.depthAttachment.depthResolveFilter) = (z.clearDepth, z.depthResolveFilter)
    }
    if let s = stencilAttachment { d.stencilAttachment.fill(from: s); d.stencilAttachment.clearStencil = s.clearStencil }
    (d.renderTargetArrayLength, d.renderTargetWidth, d.renderTargetHeight) = (renderTargetArrayLength, renderTargetWidth, renderTargetHeight)
    return d
  }
}

// MARK: Pipelines

public final class MTLRenderPipelineColorAttachmentDescriptor {
  public var pixelFormat = MTLPixelFormat.invalid, isBlendingEnabled = false
  public var sourceRGBBlendFactor = MTLBlendFactor.one, destinationRGBBlendFactor = MTLBlendFactor.zero, rgbBlendOperation = MTLBlendOperation.add
  public var sourceAlphaBlendFactor = MTLBlendFactor.one, destinationAlphaBlendFactor = MTLBlendFactor.zero, alphaBlendOperation = MTLBlendOperation.add
  public var writeMask = MTLColorWriteMask.all
  public init() {}
}
public final class MTLRenderPipelineColorAttachmentDescriptorArray {
  var items = [MTLRenderPipelineColorAttachmentDescriptor?](repeating: nil, count: 8)
  public subscript(index: Int) -> MTLRenderPipelineColorAttachmentDescriptor! {
    get {
      if let item = items[index] { return item }
      let item = MTLRenderPipelineColorAttachmentDescriptor()
      items[index] = item
      return item
    }
    set { items[index] = newValue }
  }
}
public class MTLRenderPipelineDescriptor {
  public var label: String?, vertexFunction: MTLFunction?, fragmentFunction: MTLFunction?
  public var rasterSampleCount = 1, isAlphaToCoverageEnabled = false, isAlphaToOneEnabled = false, isRasterizationEnabled = true
  public let colorAttachments: MTLRenderPipelineColorAttachmentDescriptorArray! = MTLRenderPipelineColorAttachmentDescriptorArray()
  public var depthAttachmentPixelFormat = MTLPixelFormat.invalid, stencilAttachmentPixelFormat = MTLPixelFormat.invalid
  public var inputPrimitiveTopology = MTLPrimitiveTopologyClass.unspecified
  public var sampleCount: Int { get { rasterSampleCount } set { rasterSampleCount = newValue } }
  public init() {}
}
public class MTLComputePipelineDescriptor {
  public var label: String?, computeFunction: MTLFunction?, threadGroupSizeIsMultipleOfThreadExecutionWidth = false, maxTotalThreadsPerThreadgroup = 0
  public init() {}
}
public struct MTLPipelineOption: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
}
public class MTLCompileOptions { public var fastMathEnabled = true; public init() {} }
public class MTLCommandBufferDescriptor { public var retainedReferences = true; public init() {} }
public class MTLComputePassDescriptor { public var dispatchType = MTLDispatchType.serial; public init() {} }
public class MTLBlitPassDescriptor { public init() {} }

public class MTLFunctionConstantValues {
  var byIndex = [Int: (MTLDataType, [UInt8])](), byName = [String: (MTLDataType, [UInt8])]()
  public init() {}
  static func size(_ type: MTLDataType) -> Int {
    switch type {
    case .bool, .char, .uchar: 1
    case .bool2, .char2, .uchar2, .half, .short, .ushort: 2
    case .bool3, .bool4, .char3, .char4, .uchar3, .uchar4, .half2, .short2, .ushort2, .int, .uint, .float: 4
    case .half3, .half4, .short3, .short4, .ushort3, .ushort4, .int2, .uint2, .float2: 8
    default: 16
    }
  }
  private static func bytes(_ value: UnsafeRawPointer, _ type: MTLDataType) -> [UInt8] { Array(UnsafeRawBufferPointer(start: value, count: size(type))) }
  public func setConstantValue(_ value: UnsafeRawPointer, type: MTLDataType, index: Int) { byIndex[index] = (type, Self.bytes(value, type)) }
  public func setConstantValue(_ value: UnsafeRawPointer, type: MTLDataType, withName name: String) { byName[name] = (type, Self.bytes(value, type)) }
  public func setConstantValues(_ values: UnsafeRawPointer, type: MTLDataType, range: Range<Int>) {
    for (i, index) in range.enumerated() { setConstantValue(values + i * Self.size(type), type: type, index: index) }
  }
  public func reset() { (byIndex, byName) = ([:], [:]) }
  public func copy() -> Any {
    let c = MTLFunctionConstantValues()
    (c.byIndex, c.byName) = (byIndex, byName)
    return c
  }
}
