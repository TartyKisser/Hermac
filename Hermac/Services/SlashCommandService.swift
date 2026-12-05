import Foundation

struct ParsedSlashCommand: Equatable {
    let name: String
    let argument: String
    let text: String

    init?(_ value: String) {
        let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.hasPrefix("/"), !text.hasPrefix("//") else { return nil }
        let parts = text.dropFirst().split(maxSplits: 1, whereSeparator: \.isWhitespace)
        guard let name = parts.first, !name.isEmpty else { return nil }
        self.name = name.lowercased()
        argument = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines) : ""
        self.text = text
    }
}

struct SlashCommandOutcome: Equatable {
    var output = ""
    var prompt: String?
    var display: String?
    var prefill: String?
    var selectedSessionID: String?
    var reloadSession = false
}

@MainActor
struct SlashCommandService {
    let client: any TranslationClient

    func execute(_ command: ParsedSlashCommand, sessionID: String) async throws -> SlashCommandOutcome {
        switch command.name {
        case "compress", "compact":
            // The owner parses the raw arguments, including here/preview, using its shared parser.
            let payload: [String: JSONValue] = command.argument.isEmpty ? [:] : ["focus": .string(command.argument)]
            let result = try await mutate("compress", payload: payload, sessionID: sessionID)
            let lines = result["lines"].arrayValue?.compactMap(\.stringValue)
                ?? [result["summary"]["headline"].stringValue,
                    result["summary"]["token_line"].stringValue,
                    result["summary"]["note"].stringValue].compactMap { $0 }
            return SlashCommandOutcome(output: lines.isEmpty ? "上下文压缩处理完成。" : lines.joined(separator: "\n"),
                                       reloadSession: result["status"].stringValue != "preview")
        case "model":
            return try await model(command.argument, sessionID: sessionID)
        case "branch", "fork":
            let payload: [String: JSONValue] = command.argument.isEmpty ? [:] : ["title": .string(command.argument)]
            guard !command.argument.hasPrefix("--") else {
                throw HermesServiceError(message: "Hermac 的分支会创建独立会话。请使用 /branch [名称]，不支持通讯软件的线程选项。")
            }
            let result = try await mutate("branch", payload: payload, sessionID: sessionID)
            guard let child = result["branched_session_id"].stringValue else { throw CocoaError(.coderReadCorrupt) }
            return SlashCommandOutcome(output: "已创建分支会话。", selectedSessionID: child)
        case "undo", "retry":
            return try await rewind(command, sessionID: sessionID)
        default:
            let result = try await client.request("slash.exec", params: [
                "session_id": .string(sessionID), "command": .string(command.text)
            ])
            return try directive(result, command: command)
        }
    }

