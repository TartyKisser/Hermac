import XCTest
@testable import Hermac

@MainActor
final class SlashIntegrationTests: XCTestCase {
    private func store(_ client: Client) -> ChatStore {
        let store = ChatStore(service: client)
        store.connection = .connected
        return store
    }

    func testNewAndResumeUseClientNavigationWithoutSubmittingModelPrompt() async {
        let client = Client()
        let store = store(client)
        store.selectedID = "existing"
        store.draft = "/new"
        let created = await store.send()
        XCTAssertTrue(created)
        XCTAssertNil(store.selectedID)
        store.draft = "/resume"
        let resumed = await store.send()
        XCTAssertTrue(resumed)
        XCTAssertNotNil(store.commandPresentation)
        XCTAssertFalse(client.calls.contains { ["session.create", "prompt.submit", "slash.exec"].contains($0.0) })
    }

    func testReportCreatesSessionAndClearsOriginalDraftWithoutCallingModel() async {
        let client = Client()
        let store = store(client)
        store.draft = "/status"
        let sent = await store.send()
        XCTAssertTrue(sent)
        XCTAssertEqual(store.selectedID, "created")
        XCTAssertTrue(store.draft.isEmpty)
        XCTAssertEqual(store.drafts["new"], "")
        guard case .report(let text) = store.commandPresentation?.content else { return XCTFail("Missing command output") }
        XCTAssertEqual(text, "Native status")
        XCTAssertFalse(client.calls.contains { $0.0 == "prompt.submit" })
    }

    func testUnsupportedCommandRetainsDraftAndNeverFallsThroughToModel() async {
        let client = Client()
        client.refuse = true
        let store = store(client)
        store.draft = "/unsupported"
        let sent = await store.send()
        XCTAssertFalse(sent)
        XCTAssertEqual(store.draft, "/unsupported")
        XCTAssertNotNil(store.errorMessage)
        XCTAssertFalse(client.calls.contains { $0.0 == "prompt.submit" })
    }

    func testSkillUsesNativeVisibleTextAndSeparateModelPromptExactlyOnce() async {
        let client = Client()
        client.directive = .object(["type": .string("skill"), "display": .string("/testskill"), "message": .string("Internal skill instructions"), "notice": .string("Skipped unavailable bundle item")])
        let store = store(client)
        store.draft = "/testskill"
        let sent = await store.send()
        XCTAssertTrue(sent)
        let submits = client.calls.filter { $0.0 == "prompt.submit" }
        XCTAssertEqual(submits.count, 1)
        XCTAssertEqual(submits[0].1["text"], .string("命令：/testskill"))
        XCTAssertEqual(submits[0].1["api_text"], .string("Internal skill instructions"))
        XCTAssertEqual(store.messages.last?.text, "命令：/testskill")
        XCTAssertEqual(store.commandNotice, "Skipped unavailable bundle item")
    }

    func testScreenshotsArePreparedOnlyForCommandsThatSubmitAPrompt() async {
        let client = Client()
        let store = store(client)
        var captures = 0
        store.draft = "/status"
        let report = await store.send(prepareImages: { captures += 1; return [] })
        XCTAssertTrue(report)
        XCTAssertEqual(captures, 0)
        client.directive = .object(["type": .string("send"), "message": .string("Plan internally"), "display": .string("/plan sample")])
        store.draft = "/plan sample"
        let prompt = await store.send(prepareImages: { captures += 1; return [URL(fileURLWithPath: "/synthetic.jpg")] })
        XCTAssertTrue(prompt)
        XCTAssertEqual(captures, 1)
        XCTAssertEqual(client.calls.last { $0.0 == "prompt.submit" }?.1["attachments"]?.arrayValue?.count, 1)
    }

    func testNativeCompletionOffsetsUseCodePointsAndExactEnterExecutes() {
        let items = SlashCompletion.items(from: .object(["replace_from": .number(1), "items": .array([
            .object(["text": .string("reset"), "display": .string("/reset")]),
            .object(["text": .string("compress"), "display": .string("/compress")]),
            .object(["text": .string("resume"), "display": .string("/resume")])
        ])]), draft: "/res")
        XCTAssertEqual(items.map(\.display), ["/resume", "/reset"])
        let completion = SlashCompletion(.object(["text": .string("选项"), "kind": .string("option")]), replaceFrom: 4)
        XCTAssertEqual(completion.replacing(in: "/é😀old"), "/é😀选项")
        let client = Client()
        let store = store(client)
        store.draft = "/res"
        store.slashCompletions = [SlashCompletion(.object(["text": .string("resume"), "display": .string("/resume")]), replaceFrom: 1)]
        XCTAssertTrue(store.handleCompletionKey(48))
        XCTAssertEqual(store.draft, "/resume ")
        store.draft = "/status"
        store.slashCompletions = [SlashCompletion(.object(["text": .string("status")]), replaceFrom: 1)]
        XCTAssertFalse(store.handleCompletionKey(36))
        XCTAssertTrue(store.slashCompletions.isEmpty)
    }

    func testReasoningCommandOverridesSurviveNextSendUntilAppDefaultChanges() {
        let name = "HermacSlashReasoning.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = ReasoningSettings(defaults: defaults)
        settings.markSessionOverride(for: "one")
        XCTAssertTrue(settings.preservesSessionOverride(for: "one"))
        XCTAssertFalse(settings.preservesSessionOverride(for: "two"))
        settings.set(.none, for: .translation)
        XCTAssertTrue(settings.preservesSessionOverride(for: "one"))
        settings.set(.medium, for: .chat)
        XCTAssertFalse(settings.preservesSessionOverride(for: "one"))
    }

    private final class Client: ChatClient {
        var onEvent: ((HermesEvent) -> Void)?
        var onDisconnect: ((String?) -> Void)?
        var isConnected = true
        var calls: [(String, [String: JSONValue])] = []
        var refuse = false
        var directive: JSONValue = .object(["type": .string("exec"), "output": .string("Native status")])

        func connect(launcherPath: String) async throws {}
        func disconnect() {}
        func stageImage(at url: URL, sessionID: String) async throws -> JSONValue {
            .object(["path": .string(url.path), "mime": .string("image/jpeg")])
        }
        func request(_ method: String, params: [String: JSONValue]) async throws -> JSONValue {
            calls.append((method, params))
            switch method {
            case "hermac.conversations": return .object(["sessions": .array([])])
            case "session.create", "session.resume":
                return .object(["session_id": .string("created"), "revision": .number(1), "execution_generation": .number(1),
                                "info": .object(["reasoning_effort": .string("xhigh")]), "messages": .array([])])
            case "slash.exec":
                if refuse { throw HermesServiceError(message: "unsupported_command") }
                return directive
            default: return .object([:])
            }
        }
    }
}
