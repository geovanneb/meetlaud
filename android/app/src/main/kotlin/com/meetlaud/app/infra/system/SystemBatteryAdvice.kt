package com.meetlaud.app.infra.system

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import com.meetlaud.app.feature.shared.BatteryAdvice
import com.meetlaud.domain.ModelRunStat
import com.meetlaud.domain.ModelUsageStore

/**
 * The battery tip from the phone's own state (SP-9). It opens the app's page in the system settings, which every
 * maker has, instead of asking for the exemption directly: that needs a permission Google Play allows only for a few
 * kinds of apps, and the person should choose it.
 */
class SystemBatteryAdvice(
    private val context: Context,
    private val usage: ModelUsageStore,
    private val preferences: AppPreferences,
) : BatteryAdvice {
    override suspend fun shouldAdvise(): Boolean {
        if (preferences.bool(DISMISSED_KEY) == true || !isRestricted()) return false
        return makerEndsApps(Build.MANUFACTURER) || runCatching { usage.stats() }.getOrDefault(emptyList()).any { it.outcome == ModelRunStat.Outcome.KILLED }
    }

    override fun dismiss() = preferences.setBool(DISMISSED_KEY, true)

    override fun openSettings() {
        val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null))
        runCatching { context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }

    /** Battery optimization is on for the app, or the person restricted it in the background. */
    private fun isRestricted(): Boolean {
        val power = context.getSystemService(PowerManager::class.java)
        val activity = context.getSystemService(ActivityManager::class.java)
        return power?.isIgnoringBatteryOptimizations(context.packageName) == false || activity?.isBackgroundRestricted == true
    }

    companion object {
        private const val DISMISSED_KEY = "battery.tipDismissed"

        /** Makers whose phones are known to end apps in the background beyond what Android itself does. */
        private val strictMakers = setOf("xiaomi", "redmi", "poco", "huawei", "honor", "oppo", "realme", "oneplus", "vivo", "samsung", "meizu", "asus", "tecno", "infinix", "itel", "motorola")

        internal fun makerEndsApps(manufacturer: String): Boolean = manufacturer.lowercase().trim() in strictMakers
    }
}
