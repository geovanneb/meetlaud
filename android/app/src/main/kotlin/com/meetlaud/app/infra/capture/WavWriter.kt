package com.meetlaud.app.infra.capture

import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Raw segments into one WAV file: a 44-byte header and the samples as they are. No codec, so nothing can hang or fail
 * half-way except the disk. The way out when the AAC encoder keeps failing (SP-9). The counterpart of WAVWriter.swift.
 */
internal object WavWriter {
    private const val CHUNK = 1 shl 20

    fun write(segments: File, to: File, progress: (Double) -> Unit) {
        val parts = SegmentEncoder.parts(segments)
        val total = parts.sumOf { it.length() }
        if (total <= 0) throw IllegalStateException("No audio in ${segments.name}")
        to.parentFile?.mkdirs()
        to.delete()
        var written = 0L
        try {
            FileOutputStream(to).use { output ->
                output.write(header(total))
                val buffer = ByteArray(CHUNK)
                for (part in parts) {
                    part.inputStream().use { input ->
                        while (true) {
                            val read = input.read(buffer)
                            if (read <= 0) break
                            output.write(buffer, 0, read)
                            written += read
                            progress(minOf(written.toDouble() / total, 1.0))
                        }
                    }
                }
                output.fd.sync()
            }
        } catch (error: Throwable) {
            to.delete()
            throw error
        }
    }

    /** The canonical PCM header: 16-bit mono at the segments' rate. */
    fun header(dataBytes: Long): ByteArray {
        val size = dataBytes.coerceAtMost(UInt.MAX_VALUE.toLong() - 36).toInt()
        val rate = SegmentFormat.SAMPLE_RATE
        val bytesPerFrame = SegmentFormat.BYTES_PER_FRAME
        return ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN).apply {
            put("RIFF".toByteArray())
            putInt(size + 36)
            put("WAVE".toByteArray())
            put("fmt ".toByteArray())
            putInt(16)
            putShort(1)
            putShort(1)
            putInt(rate)
            putInt(rate * bytesPerFrame)
            putShort(bytesPerFrame.toShort())
            putShort((bytesPerFrame * 8).toShort())
            put("data".toByteArray())
            putInt(size)
        }.array()
    }
}
