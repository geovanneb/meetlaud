import Domain
import Foundation
import TestSupport

/// Fictional meetings for screenshots and demos, used with `--showcase`. Every person, company, and number here is
/// invented. Nothing is real, so the pictures can be shared anywhere.
enum ShowcaseSeed {
    /// What the scripted model answers, in order, in the app's language.
    static var answers: [String] {
        [ShowcaseLibrary.current.answer]
    }

    private static let times: [TimeInterval] = [0, 9, 21, 34, 41, 55, 66, 78, 87, 98]
    private static let speakerNumbers = [1, 2, 3, 1, 2, 3, 1, 2, 3, 1]

    static func seed(
        _ store: InMemoryRecordingStore,
        transcripts: FakeTranscriptStore,
        speakers: FakeSpeakerStore,
        summaries: FakeSummaryStore,
        models: ShowcaseModels = .fake,
        conversations: FakeConversationStore? = nil,
    ) async {
        let text = ShowcaseLibrary.current
        let now = Date()
        let marketing = Folder(name: text.folders[0], createdAt: now)
        let clients = Folder(name: text.folders[1], createdAt: now)
        await store.insert(marketing)
        await store.insert(clients)

        let launch = Recording(
            title: text.titles[0], createdAt: now.addingTimeInterval(-1800), duration: 2880,
            folderID: marketing.id, attendees: text.people,
        )
        await store.insert(launch)
        let others: [Recording] = [
            Recording(
                title: text.titles[1], createdAt: now.addingTimeInterval(-26000), duration: 1500,
                folderID: clients.id,
            ),
            Recording(
                title: text.titles[2], createdAt: now.addingTimeInterval(-90000), duration: 1920,
                folderID: marketing.id,
            ),
            Recording(title: text.titles[3], createdAt: now.addingTimeInterval(-176_000), duration: 3300),
            Recording(title: text.titles[4], createdAt: now.addingTimeInterval(-260_000), duration: 1080),
            Recording(
                title: text.titles[5], createdAt: now.addingTimeInterval(-350_000), duration: 2460,
                folderID: clients.id,
            ),
        ]
        for recording in others {
            await store.insert(recording)
        }
        await store.insert(Marker(recordingID: launch.id, time: 312, kind: .note, text: text.note))
        await store.insert(Marker(recordingID: launch.id, time: 1260, kind: .flag))
        await seedConversation(of: launch, text: text, models: models, transcripts: transcripts, speakers: speakers)
        await summaries.save(summary(of: launch.id, text: text, models: models, at: now))
        if let conversations {
            await seedChat(about: launch, text: text, in: conversations, at: now)
        }
    }

    /// A finished chat about the kickoff, so Ask can be shown with the right sources whatever the language. The
    /// scripted answer cites passages in the order the search returns them, which changes with the language.
    private static func seedChat(
        about launch: Recording, text: ShowcaseLibrary, in store: FakeConversationStore, at now: Date,
    ) async {
        let chat = Conversation(title: text.question, scope: .recording(launch.id), createdAt: now)
        await store.save(chat)
        await store.save(ChatMessage(conversationID: chat.id, role: .user, body: text.question, createdAt: now))
        let speaker = text.people[0]
        await store.save(ChatMessage(
            conversationID: chat.id, role: .assistant, body: text.chatAnswer,
            citations: [
                Citation(
                    number: 1, recordingID: launch.id, recordingTitle: launch.title, time: times[6],
                    excerpt: "\(speaker): \(text.lines[6])",
                ),
                Citation(
                    number: 2, recordingID: launch.id, recordingTitle: launch.title, time: times[9],
                    excerpt: "\(speaker): \(text.lines[9])",
                ),
            ],
            createdAt: now.addingTimeInterval(4),
        ))
    }

    private static func seedConversation(
        of recording: Recording,
        text: ShowcaseLibrary,
        models: ShowcaseModels,
        transcripts: FakeTranscriptStore,
        speakers: FakeSpeakerStore,
    ) async {
        let found = text.people.enumerated().map { index, name in
            Speaker(
                recordingID: recording.id, number: index + 1, name: name, embedding: [Float(index), 1],
                talkTime: [1140, 960, 780][index],
            )
        }
        for name in text.people {
            await speakers.insert(Person(name: name, createdAt: .now))
        }
        let segments = text.lines.enumerated().map { index, line in
            TranscriptSegment(
                recordingID: recording.id, start: times[index],
                end: index + 1 < times.count ? times[index + 1] : times[index] + 10,
                text: line, speaker: found[speakerNumbers[index] - 1].id.uuidString,
            )
        }
        let job = TranscriptionJob(recordingID: recording.id, modelID: models.transcription, language: text.language)
        try? await transcripts.append(segments, job: job)
        await transcripts.deleteJob(for: recording.id)
        await transcripts.save(Transcript(
            recordingID: recording.id, modelID: models.transcription, language: text.language, isComplete: true,
        ))
        await speakers.saveSpeakers(found, assignments: [:], for: recording.id)
    }

    private static func summary(
        of id: RecordingID, text: ShowcaseLibrary, models: ShowcaseModels, at date: Date,
    ) -> Summary {
        Summary(
            recordingID: id, templateName: "Summary", modelID: models.chat, language: text.language,
            sections: [
                SummarySection(title: text.sections[0], kind: .bullets, items: [
                    SummaryItem(text: text.keyPoints[0], sourceTime: 9),
                    SummaryItem(text: text.keyPoints[1], sourceTime: 21),
                    SummaryItem(text: text.keyPoints[2], sourceTime: 55),
                ]),
                SummarySection(title: text.sections[1], kind: .bullets, items: [
                    SummaryItem(text: text.decisions[0], sourceTime: 66),
                    SummaryItem(text: text.decisions[1], sourceTime: 98),
                ]),
                SummarySection(title: text.sections[2], kind: .tasks, items: [
                    SummaryItem(text: text.tasks[0], sourceTime: 78, owner: text.people[1], due: text.dues[0]),
                    SummaryItem(text: text.tasks[1], sourceTime: 87, owner: text.people[2]),
                    SummaryItem(text: text.tasks[2], sourceTime: 98, owner: text.people[0], due: text.dues[1]),
                ]),
            ],
            isComplete: true, createdAt: date,
        )
    }
}

/// Which catalog the showcase's meetings name. The test catalog by default; the real one for the store pictures
/// (`--store`), so the AI models screen shows Whisper and Qwen, as people will see it.
struct ShowcaseModels {
    let transcription: String
    let chat: String

    static let fake = ShowcaseModels(transcription: "fake-small", chat: "fake-chat")
    static let real = ShowcaseModels(transcription: "whisper-small", chat: "qwen35-2b")
}
