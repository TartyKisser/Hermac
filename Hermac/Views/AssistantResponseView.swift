import SwiftUI

struct AssistantResponseView: View {
    let response: AssistantResponse
    var canBranch = false
    var branch: (ChatMessage) -> Void = { _ in }
    @State private var isThinkingExpanded: Bool?

    private var branchAllowed: Bool { canBranch && response.branchMessage?.canBranch == true }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text("Hermes")
            } icon: {
                HermacMark()
                    .frame(width: 16, height: 16)
                    .accessibilityHidden(true)
            }
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)

            if !response.reasoningMessages.isEmpty {
                DisclosureGroup(isExpanded: Binding(
                    get: { isThinkingExpanded ?? response.isThinking },
                    set: { isThinkingExpanded = $0 }
                )) {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(response.reasoningMessages) { message in
                            MessageBody(text: message.reasoning)
                        }
                    }
                    .foregroundStyle(.secondary)
                    .padding(.top, 8)
                } label: {
                    Text(response.isThinking ? "思考中…" : "思考过程")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("reasoning-\(response.id)")
                .onChange(of: response.isThinking) { _, isThinking in
                    if !isThinking { isThinkingExpanded = false }
                }
            }

            if !response.contentMessages.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(response.contentMessages) { message in
                        MessageBody(text: message.text)
                    }
                }
                HStack(spacing: 14) {
                    CopyButton(text: response.text)
                    Button("分支", systemImage: "arrow.triangle.branch") {
                        if let message = response.branchMessage { branch(message) }
                    }
                    .font(.caption).buttonStyle(.borderless).foregroundStyle(.secondary)
                    .disabled(!branchAllowed)
                    .help(response.branchMessage?.isArchived == true
                          ? "这条回复已被 Hermes 压缩归档，无法从此处创建分支"
                          : branchAllowed ? "从这条回复创建独立会话" : "会话空闲且回复保存后可创建分支")
                    .accessibilityIdentifier("branch-\(response.id)")
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
