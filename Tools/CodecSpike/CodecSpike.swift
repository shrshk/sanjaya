#if DEBUG
import AppKit
import SanjayaVideo
@preconcurrency import ScreenCaptureKit
import VideoToolbox

/// Phase 0, spike A: H.264 against HEVC for encode time and picture quality.
///
///     Sanjaya Host --codec-spike drawn     frames drawn here, no permission needed
///     Sanjaya Host --codec-spike screen    the main display through SCStream, covered by a page of scrolling text
///     Sanjaya Host --codec-spike rate      frames a second SCStream delivers, by setting. Counts only, keeps no picture
///
/// The report goes to standard output and to codec-spike-<mode>.txt in the temporary folder, with one .mov per run.
enum CodecSpike {
    enum Mode: String { case drawn, screen, rate }

    static let framesPerSecond = 60
    static let framesPerRun = 300

    static let runs: [EncoderSettings] = [10, 15, 20].flatMap { megabits in
        [kCMVideoCodecType_H264, kCMVideoCodecType_HEVC].map {
            EncoderSettings(codec: $0, megabits: megabits, lowLatency: true)
        }
    } + [kCMVideoCodecType_H264, kCMVideoCodecType_HEVC].map {
        EncoderSettings(codec: $0, megabits: 20, lowLatency: false)
    }

    static var requestedMode: Mode? {
        let arguments = CommandLine.arguments
        guard let flag = arguments.firstIndex(of: "--codec-spike"), flag + 1 < arguments.count else { return nil }
        return Mode(rawValue: arguments[flag + 1])
    }

    @MainActor static func run(_ mode: Mode) -> Never {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        Task { @MainActor in
            let report = Report(mode: mode)
            do {
                switch mode {
                case .drawn: try await runDrawn(report)
                case .screen: try await runScreen(report)
                case .rate: try await runRate(report)
                }
                report.line("done")
                exit(0)
            } catch {
                report.line("failed: \(error)")
                exit(1)
            }
        }
        application.run()
        exit(0)
    }

    // MARK: Drawn frames

    @MainActor private static func runDrawn(_ report: Report) async throws {
        let page = DesktopPage(width: 2940, height: 1912)
        let frames = try page.frames()
        report.line("drawn frames, \(page.width)x\(page.height), \(framesPerSecond) fps, \(framesPerRun) frames a run")
        report.header()
        for settings in runs {
            let result = try await encodeDrawn(frames, page: page, settings: settings)
            try await report.add(settings, result)
        }
    }

    private static func encodeDrawn(
        _ frames: [Frame], page: DesktopPage, settings: EncoderSettings
    ) async throws -> EncodeRun {
        let encoder: SpikeEncoder
        do {
            encoder = try SpikeEncoder(width: page.width, height: page.height, settings: settings)
        } catch let error as SpikeError {
            return EncodeRun(refused: error)
        }
        let clock = ContinuousClock()
        let start = clock.now
        for index in 0..<framesPerRun {
            try await clock.sleep(until: start + .nanoseconds(index * 1_000_000_000 / framesPerSecond))
            let frame = frames[index % frames.count]
            let time = CMTime(value: CMTimeValue(index), timescale: CMTimeScale(framesPerSecond))
            // Compare a frame every half second with what it looked like before encoding.
            encoder.encode(frame.buffer, at: time, keepForComparison: index % 30 == 29)
        }
        return try encoder.finish()
    }

    // MARK: Capture rate

