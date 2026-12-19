import Domain
import Foundation
@preconcurrency import WhisperKit

/// Runs Whisper on the Neural Engine, from files already on the device.
public actor WhisperKitEngine: TranscriptionEngine {
    private var whisper: WhisperKit?
    private var loadedModelID: String?

    /// Pieces run side by side. Two keeps memory and heat close to one piece at a time, which this app must hold
    /// for hours; the default of four is meant for short clips.
    private static let concurrentPieces = 2

    public init() {}

    public func prepare(model: ModelDescriptor, folder: URL?) async throws {
        guard loadedModelID != model.id else { return }
        guard let folder else { throw TranscriptionError.modelNotInstalled }
        // Without a local tokenizer, WhisperKit silently downloads one. That would break the app's main promise,
        // from inside a dependency that no check can see, so a missing file stops here.
        let modelFolder = folder.appending(path: "model")
        for file in ["tokenizer.json", "tokenizer_config.json"] {
            guard FileManager.default.fileExists(atPath: folder.appending(path: file).path) else {
                throw TranscriptionError.missingModelFiles
            }
        }
        let config = WhisperKitConfig(
            modelFolder: modelFolder.path,
            tokenizerFolder: folder,
            // Nothing on the GPU. iOS refuses GPU work from an app in the background, and transcription goes on
            // there. WhisperKit's default puts the spectrogram on the GPU: every piece then failed as soon as the
            // person left the app, and came back as silence. The spectrogram is small, so the CPU loses little.
            // WhisperKit 1.x has no prefill model, so these three are every model it runs.
            computeOptions: ModelComputeOptions(
                melCompute: .cpuOnly,
                audioEncoderCompute: .cpuAndNeuralEngine,
                textDecoderCompute: .cpuAndNeuralEngine,
            ),
            verbose: false,
            logLevel: .none,
            prewarm: true,
            load: true,
            download: false,
        )
        whisper = try await WhisperKit(config)
        loadedModelID = model.id
    }

    public func transcribe(
        _ window: AudioWindow,
        language: String?,
        hints _: [String],
        progress: @escaping @Sendable (Double) -> Void,
    ) async throws -> WindowResult {
        guard let whisper else { throw TranscriptionError.modelNotInstalled }
        let options = Self.options(language: language)
        // Whisper invents words for audio with nothing in it ("Thank you." is its favorite), so a piece with no
        // signal never reaches it. A muted microphone and a gap in an imported file look like this.
        let pieces = Self.pieces(of: window.samples).filter { !Self.isSilent($0.audioSamples) }
        guard !pieces.isEmpty else {
            progress(1)
            return WindowResult(segments: [], language: nil)
        }
        var results: [TranscriptionResult] = []
        var done = 0
        for batch in stride(from: 0, to: pieces.count, by: Self.concurrentPieces) {
            try Task.checkCancellation()
            let slice = Array(pieces[batch ..< min(batch + Self.concurrentPieces, pieces.count)])
            for (piece, heard) in try await zip(slice, decode(slice, with: whisper, options: options)) {
                let best = language == nil ? try await better(than: heard, for: piece, with: whisper) : heard
                results += best.results
            }
            done += slice.count
            progress(Double(done) / Double(pieces.count))
        }
        let segments = results.flatMap(\.segments).map { segment in
            SpeechSegment(start: Double(segment.start), end: Double(segment.end), text: segment.text)
        }
        return WindowResult(segments: segments, language: Self.language(of: results.map { ($0.language, $0.text) }))
    }

    /// The language that most of the window's text came out in. A piece with no words does not count: Whisper
    /// still names a language for a quiet opening, and one heard as Russian labeled an hour of English.
    static func language(of pieces: [(language: String, text: String)]) -> String? {
        var letters: [String: Int] = [:]
        for piece in pieces where !piece.language.isEmpty {
            let count = piece.text.count { $0.isLetter }
            if count > 0 { letters[piece.language, default: 0] += count }
        }
        return letters.max { $0.value < $1.value || ($0.value == $1.value && $0.key > $1.key) }?.key
    }

    /// Cuts the window at its pauses into pieces of up to 30 seconds, the length Whisper was trained on. One long
    /// piece makes it seek through silence, which is where it invents text and repeats itself.
    private static func pieces(of samples: [Float]) -> [AudioChunk] {
        var start = 0
        return pieceEnds(samples).map { end in
            defer { start = end }
            return AudioChunk(seekOffsetIndex: start, audioSamples: Array(samples[start ..< end]))
        }
    }

    /// Where each piece ends, as `WhisperCppEngine.pieceEnds` on Android. Whisper detects the language of a piece
    /// from its start, so a piece that runs from one person into the next is heard in the first one's language, and
    /// the second one's words come out translated: on an 18-minute meeting in seven languages, English turned into
    /// Portuguese. A change of speaker is usually the quietest moment around, so each cut is the quietest half second
    /// from 8 s to 30 s into the piece. WhisperKit's chunker searched only the second half, which left 10 of 17
    /// changes of speaker inside a piece, and this 2 (SP-9). A mild preference for later pauses keeps the encoder
    /// passes down. The tail keeps 5 s.
    static func pieceEnds(_ samples: [Float]) -> [Int] {
        let rate = WhisperKit.sampleRate
        let maximum = 30 * rate
        guard samples.count > maximum else { return [samples.count] }
        let frame = rate / 50
        var energy = [Double](repeating: 0, count: samples.count / frame + 1)
        for index in 1 ..< energy.count {
            var sum = 0.0
            for sample in samples[(index - 1) * frame ..< index * frame] {
                sum += Double(sample) * Double(sample)
            }
            energy[index] = energy[index - 1] + sum
        }
        var ends: [Int] = []
        var start = 0
        while samples.count - start > maximum {
            let first = (start + shortestPiece * rate) / frame
            let last = min(start + maximum, samples.count - 5 * rate) / frame
            var best = last
            var lowest = Double.infinity
            for index in first ... last {
                let quiet = energy[index + 13] - energy[index - 12]
                let score = quiet * (1 + laterPreference * Double(last - index) / Double(last - first))
                if score <= lowest {
                    best = index
                    lowest = score
                }
            }
            start = best * frame
            ends.append(start)
        }
        ends.append(samples.count)
        return ends
    }

    /// Seconds a piece runs at least before it may be cut, unless the window ends.
    private static let shortestPiece = 8
    /// How much a pause at the start of the search must be quieter than one at its end to win.
    private static let laterPreference = 0.25

    /// Nothing above −60 dBFS. Far below any voice once the window has been leveled, and far below room noise, so
    /// a quiet room still goes to the model. Only true silence is skipped.
    static func isSilent(_ samples: [Float]) -> Bool {
        !samples.contains { abs($0) >= 0.001 }
    }

    /// The hints are not given to Whisper as a prompt. WhisperKit 0.18 ends a piece as soon as the model predicts
    /// "end of text" while the prompt is still being fed in, which it does for most prompts: the piece comes back
    /// with no text and no error. Every window that had hints was saved empty, so a meeting kept only its first
    /// three minutes, the one window that runs without a prompt while the language is detected. Fixed upstream
    /// in 1.1 (argmax-oss-swift #514), which this app now uses, but giving the hints back to Whisper changes the
    /// transcripts and needs its own evaluation. Until then, spellings are corrected in the text instead, by
    /// `VocabularyCorrector`.
    ///
    /// The prompt does carry the language, also when it is detected. Without it the decoder starts with no language at
    /// all and drifts into English: Japanese came out translated. But WhisperKit detects the language again on every
    /// retry, at a higher temperature, so a hard piece got a language by chance. A detected language gets one try here,
    /// and `better(than:for:with:)` takes the hard pieces.
    static func options(language: String?) -> DecodingOptions {
        DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: language,
            temperatureFallbackCount: language == nil ? 0 : 5,
            usePrefillPrompt: true,
            detectLanguage: language == nil,
            skipSpecialTokens: true,
            wordTimestamps: false,
            concurrentWorkerCount: concurrentPieces,
        )
    }

    /// No language in the prompt, so the decoder goes by what it hears.
    static let freeOptions = DecodingOptions(
        verbose: false, task: .transcribe, usePrefillPrompt: false, detectLanguage: true, skipSpecialTokens: true,
        wordTimestamps: false, concurrentWorkerCount: concurrentPieces,
    )

    public func unload() async {
        await whisper?.unloadModels()
        whisper = nil
        loadedModelID = nil
    }
}
