import Foundation

struct ConversationTurn: Identifiable, Equatable {
    let id: String
    let question: String
    var responseID: String?
    var answer = ""
    var messageIDs: [String]

    var targetID: String { responseID ?? id }
    var answerPreview: String {
        guard !answer.isEmpty else { return "尚无正式回复" }
        let excerpt = String(answer.prefix(600))
        let plain = Self.plainText(MarkdownDocument(excerpt).blocks)
        return plain.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func plainText(_ blocks: [MarkdownDocument.Block]) -> String {
        blocks.map { block in
            [String(block.text.characters), plainText(block.children)]
                .filter { !$0.isEmpty }.joined(separator: " ")
        }.joined(separator: " ")
    }

    static func make(from messages: [ChatMessage]) -> [ConversationTurn] {
        var turns: [ConversationTurn] = []
        for message in messages {
            if message.role == "user" {
                turns.append(ConversationTurn(id: message.id,
                                              question: message.text.isEmpty ? "图片提问" : message.text,
                                              messageIDs: [message.id]))
            } else if message.role == "assistant", !turns.isEmpty {
                let index = turns.count - 1
                turns[index].messageIDs.append(message.id)
                if turns[index].responseID == nil {
                    turns[index].responseID = message.id
                }
                if turns[index].answer.isEmpty, !message.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    turns[index].answer = message.text
                }
            }
        }
        return turns
    }
}

struct TranscriptScrollState {
    var followsLatest = true
    var isAtBottom = true

    mutating func observe(atBottom: Bool, userIsScrolling: Bool) {
        isAtBottom = atBottom
        if userIsScrolling { followsLatest = atBottom }
    }

    mutating func showLatest() { followsLatest = true }
    mutating func showEarlierTurn() { followsLatest = false }
}
