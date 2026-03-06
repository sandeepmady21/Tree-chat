import SwiftUI
import SwiftData

struct ChatView: View {
    @Bindable var viewModel: ChatViewModel
    @FocusState private var inputFocused: Bool
    @State private var showSystemPrompt = false
    @State private var systemPromptText = ""

    @Query(sort: \ProviderConfig.createdAt)
    private var providers: [ProviderConfig]

    var body: some View {
        VStack(spacing: 0) {
            // Provider selector bar
            providerBar

            Divider()

            // Messages area
            if viewModel.currentPath.isEmpty && viewModel.selectedConversation != nil {
                Spacer()
                VStack(spacing: 12) {
                    Image(systemName: "bubble.left.and.text.bubble.right")
                        .font(.system(size: 48))
                        .foregroundStyle(.tertiary)
                    Text("Start a new conversation")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("Type a message below to begin")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            } else if viewModel.selectedConversation == nil {
                Spacer()
                ContentUnavailableView(
                    "No Chat Selected",
                    systemImage: "bubble.left",
                    description: Text("Create or select a conversation from the sidebar")
                )
                Spacer()
            } else {
                messageList
            }

            Divider()

            // Input area
            inputArea
        }
        .frame(minWidth: 400)
    }

    // MARK: - Provider Bar

    private var providerBar: some View {
        HStack {
            if let conv = viewModel.selectedConversation {
                let currentProvider = providers.first { $0.id.uuidString == conv.providerID }

                Menu {
                    ForEach(providers) { provider in
                        Button {
                            conv.providerID = provider.id.uuidString
                        } label: {
                            Label(provider.name, systemImage: provider.providerType.iconName)
                        }
                    }

                    if providers.isEmpty {
                        Text("No providers configured")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: currentProvider?.providerType.iconName ?? "questionmark.circle")
                        Text(currentProvider?.name ?? "Select Provider")
                            .font(.caption)
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)

                if let provider = currentProvider {
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(provider.modelName)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            // Branch count for current conversation
            if let conv = viewModel.selectedConversation {
                let leaves = conv.leaves.count
                if leaves > 1 {
                    Label("\(leaves) branches", systemImage: "arrow.triangle.branch")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                showSystemPrompt.toggle()
            } label: {
                Image(systemName: "gear")
                    .font(.caption)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showSystemPrompt) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("System Prompt")
                        .font(.headline)
                    TextEditor(text: $systemPromptText)
                        .frame(width: 350, height: 120)
                        .font(.body)
                    HStack {
                        Spacer()
                        Button("Apply") {
                            applySystemPrompt()
                            showSystemPrompt = false
                        }
                    }
                }
                .padding()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    // MARK: - Message List

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(viewModel.currentPath) { node in
                        MessageBubble(
                            node: node,
                            isStreaming: viewModel.isStreaming && node.id == viewModel.selectedLeaf?.id,
                            onBranch: {
                                // Trigger branch from this node
                            }
                        )
                        .id(node.id)
                    }
                }
                .padding(.vertical, 16)
            }
            .onChange(of: viewModel.selectedLeaf?.id) { _, _ in
                scrollToBottom(proxy: proxy)
            }
            .onChange(of: viewModel.streamingContent) { _, _ in
                scrollToBottom(proxy: proxy)
            }
        }
    }

    private func scrollToBottom(proxy: ScrollViewProxy) {
        if let lastID = viewModel.currentPath.last?.id {
            withAnimation(.easeOut(duration: 0.2)) {
                proxy.scrollTo(lastID, anchor: .bottom)
            }
        }
    }

    // MARK: - Input Area
    @ViewBuilder
    private var inputArea: some View {
        HStack(alignment: .bottom, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if viewModel.inputText.isEmpty {
                    Text("Message...")
                        .foregroundStyle(.tertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                }

                TextEditor(text: $viewModel.inputText)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 36, maxHeight: 150)
                    .fixedSize(horizontal: false, vertical: true)
                    .focused($inputFocused)
                    .onSubmit {
                        if !NSEvent.modifierFlags.contains(.shift) {
                            Task { await viewModel.sendMessage() }
                        }
                    }
            }

            Button {
                Task { await viewModel.sendMessage() }
            } label: {
                Image(systemName: viewModel.isStreaming ? "stop.fill" : "arrow.up.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)
            .foregroundStyle(viewModel.inputText.isEmpty && !viewModel.isStreaming ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Color.accentColor))
            .disabled(viewModel.inputText.trimmingCharacters(in: .whitespaces).isEmpty && !viewModel.isStreaming)
            .keyboardShortcut(.return, modifiers: .command)
        }
        .padding(12)
        .background(.bar)

        if let error = viewModel.errorMessage {
            HStack {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.yellow)
                Text(error)
                    .font(.caption)
                Spacer()
                Button("Dismiss") { viewModel.errorMessage = nil }
                    .font(.caption)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.1))
        }
    }

    private func applySystemPrompt() {
        guard let context = viewModel.modelContext,
              let conv = viewModel.selectedConversation,
              !systemPromptText.isEmpty else { return }

        // Add system message as root if none exists
        let hasSystem = conv.rootMessages.contains { $0.role == .system }
        if !hasSystem {
            let systemNode = MessageNode(role: .system, content: systemPromptText, parent: nil, conversation: conv)
            context.insert(systemNode)
            conv.rootMessages.insert(systemNode, at: 0)
            try? context.save()
        }
    }
}

// MARK: - Message Bubble

struct MessageBubble: View {
    let node: MessageNode
    let isStreaming: Bool
    let onBranch: () -> Void
    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // Avatar
            Image(systemName: node.role.iconName)
                .font(.body)
                .foregroundStyle(.white)
                .frame(width: 28, height: 28)
                .background(avatarColor, in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(node.role.displayName)
                        .font(.caption)
                        .fontWeight(.semibold)
                        .foregroundStyle(.secondary)

                    Text(node.timestamp.formatted(.dateTime.hour().minute()))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)

                    // Branch indicator
                    if let parent = node.parent, parent.children.count > 1 {
                        let siblings = parent.children.sorted(by: { $0.timestamp < $1.timestamp })
                        if let idx = siblings.firstIndex(where: { $0.id == node.id }) {
                            Text("Branch \(idx + 1)/\(siblings.count)")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(.orange.opacity(0.15), in: Capsule())
                                .foregroundStyle(.orange)
                        }
                    }

                    Spacer()

                    if isHovering {
                        HStack(spacing: 4) {
                            Button {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(node.content, forType: .string)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption2)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Content
                Text(node.content + (isStreaming ? "▊" : ""))
                    .font(.body)
                    .textSelection(.enabled)
                    .lineSpacing(4)
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
        .onHover { isHovering = $0 }
    }

    private var avatarColor: Color {
        switch node.role {
        case .system: return .gray
        case .user: return .blue
        case .assistant: return .green
        }
    }
}
