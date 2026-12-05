import Foundation

/// A presentation group; Hermes keeps the individual rows for persistence and branching.
struct AssistantResponse: Identifiable, Equatable {
    let id: String
    var messages: [ChatMessage]

    init(_ first: ChatMessage) {
        id = first.id
        messages = [first]
    }

    var contentMessages: [ChatMessage] {
        messages.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var reasoningMessages: [ChatMessage] {
        messages.filter { !$0.reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    var text: String { contentMessages.map(\.text).joined(separator: "\n\n") }
    var reasoning: String { reasoningMessages.map(\.reasoning).joined(separator: "\n\n") }
    var isThinking: Bool { contentMessages.isEmpty && messages.contains(where: \.isThinking) }
    var branchMessage: ChatMessage? { contentMessages.last }
}

enum TranscriptItem: Identifiable, Equatable {
    case user(ChatMessage)
    case response(AssistantResponse)

    var id: String {
        switch self {
        case .user(let message): message.id
        case .response(let response): response.id
        }
    }

    static func make(from messages: [ChatMessage]) -> [TranscriptItem] {
        var items: [TranscriptItem] = []
        for message in messages {
            switch message.role {
            case "user":
                items.append(.user(message))
            case "assistant":
                if case .response(var response)? = items.last {
                    response.messages.append(message)
                    items[items.count - 1] = .response(response)
                } else {
                    items.append(.response(AssistantResponse(message)))
                }
            default: break
            }
        }
        return items
    }
}
