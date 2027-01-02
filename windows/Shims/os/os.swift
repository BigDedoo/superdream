// OSAllocatedUnfairLock over a slim reader/writer lock on Windows and a pthread mutex elsewhere. The only part of `os` the
// game uses. Both start out as zeros, and neither needs to be destroyed.
@_exported import Darwin
#if os(Windows)
import WinSDK
@usableFromInline typealias SystemLock = SRWLOCK
@inline(__always) private func acquire(_ lock: UnsafeMutablePointer<SystemLock>) { AcquireSRWLockExclusive(lock) }
@inline(__always) private func acquireIfFree(_ lock: UnsafeMutablePointer<SystemLock>) -> Bool { TryAcquireSRWLockExclusive(lock) != 0 }
@inline(__always) private func release(_ lock: UnsafeMutablePointer<SystemLock>) { ReleaseSRWLockExclusive(lock) }
#else
@usableFromInline typealias SystemLock = pthread_mutex_t
@inline(__always) private func acquire(_ lock: UnsafeMutablePointer<SystemLock>) { pthread_mutex_lock(lock) }
@inline(__always) private func acquireIfFree(_ lock: UnsafeMutablePointer<SystemLock>) -> Bool { pthread_mutex_trylock(lock) == 0 }
@inline(__always) private func release(_ lock: UnsafeMutablePointer<SystemLock>) { pthread_mutex_unlock(lock) }
#endif

/// The lock word and the state share one stable allocation, as in Apple's type. Copies share the lock.
public struct OSAllocatedUnfairLock<State>: @unchecked Sendable {
  /// ManagedBuffer destroys its header, the state, by itself. Doing it here too would release what the state refers to twice.
  @usableFromInline final class Storage: ManagedBuffer<State, SystemLock> {}
  @usableFromInline let storage: ManagedBuffer<State, SystemLock>

  public init(uncheckedState initialState: State) {
    storage = Storage.create(minimumCapacity: 1) { buffer in
      buffer.withUnsafeMutablePointerToElements { $0.initialize(to: SystemLock()) }
      return initialState
    }
  }

  public func withLockUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R {
    try storage.withUnsafeMutablePointers { state, lock in
      acquire(lock)
      defer { release(lock) }
      return try body(&state.pointee)
    }
  }
  public func withLock<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R {
    try withLockUnchecked(body)
  }
  /// Nil if the lock is taken.
  public func withLockIfAvailable<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R? {
    try storage.withUnsafeMutablePointers { state, lock in
      guard acquireIfFree(lock) else { return nil }
      defer { release(lock) }
      return try body(&state.pointee)
    }
  }
}

extension OSAllocatedUnfairLock where State: Sendable {
  public init(initialState: State) { self.init(uncheckedState: initialState) }
}

extension OSAllocatedUnfairLock where State == Void {
  public init() { self.init(uncheckedState: ()) }
  public func lock() { storage.withUnsafeMutablePointerToElements { acquire($0) } }
  public func unlock() { storage.withUnsafeMutablePointerToElements { release($0) } }
}
