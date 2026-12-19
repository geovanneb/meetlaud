@testable import ASRWhisperKit
import Testing
import WhisperKit

private struct Phrase {
    let text: String
    let seconds: Float
    let logprob: Float
}

private func piece(_ phrases: [Phrase], ratio: Float = 1.5) -> HeardPiece {
    var start: Float = 0
    let segments = phrases.map { phrase in
        defer { start += phrase.seconds }
        return TranscriptionSegment(
            start: start, end: start + phrase.seconds, text: phrase.text, avgLogprob: phrase.logprob,
            compressionRatio: ratio,
        )
    }
    return HeardPiece(results: [TranscriptionResult(
        text: phrases.map(\.text).joined(separator: " "), segments: segments, language: "en",
        timings: TranscriptionTimings(),
    )])
}

/// How a piece that is hard to hear, often because it holds two languages, is found and read again.
struct HardPiecesTests {
    @Test func `the language changes where the next listen confirms it`() {
        #expect(WhisperKitEngine.change(in: ["ja", "ja", "en", "en", "en"]) == 2)
        #expect(WhisperKitEngine.change(in: ["pt", "es", "pt"]) == nil, "One listen alone is a guess")
        #expect(WhisperKitEngine.change(in: ["de", "de", "de", "de"]) == nil)
        #expect(WhisperKitEngine.change(in: ["fr", "de"]) == nil, "Too few listens to tell")
    }

    @Test func `the cut goes in the quietest half second of the range`() {
        var samples = [Float](repeating: 0.5, count: 16000 * 10)
        for index in 16000 * 6 ..< 16000 * 6 + 8000 {
            samples[index] = 0
        }
        let cut = WhisperKitEngine.quietest(samples, from: 16000 * 4, to: 16000 * 9)
        #expect(abs(cut - (16000 * 6 + 4000)) <= 320)
    }

    @Test func `a piece with no words, a loop, or a low confidence is hard`() {
        #expect(piece([Phrase(text: "Good morning, everyone.", seconds: 2, logprob: -0.2)]).isHard == false)
        #expect(piece([]).isHard)
        #expect(piece([Phrase(text: "...", seconds: 2, logprob: -0.1)]).isHard, "Punctuation alone is no words")
        #expect(piece([Phrase(text: "We will send it.", seconds: 3, logprob: -0.9)]).isHard)
        #expect(piece([Phrase(text: "the plan the plan the plan", seconds: 3, logprob: -0.1)], ratio: 3).isHard)
    }

    @Test func `a Japanese character counts as three letters`() {
        #expect(piece([Phrase(text: "会議", seconds: 1, logprob: -0.1)]).amount == 6)
        #expect(piece([Phrase(text: "Hi, all.", seconds: 1, logprob: -0.1)]).amount == 5)
    }

    @Test func `a surer reading wins, unless it leaves words out`() {
        let unsure = piece([Phrase(text: "We will send the budget to the team by Friday.", seconds: 4, logprob: -0.8)])
        #expect(unsure.isBeaten(
            by: piece([Phrase(
                text: "Nós vamos enviar o orçamento para a equipe na sexta.",
                seconds: 4,
                logprob: -0.2,
            )]),
            margin: 0.05,
        ))
        #expect(
            !unsure.isBeaten(by: piece([Phrase(text: "Friday.", seconds: 1, logprob: -0.1)]), margin: 0.05),
            "Most of the words are gone",
        )
        #expect(!unsure.isBeaten(
            by: piece([Phrase(text: "We will send the budget to the team on Friday.", seconds: 4, logprob: -0.78)]),
            margin: 0.05,
        ))
        #expect(piece([]).isBeaten(by: unsure, margin: 0.05), "Any words beat none")
    }

    @Test func `a detected language is in the prompt, and gets one try`() {
        let detected = WhisperKitEngine.options(language: nil)
        #expect(detected.usePrefillPrompt && detected.detectLanguage)
        #expect(detected.temperatureFallbackCount == 0)
        let chosen = WhisperKitEngine.options(language: "pt")
        #expect(chosen.usePrefillPrompt && !chosen.detectLanguage && chosen.temperatureFallbackCount == 5)
        #expect(!WhisperKitEngine.freeOptions.usePrefillPrompt)
    }
}
