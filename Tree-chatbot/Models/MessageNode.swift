import Foundation
import SwiftData

// MARK: - Message Node (Tree Structure)

@Model
final class MessageNode {
    var id: UUID
    var role: MessageRole
    var content: String
    var timestamp: Date
    var isActive: Bool

    @Relationship(inverse: \MessageNode.children)
    var parent: MessageNode?

    @Relationship(deleteRule: .cascade)
    var children: [MessageNode]

    @Relationship(inverse: \Conversation.rootMessages)
    var conversation: Conversation?

    init(
        role: MessageRole,
        content: String,
        parent: MessageNode? = nil,
        conversation: Conversation? = nil
    ) {
        self.id = UUID()
        self.role = role
        self.content = content
        self.timestamp = Date()
        self.isActive = true
        self.parent = parent
        self.children = []
        self.conversation = conversation
    }

    /// Returns the full path from root to this node
    var pathFromRoot: [MessageNode] {
        var path: [MessageNode] = []
        var current: MessageNode? = self
        while let node = current {
            path.insert(node, at: 0)
            current = node.parent
        }
        return path
    }

    /// Preview snippet for sidebar display
    var snippet: String {
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.count <= 60 {
            return clean
        }
        return String(clean.prefix(57)) + "..."
    }

    /// Depth in the tree (0 = root)
    var depth: Int {
        var d = 0
        var current = parent
        while current != nil {
            d += 1
            current = current?.parent
        }
        return d
    }
}

// MARK: - Message Role

enum MessageRole: String, Codable {
    case system
    case user
    case assistant

    var displayName: String {
        switch self {
        case .system: return "System"
        case .user: return "You"
        case .assistant: return "Assistant"
        }
    }

    var iconName: String {
        switch self {
        case .system: return "gear"
        case .user: return "person.fill"
        case .assistant: return "cpu"
        }
    }
}

// MARK: - Conversation

@Model
final class Conversation {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var providerID: String  // references ProviderConfig

    @Relationship(deleteRule: .cascade)
    var rootMessages: [MessageNode]

    init(title: String = "New Chat", providerID: String = "") {
        self.id = UUID()
        self.title = title
        self.createdAt = Date()
        self.updatedAt = Date()
        self.providerID = providerID
        self.rootMessages = []
    }

    /// All leaf nodes (endpoints of branches)
    var leaves: [MessageNode] {
        func findLeaves(_ node: MessageNode) -> [MessageNode] {
            if node.children.isEmpty {
                return [node]
            }
            return node.children.flatMap { findLeaves($0) }
        }
        return rootMessages.flatMap { findLeaves($0) }
    }

    /// Auto-generate title from first user message
    func autoTitle() {
        guard title == "New Chat",
              let firstUser = rootMessages.first?.children.first(where: { $0.role == .user })
                ?? rootMessages.first(where: { $0.role == .user })
        else { return }
        let text = firstUser.content.trimmingCharacters(in: .whitespacesAndNewlines)
        title = String(text.prefix(50)) + (text.count > 50 ? "..." : "")
    }
}
