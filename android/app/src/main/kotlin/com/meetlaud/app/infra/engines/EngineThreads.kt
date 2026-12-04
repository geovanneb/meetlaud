package com.meetlaud.app.infra.engines

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import java.io.File

/** The threads a model may use. The big cores, at most four, so the phone stays cool for an hour-long meeting. */
internal val engineThreads: Int = EngineThreads.count()

/**
 * How many threads the engines get. whisper.cpp, llama.cpp, and ONNX Runtime split each step evenly and wait for the
 * slowest thread, so a thread on a little core slows every step down. A common entry-level chip has 2 big cores and
 * 6 little ones, where half the cores (the rule before) put 2 of 4 threads on little cores (SP-9).
 *
 * The kernel's `cpu_capacity` says how strong each core is. A core counts when it has at least half the capacity of
 * the strongest one, which keeps a flagship's middle cores and leaves out little ones. Without that file, half the
 * cores, as before: clock speeds are too close between big and little cores on many chips to tell them apart.
 */
internal object EngineThreads {
    private const val MIN = 2
    private const val MAX = 4

    fun count(): Int = fromCapacities(capacities()) ?: fallback(Runtime.getRuntime().availableProcessors())

    internal fun fromCapacities(values: List<Long>): Int? {
        if (values.size < 2 || values.any { it <= 0 }) return null
        val strongest = values.max()
        return values.count { it * 2 >= strongest }.coerceIn(MIN, MAX)
    }

    internal fun fallback(cores: Int): Int = (cores / 2).coerceIn(MIN, MAX)

    private fun capacities(): List<Long> {
        val cores = File("/sys/devices/system/cpu").listFiles { file -> file.name.matches(Regex("cpu[0-9]+")) } ?: return emptyList()
        return cores.map { core -> runCatching { File(core, "cpu_capacity").readText().trim().toLong() }.getOrDefault(0L) }
    }
}

/** One native call at a time per engine, off the main thread, as an actor is on iOS. */
@OptIn(ExperimentalCoroutinesApi::class)
internal fun engineLane() = Dispatchers.IO.limitedParallelism(1)

/** The one model file in a folder, by extension. The catalog names it, but the folder is what is on disk. */
internal fun modelFile(folder: File?, extension: String): File? =
    folder?.walkTopDown()?.firstOrNull { it.isFile && it.name.endsWith(extension) }
