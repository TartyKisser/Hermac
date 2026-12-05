import XCTest
@testable import Hermac

final class QuestionNavigationTests: XCTestCase {
    func testReadingFocusOnlyChangesColorAndFallsOffInBothDirections() {
        let focus = QuestionNavigation.marker(at: 4, activeIndex: 4, hoveredIndex: nil)
        let neighbor = QuestionNavigation.marker(at: 3, activeIndex: 4, hoveredIndex: nil)
        let opposite = QuestionNavigation.marker(at: 5, activeIndex: 4, hoveredIndex: nil)
        let distant = QuestionNavigation.marker(at: 0, activeIndex: 4, hoveredIndex: nil)
        XCTAssertGreaterThan(focus.opacity, neighbor.opacity)
        XCTAssertGreaterThan(neighbor.opacity, distant.opacity)
        XCTAssertEqual(neighbor, opposite)
        XCTAssertEqual(focus.width, neighbor.width)
        XCTAssertEqual(neighbor.width, distant.width)
    }

    func testHoverReplacesReadingFocusAndLengthensNearbyMarkers() {
        let hovered = QuestionNavigation.marker(at: 7, activeIndex: 1, hoveredIndex: 7)
        let neighbor = QuestionNavigation.marker(at: 6, activeIndex: 1, hoveredIndex: 7)
        let next = QuestionNavigation.marker(at: 5, activeIndex: 1, hoveredIndex: 7)
        let previousFocus = QuestionNavigation.marker(at: 1, activeIndex: 1, hoveredIndex: 7)
        XCTAssertGreaterThan(hovered.width, neighbor.width)
        XCTAssertGreaterThan(neighbor.width, next.width)
        XCTAssertGreaterThan(next.width, previousFocus.width)
        XCTAssertGreaterThan(hovered.opacity, neighbor.opacity)
        XCTAssertGreaterThan(neighbor.opacity, previousFocus.opacity)
        XCTAssertEqual(previousFocus, QuestionNavigation.marker(at: 1, activeIndex: nil, hoveredIndex: nil))
    }

    func testLeavingHoverReturnsToReadingFocusWithoutLengthening() {
        let normal = QuestionNavigation.marker(at: 2, activeIndex: nil, hoveredIndex: nil)
        let reading = QuestionNavigation.marker(at: 2, activeIndex: 2, hoveredIndex: nil)
        let hovered = QuestionNavigation.marker(at: 2, activeIndex: 5, hoveredIndex: 2)
        XCTAssertGreaterThan(reading.opacity, normal.opacity)
        XCTAssertEqual(reading.width, normal.width)
        XCTAssertEqual(reading.opacity, hovered.opacity)
        XCTAssertLessThan(reading.width, hovered.width)
    }
}
