package com.meetlaud.app.infra.capture

import com.meetlaud.domain.AudioAssembler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.ConcurrentHashMap

/**
 * Encodes raw segments into the final M4A: AAC at 64 kbps mono, about 29 MB an hour, the same file iOS makes. Never
 * deletes the segments: the caller does, once the file is saved.
 *
 * While a meeting is recorded, it encodes each closed segment ahead of time, so Stop has only the last minute left
 * (D-087). When that work is missing, after a crash, or failed, it encodes the whole recording from the segments.
 * Reports progress by bytes, since the size of every segment is known before encoding starts. The counterpart of
 * AACAssembler.swift.
 */
class AacAssembler(private val intervalMillis: Long = 10_000) : AudioAssembler {
    private val ahead = ConcurrentHashMap<String, AheadEncoder>()

    override suspend fun encodeAhead(segments: File, into: File) {
        val encoder = AheadEncoder(segments, intervalMillis)
        if (ahead.putIfAbsent(segments.absolutePath, encoder) == null) encoder.start()
    }

    override suspend fun assemble(segments: File, into: File, progress: (Double) -> Unit): Double {
        ahead.remove(segments.absolutePath)?.finish(into, progress)?.let { return it }
        return withContext(Dispatchers.Default) {
            val parts = SegmentEncoder.parts(segments)
            val total = parts.sumOf { it.length() }
            val encoder = SegmentEncoder(segments)
            try {
                for (part in parts) {
                    encoder.encode(part) { if (total > 0) progress(minOf(encoder.encodedBytes.toDouble() / total, 1.0)) }
                }
                encoder.finish(into)
            } catch (error: Throwable) {
                encoder.discard()
                throw error
            }
        }
    }

    override suspend fun writeWav(segments: File, to: File, progress: (Double) -> Unit) =
        withContext(Dispatchers.IO) { WavWriter.write(segments, to, progress) }
}

/**
 * Encodes a recording while it is still being recorded, so that Stop only has the last minute left (D-087).
 *
 * Every few seconds it looks at the folder and encodes each segment that is closed: every segment but the newest,
 * which the capture writer still appends to. It never touches the segments, which stay the source of truth: if the
 * app ends, this work is lost and recovery encodes everything from them. A failure here only means `assemble` does
 * the whole job, as it did before. The counterpart of AheadEncoder.swift.
 */
@OptIn(ExperimentalCoroutinesApi::class)
internal class AheadEncoder(private val directory: File, private val intervalMillis: Long) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO.limitedParallelism(1))
    private val lock = Mutex()
    private var loop: Job? = null
    private var encoder: SegmentEncoder? = null
    private var hasFailed = false

    fun start() {
        loop = scope.launch {
            while (isActive) {
                delay(intervalMillis)
                lock.withLock { encodeClosed() }
            }
        }
    }

    /** Encodes what is left and saves the file. Returns null when the work done ahead cannot be used. */
    suspend fun finish(into: File, progress: (Double) -> Unit): Double? {
        loop?.cancel()
        return withContext(Dispatchers.Default) { lock.withLock { finishLocked(into, progress) } }
    }

    private fun encodeClosed() {
        if (hasFailed) return
        val parts = SegmentEncoder.parts(directory)
        if (parts.size <= 1) return
        try {
            val encoder = encoder ?: SegmentEncoder(directory).also { encoder = it }
            for (part in parts.subList(encoder.encodedParts, parts.size - 1)) encoder.encode(part)
        } catch (error: Exception) {
            fail()
        }
    }

    private fun finishLocked(into: File, progress: (Double) -> Unit): Double? {
        if (hasFailed) return null
        return try {
            val parts = SegmentEncoder.parts(directory)
            val encoder = encoder ?: SegmentEncoder(directory).also { encoder = it }
            if (encoder.encodedParts > parts.size) throw AssemblyException()
            val total = parts.sumOf { it.length() }
            val report = { if (total > 0) progress(minOf(encoder.encodedBytes.toDouble() / total, 1.0)) }
            report()
            for (part in parts.subList(encoder.encodedParts, parts.size)) encoder.encode(part, report)
            encoder.finish(into).also { this.encoder = null }
        } catch (error: Exception) {
            fail()
            null
        } finally {
            scope.coroutineContext[Job]?.cancel()
        }
    }

    private fun fail() {
        hasFailed = true
        encoder?.discard()
        encoder = null
    }
}
