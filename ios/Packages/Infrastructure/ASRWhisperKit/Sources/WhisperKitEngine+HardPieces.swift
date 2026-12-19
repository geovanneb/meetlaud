import Domain
import WhisperKit

/// What Whisper made of one piece, and how sure it was.
struct HeardPiece {
    var results: [TranscriptionResult]

    private var spoken: [TranscriptionSegment] {
        results.flatMap(\.segments).filter { $0.text.contains(where: \.isLetter) }
    }

    /// The average log probability of the words, weighted by how long each phrase is. Nil when there are none.
    var confidence: Float? {
        let seconds = spoken.reduce(0) { $0 + max($1.duration, 0.1) }
        guard seconds > 0 else { return nil }
        return spoken.reduce(0) { $0 + $1.avgLogprob * max($1.duration, 0.1) } / seconds
    }

    /// Text that loops compresses far better than speech. The limit is Whisper's own.
    var loops: Bool {
        spoken.contains { $0.compressionRatio > 2.4 }
    }

    var isHard: Bool {
        guard let confidence else { return true }
        return loops || confidence < -0.5
    }

    /// How much was written. Japanese says in one character what takes about three letters in the other languages.
    var amount: Int {
        spoken.reduce(0) { total, segment in
            total + segment.text.unicodeScalars.reduce(0) {
                $0 + ((0x3040 ... 0x9FFF).contains($1.value) ? 3 : $1.properties.isAlphabetic ? 1 : 0)
            }
        }
    }

    /// Another reading has to be clearly surer to replace this one, and may not get there by leaving words out.
    func isBeaten(by other: HeardPiece, margin: Float) -> Bool {
        guard let theirs = other.confidence, !other.loops else { return false }
        guard let ours = confidence, !loops else { return true }
        guard other.amount * 10 >= amount * 8 else { return false }
        return theirs > ours + margin
    }
}

// MARK: - Pieces that are hard to hear

extension WhisperKitEngine {
    /// One reading of each piece, with times from the start of the window. On the actor, which owns `whisper`.
    func decode(
        _ pieces: [AudioChunk],
        with whisper: WhisperKit,
        options: DecodingOptions,
    ) async throws -> [HeardPiece] {
        // WhisperKit's own chunking logs a failed piece and drops it, so a failure looked like silence and the
        // window was saved as done. Here a failed piece fails the window, and nothing is saved for it.
        let outcomes = await whisper.transcribeWithOptions(
            audioArrays: pieces.map(\.audioSamples),
            decodeOptionsArray: Array(repeating: options, count: pieces.count),
            seekOffsets: pieces.map(\.seekOffsetIndex),
        )
        guard outcomes.count == pieces.count else { throw TranscriptionError.engineFailed }
        return try zip(pieces, outcomes).map { piece, outcome in
            let offset = Float(piece.seekOffsetIndex) / Float(WhisperKit.sampleRate)
            let results = try outcome.get()
            for result in results {
                result.segments = result.segments.map {
                    TranscriptionUtilities.updateSegmentTimings(segment: $0, seekTime: offset)
                }
            }
            return HeardPiece(results: results)
        }
    }

    /// A piece heard with little confidence often holds two languages, or was given the wrong one. It is cut where the
    /// language changes, each part getting its own, or else read again without a language, and the surest reading
    /// stays.
    func better(
        than heard: HeardPiece,
        for piece: AudioChunk,
        with whisper: WhisperKit,
    ) async throws -> HeardPiece {
        // People say ten or more letters a second. Far fewer can be a quiet room, or a language left out: of Japanese
        // followed by English, only the English was written, and with confidence.
        let seconds = piece.audioSamples.count / WhisperKit.sampleRate
        let isThin = heard.amount < 6 * seconds
        guard heard.isHard || isThin else { return heard }
        try Task.checkCancellation()
        if let cut = try await languageChange(in: piece.audioSamples, with: whisper) {
            let parts = [
                AudioChunk(seekOffsetIndex: piece.seekOffsetIndex, audioSamples: Array(piece.audioSamples[..<cut])),
                AudioChunk(
                    seekOffsetIndex: piece.seekOffsetIndex + cut,
                    audioSamples: Array(piece.audioSamples[cut...]),
                ),
            ].filter { !Self.isSilent($0.audioSamples) }
            let split = try await HeardPiece(
                results: decode(parts, with: whisper, options: Self.options(language: nil)).flatMap(\.results),
            )
            let saysMore = !split.isHard && split.amount * 10 > heard.amount * 13
            if saysMore || heard.isBeaten(by: split, margin: 0) { return split }
        }
        guard heard.isHard else { return heard }
        let free = try await decode([piece], with: whisper, options: Self.freeOptions)[0]
        return heard.isBeaten(by: free, margin: 0.05) ? free : heard
    }

    /// Listens to eight seconds at a time, and finds the pause nearest to where the language changes for good.
    func languageChange(in samples: [Float], with whisper: WhisperKit) async throws -> Int? {
        let rate = WhisperKit.sampleRate
        var heard: [String] = []
        for start in stride(from: 0, through: samples.count - Self.listen * rate, by: Self.hop * rate) {
            try Task.checkCancellation()
            try await heard
                .append(
                    whisper.detectLangauge(audioArray: Array(samples[start ..< start + Self.listen * rate]))
                        .language,
                )
        }
        guard let index = Self.change(in: heard) else { return nil }
        // A listen takes the language of most of it, so the change is near the middle of the two that differ.
        return Self.quietest(
            samples,
            from: (index * Self.hop - 1) * rate,
            to: min((index * Self.hop + 5) * rate, samples.count - rate),
        )
    }

    private static let listen = 8
    private static let hop = 4

    /// The first listen of a second language that the next listen confirms. One alone is a guess.
    static func change(in heard: [String]) -> Int? {
        guard heard.count >= 3 else { return nil }
        return (1 ... heard.count - 2).first { heard[$0] != heard[$0 - 1] && heard[$0] == heard[$0 + 1] }
    }

    /// The middle of the quietest half second in a range.
    static func quietest(_ samples: [Float], from start: Int, to end: Int) -> Int {
        let frame = WhisperKit.sampleRate / 50
        var best = (position: start, energy: Float.infinity)
        for position in stride(from: start, to: end, by: frame) {
            let range = max(0, position - 12 * frame) ..< min(samples.count, position + 13 * frame)
            let energy = samples[range].reduce(0) { $0 + $1 * $1 }
            if energy < best.energy { best = (position, energy) }
        }
        return best.position
    }
}
