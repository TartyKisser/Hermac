import Foundation

struct SlashCompletion: Identifiable, Equatable {
    let text: String
    let display: String
    let detail: String
    let kind: String
    let replaceFrom: Int

    var id: String { "\(kind):\(text)" }

    init(_ value: JSONValue, replaceFrom: Int) {
        text = value["text"].stringValue ?? ""
        display = value["display"].stringValue ?? text
        detail = value["meta"].stringValue ?? ""
        kind = value["kind"].stringValue ?? "command"
        self.replaceFrom = replaceFrom
    }

    func replacing(in draft: String, appendSpace: Bool = true) -> String {
        // The gateway uses Python code-point offsets, not UTF-16 or grapheme offsets.
        let prefix = String(String.UnicodeScalarView(draft.unicodeScalars.prefix(replaceFrom)))
        return prefix + text + (appendSpace && kind == "command" ? " " : "")
    }

    static func items(from value: JSONValue, draft: String) -> [Self] {
        let offset = value["replace_from"].intValue ?? 0
        var items = (value["items"].arrayValue ?? []).map { Self($0, replaceFrom: offset) }
            .filter { !$0.text.isEmpty }
        if draft.hasPrefix("/"), !draft.contains(where: \.isWhitespace) {
            let common = ["/new", "/resume", "/context", "/status", "/compress", "/reasoning", "/help"]
            let prefixes = items.filter { $0.display.hasPrefix(draft) }
            if !prefixes.isEmpty { items = prefixes }
            items.sort { (common.firstIndex(of: $0.display) ?? common.count) < (common.firstIndex(of: $1.display) ?? common.count) }
        }
        return Array(items.prefix(7))
    }
}

struct ChatCommandPresentation: Identifiable {
    enum Content {
        case report(String)
        case sessions(String)
    }
    let id = UUID()
    let title: String
    let content: Content
}
