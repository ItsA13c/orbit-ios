import Foundation
import SwiftUI

enum ThemeMode: String, Codable, CaseIterable, Identifiable {
    case dark, light, system
    var id: String { rawValue }
    var label: String {
        switch self {
        case .dark: return "Dark"
        case .light: return "Light"
        case .system: return "System"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }
}

enum ThinkingLevel: String, Codable, CaseIterable, Identifiable {
    case none, low, medium, high
    var id: String { rawValue }
    var label: String {
        switch self {
        case .none: return "Off"
        case .low: return "Low"
        case .medium: return "Medium"
        case .high: return "High"
        }
    }
}

enum MessageRole: String, Codable {
    case user, assistant, system, tool
}

struct ImageAttachment: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var filename: String
    var mimeType: String = "image/jpeg"
}

struct ToolCallRecord: Identifiable, Codable, Equatable {
    var id: String
    var serverId: UUID
    var serverName: String
    var toolName: String
    var wireName: String?
    var argumentsJSON: String
    var resultText: String?
    var isError: Bool = false
    var durationMs: Int?
    var isCompleted: Bool { resultText != nil }
}

struct GenerationStats: Codable, Equatable {
    var tokensPerSecond: Double
    var ttftSeconds: Double
    var tokenCount: Int

    var formatted: String {
        String(format: "%.1f tok/s · TTFT %.2f s · %d tokens", tokensPerSecond, ttftSeconds, tokenCount)
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var role: MessageRole
    var content: String
    var reasoning: String?
    var toolCalls: [ToolCallRecord]?
    var toolCallId: String?
    var toolName: String?
    var attachments: [ImageAttachment]?
    var stats: GenerationStats?
    var createdAt: Date = Date()
}

struct Conversation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var messages: [ChatMessage] = []
    var systemPrompt: String = ""
    var thinkingLevel: ThinkingLevel = .none
    var mcpEnabled: Bool = true
    var modelId: String?
    var providerId: UUID?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
}

struct ProviderConfig: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var baseURL: String
    var hasAPIKey: Bool = false
    var cachedModels: [ModelEntry] = []
    var lastRefreshed: Date?

    var normalizedBaseURL: String {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        return trimmed
    }

    var modelsURL: URL? {
        guard !normalizedBaseURL.isEmpty else { return nil }
        return URL(string: "\(normalizedBaseURL)/models")
    }

    var chatCompletionsURL: URL? {
        guard !normalizedBaseURL.isEmpty else { return nil }
        return URL(string: "\(normalizedBaseURL)/chat/completions")
    }
}

struct ModelEntry: Identifiable, Codable, Equatable {
    var id: String
    var contextLength: Int?
    var supportsVision: Bool = false

    var contextLabel: String? {
        guard let ctx = contextLength, ctx > 0 else { return nil }
        if ctx >= 1024 {
            return "\(ctx / 1024)K ctx"
        }
        return "\(ctx) ctx"
    }
}

enum MCPTransport: String, Codable, CaseIterable, Identifiable {
    case streamableHTTP = "streamable_http"
    case sse = "sse"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .streamableHTTP: return "Streamable HTTP"
        case .sse: return "SSE"
        }
    }
}

struct MCPTool: Identifiable, Codable, Equatable {
    var id: String { name }
    var name: String
    var description: String
    var inputSchemaJSON: String
    var isEnabled: Bool = true
}

struct MCPServerConfig: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var url: String
    var transport: MCPTransport = .streamableHTTP
    var isEnabled: Bool = true
    var hasAuthHeader: Bool = false
    var tools: [MCPTool] = []
    var lastStatus: String?
    var lastSynced: Date?

    var enabledTools: [MCPTool] {
        isEnabled ? tools.filter { $0.isEnabled } : []
    }
}

struct AppSettings: Codable, Equatable {
    var theme: ThemeMode = .dark
    var showTokenStats: Bool = true
    var defaultSystemPrompt: String = ""
    var injectDateContext: Bool = true
    var defaultThinkingLevel: ThinkingLevel = .none
    var temperature: Double = 0.7
    var topP: Double = 0.95
    var maxTokens: Int = 4096
    var globalMCPEnabled: Bool = true
    var maxToolRounds: Int = 6
    var selectedProviderId: UUID?
    var selectedModelId: String?

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(ThemeMode.self, forKey: .theme) ?? .dark
        showTokenStats = try c.decodeIfPresent(Bool.self, forKey: .showTokenStats) ?? true
        defaultSystemPrompt = try c.decodeIfPresent(String.self, forKey: .defaultSystemPrompt) ?? ""
        injectDateContext = try c.decodeIfPresent(Bool.self, forKey: .injectDateContext) ?? true
        defaultThinkingLevel = try c.decodeIfPresent(ThinkingLevel.self, forKey: .defaultThinkingLevel) ?? .none
        temperature = try c.decodeIfPresent(Double.self, forKey: .temperature) ?? 0.7
        topP = try c.decodeIfPresent(Double.self, forKey: .topP) ?? 0.95
        maxTokens = try c.decodeIfPresent(Int.self, forKey: .maxTokens) ?? 4096
        globalMCPEnabled = try c.decodeIfPresent(Bool.self, forKey: .globalMCPEnabled) ?? true
        maxToolRounds = try c.decodeIfPresent(Int.self, forKey: .maxToolRounds) ?? 6
        selectedProviderId = try c.decodeIfPresent(UUID.self, forKey: .selectedProviderId)
        selectedModelId = try c.decodeIfPresent(String.self, forKey: .selectedModelId)
    }
}
