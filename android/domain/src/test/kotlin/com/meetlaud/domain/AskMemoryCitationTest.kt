package com.meetlaud.domain

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant

/**
 * Memories used to sit outside the numbered sources, so an answer from one cited an unrelated meeting. The counterpart
 * of the memory tests in AskTextTests.swift and AskCoordinatorTests.swift.
 */
class AskMemoryCitationTest {
    private val meeting = RecordingID()
    private val excerpts = listOf(
        AskExcerpt(meeting, "Sync", 10.0, text = "Ana: we move the launch to March"),
        AskExcerpt(meeting, "Sync", 20.0, text = "Bruno: I send the deck"),
    )
    private val memory = MemoryItem(text = "The budget code is X42", createdAt = Instant.EPOCH)

    @Test
    fun memoriesAreNumberedAfterTheMeetingsLines() {
        val request = AskPrompts.answer("What is the budget code?", excerpts, emptyList(), listOf(memory), null)
        assertTrue(request.prompt.contains("[3] (Saved by the reader) The budget code is X42"))
        assertFalse("A memory is not a second meeting", request.prompt.contains("(Sync)"))
        assertFalse(request.system.contains("keep in mind"))
    }

    @Test
    fun anAnswerThatRestsOnAMemoryCitesTheMemory() {
        val sources = AskPrompts.sources(excerpts, listOf(memory))
        assertEquals(excerpts.size + 1, sources.size)
        val result = AnswerParser.parse("The budget code is X42 [3].", sources)
        assertEquals("The budget code is X42 [1].", result.body)
        val citation = result.citations.single()
        assertTrue(citation.isMemory)
        assertNull(citation.recordingID)
        assertEquals("The budget code is X42", citation.excerpt)
    }
}
