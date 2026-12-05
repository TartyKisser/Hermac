import SwiftUI

struct SessionReasoningView: View {
    let effort: String?

    var body: some View {
        Label("思考强度 · \(label)", systemImage: "brain")
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .help("Hermes 当前会话的配置档位。模型接口可能按支持的档位调整。")
            .accessibilityIdentifier("sessionReasoningEffort")
    }

    private var label: String {
        switch effort {
        case "none": "none（请求关闭）"
        case "": "默认"
        case let effort?: effort
        case nil: "暂无数据"
        }
    }
}
