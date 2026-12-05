import SwiftUI

struct CommandNoticeView: View {
    @Bindable var store: ChatStore
    var body: some View {
        if let notice = store.commandNotice {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle")
                Text(notice).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                Button("关闭提示", systemImage: "xmark") { store.commandNotice = nil }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
            }
            .font(.caption).foregroundStyle(.secondary).padding(.horizontal, 6)
        }
    }
}

struct SlashSuggestionsView: View {
    @Bindable var store: ChatStore
    static let rowHeight: CGFloat = 38
    static func height(for count: Int) -> CGFloat { count == 0 ? 0 : CGFloat(count) * rowHeight + 32 }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("命令 · ↑↓ 选择 · Tab 补全 · Return 执行")
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .padding(.horizontal, 12).frame(height: 24)
            ForEach(Array(store.slashCompletions.enumerated()), id: \.element.id) { index, item in
                Button {
                    store.acceptCompletion(at: index)
                } label: {
                    HStack(spacing: 12) {
                        Text(item.display).font(.system(size: 12, weight: .medium, design: .monospaced))
                        Text(item.detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 0)
                        if index == store.completionIndex {
                            Image(systemName: "return").font(.system(size: 10)).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 12)
                    .frame(height: Self.rowHeight)
                    .background(index == store.completionIndex ? Color.primary.opacity(0.07) : .clear,
                                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { store.completionIndex = index } }
                .accessibilityValue(index == store.completionIndex ? "已选中" : "")
                .accessibilityIdentifier("slashCompletion-\(index)")
            }
        }
        .padding(.horizontal, 4).padding(.bottom, 8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("slashCompletions")
    }
}

struct ChatCommandSheet: View {
    @Bindable var store: ChatStore
    let presentation: ChatCommandPresentation
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(presentation.title).font(.headline)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            switch presentation.content {
            case .report(let text):
                ScrollView {
                    MessageBody(text: text).frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack { Spacer(); CopyButton(text: text) }
            case .sessions(let initial):
                TextField("搜索会话名称或 ID", text: $query).textFieldStyle(.roundedBorder)
                    .onAppear { query = initial }
                List {
                    ForEach(store.conversations.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.id.localizedCaseInsensitiveContains(query) }) { conversation in
                        Button {
                            dismiss()
                            Task { await store.select(conversation.id); store.composerFocus += 1 }
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(conversation.title).lineLimit(1)
                                Text(conversation.startedAt, format: .dateTime.month().day().hour().minute())
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(22).frame(minWidth: 440, idealWidth: 600, minHeight: 280, idealHeight: 440)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chatCommandSheet")
    }
}
