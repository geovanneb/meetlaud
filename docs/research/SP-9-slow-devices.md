# SP-9. Slow devices and long jobs

**Status:** Phases 1 and 2, and Phase 3 items 1 and 2, built and tested on both platforms (December 2026). The rest proposed.
**Question:** on a slow phone, does every long job keep going, show that it is going, and come back after the system ends the app?

## Why this matters

A person recorded a 3 h 41 min meeting on a Redmi with Meetlaud 1.0.0 for Android and pressed Stop. The recording
screen stopped answering, and the meeting stayed in the list as "Recording" after leaving and reopening the app. The
phone showed 2.89 GB of app data, so the audio was very likely still there. The person could not tell whether the
meeting was lost, and was one "Clear storage" away from losing it.

On a slow phone, every long job lasts many times longer than on the phones we test on. A wait the app does not explain
looks like a crash. Then people force stop the app, clear its data, or uninstall it. Each of those can cost them a
meeting, and costs us the person.

UX-1 and D-079 already gave transcription, summaries, and downloads a progress card. This review looks at what UX-1 did
not cover: the steps around those jobs, and what happens when the job takes an hour instead of a minute.

## What was checked

Every job that can take more than a few seconds, on both platforms, read in the code at `645beee`:

| Job | Shows progress | Survives leaving the app | Survives the process ending | Can hang forever |
|---|---|---|---|---|
| Saving a recording after Stop (`AudioAssembler`) | **No**: "Finishing", every control disabled | Android: the recording service stays up. **iOS: no** background task, the app can be suspended once the microphone stops | Yes, the segments stay and launch recovery encodes them again | **Android: yes**, see finding 1 |
| Launch recovery (`recoverInterrupted`) | **No**: the row says "Recording" | Same as above | Yes, it starts over | Android: yes, same encoder |
| Transcription | Yes (D-079) | Yes: `WorkService` on Android, `BGContinuedProcessingTask` on iOS | Yes, per 3-minute window (D-034) | No |
| Speaker separation | **No**: phase shown, fraction stays at 100% | Inside the transcription lease | Starts over from the beginning | No, but can take tens of minutes |
| Summary | Yes (D-079) | **No on either platform**: stops when the app leaves the foreground, including when the screen turns off (D-047) | Yes, per section | No |
| Ask, search indexing | Yes | No, by design (D-055) | Yes | No |
| Model download | Yes | Yes | Yes | No |

## Findings

### 1. Android can wait forever for the AAC encoder

`AacWriter.drain(untilEnd = true)` loops until `MediaCodec` returns the end-of-stream buffer, with no limit. `finish()`
loops the same way for a free input buffer. If an encoder never returns end of stream, which some vendor encoders
have been reported to do, Stop never ends, throws nothing, and the recording stays "Finishing". Recovery at the next launch uses the
same encoder, so it can hang the same way, now out of sight.

`MediaCodec.createEncoderByType` also lets each phone pick its own AAC encoder, often a vendor one. The Google software
encoder (`c2.android.aac.encoder`) behaves the same on every phone and is fast enough for speech.

iOS uses `AVAudioFile`, which has no such loop. iOS is not affected by this finding.

### 2. Saving a long recording has no progress, on both platforms

The encoder reads every segment again: about 640 MB for 3 h 41 min. On a slow phone, that can take minutes. The
screen shows "Finishing" with every control disabled and nothing that moves. The total size of the segments is known
before encoding starts, so a real fraction is cheap.

**Measured** on a Redmi Note 11 (Snapdragon 680, 4 GB, Android 13), with `AacAssemblerOnDevice`, synthetic speech-like
audio, and the phone in everyday use (little free memory, swap in use):

| Audio | Time to save | Speed |
|---|---|---|
| 60 min | 139 s | 26x real time |
| 10 min, nine runs | 18 to 44 s | 14x to 34x real time |

So a 3 h 41 min meeting takes **6 to 15 minutes** to save on this phone, with no fault at all. The first run after a
rest is the fastest. The encoder itself runs in the system's `media.swcodec` process at about 56% of a core, so the
cost is the round trip per buffer, and the phone's load. Larger input buffers (64 KB instead of 16 KB) and a shorter
wait (1 ms instead of 10 ms) made no measurable difference, and were not kept. Phase 2 is what removes this wait.

