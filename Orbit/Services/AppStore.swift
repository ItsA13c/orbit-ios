import Foundation
import SwiftUI
import UIKit

enum ActiveSheet: Identifiable, Equatable {
    case modelPicker
    case providers
    case customEndpoint
    case chatSettings
    case mcpServers
    case settings

    var id: String {
        switch self {
        case .modelPicker: return "modelPicker"
        case .providers: return "providers"
        case .customEndpoint: return "customEndpoint"
        case .chatSettings: return "chatSettings"
        case .mcpServers: return "mcpServers"
        case .settings: return "settings"
        }
    }
}

private struct PersistedState: Codable {
    var conversations: [Conversation]
    var providers: [ProviderConfig]
    var mcpServers: [MCPServerConfig]
    var settings: AppSettings
}

@MainActor
final class AppStore: ObservableObject {
    @Published var conversations: [Conversation] = []
    @Published var currentConversationId: UUID?
    @Published var providers: [ProviderConfig] = []
    @Published var mcpServers: [MCPServerConfig] = []
    @Published var settings: AppSettings = AppSettings()

    @Published var isStreaming = false
    @Published var errorBanner: String?
    @Published var showDrawer = false
    @Published var activeSheet: ActiveSheet?

    private let chatClient = ChatClient()
    private let mcpClient = MCPClient()
    private var streamTask: Task<Void, Never>?
    private var backgroundTaskId: UIBackgroundTaskIdentifier = .invalid

    let isDemoMode: Bool

    private var stateDir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Orbit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var imagesDir: URL {
        let dir = stateDir.appendingPathComponent("images", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var stateURL: URL { stateDir.appendingPathComponent("state.json") }

    init() {
        let args = ProcessInfo.processInfo.arguments
        self.isDemoMode = args.contains("-orbit-demo-mode")
        if isDemoMode {
            loadDemoFixtures(args: args)
        } else {
            load()
        }
    }

    var currentConversation: Conversation? {
        guard let id = currentConversationId else { return nil }
        return conversations.first { $0.id == id }
    }

    var selectedProvider: ProviderConfig? {
        if let pid = currentConversation?.providerId ?? settings.selectedProviderId,
           let found = providers.first(where: { $0.id == pid }) {
            return found
        }
        return providers.first
    }

    var selectedModelId: String {
        currentConversation?.modelId ?? settings.selectedModelId ?? selectedProvider?.cachedModels.first?.id ?? "Select model"
    }

    var activeMCPServerCount: Int {
        mcpServers.filter { $0.isEnabled }.count
    }

    var allEnabledMCPTools: [(server: MCPServerConfig, tool: MCPTool)] {
        guard settings.globalMCPEnabled else { return [] }
        guard currentConversation?.mcpEnabled ?? true else { return [] }
        return mcpServers.flatMap { srv in srv.enabledTools.map { (srv, $0) } }
    }

    var allAttachments: [ImageAttachment] {
        conversations.flatMap { $0.messages }.flatMap { $0.attachments ?? [] }
    }

    func imageURL(for attachment: ImageAttachment) -> URL {
        imagesDir.appendingPathComponent(attachment.filename)
    }

    func saveImageData(_ data: Data) -> ImageAttachment? {
        guard let ui = UIImage(data: data),
              let jpeg = ui.jpegData(compressionQuality: 0.85) else { return nil }
        let id = UUID()
        let filename = "\(id.uuidString).jpg"
        do {
            try jpeg.write(to: imagesDir.appendingPathComponent(filename))
            return ImageAttachment(id: id, filename: filename, mimeType: "image/jpeg")
        } catch {
            return nil
        }
    }

    // MARK: - Persistence

    func load() {
        guard let data = try? Data(contentsOf: stateURL),
              let saved = try? JSONDecoder().decode(PersistedState.self, from: data) else {
            return
        }
        conversations = saved.conversations
        providers = saved.providers
        mcpServers = saved.mcpServers
        settings = saved.settings
    }

    func save() {
        guard !isDemoMode else { return }
        let payload = PersistedState(
            conversations: conversations,
            providers: providers,
            mcpServers: mcpServers,
            settings: settings
        )
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: stateURL, options: [.atomic])
        }
    }

