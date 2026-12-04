package com.meetlaud.app.infra.capture

import com.meetlaud.app.infra.audio.AacWriter
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

class AssemblyException : Exception("noAudio")

/**
 * Encodes raw segments, in order, into one M4A file: AAC at 64 kbps mono. Used after Stop for a whole recording, and
 * while recording to encode each segment once it is closed (D-087). Not thread-safe: one thread at a time uses it.
 * The counterpart of SegmentEncoder.swift.
 */
class SegmentEncoder(directory: File) {
    companion object {
        const val BIT_RATE = 64000
        /** The file being written, next to the segments, so that removing the segments removes it too. */
        const val FILE_NAME = "encoding.m4a"
        private const val CHUNK_FRAMES = 24000

        /** The segments in the folder, in recording order. */
        fun parts(directory: File): List<File> =
            directory.listFiles { file -> file.extension == SegmentFormat.FILE_EXTENSION }?.sortedBy { it.name } ?: emptyList()
    }

    val file = File(directory, FILE_NAME)
    private val writer: AacWriter
    private val bytes = ByteArray(CHUNK_FRAMES * SegmentFormat.BYTES_PER_FRAME)
    private val samples = ShortArray(CHUNK_FRAMES)

    /** Segments encoded so far, always a prefix of the sorted list. */
    var encodedParts = 0
        private set
    var encodedBytes = 0L
        private set
    val frames: Long get() = writer.frames

    init {
        // A crash can leave a half-written file behind.
        file.delete()
        writer = AacWriter(file, SegmentFormat.SAMPLE_RATE, BIT_RATE)
    }

    /** Encodes the next segment. `report` runs after each chunk. */
    fun encode(part: File, report: () -> Unit = {}) {
        FileInputStream(part).use { input ->
            while (true) {
                val read = readFully(input, bytes)
                // A crash can leave half a sample at the end of the file.
                val count = read / SegmentFormat.BYTES_PER_FRAME
                if (count <= 0) break
                ByteBuffer.wrap(bytes, 0, count * 2).order(ByteOrder.LITTLE_ENDIAN).asShortBuffer().get(samples, 0, count)
                writer.write(samples, count)
                encodedBytes += read
                report()
            }
        }
        encodedParts += 1
    }

    /** Closes the file and moves it to its final place. Returns the duration. */
    fun finish(into: File): Double {
        writer.finish()
        if (writer.frames <= 0) throw AssemblyException()
        into.delete()
        if (!file.renameTo(into)) throw AssemblyException()
        return writer.frames.toDouble() / SegmentFormat.SAMPLE_RATE
    }

    /** Closes and removes the file, for when it will not be used. */
    fun discard() {
        runCatching { writer.close() }
        file.delete()
    }
}

/** As many bytes as fit, or fewer only at the end of the file. InputStream.readNBytes needs Android 13. */
private fun readFully(input: InputStream, bytes: ByteArray): Int {
    var total = 0
    while (total < bytes.size) {
        val read = input.read(bytes, total, bytes.size - total)
        if (read < 0) break
        total += read
    }
    return total
}
