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

## Android memory and rendering review, December 2026

At 16 kHz each three-minute mono float window takes 11,520,000 bytes. The default coroutine channel could
queue 64 windows, about 703 MiB. This is a capacity calculation. The iOS cursor already pulls one window at
a time. Android now uses a rendezvous channel so the reader can prepare one window during inference, then
suspends until the consumer takes it. Filtering and leveling reuse the private sample array, avoiding two
full-window allocations. The unit test compares the result sample for sample with separate filter buffers.

The recorder reads meter levels during drawing. Controls see whole seconds and receive status changes,
warnings and markers immediately. Progress indicators run continuous animations only for unknown durations.

On a Redmi Note 11 with Android 13, the ten-minute synthetic AAC tests took 41.1 seconds to save from scratch
and 10.6 seconds after Stop with advance encoding. These are individual debug runs. Repeat them with
AacAssemblerOnDevice and compare time after Stop separately from total CPU time.

### Model selection

Compare the same audio with a fixed language and speaker settings. Record thermal state, peak memory, decoder
time and total job time. Automatic captions measure disagreement. Accuracy needs a human reference with turns
and overlapping speech.

| Task | Public evidence | What to verify locally |
|---|---|---|
| Transcription | [Qwen3-ASR multilingual benchmarks](https://huggingface.co/Qwen/Qwen3-ASR-0.6B/blob/main/README.md) include Portuguese in MLS. | Compare Whisper Base and Small first. A challenger needs a mobile runtime and measurements in all four languages. |
| Speaker turns | [Community-1](https://huggingface.co/pyannote-community/speaker-diarization-community-1) reports 19.9% diarization error on AMI SDM against 22.7% for the legacy pipeline. | Evaluate the complete Android pipeline including clustering. The score cannot be assigned to individual ONNX components. |
| Voice matching | [WeSpeaker checkpoints](https://github.com/wenet-e2e/wespeaker/blob/master/docs/pretrained.md) report speaker verification results. | Measure false matches and misses across microphones and meetings at the app's threshold. |
| Summaries and Ask | [Qwen3.5](https://huggingface.co/Qwen/Qwen3.5-2B) reports 61.2 for 2B and 52.1 for 0.8B on non-thinking IFEval. | Check factual support, source timestamps and cancellation with quantized weights. |
| Search | [Qwen3 Embedding](https://huggingface.co/Qwen/Qwen3-Embedding-0.6B) publishes multilingual MTEB results. | Check cross-language retrieval, latency and index size. |

### Device observations

On the same Redmi, the bundled English clip ran at 0.7 times real time with Small and 2.1 times with Base
(four threads). Both recovered the test phrase. In a separate 42.496-second Portuguese microphone capture,
the app logged 355.815 seconds with Small and 69.900 seconds with Base, including speaker separation.
The first run was under memory pressure during USB testing. Build, cache state and background activity
differed. These two jobs illustrate the range of waits a person might see. Do not use them as catalog speeds.

Against an aligned 42-second automatic caption excerpt, the word edit distances were 49 for Small and 69 for
Base over 165 reference words, ignoring case, punctuation and accents. This one excerpt is insufficient to
change the quality rankings. A second controlled test with three synthesized voices and six turns on the JVM
separated all three with roughly ten-second turns. With roughly five-second turns the original pipeline merged two
voices. The Android adapter now checks for a pause inside a local speaker mask before extracting voice prints.
When a spare channel is available, at least 400 ms of inactivity or quiet between two runs with at least two
seconds of audible speech each lets the adapter compare them separately. Clustering can still assign both
prints to one person. The exact-count path and the two-second meeting-wide rule (D-078) are unchanged.
The iOS adapter receives clustered turns from FluidAudio and has no equivalent ONNX mask.

Two short three-voice dialogues now passed all six assignments each. A single-voice control with pauses
kept one speaker and an alternating two-voice control kept two. These synthetic cases do not establish a
real-world error rate. Background noise can mask pauses and simultaneous speakers can still be missed.

The Android speaker adapter now copies selected frames as blocks into one scratch buffer per job. Its mel
filters iterate over their nonzero weights in the original order. On the host JVM, seven paired runs on ten
seconds of generated audio gave identical float outputs. Median filter-bank time fell from 9.2 to 4.9 ms.
This measures only feature extraction. ONNX inference and speaker clustering are separate costs.

### Multilingual microphone replay on the Redmi

Play a mono mix through laptop speakers and record through the phone microphone. Use three speakers,
one per language, with one second of silence after each excerpt. The short mix has two rounds of 20 s
each in Portuguese, Spanish and English. The long mix has 64 s each in Portuguese, English and Spanish.
Keep both recordings and run each model on the same saved input with automatic language and speaker
count. Count persisted speakers, excluding unassigned segments. Report the app's model run time, which
includes speaker separation. This is a debug build, one pass per configuration, with changing thermal
state. No speaker overlap or same-language conversation was tested in this replay.

- The coordinator adds the start of the checkpoint window when saving a phrase. The Android Whisper
  adapter used to add it too. The 200 s recording produced 12 phrases starting beyond the recording,
  the last ending at 375 s. WhisperKit already returned times relative to the window.
- Within each three-minute checkpoint, Android now searches for a low-energy half second to cut the
  next piece between 15 and 30 s, leaving at least 5 s for the tail. As on iOS, automatic language
  detection runs per piece when the engine receives no language. Both coordinators retain the original language request throughout a run. A language explicitly
  chosen by the user stays fixed. A resumed job still uses the language saved with its checkpoint.
  A failed piece fails the entire checkpoint. Consecutive identical timestamped phrases without
  pauses or numbers use the same six-repeat marker as loops within a single phrase (D-080).
- Overlapping ten-second windows can hear the same utterance twice. In the Android ONNX adapter,
  when either group occurs only within a single window or adjacent pair, use the existing distinctness
  criterion for merging. Preserve the stricter linkage threshold for two independently recurring groups.
  Applying the looser criterion everywhere merged two of the three synthetic voices. Repeat the one-,
  two- and three-voice controls after changing this rule. Exact counts bypass the automatic thresholds.
- The Android decoder caches the filter coefficients for integral and half-integral sample steps.
  Other rates retain their fractional positions. iOS uses AVAudioConverter. Both detail screens avoid
  fetching versions and transcript rows on every speaker progress tick.

In a separate device microbenchmark, run 150 packets of 1,024 deterministic samples at 24 kHz
through the previous and cached 16 kHz converters, then flush. Alternate their order, check every
output packet for equality and time with the monotonic clock. After one warm-up pair, five measured
pairs had medians of 1,403 ms and 61 ms respectively. All packets matched exactly. This speedup
applies only to resampling, not AAC decoding, speech recognition or voice separation.

For recording UI performance, reset Android gfxinfo at playback start, after 35 s and again after 55 s.
Before isolating waveform drawing, the median and p95 frame times were 38/73 then 36/73 ms. After the
change they were 32/73 then 32/77 ms. These were different inputs on a debug build. Tail latency did
not improve consistently. Measure again on a signed release under matched conditions.

### Final build on the Redmi, and two costs that were not Whisper's

The same two microphone recordings, run again on the final build with automatic language and speaker count.
Times are from the start of the job to the saved transcript, so they include speaker separation. Debug build,
one pass each, starting at 32 to 33 °C.

| Recording | Model | Total | Voices (seconds each) | Portuguese | Spanish | English |
|---|---|---:|---|---:|---:|---|
| 2 min 13 s | Base | 98 s | 3 (41, 48, 41) | 32/112 | 85/112 | "[Music]" twice |
| 2 min 13 s | Small | 272 s | 3 (42, 47, 10*) | 58/112 | 106/112 | "[MUSIC]" once |
| 3 min 20 s | Base | 168 s | 3 (64, 68, 63) | 98/179 | 154/178 | 59 words |
| 3 min 20 s | Small | 408 s | 3 (64, 65, 68) | 127/179 | 172/178 | 105 words |

\* The third voice in the short Small run is the 10 s "[MUSIC]" phrase, so the English speaker is missing.
Word counts use the caption overlap described above. Both models now find the three voices with the right time
each, and no phrase starts after the end of the audio.

**Automatic language encoded every piece twice.** With no language, whisper.cpp v1.9.5 runs the encoder once to
detect it and again to transcribe the same 30 seconds. Since each piece is now detected on its own, that was
every piece of the recording. `android/engines/whisper/src/main/cpp/reuse-encoder.patch` keeps the first encoding.
On a Mac, six 20 s pieces gave the same text in all 12 cases (Base and Small), 32% and 37% faster. On the Redmi,
the 2 min 13 s recording gave the same transcript with Small in 185 s instead of 272 s, and with Base in 76 s
instead of 98 s.

**The saved speed counted speaker separation.** Both coordinators stopped the clock after separating voices, so
Small looked like 0.51 times real time on this phone and Automatic always moved to Base. Timing only the speech
model, Small ran at 1.03 times real time and Base at 3.1 times.

**Base drops quiet, distant voices.** The English speaker reached the phone about 22 dB below the source. The
app's leveling raised speech by 16 dB on average, and from that audio Small transcribed the English on a Mac,
while Base wrote "[BLANK_AUDIO]" or "[Music]". On the phone, Small wrote "[MUSIC]" for the same piece: it sits
at the edge, and turning flash attention off on the Mac gives the same "[MUSIC]", even with the language set to
English. Suppressing non-speech tags recovers the English with Small, writes nothing for pink noise, and still
writes "Thank you." over a pure tone. With Base it invents unrelated text. A retry with suppression for pieces
that come back as a single tag needs its own evaluation before it ships.

### An 18-minute meeting in seven languages

A montage of ten speakers in Portuguese, English, Spanish, French, German, Dutch, and Japanese, one turn
each and some speaking twice, about one minute per turn. The clips come from openly licensed language
samples and the FLEURS dataset (CC BY 4.0), and each has its own reference text. The laptop speakers
played it, and the Redmi recorded 18 min 7 s through its microphone at a meter's distance. Wrong words
are counted per turn and averaged without Japanese. Japanese is scored by characters. Debug build, automatic
language and speaker count.

| Model and cut rule | Speech | Voices | Wrong words | en | es | fr | de | nl | pt | ja (chars) |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Base, cut in the last half | 510 s | about 460 s | 54.9% | 88 | 39 | 44 | 71 | 72 | 42 | 40 |
| Small, cut in the last half | 963 s | not timed | 38.1% | 83 | 23 | 35 | 39 | 36 | 32 | 31 |
| Small, cut from 8 s | 1175 s | 310 s | 28.5% | 55 | 15 | 17 | 39 | 24 | 26 | 26 |
| Large v3 on a Mac, each turn alone, clean audio | | | 10.8% | | | | | | | 14 |

**Turns that changed language came out translated.** Each piece of up to 30 s gets one language. The cut
searched only the last half of the piece, and leaned toward its end, so 10 of 17 turn changes sat inside a
piece. The second speaker then came out in the first one's language: English written as Portuguese, French
as Spanish. The cut now searches from the eighth second and leans only a little toward the end. That leaves
2 of 17 turn changes inside a piece, with 15% more pieces. Searching from 5 s or 12 s gave the same accuracy
in a Mac replay of the phone's audio, but 12 s left 6 changes inside a piece. iOS cut with WhisperKit's
`VADAudioChunker`, which has the same last-half rule, and now uses the same cut as Android.

**The better cut costs time on Small.** Whisper encodes 30 s whatever the piece's length, so speech took 22%
longer. Shrinking the encoder context to the piece (`audio_ctx`) was worse on both counts in the Mac replay:
29.3% wrong words instead of 26.2%, and slower. A milder lean saved 2 of 54 pieces. Base gains little from the
new cut (55.1% to 54.3% in the replay). It loses English almost entirely in this room.

**Shorter voice prints are not worth it.** Each 10 s WeSpeaker print costs about 1.1 s on the Redmi (MLAS,
4 threads; XNNPACK took 4.2 s). Prints of 5 s found the same speakers on this meeting and on the two earlier
microphone recordings, but saved only 2% to 6% of the separation time on a Mac. Prints of 3 s saved about a
quarter, and split one of the earlier recordings into 6 voices instead of 3.

**Two waits that were not the model's.** Opening the app starts the search index for Chat, which held the
model slot, and a transcription started a minute later waited two minutes "In queue". The index now steps
aside while a meeting is transcribed and picks up again after. The time shown before a transcription left out
voice separation, so an 18-minute meeting announced as about 20 minutes took 25. Separation now keeps its own
speed. The final build announced "about 25 min" and started 20 s after the tap.

**Background.** All three runs went on with the app in the background and the screen off, and one run went on
after the app was swiped away from recent apps. The foreground service kept the process, the CPU stayed at
2.4 GHz, and the battery stayed at 34 to 36 °C. The notification shows the meeting's name, "Working on this
meeting", and the progress.

### iPhone: a meeting in several languages came out in English

WhisperKit 1.1.1 detects the language of a piece, but with `usePrefillPrompt` off it does not put that
language in the decoder's prompt, and Whisper Turbo then writes in English, or in the language of the turn
before. Putting it in the prompt fixed Japanese, but WhisperKit detects again on every temperature retry, and
a hard piece then got a language by chance. The adapter now gives a detected language one try, and reads a
piece again when it comes back with little confidence, a loop, or under six letters a second: it listens to
eight seconds every four, cuts at the quietest half second where two listens agree on a new language, and
keeps the surer reading. A reading that drops a fifth of the words never wins.

A fictional meeting from macOS voices in seven languages, turns of 13 to 23 s, played from a laptop and
recorded on an iPhone 17. The old adapter is replayed on the phone's audio on a Mac; the replay of the new one
gave 16.9% against 19.7% on the phone.

| | Old adapter | New adapter, on the iPhone |
|---|---:|---:|
| Wrong words, without Japanese | 32.1% | 19.7% |
| Turns in the wrong language | 3 of 10 | 1 of 10 |
| Time for 3 min 18 s | about 10 s | 21 s |

A change in the last five seconds of a piece is still heard in the language before it. A first test with a
new language every five seconds failed with both adapters (81% and 80%): a 30-second piece held four or five
languages, and Whisper picks one per piece. Real meetings do not change that often.
