import SwiftUI
import AppKit

struct ChatTranscriptView: View {
    @Bindable var store: ChatStore
    var compact = false

    @State private var scrollState = TranscriptScrollState()
    @State private var userIsScrolling = false
    @State private var visibleMessageIDs: Set<String> = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let bottomID = "hermac-transcript-bottom"
    private var turns: [ConversationTurn] { ConversationTurn.make(from: store.messages) }
    private var items: [TranscriptItem] { TranscriptItem.make(from: store.messages) }
    private var activeTurnID: String? {
        if scrollState.isAtBottom { return turns.last?.id }
        return turns.first { turn in turn.messageIDs.contains { visibleMessageIDs.contains($0) } }?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: compact ? 24 : 28) {
                    ForEach(items) { item in
                        Group {
                            switch item {
                            case .user(let message):
                                MessageView(message: message)
                            case .response(let response):
                                AssistantResponseView(response: response,
                                    canBranch: store.connection == .connected
                                        && !store.isRunning && !store.isSubmitting && !store.isBranching) { message in
                                    Task { await store.branch(after: message) }
                                }
                            }
                        }
                        .id(item.id)
                    }
                    Color.clear.frame(height: 1).id(bottomID)
                }
                .scrollTargetLayout()
                .frame(maxWidth: compact ? .infinity : 730)
                .padding(.leading, compact ? 40 : 44)
                .padding(.trailing, compact ? 24 : 32)
                .padding(.top, compact ? 20 : 28)
                .padding(.bottom, compact ? 8 : 12)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom, for: .initialOffset)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentSize.height - geometry.visibleRect.maxY <= 24
            } action: { _, atBottom in
                scrollState.observe(atBottom: atBottom, userIsScrolling: userIsScrolling)
            }
            .onScrollPhaseChange { _, phase in
                userIsScrolling = phase == .interacting || phase == .decelerating
            }
            .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.01) { ids in
                visibleMessageIDs = Set(ids)
            }
            .onChange(of: turns.count) { old, new in
                if new > old {
                    scrollState.showLatest()
                    proxy.scrollTo(bottomID, anchor: .bottom)
                }
            }
            .task(id: TranscriptTail(store.messages.last)) {
                // Wait for the new streamed content to participate in layout.
                // Expanding an older reasoning section does not change this task.
                await Task.yield()
                if !Task.isCancelled, scrollState.followsLatest, !userIsScrolling {
                    proxy.scrollTo(bottomID, anchor: .bottom)
                }
            }
            .onChange(of: store.selectedID) {
                scrollState = TranscriptScrollState()
                visibleMessageIDs = []
                proxy.scrollTo(bottomID, anchor: .bottom)
            }
            .overlay(alignment: .bottomTrailing) {
                if !scrollState.isAtBottom {
                    Button("回到最下方", systemImage: "arrow.down") {
                        scrollState.showLatest()
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                            proxy.scrollTo(bottomID, anchor: .bottom)
                        }
                    }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 14, weight: .semibold))
                    .buttonStyle(.glass).controlSize(.large).buttonBorderShape(.circle)
                    .help("回到最新消息")
                    .accessibilityIdentifier("scrollToLatest")
                    .padding(.trailing, compact ? 20 : 28).padding(.bottom, 16)
                }
            }
            .overlay(alignment: .leading) {
                if turns.count >= QuestionNavigation.minimumTurnCount {
                    QuestionNavigator(turns: turns, activeID: activeTurnID, compact: compact) { turn in
                        scrollState.showEarlierTurn()
                        withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                            proxy.scrollTo(turn.targetID, anchor: .top)
                        }
                    }
                    .frame(width: compact ? 36 : 40)
                    .padding(.vertical, 16)
                }
            }
        }
    }
}

private struct TranscriptTail: Equatable {
    let id: String?
    let text: String
    let reasoning: String

