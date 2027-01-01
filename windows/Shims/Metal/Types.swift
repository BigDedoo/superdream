@_exported import Foundation

// Values and enumerations with Apple's names and raw values.

public enum MTLPixelFormat: UInt, Sendable {
  case invalid = 0, a8Unorm = 1
  case r8Unorm = 10, r8Unorm_srgb = 11, r8Snorm = 12, r8Uint = 13, r8Sint = 14
  case r16Unorm = 20, r16Snorm = 22, r16Uint = 23, r16Sint = 24, r16Float = 25
  case rg8Unorm = 30, rg8Unorm_srgb = 31, rg8Snorm = 32, rg8Uint = 33, rg8Sint = 34
  case r32Uint = 53, r32Sint = 54, r32Float = 55
  case rg16Unorm = 60, rg16Snorm = 62, rg16Uint = 63, rg16Sint = 64, rg16Float = 65
  case rgba8Unorm = 70, rgba8Unorm_srgb = 71, rgba8Snorm = 72, rgba8Uint = 73, rgba8Sint = 74
  case bgra8Unorm = 80, bgra8Unorm_srgb = 81
  case rgb10a2Unorm = 90, rgb10a2Uint = 91, rg11b10Float = 92, rgb9e5Float = 93, bgr10a2Unorm = 94
  case rg32Uint = 103, rg32Sint = 104, rg32Float = 105
  case rgba16Unorm = 110, rgba16Snorm = 112, rgba16Uint = 113, rgba16Sint = 114, rgba16Float = 115
  case rgba32Uint = 123, rgba32Sint = 124, rgba32Float = 125
  case bc1_rgba = 130, bc1_rgba_srgb = 131, bc3_rgba = 134, bc3_rgba_srgb = 135
  case bc4_rUnorm = 140, bc5_rgUnorm = 142, bc7_rgbaUnorm = 152, bc7_rgbaUnorm_srgb = 153
  case astc_4x4_srgb = 186, astc_5x4_srgb, astc_5x5_srgb, astc_6x5_srgb, astc_6x6_srgb
  case astc_8x5_srgb = 192, astc_8x6_srgb, astc_8x8_srgb, astc_10x5_srgb, astc_10x6_srgb, astc_10x8_srgb, astc_10x10_srgb, astc_12x10_srgb, astc_12x12_srgb
  case astc_4x4_ldr = 204, astc_5x4_ldr, astc_5x5_ldr, astc_6x5_ldr, astc_6x6_ldr
  case astc_8x5_ldr = 210, astc_8x6_ldr, astc_8x8_ldr, astc_10x5_ldr, astc_10x6_ldr, astc_10x8_ldr, astc_10x10_ldr, astc_12x10_ldr, astc_12x12_ldr
  case depth16Unorm = 250, depth32Float = 252, stencil8 = 253, depth32Float_stencil8 = 260
}
public enum MTLTextureType: UInt, Sendable {
  case type1D = 0, type1DArray, type2D, type2DArray, type2DMultisample, typeCube, typeCubeArray, type3D, type2DMultisampleArray, typeTextureBuffer
}
public struct MTLTextureUsage: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let unknown = MTLTextureUsage([])
  public static let shaderRead = MTLTextureUsage(rawValue: 1), shaderWrite = MTLTextureUsage(rawValue: 2)
  public static let renderTarget = MTLTextureUsage(rawValue: 4), pixelFormatView = MTLTextureUsage(rawValue: 16)
}
public enum MTLTextureSwizzle: UInt8, Sendable { case zero, one, red, green, blue, alpha }
public struct MTLTextureSwizzleChannels: Equatable, Sendable {
  public var red, green, blue, alpha: MTLTextureSwizzle
  public init(red: MTLTextureSwizzle = .red, green: MTLTextureSwizzle = .green, blue: MTLTextureSwizzle = .blue, alpha: MTLTextureSwizzle = .alpha) {
    (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha)
  }
}
public enum MTLStorageMode: UInt, Sendable { case shared, managed, `private`, memoryless }
public enum MTLCPUCacheMode: UInt, Sendable { case defaultCache, writeCombined }
public enum MTLHazardTrackingMode: UInt, Sendable { case `default`, untracked, tracked }
public struct MTLResourceOptions: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let cpuCacheModeWriteCombined = MTLResourceOptions(rawValue: 1)
  public static let storageModeShared = MTLResourceOptions([]), storageModeManaged = MTLResourceOptions(rawValue: 1 << 4)
  public static let storageModePrivate = MTLResourceOptions(rawValue: 2 << 4), storageModeMemoryless = MTLResourceOptions(rawValue: 3 << 4)
  public static let hazardTrackingModeUntracked = MTLResourceOptions(rawValue: 1 << 8), hazardTrackingModeTracked = MTLResourceOptions(rawValue: 2 << 8)
  var storage: MTLStorageMode { MTLStorageMode(rawValue: rawValue >> 4 & 15) ?? .shared }
}
public enum MTLPurgeableState: UInt, Sendable { case keepCurrent = 1, nonVolatile, volatile, empty }