    func exportConversationsJSON() -> URL? {
        struct ExportMessage: Encodable {
            let role: String
            let content: String
            let reasoning: String?
            let createdAt: Int64
        }
        struct ExportConversation: Encodable {
            let title: String
            let modelId: String?
            let systemPrompt: String
            let createdAt: Int64
            let messages: [ExportMessage]
        }
        struct ExportBundle: Encodable {
            let version: Int
            let source: String
            let exportedAt: Int64
            let conversations: [ExportConversation]
        }

        let bundle = ExportBundle(
            version: 1,
            source: "orbit-ios-0.1.8",
            exportedAt: Int64(Date().timeIntervalSince1970 * 1000),
            conversations: conversations.map { conv in
                ExportConversation(
                    title: conv.title,
                    modelId: conv.modelId,
                    systemPrompt: conv.systemPrompt,
                    createdAt: Int64(conv.createdAt.timeIntervalSince1970 * 1000),
                    messages: conv.messages.compactMap { msg in
                        guard msg.role != .system else { return nil }
                        return ExportMessage(
                            role: msg.role.rawValue,
                            content: msg.content,
                            reasoning: msg.reasoning,
                            createdAt: Int64(msg.createdAt.timeIntervalSince1970 * 1000)
                        )
                    }
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(bundle) else { return nil }

        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let filename = "orbit-export-\(df.string(from: Date())).json"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: url, options: [.atomic])
            return url
        } catch {
            return nil
        }
    }

    // MARK: - Conversations

    func startNewChat() {
        stopStreaming()
        currentConversationId = nil
        errorBanner = nil
    }

    func selectConversation(_ id: UUID) {
        stopStreaming()
        currentConversationId = id
        errorBanner = nil
    }

    func deleteConversation(_ id: UUID) {
        conversations.removeAll { $0.id == id }
        if currentConversationId == id { currentConversationId = nil }
        save()
    }

    func renameConversation(_ id: UUID, title: String) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        conversations[idx].title = t
        save()
    }

    func selectModel(_ modelId: String, provider: ProviderConfig) {
        settings.selectedProviderId = provider.id
        settings.selectedModelId = modelId
        if let idx = currentConversationIndex {
            conversations[idx].providerId = provider.id
            conversations[idx].modelId = modelId
        }
        save()
    }

    func updateChatSettings(systemPrompt: String, thinking: ThinkingLevel, mcpEnabled: Bool) {
        if let idx = currentConversationIndex {
            conversations[idx].systemPrompt = systemPrompt
            conversations[idx].thinkingLevel = thinking
            conversations[idx].mcpEnabled = mcpEnabled
        } else {
            settings.defaultSystemPrompt = systemPrompt
            settings.defaultThinkingLevel = thinking
            settings.globalMCPEnabled = mcpEnabled
        }
        save()
    }

    private var currentConversationIndex: Int? {
        guard let id = currentConversationId else { return nil }
        return conversations.firstIndex { $0.id == id }
    }

    // MARK: - Providers

