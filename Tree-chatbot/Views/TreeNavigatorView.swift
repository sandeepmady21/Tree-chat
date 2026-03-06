import SwiftUI

struct TreeNavigatorView: View {
    @Bindable var viewModel: ChatViewModel

    var body: some View {
        Group {
            if let conversation = viewModel.selectedConversation {
                if conversation.rootMessages.isEmpty {
                    ContentUnavailableView(
                        "Start a conversation",
                        systemImage: "bubble.left.and.text.bubble.right",
                        description: Text("Send a message to begin")
                    )
                } else {
                    ScrollViewReader { proxy in
                        List {
                            ForEach(
                                conversation.rootMessages.sorted(by: { $0.timestamp < $1.timestamp })
                            ) { root in
                                TreeNodeView(
                                    node: root,
                                    viewModel: viewModel,
                                    scrollProxy: proxy
                                )
                            }
                        }
                        .listStyle(.sidebar)
                        .onChange(of: viewModel.selectedLeaf?.id) { _, newID in
                            if let id = newID {
                                withAnimation {
                                    proxy.scrollTo(id, anchor: .center)
                                }
                            }
                        }
                    }
                }
            } else {
                ContentUnavailableView(
                    "No conversation selected",
                    systemImage: "bubble.left",
                    description: Text("Create or select a conversation")
                )
            }
        }
        .frame(minWidth: 250)
        .navigationTitle("Tree")
    }
}

// MARK: - Recursive Tree Node

struct TreeNodeView: View {
    let node: MessageNode
    @Bindable var viewModel: ChatViewModel
    let scrollProxy: ScrollViewProxy
    @State private var isExpanded = true
    @State private var showBranchInput = false
    @State private var branchText = ""

    private var isSelected: Bool {
        viewModel.currentPath.contains(where: { $0.id == node.id })
    }

    private var isActiveLeaf: Bool {
        viewModel.selectedLeaf?.id == node.id
    }

    var body: some View {
        DisclosureGroup(isExpanded: $isExpanded) {
            ForEach(node.children.sorted(by: { $0.timestamp < $1.timestamp })) { child in
                TreeNodeView(
                    node: child,
                    viewModel: viewModel,
                    scrollProxy: scrollProxy
                )
            }
        } label: {
            nodeLabel
        }
        .id(node.id)
    }

    private var nodeLabel: some View {
        HStack(spacing: 8) {
            // Role indicator
            Image(systemName: node.role.iconName)
                .font(.caption)
                .foregroundStyle(roleColor)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                Text(node.role.displayName)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                Text(node.snippet)
                    .font(.caption)
                    .lineLimit(2)
                    .foregroundStyle(isSelected ? .primary : .secondary)
            }

            Spacer()

            // Branch indicator
            if node.children.count > 1 {
                Image(systemName: "arrow.triangle.branch")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(isActiveLeaf ? Color.accentColor.opacity(0.15) : (isSelected ? Color.accentColor.opacity(0.07) : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            if node.children.isEmpty || node.role == .assistant {
                // Navigate to this node as the leaf
                viewModel.selectNode(findLeaf(from: node))
            } else {
                viewModel.selectNode(findLeaf(from: node))
            }
        }
        .contextMenu {
            Button("Branch from here...") {
                showBranchInput = true
            }
            .disabled(node.role != .assistant && node.role != .user)

            Button("Copy text") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(node.content, forType: .string)
            }

            Divider()

            Button("Navigate here") {
                viewModel.selectNode(findLeaf(from: node))
            }
        }
        .popover(isPresented: $showBranchInput) {
            VStack(spacing: 12) {
                Text("New Branch")
                    .font(.headline)
                TextEditor(text: $branchText)
                    .frame(width: 300, height: 100)
                    .font(.body)
                HStack {
                    Button("Cancel") {
                        showBranchInput = false
                        branchText = ""
                    }
                    Spacer()
                    Button("Send") {
                        showBranchInput = false
                        let text = branchText
                        branchText = ""
                        Task {
                            await viewModel.branchFrom(node: node, newUserMessage: text)
                        }
                    }
                    .disabled(branchText.trimmingCharacters(in: .whitespaces).isEmpty)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding()
        }
    }

    private var roleColor: Color {
        switch node.role {
        case .system: return .gray
        case .user: return .blue
        case .assistant: return .green
        }
    }

    /// Walk down to the most recent leaf from a node
    private func findLeaf(from node: MessageNode) -> MessageNode {
        if node.children.isEmpty { return node }
        let sorted = node.children.sorted(by: { $0.timestamp > $1.timestamp })
        return findLeaf(from: sorted.first!)
    }
}