    @MainActor private static func runRate(_ report: Report) async throws {
        guard CGPreflightScreenCaptureAccess() else { throw SpikeError.needsScreenRecording }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }),
              let mode = CGDisplayCopyDisplayMode(display.displayID)
        else { throw SpikeError.noDisplay }
        let mover = MovingSquare()
        defer { mover.close() }
        report.line("| Frame interval | Queue | Complete fps | Gap p50 / p95 / max ms | Other statuses |")
        report.line("|---|---|---|---|---|")
        let intervals: [(String, CMTime)] = [
            ("1/60", CMTime(value: 1, timescale: 60)), ("1/120", CMTime(value: 1, timescale: 120)), ("0", .zero),
        ]
        for (name, interval) in intervals {
            for queue in [4, 8] {
                let configuration = SCStreamConfiguration()
                configuration.width = mode.pixelWidth
                configuration.height = mode.pixelHeight
                configuration.minimumFrameInterval = interval
                configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
                configuration.queueDepth = queue
                let counter = FrameCounter()
                let filter = SCContentFilter(display: display, excludingWindows: [])
                let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
                try stream.addStreamOutput(counter, type: .screen, sampleHandlerQueue: counter.queue)
                try await stream.startCapture()
                try await Task.sleep(for: .seconds(4))
                try await stream.stopCapture()
                report.line("| \(name) | \(queue) | \(counter.summary()) |")
            }
        }
    }

    // MARK: The real screen

    @MainActor private static func runScreen(_ report: Report) async throws {
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw SpikeError.needsScreenRecording
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }),
              let mode = CGDisplayCopyDisplayMode(display.displayID)
        else { throw SpikeError.noDisplay }

        // Covers the screen, so there is motion to encode and nothing personal in the recording.
        let cover = ScrollingCover(pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight)
        defer { cover.close() }
        try await Task.sleep(for: .seconds(1))

        report.line("SCStream, \(mode.pixelWidth)x\(mode.pixelHeight), \(framesPerSecond) fps, 5 s a run")
        report.header()
        for settings in runs {
            let encoder: SpikeEncoder
            do {
                encoder = try SpikeEncoder(width: mode.pixelWidth, height: mode.pixelHeight, settings: settings)
            } catch let error as SpikeError {
                try await report.add(settings, EncodeRun(refused: error))
                continue
            }
            let configuration = SCStreamConfiguration()
            configuration.width = mode.pixelWidth
            configuration.height = mode.pixelHeight
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(framesPerSecond))
            configuration.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
            configuration.showsCursor = true
            configuration.queueDepth = 4
            let output = StreamOutput(encoder: encoder)
            let filter = SCContentFilter(display: display, excludingWindows: [])
            let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
            try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
            try await stream.startCapture()
            try await Task.sleep(for: .seconds(5))
            try await stream.stopCapture()
            output.queue.sync {}
            try await report.add(settings, try encoder.finish())
        }
    }
}

struct EncoderSettings: Sendable {
    let codec: CMVideoCodecType
    let megabits: Int
    let lowLatency: Bool

    var codecName: String { codec == kCMVideoCodecType_H264 ? "H.264" : "HEVC" }
}

enum SpikeError: Error, CustomStringConvertible {
    case videoToolbox(String, OSStatus)
    case needsScreenRecording
    case noDisplay

    var description: String {
        switch self {
        case .videoToolbox(let call, let status): "\(call) returned \(status)"
        case .needsScreenRecording:
            "turn on Sanjaya Host in System Settings > Privacy & Security > Screen & System Audio Recording, then run again"
        case .noDisplay: "no main display"
        }
    }

    static func check(_ status: OSStatus, _ call: String) throws {
        if status != noErr { throw SpikeError.videoToolbox(call, status) }
    }
}

/// A pixel buffer nobody writes to after it is made.
struct Frame: @unchecked Sendable {
    let buffer: CVPixelBuffer
}

/// Counts what SCStream delivers and never looks at the picture.
private final class FrameCounter: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "sanjaya.codec-spike.rate", qos: .userInteractive)
    private var times: [Double] = []
    private var others: [Int: Int] = [:]

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int else { return }
        if status == SCFrameStatus.complete.rawValue {
            times.append(sample.presentationTimeStamp.seconds)
        } else {
            others[status, default: 0] += 1
        }
    }

    func summary() -> String {
        queue.sync {
            let gaps = zip(times.dropFirst(), times).map { ($0 - $1) * 1000 }
            guard let first = times.first, let last = times.last, let gap = LatencySummary(gaps) else { return "none | |" }
            let rate = Double(gaps.count) / (last - first)
            return String(format: "%.1f | %.1f / %.1f / %.1f | ", rate, gap.p50, gap.p95, gap.max) + "\(others)"
        }
    }
}

/// Hands complete frames from SCStream to the encoder.
private final class StreamOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "sanjaya.codec-spike.capture", qos: .userInteractive)
    private let encoder: SpikeEncoder
    private var count = 0

    init(encoder: SpikeEncoder) { self.encoder = encoder }

    func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let buffer = sample.imageBuffer,
              let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false)
                as? [[SCStreamFrameInfo: Any]],
              let status = attachments.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue
        else { return }
        count += 1
        encoder.encode(buffer, at: sample.presentationTimeStamp, keepForComparison: count % 60 == 0)
    }
}
#endif
