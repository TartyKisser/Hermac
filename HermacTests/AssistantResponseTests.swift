import XCTest
@testable import Hermac

final class AssistantResponseTests: XCTestCase {
    func testToolSegmentsBecomeOneResponseWithAllThoughtsAndPublicText() throws {
        let rows = [
            ChatMessage(id: "q", role: "user", text: "问题"),
            ChatMessage(id: "r1", role: "assistant", text: "先查型号。", persistedRowID: 11, reasoning: "检查型号。"),
            ChatMessage(id: "r2", role: "assistant", text: "再查价格。", persistedRowID: 12, reasoning: "比较价格。"),
            ChatMessage(id: "r3", role: "assistant", text: "## 结论\n推荐方案", persistedRowID: 13, reasoning: "归纳结论。")
        ]
        let items = TranscriptItem.make(from: rows)
        XCTAssertEqual(items.count, 2)
        let response = try XCTUnwrap(items.last?.response)
        XCTAssertEqual(response.id, "r1")
        XCTAssertEqual(response.messages.map(\.id), ["r1", "r2", "r3"])
        XCTAssertEqual(response.reasoning, "检查型号。\n\n比较价格。\n\n归纳结论。")
        XCTAssertEqual(response.text, "先查型号。\n\n再查价格。\n\n## 结论\n推荐方案")
        XCTAssertEqual(response.branchMessage?.persistedRowID, 13)
    }

    func testQuestionsSeparateResponsesAndLeadingAssistantContentSurvives() throws {
        let rows = [
            ChatMessage(id: "intro", role: "assistant", text: "之前的摘要"),
            ChatMessage(id: "intro2", role: "assistant", text: "摘要补充"),
            ChatMessage(id: "q1", role: "user", text: "问题一"),
            ChatMessage(id: "a1", role: "assistant", text: "回答一"),
            ChatMessage(id: "q2", role: "user", text: "问题二"),
            ChatMessage(id: "q3", role: "user", text: "补充提问"),
            ChatMessage(id: "a3", role: "assistant", text: "回答三")
        ]
        let items = TranscriptItem.make(from: rows)
        XCTAssertEqual(items.map(\.id), ["intro", "q1", "a1", "q2", "q3", "a3"])
        XCTAssertEqual(items.first?.response?.text, "之前的摘要\n\n摘要补充")
        XCTAssertEqual(items.last?.response?.text, "回答三")
    }

    func testThinkingStaysAutoCollapsedAfterPublicTextAcrossLaterToolSegments() throws {
        let question = ChatMessage(id: "q", role: "user", text: "问题")
        var rows = [question, ChatMessage(id: "r1", role: "assistant", text: "", reasoning: "第一段思考", isThinking: true)]
        var response = try XCTUnwrap(TranscriptItem.make(from: rows).last?.response)
        XCTAssertTrue(response.isThinking)
        XCTAssertEqual(response.id, "r1")

        rows[1].text = "开始回答。"
        rows[1].isThinking = false
        rows.append(ChatMessage(id: "r2", role: "assistant", text: "", reasoning: "工具之后继续思考", isThinking: true))
        response = try XCTUnwrap(TranscriptItem.make(from: rows).last?.response)
        XCTAssertFalse(response.isThinking)
        XCTAssertEqual(response.id, "r1", "Adding tool phases must not recreate the disclosure's state")
        XCTAssertEqual(response.reasoningMessages.map(\.id), ["r1", "r2"])
    }

    func testSavedThinkingIsCollapsedAndArchivedTailDoesNotBranchFromEarlierRow() throws {
        let rows = [
            ChatMessage(id: "q", role: "user", text: "问题"),
            ChatMessage(id: "live", role: "assistant", text: "前一段", persistedRowID: 30, reasoning: "思考"),
            ChatMessage(id: "archived", role: "assistant", text: "最终段落", isArchived: true),
            ChatMessage(id: "thought", role: "assistant", text: "", reasoning: "保留的思考")
        ]
        let response = try XCTUnwrap(TranscriptItem.make(from: rows).last?.response)
        XCTAssertFalse(response.isThinking)
        XCTAssertEqual(response.branchMessage?.id, "archived")
        XCTAssertEqual(response.branchMessage?.canBranch, false)
        XCTAssertEqual(response.contentMessages.map(\.id), ["live", "archived"])
    }
}

private extension TranscriptItem {
    var response: AssistantResponse? {
        if case .response(let response) = self { response } else { nil }
    }
}
