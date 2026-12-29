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

    @ObservationIgnored private var onFrame: (@Sendable (EncodedFrame) -> Void)?
    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var output: CaptureOutput?
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var statsTimer: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var displaySize = CGSize.zero
    private let log = Logger(subsystem: "com.shrshk.sanjaya", category: "stream")

    /// `onFrame` runs on an encoder thread.
    func start(onFrame: @escaping @Sendable (EncodedFrame) -> Void) {
        self.onFrame = onFrame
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
        settings.width = mode.pixelWidth
        settings.height = mode.pixelHeight

        guard let onFrame else { return }
        let output = CaptureOutput(encoder: try VideoEncoder(settings, onFrame: onFrame)) { [weak self] ended, error in
            Task { @MainActor in self?.captureEnded(ended, error) }
        }
        let configuration = SCStreamConfiguration()
        configuration.width = mode.pixelWidth
        configuration.height = mode.pixelHeight
        // Asking for 1/60 s loses frames on a 60 Hz display. Zero is every refresh. Only faster displays need the limit.
        configuration.minimumFrameInterval = mode.refreshRate > 61 ? CMTime(value: 1, timescale: 60) : .zero
        configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        configuration.showsCursor = true
        // Three in the encoder, one kept for keyframes on request, and some for the system.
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
        state = .streaming(width: mode.pixelWidth, height: mode.pixelHeight)
        reportStats(of: output)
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
                stats = StreamStats(output.takeCounts(), over: now - last)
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

    init() {}

    init(_ counts: VideoEncoder.Counts, over time: Duration) {
        let seconds = time / .seconds(1)
        framesPerSecond = Double(counts.milliseconds.count) / seconds
        megabitsPerSecond = Double(counts.bytes) * 8 / seconds / 1_000_000
        encode = LatencySummary(counts.milliseconds)
        dropped = counts.dropped
    }

    var line: String {
        let encode = encode.map { String(format: "encode p50 %.1f p95 %.1f ms", $0.p50, $0.p95) } ?? "nothing moved"
        return String(format: "%.0f fps, %.1f Mbps, ", framesPerSecond, megabitsPerSecond) + encode + ", dropped \(dropped)"
    }
}

/// Runs on its own queue: takes frames from ScreenCaptureKit and hands them straight to the encoder.
private final class CaptureOutput: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    let queue = DispatchQueue(label: "sanjaya.capture", qos: .userInteractive)
    private let encoder: VideoEncoder
    private let onEnd: @Sendable (CaptureOutput, NSError) -> Void
    // Only touched on `queue`.
    private var lastPicture: CVPixelBuffer?
    private var lastTime = CMTime.invalid
    private var retired = false

    init(encoder: VideoEncoder, onEnd: @escaping @Sendable (CaptureOutput, NSError) -> Void) {
        self.encoder = encoder
        self.onEnd = onEnd
    }

    func takeCounts() -> VideoEncoder.Counts { encoder.takeCounts() }

    func requestKeyframe() {
        queue.async { [self] in
            encoder.requestKeyframe()
            // On a still screen no new picture would come to carry it.
            if let lastPicture { encode(lastPicture, at: CMClockGetTime(CMClockGetHostTimeClock())) }
        }
    }

    /// No frame leaves after this returns, except those already in the encoder.
    func retire() {
        queue.sync {
            retired = true
            lastPicture = nil
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let picture = sample.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue
        else { return }
        lastPicture = picture
        encode(picture, at: sample.presentationTimeStamp)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { onEnd(self, error as NSError) }

    private func encode(_ picture: CVPixelBuffer, at time: CMTime) {
        guard !retired, !lastTime.isValid || time > lastTime else { return }
        lastTime = time
        do {
            try encoder.encode(picture, at: time)
        } catch {
            retired = true
            onEnd(self, NSError(domain: "VideoToolbox", code: Int((error as? VideoError)?.status ?? 0)))
        }
    }
}
