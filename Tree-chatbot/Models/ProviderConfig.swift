import Foundation
import SwiftData

@Model
final class ProviderConfig {
    var id: UUID
    var name: String
    var providerType: ProviderType
    var apiKey: String
    var baseURL: String
    var modelName: String
    var isDefault: Bool
    var createdAt: Date

    init(
        name: String,
        providerType: ProviderType,
        apiKey: String = "",
        baseURL: String = "",
        modelName: String = "",
        isDefault: Bool = false
    ) {
        self.id = UUID()
        self.name = name
        self.providerType = providerType
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.modelName = modelName
        self.isDefault = isDefault
        self.createdAt = Date()
    }
}

enum ProviderType: String, Codable, CaseIterable, Identifiable {
    case openAI = "OpenAI"
    case anthropic = "Anthropic"
    case ollama = "Ollama"
    case lmStudio = "LM Studio"
    case custom = "Custom (OpenAI-compatible)"

    var id: String { rawValue }

    var defaultBaseURL: String {
        switch self {
        case .openAI: return "https://api.openai.com/v1"
        case .anthropic: return "https://api.anthropic.com/v1"
        case .ollama: return "http://localhost:11434"
        case .lmStudio: return "http://localhost:1234/v1"
        case .custom: return ""
        }
    }

    var requiresAPIKey: Bool {
        switch self {
        case .ollama, .lmStudio: return false
        default: return true
        }
    }

    var defaultModels: [String] {
        switch self {
        case .openAI: return ["gpt-4o", "gpt-4o-mini", "gpt-4-turbo", "gpt-3.5-turbo"]
        case .anthropic: return ["claude-sonnet-4-20250514", "claude-haiku-4-20250414", "claude-opus-4-20250514"]
        case .ollama: return ["llama3.2", "mistral", "codellama", "phi3"]
        case .lmStudio: return ["local-model"]
        case .custom: return []
        }
    }

    var iconName: String {
        switch self {
        case .openAI: return "brain"
        case .anthropic: return "sparkle"
        case .ollama: return "desktopcomputer"
        case .lmStudio: return "server.rack"
        case .custom: return "network"
        }
    }
}
