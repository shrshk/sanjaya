import AVFoundation
import Observation
import SanjayaInput
import SanjayaProtocol
import Speech
import UIKit

/// Hold to talk. This device writes down what is said, with Apple's recognition for English and TinyASR for Hindi and Telugu.
/// Only the text leaves it.
/// The microphone is on while the key is held and never otherwise.
@MainActor @Observable
final class Voice {
    enum Stage: Equatable { case off, preparing, listening, writing, sending, note(String) }

    enum Language: String, CaseIterable {
        case english = "en", hindi = "hi", telugu = "te"

        /// What the Mac turns into English. Nil for English itself.
        var spoken: SpokenLanguage? {
            switch self {
            case .english: nil
            case .hindi: .hindi
            case .telugu: .telugu
            }
        }

        var name: String {
            switch self {
            case .english: "English"
            case .hindi: "हिन्दी"
            case .telugu: "తెలుగు"
            }
        }
    }

    /// English, and what was turned on at the Mac.
    private(set) var languages = [Language.english]
    private var chosen = Language(rawValue: UserDefaults.standard.string(forKey: "voiceLanguage") ?? "") ?? .english
    var language: Language {
        get { languages.contains(chosen) ? chosen : .english }
        set {
            chosen = newValue
            UserDefaults.standard.set(newValue.rawValue, forKey: "voiceLanguage")
            letGo()
        }
    }

    /// Nobody says a command in the time of a tap, so what the microphone heard is thrown away.
    func nextLanguage() {
        cancel()
        let at = languages.firstIndex(of: language) ?? 0
        language = languages[(at + 1) % languages.count]
        UISelectionFeedbackGenerator().selectionChanged()
        note("\(language.name): hold and talk", turn)
    }

    func offer(_ offered: Set<SpokenLanguage>) {
        #if TINYASR
        languages = Language.allCases.filter { $0.spoken.map(offered.contains) ?? true }
        #endif
        letGo()
    }

    /// English uses Apple's recognition, so TinyASR leaves the memory.
    private func letGo() {
        #if TINYASR
        if language == .english { Task { [pack] in await pack.unload() } }
        #endif
    }

    #if TINYASR
    @ObservationIgnored private let pack = VoicePack(folder: Bundle.main.bundleURL.appending(path: "VoicePacks"))
    #endif

    private(set) var stage = Stage.off
    private(set) var text = ""
    @ObservationIgnored private var english = ""
    @ObservationIgnored private var isHeld = false
    /// A turn that was cancelled may still be ending when the next one starts.
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var microphone = Microphone()
    @ObservationIgnored private var later: Task<Void, Never>?

    /// `hints` are words that are likely to be said, such as the names of the Mac's apps.
    func press(hints: [String], send: @escaping (String) -> Void) {
        guard !isHeld else { return }
        cancel()
        isHeld = true
        text = ""
        english = ""
        stage = .preparing
        let turn = turn
        let microphone = Microphone()
        self.microphone = microphone
        Task {
            do {
                try await listen(turn, microphone, hints: hints, send: send)
            } catch {
                await microphone.stop()
                note("Could not listen. Try again.", turn)
            }
        }
        // Nobody holds a key this long on purpose.
        later = Task {
            try? await Task.sleep(for: .seconds(60))
            if !Task.isCancelled { release() }
        }
    }

    func release() {
        guard isHeld else { return }
        isHeld = false
        later?.cancel()
        let microphone = microphone
        Task {
            // The end of the last word is still on its way.
            try? await Task.sleep(for: .milliseconds(200))
            await microphone.stop()
        }
    }

    func cancel() {
        isHeld = false
        turn += 1
        later?.cancel()
        stage = .off
        let microphone = microphone
        Task { await microphone.stop() }
    }

    /// The Mac's English for what was said.
    func understood(_ english: String) { if stage == .sending { self.english = english } }

    func answered(_ result: RequestResult) {
        guard stage == .sending else { return }
        switch result {
        case .taken: note(english.isEmpty ? "Sent to Skyfall" : "Sent: \(english)", turn)
        case .unsure: note(english.isEmpty ? "Not sure what you meant. Say it another way." : "Not sure you meant “\(english)”. Say it another way.", turn)
        case .notRunning: note("Skyfall is not open on the Mac", turn)
        case .refused: note("Skyfall did not take it. Try again.", turn)
        }
    }

