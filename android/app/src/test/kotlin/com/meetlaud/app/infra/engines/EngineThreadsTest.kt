package com.meetlaud.app.infra.engines

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Threads only on cores strong enough not to hold every step back (SP-9). */
class EngineThreadsTest {
    @Test
    fun anEntryLevelChipUsesOnlyItsTwoBigCores() {
        // 2 big cores and 6 little ones.
        assertEquals(2, EngineThreads.fromCapacities(listOf(380L, 380, 380, 380, 380, 380, 1024, 1024)))
    }

    @Test
    fun aFlagshipKeepsItsMiddleCores() {
        // 1 prime, 3 middle, and 4 little cores.
        assertEquals(4, EngineThreads.fromCapacities(listOf(400L, 400, 400, 400, 870, 870, 870, 1024)))
    }

    @Test
    fun equalCoresUseAtMostFour() {
        assertEquals(4, EngineThreads.fromCapacities(List(8) { 1024L }))
    }

    @Test
    fun oneStrongCoreStillGetsTwoThreads() {
        assertEquals(2, EngineThreads.fromCapacities(listOf(300L, 300, 300, 300, 300, 300, 300, 1024)))
    }

    @Test
    fun withoutCapacitiesItFallsBackToHalfTheCores() {
        assertNull(EngineThreads.fromCapacities(emptyList()))
        assertNull(EngineThreads.fromCapacities(listOf(1024L, 0)))
        assertEquals(4, EngineThreads.fallback(8))
        assertEquals(2, EngineThreads.fallback(4))
    }
}
