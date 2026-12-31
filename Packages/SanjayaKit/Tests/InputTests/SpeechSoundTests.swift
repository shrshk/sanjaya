import AVFoundation
import Speech
import Testing
@testable import SanjayaInput

/// Making the input is the check: with the wrong format it ends the program, as it did on the phone.
@Test func soundPassesThroughApplesInput() throws {
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: SpeechSound.format, frameCapacity: 4))
    buffer.frameLength = 4
    for (at, value) in [Int16(0), 16384, -32768, 32767].enumerated() { buffer.int16ChannelData![0][at] = value }
    let samples = SpeechSound.samples(of: AnalyzerInput(buffer: buffer).buffer)
    #expect(samples == [0, 0.5, -1, 32767 / 32768])
}
