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

    enum CodingKeys: String, CodingKey {
        case id, name, serverName, args, result, durationMs, error
    }

    init(
        id: String,
        name: String,
        serverName: String,
        args: String,
        result: String? = nil,
        durationMs: Int? = nil,
        error: String? = nil
    ) {
        self.id = id
        self.name = name
        self.serverName = serverName
        self.args = args
        self.result = result
        self.durationMs = durationMs
        self.error = error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? "tool"
        serverName = try c.decodeIfPresent(String.self, forKey: .serverName) ?? ""
        args = try c.decodeIfPresent(String.self, forKey: .args) ?? "{}"
        result = try c.decodeIfPresent(String.self, forKey: .result)
        if let ms = try? c.decode(Int.self, forKey: .durationMs) {
            durationMs = ms
        } else if let msDouble = try? c.decode(Double.self, forKey: .durationMs) {
            durationMs = Int(msDouble)
        } else {
            durationMs = nil
        }
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }

    var isError: Bool {
        if let e = error, !e.isEmpty { return true }
        return false
    }

    var isCompleted: Bool {
        result != nil || isError || durationMs != nil
    }
}

struct MessageBlock: Codable, Equatable {
    var type: String
    var text: String? = nil
    var id: String? = nil
    var name: String? = nil
    var serverName: String? = nil
    var args: String? = nil
    var result: String? = nil
    var durationMs: Int? = nil
    var error: String? = nil

    enum CodingKeys: String, CodingKey {
        case type, text, id, name, serverName, args, result, durationMs, error
    }

    init(
        type: String,
        text: String? = nil,
        id: String? = nil,
        name: String? = nil,
        serverName: String? = nil,
        args: String? = nil,
        result: String? = nil,
        durationMs: Int? = nil,
        error: String? = nil
    ) {
        self.type = type
        self.text = text
        self.id = id
        self.name = name
        self.serverName = serverName
        self.args = args
        self.result = result
        self.durationMs = durationMs
        self.error = error
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try c.decodeIfPresent(String.self, forKey: .type) ?? "unknown"
        text = try c.decodeIfPresent(String.self, forKey: .text)
        id = try c.decodeIfPresent(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name)
        serverName = try c.decodeIfPresent(String.self, forKey: .serverName)
        args = try c.decodeIfPresent(String.self, forKey: .args)
        result = try c.decodeIfPresent(String.self, forKey: .result)
        if let ms = try? c.decode(Int.self, forKey: .durationMs) {
            durationMs = ms
        } else if let msDouble = try? c.decode(Double.self, forKey: .durationMs) {
            durationMs = Int(msDouble)
        } else {
            durationMs = nil
        }
        error = try c.decodeIfPresent(String.self, forKey: .error)
    }

    static func thinking(_ text: String) -> MessageBlock {
        MessageBlock(type: "thinking", text: text)
    }

    static func text(_ text: String) -> MessageBlock {
        MessageBlock(type: "text", text: text)
    }

    static func tool(_ tc: HubToolCall) -> MessageBlock {
        MessageBlock(
            type: "tool",
            id: tc.id,
            name: tc.name,
            serverName: tc.serverName,
            args: tc.args,
            result: tc.result,
            durationMs: tc.durationMs,
            error: tc.error
        )
    }

    func asToolCall(fallbackId: String) -> HubToolCall? {
        guard type == "tool" else { return nil }
        let resolvedId: String
        if let rawId = id, !rawId.isEmpty {
            resolvedId = rawId
        } else {
            resolvedId = fallbackId
        }
        return HubToolCall(
            id: resolvedId,
            name: name ?? "tool",
            serverName: serverName ?? "",
            args: args ?? "{}",
            result: result,
            durationMs: durationMs,
            error: error
        )
    }

    static func seedLegacy(reasoning: String?, toolCalls: [HubToolCall]?, content: String) -> [MessageBlock] {
        var seeded: [MessageBlock] = []
        if let r = reasoning, !r.isEmpty {
            seeded.append(.thinking(r))
        }
        if let tcs = toolCalls {
            for tc in tcs {
                seeded.append(.tool(tc))
            }
        }
        if !content.isEmpty {
            seeded.append(.text(content))
        }
        return seeded
    }

    static func appending(_ delta: String, type: String, to blocks: [MessageBlock]?) -> [MessageBlock] {
        var next = blocks ?? []
        guard !delta.isEmpty else { return next }
        if let lastIdx = next.indices.last, next[lastIdx].type == type {
            next[lastIdx].text = (next[lastIdx].text ?? "") + delta
        } else {
            next.append(MessageBlock(type: type, text: delta))
        }
        return next
    }

    static func upserting(toolCall: HubToolCall, in blocks: [MessageBlock]?) -> [MessageBlock] {
        var next = blocks ?? []
        let block = MessageBlock.tool(toolCall)
        if let idx = next.firstIndex(where: { $0.type == "tool" && $0.id == toolCall.id }) {
            next[idx] = block
        } else {
            next.append(block)
        }
        return next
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
    var reasoning: String? = nil
    var toolCalls: [HubToolCall]? = nil
    var blocks: [MessageBlock]? = nil
    var attachments: [ImageAttachment]? = nil
    var stats: GenerationStats? = nil
    var status: String? = nil
    var seq: Int? = nil
    var createdAt: Double? = nil

    init(
        id: String = UUID().uuidString,
        role: MessageRole,
        content: String,
        reasoning: String? = nil,
        toolCalls: [HubToolCall]? = nil,
        blocks: [MessageBlock]? = nil,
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
        self.blocks = blocks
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
    var host: String? = nil
    var port: Int? = nil
    var publicUrl: String? = nil
    var globalSystemPrompt: String? = nil
    var defaultProviderId: String? = nil
    var defaultModelId: String? = nil
    var defaultReasoningEffort: String? = nil
}

struct StreamEventPayload: Codable {
    var type: String
    var conversationId: String? = nil
    var messageId: String? = nil
    var delta: String? = nil
    var content: String? = nil
    var reasoning: String? = nil
    var toolCall: HubToolCall? = nil
    var toolCalls: [HubToolCall]? = nil
    var blocks: [MessageBlock]? = nil
    var title: String? = nil
    var stats: GenerationStats? = nil
    var error: String? = nil
    var status: String? = nil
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
