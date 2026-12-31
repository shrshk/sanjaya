#if os(macOS)
import Foundation

/// Turns requests in another language into English with a helper program (Tools/Translate) that reads and answers in lines.
/// The helper is started when somebody begins to talk and ends when nobody has for a while. It can crash or hang without
/// harm: then there is no translation. All calls belong on one queue, never the main one, because they wait.
public final class Translator {
    private let folder: URL
    private let program: String
    private let patience: Int32
    private var helper: (process: Process, input: Int32, output: Int32)?
    private var unread: [UInt8] = []

    /// `patience` is how many milliseconds an answer may take. Usually it is 50.
    public init?(folder: URL, program: String = "translate", patience: Int32 = 2000) {
        guard FileManager.default.isExecutableFile(atPath: folder.appending(path: program).path) else { return nil }
        self.folder = folder
        self.program = program
        self.patience = patience
    }

    deinit { stop() }

    /// Starts loading the model without waiting for it.
    public func start() {
        if helper?.process.isRunning == true { return }
        stop()
        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = folder.appending(path: program)
        process.arguments = [folder.path]
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Without the last flag, writing to a helper that is gone would end this app.
        let ends = (dup(input.fileHandleForWriting.fileDescriptor), dup(output.fileHandleForReading.fileDescriptor))
        _ = fcntl(ends.0, F_SETFD, FD_CLOEXEC)
        _ = fcntl(ends.1, F_SETFD, FD_CLOEXEC)
        _ = fcntl(ends.0, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch {
            close(ends.0)
            close(ends.1)
            return
        }
        helper = (process, ends.0, ends.1)
    }

    public func stop() {
        guard let helper else { return }
        close(helper.input)
        close(helper.output)
        if helper.process.isRunning { helper.process.terminate() }
        self.helper = nil
        unread = []
        isReady = false
    }

    private var isReady = false

    /// Nil when it could not be translated.
    public func english(for request: String, language: String) -> String? {
        start()
        let line = request.precomposedStringWithCanonicalMapping.split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ")
        let bytes = Array("\(language)\t\(line)\n".utf8)
        guard let helper, isReady || answer() == "ready" else { return failed() }
        isReady = true
        guard write(helper.input, bytes, bytes.count) == bytes.count, let answer = answer() else { return failed() }
        let english = TranslatedRequest.tidied(answer)
        return english.isEmpty ? nil : english
    }

    private func failed() -> String? {
        stop()
        return nil
    }

    private func answer() -> String? {
        guard let output = helper?.output else { return nil }
        let end = DispatchTime.now().uptimeNanoseconds + UInt64(patience) * 1_000_000
        while true {
            if let newline = unread.firstIndex(of: 10) {
                defer { unread.removeFirst(newline + 1) }
                return String(decoding: unread[..<newline], as: UTF8.self)
            }
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < end, unread.count < 10_000 else { return nil }
            var wanted = pollfd(fd: output, events: Int16(POLLIN), revents: 0)
            guard poll(&wanted, 1, Int32((end - now) / 1_000_000) + 1) > 0 else { return nil }
            var part = [UInt8](repeating: 0, count: 1024)
            let count = read(output, &part, part.count)
            guard count > 0 else { return nil }
            unread += part[..<count]
        }
    }
}
#endif
