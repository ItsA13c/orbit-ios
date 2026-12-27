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
    var reasoningEffortValue: String? {
        switch self {
        case .none: return nil
        case .low: return "low"
        case .medium: return "medium"
        case .high: return "high"
        }
    }
    static func from(reasoningEffort: String?) -> ThinkingLevel {
        guard let effort = reasoningEffort?.lowercased() else { return .none }
        return ThinkingLevel(rawValue: effort) ?? .none
    }
}

enum MessageRole: String, Codable {
    case user, assistant, system, tool
}

struct ImageAttachment: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var mimeType: String
    var filename: String?

    init(id: String, mimeType: String = "image/jpeg", filename: String? = nil) {
        self.id = id
        self.mimeType = mimeType
        self.filename = filename
    }
}

struct HubToolCall: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var serverName: String
    var args: String
    var result: String? = nil
    var durationMs: Int? = nil
    var error: String? = nil

    var isError: Bool {
        if let e = error, !e.isEmpty { return true }
        return false
    }

    var isCompleted: Bool {
        result != nil || isError || durationMs != nil
    }
}

struct GenerationStats: Codable, Equatable {
    var tokPerSec: Double? = nil
    var ttftSec: Double? = nil
    var tokens: Int? = nil
    var durationSec: Double? = nil

    var formatted: String {
        var parts: [String] = []
        if let tps = tokPerSec {
            parts.append(String(format: "%.1f tok/s", tps))
        }
        if let ttft = ttftSec {
            parts.append(String(format: "TTFT %.2f s", ttft))
        }
        if let count = tokens {
            parts.append("\(count) tokens")
        }
        return parts.joined(separator: " · ")
    }
}

struct ChatMessage: Identifiable, Codable, Equatable {
    var id: String
    var role: MessageRole
    var content: String
    var reasoning: String?
    var toolCalls: [HubToolCall]?
    var attachments: [ImageAttachment]?
    var stats: GenerationStats?
    var status: String?
    var seq: Int?
    var createdAt: Double?

    init(
        id: String = UUID().uuidString,
        role: MessageRole,
        content: String,
        reasoning: String? = nil,
        toolCalls: [HubToolCall]? = nil,
        attachments: [ImageAttachment]? = nil,
        stats: GenerationStats? = nil,
        status: String? = "done",
        seq: Int? = nil,
        createdAt: Double? = nil
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.reasoning = reasoning
        self.toolCalls = toolCalls
        self.attachments = attachments
        self.stats = stats
        self.status = status
        self.seq = seq
        self.createdAt = createdAt
    }
}

struct ConversationSummary: Identifiable, Codable, Equatable {
    var id: String
    var title: String
    var providerId: String? = nil
    var modelId: String? = nil
    var systemPrompt: String? = nil
    var reasoningEffort: String? = nil
    var temperature: Double? = nil
    var mcpEnabled: Bool? = nil
    var streaming: Bool? = nil
    var createdAt: Double? = nil
    var updatedAt: Double? = nil
}

struct ConversationDetail: Identifiable, Equatable {
    var id: String
    var title: String
    var providerId: String?
    var modelId: String?
    var systemPrompt: String
    var reasoningEffort: String?
    var temperature: Double?
    var mcpEnabled: Bool
    var streaming: Bool
    var createdAt: Double?
    var updatedAt: Double?
    var messages: [ChatMessage]

    var thinkingLevel: ThinkingLevel {
        ThinkingLevel.from(reasoningEffort: reasoningEffort)
    }

    var asSummary: ConversationSummary {
        ConversationSummary(
            id: id,
            title: title,
            providerId: providerId,
            modelId: modelId,
            systemPrompt: systemPrompt,
            reasoningEffort: reasoningEffort,
            temperature: temperature,
            mcpEnabled: mcpEnabled,
            streaming: streaming,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}

struct HubModel: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var providerId: String
    var providerName: String? = nil
    var contextLength: Int? = nil
    var ownedBy: String? = nil
    var alias: String? = nil
    var displayName: String? = nil
    var pinned: Bool? = nil
    var hidden: Bool? = nil
    var supportsVision: Bool? = nil
    var inputModalities: [String]? = nil

    var uniqueKey: String { "\(providerId)::\(id)" }

    var resolvedDisplayName: String {
        if let d = displayName, !d.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return d
        }
        if let a = alias, !a.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return a
        }
        return id
    }

    var isPinned: Bool { pinned ?? false }
    var isHidden: Bool { hidden ?? false }

    var allowsImages: Bool {
        if supportsVision == true { return true }
        if let mods = inputModalities, mods.contains(where: { $0.lowercased() == "image" }) {
            return true
        }
        return false
    }

    var contextLabel: String? {
        guard let ctx = contextLength, ctx > 0 else { return nil }
        if ctx >= 1024 {
            return "\(ctx / 1024)K ctx"
        }
        return "\(ctx) ctx"
    }
}

struct HubProviderModels: Identifiable, Codable, Equatable {
    var id: String { providerId }
    var providerId: String
    var providerName: String
    var error: String?
    var latencyMs: Int?
    var models: [HubModel]
}

struct HubModelsResponse: Codable {
    var providers: [HubProviderModels]?
    var models: [HubModel]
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
    var description: String? = nil
}

struct MCPServerConfig: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var url: String
    var transport: MCPTransport
    var enabled: Bool
    var hasAuth: Bool? = nil
    var tools: [MCPTool]? = nil
    var lastError: String? = nil
    var updatedAt: Double? = nil

    var toolList: [MCPTool] { tools ?? [] }
}

struct SearchResult: Identifiable, Codable, Equatable {
    var id: String { conversationId }
    var conversationId: String
    var title: String
    var updatedAt: Double? = nil
    var snippet: String? = nil
    var score: Double? = nil
}

struct AuthUser: Codable, Equatable {
    var id: String
    var username: String
    var via: String?
}

struct AuthMeResponse: Codable {
    var authenticated: Bool
    var hasOwner: Bool?
    var user: AuthUser?
    var deviceId: String?
}

struct HealthResponse: Codable {
    var ok: Bool
    var service: String?
    var version: String?
    var hasOwner: Bool?
}

struct HubSettingsResponse: Codable {
    var host: String?
    var port: Int?
    var publicUrl: String?
    var globalSystemPrompt: String?
    var defaultProviderId: String?
    var defaultModelId: String?
}

struct StreamEventPayload: Codable {
    var type: String
    var conversationId: String?
    var messageId: String?
    var delta: String?
    var content: String?
    var reasoning: String?
    var toolCall: HubToolCall?
    var toolCalls: [HubToolCall]?
    var title: String?
    var stats: GenerationStats?
    var error: String?
    var status: String?
}

struct LocalPreferences: Codable, Equatable {
    var theme: ThemeMode = .dark
    var showTokenStats: Bool = true
    var selectedProviderId: String?
    var selectedModelId: String?
    var defaultThinkingLevel: ThinkingLevel = .none
    var defaultMCPEnabled: Bool = true

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(ThemeMode.self, forKey: .theme) ?? .dark
        showTokenStats = try c.decodeIfPresent(Bool.self, forKey: .showTokenStats) ?? true
        selectedProviderId = try c.decodeIfPresent(String.self, forKey: .selectedProviderId)
        selectedModelId = try c.decodeIfPresent(String.self, forKey: .selectedModelId)
        defaultThinkingLevel = try c.decodeIfPresent(ThinkingLevel.self, forKey: .defaultThinkingLevel) ?? .none
        defaultMCPEnabled = try c.decodeIfPresent(Bool.self, forKey: .defaultMCPEnabled) ?? true
    }
}
