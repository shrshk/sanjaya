#if DEBUG
import AVFoundation
import SanjayaVideo

/// The spike's table, on standard output and in a file, because an app started with `open` has no terminal.
@MainActor
final class Report {
    private let folder = FileManager.default.temporaryDirectory
    private let mode: CodecSpike.Mode
    private var text = ""

    init(mode: CodecSpike.Mode) { self.mode = mode }

    func line(_ line: String) {
        print(line)
        text += line + "\n"
        do {
            try text.write(to: folder.appending(path: "codec-spike-\(mode.rawValue).txt"), atomically: true, encoding: .utf8)
        } catch {
            print("could not write the report: \(error)")
        }
    }

    func header() {
        line("| Codec | Asked Mbps | Low-latency | Encoded | Encode p50 / p95 / max ms | Decode p50 ms | Mbps | First frame KB | PSNR mean / worst dB |")
        line("|---|---|---|---|---|---|---|---|---|")
    }

    func add(_ settings: EncoderSettings, _ run: EncodeRun) async throws {
        let start = "| \(settings.codecName) | \(settings.megabits) | \(settings.lowLatency ? "on" : "off") |"
        if let refused = run.refused {
            line("\(start) refused: \(refused) | | | | | |")
            return
        }
        guard let encode = LatencySummary(run.milliseconds), let first = run.samples.first, let last = run.samples.last else {
            line("\(start) no frames | | | | | |")
            return
        }
        let quality = try Quality.measure(run)
        let seconds = (last.presentationTimeStamp - first.presentationTimeStamp).seconds
        // The first frame is a keyframe, sent once. The rate is what the stream costs after it.
        let bytes = run.samples.dropFirst().reduce(0) { $0 + $1.totalSampleSize }
        let mean = quality.decibels.reduce(0, +) / Double(max(quality.decibels.count, 1))
        let decode = LatencySummary(quality.decodeMilliseconds)?.p50 ?? .nan
        line(start + String(
            format: " %d of %d | %.1f / %.1f / %.1f | %.1f | %.1f | %d | %.1f / %.1f |",
            run.samples.count, run.submitted, encode.p50, encode.p95, encode.max, decode,
            Double(bytes) * 8 / seconds / 1_000_000, first.totalSampleSize / 1000, mean, quality.decibels.min() ?? .nan))
        let tag = settings.codec == kCMVideoCodecType_H264 ? "h264" : "hevc"
        let name = "codec-spike-\(mode.rawValue)-\(tag)-\(settings.megabits)\(settings.lowLatency ? "" : "-plain").mov"
        try await write(run.samples, to: folder.appending(path: name))
    }

    private func write(_ samples: [CMSampleBuffer], to url: URL) async throws {
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: samples[0].formatDescription)
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: samples[0].presentationTimeStamp)
        for sample in samples {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            guard input.append(sample) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        }
        input.markAsFinished()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }
}
#endif
