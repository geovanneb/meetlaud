package com.meetlaud.domain

import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.lang.reflect.Proxy
import java.util.UUID

/**
 * Leaving the app during a summary (D-047): an engine that cannot run in the background stops, and one that can goes
 * on and holds the lease. The counterpart of the background tests in SummaryCoordinatorTests.swift.
 */
class SummaryBackgroundTest {
    private val template = SummaryTemplate(
        name = "Test", category = TemplateCategory.GENERAL, instructions = "Summarize.",
        sections = listOf(TemplateSection("Key points"), TemplateSection("Tasks", SectionKind.TASKS)),
    )
    private val model = ModelDescriptor(id = "llm", displayName = "LLM", roles = listOf(ModelRole.CHAT), runtime = ModelRuntime.LLAMA_CPP, languages = listOf("en"))

    private class Store : SummaryStore by unused() {
        val summaries = java.util.concurrent.ConcurrentHashMap<UUID, Summary>()
        val jobs = java.util.concurrent.ConcurrentHashMap<UUID, SummaryJob>()
        override suspend fun summaries(id: RecordingID) = summaries.values.filter { it.recordingID == id }
        override suspend fun save(summary: Summary) { summaries[summary.id] = summary }
        override suspend fun save(summary: Summary, job: SummaryJob) { summaries[summary.id] = summary; jobs[job.summaryID] = job }
        override suspend fun complete(summary: Summary) { summaries[summary.id] = summary; jobs.remove(summary.id) }
        override suspend fun deleteSummary(id: UUID) { summaries.remove(id) }
        override suspend fun summaryJobs() = jobs.values.toList()
        override suspend fun save(job: SummaryJob) { jobs[job.summaryID] = job }
        override suspend fun deleteSummaryJob(summaryID: UUID) { jobs.remove(summaryID) }
    }

    private class Transcripts(private val id: RecordingID) : TranscriptStore by unused() {
        override suspend fun transcript(id: RecordingID) = Transcript(id, "m", "en", isComplete = true)
        override suspend fun segments(id: RecordingID) = (0 until 2).map {
            TranscriptSegment(recordingID = this.id, start = it.toDouble(), end = it + 1.0, text = "This is a sentence that Ana said in the meeting, number $it.")
        }
    }

    private class Speakers : SpeakerStore by unused() {
        override suspend fun speakers(id: RecordingID) = emptyList<Speaker>()
    }

    private class Engine(override val runsInBackground: Boolean) : LanguageModelEngine {
        override suspend fun prepare(model: ModelDescriptor, folder: File?) = Unit
        override suspend fun unload() = Unit
        override fun generate(request: LanguageRequest): Flow<String> = flow {
            delay(30)
            emit("- A point from number 1 [1]")
        }
    }

    private class Lease : BackgroundWorkLease {
        val log = mutableListOf<String>()
        override suspend fun begin(title: String) { synchronized(log) { log += "begin" } }
        override suspend fun update(progress: Double) = Unit
        override suspend fun end() { synchronized(log) { log += "end" } }
    }

    private inner class Harness(runsInBackground: Boolean) {
        val id = RecordingID()
        val store = Store()
        val lease = Lease()
        val coordinator = SummaryCoordinator(
            store, Transcripts(id), Speakers(), Engine(runsInBackground), ModelArbiter(),
            models = { if (it == "llm") model to null else null },
            lease = lease,
        )

        suspend fun firstSectionDone() = waitFor { store.summaries.values.firstOrNull()?.sections?.isNotEmpty() == true }
    }

    private suspend fun waitFor(condition: () -> Boolean) {
        repeat(1000) {
            if (condition()) return
            delay(2)
        }
    }

    @Test
    fun leavingTheAppStopsAnEngineThatCannotRunInTheBackground() = runBlocking {
        val harness = Harness(runsInBackground = false)
        val summary = harness.coordinator.enqueue(harness.id, template, "llm", "en")
        harness.firstSectionDone()
        harness.coordinator.enteredBackground()
        assertEquals(1, harness.store.jobs[summary]?.nextSection)
        assertEquals(SummaryProgress.Phase.WAITING, harness.coordinator.currentProgress[summary]?.phase)
        assertTrue("Nothing holds the app open for work that stopped", harness.lease.log.isEmpty())
    }

    @Test
    fun anEngineThatCanRunInTheBackgroundGoesOnAndHoldsTheAppOpen() = runBlocking {
        val harness = Harness(runsInBackground = true)
        val summary = harness.coordinator.enqueue(harness.id, template, "llm", "en")
        harness.firstSectionDone()
        harness.coordinator.enteredBackground()
        waitFor { harness.store.jobs.isEmpty() && harness.lease.log.size == 2 }
        assertEquals(true, harness.store.summaries[summary]?.isComplete)
        assertEquals(listOf("begin", "end"), harness.lease.log)
    }
}

private inline fun <reified T> unused(): T =
    Proxy.newProxyInstance(T::class.java.classLoader, arrayOf(T::class.java)) { _, method, _ ->
        throw UnsupportedOperationException(method.name)
    } as T
