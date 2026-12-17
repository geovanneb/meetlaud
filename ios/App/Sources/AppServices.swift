import Archive
import ASRApple
import ASRWhisperKit
import AudioCapture
import AudioEditing
import DeviceMonitoring
import DiarizationFluid
import Domain
import Embeddings
import Foundation
import LLMMLX
import Localization
import ModelDelivery
import Persistence
import SystemBridges
import TestSupport

/// The outside world, real or scripted, in one place.
struct Services {
    let engine: any AudioCaptureEngine
    let assembler: any AudioAssembler
    let permission: any MicrophonePermission
    let activity: any RecordingActivityPresenter
    let store: any RecordingStore
    let files: any RecordingFiles
    let audio: any AudioProcessor
    let calendar: any CalendarProvider
    let calendarChoices: CalendarChoices
    let catalog: any ModelCatalog
    let installer: any ModelInstaller
    let usage: any ModelUsageStore
    let transcripts: any TranscriptStore
    let device: any DeviceMonitor
    let assets: any SystemSpeechAssets
    let engines: [ModelRuntime: any TranscriptionEngine]
    let lease: any BackgroundWorkLease
    /// Keeps the app running while a recording's audio is saved.
    let saveLease: any BackgroundWorkLease
    let speakers: any SpeakerStore
    let diarizer: any DiarizationEngine
    let language: any LanguageModelEngine
    let summaries: any SummaryStore
    let reminders: any RemindersProvider
    let conversations: any ConversationStore
    let knowledge: any KnowledgeStore
    let embedder: any TextEmbeddingEngine
    let embeddingAssets: any SystemSpeechAssets
    let authenticator: any DeviceAuthenticator
    let notifier: any LocalNotifier
    let storage: any StorageManaging
    let snapshots: any DatabaseSnapshots
    let archiver: any LibraryArchiver

