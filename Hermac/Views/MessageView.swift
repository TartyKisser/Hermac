import SwiftUI
import AppKit

struct MessageView: View {
    let message: ChatMessage
    var canBranch = false
    var branch: () -> Void = {}

    var body: some View {
        if message.role == "user" {
            VStack(alignment: .trailing, spacing: 8) {
                HStack {
                    Spacer(minLength: 60)
                    VStack(alignment: .leading, spacing: 10) {
                        if !message.text.isEmpty {
                            Text(message.text)
                                .textSelection(.enabled).font(.system(size: 14)).lineSpacing(5)
                        }
                        ForEach(message.imagePaths, id: \.self) { path in
                            if let image = NSImage(contentsOfFile: path) {
                                Image(nsImage: image)
                                    .resizable().scaledToFit()
                                    .frame(maxWidth: 280, maxHeight: 160)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .accessibilityLabel("附带的屏幕截图")
                            } else {
                                Label("已附带图片", systemImage: "photo")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                        .padding(.horizontal, 18).padding(.vertical, 13)
                        .background(Color.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                CopyButton(text: message.text)
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            AssistantResponseView(response: AssistantResponse(message), canBranch: canBranch) { _ in branch() }
        }
    }
}
