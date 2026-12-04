package com.meetlaud.app.feature.shared

/**
 * Whether the phone's battery manager may end long work, and the way to its setting (SP-9). Android only: many phones,
 * Xiaomi's most of all, end apps in the background to save battery, even while a foreground service runs, and a
 * transcription or a save then stops halfway. iOS has no such setting.
 */
interface BatteryAdvice {
    /** The phone limits Meetlaud's battery use, and its maker is known to end apps, or it already ended a job here. */
    suspend fun shouldAdvise(): Boolean

    /** The tip was closed. It stays closed, and Settings keeps the way to the setting. */
    fun dismiss()

    /** The app's page in the system settings, where battery use can be set to unrestricted. */
    fun openSettings()

    /** For previews and tests: nothing to advise. */
    object None : BatteryAdvice {
        override suspend fun shouldAdvise() = false
        override fun dismiss() = Unit
        override fun openSettings() = Unit
    }
}
