import Foundation

// MARK: - Provider Protocol

protocol LLMProvider {
    func sendMessage(
        messages: [(role: MessageRole, content: String)],
        model: String,
        stream: Bool
    ) async throws -> AsyncThrowingStream<String, Error>

    func sendMessageSync(
        messages: [(role: MessageRole, content: String)],
        model: String
    ) async throws -> String
}

// MARK: - OpenAI-Compatible Provider (covers OpenAI, LM Studio, Ollama chat, Custom)

final class OpenAIProvider: LLMProvider {
    let baseURL: String
    let apiKey: String

    init(config: ProviderConfig) {
        self.apiKey = config.apiKey

        // Ollama uses a different chat endpoint
        if config.providerType == .ollama {
            self.baseURL = config.baseURL.isEmpty
                ? "http://localhost:11434/v1"
                : config.baseURL + "/v1"
        } else {
            self.baseURL = config.baseURL.isEmpty
                ? config.providerType.defaultBaseURL
                : config.baseURL
        }
    }

    func sendMessage(
        messages: [(role: MessageRole, content: String)],
        model: String,
        stream: Bool
    ) async throws -> AsyncThrowingStream<String, Error> {
        let url = URL(string: "\(baseURL)/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "stream": stream
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        if stream {
            return AsyncThrowingStream { continuation in
                Task {
                    do {
                        let (bytes, response) = try await URLSession.shared.bytes(for: request)
                        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                            let (data, _) = try await URLSession.shared.data(for: request)
                            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
                            throw ProviderError.apiError(errorMsg)
                        }

                        for try await line in bytes.lines {
                            if line.hasPrefix("data: "), line != "data: [DONE]" {
                                let json = String(line.dropFirst(6))
                                if let data = json.data(using: .utf8),
                                   let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                                   let choices = parsed["choices"] as? [[String: Any]],
                                   let delta = choices.first?["delta"] as? [String: Any],
                                   let content = delta["content"] as? String {
                                    continuation.yield(content)
                                }
                            }
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
        } else {
            // Non-streaming wrapped in a stream for uniformity
            return AsyncThrowingStream { continuation in
                Task {
                    do {
                        let result = try await self.sendMessageSync(messages: messages, model: model)
                        continuation.yield(result)
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
        }
    }

    func sendMessageSync(
        messages: [(role: MessageRole, content: String)],
        model: String
    ) async throws -> String {
        let url = URL(string: "\(baseURL)/chat/completions")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "model": model,
            "messages": messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "stream": false
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw ProviderError.apiError(errorMsg)
        }

        guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = parsed["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String
        else {
            throw ProviderError.invalidResponse
        }

        return content
    }
}

// MARK: - Anthropic Provider

final class AnthropicProvider: LLMProvider {
    let baseURL: String
    let apiKey: String

    init(config: ProviderConfig) {
        self.apiKey = config.apiKey
        self.baseURL = config.baseURL.isEmpty ? "https://api.anthropic.com/v1" : config.baseURL
    }

    func sendMessage(
        messages: [(role: MessageRole, content: String)],
        model: String,
        stream: Bool
    ) async throws -> AsyncThrowingStream<String, Error> {
        let url = URL(string: "\(baseURL)/messages")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        // Separate system message from conversation
        var systemPrompt: String? = nil
        var conversationMessages: [(role: MessageRole, content: String)] = []

        for msg in messages {
            if msg.role == .system {
                systemPrompt = msg.content
            } else {
                conversationMessages.append(msg)
            }
        }

        // Ensure messages alternate user/assistant properly
        var cleanMessages: [[String: String]] = []
        for msg in conversationMessages {
            let role = msg.role == .user ? "user" : "assistant"
            cleanMessages.append(["role": role, "content": msg.content])
        }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "messages": cleanMessages,
            "stream": stream
        ]
        if let sys = systemPrompt {
            body["system"] = sys
        }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        if stream {
            return AsyncThrowingStream { continuation in
                Task {
                    do {
                        let (bytes, response) = try await URLSession.shared.bytes(for: request)
                        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                            let (data, _) = try await URLSession.shared.data(for: request)
                            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
                            throw ProviderError.apiError(errorMsg)
                        }

                        for try await line in bytes.lines {
                            if line.hasPrefix("data: ") {
                                let json = String(line.dropFirst(6))
                                if let data = json.data(using: .utf8),
                                   let parsed = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                                   let type = parsed["type"] as? String {

                                    if type == "content_block_delta",
                                       let delta = parsed["delta"] as? [String: Any],
                                       let text = delta["text"] as? String {
                                        continuation.yield(text)
                                    }
                                }
                            }
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
        } else {
            return AsyncThrowingStream { continuation in
                Task {
                    do {
                        let result = try await self.sendMessageSync(messages: messages, model: model)
                        continuation.yield(result)
                        continuation.finish()
                    } catch {
                        continuation.finish(throwing: error)
                    }
                }
            }
        }
    }

    func sendMessageSync(
        messages: [(role: MessageRole, content: String)],
        model: String
    ) async throws -> String {
        let url = URL(string: "\(baseURL)/messages")!
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-api-key")
        request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")

        var systemPrompt: String? = nil
        var cleanMessages: [[String: String]] = []
        for msg in messages {
            if msg.role == .system {
                systemPrompt = msg.content
            } else {
                cleanMessages.append(["role": msg.role == .user ? "user" : "assistant", "content": msg.content])
            }
        }

        var body: [String: Any] = [
            "model": model,
            "max_tokens": 4096,
            "messages": cleanMessages,
            "stream": false
        ]
        if let sys = systemPrompt { body["system"] = sys }

        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)

        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            let errorMsg = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw ProviderError.apiError(errorMsg)
        }

        guard let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let content = parsed["content"] as? [[String: Any]],
              let text = content.first?["text"] as? String
        else {
            throw ProviderError.invalidResponse
        }

        return text
    }
}

// MARK: - Provider Factory

enum ProviderFactory {
    static func create(from config: ProviderConfig) -> LLMProvider {
        switch config.providerType {
        case .anthropic:
            return AnthropicProvider(config: config)
        case .openAI, .ollama, .lmStudio, .custom:
            return OpenAIProvider(config: config)
        }
    }
}

// MARK: - Errors

enum ProviderError: LocalizedError {
    case apiError(String)
    case invalidResponse
    case noProviderConfigured

    var errorDescription: String? {
        switch self {
        case .apiError(let msg): return "API Error: \(msg)"
        case .invalidResponse: return "Invalid response from provider"
        case .noProviderConfigured: return "No provider configured. Add one in Settings."
        }
    }
}
