#if DEBUG
import Accelerate
import AVFoundation
import VideoToolbox

struct EncodeRun: @unchecked Sendable {
    var refused: SpikeError?
    var samples: [CMSampleBuffer] = []
    var milliseconds: [Double] = []
    var originals: [CMTime: CVPixelBuffer] = [:]
    var submitted = 0

    init(refused: SpikeError? = nil) { self.refused = refused }
}

/// A hardware compression session that times every frame from submit to encoded output.
final class SpikeEncoder: @unchecked Sendable {
    private let session: VTCompressionSession
    private let lock = NSLock()
    private var run = EncodeRun()
    private var failure: OSStatus = noErr

    init(width: Int, height: Int, settings: EncoderSettings) throws {
        var specification: [CFString: Any] = [
            kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder: true,
        ]
        if settings.lowLatency { specification[kVTVideoEncoderSpecification_EnableLowLatencyRateControl] = true }
        var created: VTCompressionSession?
        try SpikeError.check(
            VTCompressionSessionCreate(
                allocator: nil, width: Int32(width), height: Int32(height), codecType: settings.codec,
                encoderSpecification: specification as CFDictionary, imageBufferAttributes: nil,
                compressedDataAllocator: nil, outputCallback: nil, refcon: nil, compressionSessionOut: &created),
            "VTCompressionSessionCreate")
        session = created!
        let properties: [(CFString, Any)] = [
            (kVTCompressionPropertyKey_RealTime, true),
            (kVTCompressionPropertyKey_AllowFrameReordering, false),
            (kVTCompressionPropertyKey_ExpectedFrameRate, CodecSpike.framesPerSecond),
            (kVTCompressionPropertyKey_AverageBitRate, settings.megabits * 1_000_000),
        ]
        for (key, value) in properties {
            try SpikeError.check(VTSessionSetProperty(session, key: key, value: value as CFTypeRef), key as String)
        }
        // The low-latency encoder has no such property (-12900) and makes no keyframes of its own.
        if !settings.lowLatency {
            try SpikeError.check(
                VTSessionSetProperty(
                    session, key: kVTCompressionPropertyKey_PrioritizeEncodingSpeedOverQuality, value: kCFBooleanTrue),
                "PrioritizeEncodingSpeedOverQuality")
            try SpikeError.check(
                VTSessionSetProperty(session, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: 100_000 as CFNumber),
                "MaxKeyFrameInterval")
        }
        try SpikeError.check(VTCompressionSessionPrepareToEncodeFrames(session), "PrepareToEncodeFrames")
    }

    deinit { VTCompressionSessionInvalidate(session) }

    func encode(_ buffer: CVPixelBuffer, at time: CMTime, keepForComparison: Bool) {
        lock.withLock {
            run.submitted += 1
            if keepForComparison { run.originals[time] = buffer }
        }
        let start = DispatchTime.now().uptimeNanoseconds
        let status = VTCompressionSessionEncodeFrame(
            session, imageBuffer: buffer, presentationTimeStamp: time, duration: .invalid,
            frameProperties: nil, infoFlagsOut: nil
        ) { [self] status, _, sample in
            let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
            lock.withLock {
                if status != noErr { failure = status }
                // A nil sample is a frame the encoder dropped. The report counts those.
                guard let sample else { return }
                run.samples.append(sample)
                run.milliseconds.append(elapsed)
            }
        }
        if status != noErr { lock.withLock { failure = status } }
    }

    func finish() throws -> EncodeRun {
        try SpikeError.check(VTCompressionSessionCompleteFrames(session, untilPresentationTimeStamp: .invalid), "CompleteFrames")
        return try lock.withLock {
            try SpikeError.check(failure, "EncodeFrame")
            return run
        }
    }
}

/// Decodes a run and compares the kept frames with their originals.
enum Quality {
    struct Result {
        /// Brightness PSNR in dB, one for each compared frame.
        var decibels: [Double] = []
        var decodeMilliseconds: [Double] = []
    }

    static func measure(_ run: EncodeRun) throws -> Result {
        var result = Result()
        guard let format = run.samples.first?.formatDescription else { return result }
        var created: VTDecompressionSession?
        let attributes = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange]
        try SpikeError.check(
            VTDecompressionSessionCreate(
                allocator: nil, formatDescription: format, decoderSpecification: nil,
                imageBufferAttributes: attributes as CFDictionary, outputCallback: nil, decompressionSessionOut: &created),
            "VTDecompressionSessionCreate")
        let session = created!
        defer { VTDecompressionSessionInvalidate(session) }
        for sample in run.samples {
            // No asynchronous flag: the handler runs before the call returns.
            nonisolated(unsafe) var decoded: CVPixelBuffer?
            nonisolated(unsafe) var decodeStatus: OSStatus = noErr
            let start = DispatchTime.now().uptimeNanoseconds
            try SpikeError.check(
                VTDecompressionSessionDecodeFrame(session, sampleBuffer: sample, flags: [], infoFlagsOut: nil) {
                    status, _, image, _, _ in
                    decodeStatus = status
                    decoded = image
                },
                "DecodeFrame")
            result.decodeMilliseconds.append(Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000)
            try SpikeError.check(decodeStatus, "DecodeFrame output")
            if let original = run.originals[sample.presentationTimeStamp], let decoded {
                result.decibels.append(brightnessPSNR(original, decoded))
            }
        }
        return result
    }

    private static func brightnessPSNR(_ a: CVPixelBuffer, _ b: CVPixelBuffer) -> Double {
        CVPixelBufferLockBaseAddress(a, .readOnly)
        CVPixelBufferLockBaseAddress(b, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(a, .readOnly)
            CVPixelBufferUnlockBaseAddress(b, .readOnly)
        }
        let width = CVPixelBufferGetWidth(a), height = CVPixelBufferGetHeight(a)
        let rowA = CVPixelBufferGetBytesPerRowOfPlane(a, 0), rowB = CVPixelBufferGetBytesPerRowOfPlane(b, 0)
        let baseA = CVPixelBufferGetBaseAddressOfPlane(a, 0)!.assumingMemoryBound(to: UInt8.self)
        let baseB = CVPixelBufferGetBaseAddressOfPlane(b, 0)!.assumingMemoryBound(to: UInt8.self)
        var lineA = [Float](repeating: 0, count: width), lineB = lineA
        var sum = 0.0
        for y in 0..<height {
            vDSP_vfltu8(baseA + y * rowA, 1, &lineA, 1, vDSP_Length(width))
            vDSP_vfltu8(baseB + y * rowB, 1, &lineB, 1, vDSP_Length(width))
            var line: Float = 0
            vDSP_distancesq(lineA, 1, lineB, 1, &line, vDSP_Length(width))
            sum += Double(line)
        }
        let meanSquare = sum / Double(width * height)
        // Video-range brightness runs from 16 to 235.
        return meanSquare == 0 ? 99 : 10 * log10(219 * 219 / meanSquare)
    }
}
#endif
