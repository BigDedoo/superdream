// Swift additions of CoreAudioTypes: status codes and the collection view of an AudioBufferList.
@_exported import AudioNative
@_exported import Darwin
@_exported import Foundation

public typealias OSStatus = Int32
public typealias AVAudioFrameCount = UInt32
public typealias AVAudioChannelCount = UInt32
public typealias AVAudioNodeBus = Int

public var noErr: OSStatus { 0 }
public var kAudio_ParamError: OSStatus { -50 }
public var kAudio_MemFullError: OSStatus { -108 }

extension AudioBufferList {
  static func bytes(_ buffers: Int) -> Int {
    MemoryLayout<AudioBufferList>.size + max(0, buffers - 1) * MemoryLayout<AudioBuffer>.stride
  }
  /// The caller frees the memory with `free(list.unsafeMutablePointer)`.
  public static func allocate(maximumBuffers: Int) -> UnsafeMutableAudioBufferListPointer {
    let memory = calloc(1, bytes(maximumBuffers))!.bindMemory(to: AudioBufferList.self, capacity: 1)
    memory.pointee.mNumberBuffers = UInt32(maximumBuffers)
    return UnsafeMutableAudioBufferListPointer(memory)
  }
}

public struct UnsafeMutableAudioBufferListPointer: MutableCollection, RandomAccessCollection {
  public var unsafeMutablePointer: UnsafeMutablePointer<AudioBufferList>

  @inlinable public init(_ list: UnsafeMutablePointer<AudioBufferList>) { unsafeMutablePointer = list }
  @inlinable public init?(_ list: UnsafeMutablePointer<AudioBufferList>?) {
    guard let list else { return nil }
    unsafeMutablePointer = list
  }

  @usableFromInline var first: UnsafeMutablePointer<AudioBuffer> {
    (UnsafeMutableRawPointer(unsafeMutablePointer) + MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!)
      .assumingMemoryBound(to: AudioBuffer.self)
  }
  public var count: Int {
    get { Int(unsafeMutablePointer.pointee.mNumberBuffers) }
    nonmutating set { unsafeMutablePointer.pointee.mNumberBuffers = UInt32(newValue) }
  }
  public var startIndex: Int { 0 }
  public var endIndex: Int { count }
  public subscript(index: Int) -> AudioBuffer {
    get {
      precondition(index >= 0 && index < count, "AudioBufferList index out of range")
      return first[index]
    }
    nonmutating set {
      precondition(index >= 0 && index < count, "AudioBufferList index out of range")
      first[index] = newValue
    }
  }
}
