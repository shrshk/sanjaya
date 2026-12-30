import AppKit
import Observation
import SanjayaVideo
@preconcurrency import ScreenCaptureKit
import os

/// Captures the main display and encodes it, and starts over after display sleep, a resolution change or an error.
@MainActor @Observable
final class ScreenStream {
    enum State: Equatable {
        case stopped
        case starting
        case streaming(width: Int, height: Int)
        case displayAsleep
        case retrying(String)
        case needsPermission
    }

    private(set) var state = State.stopped
    private(set) var stats = StreamStats()
    var settings = VideoEncoderSettings(width: 0, height: 0)
    /// Windows left out of the picture, such as one that shows this same stream.
    @ObservationIgnored var hiddenWindows: Set<CGWindowID> = []

    /// The space the viewer has, in pixels. Nil is the display's full size.
    @ObservationIgnored private var space: (width: Int, height: Int)?
    @ObservationIgnored private var viewerDrawsCursor = false
    @ObservationIgnored private var gate: FrameGate?
    @ObservationIgnored private var configuration = SCStreamConfiguration()
    @ObservationIgnored private var onFrame: (@Sendable (EncodedFrame) -> Void)?
    @ObservationIgnored private var stream: SCStream?
    /// Gets what to call when the gate may have opened, each time that changes.
    @ObservationIgnored var onOutput: (((@Sendable () -> Void)?) -> Void)?
    @ObservationIgnored private var output: CaptureOutput? {
        didSet {
            guard let output else {
                onOutput?(nil)
                return
            }
            onOutput?({ output.encodeWaiting() })
        }
    }
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var statsTimer: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var displaySize = CGSize.zero
    private let log = Logger(subsystem: "com.shrshk.sanjaya", category: "stream")

    /// `onFrame` runs on an encoder thread. While `gate` is closed, only the newest picture is kept.
    func start(gate: FrameGate? = nil, onFrame: @escaping @Sendable (EncodedFrame) -> Void) {
        self.onFrame = onFrame
        self.gate = gate
        space = nil
        viewerDrawsCursor = false
        if observers.isEmpty { watchDisplay() }
        restart(because: "start")
    }

