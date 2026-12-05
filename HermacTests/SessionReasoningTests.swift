import XCTest
@testable import Hermac

@MainActor
final class SessionReasoningTests: XCTestCase {
    func testExistingSessionChangesOnlyItsReasoningWithFreshRevisionAndGeneration() async throws {
        let client = Client(effort: "low")
        try await client.setReasoningEffort(.xhigh, for: "existing")
        XCTAssertEqual(client.calls.map(\.0), ["session.resume", "session.mutate"])
        let mutation = client.calls[1].1
        XCTAssertEqual(mutation["session_id"], .string("existing"))
        XCTAssertEqual(mutation["expected_revision"], .number(17))
        XCTAssertEqual(mutation["expected_generation"], .number(4))
        XCTAssertEqual(mutation["operation"], .string("reasoning"))
        XCTAssertEqual(mutation["payload"], .object(["effort": .string("xhigh")]))
        XCTAssertNotNil(mutation["request_id"]?.stringValue)
    }

    func testMatchingSessionPolicyNeedsNoMutation() async throws {
        let client = Client(effort: "xhigh")
        try await client.setReasoningEffort(.xhigh, for: "existing")
        XCTAssertEqual(client.calls.map(\.0), ["session.resume"])
    }

    func testRevisionConflictIsReportedInsteadOfContinuingWithWrongEffort() async {
        let client = Client(effort: "low")
        client.rejectMutation = true
        do {
            try await client.setReasoningEffort(.medium, for: "existing")
            XCTFail("Mutation errors must reach the sender")
        } catch {
            XCTAssertEqual(error.localizedDescription, "会话已改变")
        }
    }

    private final class Client: TranslationClient {
        var onEvent: ((HermesEvent) -> Void)?
        var isConnected = true
        let effort: String
        var rejectMutation = false
        var calls: [(String, [String: JSONValue])] = []
        init(effort: String) { self.effort = effort }
        func connect(launcherPath: String) async throws {}
        func disconnect() {}
        func request(_ method: String, params: [String: JSONValue]) async throws -> JSONValue {
            calls.append((method, params))
            if method == "session.resume" {
                return .object(["revision": .number(17), "execution_generation": .number(4),
                                "info": .object(["reasoning_effort": .string(effort)])])
            }
            if rejectMutation { throw HermesServiceError(message: "会话已改变") }
            return .object([:])
        }
    }
}
