import XCTest
@testable import Hermac

final class ContextUsageTests: XCTestCase {
    func testCanonicalStatsUseCurrentContextInsteadOfCumulativeThroughput() {
        let usage = ContextUsage(.object([
            "context_tokens": .number(12_000), "context_length": .number(128_000),
            "input_tokens": .number(900_000), "total_tokens": .number(1_200_000),
            "context_source": .string("provider_usage"), "compression_count": .number(2)
        ]))
        XCTAssertEqual(usage?.usedTokens, 12_000)
        XCTAssertEqual(usage?.capacityTokens, 128_000)
        XCTAssertEqual(usage?.summary, "上下文 9%")
        XCTAssertEqual(usage?.compressionCount, 2)
        XCTAssertFalse(usage?.isEstimated ?? true)
    }

    func testUsageEventAndCompletionPayloadKeepEstimateAndCapacity() {
        let usage = ContextUsage(.object(["usage": .object([
            "context_used": .number(48_000), "context_max": .number(128_000),
            "context_estimated": .bool(true), "compressions": .number(1)
        ])]))
        XCTAssertEqual(usage?.summary, "上下文 约 38%")
        XCTAssertTrue(usage?.isEstimated ?? false)
        XCTAssertEqual(usage?.compressionCount, 1)
    }

    func testUnavailableStatsDoNotInventAContextWindow() {
        XCTAssertNil(ContextUsage(.object(["context_tokens": .number(0), "context_length": .null])))
        XCTAssertNil(ContextUsage(.object(["input_tokens": .number(10_000), "total_tokens": .number(20_000)])))
        let usage = ContextUsage(.object(["context_tokens": .number(10_000)]))
        XCTAssertEqual(usage?.usedTokens, 10_000)
        XCTAssertNil(usage?.fraction)
        XCTAssertNil(usage?.capacityTokens)
    }

    func testOverfullWindowClampsOnlyTheGaugeAndPreservesTheTokenReading() {
        let usage = ContextUsage(.object(["context_tokens": .number(150), "context_length": .number(100)]))
        XCTAssertEqual(usage?.usedTokens, 150)
        XCTAssertEqual(usage?.fraction, 1)
    }
}