public enum MTLLoadAction: UInt, Sendable { case dontCare, load, clear }
public enum MTLStoreAction: UInt, Sendable { case dontCare, store, multisampleResolve, storeAndMultisampleResolve, unknown, customSampleDepthStore }
public enum MTLMultisampleDepthResolveFilter: UInt, Sendable { case sample0, min, max }
public enum MTLMultisampleStencilResolveFilter: UInt, Sendable { case sample0, depthResolvedSample }
public enum MTLCompareFunction: UInt, Sendable { case never, less, equal, lessEqual, greater, notEqual, greaterEqual, always }
public enum MTLStencilOperation: UInt, Sendable { case keep, zero, replace, incrementClamp, decrementClamp, invert, incrementWrap, decrementWrap }
public enum MTLBlendFactor: UInt, Sendable {
  case zero, one, sourceColor, oneMinusSourceColor, sourceAlpha, oneMinusSourceAlpha, destinationColor, oneMinusDestinationColor, destinationAlpha
  case oneMinusDestinationAlpha, sourceAlphaSaturated, blendColor, oneMinusBlendColor, blendAlpha, oneMinusBlendAlpha
  case source1Color, oneMinusSource1Color, source1Alpha, oneMinusSource1Alpha
}
public enum MTLBlendOperation: UInt, Sendable { case add, subtract, reverseSubtract, min, max }
public struct MTLColorWriteMask: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let red = MTLColorWriteMask(rawValue: 8), green = MTLColorWriteMask(rawValue: 4), blue = MTLColorWriteMask(rawValue: 2)
  public static let alpha = MTLColorWriteMask(rawValue: 1), all = MTLColorWriteMask(rawValue: 15)
}
public enum MTLPrimitiveType: UInt, Sendable { case point, line, lineStrip, triangle, triangleStrip }
public enum MTLPrimitiveTopologyClass: UInt, Sendable { case unspecified, point, line, triangle }
public enum MTLIndexType: UInt, Sendable { case uint16, uint32 }
public enum MTLCullMode: UInt, Sendable { case none, front, back }
public enum MTLWinding: UInt, Sendable { case clockwise, counterClockwise }
public enum MTLDepthClipMode: UInt, Sendable { case clip, clamp }
public enum MTLTriangleFillMode: UInt, Sendable { case fill, lines }
public enum MTLDispatchType: UInt, Sendable { case serial, concurrent }
public enum MTLFunctionType: UInt, Sendable { case vertex = 1, fragment, kernel }
public enum MTLSamplerMinMagFilter: UInt, Sendable { case nearest, linear }
public enum MTLSamplerMipFilter: UInt, Sendable { case notMipmapped, nearest, linear }
public enum MTLSamplerAddressMode: UInt, Sendable { case clampToEdge, mirrorClampToEdge, `repeat`, mirrorRepeat, clampToZero, clampToBorderColor }
public enum MTLSamplerBorderColor: UInt, Sendable { case transparentBlack, opaqueBlack, opaqueWhite }
public struct MTLRenderStages: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let vertex = MTLRenderStages(rawValue: 1), fragment = MTLRenderStages(rawValue: 2)
}
public struct MTLBarrierScope: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let buffers = MTLBarrierScope(rawValue: 1), textures = MTLBarrierScope(rawValue: 2), renderTargets = MTLBarrierScope(rawValue: 4)
}
public struct MTLResourceUsage: OptionSet, Sendable {
  public let rawValue: UInt
  public init(rawValue: UInt) { self.rawValue = rawValue }
  public static let read = MTLResourceUsage(rawValue: 1), write = MTLResourceUsage(rawValue: 2)
}
public enum MTLGPUFamily: Int, Sendable {
  case apple1 = 1001, apple2, apple3, apple4, apple5, apple6, apple7, apple8, apple9
  case mac1 = 2001, mac2, common1 = 3001, common2, common3, metal3 = 5001
}
public enum MTLDataType: UInt, Sendable {
  case none, `struct`, array, float, float2, float3, float4
  case half = 16, half2, half3, half4
  case int = 29, int2, int3, int4, uint, uint2, uint3, uint4, short, short2, short3, short4, ushort, ushort2, ushort3, ushort4
  case char, char2, char3, char4, uchar, uchar2, uchar3, uchar4, bool, bool2, bool3, bool4
}
public enum MTLCommandBufferStatus: UInt, Sendable { case notEnqueued, enqueued, committed, scheduled, completed, error }

