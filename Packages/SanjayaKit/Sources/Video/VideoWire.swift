import CoreMedia
import Foundation
import SanjayaProtocol

/// The Mac's side: frames into messages, with a new `videoConfig` whenever the picture's format changes.
public struct VideoSender: Sendable {
    private var stream: UInt32 = 0
    private var number: UInt32 = 0
    private var format: VideoFormat?

    public init() {}

    public mutating func messages(for frame: EncodedFrame, framesPerSecond: Int) -> [Message] {
        var messages: [Message] = []
        if frame.format != format {
            format = frame.format
            stream &+= 1
            let size = (try? SampleBufferBuilder.describe(frame.format)).map(CMVideoFormatDescriptionGetDimensions)
            messages.append(.videoConfig(VideoConfig(
                stream: stream, codec: frame.format.codec.rawValue, width: UInt16(clamping: size?.width ?? 0),
                height: UInt16(clamping: size?.height ?? 0),
                framesPerSecond: UInt8(clamping: framesPerSecond), parameterSets: frame.format.parameterSets)))
        }
        number &+= 1
        messages.append(.videoFrame(VideoFrame(
            stream: stream, number: number, captured: frame.captured, isKeyframe: frame.isKeyframe, units: frame.units)))
        return messages
    }
}

/// The phone's side: messages back into frames.
public struct VideoReceiver: Sendable {
    private var stream: UInt32?
    private var format: VideoFormat?

    public init() {}

    /// False for a codec this version does not know.
    public mutating func take(_ config: VideoConfig) -> Bool {
        guard let codec = VideoCodec(rawValue: config.codec) else { return false }
        stream = config.stream
        format = VideoFormat(codec: codec, parameterSets: config.parameterSets)
        return true
    }

    /// Nil for a frame of another stream.
    public func frame(_ frame: VideoFrame) -> EncodedFrame? {
        guard let format, frame.stream == stream else { return nil }
        return EncodedFrame(format: format, isKeyframe: frame.isKeyframe, captured: frame.captured, units: frame.units)
    }
}
