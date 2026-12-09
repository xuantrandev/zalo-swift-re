import Foundation

/// Reference storage keeps a single lock even when captured by concurrent callbacks.
final class LockedState<State>: @unchecked Sendable {
    private let lock = NSLock()
    private var state: State

    init(initialState: State) { state = initialState }

    func withLock<Result>(_ body: (inout State) throws -> Result) rethrows -> Result {
        lock.lock()
        defer { lock.unlock() }
        return try body(&state)
    }
}

extension MainActor {
    /// Swift 5.7 equivalent for synchronous callbacks dispatched to the main queue.
    /// Never use this to move work from another queue; the precondition enforces isolation.
    static func onMainThread<Result>(_ body: @MainActor () throws -> Result) rethrows -> Result {
        precondition(Thread.isMainThread)
        return try withoutActuallyEscaping(body) { isolated in
            try unsafeBitCast(isolated, to: (() throws -> Result).self)()
        }
    }
}

#if compiler(<5.9)
extension AsyncThrowingStream where Failure == Error {
    static func makeStream() -> (stream: Self, continuation: Continuation) {
        var continuation: Continuation!
        let stream = Self { continuation = $0 }
        return (stream, continuation)
    }
}

#endif
