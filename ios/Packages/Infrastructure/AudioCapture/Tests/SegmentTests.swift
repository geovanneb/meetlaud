@testable import AudioCapture
@preconcurrency import AVFAudio
import Foundation
import Synchronization
import Testing

struct SegmentTests {
    private let directory: URL

    init() throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private func write(seconds: Double, to writer: PCMSegmentWriter) throws {
        let frames = Int(seconds * SegmentFormat.sampleRate)
        let samples = (0 ..< frames).map { Int16(sin(Double($0) * 0.05) * 8000) }
        try samples.withUnsafeBufferPointer { try writer.append($0) }
    }

    private func parts() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    @Test func `audio rolls over into numbered segments`() throws {
        let writer = PCMSegmentWriter(directory: directory, segmentDuration: 1)
        try write(seconds: 2.5, to: writer)
        try writer.close()
        #expect(try parts() == ["part-000001.pcm", "part-000002.pcm", "part-000003.pcm"])
        #expect(writer.framesWritten == 60000)
    }

    @Test func `assembling produces audio of the same length`() async throws {
        let writer = PCMSegmentWriter(directory: directory, segmentDuration: 1)
        try write(seconds: 2.5, to: writer)
        try writer.close()

        let output = directory.appending(path: "final.m4a")
        let duration = try await AACAssembler().assemble(segments: directory, into: output)

        #expect(abs(duration - 2.5) < 0.001)
        let file = try AVAudioFile(forReading: output)
        #expect(abs(Double(file.length) / file.processingFormat.sampleRate - 2.5) < 0.2)
    }

    /// The reason this format exists. No close, no flush: this is what a crash leaves behind.
    @Test func `audio from an abandoned writer is fully recoverable`() async throws {
        do {
            let writer = PCMSegmentWriter(directory: directory, segmentDuration: 1)
            try write(seconds: 1.5, to: writer)
        }
        let output = directory.appending(path: "final.m4a")
        let duration = try await AACAssembler().assemble(segments: directory, into: output)
        #expect(abs(duration - 1.5) < 0.001)
    }

    @Test func `half a sample at the end of a file is tolerated`() async throws {
        let writer = PCMSegmentWriter(directory: directory, segmentDuration: 10)
        try write(seconds: 1, to: writer)
        try writer.close()
        let handle = try FileHandle(forWritingTo: directory.appending(path: "part-000001.pcm"))
        try handle.seekToEnd()
        try handle.write(contentsOf: Data([0x01]))
        try handle.close()

        let output = directory.appending(path: "final.m4a")
        let duration = try await AACAssembler().assemble(segments: directory, into: output)
        #expect(abs(duration - 1) < 0.001)
    }

    @Test func `segments survive assembly`() async throws {
        let writer = PCMSegmentWriter(directory: directory, segmentDuration: 10)
        try write(seconds: 1, to: writer)
        try writer.close()
        _ = try await AACAssembler().assemble(segments: directory, into: directory.appending(path: "final.m4a"))
        #expect(try parts().contains("part-000001.pcm"))
    }

    @Test func `no audio is an error, and leaves no file`() async throws {
        let output = directory.appending(path: "final.m4a")
        await #expect(throws: AssemblyError.self) {
            try await AACAssembler().assemble(segments: directory, into: output)
        }
        #expect(!FileManager.default.fileExists(atPath: output.path))
    }

    /// While recording, closed segments are encoded ahead, so Stop starts with most of the work done (D-087).
    @Test func `closed segments are encoded while recording`() async throws {
        let writer = PCMSegmentWriter(directory: directory, segmentDuration: 1)
        try write(seconds: 3.5, to: writer)
        let assembler = AACAssembler(interval: .milliseconds(50))
        let output = directory.appending(path: "final.m4a")
        await assembler.encodeAhead(segments: directory, into: output)
        let encoding = directory.appending(path: SegmentEncoder.fileName)
        for _ in 0 ..< 100 where !FileManager.default.fileExists(atPath: encoding.path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(300))
        try write(seconds: 1, to: writer)
        try writer.close()

        let fractions = Fractions()
        let duration = try await assembler.assemble(segments: directory, into: output) { fractions.add($0) }

        #expect(abs(duration - 4.5) < 0.001)
        #expect((fractions.all.first ?? 0) > 0.6)
        #expect(fractions.all.last == 1)
        let file = try AVAudioFile(forReading: output)
        #expect(abs(Double(file.length) / file.processingFormat.sampleRate - 4.5) < 0.2)
        #expect(!FileManager.default.fileExists(atPath: encoding.path))
        #expect(try parts().contains("part-000001.pcm"))
    }

    /// After a crash, the half-written file from before is replaced, and everything is encoded again.
    @Test func `a file left by a crash is replaced`() async throws {
        let writer = PCMSegmentWriter(directory: directory, segmentDuration: 1)
        try write(seconds: 2, to: writer)
        try writer.close()
        try Data(repeating: 7, count: 500).write(to: directory.appending(path: SegmentEncoder.fileName))

        let output = directory.appending(path: "final.m4a")
        let duration = try await AACAssembler().assemble(segments: directory, into: output)
        #expect(abs(duration - 2) < 0.001)
    }

    @Test func `the WAV fallback holds every sample after a standard header`() throws {
        let writer = PCMSegmentWriter(directory: directory, segmentDuration: 1)
        try write(seconds: 2.5, to: writer)
        try writer.close()
        let file = directory.appending(path: "out/Meeting.wav")
        let steps = Mutex<[Double]>([])

        try WAVWriter.write(segments: directory, to: file) { fraction in steps.withLock { $0.append(fraction) } }

        let audio = try AVAudioFile(forReading: file)
        #expect(audio.length == 60000)
        #expect(audio.fileFormat.sampleRate == SegmentFormat.sampleRate)
        #expect(audio.fileFormat.channelCount == 1)
        #expect(steps.withLock { $0.last } == 1)
        // The segments stay: the WAV is a copy, not a move.
        #expect(try parts().filter { $0.hasSuffix(".pcm") }.count == 3)
    }
}

private final class Fractions: Sendable {
    private let values = Mutex<[Double]>([])
    var all: [Double] {
        values.withLock { $0 }
    }

    func add(_ value: Double) {
        values.withLock { $0.append(value) }
    }
}
