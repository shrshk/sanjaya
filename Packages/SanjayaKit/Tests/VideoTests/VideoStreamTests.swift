import CoreMedia
import Foundation
import SanjayaProtocol
@testable import SanjayaVideo
import Testing
import VideoToolbox

/// A 320x208 picture: the left half stays dark, the right half gets brighter by 20 with every frame.
private enum Picture {
    static let width = 320, height = 208, frames = 6
    static func right(_ index: Int) -> Int { 80 + 20 * index }

    static func buffer(_ index: Int) throws -> CVPixelBuffer {
        var made: CVPixelBuffer?
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &made)
        let buffer = try #require(made)
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let luma = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0))
        for y in 0..<height {
            memset(luma + y * row, 40, width / 2)
            memset(luma + y * row + width / 2, Int32(right(index)), width / 2)
        }
        memset(CVPixelBufferGetBaseAddressOfPlane(buffer, 1), 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * height / 2)
        return buffer
    }

    /// The brightness in the middle of each half.
    static func halves(_ buffer: CVPixelBuffer) throws -> (left: Int, right: Int) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)).assumingMemoryBound(to: UInt8.self)
        let middle = base + height / 2 * CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        return (Int(middle[width / 4]), Int(middle[width * 3 / 4]))
    }

    static func encode(_ codec: VideoCodec, keyframeAt extra: Int? = nil) throws -> [EncodedFrame] {
        final class Box: @unchecked Sendable { var frames: [EncodedFrame] = [] }
        let box = Box()
        var settings = VideoEncoderSettings(width: width, height: height)
        settings.codec = codec
        let encoder = try VideoEncoder(settings) { box.frames.append($0) }
        for index in 0..<frames {
            if index == extra { encoder.requestKeyframe() }
            try encoder.encode(buffer(index), at: CMTime(value: CMTimeValue(index + 1), timescale: 60))
            encoder.finish()
        }
        return box.frames
    }
}

private func recording(_ codec: VideoCodec) throws -> [EncodedFrame] {
    let url = try #require(Bundle.module.url(forResource: "\(codec)", withExtension: "json", subdirectory: "Recorded"))
    return try JSONDecoder().decode([EncodedFrame].self, from: Data(contentsOf: url))
}

private func decode(_ sample: CMSampleBuffer, with session: inout VTDecompressionSession?) throws -> CVPixelBuffer {
    if session == nil {
        let attributes = [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] as CFDictionary
        VTDecompressionSessionCreate(
            allocator: nil, formatDescription: try #require(sample.formatDescription), decoderSpecification: nil,
            imageBufferAttributes: attributes, outputCallback: nil, decompressionSessionOut: &session)
    }
    nonisolated(unsafe) var decoded: CVPixelBuffer?
    VTDecompressionSessionDecodeFrame(try #require(session), sampleBuffer: sample, flags: [], infoFlagsOut: nil) { _, _, image, _, _ in
        decoded = image
    }
    return try #require(decoded)
}

@Test(arguments: [VideoCodec.h264, .hevc])
func recordedFramesDecodeToTheirPictures(codec: VideoCodec) throws {
    let frames = try recording(codec)
    #expect(frames.count == Picture.frames)
    var builder = SampleBufferBuilder()
    var session: VTDecompressionSession?
    for (index, frame) in frames.enumerated() {
        let sample = try builder.sampleBuffer(for: frame)
        #expect(sample.presentationTimeStamp.seconds == Double(frame.captured) / 1e9)
        let picture = try Picture.halves(decode(sample, with: &session))
        #expect(abs(picture.left - 40) <= 4)
        #expect(abs(picture.right - Picture.right(index)) <= 4)
    }
    #expect(builder.size?.width == 320)
    #expect(builder.size?.height == 208)
}

@Test func samplesAreMarkedForTheDisplayLayer() throws {
    let frames = try recording(.hevc)
    var builder = SampleBufferBuilder()
    for frame in frames.prefix(2) {
        let sample = try builder.sampleBuffer(for: frame)
        let all = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        #expect(all?.first?[kCMSampleAttachmentKey_DisplayImmediately] as? Bool == true)
        #expect(all?.first?[kCMSampleAttachmentKey_NotSync] as? Bool == !frame.isKeyframe)
    }
}

