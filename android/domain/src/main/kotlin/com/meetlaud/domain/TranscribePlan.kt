package com.meetlaud.domain

import kotlin.math.ceil

/**
 * What a person should know before a long transcription starts: how long it should take, and whether the device is
 * in a good state for it.
 */
data class TranscribePlan(
    /** Expected minutes, as a range when the speed is only estimated. Null when nothing is known about the speed. */
    val minutes: IntRange?,
    val rightNow: RightNow,
    val isCharging: Boolean,
) {
    companion object {
        /** A job this long is worth a word first, even when the device is fine. */
        const val LONG_JOB_MINUTES = 10

        /**
         * [voices] is the speed of separating voices, which runs over the whole meeting after the text. Unknown when
         * there is no voice model, or it never ran here: the time is then the text's alone.
         */
        operator fun invoke(
            duration: TimeInterval,
            speed: SpeedEvidence,
            rightNow: RightNow,
            isCharging: Boolean,
            voices: SpeedEvidence = SpeedEvidence.Unknown,
        ): TranscribePlan {
            // The faster speeds give the shorter time.
            val fast = seconds(duration, speed, voices, fastest = true)
            val slow = seconds(duration, speed, voices, fastest = false)
            val minutes = if (fast == null || slow == null) null else minutes(fast)..maxOf(minutes(fast), minutes(slow))
            return TranscribePlan(minutes, rightNow, isCharging)
        }

        private fun seconds(duration: TimeInterval, speed: SpeedEvidence, voices: SpeedEvidence, fastest: Boolean): Double? {
            if (duration <= 0) return null
            val text = bound(speed, fastest)?.takeIf { it > 0 } ?: return null
            val voice = bound(voices, fastest)?.takeIf { it > 0 }
            return duration / text + (voice?.let { duration / it } ?: 0.0)
        }

        private fun bound(speed: SpeedEvidence, fastest: Boolean): Double? = when (speed) {
            is SpeedEvidence.Measured -> speed.value
            is SpeedEvidence.Estimated -> if (fastest) speed.high else speed.low
            SpeedEvidence.Unknown -> null
        }

        private fun minutes(seconds: Double): Int = maxOf(1, ceil(seconds / 60).toInt())
    }

    /** Short jobs on a device in good shape just start. */
    val deservesNote: Boolean get() = rightNow != RightNow.Great || (minutes?.last ?: 0) >= LONG_JOB_MINUTES

    /** Waiting for a charger only helps when there is no charger yet. */
    val canWaitForCharger: Boolean get() = !isCharging
}
