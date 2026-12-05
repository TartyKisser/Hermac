import SwiftUI

struct ContextUsageView: View {
    let usage: ContextUsage?
    @State private var showsDetails = false

    var body: some View {
        Button { showsDetails.toggle() } label: {
            HStack(spacing: 5) {
                ZStack {
                    Circle().stroke(.quaternary, lineWidth: 2)
                    if let fraction = usage?.fraction {
                        Circle().trim(from: 0, to: fraction)
                            .stroke(.secondary, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    }
                }
                .frame(width: 11, height: 11)
                Text(usage?.summary ?? "上下文待统计")
            }
            .font(.system(size: 10)).foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("查看当前会话上下文用量")
        .accessibilityIdentifier("contextUsage")
        .popover(isPresented: $showsDetails) {
            VStack(alignment: .leading, spacing: 10) {
                Text("当前上下文").font(.headline)
                if let usage {
                    LabeledContent(usage.isEstimated ? "估计已用" : "已用", value: "\(usage.usedTokens.formatted()) tokens")
                    LabeledContent("窗口容量", value: usage.capacityTokens.map { "\($0.formatted()) tokens" } ?? "暂无数据")
                    if let fraction = usage.fraction { ProgressView(value: fraction) }
                    LabeledContent("已压缩", value: "\(usage.compressionCount) 次")
                    Text("来自 Hermes 最近一次上下文统计，会在模型调用后更新。")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Hermes 尚未提供此会话的上下文统计。模型调用后会自动更新。")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            .padding(18).frame(width: 280)
        }
    }
}
