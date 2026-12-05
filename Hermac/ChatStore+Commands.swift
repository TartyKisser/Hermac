import AppKit

@MainActor
extension ChatStore {
    var completionQuery: String { "\(draftKey):\(connection == .connected):\(draft)" }

    func updateCompletions() async {
        completionRevision += 1
        let revision = completionRevision
        let text = draft
        guard connection == .connected, text.hasPrefix("/"), !text.contains("\n"), !isSubmitting else {
            slashCompletions = []
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(100))
            var params: [String: JSONValue] = ["text": .string(text)]
            if let selectedID { params["session_id"] = .string(selectedID) }
            let result = try await service.request("complete.slash", params: params)
            guard !Task.isCancelled, revision == completionRevision, draft == text else { return }
            slashCompletions = SlashCompletion.items(from: result, draft: text)
            completionIndex = 0
        } catch {
            if revision == completionRevision { slashCompletions = [] }
        }
    }

    func dismissCompletions() {
        completionRevision += 1
        slashCompletions = []
        completionIndex = 0
    }

    func acceptCompletion(at index: Int) {
        guard slashCompletions.indices.contains(index) else { return }
        draft = slashCompletions[index].replacing(in: draft)
        dismissCompletions()
        composerFocus += 1
    }

    func handleCompletionKey(_ keyCode: UInt16) -> Bool {
        guard !slashCompletions.isEmpty else { return false }
        switch keyCode {
        case 125:
            completionIndex = (completionIndex + 1) % slashCompletions.count
        case 126:
            completionIndex = (completionIndex + slashCompletions.count - 1) % slashCompletions.count
        case 48, 36:
            let index = min(completionIndex, slashCompletions.count - 1)
            if keyCode == 36, slashCompletions[index].replacing(in: draft, appendSpace: false) == draft {
                dismissCompletions()
                return false
            }
            acceptCompletion(at: index)
        case 53:
            dismissCompletions()
        default: return false
        }
        return true
    }

    @discardableResult
    func executeSlash(_ command: ParsedSlashCommand, images: [URL] = [],
                      prepareImages: (() async throws -> [URL])? = nil) async -> Bool {
        let version = selectionVersion
        let originalDraft = draft
        let sourceKey = draftKey
        var commandKey: String?
        dismissCompletions()
        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        func clearDraft() {
            if drafts[sourceKey] == originalDraft { drafts[sourceKey] = "" }
            if let commandKey, commandKey != sourceKey, drafts[commandKey] == originalDraft { drafts[commandKey] = "" }
        }
        do {
            switch command.name {
            case "new", "reset", "clear":
                clearDraft()
                newConversation()
                return true
            case "resume", "sessions":
                try await refreshConversations()
                guard selectionVersion == version else { return false }
                clearDraft()
                let matches = conversations.filter { $0.id == command.argument || $0.title.caseInsensitiveCompare(command.argument) == .orderedSame }
                if !command.argument.isEmpty, matches.count == 1 {
                    await select(matches[0].id)
                    composerFocus += 1
                } else {
                    commandPresentation = ChatCommandPresentation(title: "继续已有会话", content: .sessions(command.argument))
                }
                return true
            case "stop":
                guard isRunning else {
                    commandPresentation = ChatCommandPresentation(title: command.text, content: .report("当前会话没有正在执行的任务。"))
                    clearDraft()
                    return true
                }
                await interrupt()
                if errorMessage != nil { return false }
                clearDraft()
                return true
            case "copy":
                let last = TranscriptItem.make(from: messages).compactMap { item -> String? in
                    if case .response(let response) = item, !response.text.isEmpty { return response.text }
                    return nil
                }.last
                guard let last else { throw HermesServiceError(message: "当前会话还没有可复制的回复。") }
                NSPasteboard.general.clearContents()
                guard NSPasteboard.general.setString(last, forType: .string) else { throw HermesServiceError(message: "未能复制回复，请重试。") }
                clearDraft()
                commandPresentation = ChatCommandPresentation(title: command.text, content: .report("已复制最近一轮的完整回复。"))
                return true
            default: break
            }

            let id = try await ensureCommandSession()
            commandKey = id
            if selectionVersion == version, sourceKey != id { drafts[id] = originalDraft }
            let outcome = try await SlashCommandService(client: service).execute(command, sessionID: id)
            if (["reasoning", "think"].contains(command.name) && !command.argument.isEmpty)
                || (command.name == "model" && command.argument.contains("--reasoning") && outcome.reloadSession) {
                reasoningSettings.markSessionOverride(for: id)
            }
            try await refreshConversations()
            guard selectionVersion == version else { clearDraft(); return true }
            if let target = outcome.selectedSessionID {
                clearDraft()
                await select(target)
                composerFocus += 1
            } else if let prompt = outcome.prompt {
                if outcome.reloadSession {
                    let reloadVersion = selectionVersion + 1
                    await select(id)
                    guard selectedID == id, selectionVersion == reloadVersion else { clearDraft(); return true }
                }
                let submissionVersion = selectionVersion
                let prepared = try await prepareImages?() ?? []
                guard selectedID == id, selectionVersion == submissionVersion else { clearDraft(); return true }
                commandNotice = outcome.output.isEmpty ? nil : outcome.output
                draft = originalDraft
                isSubmitting = false
                let sent = await submitPrompt(images: images + prepared, apiText: prompt, display: outcome.display ?? command.text)
                if sent { clearDraft() }
                return sent
            } else {
                clearDraft()
                if outcome.reloadSession {
                    let reloadVersion = selectionVersion + 1
                    await select(id)
                    guard selectedID == id, selectionVersion == reloadVersion else { return true }
                }
                if let prefill = outcome.prefill { draft = prefill; composerFocus += 1 }
                if !outcome.output.isEmpty {
                    commandPresentation = ChatCommandPresentation(title: command.text, content: .report(outcome.output))
                }
                await refreshContextUsage(for: id, selection: selectionVersion)
            }
            return true
        } catch {
            if selectionVersion == version {
                if draft.isEmpty { draft = originalDraft }
                errorMessage = "命令未完成：\(error.localizedDescription)"
            }
            return false
        }
    }
}
