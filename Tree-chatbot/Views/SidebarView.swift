import SwiftUI
import SwiftData

struct SidebarView: View {
    @Bindable var viewModel: ChatViewModel
    @State private var searchText = ""

    var filteredConversations: [Conversation] {
        if searchText.isEmpty {
            return viewModel.conversations
        }
        return viewModel.conversations.filter {
            $0.title.localizedCaseInsensitiveContains(searchText)
        }
    }

    var body: some View {
        List(selection: Binding(
            get: { viewModel.selectedConversation?.id },
            set: { newID in
                if let conv = viewModel.conversations.first(where: { $0.id == newID }) {
                    viewModel.selectedConversation = conv
                    viewModel.selectLatestLeaf()
                }
            }
        )) {
            Section("Conversations") {
                ForEach(filteredConversations) { conversation in
                    ConversationRow(conversation: conversation)
                        .tag(conversation.id)
                        .contextMenu {
                            Button("Delete", role: .destructive) {
                                viewModel.deleteConversation(conversation)
                            }
                        }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Search chats...")
        .listStyle(.sidebar)
        .frame(minWidth: 200)
        .navigationTitle("ChatTree")
    }
}

struct ConversationRow: View {
    let conversation: Conversation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(conversation.title)
                .font(.headline)
                .lineLimit(1)

            HStack {
                Text(conversation.updatedAt.formatted(.relative(presentation: .named)))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                let branchCount = conversation.leaves.count
                if branchCount > 1 {
                    Label("\(branchCount)", systemImage: "arrow.triangle.branch")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 2)
    }
}
