#if DEBUG && TINYASR
import AVFoundation
import SanjayaInput
import Speech

/// `-voice-check YES` has the phone say commands to itself, without a sound, and prints what TinyASR makes of them.
/// It goes the way the microphone's sound goes, from the conversion on.
enum VoiceCheck {
    static var isWanted: Bool { UserDefaults.standard.bool(forKey: "voice-check") }

    @MainActor static func run() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        print("CHECK started")
        let pack = VoicePack(folder: Bundle.main.bundleURL.appending(path: "VoicePacks"))
        for (language, voice, words) in [
            ("hi", "hi-IN", "नोट्स बंद करो"), ("te", "te-IN", "నోట్స్ మూసెయ్యి"), ("hi", "hi-IN", "नोट्स खोलो"), ("te", "te-IN", "నోట్స్ తెరువు"),
        ] {
            guard let voice = AVSpeechSynthesisVoice(language: voice) else {
                print("CHECK \(language): this phone has no voice for it")
                continue
            }
            let spoken = AVSpeechUtterance(string: words)
            spoken.voice = voice
            let samples = await said(spoken)
            let start = ContinuousClock.now
            do {
                let text = try await pack.text(of: samples, in: language, hints: ["Notes", "Safari"])
                print("CHECK \(language): \(words) -> \(text) in \(ContinuousClock.now - start), \(samples.count) samples")
            } catch { print("CHECK \(language): failed, \(error)") }
        }
        await pack.unload()
        print("CHECK done")
    }

    private static func said(_ words: AVSpeechUtterance) async -> [Float] {
        let synthesizer = AVSpeechSynthesizer()
        let (sound, more) = AsyncStream<AnalyzerInput>.makeStream()
        nonisolated(unsafe) var converter: Converter?
        synthesizer.write(words) { @Sendable buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return more.finish() }
            if converter == nil { converter = Converter(from: buffer.format, to: SpeechSound.format) }
            if let ready = converter?.convert(buffer) { more.yield(AnalyzerInput(buffer: ready)) }
        }
        var samples: [Float] = []
        for await piece in sound { samples += SpeechSound.samples(of: piece.buffer) }
        withExtendedLifetime(synthesizer) {}
        return samples
    }
}
#endif
