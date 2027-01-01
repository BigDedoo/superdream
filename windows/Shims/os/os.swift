// OSAllocatedUnfairLock over a slim reader/writer lock. The only part of `os` the game uses.
@_exported import Darwin
import WinSDK

/// The lock word and the state share one stable allocation, as in Apple's type. Copies share the lock.
public struct OSAllocatedUnfairLock<State>: @unchecked Sendable {
  @usableFromInline final class Storage: ManagedBuffer<State, SRWLOCK> {
    deinit { _ = withUnsafeMutablePointerToHeader { $0.deinitialize(count: 1) } }
  }
  @usableFromInline let storage: ManagedBuffer<State, SRWLOCK>

  public init(uncheckedState initialState: State) {
    storage = Storage.create(minimumCapacity: 1) { buffer in
      buffer.withUnsafeMutablePointerToElements { $0.initialize(to: SRWLOCK()) }
      return initialState
    }
  }

  public func withLockUnchecked<R>(_ body: (inout State) throws -> R) rethrows -> R {
    try storage.withUnsafeMutablePointers { state, lock in
      AcquireSRWLockExclusive(lock)
      defer { ReleaseSRWLockExclusive(lock) }
      return try body(&state.pointee)
    }
  }
  public func withLock<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R {
    try withLockUnchecked(body)
  }
  /// Nil if the lock is taken.
  public func withLockIfAvailable<R: Sendable>(_ body: @Sendable (inout State) throws -> R) rethrows -> R? {
    try storage.withUnsafeMutablePointers { state, lock in
      guard TryAcquireSRWLockExclusive(lock) != 0 else { return nil }
      defer { ReleaseSRWLockExclusive(lock) }
      return try body(&state.pointee)
    }
  }
}

extension OSAllocatedUnfairLock where State: Sendable {
  public init(initialState: State) { self.init(uncheckedState: initialState) }
}

extension OSAllocatedUnfairLock where State == Void {
  public init() { self.init(uncheckedState: ()) }
  public func lock() { storage.withUnsafeMutablePointerToElements { AcquireSRWLockExclusive($0) } }
  public func unlock() { storage.withUnsafeMutablePointerToElements { ReleaseSRWLockExclusive($0) } }
}
