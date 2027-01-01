// The C interface comes from CompressionNative. Foundation's NSData methods live here, since Windows lacks them.
@_exported import CompressionNative
@_exported import Darwin
import Foundation

extension NSData {
  public enum CompressionAlgorithm: Int, Sendable {
    case lzfse = 0
    case zlib = 3

    fileprivate var native: compression_algorithm { self == .lzfse ? COMPRESSION_LZFSE : COMPRESSION_ZLIB }
  }

  public func compressed(using algorithm: CompressionAlgorithm) throws -> NSData {
    try converted(COMPRESSION_STREAM_ENCODE, algorithm, CocoaError(CocoaError.Code(rawValue: 5376)))
  }
  public func decompressed(using algorithm: CompressionAlgorithm) throws -> NSData {
    try converted(COMPRESSION_STREAM_DECODE, algorithm, CocoaError(CocoaError.Code(rawValue: 5377)))
  }

  private func converted(_ operation: compression_stream_operation, _ algorithm: CompressionAlgorithm, _ failure: CocoaError) throws -> NSData {
    let chunk = 1 << 18
    let room = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
    defer { room.deallocate() }
    var stream = compression_stream(dst_ptr: room, dst_size: chunk, src_ptr: room, src_size: 0, state: nil)
    guard compression_stream_init(&stream, operation, algorithm.native) == COMPRESSION_STATUS_OK else { throw failure }
    defer { compression_stream_destroy(&stream) }
    if length > 0 { stream.src_ptr = bytes.assumingMemoryBound(to: UInt8.self) }
    stream.src_size = length
    let result = NSMutableData()
    while true {
      stream.dst_ptr = room
      stream.dst_size = chunk
      let status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
      guard status != COMPRESSION_STATUS_ERROR else { throw failure }
      result.append(room, length: chunk - stream.dst_size)
      if status == COMPRESSION_STATUS_END { return result }
    }
  }
}
