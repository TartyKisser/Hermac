import Foundation

enum QuestionNavigation {
    static let minimumTurnCount = 6

    struct Marker: Equatable {
        let width: CGFloat
        let opacity: Double
    }

    static func marker(at index: Int, activeIndex: Int?, hoveredIndex: Int?) -> Marker {
        let focus = hoveredIndex ?? activeIndex
        let distance = focus.map { abs(index - $0) }
        let influence: Double
        switch distance {
        case 0: influence = 1
        case 1: influence = 0.65
        case 2: influence = 0.3
        case 3: influence = 0.08
        default: influence = 0
        }
        return Marker(width: 8 + (hoveredIndex == nil ? 0 : 12 * influence),
                      opacity: 0.18 + 0.82 * influence)
    }
}
