@preconcurrency import AVFAudio
import Foundation

/// Encodes raw segments, in order, into one M4A file: AAC at 64 kbps mono. Used after Stop for a whole recording, and
/// while recording to encode each segment once it is closed (D-087). Not thread-safe: one queue at a time uses it.
final class SegmentEncoder {
    /// 64 kbps mono is about 29 MB per hour, and is plenty for speech.
    static let bitRate = 64000
    /// The file being written, next to the segments, so that removing the segments removes it too.
    static let fileName = "encoding.m4a"
    private static let chunkFrames = 24000

    let file: URL
    private var output: AVAudioFile?
    private let buffer: AVAudioPCMBuffer
    /// Segments encoded so far, always a prefix of the sorted list.
    private(set) var encodedParts = 0
    private(set) var encodedBytes: Int64 = 0
    private(set) var frames: Int64 = 0

    /// Starts a new file, replacing any that a crash left behind.
    init(directory: URL) throws {
        file = directory.appending(path: Self.fileName)
        try? FileManager.default.removeItem(at: file)
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: SegmentFormat.sampleRate,
            channels: 1,
            interleaved: true,
        ), let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Self.chunkFrames)) else {
            throw AssemblyError.noAudio
        }
        self.buffer = buffer
        output = try AVAudioFile(
            forWriting: file,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: SegmentFormat.sampleRate,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: Self.bitRate,
            ],
            commonFormat: .pcmFormatInt16,
            interleaved: true,
        )
    }

    deinit {
        output?.close()
    }

    /// The segments in the folder, in recording order, with their sizes.
    static func parts(in directory: URL) throws -> [(url: URL, bytes: Int64)] {
        try FileManager.default
            .contentsOfDirectory(at: directory, includingPropertiesForKeys: [.fileSizeKey])
            .filter { $0.pathExtension == SegmentFormat.fileExtension }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { ($0, Int64((try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)) }
    }

    /// Encodes the next segment. `report` gets the bytes read after each chunk.
    func encode(_ part: URL, report: (Int) -> Void = { _ in }) throws {
        guard let output else { throw AssemblyError.noAudio }
        let handle = try FileHandle(forReadingFrom: part)
        defer { try? handle.close() }

        while let data = try handle.read(upToCount: Self.chunkFrames * SegmentFormat.bytesPerFrame), !data.isEmpty {
            // A crash can leave half a sample at the end of the file.
            let count = data.count / SegmentFormat.bytesPerFrame
            guard count > 0, let target = buffer.int16ChannelData?[0] else { break }
            data.withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    memcpy(target, base, count * SegmentFormat.bytesPerFrame)
                }
            }
            buffer.frameLength = AVAudioFrameCount(count)
            try output.write(from: buffer)
            frames += Int64(count)
            encodedBytes += Int64(data.count)
            report(data.count)
        }
        encodedParts += 1
    }

    /// Closes the file and moves it to its final place. Returns the duration.
    func finish(into destination: URL) throws -> TimeInterval {
        output?.close()
        output = nil
        guard frames > 0 else { throw AssemblyError.noAudio }
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: file, to: destination)
        return Double(frames) / SegmentFormat.sampleRate
    }

    /// Closes and removes the file, for when it will not be used.
    func discard() {
        output?.close()
        output = nil
        try? FileManager.default.removeItem(at: file)
    }
}
