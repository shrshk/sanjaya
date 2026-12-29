import CoreMedia
import Foundation
import VideoToolbox

public struct VideoEncoderSettings: Equatable, Sendable {
    public var width: Int
    public var height: Int
    public var codec = VideoCodec.hevc
    public var bitsPerSecond = 20_000_000
    public var framesPerSecond = 60
    /// VideoToolbox's low-latency mode. Slower on an M2 but sharper, see docs/DECISIONS.md.
    public var lowLatencyMode = false

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

public struct VideoError: Error, Equatable, CustomStringConvertible {
    public let call: String
    public let status: OSStatus
    public var description: String { "\(call) returned \(status)" }

    static func check(_ status: OSStatus, _ call: String) throws {
        if status != noErr { throw VideoError(call: call, status: status) }
    }
}

/// Encodes frames in hardware, in real time and in order. Safe to use from any thread.
public final class VideoEncoder: @unchecked Sendable {
    public struct Counts: Sendable {
        public var milliseconds: [Double] = []
        public var bytes = 0
        /// Frames not encoded because earlier ones were still in the encoder, or that the encoder gave up on.
        public var dropped = 0
    }

    /// More frames than this inside the encoder means it is falling behind.
    private static let mostInFlight = 3

    private let session: VTCompressionSession
    private let codec: VideoCodec
    private let onFrame: @Sendable (EncodedFrame) -> Void
    private let lock = NSLock()
    private var inFlight = 0
    private var keyframeWanted = true
    private var counts = Counts()

    /// `onFrame` runs on a VideoToolbox thread, in frame order.
    public init(_ settings: VideoEncoderSettings, onFrame: @escaping @Sendable (EncodedFrame) -> Void) throws {
        var specification: [CFString: Any] = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true]
        if settings.lowLatencyMode { specification[kVTVideoEncoderSpecification_EnableLowLatencyRateControl] = true }
        var created: VTCompressionSession?
        try VideoError.check(
            VTCompressionSessionCreate(
                allocator: nil, width: Int32(settings.width), height: Int32(settings.height), codecType: settings.codec.type,
                encoderSpecification: specification as CFDictionary, imageBufferAttributes: nil,
                compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &created),
            "VTCompressionSessionCreate")
        guard let created else { throw VideoError(call: "VTCompressionSessionCreate", status: kVTAllocationFailedErr) }
        session = created
        codec = settings.codec
        self.onFrame = onFrame

        var properties: [(CFString, Any)] = [
            (kVTCompressionPropertyKey_RealTime, true),
            (kVTCompressionPropertyKey_AllowFrameReordering, false),
            (kVTCompressionPropertyKey_ExpectedFrameRate, settings.framesPerSecond),
            (kVTCompressionPropertyKey_AverageBitRate, settings.bitsPerSecond),
        ]
        if !settings.lowLatencyMode {
            // Keyframes only on request. The low-latency encoder already works that way and refuses the speed setting.
            properties.append((kVTCompressionPropertyKey_MaxKeyFrameInterval, Int32.max))
            properties.append((kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, true))
        }
        for (key, value) in properties {
            try VideoError.check(VTSessionSetProperty(session, key: key, value: value as CFTypeRef), key as String)
        }
        try VideoError.check(VTCompressionSessionPrepareToEncodeFrames(session), "VTCompressionSessionPrepareToEncodeFrames")
    }

    deinit { VTCompressionSessionInvalidate(session) }

    /// The next frame will be a keyframe.
    public func requestKeyframe() { lock.withLock { keyframeWanted = true } }

    public func setBitrate(_ bitsPerSecond: Int) throws {
        try VideoError.check(
            VTSessionSetProperty(session, key: kVTCompressionPropertyKey_AverageBitRate, value: bitsPerSecond as CFNumber),
            "AverageBitRate")
    }

    /// `time` is on the host clock and must rise from frame to frame. A frame the encoder has no room for is dropped here.
    public func encode(_ buffer: CVPixelBuffer, at time: CMTime) throws {
        let start = DispatchTime.now().uptimeNanoseconds
        let asKeyframe: Bool? = lock.withLock {
            guard inFlight < Self.mostInFlight else {
                counts.dropped += 1
                return nil
            }
            inFlight += 1
            defer { keyframeWanted = false }
            return keyframeWanted
        }
        guard let asKeyframe else { return }
        let options = asKeyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame: true] as CFDictionary : nil
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: buffer, presentationTimeStamp: time, duration: .invalid, frameProperties: options, infoFlagsOut: nil
        ) { [weak self] status, _, sample in
            self?.finished(sample, status: status, start: start, wasKeyframe: asKeyframe)
        }
        if status != noErr {
            lock.withLock {
                inFlight -= 1
                keyframeWanted = keyframeWanted || asKeyframe
            }
            throw VideoError(call: "VTCompressionSessionEncodeFrame", status: status)
        }
    }

    /// Waits for the frames that are still inside.
    public func finish() { VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid) }

    /// The counts since the last call.
    public func takeCounts() -> Counts {
        lock.withLock {
            defer { counts = Counts() }
            return counts
        }
    }

    private func finished(_ sample: CMSampleBuffer?, status: OSStatus, start: UInt64, wasKeyframe: Bool) {
        let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        let frame = status == noErr ? sample.flatMap { EncodedFrame($0, codec: codec) } : nil
        lock.withLock {
            inFlight -= 1
            if let frame {
                counts.milliseconds.append(milliseconds)
                counts.bytes += frame.units.count
            } else {
                counts.dropped += 1
                keyframeWanted = keyframeWanted || wasKeyframe
            }
        }
        if let frame { onFrame(frame) }
    }
}

extension EncodedFrame {
    /// Nil when VideoToolbox's sample has no picture data or an unexpected length size.
    init?(_ sample: CMSampleBuffer, codec: VideoCodec) {
        guard let description = sample.formatDescription, let block = sample.dataBuffer,
              let units = try? block.dataBytes(), !units.isEmpty else { return nil }
        let read = codec == .h264
            ? CMVideoFormatDescriptionGetH264ParameterSetAtIndex : CMVideoFormatDescriptionGetHEVCParameterSetAtIndex
        var sets: [Data] = []
        var count = 1
        while sets.count < count {
            var pointer: UnsafePointer<UInt8>?
            var size = 0
            var lengthSize: Int32 = 0
            guard read(description, sets.count, &pointer, &size, &count, &lengthSize) == noErr, let pointer, lengthSize == 4
            else { return nil }
            sets.append(Data(bytes: pointer, count: size))
        }
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        let depends = attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false
        let time = CMTimeConvertScale(sample.presentationTimeStamp, timescale: 1_000_000_000, method: .default)
        self.init(
            format: VideoFormat(codec: codec, parameterSets: sets), isKeyframe: !depends,
            captured: UInt64(max(time.value, 0)), units: units)
    }
}
