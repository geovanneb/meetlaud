package com.meetlaud.app.infra.system

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** The makers whose battery managers end apps get the tip before anything goes wrong (SP-9). */
class BatteryAdviceTest {
    @Test
    fun knownMakersAreRecognizedWhateverTheirCase() {
        assertTrue(SystemBatteryAdvice.makerEndsApps("Xiaomi"))
        assertTrue(SystemBatteryAdvice.makerEndsApps("samsung"))
        assertTrue(SystemBatteryAdvice.makerEndsApps(" HONOR "))
    }

    @Test
    fun otherMakersWaitForAJobToBeEnded() {
        assertFalse(SystemBatteryAdvice.makerEndsApps("Google"))
        assertFalse(SystemBatteryAdvice.makerEndsApps(""))
    }
}