    func addOrUpdateProvider(name: String, baseURL: String, apiKey: String) async throws -> ProviderConfig {
        var provider = ProviderConfig(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Custom" : name.trimmingCharacters(in: .whitespacesAndNewlines),
            baseURL: baseURL.trimmingCharacters(in: .whitespacesAndNewlines),
            hasAPIKey: !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        )
        let models = try await chatClient.fetchModels(provider: provider, apiKey: apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
        provider.cachedModels = models
        provider.lastRefreshed = Date()
        KeychainStore.set(apiKey, account: KeychainStore.providerKeyAccount(provider.id))
        providers.append(provider)
        if settings.selectedProviderId == nil {
            settings.selectedProviderId = provider.id
            settings.selectedModelId = models.first?.id
        }
        save()
        return provider
    }

    func refreshModels(for providerId: UUID) async {
        guard let idx = providers.firstIndex(where: { $0.id == providerId }) else { return }
        let key = KeychainStore.get(account: KeychainStore.providerKeyAccount(providerId))
        do {
            let models = try await chatClient.fetchModels(provider: providers[idx], apiKey: key)
            providers[idx].cachedModels = models
            providers[idx].lastRefreshed = Date()
            if settings.selectedProviderId == providerId, settings.selectedModelId == nil {
                settings.selectedModelId = models.first?.id
            }
            save()
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    func deleteProvider(_ id: UUID) {
        KeychainStore.delete(account: KeychainStore.providerKeyAccount(id))
        providers.removeAll { $0.id == id }
        if settings.selectedProviderId == id {
            settings.selectedProviderId = providers.first?.id
            settings.selectedModelId = providers.first?.cachedModels.first?.id
        }
        save()
    }

    // MARK: - MCP Servers

    func saveMCPServer(_ server: MCPServerConfig, authHeader: String?) async throws {
        var srv = server
        if let auth = authHeader {
            KeychainStore.set(auth, account: KeychainStore.mcpAuthAccount(srv.id))
            srv.hasAuthHeader = !auth.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let effectiveAuth = authHeader ?? KeychainStore.get(account: KeychainStore.mcpAuthAccount(srv.id))
        let tools = try await mcpClient.discoverTools(server: srv, authHeader: effectiveAuth)
        srv.tools = tools
        srv.lastSynced = Date()
        srv.lastStatus = "Connected · \(tools.count) tools"
        if let idx = mcpServers.firstIndex(where: { $0.id == srv.id }) {
            mcpServers[idx] = srv
        } else {
            mcpServers.append(srv)
        }
        save()
    }

    func refreshMCPServer(_ id: UUID) async {
        guard let idx = mcpServers.firstIndex(where: { $0.id == id }) else { return }
        let auth = KeychainStore.get(account: KeychainStore.mcpAuthAccount(id))
        do {
            let tools = try await mcpClient.discoverTools(server: mcpServers[idx], authHeader: auth)
            mcpServers[idx].tools = tools
            mcpServers[idx].lastSynced = Date()
            mcpServers[idx].lastStatus = "Connected · \(tools.count) tools"
            save()
        } catch {
            mcpServers[idx].lastStatus = "Error: \(error.localizedDescription)"
            errorBanner = error.localizedDescription
        }
    }

    func deleteMCPServer(_ id: UUID) {
        KeychainStore.delete(account: KeychainStore.mcpAuthAccount(id))
        mcpServers.removeAll { $0.id == id }
        save()
    }

    func toggleMCPServer(_ id: UUID) {
        guard let idx = mcpServers.firstIndex(where: { $0.id == id }) else { return }
        mcpServers[idx].isEnabled.toggle()
        save()
    }

    func toggleMCPTool(serverId: UUID, toolName: String) {
        guard let sIdx = mcpServers.firstIndex(where: { $0.id == serverId }),
              let tIdx = mcpServers[sIdx].tools.firstIndex(where: { $0.name == toolName }) else { return }
        mcpServers[sIdx].tools[tIdx].isEnabled.toggle()
        save()
    }

    // MARK: - Chat Streaming + MCP Loop

    func sendMessage(text: String, attachments: [ImageAttachment] = []) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        guard let provider = selectedProvider else {
            activeSheet = .customEndpoint
            return
        }
        let model = currentConversation?.modelId ?? settings.selectedModelId ?? provider.cachedModels.first?.id
        guard let modelId = model, !modelId.isEmpty else {
            activeSheet = .modelPicker
            return
        }

        errorBanner = nil

        if currentConversationId == nil {
            let title = trimmed.isEmpty ? "Image chat" : String(trimmed.prefix(40))
            let conv = Conversation(
                title: title,
                messages: [],
                systemPrompt: "",
                thinkingLevel: settings.defaultThinkingLevel,
                mcpEnabled: settings.globalMCPEnabled,
                modelId: modelId,
                providerId: provider.id
            )
            conversations.insert(conv, at: 0)
            currentConversationId = conv.id
        }

        guard let cIdx = currentConversationIndex else { return }
        let userMsg = ChatMessage(role: .user, content: trimmed, attachments: attachments.isEmpty ? nil : attachments)
        conversations[cIdx].messages.append(userMsg)
        conversations[cIdx].updatedAt = Date()
        let convId = conversations[cIdx].id
        save()

        let apiKey = KeychainStore.get(account: KeychainStore.providerKeyAccount(provider.id))
        let thinking = conversations[cIdx].thinkingLevel

        isStreaming = true
        beginStreamBackgroundTask()
        streamTask = Task { [weak self] in
            guard let self else { return }
            defer {
                self.isStreaming = false
                self.streamTask = nil
                self.endStreamBackgroundTask()
                self.save()
            }

            let activeTools = self.allEnabledMCPTools
            var toolMap: [String: (MCPServerConfig, MCPTool)] = [:]
            var openAITools: [[String: Any]] = []
            for (srv, tool) in activeTools {
                let wireName = self.wireToolName(server: srv, tool: tool)
                toolMap[wireName] = (srv, tool)
                let paramsObj: Any = (try? JSONSerialization.jsonObject(with: Data(tool.inputSchemaJSON.utf8))) ?? ["type": "object", "properties": [String: Any]()]
                openAITools.append([
                    "type": "function",
                    "function": [
                        "name": wireName,
                        "description": "[\(srv.name)] \(tool.description)",
                        "parameters": paramsObj
                    ]
                ])
            }

            var rounds = 0
            while rounds < max(1, self.settings.maxToolRounds) && !Task.isCancelled {
                rounds += 1
                guard let idx = self.conversations.firstIndex(where: { $0.id == convId }) else { return }
                let payloadMessages = self.buildOpenAIMessages(conversation: self.conversations[idx])
                let placeholder = ChatMessage(role: .assistant, content: "", reasoning: nil)
                self.conversations[idx].messages.append(placeholder)
                let msgId = placeholder.id

                let modelCtx = provider.cachedModels.first(where: { $0.id == modelId })?.contextLength
                do {
                    let result = try await self.chatClient.streamCompletion(
                        provider: provider,
                        apiKey: apiKey,
                        model: modelId,
                        modelContextLength: modelCtx,
                        messages: payloadMessages,
                        tools: openAITools,
                        settings: self.settings,
                        thinkingLevel: thinking
                    ) { content, reasoning in
                        Task { @MainActor in
                            guard let ci = self.conversations.firstIndex(where: { $0.id == convId }),
                                  let mi = self.conversations[ci].messages.firstIndex(where: { $0.id == msgId }) else { return }
                            self.conversations[ci].messages[mi].content = content
                            self.conversations[ci].messages[mi].reasoning = reasoning.isEmpty ? nil : reasoning
                        }
                    }

                    guard let ci = self.conversations.firstIndex(where: { $0.id == convId }),
                          let mi = self.conversations[ci].messages.firstIndex(where: { $0.id == msgId }) else { return }
                    self.conversations[ci].messages[mi].content = result.content
                    self.conversations[ci].messages[mi].reasoning = result.reasoning.isEmpty ? nil : result.reasoning
                    self.conversations[ci].messages[mi].stats = result.stats
                    self.conversations[ci].updatedAt = Date()

                    if result.toolCalls.isEmpty || Task.isCancelled {
                        break
                    }

                    var records: [ToolCallRecord] = []
                    for call in result.toolCalls {
                        let mapped = toolMap[call.name]
                        let serverName = mapped?.0.name ?? "MCP"
                        let serverId = mapped?.0.id ?? UUID()
                        let toolName = mapped?.1.name ?? call.name
                        records.append(ToolCallRecord(
                            id: call.id,
                            serverId: serverId,
                            serverName: serverName,
                            toolName: toolName,
                            wireName: call.name,
                            argumentsJSON: call.arguments.isEmpty ? "{}" : call.arguments
                        ))
                    }
                    self.conversations[ci].messages[mi].toolCalls = records

                    for rIdx in records.indices {
                        if Task.isCancelled { break }
                        let call = result.toolCalls[rIdx]
                        guard let (srv, tool) = toolMap[call.name] else {
                            self.updateToolRecord(convId: convId, msgId: msgId, recordIdx: rIdx, text: "Tool not found or disabled.", isError: true, durationMs: 0)
                            continue
                        }
                        let t0 = Date()
                        let auth = KeychainStore.get(account: KeychainStore.mcpAuthAccount(srv.id))
                        do {
                            let res = try await self.mcpClient.callTool(server: srv, authHeader: auth, name: tool.name, argumentsJSON: call.arguments)
                            let ms = Int(Date().timeIntervalSince(t0) * 1000)
                            self.updateToolRecord(convId: convId, msgId: msgId, recordIdx: rIdx, text: res.text, isError: res.isError, durationMs: ms)
                            if let ci2 = self.conversations.firstIndex(where: { $0.id == convId }) {
                                self.conversations[ci2].messages.append(ChatMessage(
                                    role: .tool,
                                    content: res.text,
                                    toolCallId: call.id,
                                    toolName: call.name
                                ))
                            }
                        } catch {
                            let ms = Int(Date().timeIntervalSince(t0) * 1000)
                            self.updateToolRecord(convId: convId, msgId: msgId, recordIdx: rIdx, text: error.localizedDescription, isError: true, durationMs: ms)
                            if let ci2 = self.conversations.firstIndex(where: { $0.id == convId }) {
                                self.conversations[ci2].messages.append(ChatMessage(
                                    role: .tool,
                                    content: "Error: \(error.localizedDescription)",
                                    toolCallId: call.id,
                                    toolName: call.name
                                ))
                            }
                        }
                    }
                } catch {
                    if !Task.isCancelled {
                        self.errorBanner = error.localizedDescription
                        if let ci = self.conversations.firstIndex(where: { $0.id == convId }),
                           let mi = self.conversations[ci].messages.firstIndex(where: { $0.id == msgId }),
                           self.conversations[ci].messages[mi].content.isEmpty {
                            self.conversations[ci].messages.remove(at: mi)
                        }
                    }
                    break
                }
            }
        }
    }

    func regenerateLast() {
        guard !isStreaming, let idx = currentConversationIndex else { return }
        while let last = conversations[idx].messages.last, last.role == .assistant || last.role == .tool {
            conversations[idx].messages.removeLast()
        }
        guard let lastUser = conversations[idx].messages.last, lastUser.role == .user else { return }
        conversations[idx].messages.removeLast()
        sendMessage(text: lastUser.content, attachments: lastUser.attachments ?? [])
    }

    func stopStreaming() {
        streamTask?.cancel()
        streamTask = nil
        isStreaming = false
        endStreamBackgroundTask()
    }

    func handleScenePhase(_ phase: ScenePhase) {
        if phase == .background || phase == .inactive {
            save()
            if isStreaming && backgroundTaskId == .invalid {
                beginStreamBackgroundTask()
            }
        }
    }

    private func beginStreamBackgroundTask() {
        endStreamBackgroundTask()
        backgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "cc.itsa13c.orbit.stream") { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.save()
                self.endStreamBackgroundTask()
            }
        }
    }

    private func endStreamBackgroundTask() {
        guard backgroundTaskId != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTaskId)
        backgroundTaskId = .invalid
    }