    @MainActor
    static func live() throws -> Services {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true,
        )
        let files = try LocalRecordingFiles(root: support.appending(path: "Meetlaud"))
        let presenter = LiveActivityPresenter()
        Task { await presenter.endStale() }
        let database = try DatabaseStore(path: files.databasePath)
        try files.setBackupIncluded(UserDefaults.standard.bool(forKey: StoragePreferences.backupIncludedKey))
        let catalog = try BundledCatalog()
        let calendarChoices = CalendarChoices()
        let downloader = try ModelDownloader(
            root: support.appending(path: "Meetlaud/models"),
            catalog: catalog.models,
            freeBytes: { [files] in files.availableBytes() },
            log: { entry in Task { try? await database.logNetwork(entry) } },
        )
        return Services(
            engine: LiveCaptureEngine(),
            assembler: AACAssembler(),
            permission: LiveMicrophonePermission(),
            activity: presenter,
            store: database,
            files: files,
            audio: AssetAudioProcessor(),
            calendar: ChosenCalendars(base: SystemCalendarProvider(), choices: calendarChoices),
            calendarChoices: calendarChoices,
            catalog: catalog,
            installer: downloader,
            usage: database,
            transcripts: database,
            device: SystemDeviceMonitor(storage: support),
            assets: AppleSpeechAssets(),
            engines: [.whisperKit: WhisperKitEngine(), .appleSpeech: AppleSpeechEngine()],
            lease: ContinuedProcessingLease(subtitle: L10n.Transcript.workingTitle),
            saveLease: SavingLease(),
            speakers: database,
            diarizer: FluidDiarizationEngine(),
            language: MLXLanguageEngine(),
            summaries: database,
            reminders: SystemRemindersProvider(),
            conversations: database,
            knowledge: database,
            embedder: AppleTextEmbeddingEngine(),
            embeddingAssets: AppleEmbeddingAssets(),
            authenticator: SystemAuthenticator(),
            notifier: SystemNotifier(),
            storage: files,
            snapshots: database,
            archiver: LibraryArchive(root: files.root, snapshots: database),
        )
    }

    private static func seed(
        _ store: InMemoryRecordingStore,
        transcripts: FakeTranscriptStore,
        speakers: FakeSpeakerStore,
        oneVoice: Bool,
    ) async {
        let now = Date()
        let folder = Folder(name: "Clients", createdAt: now)
        await store.insert(folder)
        let sales = Recording(title: "Sales meeting", createdAt: now, duration: 1920)
        await store.insert(sales)
        await store.insert(Recording(title: "Product memo", createdAt: now.addingTimeInterval(-3600), duration: 120))
        await store.insert(Recording(
            title: "Client call", createdAt: now.addingTimeInterval(-7200), duration: 600, folderID: folder.id,
        ))
        await store.insert(Recording(
            title: "Old draft", createdAt: now.addingTimeInterval(-9000), duration: 60, deletedAt: now,
        ))
        await store.insert(Marker(recordingID: sales.id, time: 75, kind: .note, text: "Pricing decision"))
        await seedTranscript(of: sales, transcripts: transcripts, speakers: speakers, oneVoice: oneVoice)
    }

    /// A work and a personal calendar. The personal event appears only with `--two-calendars`, so other tests keep
    /// the one event they expect.
    private static func fakeCalendar(_ arguments: [String]) -> FakeCalendarProvider {
        var events = [
            CalendarEvent(
                id: "1", title: "Quarterly review", start: .now.addingTimeInterval(3600),
                end: .now.addingTimeInterval(7200), attendees: ["Ana", "Bruno"], calendarID: "work",
            ),
        ]
        let work = CalendarSource(id: "work", title: "Work", account: "Exchange")
        guard arguments.contains("--two-calendars")
        else { return FakeCalendarProvider(events: events, sources: [work]) }
        events.append(CalendarEvent(
            id: "2", title: "Piano lesson", start: .now.addingTimeInterval(5400),
            end: .now.addingTimeInterval(9000), attendees: ["Clara"], calendarID: "personal",
        ))
        return FakeCalendarProvider(events: events, sources: [
            work, CalendarSource(id: "personal", title: "Personal", account: "iCloud"),
        ])
    }

    /// Fresh on every launch, so that one UI test's choices never reach the next.
    /// The real catalog, for the store pictures. The bundled file is part of the app, so it is always there.
    private static func showcaseCatalog() -> any ModelCatalog {
        (try? BundledCatalog()) ?? FakeCatalog()
    }

    private static func fakeCalendarChoices() -> CalendarChoices {
        let suite = "ui-tests.calendars"
        UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        return CalendarChoices(suiteName: suite)
    }

    /// UI tests in the simulator have no microphone, so time passes with a scripted engine.
    /// A list of connections by nature, like the composition root.
    static func fake() -> Services { // swiftlint:disable:this function_body_length
        let engine = FakeCaptureEngine()
        Task {
            var recorded = 0.0
            while !Task.isCancelled {
                // Sleep throws only when cancelled, which ends the clock. The task cannot throw, so no error is lost.
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                recorded += 0.1
                engine.send(.progress(recorded: recorded, level: 0.5))
            }
        }
        let store = InMemoryRecordingStore()
        let calendarChoices = fakeCalendarChoices()
        let transcripts = FakeTranscriptStore()
        let speakers = FakeSpeakerStore()
        let arguments = ProcessInfo.processInfo.arguments
        let hasLanguageModel = (arguments.contains("--seed-library") || arguments.contains("--showcase"))
            && !arguments.contains("--no-language-model")
        let summaries = FakeSummaryStore()
        let language = ScriptedLanguageEngine()
        let showcase = arguments.contains("--showcase")
        if showcase {
            Task { await language.setAnswers(ShowcaseSeed.answers) }
        }
        // The store pictures (docs/store) show the real catalog, so the AI models screen names Whisper and Qwen.
        let storeCatalog = showcase && arguments.contains("--store")
        let conversations = FakeConversationStore()
        if showcase {
            Task {
                await ShowcaseSeed.seed(
                    store, transcripts: transcripts, speakers: speakers, summaries: summaries,
                    models: storeCatalog ? .real : .fake, conversations: storeCatalog ? conversations : nil,
                )
            }
        } else if arguments.contains("--seed-library") {
            let oneVoice = arguments.contains("--one-voice")
            Task { await seed(store, transcripts: transcripts, speakers: speakers, oneVoice: oneVoice) }
        }
        // A save slow enough to see its card, as a long meeting on a slow phone is.
        let assembler = FakeAssembler()
        if arguments.contains("--slow-save") {
            assembler.steps = (1 ... 10).map { Double($0) / 10 }
            assembler.stepDelay = .milliseconds(600)
        }
        // A save that always fails, as a phone whose encoder keeps failing: the way out is Save as WAV (SP-9).
        if arguments.contains("--failing-save") {
            assembler.error = CocoaError(.fileWriteUnknown)
        }
        return Services(
            engine: engine,
            assembler: assembler,
            permission: FakeMicrophonePermission(),
            activity: FakeActivityPresenter(),
            store: store,
            files: FakeRecordingFiles(),
            audio: FakeAudioProcessor(),
            calendar: ChosenCalendars(base: fakeCalendar(arguments), choices: calendarChoices),
            calendarChoices: calendarChoices,
            catalog: storeCatalog ? showcaseCatalog() : FakeCatalog(),
            installer: FakeInstaller(
                installed: storeCatalog
                    ? [
                        "apple-speech", "apple-embedding", "pyannote-community-1", "qwen35-2b", "whisper-small",
                        "whisper-turbo",
                    ]
                    : showcase ? ["fake-small", "fake-voices", "fake-chat", "fake-search"]
                    : hasLanguageModel ? ["fake-voices", "fake-chat"] : ["fake-voices"],
            ),
            usage: transcripts,
            transcripts: transcripts,
            device: FakeDeviceMonitor(
                // "iPhone" or "iPad", as the simulator the pictures are taken on.
                profile: DeviceProfile(
                    name: ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"]?.hasPrefix("iPad") == true
                        ? "iPad" : "iPhone",
                    identifier: "iPhone18,3", physicalMemoryMB: 8000,
                ),
                condition: arguments.contains("--low-battery")
                    ? DeviceCondition(isCharging: false, batteryLevel: 0.15)
                    : DeviceCondition(),
            ),
            assets: FakeSpeechAssets(installed: storeCatalog),
            engines: [.whisperKit: FakeTranscriptionEngine(
                delay: arguments.contains("--slow-transcription") ? .seconds(4) : .zero,
            )],
            lease: FakeLease(),
            saveLease: FakeLease(),
            speakers: speakers,
            diarizer: FakeDiarizationEngine(),
            language: language,
            summaries: summaries,
            reminders: FakeRemindersProvider(),
            conversations: conversations,
            knowledge: FakeKnowledgeStore(recordings: store),
            embedder: FakeEmbeddingEngine(),
            embeddingAssets: FakeSpeechAssets(installed: storeCatalog),
            authenticator: FakeAuthenticator(delay: arguments.contains("--slow-unlock") ? .seconds(5) : .zero),
            notifier: FakeNotifier(),
            storage: FakeStorage(),
            snapshots: FakeDatabaseSnapshots(store: store),
            archiver: FakeArchiver(),
        )
    }
}

