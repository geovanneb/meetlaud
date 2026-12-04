package com.meetlaud.domain

import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.lang.reflect.Proxy
import java.nio.file.Files
import java.time.Instant

/**
 * Saving a recording after Stop and after a crash: progress, failures, and trying again. The counterpart of the
 * "Saving" tests in RecordingCoordinatorTests.swift.
 */
class RecordingSavingTest {
    private class Boom : Exception()

    private class Engine : AudioCaptureEngine {
        override val events: Flow<CaptureEvent> = emptyFlow()
        override suspend fun start(directory: File) = Unit
        override suspend fun pause() = Unit
        override suspend fun resume() = Unit
        override suspend fun stop() = Unit
        override suspend fun deactivate() = Unit
        override suspend fun availableInputs(): List<AudioInput> = emptyList()
        override suspend fun selectInput(input: AudioInput) = Unit
    }

    /** Only what the coordinator calls. Anything else fails the test. */
    private class Store : RecordingStore by unused() {
        val all = mutableMapOf<RecordingID, Recording>()
        override suspend fun insert(recording: Recording) { all[recording.id] = recording }
        override suspend fun update(recording: Recording) { all[recording.id] = recording }
        override suspend fun delete(id: RecordingID) { all.remove(id) }
        override suspend fun recording(id: RecordingID): Recording? = all[id]
        override suspend fun recordings(status: RecordingStatus): List<Recording> = all.values.filter { it.status == status }
        override suspend fun insert(marker: Marker) = Unit
        override suspend fun insert(pause: PauseSpan) = Unit
    }

    private class RecordingFolder(private val root: File) : RecordingFiles {
        private val withSegments = mutableSetOf<RecordingID>()
        fun addSegments(id: RecordingID) { withSegments += id }
        override fun segmentsDirectory(id: RecordingID): File { withSegments += id; return File(root, id.toString()) }
        override fun audioFile(id: RecordingID) = File(root, "$id.m4a")
        override fun attachmentsDirectory(id: RecordingID) = root
        override fun prepare(id: RecordingID) = Unit
        override fun copyAttachment(name: String, source: RecordingID, destination: RecordingID) = Unit
        override fun removeSegments(id: RecordingID) { withSegments -= id }
        override fun removeAll(id: RecordingID) { withSegments -= id }
        override fun hasSegments(id: RecordingID) = id in withSegments
        override fun availableBytes() = 10_000_000_000L
    }

    private class Assembler : AudioAssembler {
        var error: Exception? = null
        var steps: List<Double> = emptyList()
        var whileSaving: (suspend () -> Unit)? = null
        val encodingAhead = mutableListOf<File>()

        override suspend fun encodeAhead(segments: File, into: File) {
            encodingAhead += segments
        }

        override suspend fun assemble(segments: File, into: File, progress: (Double) -> Unit): TimeInterval {
            steps.forEach(progress)
            whileSaving?.invoke()
            error?.let { throw it }
            return 12.0
        }

        val wavFiles = mutableListOf<File>()

        override suspend fun writeWav(segments: File, to: File, progress: (Double) -> Unit) {
            wavFiles += to
            progress(1.0)
        }
    }

    private class Activity : RecordingActivityPresenter {
        override suspend fun begin(title: String) = Unit
        override suspend fun update(status: CaptureStatus, recorded: TimeInterval) = Unit
        override suspend fun end() = Unit
    }

    private class Lease : BackgroundWorkLease {
        val log = mutableListOf<String>()
        override suspend fun begin(title: String) { log += "begin $title" }
        override suspend fun update(progress: Double) = Unit
        override suspend fun end() { log += "end" }
    }

    private class Harness {
        val store = Store()
        val files = RecordingFolder(Files.createTempDirectory("saving").toFile())
        val assembler = Assembler()
        val lease = Lease()
        val coordinator = RecordingCoordinator(Engine(), store, files, assembler, Activity(), lease)
    }

    /** Progress arrives from the encoder's thread, so it is in once the coordinator has handled it. */
    private suspend fun waitFor(condition: () -> Boolean) {
        repeat(500) {
            if (condition()) return
            delay(2)
        }
    }

    @Test
    fun encodingStartsWithTheRecordingSoStopHasLittleLeft() = runBlocking {
        val harness = Harness()
        val id = harness.coordinator.start("Sync")
        assertEquals(listOf(harness.files.segmentsDirectory(id)), harness.assembler.encodingAhead)
    }

    @Test
    fun savingKeepsTheAppRunningUntilTheFileIsSaved() = runBlocking {
        val harness = Harness()
        harness.coordinator.start("Sync")
        harness.coordinator.stop()
        assertTrue(harness.coordinator.currentSaves.isEmpty())
        assertEquals(listOf("begin Sync", "end"), harness.lease.log)
    }

