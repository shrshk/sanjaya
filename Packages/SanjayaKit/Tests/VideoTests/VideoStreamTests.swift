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

@Test func onlyAFewFramesAreOnTheirWayAtOnce() {
    let gate = FrameGate()
    let ms: UInt64 = 1_000_000
    // The first frames are the largest, so they are not sent blindly either.
    for number in 1...5 as ClosedRange<UInt32> { gate.sent(number, captured: 0, now: 10 * ms) }
    #expect(!gate.isOpen)
    // 5 ms there and back: three at most.
    gate.arrived(2, now: 15 * ms)
    #expect(!gate.isOpen)
    gate.arrived(3, now: 15 * ms)
    #expect(gate.isOpen)
    gate.sent(6, captured: 12 * ms, now: 20 * ms)
    #expect(!gate.isOpen)
    // One answer covers all the frames before it, and one that comes late changes nothing.
    gate.arrived(6, now: 25 * ms)
    gate.arrived(4, now: 90 * ms)
    #expect(gate.isOpen)
    #expect(gate.takeDelays() == [15, 15, 13])
    #expect(gate.takeDelays().isEmpty)
}

@Test func aLongTripGetsMoreFrames() {
    let gate = FrameGate()
    let ms: UInt64 = 1_000_000
    gate.sent(1, captured: 0, now: 0)
    gate.arrived(1, now: 60 * ms)
    // 60 ms is four frames, and two more.
    for number in 2...6 as ClosedRange<UInt32> { gate.sent(number, captured: 0, now: 60 * ms) }
    #expect(gate.isOpen)
    gate.sent(7, captured: 0, now: 60 * ms)
    #expect(!gate.isOpen)
}

@Test func aSlowSpellMakesNoLongerQueueAndSmallerFrames() {
    let gate = FrameGate()
    let ms: UInt64 = 1_000_000
    gate.sent(1, captured: 0, now: 0)
    gate.arrived(1, now: 5 * ms)
    #expect(gate.bitsPerSecond == 12_000_000)
    var now = 5 * ms
    for number in 2...80 as ClosedRange<UInt32> {
        gate.sent(number, captured: now, now: now)
        now += 500 * ms
        gate.arrived(number, now: now)
    }
    #expect(gate.bitsPerSecond == 3_000_000)
    for number in 81...83 as ClosedRange<UInt32> { gate.sent(number, captured: now, now: now) }
    #expect(!gate.isOpen)
    // Quick again: the picture gets its quality back within a quarter of a minute.
    gate.arrived(83, now: now + 5 * ms)
    for number in 84...100 as ClosedRange<UInt32> {
        now += 1100 * ms
        gate.sent(number, captured: now, now: now)
        gate.arrived(number, now: now + 5 * ms)
    }
    #expect(gate.bitsPerSecond == 12_000_000)
}

@Test func thePictureFitsThePhone() {
    let air = (width: 2940, height: 1912)
    #expect(pictureSize(ofScreen: air, in: nil) == air)
    #expect(pictureSize(ofScreen: air, in: (4000, 4000)) == air)
    #expect(pictureSize(ofScreen: air, in: (1200, 1400)) == (1200, 780))
    #expect(pictureSize(ofScreen: air, in: (2000, 600)) == (922, 600))
    #expect(pictureSize(ofScreen: air, in: (0, 500)) == air)
    #expect(pictureSize(ofScreen: air, in: (1, 1)) == (160, 160))
}

/// A page of noise that is different every time, which is hard to encode.
private func noise(_ width: Int, _ height: Int, _ seed: UInt64) throws -> CVPixelBuffer {
    var made: CVPixelBuffer?
    let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
    CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, attributes, &made)
    let buffer = try #require(made)
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    let row = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
    let luma = try #require(CVPixelBufferGetBaseAddressOfPlane(buffer, 0)).assumingMemoryBound(to: UInt64.self)
    var state = seed &* 0x9E37_79B9_7F4A_7C15 | 1
    for index in 0..<(row * height / 8) {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        luma[index] = state & 0x7F7F_7F7F_7F7F_7F7F | 0x1010_1010_1010_1010
    }
    memset(CVPixelBufferGetBaseAddressOfPlane(buffer, 1), 128, CVPixelBufferGetBytesPerRowOfPlane(buffer, 1) * height / 2)
    return buffer
}

/// On a slow network fewer frames go out. If each then got larger, the network would only get slower.
@Test func framesDoNotGrowWhenThereAreFewer() throws {
    final class Box: @unchecked Sendable { var frames: [EncodedFrame] = [] }
    func sizes(secondsApart: Double) throws -> [Int] {
        let box = Box()
        let encoder = try VideoEncoder(VideoEncoderSettings(width: 1280, height: 832)) { box.frames.append($0) }
        for index in 0..<24 {
            try encoder.encode(noise(1280, 832, UInt64(index + 1)), at: CMTime(seconds: 1 + Double(index) * secondsApart, preferredTimescale: 1_000_000))
            encoder.finish()
        }
        // What the frame says about its capture must stay true.
        #expect(abs(Double(box.frames[10].captured) / 1e9 - (1 + 10 * secondsApart)) < 0.001)
        return box.frames.map(\.units.count)
    }
    let quick = try sizes(secondsApart: 1.0 / 60), slow = try sizes(secondsApart: 0.5)
    let usual = quick.suffix(12).reduce(0, +) / 12
    #expect(slow.suffix(12).reduce(0, +) / 12 < usual * 3 / 2)
}

@Test func largerTextKeepsTheShapeAndTheSharpness() {
    func sharp(_ width: Int, _ height: Int) -> DisplaySize { DisplaySize(width: width, height: height, pixelWidth: width * 2) }
    // What a MacBook Air offers, and two that are not sharp.
    let sizes = [
        sharp(960, 600), sharp(1024, 640), sharp(1024, 666), sharp(1280, 800), sharp(1280, 832), sharp(1470, 956), sharp(1710, 1112),
        DisplaySize(width: 1024, height: 666, pixelWidth: 1024), DisplaySize(width: 1280, height: 832, pixelWidth: 1280),
    ]
    #expect(displaySize(withTextScaledBy: 1.15, from: sharp(1470, 956), in: sizes) == sharp(1280, 832))
    #expect(displaySize(withTextScaledBy: 1.44, from: sharp(1470, 956), in: sizes) == sharp(1024, 666))
    #expect(displaySize(withTextScaledBy: 1.15, from: sharp(1024, 666), in: sizes) == nil)
}