public let MTLCommandBufferErrorDomain = "MTLCommandBufferErrorDomain", MTLLibraryErrorDomain = "MTLLibraryErrorDomain"
public struct MTLCommandBufferError: Error, Equatable, Sendable {
  public enum Code: UInt, Sendable {
    case none, `internal`, timeout, pageFault, blacklisted, notPermitted = 7, outOfMemory, invalidResource, memoryless, deviceRemoved, stackOverflow
  }
  public let code: Code
  public init(_ code: Code) { self.code = code }
  public static let none = Code.none, `internal` = Code.internal, timeout = Code.timeout, pageFault = Code.pageFault, notPermitted = Code.notPermitted
  public static let outOfMemory = Code.outOfMemory, invalidResource = Code.invalidResource, memoryless = Code.memoryless, deviceRemoved = Code.deviceRemoved
}
public struct MTLLibraryError: Error, CustomStringConvertible, LocalizedError, Sendable {
  public enum Code: UInt, Sendable { case unsupported = 1, `internal`, compileFailure, compileWarning, functionNotFound, fileNotFound }
  public let code: Code, description: String
  public var errorDescription: String? { description }
  public init(_ code: Code, _ description: String = "") { (self.code, self.description) = (code, description) }
}

public struct MTLOrigin: Equatable, Sendable {
  public var x, y, z: Int
  public init() { (x, y, z) = (0, 0, 0) }
  public init(x: Int, y: Int, z: Int) { (self.x, self.y, self.z) = (x, y, z) }
}
public struct MTLSize: Equatable, Sendable {
  public var width, height, depth: Int
  public init() { (width, height, depth) = (0, 0, 0) }
  public init(width: Int, height: Int, depth: Int) { (self.width, self.height, self.depth) = (width, height, depth) }
}
public struct MTLRegion: Equatable, Sendable {
  public var origin: MTLOrigin, size: MTLSize
  public init() { (origin, size) = (MTLOrigin(), MTLSize()) }
  public init(origin: MTLOrigin, size: MTLSize) { (self.origin, self.size) = (origin, size) }
}
public func MTLOriginMake(_ x: Int, _ y: Int, _ z: Int) -> MTLOrigin { MTLOrigin(x: x, y: y, z: z) }
public func MTLSizeMake(_ width: Int, _ height: Int, _ depth: Int) -> MTLSize { MTLSize(width: width, height: height, depth: depth) }
public func MTLRegionMake1D(_ x: Int, _ width: Int) -> MTLRegion { MTLRegionMake3D(x, 0, 0, width, 1, 1) }
public func MTLRegionMake2D(_ x: Int, _ y: Int, _ width: Int, _ height: Int) -> MTLRegion { MTLRegionMake3D(x, y, 0, width, height, 1) }
public func MTLRegionMake3D(_ x: Int, _ y: Int, _ z: Int, _ width: Int, _ height: Int, _ depth: Int) -> MTLRegion {
  MTLRegion(origin: MTLOrigin(x: x, y: y, z: z), size: MTLSize(width: width, height: height, depth: depth))
}
public struct MTLViewport: Equatable, Sendable {
  public var originX, originY, width, height, znear, zfar: Double
  public init() { self.init(originX: 0, originY: 0, width: 0, height: 0, znear: 0, zfar: 0) }
  public init(originX: Double, originY: Double, width: Double, height: Double, znear: Double, zfar: Double) {
    (self.originX, self.originY, self.width, self.height, self.znear, self.zfar) = (originX, originY, width, height, znear, zfar)
  }
}
public struct MTLScissorRect: Equatable, Sendable {
  public var x, y, width, height: Int
  public init() { (x, y, width, height) = (0, 0, 0, 0) }
  public init(x: Int, y: Int, width: Int, height: Int) { (self.x, self.y, self.width, self.height) = (x, y, width, height) }
}
public struct MTLClearColor: Equatable, Sendable {
  public var red, green, blue, alpha: Double
  public init() { (red, green, blue, alpha) = (0, 0, 0, 0) }
  public init(red: Double, green: Double, blue: Double, alpha: Double) { (self.red, self.green, self.blue, self.alpha) = (red, green, blue, alpha) }
}
public func MTLClearColorMake(_ red: Double, _ green: Double, _ blue: Double, _ alpha: Double) -> MTLClearColor {
  MTLClearColor(red: red, green: green, blue: blue, alpha: alpha)
}
@frozen public struct MTLPackedFloat3: Equatable, Sendable {
  public var x, y, z: Float
  public init() { (x, y, z) = (0, 0, 0) }
  public init(x: Float, y: Float, z: Float) { (self.x, self.y, self.z) = (x, y, z) }
}
public func MTLPackedFloat3Make(_ x: Float, _ y: Float, _ z: Float) -> MTLPackedFloat3 { MTLPackedFloat3(x: x, y: y, z: z) }