/// The seeded transcript, outside the struct's body to keep it readable.
extension Services {
    /// Two voices. With `oneVoice`, a single voice that a saved voice print recognized, as a meeting of one.
    private static func seedTranscript(
        of recording: Recording,
        transcripts: FakeTranscriptStore,
        speakers: FakeSpeakerStore,
        oneVoice: Bool,
    ) async {
        let person = Person(name: "Ana", createdAt: .now)
        let first = oneVoice
            ? Speaker(
                recordingID: recording.id, number: 1, name: person.name, personID: person.id, isSuggested: true,
                embedding: [1, 0], talkTime: 60,
            )
            : Speaker(recordingID: recording.id, number: 1, embedding: [1, 0], talkTime: 60)
        let second = Speaker(recordingID: recording.id, number: 2, embedding: [0, 1], talkTime: 4)
        let hello = TranscriptSegment(
            recordingID: recording.id, start: 0, end: 4, text: "Shall we start?", speaker: first.id.uuidString,
        )
        let reply = TranscriptSegment(
            recordingID: recording.id, start: 4, end: 8, text: "Yes, let us.",
            speaker: (oneVoice ? first : second).id.uuidString,
        )
        let job = TranscriptionJob(recordingID: recording.id, modelID: "fake-small", language: "en")
        try? await transcripts.append([hello, reply], job: job)
        await transcripts.deleteJob(for: recording.id)
        await transcripts.save(Transcript(
            recordingID: recording.id, modelID: "fake-small", language: "en", isComplete: true,
        ))
        if oneVoice {
            await speakers.insert(person)
        }
        await speakers.saveSpeakers(oneVoice ? [first] : [first, second], assignments: [:], for: recording.id)
    }
}

/// Whether a language model may run right now.
final class GenerationGate: @unchecked Sendable {
    // Unchecked because every property is guarded by the lock. Writes must happen in order on the main actor, so an
    // actor here would let a late write win.
    private let lock = NSLock()
    private var foreground = false
    private var recording = false

    var isForeground: Bool {
        get { lock.withLock { foreground } }
        set { lock.withLock { foreground = newValue } }
    }

    var isRecording: Bool {
        get { lock.withLock { recording } }
        set { lock.withLock { recording = newValue } }
    }

    var isOpen: Bool {
        lock.withLock { foreground && !recording }
    }
}
