import CoreMedia
import Foundation

public enum FrameError: Error, Equatable {
    /// The parameter sets do not describe a video format.
    case badFormat(OSStatus)
    /// The unit lengths do not add up to the frame's size.
    case badUnits
    /// The stream started, or changed format, without a keyframe.
    case needsKeyframe
}

/// Turns frames that came over the wire back into sample buffers for the system's decoder.
/// The bytes come from another device, so lengths are checked before they are used.
public struct SampleBufferBuilder {
    private var format: VideoFormat?
    private var description: CMVideoFormatDescription?

    public init() {}

    /// The picture size of the current stream.
    public var size: CMVideoDimensions? { description.map(CMVideoFormatDescriptionGetDimensions) }

    /// Forgets the stream. The next frame must be a keyframe.
    public mutating func reset() {
        format = nil
        description = nil
    }

    public mutating func sampleBuffer(for frame: EncodedFrame) throws -> CMSampleBuffer {
        guard Self.unitsAreWhole(frame.units) else { throw FrameError.badUnits }
        if frame.format != format || description == nil {
            guard frame.isKeyframe else { throw FrameError.needsKeyframe }
            description = try Self.describe(frame.format)
            format = frame.format
        }
        var block: CMBlockBuffer?
        try VideoError.check(
            CMBlockBufferCreateWithMemoryBlock(
                allocator: nil, memoryBlock: nil, blockLength: frame.units.count, blockAllocator: nil, customBlockSource: nil,
                offsetToData: 0, dataLength: frame.units.count, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block),
            "CMBlockBufferCreateWithMemoryBlock")
        try frame.units.withUnsafeBytes { bytes in
            try VideoError.check(
                CMBlockBufferReplaceDataBytes(
                    with: bytes.baseAddress!, blockBuffer: block!, offsetIntoDestination: 0, dataLength: bytes.count),
                "CMBlockBufferReplaceDataBytes")
        }
        var timing = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: CMTimeValue(clamping: frame.captured), timescale: 1_000_000_000),
            decodeTimeStamp: .invalid)
        var size = frame.units.count
        var sample: CMSampleBuffer?
        try VideoError.check(
            CMSampleBufferCreateReady(
                allocator: nil, dataBuffer: block, formatDescription: description, sampleCount: 1, sampleTimingEntryCount: 1,
                sampleTimingArray: &timing, sampleSizeEntryCount: 1, sampleSizeArray: &size, sampleBufferOut: &sample),
            "CMSampleBufferCreateReady")
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample!, createIfNecessary: true)!
        let first = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
        func set(_ key: CFString, _ value: Bool) {
            CFDictionarySetValue(
                first, Unmanaged.passUnretained(key).toOpaque(),
                Unmanaged.passUnretained(value ? kCFBooleanTrue : kCFBooleanFalse).toOpaque())
        }
        set(kCMSampleAttachmentKey_DisplayImmediately, true)
        set(kCMSampleAttachmentKey_NotSync, !frame.isKeyframe)
        return sample!
    }

    /// At least one unit, none empty, and nothing left over.
    private static func unitsAreWhole(_ units: Data) -> Bool {
        var rest = units[...]
        while rest.count > 4 {
            let length = rest.prefix(4).reduce(0) { $0 << 8 | Int($1) }
            rest = rest.dropFirst(4)
            guard length > 0, length <= rest.count else { return false }
            rest = rest.dropFirst(length)
        }
        return rest.isEmpty && !units.isEmpty
    }

    private static func describe(_ format: VideoFormat) throws -> CMVideoFormatDescription {
        let needed = format.codec == .h264 ? 2 : 3
        guard format.parameterSets.count >= needed, format.parameterSets.allSatisfy({ !$0.isEmpty }) else {
            throw FrameError.badFormat(kCMFormatDescriptionError_InvalidParameter)
        }
        // One run of bytes that stays put while CoreMedia reads the sets out of it.
        let joined = [UInt8](format.parameterSets.joined())
        let sizes = format.parameterSets.map(\.count)
        var description: CMVideoFormatDescription?
        let status = joined.withUnsafeBufferPointer { bytes in
            var offset = 0
            let pointers = sizes.map { size in
                defer { offset += size }
                return bytes.baseAddress! + offset
            }
            return format.codec == .h264
                ? CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: nil, parameterSetCount: sizes.count, parameterSetPointers: pointers, parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4, formatDescriptionOut: &description)
                : CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                    allocator: nil, parameterSetCount: sizes.count, parameterSetPointers: pointers, parameterSetSizes: sizes,
                    nalUnitHeaderLength: 4, extensions: nil, formatDescriptionOut: &description)
        }
        guard status == noErr, let description else { throw FrameError.badFormat(status) }
        return description
    }
}
