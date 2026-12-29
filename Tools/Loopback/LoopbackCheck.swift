#if DEBUG
import AppKit
import SanjayaVideo

/// `Sanjaya Host --loopback-check`: about 25 seconds of the loopback window, with the numbers in a file.
/// It moves a small square so there is something new in every frame, asks for a keyframe, and changes the resolution
/// and back. macOS undoes the resolution by itself if the app ends early.
/// With `--through-unlock` it only watches the stream while someone locks the Mac and unlocks it again.
/// With `--sleep-display` it also turns the display off and on again, which may lock the Mac.
@MainActor
enum LoopbackCheck {
    static func run(_ host: HostApp) {
        Task {
            let file = FileManager.default.temporaryDirectory.appending(path: "loopback-check.txt")
            var text = ""
            func note(_ line: String) {
                text += line + "\n"
                try? text.write(to: file, atomically: true, encoding: .utf8)
            }
            let square = MovingSquare()
            host.showLoopback()
            guard let display = host.loopback?.display else { return }

            @MainActor func noteLayer() async {
                let counts = await display.layerCounts()
                note(counts.map { "layer: \($0.total) frames, \($0.dropped) dropped, \($0.corrupted) corrupted" } ?? "layer: no counts")
            }

            /// Watches for `seconds`, one line a second.
            @MainActor func watch(_ name: String, seconds: Int) async {
                note("== \(name)")
                for _ in 0..<seconds {
                    let before = display.framesSent
                    try? await Task.sleep(for: .seconds(1))
                    let size = display.size.map { "\($0.width)x\($0.height)" } ?? "none"
                    note("\(host.stream.state) | sent \(display.framesSent - before) at \(size) | \(host.stream.stats.line)")
                }
            }

            if CommandLine.arguments.contains("--through-unlock") {
                await watch("before", seconds: 3)
                note("waiting up to 10 minutes for the Mac to be locked, then as long for it to be unlocked")
                for _ in 0..<600 where !isLocked { try? await Task.sleep(for: .seconds(1)) }
                let wasLocked = isLocked
                for _ in 0..<600 where isLocked { await watch("locked", seconds: 1) }
                await watch(!wasLocked ? "never locked" : isLocked ? "still locked" : "unlocked", seconds: 6)
                await noteLayer()
                note("done")
                NSApplication.shared.terminate(nil)
                return
            }

            await watch("start", seconds: 6)
            await noteLayer()
            host.stream.requestKeyframe()
            await watch("after a keyframe request", seconds: 2)

            let id = CGMainDisplayID()
            if let original = CGDisplayCopyDisplayMode(id),
               let other = (CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode])?.first(where: {
                   $0.isUsableForDesktopGUI() && $0.pixelWidth != original.pixelWidth && $0.width >= 1024
               }) {
                set(id, to: other)
                await watch("resolution \(other.pixelWidth)x\(other.pixelHeight)", seconds: 6)
                set(id, to: original)
                await watch("resolution back to \(original.pixelWidth)x\(original.pixelHeight)", seconds: 6)
            } else {
                note("no second resolution to try")
            }
            if CommandLine.arguments.contains("--sleep-display") {
                command("/usr/bin/pmset", "displaysleepnow")
                await watch("display asleep", seconds: 5)
                command("/usr/bin/caffeinate", "-u", "-t", "2")
                await watch("display awake", seconds: 8)
            }
            square.close()
            await watch("nothing of ours moving", seconds: 3)
            await noteLayer()
            note("\(display.framesSent) frames sent in all")
            note("done")
            NSApplication.shared.terminate(nil)
        }
    }

    private static var isLocked: Bool {
        (CGSessionCopyCurrentDictionary() as? [String: Any])?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    private static func set(_ id: CGDirectDisplayID, to mode: CGDisplayMode) {
        var configuration: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&configuration) == .success else { return }
        CGConfigureDisplayWithDisplayMode(configuration, id, mode, nil)
        CGCompleteDisplayConfiguration(configuration, .forAppOnly)
    }

    private static func command(_ path: String, _ arguments: String...) {
        do {
            try Process.run(URL(filePath: path), arguments: arguments)
        } catch {
            print("could not run \(path): \(error)")
        }
    }
}
#endif
