import XCTest
@testable import Hermac

final class ConversationTurnTests: XCTestCase {
    func testOneNavigationEntryPerQuestionAndTargetsFirstReply() {
        let messages = [
            ChatMessage(id: "intro", role: "assistant", text: "之前的摘要"),
            ChatMessage(id: "q1", role: "user", text: "第一个问题"),
            ChatMessage(id: "a1", role: "assistant", text: "第一条回复"),
            ChatMessage(id: "a2", role: "assistant", text: "工具调用之后的补充"),
            ChatMessage(id: "q2", role: "user", text: "第二个问题")
        ]
        let turns = ConversationTurn.make(from: messages)
        XCTAssertEqual(turns.map(\.id), ["q1", "q2"])
        XCTAssertEqual(turns.map(\.targetID), ["a1", "q2"])
        XCTAssertEqual(turns[0].messageIDs, ["q1", "a1", "a2"])
        XCTAssertEqual(turns[0].answerPreview, "第一条回复")
        XCTAssertEqual(turns[1].answerPreview, "尚无正式回复")
    }

    func testNavigationTargetsGroupedReplyStartAndPreviewsPublicText() {
        let turns = ConversationTurn.make(from: [
            ChatMessage(id: "q", role: "user", text: "问题"),
            ChatMessage(id: "thinking", role: "assistant", text: ""),
            ChatMessage(id: "answer", role: "assistant", text: "## 回答\n**重点**在这里。")
        ])
        XCTAssertEqual(turns[0].targetID, "thinking")
        XCTAssertEqual(turns[0].answerPreview, "回答 重点在这里。")
    }

    func testImageQuestionAndManyTurnsKeepIndependentTargets() {
        var messages = [ChatMessage(id: "image", role: "user", text: "", imagePaths: ["/tmp/test.jpg"])]
        for index in 0..<100 {
            messages.append(ChatMessage(id: "q\(index)", role: "user", text: "问题 \(index)"))
            messages.append(ChatMessage(id: "a\(index)", role: "assistant", text: "回复 \(index)"))
        }
        let turns = ConversationTurn.make(from: messages)
        XCTAssertEqual(turns.count, 101)
        XCTAssertEqual(turns.first?.question, "图片提问")
        XCTAssertEqual(turns.last?.targetID, "a99")
    }

    func testStreamingGrowthDoesNotUnpinButUserReadingEarlierMessagesDoes() {
        var state = TranscriptScrollState()
        state.observe(atBottom: false, userIsScrolling: false)
        XCTAssertTrue(state.followsLatest, "New text can temporarily move the bottom while the view catches up")
        state.observe(atBottom: true, userIsScrolling: false)
        state.observe(atBottom: false, userIsScrolling: true)
        state.observe(atBottom: false, userIsScrolling: false)
        XCTAssertFalse(state.followsLatest, "Continuing streams must not interrupt reading older replies")
        state.showLatest()
        XCTAssertTrue(state.followsLatest)
        state.showEarlierTurn()
        XCTAssertFalse(state.followsLatest)
        state.observe(atBottom: true, userIsScrolling: true)
        XCTAssertTrue(state.followsLatest)
    }
}
