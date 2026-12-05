import Foundation

enum ReasoningEffort: String, CaseIterable, Identifiable {
    case none, minimal, low, medium, high, xhigh, max, ultra

    var id: String { rawValue }
    var title: String {
        switch self {
        case .none: "none · 关闭"
        case .minimal: "minimal · 极低"
        case .low: "low · 低"
        case .medium: "medium · 中"
        case .high: "high · 高"
        case .xhigh: "xhigh · 很高"
        case .max: "max · 最高"
        case .ultra: "ultra · 极高"
        }
    }
}

enum ReasoningUseCase: String, CaseIterable {
    case chat, translation, reminder

    var defaultsKey: String { "reasoningEffort.\(rawValue)" }
    var defaultEffort: ReasoningEffort {
        switch self {
        case .chat: .xhigh
        case .translation: .low
        case .reminder: .medium
        }
    }
}

struct ReasoningSettings {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    func effort(for useCase: ReasoningUseCase) -> ReasoningEffort {
        defaults.string(forKey: useCase.defaultsKey).flatMap(ReasoningEffort.init(rawValue:))
            ?? useCase.defaultEffort
    }

    func set(_ effort: ReasoningEffort, for useCase: ReasoningUseCase) {
        if useCase == .chat, self.effort(for: .chat) != effort { clearSessionOverrides() }
        defaults.set(effort.rawValue, forKey: useCase.defaultsKey)
    }

    private var overrideKey: String { "reasoningCommandOverrides" }

    func markSessionOverride(for id: String) {
        var markers = defaults.dictionary(forKey: overrideKey) as? [String: String] ?? [:]
        markers[id] = effort(for: .chat).rawValue
        defaults.set(markers, forKey: overrideKey)
    }

    func preservesSessionOverride(for id: String) -> Bool {
        (defaults.dictionary(forKey: overrideKey) as? [String: String])?[id] == effort(for: .chat).rawValue
    }

    func clearSessionOverrides() { defaults.removeObject(forKey: overrideKey) }
}
