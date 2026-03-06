import Foundation
import SwiftData
import SwiftUI

@Observable
final class ChatViewModel {
    var modelContext: ModelContext?
    var conversations: [Conversation] = []
    var selectedConversation: Conversation?
    var selectedLeaf: MessageNode?
    var currentPath: [MessageNode] = []
    var isStreaming = false
    var streamingContent = ""
    var errorMessage: String?
    var inputText = ""

    // MARK: - Setup

    func loadConversations(context: ModelContext) {
        self.modelContext = context
        let descriptor = FetchDescriptor<Conversation>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        conversations = (try? context.fetch(descriptor)) ?? []
    }

    // MARK: - Conversation Management

    func createConversation(providerID: String) {
        guard let context = modelContext else { return }
        let conv = Conversation(providerID: providerID)
        context.insert(conv)
        try? context.save()
        conversations.insert(conv, at: 0)
        selectedConversation = conv
        selectedLeaf = nil
        currentPath = []
    }

    func deleteConversation(_ conversation: Conversation) {
        guard let context = modelContext else { return }
        context.delete(conversation)
        try? context.save()
        conversations.removeAll { $0.id == conversation.id }
        if selectedConversation?.id == conversation.id {
            selectedConversation = conversations.first
            selectLatestLeaf()
        }
    }

    // MARK: - Navigation

    func selectNode(_ node: MessageNode) {
        selectedLeaf = node
        currentPath = node.pathFromRoot
    }

    func selectLatestLeaf() {
        guard let conv = selectedConversation else {
            currentPath = []
            selectedLeaf = nil
            return
        }

        // Find the most recent leaf
        let leaves = conv.leaves
        if let latest = leaves.sorted(by: { $0.timestamp > $1.timestamp }).first {
            selectNode(latest)
        } else {
            currentPath = []
            selectedLeaf = nil
        }
    }

    // MARK: - Branching

    /// Create a new branch from a given node (user sends a different message from this point)
    func branchFrom(node: MessageNode, newUserMessage: String) async {
        guard let context = modelContext,
              let conv = selectedConversation else { return }

        // Create user message as a new child of the given node
        let userNode = MessageNode(role: .user, content: newUserMessage, parent: node)
        context.insert(userNode)
        node.children.append(userNode)

        conv.updatedAt = Date()
        conv.autoTitle()
        try? context.save()

        selectNode(userNode)

        // Send to LLM
        await sendToLLM(parentNode: userNode, conversation: conv)
    }

    // MARK: - Send Message

    func sendMessage() async {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        guard let context = modelContext,
              let conv = selectedConversation else {
            errorMessage = "No conversation selected"
            return
        }

        inputText = ""

        // Create user message node
        let userNode = MessageNode(role: .user, content: text)
        context.insert(userNode)

        if let leaf = selectedLeaf {
            // Append to current path
            userNode.parent = leaf
            leaf.children.append(userNode)
        } else {
            // First message in conversation
            userNode.conversation = conv
            conv.rootMessages.append(userNode)
        }

        conv.updatedAt = Date()
        conv.autoTitle()
        try? context.save()

        selectNode(userNode)

        // Send to LLM
        await sendToLLM(parentNode: userNode, conversation: conv)
    }

    private func sendToLLM(parentNode: MessageNode, conversation: Conversation) async {
        guard let context = modelContext else { return }

        // Get provider
        let providerConfig: ProviderConfig?
        let providerDescriptor = FetchDescriptor<ProviderConfig>()
        let allProviders = (try? context.fetch(providerDescriptor)) ?? []
        providerConfig = allProviders.first { $0.id.uuidString == conversation.providerID }
            ?? allProviders.first { $0.isDefault }
            ?? allProviders.first

        guard let config = providerConfig else {
            errorMessage = "No provider configured. Go to Settings → Providers to add one."
            return
        }

        let provider = ProviderFactory.create(from: config)

        // Build message history from path
        let path = parentNode.pathFromRoot
        let messages = path.map { (role: $0.role, content: $0.content) }

        // Create assistant node
        let assistantNode = MessageNode(role: .assistant, content: "", parent: parentNode)
        context.insert(assistantNode)
        parentNode.children.append(assistantNode)

        isStreaming = true
        streamingContent = ""
        errorMessage = nil

        selectNode(assistantNode)

        do {
            let stream = try await provider.sendMessage(
                messages: messages,
                model: config.modelName,
                stream: true
            )

            for try await chunk in stream {
                streamingContent += chunk
                assistantNode.content = streamingContent
            }

            assistantNode.content = streamingContent
            conversation.updatedAt = Date()
            try? context.save()

        } catch {
            errorMessage = error.localizedDescription
            // Remove empty assistant node on error
            if assistantNode.content.isEmpty {
                context.delete(assistantNode)
                parentNode.children.removeAll { $0.id == assistantNode.id }
                selectNode(parentNode)
            }
        }

        isStreaming = false
        streamingContent = ""
        selectNode(assistantNode.content.isEmpty ? parentNode : assistantNode)
    }

    // MARK: - Export

    func exportCurrentPath() -> String {
        var output = "# \(selectedConversation?.title ?? "Chat Export")\n\n"
        output += "Exported: \(Date().formatted())\n\n---\n\n"

        for node in currentPath {
            output += "### \(node.role.displayName)\n\n"
            output += node.content + "\n\n---\n\n"
        }

        return output
    }

    func exportFullTree() -> String {
        guard let conv = selectedConversation else { return "" }

        var output = "# \(conv.title)\n\n"
        output += "Exported: \(Date().formatted())\n\n"

        func exportNode(_ node: MessageNode, indent: Int) {
            let prefix = String(repeating: "  ", count: indent)
            output += "\(prefix)[\(node.role.displayName)] \(node.content)\n\n"
            for child in node.children.sorted(by: { $0.timestamp < $1.timestamp }) {
                exportNode(child, indent: indent + 1)
            }
        }

        for root in conv.rootMessages.sorted(by: { $0.timestamp < $1.timestamp }) {
            exportNode(root, indent: 0)
        }

        return output
    }

    /// Extract all text from current path as plain text
    func extractText() -> String {
        currentPath.map { "\($0.role.displayName): \($0.content)" }
            .joined(separator: "\n\n")
    }
}
