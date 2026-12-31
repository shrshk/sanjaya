import os

/// Something to call that one thread sets and another calls.
public final class SharedCallback: Sendable {
    /// Never keep a bare closure in a lock like this one. Swift wraps it again each time it is read, and after some ten
    /// thousand reads calling it overflows the stack.
    private struct Box: Sendable { let call: @Sendable () -> Void }
    private let stored = OSAllocatedUnfairLock<Box?>(initialState: nil)

    public init() {}

    public func set(_ call: (@Sendable () -> Void)?) {
        let box = call.map { Box(call: $0) }
        stored.withLock { $0 = box }
    }

    public func callAsFunction() { stored.withLock { $0 }?.call() }
}
