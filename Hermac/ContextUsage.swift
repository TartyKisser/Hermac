import Foundation

struct ContextUsage: Equatable {
    let usedTokens: Int
    let capacityTokens: Int?
    let isEstimated: Bool
    let compressionCount: Int

    init?(_ value: JSONValue) {
        let usage = value["usage"].objectValue == nil ? value : value["usage"]
        let used = value["context_tokens"].intValue ?? usage["context_used"].intValue
        let capacity = value["context_length"].intValue ?? usage["context_max"].intValue
        guard let used, used >= 0, used > 0 || (capacity ?? 0) > 0 else { return nil }
        usedTokens = used
        capacityTokens = capacity.flatMap { $0 > 0 ? $0 : nil }
        let source = value["context_source"].stringValue ?? usage["context_source"].stringValue
        isEstimated = usage["context_estimated"].boolValue ?? (source != nil && source != "provider_usage")
        compressionCount = max(0, value["compression_count"].intValue ?? usage["compressions"].intValue ?? 0)
    }

    var fraction: Double? {
        capacityTokens.map { min(1, Double(usedTokens) / Double($0)) }
    }

    var summary: String {
        let prefix = isEstimated ? "约 " : ""
        if let fraction { return "上下文 \(prefix)\(Int((fraction * 100).rounded()))%" }
        return "上下文 \(prefix)\(usedTokens.formatted()) tokens"
    }
}
