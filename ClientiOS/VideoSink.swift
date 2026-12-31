import AVFoundation
import SanjayaProtocol
import SanjayaTransport
import SanjayaVideo

/// Takes the session's messages on the connection's queue and puts frames straight on the screen.
final class VideoSink: @unchecked Sendable {
    struct Numbers: Equatable {
        var framesPerSecond = 0
        var megabits = 0.0
        /// Capture on the Mac to the display layer here. Decoding and the next screen refresh come on top.
        var delay: Double?
        var roundTrip: Double?
    }

    @MainActor let layer: AVSampleBufferDisplayLayer
    private let display: FrameDisplay
    private let lock = NSLock()
    private var link: Link?
    private var receiver = VideoReceiver()
    private var clock = ClockOffset()
    private var lastAsk = 0.0
    private var delays: [Double] = []
    private var bytes = 0
    private var frames = 0
    /// Called on the connection's queue when the picture's size may have changed.
    @MainActor var onSize: (@Sendable () -> Void)? {
        get { lock.withLock { sizeChanged } }
        set { lock.withLock { sizeChanged = newValue } }
    }
    private var sizeChanged: (@Sendable () -> Void)?

    @MainActor init() {
        layer = AVSampleBufferDisplayLayer()
        display = FrameDisplay(layer)
    }

    var size: CGSize? { display.size.map { CGSize(width: Int($0.width), height: Int($0.height)) } }

    func begin(_ link: Link) {
        lock.withLock {
            self.link = link
            receiver = VideoReceiver()
            clock = ClockOffset()
        }
    }

    func take(_ message: Message) {
        lock.withLock {
            let now = DispatchTime.now().uptimeNanoseconds
            switch message {
            case .videoConfig(let config): _ = receiver.take(config)
            case .videoFrame(let frame):
                link?.send(.frameArrived(number: frame.number))
                guard let picture = receiver.frame(frame) else { return }
                if display.show(picture) {
                    if frame.isKeyframe { sizeChanged?() }
                    frames += 1
                    bytes += frame.units.count
                    if let age = clock.age(of: frame.captured, now: now) { delays.append(age) }
                } else if CACurrentMediaTime() - lastAsk > 0.25 {
                    lastAsk = CACurrentMediaTime()
                    link?.send(.keyframeRequest(.decodeError))
                }
            case .pong(_, let sent, let received, let replied):
                clock.add(sent: sent, received: received, replied: replied, arrived: now)
            default: break
            }
        }
    }

    /// For the demo.
    func show(_ picture: CVPixelBuffer) {
        let old = size
        display.show(picture)
        if size != old { lock.withLock { sizeChanged }?() }
    }

    /// Since the last call, which should be a second ago.
    func takeNumbers() -> Numbers {
        lock.withLock {
            defer { (frames, bytes, delays) = (0, 0, []) }
            return Numbers(
                framesPerSecond: frames, megabits: Double(bytes) * 8 / 1_000_000,
                delay: delays.isEmpty ? nil : delays.sorted()[delays.count / 2], roundTrip: clock.roundTripMilliseconds)
        }
    }
}
