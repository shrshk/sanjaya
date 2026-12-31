import Foundation

/// Opens the app again after a crash, so that nobody who is away from this Mac is locked out. A second, small copy of the
/// program waits at the other end of a pipe. The app says goodbye there before it quits. When the pipe closes without that, it
/// crashed or was killed.
enum CrashGuard {
    private static let argument = "--watch"
    private static let goodbye = Data("bye".utf8)
    nonisolated(unsafe) private static var end: FileHandle?

    static var isWatcher: Bool { CommandLine.arguments.dropFirst().first == argument }

    @MainActor static func start() {
        guard end == nil, let program = Bundle.main.executableURL else { return }
        let watcher = Process(), pipe = Pipe()
        watcher.executableURL = program
        watcher.arguments = [argument, Bundle.main.bundlePath]
        watcher.standardInput = pipe
        do { try watcher.run() } catch { return }
        // Writing to a watcher that is gone must not end the app.
        _ = fcntl(pipe.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        end = pipe.fileHandleForWriting
    }

    @MainActor static func leave() {
        try? end?.write(contentsOf: goodbye)
        try? end?.close()
        end = nil
    }

    static func watch() -> Never {
        // Apart from the app, so that what ends the app does not end this.
        setsid()
        let started = ContinuousClock.now
        let last = try? FileHandle.standardInput.readToEnd()
        guard last != goodbye, CommandLine.arguments.count > 2 else { exit(0) }
        // An app that crashes right away is tried once a minute and not all the time.
        sleep(.now - started < .seconds(60) ? 60 : 1)
        let open = Process()
        open.executableURL = URL(filePath: "/usr/bin/open")
        open.arguments = ["-g", CommandLine.arguments[2]]
        try? open.run()
        open.waitUntilExit()
        exit(0)
    }
}
