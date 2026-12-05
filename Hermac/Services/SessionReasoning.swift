import Foundation

@MainActor
extension TranslationClient {
    /// Hermes owns session policy; use its current revision before changing it.
    func setReasoningEffort(_ effort: ReasoningEffort, for sessionID: String) async throws {
        let snapshot = try await request("session.resume", params: [
            "session_id": .string(sessionID), "omit_messages": .bool(true)
        ])
        guard snapshot["info"]["reasoning_effort"].stringValue != effort.rawValue else { return }
        _ = try await request("session.mutate", params: [
            "session_id": .string(sessionID), "request_id": .string(UUID().uuidString),
            "expected_revision": snapshot["revision"], "expected_generation": snapshot["execution_generation"],
            "operation": .string("reasoning"), "payload": .object(["effort": .string(effort.rawValue)])
        ])
    }
}