    func stop() {
        onFrame = nil
        let workspace = NSWorkspace.shared.notificationCenter
        for observer in observers {
            workspace.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        replaceWork(state: .stopped) { _ in }
    }

    /// Also works while nothing on the screen moves: the last picture is encoded again.
    func requestKeyframe() { output?.requestKeyframe() }

    /// Changes the picture's size, and whether the pointer is in it, without starting over.
    func fit(_ space: (width: Int, height: Int), viewerDrawsCursor: Bool) {
        self.space = space
        self.viewerDrawsCursor = viewerDrawsCursor
        guard let stream, let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { return }
        let before = (configuration.width, configuration.height, configuration.showsCursor)
        shape(mode)
        guard before != (configuration.width, configuration.height, configuration.showsCursor) else { return }
        log.info("picture is now \(self.configuration.width)x\(self.configuration.height)")
        if case .streaming = state { state = .streaming(width: configuration.width, height: configuration.height) }
        stream.updateConfiguration(configuration) { [weak self] error in
            guard let code = (error as NSError?)?.code else { return }
            Task { @MainActor in self?.restart(because: "the new size was refused, \(code)") }
        }
    }

    private func shape(_ mode: CGDisplayMode) {
        let size = pictureSize(ofScreen: (mode.pixelWidth, mode.pixelHeight), in: space)
        configuration.width = size.width
        configuration.height = size.height
        configuration.showsCursor = !viewerDrawsCursor
    }

    // MARK: Starting over

    private func restart(because reason: String) {
        guard onFrame != nil else { return }
        log.info("starting capture: \(reason, privacy: .public)")
        replaceWork(state: .starting) { stream in
            var delay = 1
            while !Task.isCancelled {
                do {
                    try await stream.open()
                    return
                } catch is CancellationError {
                    return
                } catch {
                    guard CGPreflightScreenCaptureAccess() else {
                        stream.state = .needsPermission
                        return
                    }
                    let error = error as NSError
                    stream.log.error("capture failed: \(error.domain, privacy: .public) \(error.code), again in \(delay) s")
                    stream.state = .retrying("\(error.domain) \(error.code)")
                    try? await Task.sleep(for: .seconds(delay))
                    delay = min(delay * 2, 15)
                }
            }
        }
    }

    /// Ends what is running, in order, then runs `next`. Only the newest caller's work goes on.
    private func replaceWork(state new: State, then next: @escaping @MainActor (ScreenStream) async -> Void) {
        let previous = work
        previous?.cancel()
        state = new
        work = Task { [weak self] in
            await previous?.value
            await self?.close()
            guard let self, !Task.isCancelled else { return }
            await next(self)
        }
    }

    private func open() async throws {
        guard CGPreflightScreenCaptureAccess() else {
            state = .needsPermission
            return
        }
        let clock = ContinuousClock()
        let began = clock.now
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let listed = clock.now
        try Task.checkCancellation()
        let id = CGMainDisplayID()
        guard let display = content.displays.first(where: { $0.displayID == id }), let mode = CGDisplayCopyDisplayMode(id) else {
            throw SCStreamError(.noDisplayList)
        }
        displaySize = CGSize(width: mode.pixelWidth, height: mode.pixelHeight)

        guard let onFrame else { return }
        let output = CaptureOutput(settings, gate: gate, onFrame: onFrame) { [weak self] ended, error in
            Task { @MainActor in self?.captureEnded(ended, error) }
        }
        configuration = SCStreamConfiguration()
        shape(mode)
        // Asking for 1/60 s loses frames on a 60 Hz display. Zero is every refresh. Only faster displays need the limit.
        configuration.minimumFrameInterval = mode.refreshRate > 61 ? CMTime(value: 1, timescale: 60) : .zero
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        // Two in the encoder, one that waits, one kept for keyframes on request, and some for the system.
        configuration.queueDepth = 6
        let hidden = content.windows.filter { hiddenWindows.contains($0.windowID) }
        let stream = SCStream(
            filter: SCContentFilter(display: display, excludingWindows: hidden), configuration: configuration, delegate: output)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        try await stream.startCapture()
        log.info("capture started: listing took \(listed - began, privacy: .public), starting \(clock.now - listed, privacy: .public)")
        self.stream = stream
        self.output = output
        try Task.checkCancellation()
        // The viewer may have told its size while the capture was starting.
        fit(space ?? (mode.pixelWidth, mode.pixelHeight), viewerDrawsCursor: viewerDrawsCursor)
        state = .streaming(width: configuration.width, height: configuration.height)
        reportStats(of: output)
        // The display may have changed while the capture was starting.
        displayMayHaveChanged()
    }

    private func close() async {
        statsTimer?.cancel()
        statsTimer = nil
        stats = StreamStats()
        output?.retire()
        output = nil
        guard let stream else { return }
        self.stream = nil
        do {
            try await stream.stopCapture()
        } catch {
            // The system had already ended it, for example when the display went away.
            log.info("capture was already stopped: \((error as NSError).code)")
        }
    }

    private func captureEnded(_ ended: CaptureOutput, _ error: NSError) {
        guard ended === output else { return }
        if error.domain == SCStreamErrorDomain, error.code == SCStreamError.userStopped.rawValue {
            log.info("the user stopped the capture from the menu bar")
            stop()
        } else {
            restart(because: "\(error.domain) \(error.code)")
        }
    }

    // MARK: Display changes

    private func watchDisplay() {
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            workspace.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.log.info("display asleep")
                    self?.replaceWork(state: .displayAsleep) { _ in }
                }
            },
            workspace.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.restart(because: "display awake") }
            },
            NotificationCenter.default.addObserver(
                forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.displayMayHaveChanged() }
            },
        ]
    }

    /// The notification also comes for changes that do not matter here, such as the Dock moving.
    private func displayMayHaveChanged() {
        guard case .streaming = state, let mode = CGDisplayCopyDisplayMode(CGMainDisplayID()) else { return }
        let size = CGSize(width: mode.pixelWidth, height: mode.pixelHeight)
        if size != displaySize { restart(because: "display is now \(mode.pixelWidth)x\(mode.pixelHeight)") }
    }

    // MARK: Numbers

    private func reportStats(of output: CaptureOutput) {
        let clock = ContinuousClock()
        var last = clock.now
        statsTimer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled else { return }
                let now = clock.now
                stats = StreamStats(output.takeCounts(), delays: gate?.takeDelays() ?? [], over: now - last)
                last = now
                log.info("\(self.stats.line, privacy: .public)")
            }
        }
    }
}

struct StreamStats: Equatable {
    var framesPerSecond = 0.0
    var megabitsPerSecond = 0.0
    var encode: LatencySummary?
    var dropped = 0
    /// From capture until the viewer's answer was back.
    var answer: LatencySummary?

    init() {}

    init(_ counts: VideoEncoder.Counts, delays: [Double], over time: Duration) {
        answer = LatencySummary(delays)
        let seconds = time / .seconds(1)
        framesPerSecond = Double(counts.milliseconds.count) / seconds
        megabitsPerSecond = Double(counts.bytes) * 8 / seconds / 1_000_000
        encode = LatencySummary(counts.milliseconds)
        dropped = counts.dropped
    }

