import AVFoundation

/// Shows encoded frames in an `AVSampleBufferDisplayLayer` as soon as they arrive. The Mac's loopback window and the
/// phone use the same one. Safe to call from any thread.
public final class FrameDisplay: @unchecked Sendable {
    private let renderer: AVSampleBufferVideoRenderer
    private let lock = NSLock()
    private var builder = SampleBufferBuilder()
    private var sent = 0
    /// Of a picture that was drawn here and did not come as video.
    private var drawnSize: CMVideoDimensions?

    @MainActor public init(_ layer: AVSampleBufferDisplayLayer) {
        layer.videoGravity = .resizeAspect
        renderer = layer.sampleBufferRenderer
    }

    /// False when the picture cannot go on without a new keyframe.
    public func show(_ frame: EncodedFrame) -> Bool {
        lock.withLock {
            if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {
                renderer.flush()
                builder.reset()
            }
            guard let sample = try? builder.sampleBuffer(for: frame) else {
                builder.reset()
                return false
            }
            renderer.enqueue(sample)
            sent += 1
            drawnSize = nil
            return true
        }
    }

    /// Shows a picture that was drawn on this device.
    public func show(_ picture: CVPixelBuffer) {
        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: picture, formatDescriptionOut: &format)
        guard let format else { return }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sample: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(
            allocator: nil, imageBuffer: picture, formatDescription: format, sampleTiming: &timing, sampleBufferOut: &sample)
        guard let sample else { return }
        sample.sampleAttachments[0][.displayImmediately] = true
        lock.withLock {
            if renderer.status == .failed { renderer.flush() }
            // Video after this starts over with a keyframe.
            builder.reset()
            drawnSize = CMVideoFormatDescriptionGetDimensions(format)
            renderer.enqueue(sample)
        }
    }

    public var size: CMVideoDimensions? { lock.withLock { drawnSize ?? builder.size } }

    /// Frames handed to the layer since the start. Only ever grows, so several readers can each work out a rate.
    public var framesSent: Int { lock.withLock { sent } }

    /// What the system says became of them. Nil until it has counted some.
    public func layerCounts() async -> (total: Int, dropped: Int, corrupted: Int)? {
        guard let metrics = await renderer.videoPerformanceMetrics else { return nil }
        return (metrics.totalNumberOfFrames, metrics.numberOfDroppedFrames, metrics.numberOfCorruptedFrames)
    }
}