    init(_ message: ChatMessage?) {
        id = message?.id
        text = message?.text ?? ""
        reasoning = message?.reasoning ?? ""
    }
}

private struct QuestionNavigator: View {
    let turns: [ConversationTurn]
    let activeID: String?
    let compact: Bool
    let jump: (ConversationTurn) -> Void

    @State private var hoveredID: String?
    @State private var windowCenterY: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var railWidth: CGFloat { compact ? 36 : 40 }
    private var markerAreaWidth: CGFloat { compact ? 22 : 28 }
    private let rowHeight: CGFloat = 28
    private var activeIndex: Int? { turns.firstIndex { $0.id == activeID } }
    private var hoveredIndex: Int? { turns.firstIndex { $0.id == hoveredID } }

    var body: some View {
        GeometryReader { geometry in
            let height = min(CGFloat(turns.count) * rowHeight, geometry.size.height)
            let center = min(max(windowCenterY ?? geometry.size.height / 2, height / 2), geometry.size.height - height / 2)
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(turns.enumerated()), id: \.element.id) { index, turn in
                            let marker = QuestionNavigation.marker(at: index, activeIndex: activeIndex,
                                                                   hoveredIndex: hoveredIndex)
                            Button {
                                jump(turn)
                            } label: {
                                ZStack(alignment: .leading) {
                                    Color.clear
                                    Capsule()
                                        .fill(Color.primary.opacity(marker.opacity))
                                        .frame(width: marker.width, height: 3)
                                        .frame(width: markerAreaWidth)
                                }
                                .frame(width: railWidth, height: rowHeight)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovering in
                                if hovering { hoveredID = turn.id }
                                else if hoveredID == turn.id { hoveredID = nil }
                            }
                            .popover(isPresented: Binding(
                                get: { hoveredID == turn.id },
                                set: { presented in
                                    if !presented, hoveredID == turn.id { hoveredID = nil }
                                }
                            ), arrowEdge: .trailing) {
                                preview(turn)
                            }
                            .id(turn.id)
                            .accessibilityLabel("第 \(index + 1) 个问题：\(turn.question)")
                            .accessibilityHint("跳转到这条问题的回复")
                            .accessibilityIdentifier("questionNavigation-\(index)")
                        }
                    }
                    .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: hoveredID)
                    .animation(reduceMotion ? nil : .smooth(duration: 0.16), value: activeID)
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.bottom)
                .frame(width: railWidth, height: height)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("问题导航")
                .onChange(of: activeID) {
                    if let activeID { proxy.scrollTo(activeID, anchor: .center) }
                }
            }
            .position(x: railWidth / 2, y: center)
        }
        .background(WindowCenterReader { windowCenterY = $0 })
    }

    private func preview(_ turn: ConversationTurn) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(turn.question).font(.system(size: 13, weight: .semibold)).lineLimit(2)
            Text(turn.answerPreview).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(3)
        }
        .padding(14)
        .frame(width: compact ? 290 : 340, alignment: .leading)
    }
}

/// Measures the native window midpoint in the rail's local coordinates, so
/// the composer and titlebar do not pull the navigation above the center.
private struct WindowCenterReader: NSViewRepresentable {
    let update: (CGFloat) -> Void

    func makeNSView(context: Context) -> CenterView {
        let view = CenterView()
        view.update = update
        return view
    }

    func updateNSView(_ view: CenterView, context: Context) { view.update = update }

    final class CenterView: NSView {
        var update: ((CGFloat) -> Void)?
        private var lastCenter: CGFloat?
        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); reportCenter() }
        override func layout() { super.layout(); reportCenter() }
        override func setFrameSize(_ size: NSSize) { super.setFrameSize(size); reportCenter() }

        private func reportCenter() {
            guard let window else { return }
            let center = convert(window.convertFromScreen(window.frame), from: nil).midY
            guard center != lastCenter else { return }
            lastCenter = center
            DispatchQueue.main.async { [weak self] in self?.update?(center) }
        }
    }
}
