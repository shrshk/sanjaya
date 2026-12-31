import AVFoundation

/// The microphone's sound for a recognizer that wants numbers from -1 to 1. It travels as 16-bit numbers, because Apple's
/// `AnalyzerInput`, which carries it, ends the app when it gets anything else.
public enum SpeechSound {
    public static let sampleRate = 16_000.0
    public static var format: AVAudioFormat {
        AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: sampleRate, channels: 1, interleaved: false)!
    }

    public static func samples(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let data = buffer.int16ChannelData else { return [] }
        return UnsafeBufferPointer(start: data[0], count: Int(buffer.frameLength)).map { Float($0) / 32768 }
    }
}
