#if TINYASR
import Foundation
import TinyASR

/// Writes down Hindi and Telugu on this device, with Telegram's TinyASR. Keeps the pack of one language in memory.
actor VoicePack {
    static let sampleRate = 16_000.0
    private let folder: URL
    private var models: OpaquePointer?
    private var language = ""

    init(folder: URL) { self.folder = folder }

    isolated deinit { tinyasr_free(models) }

    func unload() {
        tinyasr_free(models)
        models = nil
    }

    /// Takes a moment, so it is done while the person talks.
    func load(_ language: String) throws {
        guard self.language != language || models == nil else { return }
        tinyasr_free(models)
        self.language = language
        models = tinyasr_load_file(
            folder.appending(path: "\(language).tzf").path, folder.appending(path: "vad.onnx").path, nil, 0)
        guard models != nil else { throw CocoaError(.fileReadCorruptFile) }
        tinyasr_set_threads(models, 2)
    }

    func text(of samples: [Float], in language: String, hints: [String]) throws -> String {
        try load(language)
        guard let file = tinyasr_file_new(models, language, 0, nil, 0) else { throw CocoaError(.featureUnsupported) }
        defer { tinyasr_file_free(file) }
        tinyasr_file_set_context(file, hints.joined(separator: " "), nil, nil, 0)
        // Without a little silence around it, it can miss a short command altogether.
        let silence = [Float](repeating: 0, count: Int(Self.sampleRate * 0.3))
        for part in [silence, samples, silence] { tinyasr_file_push(file, part, part.count) }
        tinyasr_file_finish(file)
        var words: [String] = []
        while let json = tinyasr_file_next(file) {
            words += try JSONDecoder().decode([Word].self, from: Data(String(cString: json).utf8)).map(\.text)
        }
        return words.joined(separator: " ")
    }

    private struct Word: Decodable { let text: String }
}
#endif