### 3. A recording waiting for recovery is shown as "Recording"

`RecordingRow` shows "Recording" for any recording in the `capturing` state. After a crash, a failed save, or during
launch recovery, that row is not recording. It is waiting to be saved, being saved, or could not be saved. Nothing
offers to try again, and recovery runs only when the process starts, not when the person comes back to the app.

### 4. There is no way out when encoding fails

When encoding fails, the segments are kept, which is right (D-028). But the person cannot do anything with them: they
live in private storage, backups are off (D-002), and a release build cannot be read over `adb`. The only hope is a
future version.

### 5. iOS can suspend the app during the save

While recording, the audio background mode keeps the app running. Stop ends the audio session first, then encodes. If
the person locks the phone right after Stop, which is the usual thing to do at the end of a meeting, iOS can suspend
the app within seconds. Encoding then continues only when the app comes back, and if iOS ends the app meanwhile, the
save starts over at the next launch. There is no `beginBackgroundTask` around the save.

### 6. Summaries stop when the screen turns off

Both apps suspend the summary queue when the app leaves the foreground (D-047). On iOS that rule comes from the GPU:
Metal work in the background can crash the app, and `BGContinuedProcessingTask` GPU access is not offered on any
iPhone tested so far ([forum](https://developer.apple.com/forums/thread/816774)). On Android, llama.cpp runs on the CPU,
so the reason does not apply, but the rule was ported anyway.

On a slow phone, a summary of a long meeting can take far longer than the screen stays on. iOS keeps the screen awake
only in the debug probes, and Android never does. So a summary on a slow phone only advances while the person keeps
touching the screen.

### 7. Speaker separation is long and silent on slow phones

The Android diarizer runs pyannote segmentation every 5 seconds and WeSpeaker on up to three voices per window: about
2,660 windows and up to 8,000 voice prints for 3 h 41 min, then clustering repeated for each candidate count (D-081).
The port has no progress callback, so the bar sweeps at 100% for what can be tens of minutes. If the process ends, it
starts over. iOS (FluidAudio) also reports nothing during this phase, which is why the continued processing lease
moves by itself.

### 8. Android does not know how slow the phone is until the first job

The Android catalog has no reference speeds, and nothing sets `probeScore`. Before the first transcription,
`SpeedEvidence` is `Unknown`, so `TranscribePlan` cannot say "about 3 hours" or suggest waiting for a charger. iOS has
one reference device and the same gap on other iPhones (SP-8).

### 9. Engine threads ignore big and little cores

`engineThreads` is half the cores, from 2 to 4. The comment says "the big cores", but the code does not look at
them. A common entry-level chip has 2 fast cores and 6 slow ones, so this gives 4 threads, 2 of them on slow cores.
whisper.cpp and llama.cpp wait for their slowest thread at every step, so this can make the job slower than 2 threads.

### 10. Android's own limits on long work

- **Foreground service time limits.** From Android 15, `dataSync` and `mediaProcessing` services may run 6 hours in
  24, each type counted on its own. Then `onTimeout` is called, and a new service of that type cannot start until the
  person opens the app ([Android](https://developer.android.com/develop/background-work/services/fgs/timeout)).
  `WorkService.onTimeout` stops correctly, but nothing tells the person why the work paused. A slow phone transcribing
  a 3-hour meeting can reach this limit.
- **Manufacturer battery managers.** Xiaomi (MIUI and HyperOS), and others, end apps that run in the background, even
  with a foreground service, unless the person turns on Autostart and sets battery use to "No restrictions"
  ([dontkillmyapp](https://dontkillmyapp.com/xiaomi)). The settings move between versions. `ModelRunStat` already
  records `KILLED` jobs, so the app can tell when this happened.

### 11. No way to diagnose a support request

There is no telemetry, by design. So when someone writes "it froze", we can only guess. Android's bug report needs
developer options, and most people will not get that far.

## The plan

Ordered by harm to the person: losing a meeting first, then not knowing what is happening, then waiting too long.
Every item is for both apps unless it says why not (D-086). Each phase is one or more pull requests of its own.

### Phase 1. Saving a recording never looks stuck and never hangs

The failure that started this review. A pull request of its own.

**Built:** items 1 to 7. The owner approved item 7 on 2026-12-04.

- `SaveProgress` in both `Domain`s, and `RecordingCoordinator.saves`: every recording whose audio is not saved yet,
  with its fraction, start time, and whether the last try failed. Time left follows the same rule as `JobProgress`.
- Saving and recovery hold a `BackgroundWorkLease`, counted, so overlapping saves end it once. iOS: `SavingLease`,
  background time plus a continued processing task (`<bundle>.save.*`) titled with the meeting. Android:
  `WorkServiceLease("saving")`, the work service with its progress notification.
- `SavingCard` on the recording screen, and `RecordingRow` reads the saves from the root (`recordingSaves` in the
  SwiftUI environment, `LocalRecordingSaves` in Compose), so every list shows "Saving" or "Not saved yet".
- Recovery runs at launch and each time the app comes to the front, and a call while one runs does nothing.
- Android: `AacWriter` asks for `c2.android.aac.encoder` by name, writes samples straight into the codec's buffer,
  and every codec wait goes through a `Watchdog` that fails after 30 seconds with no progress.
- Tests: `RecordingCoordinatorTests` (iOS) and `RecordingSavingTest` (Android) for progress, failure, trying again,
  and time left; `WatchdogTest`; `AacAssemblerOnDevice` on a real phone; `RecorderTests` and a `recorder-saving` step
  in both `ParityScreens`, with `--slow-save` (iOS) and `slowSave` (Android) making the fake save slow.
- Still to do by hand: Stop with the screen locked right away on an iPhone, and a real 3-hour recording on the Redmi.

1. **Real progress while saving.** `AudioAssembler.assemble` reports a fraction (bytes read over total bytes). The
   coordinator puts it in the snapshot. The recording screen shows "Saving the audio" with an `ActivityBar`, the
   fraction, elapsed time, and time left once it can be measured (D-079 rules). The ongoing notification on Android
   and the Live Activity on iOS show the same.
2. **A watchdog on the Android encoder.** Every wait in `AacWriter` has a limit. No output for 30 seconds is a
   failure, which throws and keeps the segments, as every other failure does.
3. **One known encoder on Android.** Ask `MediaCodecList` for `c2.android.aac.encoder` (or `OMX.google.aac.encoder`
   on older phones) by name, and fall back to `createEncoderByType` only when it is missing.
4. **Keep the app alive while saving.** iOS: `beginBackgroundTask` around Stop, and a `BGContinuedProcessingTask`
   with real progress when the save is long. Stop is a person's action, which that task requires. Android: the save
   holds `WorkService` as processing work, since the microphone service type should end with the microphone.
5. **An honest state in the list.** A `capturing` recording that is not the current one shows "Saving" with a ring
   while recovery runs, or "Not saved yet · Try again" when it failed. Never "Recording".
6. **Recovery that runs when it should.** Also when the app returns to the foreground, not only at launch, with the
   same progress, and a "Try again" action on the row.
7. **A way out.** When encoding fails twice, offer "Save as WAV": the same samples with a WAV header, written in a
   single pass with no codec, which cannot hang. The person gets a file they can play and share through the share
   sheet, as with any export. Needs a decision: a WAV is about 170 MB an hour.

   **Built (item 7):** `SaveProgress.failures` counts failed tries since the app started, and `canSaveAsWAV` is true
   from the second. `RecordingCoordinator.saveAsWAV` asks `AudioAssembler.writeWAV` for a 44-byte header and the
   segments as they are, into a file the screen picks in the export folder, and leaves the recording and its segments
   alone. A not-saved recording opens from Home and Calendar (`Recording.canOpen`), and the detail screen shows its
   `SavingCard` while it saves, or `NotSavedCard` with "Try again" and, after two failures, "Save as WAV" and the share
   sheet.

Tests: a fake assembler that reports progress and one that never finishes (unit tests on both `Domain`s); an
`AacWriter` test with a codec that never ends the stream; a UI test of the saving card with a slow fake; a row test
for each recovery state. On a real phone: a 3-hour recording on the slowest Android phone we have, and Stop with the
screen locked right away on an iPhone.

### Phase 2. Make Stop almost instant

Saving still means encoding the whole meeting after Stop. The fix is to encode while recording (D-087).

1. Each 1-minute segment is immutable once closed. While recording, the assembler looks at the folder every 10
   seconds and feeds each closed segment, every one but the newest, to one encoder that stays open for the whole
   meeting, writing `encoding.m4a` next to the segments.
2. Stop encodes only the last minute and closes the file: seconds, even for 4 hours.
3. The raw segments stay the source of truth until the M4A is saved (D-028 does not change). If the app ends, the
   half-written file is replaced and recovery encodes everything from the segments, as before. If encoding ahead
   fails, Stop does the same.

**Built:** `AudioAssembler.encodeAhead`, called by `RecordingCoordinator.start` on both platforms, with
`SegmentEncoder` (one encoding, used by both paths) and `AheadEncoder` in each app's capture adapter. The plan first
proposed a stream file put into M4A at Stop. Keeping the M4A file open is simpler, needs no second container step,
and gives the same result, since the file is not needed until it is finished.

Cost: one minute of audio takes 2 to 4 seconds to encode on the Redmi Note 11, a few percent of one core while
recording.

### Phase 3. Long work continues, and says so

1. **Summaries continue in the background on Android.** The language engine declares whether it can run in the
   background (the `LLMCapabilities` idea in `architecture.md`, built as one property). llama.cpp on the CPU can, so on Android a
   summary holds `WorkService` and goes on with the screen off. MLX cannot, so iOS keeps D-047. This is the same
   feature with a capability that differs, not a different feature. Needs a change to D-047.
2. **On iOS, keep the screen on while the person waits for a summary.** While the summary card is on screen and a
   summary runs, the idle timer is off, and the card says so in one line. It turns back on when the summary ends or
   the person leaves. Android does not need it after item 1.

   **Built (items 1 and 2):** `LanguageModelEngine.runsInBackground`, false by default and true for `LlamaRunner`.
   `SummaryCoordinator.enteredBackground()` stops only an engine that cannot run in the background, and the queue
   holds a lease while such an engine works, with the fraction done in Android's notification. The owner approved the
   change to D-047. The summary card says "It goes on with the screen off" on Android, and "The screen stays on until
   the summary is done" on iOS, where it turns the idle timer off while it is on screen.
3. **Progress for speaker separation.** `DiarizationEngine.diarize` takes a progress callback: windows done over
   windows in the file, then one named step for grouping voices. Android's ONNX engine reports per window. On iOS, if
   FluidAudio cannot report, the phase shows elapsed time and the lease keeps its heartbeat.
4. **Explain Android's pauses.** When `WorkService.onTimeout` runs, the job becomes "Paused by Android · Open the app
   to continue", with a notification. Opening the app resumes it.

   **Built (items 3 and 4):** `DiarizationEngine.diarize` takes `progress`. Finding the voices is 90% of the bar
   (`DiarizationProgress.findingShare`), and grouping them is the rest. Android's ONNX engine reports after each
   window, from the samples read over the file's length. FluidAudio reports chunks done from `prepare`, so iOS has a
   real bar too. The coordinators pass only steps of half a percent or more to the screens, and the list badge fills
   its ring as it does while transcribing, with time left once it can be measured. On Android, `WorkService.onTimeout`
   pauses the service's work, posts "Paused by Android. Open the app to continue." once, and does not try to start the
   service again from the background, which Android refuses. Opening the app starts it again for the work still held,
   and removes the notice.
5. **Help with battery managers.** After a job was ended by the system (`KILLED`), or before the first long job on a
   phone whose maker is known to end apps, a card explains it in one line and opens the app's battery settings. Shown
   once, and from Settings at any time. Android only: iOS has no such setting.

   **Built (item 5):** `BatteryAdvice` in the app's shared features, with `SystemBatteryAdvice` in the adapters. The
   tip shows on Home when battery optimization is on for the app (or it is restricted in the background) and either
   the maker is known to end apps or a job was ended (`KILLED`). It opens the app's page in the system settings rather
   than asking for the exemption, which Google Play allows only for a few kinds of apps. Closing it is remembered, and
   Settings > General > Battery use leads to the same page.

### Phase 4. Know the phone, and set expectations before the wait

1. **Threads from big cores.** Count the fastest cores from `cpufreq` (`cpuinfo_max_freq`), and use that many, at
   least 2 and at most 4. Measure the difference on a 2+6 phone before and after.
   **Built:** `EngineThreads` reads `cpu_capacity` for each core and counts the ones with at least half of the
   strongest core's capacity, from 2 to 4. Clock speeds are too close between big and little cores on many chips, so
   without `cpu_capacity` it keeps half the cores. Still to measure on a 2+6 phone.
2. **A short probe after a model is installed.** About 10 seconds of transcription on bundled speech, run once, on the
   charger or when the person opens the model. It sets `probeScore`, so the first long job already shows "about N
   minutes" and can offer to wait for a charger (D-073). This is what SP-8 measures.
3. **Reference speeds for Android.** Fill `reference` in the Android catalog from a few phones across the range: one
   entry-level, one mid-range, one flagship.
4. **A smaller transcription model for slow phones.** On Android, Whisper Small may run slower than real time on an
   entry-level phone, which makes a 3-hour meeting take hours. Whisper Base, quantized, multilingual, MIT licensed,
   is a fraction of the size and several times faster, at some cost in accuracy. Offer it, and let the recommendation
   engine pick it when Small is measured as too slow. iOS already has Apple Speech for this role, so iOS needs no new
   model. Needs a decision and a license check (SP-6).
   **Built:** `whisper-base` (ggml q8_0, 82 MB, MIT) in the Android catalog, at the same pinned revision as Small,
   with quality 2 (1 for Japanese). The recommendation needed no change: Small stays the choice until it is measured
   below `MINIMUM_SPEED_X`, then Base is the best fit and the advisor offers it (`SlowPhoneModelTest`).
5. **A plan before a long summary,** like `TranscribePlan`: expected time, and "Summarize while charging".

   **Built instead, for now:** the summary card shows the time since the model started and, while it writes, the time
   left from its speed so far (`SummaryProgress.continuing` and `estimatedRemaining`, the same rule as `JobProgress`).
   A plan before the start needs a known speed for the language model, which only a probe or reference speeds give.
   Items 2 and 3 are not built: a probe score scales reference speeds, and the Android catalog has none yet. Both need
   runs on real phones first.

### Phase 5. Diagnose without telemetry

1. **A local diagnostic log.** A small rotating file of events and errors: job states, phases, timings, device
   condition, and error names. No meeting titles, no transcript text, no names. Kept on the device only.
2. **"Share diagnostic report"** in Settings > About. The person sees what it contains and sends it through the share
   sheet, to anyone they choose. Nothing leaves on its own, so this keeps the privacy rules. With it, a message like
   the one that started this review comes with the reason attached.

## How to test for slow phones

- **Unit tests with fakes** for every timeout and progress path, on both `Domain`s.
- **A slow Android emulator:** 2 cores, little memory, and `adb shell cmd thermalservice override-status` for heat.
- **Android time limits:** `adb shell am compat enable FGS_INTRODUCE_TIME_LIMITS com.meetlaud.app`, with the limit
  shortened through `device_config`, as Android's documentation describes.
- **Real phones:** a 4 GB entry-level Android phone (a Redmi if possible, for Xiaomi's battery manager) and the oldest
  iPhone that runs iOS 26. A 3-hour recording, Stop with the screen locked, then transcription, speakers, and summary,
  with the time of each step written down here.

## Decisions this plan needs

| About | Proposal |
|---|---|
| Fallback file | When AAC fails twice, the person can save the meeting as WAV |
| Encoding during recording | Encode closed segments while recording, keep raw segments until the M4A is saved (extends D-028) |
| Background summaries | A language engine that can run on the CPU in the background does, with the work service. MLX keeps D-047 |
| Smaller Android model | Whisper Base joins the Android catalog for slow phones |
| Diagnostic report | A local log with no meeting content, shared only by the person |

## Sources

- Android, [Foreground service timeouts](https://developer.android.com/develop/background-work/services/fgs/timeout)
- Apple Developer Forums, [BGContinuedProcessingTask GPU access, no iPhone support?](https://developer.apple.com/forums/thread/816774)
- [Don't kill my app: Xiaomi](https://dontkillmyapp.com/xiaomi)
- [UX-1](UX-1-feedback-review.md), [SP-4](SP-4-capture-resilience.md), and decisions D-028, D-034, D-047, D-073, D-079