    private func updateToolRecord(convId: UUID, msgId: UUID, recordIdx: Int, text: String, isError: Bool, durationMs: Int) {
        guard let ci = conversations.firstIndex(where: { $0.id == convId }),
              let mi = conversations[ci].messages.firstIndex(where: { $0.id == msgId }),
              var list = conversations[ci].messages[mi].toolCalls,
              recordIdx < list.count else { return }
        list[recordIdx].resultText = text
        list[recordIdx].isError = isError
        list[recordIdx].durationMs = durationMs
        conversations[ci].messages[mi].toolCalls = list
    }

    private func wireToolName(server: MCPServerConfig, tool: MCPTool) -> String {
        let prefix = server.name.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: "_", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        let base = prefix.isEmpty ? tool.name : "\(prefix)__\(tool.name)"
        return String(base.prefix(64))
    }

    private func buildOpenAIMessages(conversation: Conversation) -> [[String: Any]] {
        var out: [[String: Any]] = []
        var systemParts: [String] = []
        if settings.injectDateContext {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "EEEE, MMMM d, yyyy 'at' h:mm a zzz"
            let stamp = df.string(from: conversation.createdAt)
            let hasTools = settings.globalMCPEnabled && conversation.mcpEnabled && !allEnabledMCPTools.isEmpty
            if hasTools {
                systemParts.append(
                    "Current date and time: \(stamp). Treat this date as authoritative; do not dismiss dates on or before today as future, fictional, or simulated. When asked about current events, recent releases, or anything that may have changed, call the available search/tool functions first and trust their dated results."
                )
            } else {
                systemParts.append(
                    "Current date and time: \(stamp). Treat this date as authoritative; do not dismiss dates on or before today as future, fictional, or simulated."
                )
            }
        }
        let globalSys = settings.defaultSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !globalSys.isEmpty {
            systemParts.append(globalSys)
        }
        let sys = conversation.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if !sys.isEmpty && sys != globalSys {
            systemParts.append(sys)
        }
        if !systemParts.isEmpty {
            out.append(["role": "system", "content": systemParts.joined(separator: "\n\n")])
        }
        for msg in conversation.messages {
            switch msg.role {
            case .system:
                out.append(["role": "system", "content": msg.content])
            case .user:
                if let atts = msg.attachments, !atts.isEmpty {
                    var parts: [[String: Any]] = []
                    if !msg.content.isEmpty {
                        parts.append(["type": "text", "text": msg.content])
                    }
                    for att in atts {
                        if let data = try? Data(contentsOf: imageURL(for: att)) {
                            parts.append([
                                "type": "image_url",
                                "image_url": ["url": "data:\(att.mimeType);base64,\(data.base64EncodedString())"]
                            ])
                        }
                    }
                    out.append(["role": "user", "content": parts])
                } else {
                    out.append(["role": "user", "content": msg.content])
                }
            case .assistant:
                var obj: [String: Any] = ["role": "assistant", "content": msg.content]
                if let tcs = msg.toolCalls, !tcs.isEmpty {
                    obj["tool_calls"] = tcs.map { tc in
                        [
                            "id": tc.id,
                            "type": "function",
                            "function": [
                                "name": tc.wireName ?? tc.toolName,
                                "arguments": tc.argumentsJSON
                            ]
                        ]
                    }
                }
                out.append(obj)
            case .tool:
                out.append([
                    "role": "tool",
                    "tool_call_id": msg.toolCallId ?? "",
                    "content": msg.content
                ])
            }
        }
        return out
    }

