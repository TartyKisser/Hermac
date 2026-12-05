import XCTest
@testable import Hermac

@MainActor
final class SlashCommandServiceTests: XCTestCase {
    func testReportsAndSkillDirectivesUseNativeSlashWithoutSubmittingTwice() async throws {
        let client = Client([
            .object(["type": .string("exec"), "output": .string("当前状态正常")]),
            .object(["type": .string("skill"), "message": .string("内置技能提示词"), "display": .string("/skill hello")])
        ])
        let service = SlashCommandService(client: client)
        let report = try await service.execute(command("/status"), sessionID: "s")
        let skill = try await service.execute(command("/skill hello"), sessionID: "s")
        XCTAssertEqual(report.output, "当前状态正常")
        XCTAssertTrue(report.reloadSession)
        XCTAssertEqual(skill.prompt, "内置技能提示词")
        XCTAssertEqual(skill.display, "/skill hello")
        XCTAssertEqual(client.calls.map(\.0), ["slash.exec", "slash.exec"])
        XCTAssertEqual(client.calls[0].1, ["session_id": .string("s"), "command": .string("/status")])
    }

    func testCompressionDelegatesFlagsToOwnerAndUsesFreshFences() async throws {
        let client = Client([snapshot(), .object(["status": .string("preview"), "lines": .array([.string("预计压缩 3 轮")])])])
        let outcome = try await SlashCommandService(client: client).execute(command("/compact here 3 --preview"), sessionID: "s")
        XCTAssertEqual(outcome.output, "预计压缩 3 轮")
        XCTAssertFalse(outcome.reloadSession)
        let mutation = client.calls[1].1
        XCTAssertEqual(mutation["expected_revision"], .number(7))
        XCTAssertEqual(mutation["expected_generation"], .number(2))
        XCTAssertEqual(mutation["operation"], .string("compress"))
        XCTAssertEqual(mutation["payload"], .object(["focus": .string("here 3 --preview")]))
        XCTAssertNotNil(mutation["request_id"]?.stringValue)
    }

    func testBranchUsesWholeCurrentTranscriptAndReturnsNativeChild() async throws {
        let client = Client([snapshot(), .object(["branched_session_id": .string("child")])])
        let outcome = try await SlashCommandService(client: client).execute(command("/fork 分支名称"), sessionID: "s")
        XCTAssertEqual(outcome.selectedSessionID, "child")
        XCTAssertEqual(client.calls[1].1["operation"], .string("branch"))
        XCTAssertEqual(client.calls[1].1["payload"], .object(["title": .string("分支名称")]))
    }

    func testUndoTargetsUserTurnFromSameSnapshotAndExcludesInternalHistory() async throws {
        let rows = [
            row(1, "user", .string("第一问")), row(2, "assistant", .string("第一答")),
            row(3, "user", .string("已归档"), extra: ["archived": .bool(true)]),
            row(4, "user", .string("隐藏提示"), extra: ["display_kind": .string("hidden")]),
            row(5, "user", .string("[CONTEXT SUMMARY]: prior context")),
            row(6, "user", .string("第二问")), row(7, "assistant", .string("第二答"))
        ]
        let client = Client([snapshot(rows), .object([
            "rewound_count": .number(6), "target_message": .object(["content": .string("第一问")])
        ])])
        let outcome = try await SlashCommandService(client: client).execute(command("/undo 2"), sessionID: "s")
        XCTAssertEqual(outcome.prefill, "第一问")
        XCTAssertTrue(outcome.reloadSession)
        XCTAssertNil(outcome.prompt)
        XCTAssertEqual(client.calls.map(\.0), ["session.resume", "session.mutate"])
        XCTAssertEqual(client.calls[1].1["payload"], .object(["target_message_id": .number(1)]))
    }

    func testRetryRejectsNonReplayableContentBeforeRewinding() async {
        let content: JSONValue = .array([
            .object(["type": .string("text"), "text": .string("解释图片")]),
            .object(["type": .string("image_url"), "image_url": .string("test-image")])
        ])
        for content in [content, .string("命令：/plan test")] {
            let client = Client([snapshot([row(9, "user", content)])])
            do {
                _ = try await SlashCommandService(client: client).execute(command("/retry"), sessionID: "s")
                XCTFail("Non-replayable content must not be flattened or archived by retry")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("会话内容未修改"))
            }
            XCTAssertEqual(client.calls.map(\.0), ["session.resume"])
        }
    }

    func testModelUsesAtomicSelectionAndNeverAutoConfirmsGuardedTarget() async throws {
        let client = Client([snapshot(), .object([
            "status": .string("confirmation_required"), "confirm_message": .string("需要确认提供商变化")
        ])])
        let outcome = try await SlashCommandService(client: client).execute(
            command("/model qwen4-max-preview --provider alibaba-token-plan-cn --reasoning low --session"), sessionID: "s")
        XCTAssertEqual(client.calls[1].1["payload"], .object([
            "model": .string("qwen4-max-preview"), "provider": .string("alibaba-token-plan-cn"), "reasoning": .string("low")
        ]))
        XCTAssertTrue(outcome.output.contains("模型尚未切换"))
        XCTAssertFalse(outcome.reloadSession)
        XCTAssertEqual(client.calls.count, 2)
        do {
            _ = try await SlashCommandService(client: client).execute(command("/model another --global"), sessionID: "s")
            XCTFail("Unsupported global model changes must be reported")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("不支持 --global"))
        }
        XCTAssertEqual(client.calls.count, 2)
    }

    func testMutationFailurePropagatesWithoutRetryingWithNewIdentity() async {
        let client = Client([snapshot()])
        client.failure = HermesServiceError(message: "revision_conflict")
        do {
            _ = try await SlashCommandService(client: client).execute(command("/branch"), sessionID: "s")
            XCTFail("A failed mutation must reach the caller")
        } catch {
            XCTAssertEqual(error.localizedDescription, "revision_conflict")
        }
        XCTAssertEqual(client.calls.map(\.0), ["session.resume", "session.mutate"])
    }

    private func command(_ text: String) -> ParsedSlashCommand { ParsedSlashCommand(text)! }

    private func snapshot(_ rows: [JSONValue] = []) -> JSONValue {
        .object(["session_id": .string("s"), "revision": .number(7), "execution_generation": .number(2), "messages": .array(rows)])
    }

    private func row(_ id: Int, _ role: String, _ content: JSONValue, extra: [String: JSONValue] = [:]) -> JSONValue {
        .object(["row_id": .number(Double(id)), "role": .string(role), "content": content].merging(extra) { _, new in new })
    }

    private final class Client: TranslationClient {
        var onEvent: ((HermesEvent) -> Void)?
        var isConnected = true
        var failure: Error?
        var responses: [JSONValue]
        var calls: [(String, [String: JSONValue])] = []
        init(_ responses: [JSONValue]) { self.responses = responses }
        func connect(launcherPath: String) async throws {}
        func disconnect() {}
        func request(_ method: String, params: [String: JSONValue]) async throws -> JSONValue {
            calls.append((method, params))
            if !responses.isEmpty { return responses.removeFirst() }
            throw failure ?? HermesServiceError(message: "Unexpected request")
        }
    }
}