    private func directive(_ result: JSONValue, command: ParsedSlashCommand) throws -> SlashCommandOutcome {
        let notice = [result["notice"].stringValue, result["warning"].stringValue]
            .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "\n")
        switch result["type"].stringValue {
        case "send", "skill":
            guard let prompt = result["message"].stringValue, !prompt.isEmpty else {
                throw HermesServiceError(message: "Hermes 没有返回可执行的命令内容。")
            }
            let display = result["display"].stringValue.flatMap { $0.isEmpty ? nil : $0 } ?? command.text
            return SlashCommandOutcome(output: notice, prompt: prompt, display: display)
        case "prefill":
            return SlashCommandOutcome(output: notice, prefill: result["message"].stringValue)
        case "alias":
            return SlashCommandOutcome(output: "请确认命令内容后发送。", prefill: result["target"].stringValue)
        case "exec", "plugin", nil:
            let text = [notice, result["output"].stringValue ?? ""].filter { !$0.isEmpty }.joined(separator: "\n")
            return SlashCommandOutcome(output: text.isEmpty ? "命令已执行。" : text, reloadSession: true)
        default:
            throw HermesServiceError(message: "当前 Hermes 返回了 Hermac 暂不支持的命令结果。")
        }
    }

    private func model(_ argument: String, sessionID: String) async throws -> SlashCommandOutcome {
        guard !argument.isEmpty else {
            let snapshot = try await snapshot(sessionID, omitMessages: true)
            let current = snapshot["info"]["model"].stringValue ?? "未指定"
            return SlashCommandOutcome(output: "当前模型：\(current)\n使用 /model <模型名> [--provider 提供商] [--reasoning 强度] 切换当前会话模型。")
        }
        let tokens = argument.split(whereSeparator: \.isWhitespace).map(String.init)
        var payload: [String: JSONValue] = [:]
        var model: [String] = []
        var index = 0
        while index < tokens.count {
            switch tokens[index] {
            case "--session": break
            case "--provider", "--reasoning":
                let flag = tokens[index]
                index += 1
                guard index < tokens.count, !tokens[index].hasPrefix("--") else {
                    throw HermesServiceError(message: "\(flag) 后需要填写一个值。")
                }
                if flag == "--reasoning", ReasoningEffort(rawValue: tokens[index]) == nil {
                    throw HermesServiceError(message: "不支持这个思考强度，请使用 none、minimal、low、medium、high、xhigh、max 或 ultra。")
                }
                payload[flag == "--provider" ? "provider" : "reasoning"] = .string(tokens[index])
            default:
                guard !tokens[index].hasPrefix("--") else {
                    throw HermesServiceError(message: "Hermac 目前支持当前会话的 /model <模型名> [--provider 提供商] [--reasoning 强度]，不支持 \(tokens[index])。")
                }
                model.append(tokens[index])
            }
            index += 1
        }
        guard !model.isEmpty else { throw HermesServiceError(message: "请在 /model 后填写模型名称。") }
        payload["model"] = .string(model.joined(separator: " "))
        let result = try await mutate("model", payload: payload, sessionID: sessionID)
        if result["status"].stringValue == "confirmation_required" {
            let reason = result["confirm_message"].stringValue ?? "该模型切换需要交互确认。"
            return SlashCommandOutcome(output: "\(reason)\n模型尚未切换。请在 Hermes 终端中完成需要确认的切换。")
        }
        return SlashCommandOutcome(output: "当前会话已切换到 \(result["model"].stringValue ?? model.joined(separator: " "))。", reloadSession: true)
    }

    private func rewind(_ command: ParsedSlashCommand, sessionID: String) async throws -> SlashCommandOutcome {
        let retry = command.name == "retry"
        let count = command.argument.isEmpty ? 1 : Int(command.argument)
        guard let count, count > 0, !retry || command.argument.isEmpty else {
            throw HermesServiceError(message: retry ? "用法：/retry" : "用法：/undo [正整数轮数]")
        }
        let snapshot = try await snapshot(sessionID, omitMessages: false)
        let rows = snapshot["stored_messages"].arrayValue ?? snapshot["messages"].arrayValue ?? []
        let turns = rows.filter { Self.isUserTurn($0) }
        guard turns.count >= count else { return SlashCommandOutcome(output: "没有足够的用户提问可以撤回。") }
        let target = turns[turns.count - count]
        // Validate before mutation: media and annotated content cannot be retried losslessly as text.
        let text: String
        if retry { text = try Self.retryText(target["content"]) }
        else { text = target["content"].stringValue ?? "" }
        let result = try await mutate("rewind", payload: ["target_message_id": target["row_id"]],
                                      sessionID: sessionID, snapshot: snapshot)
        guard (result["rewound_count"].intValue ?? 0) > 0 else {
            return SlashCommandOutcome(output: "没有可以撤回的用户提问。")
        }
        if retry {
            return SlashCommandOutcome(output: "正在重试上一条提问。", prompt: text, display: text, reloadSession: true)
        }
        let restored = result["target_message"]["content"].stringValue ?? text
        return SlashCommandOutcome(output: "已撤回最近 \(count) 轮问答，原问题已放回输入框。", prefill: restored, reloadSession: true)
    }

    private static func isUserTurn(_ row: JSONValue) -> Bool {
        let kind = row["display_kind"].stringValue ?? ""
        guard row["role"].stringValue == "user", kind.isEmpty || kind == "steer",
              row["archived"].boolValue != true, (row["row_id"].intValue ?? 0) > 0 else { return false }
        let content = row["content"].stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !["[CONTEXT COMPACTION", "[CONTEXT SUMMARY]:", "[END OF PRIOR CONTEXT"].contains { content.hasPrefix($0) }
    }

    private static func retryText(_ content: JSONValue) throws -> String {
        let parts = content.arrayValue ?? [content]
        let text = try parts.map { part -> String in
            if let text = part.stringValue { return text }
            guard let object = part.objectValue, Set(object.keys) == ["type", "text"],
                  ["input_text", "output_text", "text"].contains(part["type"].stringValue ?? ""),
                  let text = part["text"].stringValue else {
                throw HermesServiceError(message: "这条问题包含图片或其他非纯文本内容，不能自动重试；会话内容未修改。")
            }
            return text
        }.joined()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HermesServiceError(message: "上一条问题没有可重试的文字，会话内容未修改。")
        }
        guard !text.hasPrefix("命令：/") else {
            throw HermesServiceError(message: "这条提问来自斜杠命令，请重新发送原命令；会话内容未修改。")
        }
        return text
    }

    private func snapshot(_ sessionID: String, omitMessages: Bool) async throws -> JSONValue {
        try await client.request("session.resume", params: ["session_id": .string(sessionID), "omit_messages": .bool(omitMessages)])
    }

    private func mutate(_ operation: String, payload: [String: JSONValue], sessionID: String,
                        snapshot existingSnapshot: JSONValue? = nil) async throws -> JSONValue {
        let current: JSONValue
        if let snapshot = existingSnapshot { current = snapshot }
        else { current = try await snapshot(sessionID, omitMessages: true) }
        return try await client.request("session.mutate", params: [
            "session_id": .string(sessionID), "request_id": .string(UUID().uuidString),
            "expected_revision": current["revision"], "expected_generation": current["execution_generation"],
            "operation": .string(operation), "payload": .object(payload)
        ])
    }
}
