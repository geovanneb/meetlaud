import Foundation

// MARK: - Template drafts

public extension SummaryCoordinator {
    /// Turns a description into a template that a person can edit.
    func draftTemplate(description: String, modelID: String, language: String?) async throws -> SummaryTemplate {
        guard await canRun(), let resolved = models(modelID) else { throw TemplateError.invalid }
        await suspend()
        await arbiter.acquire()
        let task = Task { [self] in
            try await engine.prepare(model: resolved.model, folder: resolved.folder)
            return try await generate(SummaryPrompts.templateDraft(description: description, language: language))
        }
        draft = task
        let result = await task.result
        draft = nil
        await engine.unload()
        await arbiter.release()
        resume()
        return try TemplateCodec.parseDraft(result.get())
    }
}
