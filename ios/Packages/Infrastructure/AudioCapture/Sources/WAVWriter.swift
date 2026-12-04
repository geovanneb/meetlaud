import Foundation

/// Raw segments into one WAV file: a 44-byte header and the samples as they are. No codec, so nothing can hang or
/// fail half-way except the disk. The way out when the AAC encoder keeps failing (SP-9).
enum WAVWriter {
    private static let chunk = 1 << 20

    static func write(
        segments directory: URL,
        to file: URL,
        progress: @Sendable (Double) -> Void,
    ) throws {
        let parts = try SegmentEncoder.parts(in: directory)
        let total = parts.reduce(Int64(0)) { $0 + $1.bytes }
        guard total > 0 else { throw AssemblyError.noAudio }
        let manager = FileManager.default
        try? manager.removeItem(at: file)
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard manager.createFile(atPath: file.path, contents: header(dataBytes: total)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: file)
        var written: Int64 = 0
        do {
            try output.seekToEnd()
            for part in parts {
                let input = try FileHandle(forReadingFrom: part.url)
                defer { try? input.close() }
                while let data = try input.read(upToCount: chunk), !data.isEmpty {
                    try output.write(contentsOf: data)
                    written += Int64(data.count)
                    progress(min(Double(written) / Double(total), 1))
                }
            }
            try output.close()
        } catch {
            try? output.close()
            try? manager.removeItem(at: file)
            throw error
        }
    }

    /// The canonical PCM header: 16-bit mono at the segments' rate.
    static func header(dataBytes: Int64) -> Data {
        let rate = UInt32(SegmentFormat.sampleRate)
        let bytesPerFrame = UInt16(SegmentFormat.bytesPerFrame)
        let size = UInt32(clamping: dataBytes)
        var data = Data()
        func append(_ text: String) {
            data.append(contentsOf: Array(text.utf8))
        }
        func append(_ value: some FixedWidthInteger) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        append("RIFF")
        append(UInt32(clamping: Int64(size) + 36))
        append("WAVE")
        append("fmt ")
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(rate)
        append(rate * UInt32(bytesPerFrame))
        append(bytesPerFrame)
        append(UInt16(bytesPerFrame * 8))
        append("data")
        append(size)
        return data
    }
}
