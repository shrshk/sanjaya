import AVFoundation

/// Shows encoded frames in an `AVSampleBufferDisplayLayer` as soon as they arrive. The Mac's loopback window and the
/// phone use the same one. Safe to call from any thread.
public final class FrameDisplay: @unchecked Sendable {
    private let renderer: AVSampleBufferVideoRenderer
    private let lock = NSLock()
    private var builder = SampleBufferBuilder()
    private var sent = 0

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
            return true
        }
    }

    public var size: CMVideoDimensions? { lock.withLock { builder.size } }

    /// Frames handed to the layer since the start. Only ever grows, so several readers can each work out a rate.
    public var framesSent: Int { lock.withLock { sent } }

    /// What the system says became of them. Nil until it has counted some.
    public func layerCounts() async -> (total: Int, dropped: Int, corrupted: Int)? {
        guard let metrics = await renderer.videoPerformanceMetrics else { return nil }
        return (metrics.totalNumberOfFrames, metrics.numberOfDroppedFrames, metrics.numberOfCorruptedFrames)
    }
}
