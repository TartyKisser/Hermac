import XCTest
@testable import Hermac

@MainActor
final class SlashSelectionRaceTests: XCTestCase {
    func testSwitchingConversationsDuringRetryReloadDoesNotSendToNewSelection() async {
        let client = Client()
        let store = ChatStore(service: client)
        store.connection = .connected
        store.selectedID = "a"
        store.draft = "/retry"
        client.beforeReload = {
            await store.select("b")
            store.draft = "B 的未发送草稿"
        }

        let handled = await store.send()

        XCTAssertTrue(handled, "The original rewind completed, but the stale retry must stop")
        XCTAssertEqual(store.selectedID, "b")
        XCTAssertEqual(store.draft, "B 的未发送草稿")
        XCTAssertEqual(store.messages.map(\.text), ["B 的原问题", "B 的原回答"])
        XCTAssertFalse(client.calls.contains { $0.0 == "prompt.submit" })
        XCTAssertEqual(client.calls.filter { $0.0 == "session.mutate" }.map { $0.1["session_id"] }, [.string("a")])
        XCTAssertFalse(store.isSubmitting)
    }

    func testSwitchingConversationsDuringUndoReloadDoesNotOverwriteNewDraft() async {
        let client = Client()
        let store = ChatStore(service: client)
        store.connection = .connected
        store.selectedID = "a"
        store.draft = "/undo"
        client.beforeReload = {
            await store.select("b")
            store.draft = "B 的未发送草稿"
        }

        let handled = await store.send()

        XCTAssertTrue(handled)
        XCTAssertEqual(store.selectedID, "b")
        XCTAssertEqual(store.draft, "B 的未发送草稿")
        XCTAssertEqual(store.messages.map(\.text), ["B 的原问题", "B 的原回答"])
        XCTAssertNil(store.commandPresentation, "A's command output must not appear on B")
        XCTAssertFalse(client.calls.contains { $0.0 == "prompt.submit" })
        XCTAssertFalse(store.isSubmitting)
    }

    private final class Client: ChatClient {
        var onEvent: ((HermesEvent) -> Void)?
        var onDisconnect: ((String?) -> Void)?
        var isConnected = true
        var calls: [(String, [String: JSONValue])] = []
        var beforeReload: (@MainActor () async -> Void)?

        func connect(launcherPath: String) async throws {}
        func disconnect() {}
        func stageImage(at url: URL, sessionID: String) async throws -> JSONValue { .null }

        func request(_ method: String, params: [String: JSONValue]) async throws -> JSONValue {
            calls.append((method, params))
            switch method {
            case "hermac.conversations": return .object(["sessions": .array([])])
            case "session.resume":
                let id = params["session_id"]?.stringValue ?? ""
                if id == "a", params["display_projection"] == .bool(true), let beforeReload {
                    self.beforeReload = nil
                    await beforeReload()
                }
                return snapshot(id)
            case "session.mutate":
                return .object(["rewound_count": .number(2),
                                "target_message": .object(["content": .string("A 的原问题")])])
            case "session.stats": return .object([:])
            default:
                XCTFail("Unexpected request: \(method)")
                return .object([:])
            }
        }

        private func snapshot(_ id: String) -> JSONValue {
            let label = id.uppercased()
            return .object([
                "session_id": .string(id), "revision": .number(2), "execution_generation": .number(1),
                "messages": .array([
                    .object(["row_id": .number(1), "role": .string("user"), "content": .string("\(label) 的原问题")]),
                    .object(["row_id": .number(2), "role": .string("assistant"), "content": .string("\(label) 的原回答")])
                ])
            ])
        }
    }
}
