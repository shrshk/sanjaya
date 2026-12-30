#if DEBUG
import AppKit
import SanjayaProtocol

/// `Sanjaya Host --text-size-check`: every text size and back, about 15 seconds, with the results in a file.
@MainActor
enum TextSizeCheck {
    static func run() {
        Task {
            let file = FileManager.default.temporaryDirectory.appending(path: "text-size-check.txt")
            var text = ""
            func note(_ line: String) {
                text += line + "\n"
                try? text.write(to: file, atomically: true, encoding: .utf8)
            }
            let sizer = TextSizer()
            let start = await WindowFrames.all()
            for size in [TextSize.normal, .large, .larger, .large, .normal] {
                sizer.set(size)
                await sizer.settled()
                try? await Task.sleep(for: .seconds(1))
                let now = await WindowFrames.all()
                let elsewhere = start.filter { now[$0.key] != $0.value }.count
                let mode = CGDisplayCopyDisplayMode(CGMainDisplayID())
                note("\(size): \(mode?.width ?? 0)x\(mode?.height ?? 0) points, \(mode?.pixelWidth ?? 0) pixels wide, "
                    + "\(elsewhere) of \(start.count) windows not where they started")
            }
            note("done")
            NSApplication.shared.terminate(nil)
        }
    }
}
#endif
