// The file calls of the graphics installer. These declarations shadow ucrt's and the Darwin shim's inside this module.
// They keep 64-bit sizes, file identity, link count and change time, and never follow a link where iOS does not.
import CartridgeNative
import Darwin
import Foundation

typealias dev_t = UInt64
typealias ino_t = UInt64

struct timespec_node { var tv_sec = 0, tv_nsec = 0 }

struct stat {
  var st_dev: dev_t = 0, st_ino: ino_t = 0, st_size: Int64 = 0
  var st_nlink: UInt32 = 0, st_mode: mode_t = 0
  var st_mtimespec = timespec_node(), st_ctimespec = timespec_node()

  init() {}
  init(_ n: sdc_node) {
    (st_dev, st_ino, st_size, st_nlink, st_mode) = (n.device, n.identity, n.size, n.links, n.mode)
    st_mtimespec = Self.time(n.modified)
    st_ctimespec = Self.time(n.changed)
  }
  private static func time(_ ticks: Int64) -> timespec_node {
    timespec_node(tv_sec: Int(ticks / 10_000_000), tv_nsec: Int(ticks % 10_000_000) * 100)
  }
}

let S_IFLNK: mode_t = 0o120000
let O_NOFOLLOW = Int32(SDC_NOFOLLOW)
let O_NOFOLLOW_ANY = Int32(SDC_NOFOLLOW_ANY)
let O_NONBLOCK = Int32(SDC_NONBLOCK)
let RENAME_EXCL = 4

func lstat(_ path: String, _ info: inout stat) -> Int32 {
  var node = sdc_node()
  let result = sdc_lstat(path, &node)
  if result == 0 { info = stat(node) }
  return result
}

/// Foundation takes ownership of a descriptor on Windows, so the installer asks its FileHandle instead.
func fstat(_ file: FileHandle, _ info: inout stat) -> Int32 {
  var node = sdc_node()
  let result = sdc_hstat(file._handle, &node)
  if result == 0 { info = stat(node) }
  return result
}

// The signatures must equal the Darwin shim's, otherwise Swift overloads instead of shadowing.
func open(_ path: String, _ flags: Int32) -> Int32 { sdc_open(path, flags) }
func open(_ path: String, _ flags: Int32, _ mode: mode_t) -> Int32 { sdc_open(path, flags) }
func open(_ path: UnsafePointer<CChar>, _ flags: Int32) -> Int32 { sdc_open(path, flags) }
@discardableResult func unlink(_ path: String) -> Int32 { sdc_unlink(path) }
func realpath(_ path: String, _: UnsafeMutablePointer<CChar>?) -> UnsafeMutablePointer<CChar>? { sdc_realpath(path) }
func renamex_np(_ from: String, _ to: String, _ flags: UInt32) -> Int32 {
  sdc_rename(from, to, flags & UInt32(RENAME_EXCL) != 0 ? 1 : 0)
}
/// NTFS cannot clone. Callers copy instead.
func clonefile(_ from: String, _ to: String, _ flags: UInt32) -> Int32 { -1 }

enum Curve25519 {
  enum Signing {
    struct PublicKey {
      private let key: [UInt8]
      init(rawRepresentation: Data) throws {
        guard rawRepresentation.count == 32 else { throw CocoaError(.coderInvalidValue) }
        key = Array(rawRepresentation)
      }
      func isValidSignature(_ signature: Data, for data: Data) -> Bool {
        guard signature.count == 64 else { return false }
        return data.withUnsafeBytes { sdc_ed25519_verify(Array(signature), $0.bindMemory(to: UInt8.self).baseAddress, Int64($0.count), key) } == 1
      }
    }
  }
}
