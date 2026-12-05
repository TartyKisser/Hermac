import XCTest
@testable import Hermac

final class ReasoningSettingsTests: XCTestCase {
    func testEachFeatureHasItsRequestedDefault() {
        withSettings { settings, _ in
            XCTAssertEqual(settings.effort(for: .chat), .xhigh)
            XCTAssertEqual(settings.effort(for: .translation), .low)
            XCTAssertEqual(settings.effort(for: .reminder), .medium)
        }
    }

    func testSelectionsPersistIndependentlyAcrossSettingsInstances() {
        withSettings { settings, defaults in
            settings.set(.high, for: .translation)
            let reloaded = ReasoningSettings(defaults: defaults)
            XCTAssertEqual(reloaded.effort(for: .chat), .xhigh)
            XCTAssertEqual(reloaded.effort(for: .translation), .high)
            XCTAssertEqual(reloaded.effort(for: .reminder), .medium)

            reloaded.set(.none, for: .chat)
            reloaded.set(.ultra, for: .reminder)
            XCTAssertEqual(settings.effort(for: .chat), .none)
            XCTAssertEqual(settings.effort(for: .translation), .high)
            XCTAssertEqual(settings.effort(for: .reminder), .ultra)
        }
    }

    func testUnknownStoredValueFallsBackOnlyForThatFeature() {
        withSettings { settings, defaults in
            settings.set(.max, for: .chat)
            defaults.set("unsupported-value", forKey: ReasoningUseCase.translation.defaultsKey)
            XCTAssertEqual(settings.effort(for: .chat), .max)
            XCTAssertEqual(settings.effort(for: .translation), .low)
            XCTAssertEqual(settings.effort(for: .reminder), .medium)
        }
    }

    private func withSettings(_ body: (ReasoningSettings, UserDefaults) -> Void) {
        let suite = "HermacReasoningTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        body(ReasoningSettings(defaults: defaults), defaults)
    }
}
