import CoreMedia
import Foundation

/// Raw values are the codec numbers in docs/PROTOCOL.md.
public enum VideoCodec: UInt8, Codable, Sendable {
    case h264 = 1
    case hevc = 2

    var type: CMVideoCodecType { self == .h264 ? kCMVideoCodecType_H264 : kCMVideoCodecType_HEVC }
}

/// What a decoder needs before the first frame: the codec and its parameter sets, without lengths or start codes.
public struct VideoFormat: Codable, Equatable, Sendable {
    public let codec: VideoCodec
    public let parameterSets: [Data]

    public init(codec: VideoCodec, parameterSets: [Data]) {
        self.codec = codec
        self.parameterSets = parameterSets
    }
}

/// One frame as it travels: NAL units, each after its 4-byte big-endian length.
public struct EncodedFrame: Codable, Sendable {
    public let format: VideoFormat
    public let isKeyframe: Bool
    /// Nanoseconds on the Mac's host clock.
    public let captured: UInt64
    public let units: Data

    public init(format: VideoFormat, isKeyframe: Bool, captured: UInt64, units: Data) {
        self.format = format
        self.isKeyframe = isKeyframe
        self.captured = captured
        self.units = units
    }
}
