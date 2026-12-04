package com.meetlaud.domain

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.File
import java.time.Instant

/**
 * Whisper Base for slow phones (SP-9), with the real Android catalog: Small stays the choice until it is measured
 * below the target speed on this phone, and then Base takes its place.
 */
class SlowPhoneModelTest {
    @Serializable
    private data class Catalog(val models: List<ModelDescriptor>)

    private val catalog = Json { ignoreUnknownKeys = true }
        .decodeFromString<Catalog>(File("../app/src/main/assets/models.json").readText()).models
    private val phone = DeviceProfile("Entry phone", "entry", physicalMemoryMB = 4000)
    private val engine = RecommendationEngine()

    private fun context(history: List<ModelRunStat>) = RecommendationContext(phone, listOf("pt"), Priority.BALANCED, history)

    @Test
    fun smallIsTheChoiceUntilItIsMeasured() {
        val top = engine.recommend(ModelRole.TRANSCRIPTION, catalog, context(emptyList())).first()
        assertEquals("whisper-small", top.id)
    }

    @Test
    fun baseTakesOverOnceSmallIsMeasuredTooSlow() {
        // An hour in 40 minutes: 1.5x real time, under the 3x target.
        val slow = ModelRunStat("whisper-small", 3600.0, 2400.0, ModelRunStat.Outcome.COMPLETED, Instant.ofEpochSecond(1000))
        val fits = engine.recommend(ModelRole.TRANSCRIPTION, catalog, context(listOf(slow)))
        assertEquals("whisper-base", fits.first().id)
        assertEquals(FitLabel.BEST, fits.first().label)
        assertEquals(FitLabel.MAY_SLOW, fits.first { it.id == "whisper-small" }.label)
    }

    @Test
    fun aModelThatKeepsUpWinsOverOneSlowerThanTheMeeting() {
        // As measured on an entry-level phone: Small at 0.9x real time, Base at 2.5x. Both are under the target, and
        // Small must not win back on quality, or an hour would take more than an hour.
        val small = ModelRunStat("whisper-small", 600.0, 667.0, ModelRunStat.Outcome.COMPLETED, Instant.ofEpochSecond(1000))
        val base = ModelRunStat("whisper-base", 600.0, 240.0, ModelRunStat.Outcome.COMPLETED, Instant.ofEpochSecond(2000))
        val installed = catalog.filter { it.id == "whisper-small" || it.id == "whisper-base" }
        val pick = engine.automaticModel(ModelRole.TRANSCRIPTION, installed, "pt", context(listOf(small, base)))
        assertEquals("whisper-base", pick?.id)
    }

    @Test
    fun aSlowModelStillRunsWhenItIsTheOnlyOne() {
        val small = ModelRunStat("whisper-small", 600.0, 667.0, ModelRunStat.Outcome.COMPLETED, Instant.ofEpochSecond(1000))
        val installed = catalog.filter { it.id == "whisper-small" }
        assertEquals("whisper-small", engine.automaticModel(ModelRole.TRANSCRIPTION, installed, "pt", context(listOf(small)))?.id)
    }
}