    @Test
    fun whileSavingTheRecordingIsListedAsSavingWithItsFraction() = runBlocking {
        val harness = Harness()
        val id = harness.coordinator.start("Sync")
        harness.assembler.steps = listOf(0.4)
        var seen: SaveProgress? = null
        harness.assembler.whileSaving = {
            waitFor { harness.coordinator.currentSaves[id]?.fraction == 0.4 }
            seen = harness.coordinator.currentSaves[id]
        }

        harness.coordinator.stop()

        assertEquals(0.4, seen!!.fraction, 0.0)
        assertFalse(seen!!.hasFailed)
    }

    @Test
    fun aFailedSaveIsListedAsNotSavedYetAndTheLeaseEnds() = runBlocking {
        val harness = Harness()
        val id = harness.coordinator.start("Sync")
        harness.assembler.error = Boom()
        assertTrue(runCatching { harness.coordinator.stop() }.exceptionOrNull() is Boom)
        assertEquals(true, harness.coordinator.currentSaves[id]?.hasFailed)
        assertEquals(RecordingStatus.CAPTURING, harness.store.all[id]?.status)
        assertTrue(harness.files.hasSegments(id))
        assertEquals(listOf("begin Sync", "end"), harness.lease.log)
    }

    @Test
    fun tryingAgainSavesWhatFailedBefore() = runBlocking {
        val harness = Harness()
        val id = harness.coordinator.start("Sync")
        harness.assembler.error = Boom()
        runCatching { harness.coordinator.stop() }

        harness.assembler.error = null
        val recovered = harness.coordinator.recoverInterrupted()

        assertEquals(listOf(id), recovered.map { it.id })
        assertEquals(RecordingStatus.READY, harness.store.all[id]?.status)
        assertTrue(harness.coordinator.currentSaves.isEmpty())
    }

    @Test
    fun afterTheSecondFailureTheAudioCanBeKeptAsAWav() = runBlocking {
        val harness = Harness()
        val id = harness.coordinator.start("Sync")
        harness.assembler.error = Boom()
        runCatching { harness.coordinator.stop() }
        assertEquals(false, harness.coordinator.currentSaves[id]?.canSaveAsWav)

        harness.coordinator.recoverInterrupted()
        assertEquals(2, harness.coordinator.currentSaves[id]?.failures)
        assertEquals(true, harness.coordinator.currentSaves[id]?.canSaveAsWav)

        val file = File("/tmp/Sync.wav")
        harness.coordinator.saveAsWav(id, file)
        assertEquals(listOf(file), harness.assembler.wavFiles)
        // Still waiting to be saved, with all of its audio.
        assertTrue(harness.files.hasSegments(id))
        assertEquals(RecordingStatus.CAPTURING, harness.store.all[id]?.status)
    }

    @Test
    fun aRecordingStillBeingRecordedIsNeverWrittenAsAWav() = runBlocking {
        val harness = Harness()
        val id = harness.coordinator.start("Sync")
        assertTrue(runCatching { harness.coordinator.saveAsWav(id, File("/tmp/Sync.wav")) }.exceptionOrNull() is RecordingException)
    }

    @Test
    fun failedRecoveryKeepsTheSegmentsAndSaysSo() = runBlocking {
        val harness = Harness()
        val lost = Recording(title = "Lost", createdAt = Instant.now(), status = RecordingStatus.CAPTURING)
        harness.store.insert(lost)
        harness.files.addSegments(lost.id)
        harness.assembler.error = Boom()

        val recovered = harness.coordinator.recoverInterrupted()

        assertTrue(recovered.isEmpty())
        assertTrue(harness.files.hasSegments(lost.id))
        assertEquals(true, harness.coordinator.currentSaves[lost.id]?.hasFailed)
        assertEquals(listOf("begin Lost", "end"), harness.lease.log)
    }

    @Test
    fun timeLeftAppearsOnlyOnceItCanBeMeasured() {
        val start = Instant.ofEpochSecond(0)
        assertNull(SaveProgress(0.5, start).estimatedRemaining(start.plusSeconds(4)))
        assertNull(SaveProgress(0.01, start).estimatedRemaining(start.plusSeconds(60)))
        assertNotNull(SaveProgress(0.25, start).estimatedRemaining(start.plusSeconds(60)))
        assertEquals(180.0, SaveProgress(0.25, start).estimatedRemaining(start.plusSeconds(60))!!, 0.001)
        assertNull(SaveProgress(0.5, start, hasFailed = true).estimatedRemaining(start.plusSeconds(60)))
    }
}

private inline fun <reified T> unused(): T =
    Proxy.newProxyInstance(T::class.java.classLoader, arrayOf(T::class.java)) { _, method, _ ->
        throw UnsupportedOperationException(method.name)
    } as T
