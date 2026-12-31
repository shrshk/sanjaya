#if DEBUG
import AppKit

/// `--request-check` types a harmless question in Skyfall's field, and sends it with `--send`. Nobody should be using the Mac.
@MainActor
enum RequestCheck {
    static func run() {
        let sends = CommandLine.arguments.contains("--send")
        Task.detached {
            let began = Date()
            let result = SkyfallRequests.hand(over: "what app is\nin front?", presses: sends)
            let file = FileManager.default.temporaryDirectory.appending(path: "request-check.txt")
            let line = "\(result) after \(Int(Date().timeIntervalSince(began) * 1000)) ms\ndone"
            try? Data(line.utf8).write(to: file, options: .atomic)
            await NSApplication.shared.terminate(nil)
        }
    }
}
#endif