    private func listen(_ turn: Int, _ microphone: Microphone, hints: [String], send: (String) -> Void) async throws {
        guard await AVAudioApplication.requestRecordPermission() else {
            return note("Turn on the microphone for Sanjaya in Settings", turn)
        }
        let hints = hints + Self.commonApps
        #if TINYASR
        if language != .english {
            guard let said = try await listenWithPack(turn, microphone, language.rawValue, hints: hints) else { return }
            return deliver(said, turn, send: send)
        }
        #endif
        let locale = await DictationTranscriber.supportedLocale(equivalentTo: Self.english) ?? Locale(identifier: "en-US")
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        if let missing = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            if turn == self.turn { text = "Getting English ready, once…" }
            try await missing.downloadAndInstall()
            if turn == self.turn { text = "" }
        }
        guard turn == self.turn else { return }
        // The first time there are questions and a download, and the finger is long gone.
        guard isHeld else { return note("Ready. Hold and talk.", turn) }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let context = AnalysisContext()
        context.contextualStrings = [.general: hints]
        try await analyzer.setContext(context)
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            return note("Could not listen. Try again.", turn)
        }
        guard let sound = try await open(microphone, format, turn) else { return }
        let words = Task {
            var sure = ""
            for try await result in transcriber.results {
                let new = String(result.text.characters)
                if result.isFinal { sure += new }
                if turn == self.turn { text = result.isFinal ? sure : sure + new }
            }
            return sure
        }
        // Goes on until the microphone is off.
        let end = try await analyzer.analyzeSequence(sound)
        if turn == self.turn { stage = .writing }
        if let end { try await analyzer.finalizeAndFinish(through: end) } else { await analyzer.cancelAndFinishNow() }
        deliver(try await words.value, turn, send: send)
    }

    private func open(_ microphone: Microphone, _ format: AVAudioFormat, _ turn: Int) async throws -> AsyncStream<AnalyzerInput>? {
        let sound = try await microphone.start(format)
        guard turn == self.turn else {
            await microphone.stop()
            return nil
        }
        if isHeld {
            stage = .listening
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        } else {
            await microphone.stop()
        }
        return sound
    }

    #if TINYASR
    private func listenWithPack(_ turn: Int, _ microphone: Microphone, _ language: String, hints: [String]) async throws -> String? {
        guard turn == self.turn else { return nil }
        guard isHeld else {
            note("Ready. Hold and talk.", turn)
            return nil
        }
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: VoicePack.sampleRate, channels: 1, interleaved: false)
        else { return nil }
        let loading = Task { [pack] in try await pack.load(language) }
        guard let sound = try await open(microphone, format, turn) else { return nil }
        var samples: [Float] = []
        // Goes on until the microphone is off.
        for await piece in sound {
            guard let data = piece.buffer.floatChannelData else { continue }
            samples += UnsafeBufferPointer(start: data[0], count: Int(piece.buffer.frameLength))
        }
        if turn == self.turn { stage = .writing }
        try await loading.value
        return try await pack.text(of: samples, in: language, hints: hints)
    }
    #endif

    private func deliver(_ words: String, _ turn: Int, send: (String) -> Void) {
        let said = SpokenRequest.withoutGreeting(words.trimmingCharacters(in: .whitespacesAndNewlines))
        guard turn == self.turn else { return }
        guard !said.isEmpty else { return note("Hold the key while you talk", turn) }
        text = said
        stage = .sending
        send(said)
        later = Task {
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled, stage == .sending { note("The Mac did not answer", turn) }
        }
    }

    /// Names a recognizer should know before the app is open.
    private static let commonApps = [
        "Notes", "Safari", "Chrome", "Finder", "Mail", "Messages", "Calendar", "Reminders", "Photos", "Music", "Maps", "Terminal",
        "Preview", "Calculator", "WhatsApp", "Slack",
    ]

    private static var english: Locale {
        Locale.current.language.languageCode == .english ? .current : Locale(identifier: "en-US")
    }

    /// Shown for a moment.
    private func note(_ words: String, _ turn: Int) {
        guard turn == self.turn else { return }
        isHeld = false
        later?.cancel()
        stage = .note(words)
        later = Task {
            try? await Task.sleep(for: .seconds(2.5))
            if !Task.isCancelled { stage = .off }
        }
    }
}

/// The microphone for one turn. Turning it on takes a while, so that happens away from the main thread.
private actor Microphone {
    private let engine = AVAudioEngine()
    private var sound: AsyncStream<AnalyzerInput>.Continuation?
    private var isOver = false

    func start(_ format: AVAudioFormat) throws -> AsyncStream<AnalyzerInput> {
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        guard !isOver else {
            continuation.finish()
            return stream
        }
        try AVAudioSession.sharedInstance().setCategory(.record, mode: .measurement, options: .duckOthers)
        try AVAudioSession.sharedInstance().setActive(true)
        let input = engine.inputNode
        let natural = input.outputFormat(forBus: 0)
        guard natural.sampleRate > 0, let converter = Converter(from: natural, to: format) else { throw CocoaError(.featureUnsupported) }
        // Called on the audio thread.
        input.installTap(onBus: 0, bufferSize: 2048, format: natural) { @Sendable buffer, _ in
            if let ready = converter.convert(buffer) { continuation.yield(AnalyzerInput(buffer: ready)) }
        }
        sound = continuation
        engine.prepare()
        try engine.start()
        return stream
    }

    func stop() {
        guard !isOver else { return }
        isOver = true
        guard let sound else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        sound.finish()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}

/// Only used on the audio thread once it is made.
private final class Converter: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let format: AVAudioFormat

    init?(from natural: AVAudioFormat, to format: AVAudioFormat) {
        guard let converter = AVAudioConverter(from: natural, to: format) else { return nil }
        converter.primeMethod = .none
        self.converter = converter
        self.format = format
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        let room = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
        guard let ready = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return nil }
        // The block is called again until it says there is no more for now.
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        var problem: NSError?
        converter.convert(to: ready, error: &problem) { _, status in
            defer { next = nil }
            status.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        return problem == nil && ready.frameLength > 0 ? ready : nil
    }
}
