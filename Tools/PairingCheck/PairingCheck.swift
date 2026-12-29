#if DEBUG
import Foundation

/// `--print-pairing` opens pairing and writes the code's text to a file, for a simulator, which has no camera.
@MainActor
enum PairingCheck {
    static func run(_ session: HostSession) {
        Task {
            while session.port == nil { try? await Task.sleep(for: .milliseconds(100)) }
            let file = FileManager.default.temporaryDirectory.appending(path: "sanjaya-pairing.txt")
            try? Data((session.openPairing() ?? "").utf8).write(to: file, options: .atomic)
        }
    }
}
#endif