    var line: String {
        let encode = encode.map { String(format: "encode p50 %.1f p95 %.1f ms", $0.p50, $0.p95) } ?? "nothing moved"
        return String(format: "%.0f fps, %.1f Mbps, ", framesPerSecond, megabitsPerSecond) + encode + ", dropped \(dropped)"
            + (answer.map { String(format: ", capture to answer p50 %.0f p95 %.0f max %.0f ms", $0.p50, $0.p95, $0.max) } ?? "")
    }
}

/// Runs on its own queue: takes pictures from ScreenCaptureKit and hands them to the encoder as soon as there is room.
private final class CaptureOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "sanjaya.capture", qos: .userInteractive)
    private let settings: VideoEncoderSettings
    private let gate: FrameGate?
    private let onFrame: @Sendable (EncodedFrame) -> Void
    private let onEnd: @Sendable (CaptureOutput, NSError) -> Void
    // Only touched on `queue`.
    private var encoder: VideoEncoder?
    private var size = (width: 0, height: 0)
    private var counts = VideoEncoder.Counts()
    private var waiting: (picture: CVPixelBuffer, time: CMTime)?
    private var lastPicture: CVPixelBuffer?
    private var lastTime = CMTime.invalid
    private var retired = false
    /// How often the picture that stands still has been encoded again.
    private var repeats = 0

    init(
        _ settings: VideoEncoderSettings, gate: FrameGate?, onFrame: @escaping @Sendable (EncodedFrame) -> Void,
        onEnd: @escaping @Sendable (CaptureOutput, NSError) -> Void
    ) {
        self.settings = settings
        self.gate = gate
        self.onFrame = onFrame
        self.onEnd = onEnd
    }

    func takeCounts() -> VideoEncoder.Counts {
        queue.sync {
            defer { counts = VideoEncoder.Counts() }
            collectCounts()
            return counts
        }
    }

    private func collectCounts() {
        guard let new = encoder?.takeCounts() else { return }
        counts.milliseconds += new.milliseconds
        counts.bytes += new.bytes
        counts.dropped += new.dropped
    }

    func requestKeyframe() {
        queue.async { [self] in
            encoder?.requestKeyframe()
            // On a still screen no new picture would come to carry it.
            if waiting == nil, let lastPicture { encode(lastPicture, at: CMClockGetTime(CMClockGetHostTimeClock())) }
        }
    }

    func encodeWaiting() {
        queue.async { [self] in
            guard let next = waiting else { return }
            waiting = nil
            encode(next.picture, at: next.time)
        }
    }

    /// No frame leaves after this returns, except those already in the encoder.
    func retire() {
        queue.sync {
            retired = true
            lastPicture = nil
            waiting = nil
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let picture = sample.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue
        else { return }
        lastPicture = picture
        repeats = 0
        // The sample's own time is when the Mac's display shows it, which can still be to come. Delays count from here.
        encode(picture, at: CMClockGetTime(CMClockGetHostTimeClock()))
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { onEnd(self, error as NSError) }

    /// Encodes `picture`, or keeps it in place of the one that waits.
    private func encode(_ picture: CVPixelBuffer, at time: CMTime) {
        guard !retired, !lastTime.isValid || time > lastTime else { return }
        waiting = nil
        do {
            let encoder = try encoder(for: picture)
            if let gate { try encoder.setBitrate(gate.bitsPerSecond) }
            if gate?.isOpen ?? true, try encoder.encode(picture, at: time) {
                lastTime = time
                sharpenLater()
            } else {
                waiting = (picture, time)
            }
        } catch {
            retired = true
            onEnd(self, NSError(domain: "VideoToolbox", code: Int((error as? VideoError)?.status ?? 0)))
        }
    }

    /// Frames are kept small so they arrive soon, which leaves a sudden change a little soft. macOS sends nothing more once
    /// the screen stands still, so the same picture goes out again until there is nothing left to improve.
    private func sharpenLater() {
        let time = lastTime
        guard repeats < 12 else { return }
        queue.asyncAfter(deadline: .now() + (repeats == 0 ? 0.05 : 0.03)) { [weak self] in
            guard let self, time == lastTime, waiting == nil, let lastPicture else { return }
            guard gate?.isIdle ?? true else { return sharpenLater() }
            repeats += 1
            encode(lastPicture, at: CMClockGetTime(CMClockGetHostTimeClock()))
        }
    }

    /// A new encoder whenever the picture's size changes. Its first frame is a keyframe.
    private func encoder(for picture: CVPixelBuffer) throws -> VideoEncoder {
        let new = (width: CVPixelBufferGetWidth(picture), height: CVPixelBufferGetHeight(picture))
        if let encoder, new == size { return encoder }
        // The old one's frames must all be out before the first of the new one.
        encoder?.finish()
        collectCounts()
        var settings = settings
        (settings.width, settings.height) = new
        let made = try VideoEncoder(settings) { [weak self, onFrame] frame in
            onFrame(frame)
            self?.encodeWaiting()
        }
        encoder = made
        size = new
        return made
    }
}
