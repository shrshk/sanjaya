#if DEBUG
import AVFoundation
import SanjayaVideo
import SwiftUI

/// Shows the Mac's own encoded stream, through the same code the phone uses. Capture runs while the window is open.
@MainActor
final class LoopbackWindow: NSObject, NSWindowDelegate {
    let display: FrameDisplay
    private let window: NSWindow
    private let stream: ScreenStream
    private let onClose: () -> Void

    init(stream: ScreenStream, onClose: @escaping () -> Void) {
        self.stream = stream
        self.onClose = onClose
        let layer = AVSampleBufferDisplayLayer()
        display = FrameDisplay(layer)
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 640), styleMask: [.titled, .closable, .resizable],
            backing: .buffered, defer: false)
        super.init()
        window.title = "Sanjaya loopback"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let video = NSView()
        video.layer = layer
        video.wantsLayer = true
        layer.backgroundColor = .black
        let numbers = NSHostingView(rootView: LoopbackNumbers(stream: stream, display: display))
        for view in [video, numbers] {
            view.frame = window.contentView!.bounds
            view.autoresizingMask = [.width, .height]
            window.contentView!.addSubview(view)
        }
        window.center()
    }

    func show() {
        NSApplication.shared.activate()
        window.makeKeyAndOrderFront(nil)
        guard stream.state == .stopped || stream.state == .needsPermission else { return }
        // Left out of the picture, or it would show itself inside itself.
        stream.hiddenWindows = [CGWindowID(window.windowNumber)]
        stream.start { [display, weak stream] frame in
            if !display.show(frame) { Task { @MainActor in stream?.requestKeyframe() } }
        }
    }

    func windowWillClose(_ notification: Notification) {
        stream.stop()
        onClose()
    }
}

private struct LoopbackNumbers: View {
    let stream: ScreenStream
    let display: FrameDisplay
    @State private var shown = 0

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: "\(stream.state)")
            Text(stream.stats.line)
            Text("\(shown) frames sent to the layer in the last second")
        }
        .font(.caption.monospacedDigit())
        .padding(8)
        .background(.black.opacity(0.6), in: .rect(cornerRadius: 6))
        .foregroundStyle(.white)
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task {
            while !Task.isCancelled {
                let before = display.framesSent
                try? await Task.sleep(for: .seconds(1))
                shown = display.framesSent - before
            }
        }
    }
}
#endif
