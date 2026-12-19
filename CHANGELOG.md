# Changelog

All notable changes to Meetlaud are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

## [1.2.0] - 2026-12-19

Transcription is much more accurate when people switch languages, and faster on slow Android phones. On an
18-minute meeting in seven languages, recorded on a Redmi Note 11, wrong words with Whisper Small fell from 72% in
1.1.1 to 28.5%.

### iPhone and iPad
- Meetlaud is on the [App Store](https://apps.apple.com/us/app/meetlaud-ai-meeting-notes/id6842917511). The README in all four languages links to it with the App Store badge, next to Google Play.

### Transcription
- When people switch languages, each one's words stay in the language they spoke. The language was detected at the start of the meeting and kept for all of it, so everyone after the first few minutes came out translated. It is now detected for every piece of up to 30 seconds, and the pieces are cut at a pause from the eighth second on, so one rarely holds two people. Before, the cut landed in the last half of a piece, and the second person came out in the first one's language: English as Portuguese, French as Spanish. Small takes about a fifth longer for it, because Whisper encodes 30 seconds whatever the length of a piece. Both platforms.
- On iPhone, a meeting in several languages no longer comes out in English. WhisperKit detected each piece's language but did not give it to the model, which then wrote in English what was said in Japanese, or in French what was said in German. The detected language now goes to the model, and a piece heard with little confidence, often one where the language changes, is cut where it changes and read again in two parts. On a three-minute meeting in seven languages recorded on an iPhone 17, wrong words fell from 32% to 20%, and turns in the wrong language from three in ten to one. Transcription takes about twice as long, still a few minutes for an hour of meeting.
- A summary in "the language of the meeting" is written in the language people spoke. Whisper named the meeting's language from its first seconds, even when they held no words, and an hour of English labeled as Russian got a Russian summary. The label now comes from the pieces that produced the most text, and the summary checks it against the transcript, which also fixes meetings already saved. Both platforms.
- On Android, Whisper no longer runs its encoder twice on each piece of audio in automatic language mode: the transcription reuses the encoding made to detect the language. Same text, about a third less time.
- Automatic keeps Whisper Small on a slow Android phone. The speed saved after a transcription counted the separation of voices that follows it, so Small looked slower than real time, and Automatic switched to Whisper Base, which can miss a quiet speaker entirely. Each step now keeps its own speed. Both platforms.
- The time shown before a transcription counts the separation of voices too. On a slow Android phone that step takes nearly as long as the text, and an 18-minute meeting announced as 18 minutes took 26. Both platforms.
- A transcription starts right away when the app is opened. Building the search index for Chat held the model first, and a meeting waited two minutes "In queue". The index now steps aside while a meeting is transcribed and picks up again after. Both platforms.
- On Android, transcript times stay right after the first three minutes. The start of each three-minute window was added twice, and phrases showed up after the end of the recording.
- Six or more identical phrases in a row, the loop Whisper sometimes falls into, are kept as one phrase marked with the number of repeats, on both platforms. Phrases with numbers are left alone.
- The transcription notification says "Working on this meeting" under the meeting's name, on Android as on iPhone.
- On Android, "Preparing the model" no longer asks to keep the app open for minutes. That step is iOS's, where the model is built for the device. On Android it takes a second or two, and the work goes on in the background.

### Speakers
- A meeting where only one voice was found shows that voice's name when a saved voice print recognized it, marked "Suggested", and a tap on it confirms or changes it. The card used to say only "One voice found", so a voice print that worked looked like one that did not.
- The same card asks "How many people spoke?" with 2, 3, and 4 right on it, and More for the rest. The automatic count can hear a whole room as one voice on a phone on a table (SP-3), and the fix, giving the count, used to sit behind a button. Both platforms.
- Android tells two people apart more often: it checks for a change of speaker after a pause, even when the model first groups both voices together, and voices heard in two overlapping windows are no longer counted as two people.
- Separating voices no longer reloads the transcript at every percent of progress. Both platforms.

### Summaries and Chat
- An answer in Chat that comes from something you asked Meetlaud to remember cites "From your memory", and the citation opens Memory. It used to point at a meeting that had nothing to do with it: memories sat outside the numbered sources, and the model, asked to put a number after every sentence, borrowed one. Both platforms.
- A summary point that links to the very start of the meeting without support there is marked for review, instead of sending you to the opening greeting. Both platforms.

### Recording and the app
- The recording meter moves while people talk across a table. The microphone records without automatic gain, and a voice a meter away arrives near −55 dB, where the meter started, so it showed dots as if the room were silent. Both platforms.
- Android uses less memory on long meetings, converts audio faster, skips redundant work while separating voices, and redraws only the meter, not the whole screen, while recording.
- The menu button takes a tap that lands just beside its circle, so it no longer misses when a thumb reaches for the corner. With the menu open, a tap on the Meetlaud logo closes it, on both platforms.
- The model download sheet on first launch is as tall as its content, so "Download" is always in view. On a 6.1-inch iPhone it opened at half the screen, its text did not fit, and it took a scroll to reach the button. On Android it scrolls when large text makes it taller than the screen, instead of cutting the button off.

## [1.1.1] - 2026-12-04

### iPhone and iPad
- The App Store listing in English, Japanese, Portuguese, and Spanish: its text in `fastlane/metadata/ios`, and screenshots of the fictional showcase on iPhone and iPad (landscape) with the same captions as Google Play. `Tools/store-screenshots-ios` takes them and `Tools/store-art --device iphone|ipad` frames them.

### Fixed
- iOS: a bug in 1.1.0 hid the speakers card on a meeting with no speakers. It shows again, with a button to separate the voices. The card checked for the voice model in a task that only ran when the card was already showing, so after separation failed once, there was no way to try again.
- A meeting where voices were never separated says so ("Voices not separated"), instead of "One voice found". When separating them again fails, the card says so and offers to try again, on both platforms. Both failures used to show nothing.

## [1.1.0] - 2026-12-04

### Android
- Meetlaud is on [Google Play](https://play.google.com/store/apps/details?id=com.meetlaud.app). The README in all four languages links to it with the Google Play badge.

### Record
- Saving a recording after Stop shows its progress: a bar, the percentage, the time that has passed, and the time left. On a slow phone, a 3-hour meeting can take 15 minutes to save, and the screen used to show nothing moving. The app keeps running in the background while it saves, on both platforms.
- A recording whose audio is not saved yet shows "Saving" or "Not saved yet" in every list, never "Recording". A save that failed, or that the system stopped, is tried again each time the app comes back, and its audio is always kept until it is saved.
- Stop is almost instant, even after hours: the audio is encoded while the meeting is recorded, one minute at a time, so only the last minute is left to save. The raw audio is still kept until the file is saved, so a crash loses nothing.
- When saving fails twice, the recording offers "Save as WAV": the same audio with no compression (about 170 MB an hour), written with no codec, to share or keep. The recording itself stays as it is, with all of its audio, and is tried again each time the app opens. A recording that is not saved yet now opens from Home and Calendar, to follow its save or use this way out.
- Android: saving can no longer hang forever when the phone's AAC encoder stops answering. It fails after 30 seconds with no progress, keeps the audio, and tries again later. It now uses Google's software encoder, which behaves the same on every phone.

### Understand
- Android: a summary goes on with the screen off, with its progress in the notification. A long summary on a slow phone used to stop each time the screen turned off.
- iOS: the screen stays on while a summary is being written, and the summary says so. The model there needs the app in front.
- Separating voices shows how far it is, with a bar and the time left, on both platforms. On a slow phone, a long meeting can take many minutes, and the bar used to sweep with no end in sight.
- A summary shows how long it has been running, and the time left once the writing speed can be measured, on both platforms.
- Android: Whisper Base, a smaller and several times faster transcription model for slow phones. Once Whisper Small is measured below 3x real time on a phone, Base becomes the recommendation there.
- A model that transcribes slower than the meeting itself now always ranks after one that keeps up, on both platforms. On a slow phone, where Whisper Small measured 0.9x real time and Base 2.5x, Automatic went back to Small after one run with Base, because both were under the target and Small is better on quality.
- Android: cancelling a summary frees the model within a second, even in the middle of a long transcript. On a slow phone it took close to a minute, and the next job waited for it.
- Android: transcription, summaries, and voice separation use only the phone's strong cores. On a common entry-level chip with 2 big and 6 little cores, half of the threads used to run on little cores and slowed every step.
- Android: on phones whose battery manager is known to end apps (Xiaomi, Samsung, and others), or after a job was ended, Home shows a tip that opens the app's battery setting. Settings has the same row at any time.
- Android: when Android pauses long work at its daily limit for apps in the background, a notification says so: "Paused by Android. Open the app to continue." Opening the app picks the work up again. Before, the work stopped with no word.
- Android: the app no longer closes when new work, such as a save or a transcription, starts at the moment other work ends. The service that keeps work going stopped itself and took the new start with it, and Android ended the app for that.

## [1.0.0] - 2026-11-18

The first public version. Everything below runs on the device.

### Android
- A native Android app with the same screens, look, and features as the iPhone app, in the same repository. Transcription with whisper.cpp, summaries, chat, and search with llama.cpp, and speaker separation with ONNX Runtime, all on the device. Libraries exported from one app open in the other.
- On Android, settings and help for iPhone-only features (widgets, system search, the Action Button) stay hidden until Android has them, and text that named iPhone, iOS, or Face ID now speaks Android's own words.
- Releases: a tag publishes both apps on GitHub, an Android App Bundle and APK signed with the release key, and an unsigned iPhone build for sideloading, with checksums and build provenance. TestFlight receives a signed build when App Store Connect is set up. See [Releasing](docs/releasing.md).
- CI checks both apps on every pull request, including Android's instrumented tests on an emulator, and the required check waits for both platforms.
- The Google Play listing in English, Japanese, Portuguese, and Spanish, with screenshots of the real app in each language, made again with two commands. See [the store guide](docs/store/README.md). The privacy policy now also says what each Android permission is for, how long data is kept, and how to reach us.
- New features and bug fixes land on both platforms together. The rules are in CONTRIBUTING.md and AGENTS.md.

### Record
- One-tap recording from the app, widgets, the Lock Screen, Control Center, the Action Button, and Shortcuts.
- Background recording with a Live Activity, and recovery after a crash or interruption.
- Moments, notes, and photos during a recording. Audio import.

### Understand
- Transcription with Whisper or Apple Speech, tested in English, Japanese, Portuguese, and Spanish.
- Speaker separation, and optional voice prints that suggest names in later meetings.
- Summaries from templates or your own, with every claim linked to its moment in the audio. Long meetings are summarized in parts, so the beginning is never lost.
- A template library you can browse: categories at the top, a row of cards per category, and a page with every template in a category.
- Ask about one meeting, a folder, or the whole library, with cited sources. Memory of facts you ask it to remember.
- Action items to Reminders, mind maps, vocabulary per folder or for everything, and a polished reading mode.

### Stay in control
- Folders, full-text search, trash, and a calendar of meetings and recordings.
- App lock, and password-protected library export.
- AI models screen: one model per job, a recommendation for your device, speed tests, run history, and "try on my audio" to compare two models on a recording you choose.
- A note before long jobs with the expected time, and the option to start when the device is charging.
- Network activity screen listing every connection the app makes.
- Optional, encrypted delivery of new meetings to Get Things Done on your own computer, over your local network.
- Interface in English, Japanese, Portuguese, and Spanish.

### Fixed and improved since the first build
- Transcription: a meeting no longer keeps only its first three minutes when the vocabulary has entries. The spellings were given to Whisper as a prompt, and the Whisper library returns no text, and no error, for audio that has a prompt. Only the first window runs without one, so only that window had text, and the transcript was still marked as done. The prompt is no longer sent; spellings are corrected in the text, as before.
- Transcription: audio with no signal at all, such as a muted microphone, is skipped instead of being given to Whisper, which answered silence with "Thank you."
- Calendar: the month strip no longer slides when Reduce Motion is on.
- Tabs: the segmented tabs in Tools, in a recording, and in AI models can be dragged from one tab to the next, like everywhere else in iOS. The side menu watched every sideways drag and took the touch away, so the tabs only answered taps. A recording's page had a second gesture that did the same.
- Templates: typing a section title no longer closes the keyboard after the first letter. While Save is off, a note under the sections says what is missing: a name, and a title for every section.
- Offline quality: long transcripts avoid repeated row scans during playback, canceled searches cannot replace newer results, and repeat cleanup preserves words that begin with a repeated phrase. Ask and Memory empty states scroll with their lists. Exports have independent temporary files and offer a retry on failure. Backup restore rejects malformed stream endings and duplicate paths before changing the library. A generated-speech evaluation measures the real offline transcription pipeline in four languages.
- Ask about this meeting: broad questions like "What was the main topic?" now get an answer on long meetings. The chat reads the meeting's summary along with the passages it finds, and answers the part it can instead of saying it found nothing.
- Ask: answers no longer appear and then turn into "I could not find that". The chat model now reads the meeting's summary first and the transcript as a few passages instead of one numbered line per phrase, which made it skip its sources or recite them after answering. If it starts reciting anyway, the answer ends there. An answer is kept when the model only says it cannot answer part of the question, and earlier refusals no longer steer the next answer. The scope menu keeps the meeting a chat was opened from, and changing scope starts a new chat so that answers from another scope are not mixed in.
- Summaries: a summary in another language now comes out in that language. Asking for Japanese about a Portuguese meeting used to give mostly Portuguese, copied line by line. The model now writes the summary in the language that was spoken, then translates it, keeping names, amounts, and links to the audio. Each section is told what belongs in it, so "Open questions" lists the questions left unanswered instead of repeating the decisions. Lines copied from the transcript as "Name: ...", the example task from the prompt, and lines stuck in a loop no longer reach the summary. `make eval-summary` runs every template in every language on a Mac with the real model.
- Work in progress is always visible: after recording, the Summary and Transcript tabs show the steps of the transcription, a bar that keeps moving while the model loads, elapsed time, and time left once it can be measured. Home and Library rows show the same state as a badge.
- Speakers: when the app finds too few voices, "Detect again" lets you say how many people spoke. A voice heard for less than 2 seconds no longer becomes a speaker.
- Speakers: the automatic count now finds people whose voices are clearly different even when the model first merges them. Four people at a table were found as one before.
- The recording pill reacts to the finger and can be tapped anywhere on it, not only on its text line.
- Transcripts: a phrase the model repeats over and over is folded into one copy with "[×N]", and pieces with only punctuation are dropped.
- Storage & backup and AI model storage show space as one bar, next to what is free on the device. Model downloads show progress for every step, not only the download.
- AI models: after "Download all", the screen shows the download progress and the state of each function, instead of "Not installed". Each model counts only its own bytes, and pausing keeps what was received.
- Folders and the Speakers section open and close with motion, and with a fade when Reduce Motion is on.
- Folders in My files now really open and close with motion on iPhone: the side menu was cancelling it. Animations across the app are a little shorter, and My files sorts its list once per update instead of once per folder, so the app feels quicker.
- Home: with calendars off, "Calendars are off" now sits in a card like "See your meetings", and the whole card opens Settings > Calendars.
- Fewer missed taps: the player's back, play, and forward buttons, the Library selection bar, and search results now take taps across their full 44-point area, not only on the icon or text.
- Home: "No recordings yet" no longer covers the upcoming meetings. It now sits under Meeting notes.
- Speakers: two saved people in the same meeting are both recognized. Matching scores every voice against every person, and voice prints no longer depend on how long or loud each stretch was.
- Speakers: a "Speakers" section at the top of the Summary shows how much each person spoke, their turns, and their longest turn.
- Calendars: Settings lists every calendar on the device by account, and each can be turned off, so a personal calendar stays out of Upcoming, Calendar view, widgets, and reminders. Calendars can also be turned off altogether.
- Home: the "See your meetings" card can be closed. Upcoming then shows one line that leads to Settings > Calendars, and turning calendars off in Settings does the same.
- Android: a summary no longer waits for hours with "Waiting for its turn" after an Ask answer was stopped. Stopping an answer, or leaving the app, ended it only after the model had read the whole question and its passages, which takes minutes on a slow phone and much longer in the background. The model now stops between parts of what it reads, and lets the next work start within seconds.
- Android: model downloads that keep going with the screen off declare themselves as data sync on Android 15 and later, and transcription as media processing. Downloads used to share the media processing type, which Google Play reviews against what the app really does.
- Settings > Privacy & security opens the privacy policy, inside the app, in the app's language and without a connection. Google Play and the App Store ask for it inside the app, not only on the store listing.
- Transcription: the app no longer crashes, over and over, when iOS ends the background task that keeps a transcription going. This happened most after an update, while the model was being prepared again, and the system showed "Task failed" for each crash.
- Transcription: the system no longer shows "Task failed" while a transcription is still running in the background. iOS ends background work that stops reporting progress, and the app reported nothing while it prepared the model or separated voices. It now reports progress all the way through.
- Transcription: long meetings are transcribed to the end. The audio reader threw away every window that arrived while the model was still busy, so text stopped after the second window (about six minutes at most), and the transcript was still marked as done. It now reads the next window only when the model asks for it. A transcript is marked as done only when its text reaches the end of the audio.
- Transcription: a part of the audio that the engine fails on is never saved as silence. Whisper used to drop a failed 30-second piece without a word. Now the window is tried again with the model loaded again, and if it still fails, the job keeps its text, shows "Paused after a problem", and goes on when the app is opened. Whisper no longer uses the GPU at all, since iOS refuses GPU work from an app in the background.
- Transcription: progress moves during each window instead of once every three minutes, and the screen leaves "Preparing" as soon as the model is ready. The note while preparing says that after an install or update this can take a few minutes, and to keep the app open: leaving during that step could get the app closed by iOS for memory.
- Transcription: each window is cleaned before the model hears it (rumble filter and leveling of quiet voices), Whisper splits audio at pauses, and vocabulary spellings are given to the engine as hints. The recording itself is never changed.
- Network activity: the note now mentions the computer you paired, and the history can be cleared.
- AI models: a model with several files could report a failed install while it was actually fine, when two downloads finished at the same moment.
- CI: unit tests and UI tests run side by side, UI tests in four groups, with packages and build products cached. A failed job keeps its test results for a week.
- CI: pull requests answer in about 10 minutes. They run lint, unit tests, and a UI smoke set; documentation-only ones skip the macOS jobs. Every UI test still runs on `main` and every night. CI picks a simulator the machine has, the accessibility audit looks twice before it fails, and every UI test tap waits for its element. Pull requests never run every UI test.
- pt-BR: the Voice print model role now reads "Impressão de voz".
- Contributors: `Config/Local.xcconfig` can set `APP_BUNDLE_IDENTIFIER`, so a fork can run on its own iPhone. The widget, App Group, test, and background task identifiers follow it.