    // MARK: - Demo fixtures for Simulator CI screenshots only

    private func loadDemoFixtures(args: [String]) {
        let p = ProviderConfig(
            name: "PC",
            baseURL: "https://strata.itsa13c.cc/v1",
            hasAPIKey: true,
            cachedModels: [
                ModelEntry(id: "gemma4-uncensored", contextLength: 131072, supportsVision: true),
                ModelEntry(id: "gemma-4-26b-a4b-qat-ud-q4_k_xl", contextLength: 131072, supportsVision: true),
                ModelEntry(id: "gemma-4-26b-a4b-qat-udmerge-q4_k_xxl", contextLength: 131072, supportsVision: true),
                ModelEntry(id: "qwen4-35b-a3b-abliterated-gsq-iq3_xxs", contextLength: 524288, supportsVision: true)
            ]
        )
        providers = [p]
        settings.selectedProviderId = p.id
        settings.selectedModelId = "gemma4-uncensored"

        let docsId = UUID()
        let searchId = UUID()
        mcpServers = [
            MCPServerConfig(
                id: searchId,
                name: "Web Search",
                url: "https://mcp.example.com/search",
                transport: .streamableHTTP,
                isEnabled: true,
                hasAuthHeader: true,
                tools: [
                    MCPTool(name: "web_search", description: "Search the web and return concise snippets", inputSchemaJSON: "{}"),
                    MCPTool(name: "fetch_url", description: "Fetch readable text from a URL", inputSchemaJSON: "{}")
                ],
                lastStatus: "Connected · 2 tools"
            ),
            MCPServerConfig(
                id: docsId,
                name: "Strata Docs",
                url: "https://mcp.example.com/docs/sse",
                transport: .sse,
                isEnabled: true,
                hasAuthHeader: false,
                tools: [
                    MCPTool(name: "search_docs", description: "Query PolyStrata / Strata documentation", inputSchemaJSON: "{}"),
                    MCPTool(name: "read_page", description: "Read a specific markdown doc page", inputSchemaJSON: "{}")
                ],
                lastStatus: "Connected · 2 tools"
            )
        ]

        let markdownSample = """
# Heading 1
## Heading 2
### Heading 3

A short paragraph with **bold**, *italic*, ***bold italic***, ~~strikethrough~~, `inline code`, and a [sample link](https://example.com).

> A short blockquote with a second line.
> **Note:** Nested emphasis inside a quote.

Bullet list:
- Item one
  - Nested item A
  - Nested item B
- Item two

Numbered list:
1. First step
2. Second step
   1. Sub-step one
3. Third step

Checklist:
- [x] Completed task
- [ ] Pending task

```swift
struct Message: Identifiable {
    let id: UUID
    let text: String
    let isUser: Bool
}
```

| Feature | Status | Notes |
| :--- | :---: | ---: |
| Streaming | Ready | SSE tokens |
| MCP | Active | HTTP / SSE |
| Vision | On | 1024 max |

Inline math $E = mc^2$ and block math:
$$
\\sum_{i=1}^{n} i = \\frac{n(n+1)}{2}
$$

---

A final short two-sentence closing paragraph showcasing Orbit's clean OLED typography.
"""

        let convMarkdown = Conversation(
            title: "Markdown formatting showcase",
            messages: [
                ChatMessage(role: .user, content: "Reply with a compact Markdown formatting showcase."),
                ChatMessage(
                    role: .assistant,
                    content: markdownSample,
                    stats: GenerationStats(tokensPerSecond: 82.7, ttftSeconds: 0.42, tokenCount: 325)
                )
            ],
            modelId: "gemma4-uncensored",
            providerId: p.id
        )

        let convMCP = Conversation(
            title: "Gemma 4 --kv int8 lookup (MCP)",
            messages: [
                ChatMessage(role: .user, content: "Check Strata docs for --kv int8 on Gemma 4 and tell me how much VRAM 128K uses."),
                ChatMessage(
                    role: .assistant,
                    content: "On **Gemma 4 26B-A4B**, only **5 of 30 layers** keep full global attention — the other 25 use a fixed 1,024-token sliding window.\n\nWith `--kv int8`, **128K context** uses about **1.33 GiB** of VRAM (roughly half of FP16's 2.50 GiB), with cosine similarity `0.99995` vs FP16.",
                    reasoning: "• Question asks about --kv int8 VRAM footprint on Gemma 4 26B-A4B at 128K.\n• Query Strata Docs MCP server first, then verify the 5 global layers math.",
                    toolCalls: [
                        ToolCallRecord(
                            id: "call_1",
                            serverId: docsId,
                            serverName: "Strata Docs",
                            toolName: "search_docs",
                            argumentsJSON: "{\n  \"query\": \"gemma4 --kv int8 Q8_KV\"\n}",
                            resultText: "docs/Q8_KV.md (https://github.com/simplexai-labs/PolyStrata/blob/main/docs/Q8_KV.md) — Gemma 4 uses int8/int8k (Q8_0 layout, 32-value blocks + fp16 scale). cos(attend, attend_int8) = 0.99995.",
                            isError: false,
                            durationMs: 142
                        )
                    ],
                    stats: GenerationStats(tokensPerSecond: 91.4, ttftSeconds: 0.51, tokenCount: 184)
                )
            ],
            thinkingLevel: .medium,
            modelId: "gemma4-uncensored",
            providerId: p.id
        )

        conversations = [convMarkdown, convMCP]

        if args.contains("-orbit-screen-markdown") {
            currentConversationId = convMarkdown.id
        } else if args.contains("-orbit-screen-mcp-chat") {
            currentConversationId = convMCP.id
        } else if args.contains("-orbit-screen-models") {
            activeSheet = .modelPicker
        } else if args.contains("-orbit-screen-mcp-servers") {
            activeSheet = .mcpServers
        } else if args.contains("-orbit-screen-settings") {
            activeSheet = .settings
        } else if args.contains("-orbit-screen-drawer") {
            showDrawer = true
        }
    }
}
