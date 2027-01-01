// SHA-256 and SHA-1 with CryptoKit's interface, computed by Windows CNG.
@_exported import Darwin
@_exported import Foundation
import CryptoNative

public protocol Digest: Hashable, ContiguousBytes, CustomStringConvertible, Sequence, Sendable where Element == UInt8 {
  static var byteCount: Int { get }
}

extension Digest {
  public func makeIterator() -> Array<UInt8>.Iterator { withUnsafeBytes { Array($0) }.makeIterator() }

  public static func == <D: DataProtocol>(lhs: Self, rhs: D) -> Bool {
    guard rhs.count == byteCount else { return false }
    return zip(lhs, rhs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
  }
  public static func != <D: DataProtocol>(lhs: Self, rhs: D) -> Bool { !(lhs == rhs) }

  var hex: String {
    let digits = Array("0123456789abcdef".utf8)
    return String(decoding: flatMap { [digits[Int($0 >> 4)], digits[Int($0 & 15)]] }, as: UTF8.self)
  }
}

public struct SHA256Digest: Digest {
  public static var byteCount: Int { 32 }
  var words: (UInt64, UInt64, UInt64, UInt64) = (0, 0, 0, 0)

  public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
    try Swift.withUnsafeBytes(of: words, body)
  }
  public static func == (lhs: SHA256Digest, rhs: SHA256Digest) -> Bool {
    (lhs.words.0 ^ rhs.words.0) | (lhs.words.1 ^ rhs.words.1) | (lhs.words.2 ^ rhs.words.2) | (lhs.words.3 ^ rhs.words.3) == 0
  }
  public func hash(into hasher: inout Hasher) { withUnsafeBytes { hasher.combine(bytes: $0) } }
  public var description: String { "SHA256 digest: \(hex)" }
}

public protocol HashFunction {
  associatedtype Digest: CryptoKit.Digest
  static var blockByteCount: Int { get }
  init()
  mutating func update(bufferPointer: UnsafeRawBufferPointer)
  func finalize() -> Digest
}

extension HashFunction {
  public static func hash(bufferPointer: UnsafeRawBufferPointer) -> Digest {
    var function = Self()
    function.update(bufferPointer: bufferPointer)
    return function.finalize()
  }
  public static func hash<D: DataProtocol>(data: D) -> Digest {
    var function = Self()
    function.update(data: data)
    return function.finalize()
  }
  public mutating func update<D: DataProtocol>(data: D) {
    for region in data.regions { region.withUnsafeBytes { update(bufferPointer: $0) } }
  }
}

/// Owns one CNG hash object.
final class HashState: @unchecked Sendable {
  let handle: UnsafeMutableRawPointer
  init(_ kind: sd_hash_kind) { handle = sd_hash_new(kind) }
  init(copying other: HashState) { handle = sd_hash_copy(other.handle) }
  deinit { sd_hash_free(handle) }

  func finish(_ digest: UnsafeMutableRawBufferPointer) {
    // The object stays usable, since finalize() does not consume a hash function.
    let last = HashState(copying: self)
    sd_hash_finish(last.handle, digest.baseAddress!.assumingMemoryBound(to: UInt8.self), digest.count)
  }
}

public struct SHA256: HashFunction, Sendable {
  public typealias Digest = SHA256Digest
  public static var blockByteCount: Int { 64 }
  public static var byteCount: Int { 32 }
  private var state = HashState(SD_SHA256)
  public init() {}

  public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
    if !isKnownUniquelyReferenced(&state) { state = HashState(copying: state) }
    sd_hash_update(state.handle, bufferPointer.baseAddress, bufferPointer.count)
  }
  public func finalize() -> SHA256Digest {
    var digest = SHA256Digest()
    withUnsafeMutableBytes(of: &digest.words) { state.finish($0) }
    return digest
  }
}

/// Algorithms for compatibility only. They are not secure.
public enum Insecure {
  public struct SHA1Digest: CryptoKit.Digest {
    public static var byteCount: Int { 20 }
    var words: (UInt32, UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0, 0)

    public func withUnsafeBytes<R>(_ body: (UnsafeRawBufferPointer) throws -> R) rethrows -> R {
      try Swift.withUnsafeBytes(of: words, body)
    }
    public static func == (lhs: SHA1Digest, rhs: SHA1Digest) -> Bool { lhs.words == rhs.words }
    public func hash(into hasher: inout Hasher) { withUnsafeBytes { hasher.combine(bytes: $0) } }
    public var description: String { "SHA1 digest: \(hex)" }
  }

  public struct SHA1: HashFunction, Sendable {
    public typealias Digest = SHA1Digest
    public static var blockByteCount: Int { 64 }
    public static var byteCount: Int { 20 }
    private var state = HashState(SD_SHA1)
    public init() {}

    public mutating func update(bufferPointer: UnsafeRawBufferPointer) {
      if !isKnownUniquelyReferenced(&state) { state = HashState(copying: state) }
      sd_hash_update(state.handle, bufferPointer.baseAddress, bufferPointer.count)
    }
    public func finalize() -> SHA1Digest {
      var digest = SHA1Digest()
      withUnsafeMutableBytes(of: &digest.words) { state.finish($0) }
      return digest
    }
  }
}