@Test func aStreamMustStartWithAKeyframe() throws {
    let frames = try recording(.hevc)
    var builder = SampleBufferBuilder()
    #expect(throws: FrameError.needsKeyframe) { try builder.sampleBuffer(for: frames[1]) }
    _ = try builder.sampleBuffer(for: frames[0])
    _ = try builder.sampleBuffer(for: frames[1])
    builder.reset()
    #expect(throws: FrameError.needsKeyframe) { try builder.sampleBuffer(for: frames[2]) }
}

@Test func aNewFormatNeedsAKeyframe() throws {
    var builder = SampleBufferBuilder()
    _ = try builder.sampleBuffer(for: recording(.hevc)[0])
    #expect(throws: FrameError.needsKeyframe) { try builder.sampleBuffer(for: recording(.h264)[1]) }
    _ = try builder.sampleBuffer(for: recording(.h264)[0])
}

@Test func brokenUnitLengthsAreRefused() throws {
    let good = try recording(.hevc)[0]
    let broken = [
        Data(), Data([0, 0, 0]), Data([0, 0, 0, 0]), Data([0, 0, 0, 0, 1]), Data([0xFF, 0xFF, 0xFF, 0xFF, 1]),
        good.units.dropLast(), good.units + [0],
    ]
    for units in broken {
        var builder = SampleBufferBuilder()
        let frame = EncodedFrame(format: good.format, isKeyframe: true, captured: 1, units: Data(units))
        #expect(throws: FrameError.badUnits) { try builder.sampleBuffer(for: frame) }
    }
}

@Test func brokenParameterSetsAreRefused() throws {
    let good = try recording(.hevc)[0]
    for sets in [[], [Data()], Array(good.format.parameterSets.prefix(2)), good.format.parameterSets.map { _ in Data([1, 2, 3]) }] {
        var builder = SampleBufferBuilder()
        let format = VideoFormat(codec: .hevc, parameterSets: sets)
        let frame = EncodedFrame(format: format, isKeyframe: true, captured: 1, units: good.units)
        #expect(throws: FrameError.self) { try builder.sampleBuffer(for: frame) }
    }
}

/// Needs the hardware encoder, which every supported Mac has.
@Test(arguments: [VideoCodec.h264, .hevc])
func keyframesComeAtTheStartAndOnRequest(codec: VideoCodec) throws {
    #expect(try Picture.encode(codec).map(\.isKeyframe) == [true, false, false, false, false, false])
    #expect(try Picture.encode(codec, keyframeAt: 3).map(\.isKeyframe) == [true, false, false, true, false, false])
}

/// `RECORD_FRAMES=1 make test` writes new recordings into the source folder.
@Test(.enabled(if: ProcessInfo.processInfo.environment["RECORD_FRAMES"] != nil), arguments: [VideoCodec.h264, .hevc])
func recordFrames(codec: VideoCodec) throws {
    let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Recorded")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try JSONEncoder().encode(Picture.encode(codec)).write(to: folder.appending(path: "\(codec).json"))
}

@Test func aFormatChangeStartsANewStreamAndOldFramesAreIgnored() throws {
    var sender = VideoSender()
    var receiver = VideoReceiver()
    func send(_ frame: EncodedFrame) -> [Message] { sender.messages(for: frame, framesPerSecond: 60) }
    let hevc = try recording(.hevc), h264 = try recording(.h264)
    let first = send(hevc[0]), second = send(hevc[1]), changed = send(h264[0])
    #expect(first.count == 2 && second.count == 1 && changed.count == 2)
    guard case .videoConfig(let config) = first[0], case .videoFrame(let old) = second[0],
          case .videoConfig(let newConfig) = changed[0], case .videoFrame(let new) = changed[1] else {
        Issue.record("wrong messages")
        return
    }
    #expect(config.width == 320 && config.height == 208)
    #expect(receiver.frame(old) == nil)
    let took = receiver.take(config)
    #expect(took)
    #expect(receiver.frame(old)?.format == hevc[1].format)
    let tookNew = receiver.take(newConfig)
    #expect(tookNew)
    #expect(receiver.frame(old) == nil)
    #expect(receiver.frame(new)?.units == h264[0].units)
}

@Test func aSlowNetworkSkipsFramesUntilAKeyframe() {
    var pacer = VideoPacer()
    let steps: [(isKeyframe: Bool, backlog: Int)] = [
        (false, 0), (false, 900_000), (true, 500_000), (false, 50_000), (false, 0), (true, 0), (false, 200_000),
    ]
    let choices = steps.map { pacer.choose(isKeyframe: $0.isKeyframe, backlog: $0.backlog) }
    #expect(choices == [.send, .skip, .skip, .skipAndAskForKeyframe, .skip, .send, .send])
}
