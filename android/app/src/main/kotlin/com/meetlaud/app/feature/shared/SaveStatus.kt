package com.meetlaud.app.feature.shared

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import com.meetlaud.app.designsystem.ActivityBar
import com.meetlaud.app.designsystem.PrimaryAction
import com.meetlaud.app.designsystem.ProgressRing
import com.meetlaud.app.designsystem.SecondaryAction
import com.meetlaud.app.designsystem.Ds
import com.meetlaud.app.designsystem.DsType
import com.meetlaud.app.designsystem.Spacing
import com.meetlaud.app.designsystem.StatusBadge
import com.meetlaud.app.designsystem.Tone
import com.meetlaud.app.designsystem.dsCard
import com.meetlaud.app.localization.L10n
import com.meetlaud.domain.Recording
import com.meetlaud.domain.RecordingID
import com.meetlaud.domain.SaveProgress
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.File
import java.time.Duration
import java.time.Instant

/** Recordings whose audio is not saved yet, provided once at the root, so every list shows them the same way. */
val LocalRecordingSaves = compositionLocalOf<Map<RecordingID, SaveProgress>> { emptyMap() }

/** What a screen can do about a recording whose audio is not saved yet. Provided once at the root, as the saves. */
class RecordingSaveActions(
    val retry: () -> Unit = {},
    val saveAsWav: suspend (RecordingID, File) -> Unit = { _, _ -> },
)

val LocalRecordingSaveActions = compositionLocalOf { RecordingSaveActions() }

/**
 * A recording whose save failed, opened from a list. It says that the audio is safe, and offers to try again. After
 * more than one failure, it also offers a WAV file: the same audio with no codec, which the person can share or keep,
 * so a meeting is never out of reach because one phone's encoder fails (SP-9). The counterpart of NotSavedCard.swift.
 */
@Composable
fun NotSavedCard(recording: Recording, progress: SaveProgress, modifier: Modifier = Modifier) {
    val actions = LocalRecordingSaveActions.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var wavFile by remember(recording.id) { mutableStateOf<File?>(null) }
    var isWriting by remember { mutableStateOf(false) }
    var wavFailed by remember { mutableStateOf(false) }
    Column(modifier.dsCard().testTag("recording.notSaved"), verticalArrangement = Arrangement.spacedBy(Spacing.compact)) {
        Text(L10n.Recorder.notSavedTitle, style = DsType.heading, color = Ds.primaryText.value, modifier = Modifier.semantics { heading() })
        Text(L10n.Recorder.notSavedNote, style = DsType.note, color = Ds.secondaryText.value)
        SecondaryAction(L10n.Recorder.retrySave, Modifier.testTag("notSaved.retry"), symbol = "arrow.clockwise") { actions.retry() }
        if (progress.canSaveAsWav) {
            Text(L10n.Recorder.saveWAVNote, style = DsType.note, color = Ds.secondaryText.value)
            val file = wavFile
            when {
                file != null -> PrimaryAction(L10n.Recorder.shareWAV, Modifier.fillMaxWidth().testTag("notSaved.shareWAV"), symbol = "square.and.arrow.up") {
                    Sharing.shareFile(context, file, "audio/wav")
                }
                isWriting -> Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) { ProgressRing(null) }
                else -> PrimaryAction(L10n.Recorder.saveWAV, Modifier.fillMaxWidth().testTag("notSaved.saveWAV"), symbol = "waveform") {
                    isWriting = true
                    wavFailed = false
                    scope.launch {
                        val target = File(File(Sharing.exportFolder(context), "wav-${recording.id}"), "${wavFileName(recording.title)}.wav")
                        runCatching { actions.saveAsWav(recording.id, target) }
                            .onSuccess { wavFile = target }
                            .onFailure { wavFailed = true }
                        isWriting = false
                    }
                }
            }
            if (wavFailed) Text(L10n.Recorder.saveWAVFailed, style = DsType.note, color = Ds.secondaryText.value)
        }
    }
}

/** The title as a file name: no characters a file system or a share target would refuse. */
internal fun wavFileName(title: String): String {
    val cleaned = title.split(Regex("[/\\\\:?%*|\"<>\n\r\t]")).joinToString(" ").trim()
    return if (cleaned.isEmpty()) "Meetlaud" else cleaned.take(80)
}

/**
 * Saving a recording's audio after Stop. On a slow phone, a long meeting takes minutes, and a screen with nothing
 * moving reads as a crash. So it shows what the transcription card shows: a bar that fills, the percentage, the time
 * that has passed, and the time left once it can be measured (D-079). The counterpart of SaveStatus.swift.
 *
 * `progress` is null until the encoder has started, while the microphone is released.
 */
@Composable
fun SavingCard(progress: SaveProgress?, modifier: Modifier = Modifier) {
    val fraction = progress?.takeIf { !it.hasFailed && it.fraction > 0 }?.fraction
    var now by remember { mutableStateOf(Instant.now()) }
    LaunchedEffect(Unit) {
        while (true) {
            delay(1000)
            now = Instant.now()
        }
    }
    Column(modifier.dsCard().testTag("recorder.saving"), verticalArrangement = Arrangement.spacedBy(Spacing.compact)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(L10n.Recorder.savingTitle, style = DsType.heading, color = Ds.primaryText.value, modifier = Modifier.weight(1f).semantics { heading() })
            Spacer(Modifier.width(Spacing.small))
            if (fraction != null) Text(percent(fraction), style = DsType.meta.copy(fontFeatureSettings = "tnum"), color = Ds.primaryText.value)
        }
        ActivityBar(fraction)
        timing(progress, now)?.let { Text(it, style = DsType.note.copy(fontFeatureSettings = "tnum"), color = Ds.secondaryText.value) }
        Text(L10n.Recorder.savingNote, style = DsType.note, color = Ds.secondaryText.value)
    }
}

private fun timing(progress: SaveProgress?, now: Instant): String? {
    if (progress == null || progress.hasFailed) return null
    val elapsed = L10n.Feedback.elapsed(abbreviatedDuration(Duration.between(progress.startedAt, now).seconds.toDouble()))
    val left = progress.estimatedRemaining(now) ?: return elapsed
    return listOf(elapsed, L10n.Feedback.remaining(abbreviatedDuration(left))).joinToString(" · ")
}

/**
 * A recording opens once it is saved, and also while its audio is being saved or could not be saved yet, so the person
 * can follow the save or keep the audio another way (SP-9). Never while it is being recorded. As SaveStatus.swift.
 */
fun Recording.canOpen(saves: Map<RecordingID, SaveProgress>): Boolean = status == com.meetlaud.domain.RecordingStatus.READY || id in saves

/** The state of the recording in a list, in place of its duration. */
val SaveProgress.statusText: String
    get() = if (hasFailed) L10n.Recorder.statusNotSaved else L10n.Recorder.statusFinishing

/** Working with the percentage while saving. Attention, not an error, when it failed: the audio is kept. */
@Composable
fun SaveBadge(progress: SaveProgress, modifier: Modifier = Modifier) {
    if (progress.hasFailed) {
        StatusBadge(L10n.Recorder.notSavedBadge, Tone.ATTENTION, modifier, symbol = "arrow.clockwise")
    } else {
        StatusBadge(L10n.Recorder.savingPercent(percent(progress.fraction)), Tone.WORKING, modifier, fraction = progress.fraction)
    }
}
