import Foundation
import SwiftUI
import UIKit

enum ActiveSheet: Identifiable, Equatable {
    case modelPicker
    case chatSettings
    case mcpServers
    case memories
    case settings
    case editMessage(ChatMessage)

    var id: String {
        switch self {
        case .modelPicker: return "modelPicker"
        case .chatSettings: return "chatSettings"
        case .mcpServers: return "mcpServers"
        case .memories: return "memories"
        case .settings: return "settings"
        case .editMessage(let msg): return "editMessage:\(msg.id)"
        }
    }
}

enum RootMode: Equatable {
    case chat
    case code
}

struct PendingPairLink: Equatable {
    var baseURL: String
    var code: String
}

@MainActor
final class AppStore: ObservableObject {
    // Auth & Hub connection
    @Published var isCheckingAuth = false
    @Published var isAuthenticated = false
    @Published var hubURL: String = ""
    @Published var hubToken: String?
    @Published var deviceId: String?
    @Published var currentUser: AuthUser?
    @Published var pendingPairLink: PendingPairLink?

    // Hub data
    @Published var conversations: [ConversationSummary] = []
    @Published var currentConversation: ConversationDetail?
    @Published var models: [HubModel] = []
    @Published var mcpServers: [MCPServerConfig] = []
    @Published var memories: [MemoryItem] = []
    @Published var memoryTotal: Int = 0
    @Published var globalSystemPrompt: String = ""
    @Published var hubDefaultProviderId: String?
    @Published var hubDefaultModelId: String?

    // Local preferences
    @Published var prefs: LocalPreferences = LocalPreferences()

    // UI state
    @Published var rootMode: RootMode = .chat
    @Published var isStreaming = false
    @Published var isLoadingConversation = false
    @Published var isSending = false
    @Published var pendingQuotes: [String] = []
    @Published var errorBanner: String?
    @Published var infoBanner: String?
    @Published var searchError: String? = nil
    @Published var showDrawer = false
    @Published var showSearch = false
    @Published var activeSheet: ActiveSheet?

    // Orbit Code (remote runner relay)
    let code = CodeStore()

    // Legacy v0.1.8 migration
    @Published var legacyStateURL: URL?
    @Published var legacyChatCount: Int = 0
    @Published var isMigratingLegacy = false
    @Published var dismissMigrationBanner = false

    let isDemoMode: Bool

    private let hub = HubClient()
    private let streamClient = HubStreamClient()
    private var streamTask: Task<Void, Never>?
    private var streamingConversationId: String?
    private var flushTask: Task<Void, Never>?
    private var selectionToken = UUID()
    private var loadConversationTask: Task<Void, Never>?

    // Pending delta batching for smooth 30fps updates
    private var pendingContentDelta = ""
    private var pendingReasoningDelta = ""
    private var pendingBlockDeltas: [(type: String, delta: String)] = []
    private var pendingTargetMessageId: String?

    private var prefsURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = base.appendingPathComponent("Orbit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("prefs.json")
    }

    init() {
        let args = ProcessInfo.processInfo.arguments
        self.isDemoMode = args.contains("-orbit-demo-mode")

        hub.onUnauthorized = { [weak self] in
            Task { @MainActor in
                guard let self, !self.isDemoMode, self.isAuthenticated else { return }
                self.performLocalSignOut(message: "Your Hub session expired. Please pair or sign in again.")
            }
        }

        code.onUnauthorized = { [weak self] in
            Task { @MainActor in
                guard let self, !self.isDemoMode, self.isAuthenticated else { return }
                self.performLocalSignOut(message: "Your Hub session expired. Please pair or sign in again.")
            }
        }

        if isDemoMode {
            loadDemoFixtures(args: args)
        } else {
            loadLocalPrefs()
            detectLegacyStateFile()
            restoreSessionAndBootstrap()
        }
    }

    // MARK: - Derived Properties

    var currentConversationId: String? {
        currentConversation?.id
    }

    var visibleModels: [HubModel] {
        models.filter { !$0.isHidden }
    }

    var pinnedModels: [HubModel] {
        visibleModels.filter { $0.isPinned }
    }

    var nonPinnedModels: [HubModel] {
        visibleModels.filter { !$0.isPinned }
    }

    var selectedModel: HubModel? {
        let activeProvider = currentConversation?.providerId ?? prefs.selectedProviderId ?? hubDefaultProviderId
        let activeModelId = currentConversation?.modelId ?? prefs.selectedModelId ?? hubDefaultModelId

        if let mid = activeModelId {
            if let pid = activeProvider,
               let exact = visibleModels.first(where: { $0.id == mid && $0.providerId == pid }) {
                return exact
            }
            if let byId = visibleModels.first(where: { $0.id == mid }) {
                return byId
            }
        }
        return pinnedModels.first ?? visibleModels.first
    }

    var selectedModelDisplayName: String {
        if let m = selectedModel {
            return m.resolvedDisplayName
        }
        if let id = currentConversation?.modelId ?? prefs.selectedModelId ?? hubDefaultModelId {
            return id
        }
        return "Select model"
    }

    var selectedModelAllowsImages: Bool {
        selectedModel?.allowsImages ?? false
    }

    var activeMCPServerCount: Int {
        mcpServers.filter { $0.enabled }.count
    }

    var hasLegacyState: Bool {
        legacyStateURL != nil
    }

    // MARK: - Local Prefs

    private func loadLocalPrefs() {
        guard let data = try? Data(contentsOf: prefsURL),
              let saved = try? JSONDecoder().decode(LocalPreferences.self, from: data) else {
            return
        }
        prefs = saved
    }

    func saveLocalPrefs() {
        guard !isDemoMode else { return }
        if let data = try? JSONEncoder().encode(prefs) {
            try? data.write(to: prefsURL, options: [.atomic])
        }
    }

    // MARK: - Auth & Bootstrap

    private func restoreSessionAndBootstrap() {
        let storedURL = KeychainStore.get(account: KeychainStore.hubURLAccount) ?? ""
        let storedToken = KeychainStore.get(account: KeychainStore.hubTokenAccount)
        let storedDeviceId = KeychainStore.get(account: KeychainStore.hubDeviceIdAccount)
        let storedUsername = KeychainStore.get(account: KeychainStore.hubUsernameAccount)

        guard !storedURL.isEmpty, let token = storedToken, !token.isEmpty else {
            isAuthenticated = false
            return
        }

        hubURL = HubClient.normalizeBaseURL(storedURL)
        hubToken = token
        deviceId = storedDeviceId
        if let u = storedUsername, !u.isEmpty {
            currentUser = AuthUser(id: "", username: u, via: "bearer")
        }
        hub.baseURL = hubURL
        hub.token = token
        isCheckingAuth = true

        Task {
            do {
                let me = try await hub.fetchMe()
                guard me.authenticated else {
                    performLocalSignOut(message: "Session expired. Please sign in again.")
                    isCheckingAuth = false
                    return
                }
                if let u = me.user {
                    currentUser = u
                    KeychainStore.set(u.username, account: KeychainStore.hubUsernameAccount)
                }
                if let did = me.deviceId, !did.isEmpty {
                    deviceId = did
                    KeychainStore.set(did, account: KeychainStore.hubDeviceIdAccount)
                }
                isAuthenticated = true
                isCheckingAuth = false
                code.configure(baseURL: hubURL, token: hubToken, isDemoMode: false)
                await refreshAllHubData()
            } catch HubError.unauthorized {
                performLocalSignOut(message: "Session expired. Please sign in again.")
                isCheckingAuth = false
            } catch {
                // Network temporarily unreachable; keep token & show app with error banner
                isAuthenticated = true
                isCheckingAuth = false
                errorBanner = "Could not reach Hub: \(error.localizedDescription)"
            }
        }
    }

    func probeHub(url: String) async throws -> HealthResponse {
        let normalized = HubClient.normalizeBaseURL(url)
        return try await hub.probeHealth(baseURL: normalized)
    }

    func pairWithCode(baseURL: String, code: String) async throws {
        let normalized = HubClient.normalizeBaseURL(baseURL)
        let res = try await hub.claimPairingCode(
            baseURL: normalized,
            code: code,
            deviceName: UIDevice.current.name
        )
        await finishAuth(baseURL: normalized, token: res.token, deviceId: res.deviceId, user: nil)
    }

    func loginWithPassword(baseURL: String, username: String, password: String) async throws {
        let normalized = HubClient.normalizeBaseURL(baseURL)
        let res = try await hub.login(
            baseURL: normalized,
            username: username,
            password: password,
            deviceName: UIDevice.current.name
        )
        guard let token = res.token, !token.isEmpty else {
            throw HubError.invalidResponse("Hub did not return a device token.")
        }
        await finishAuth(baseURL: normalized, token: token, deviceId: res.deviceId, user: res.user)
    }

    private func finishAuth(baseURL: String, token: String, deviceId: String?, user: AuthUser?) async {
        hubURL = baseURL
        hubToken = token
        self.deviceId = deviceId
        currentUser = user
        hub.baseURL = baseURL
        hub.token = token

        KeychainStore.set(baseURL, account: KeychainStore.hubURLAccount)
        KeychainStore.set(token, account: KeychainStore.hubTokenAccount)
        if let deviceId {
            KeychainStore.set(deviceId, account: KeychainStore.hubDeviceIdAccount)
        }
        if let user {
            KeychainStore.set(user.username, account: KeychainStore.hubUsernameAccount)
        }

        // Confirm /api/auth/me to pick up username & deviceId if missing
        if let me = try? await hub.fetchMe() {
            if let u = me.user {
                currentUser = u
                KeychainStore.set(u.username, account: KeychainStore.hubUsernameAccount)
            }
            if let did = me.deviceId, !did.isEmpty {
                self.deviceId = did
                KeychainStore.set(did, account: KeychainStore.hubDeviceIdAccount)
            }
        }

        errorBanner = nil
        pendingPairLink = nil
        isAuthenticated = true
        code.configure(baseURL: baseURL, token: token, isDemoMode: false)
        detectLegacyStateFile()
        await refreshAllHubData()
    }

    func handleIncomingURL(_ url: URL) {
        guard let parsed = HubClient.parsePairURL(url) else { return }
        if !isAuthenticated {
            pendingPairLink = PendingPairLink(baseURL: parsed.baseURL, code: parsed.code)
        } else {
            infoBanner = "Already connected to a Hub. Sign out in Settings to pair a different device."
        }
    }

    func signOut() async {
        disconnectStreamLocally()
        let currentDeviceId = deviceId
        let hasToken = !(hubToken ?? "").isEmpty

        if hasToken, let currentDeviceId, !currentDeviceId.isEmpty {
            try? await hub.revokeDevice(id: currentDeviceId)
        }
        performLocalSignOut(message: nil)
    }

    private func performLocalSignOut(message: String?) {
        selectionToken = UUID()
        loadConversationTask?.cancel()
        loadConversationTask = nil
        isLoadingConversation = false
        disconnectStreamLocally()
        KeychainStore.clearHubCredentials()
        AuthenticatedImageLoader.shared.clearCache()
        hubURL = ""
        hubToken = nil
        deviceId = nil
        currentUser = nil
        hub.baseURL = ""
        hub.token = nil
        conversations = []
        currentConversation = nil
        models = []
        mcpServers = []
        memories = []
        memoryTotal = 0
        globalSystemPrompt = ""
        isAuthenticated = false
        rootMode = .chat
        isStreaming = false
        showDrawer = false
        showSearch = false
        activeSheet = nil
        searchError = nil
        errorBanner = message
        code.reset()
    }

    // MARK: - Hub Data Sync

    func refreshAllHubData() async {
        guard isAuthenticated, !isDemoMode else { return }
        async let c: Void = refreshConversations()
        async let m: Void = refreshModels()
        async let s: Void = refreshSettings()
        async let p: Void = refreshMCPServers()
        async let mem: Void = refreshMemories()
        async let r: Void = code.refreshRunners(silent: true)
        _ = await (c, m, s, p, mem, r)
    }

    func refreshConversations() async {
        guard isAuthenticated, !isDemoMode else { return }
        do {
            conversations = try await hub.fetchConversations()
            sortConversations()
        } catch HubError.unauthorized {
            // handled by hub.onUnauthorized
        } catch {
            // keep existing list
        }
    }

    private func sortConversations() {
        conversations.sort { a, b in
            if a.isPinned != b.isPinned {
                return a.isPinned && !b.isPinned
            }
            return (a.updatedAt ?? 0) > (b.updatedAt ?? 0)
        }
    }

    func refreshModels() async {
        guard isAuthenticated, !isDemoMode else { return }
        do {
            let res = try await hub.fetchModels()
            models = res.models
        } catch HubError.unauthorized {
            // handled
        } catch {
            errorBanner = error.localizedDescription
        }
    }

    func refreshSettings() async {
        guard isAuthenticated, !isDemoMode else { return }
        do {
            let s = try await hub.fetchSettings()
            globalSystemPrompt = s.globalSystemPrompt ?? ""
            hubDefaultProviderId = s.defaultProviderId
            hubDefaultModelId = s.defaultModelId
            if let effort = s.defaultReasoningEffort {
                prefs.defaultThinkingLevel = ThinkingLevel.from(reasoningEffort: effort)
                saveLocalPrefs()
            }
        } catch {
            // ignore non-fatal
        }
    }

    func updateGlobalSystemPrompt(_ prompt: String) async {
        let previous = globalSystemPrompt
        globalSystemPrompt = prompt
        guard isAuthenticated, !isDemoMode else { return }
        do {
            try await hub.updateSettings(globalSystemPrompt: prompt)
        } catch {
            globalSystemPrompt = previous
            errorBanner = error.localizedDescription
        }
    }

    func updateDefaultReasoningEffort(_ level: ThinkingLevel) async {
        let previous = prefs.defaultThinkingLevel
        prefs.defaultThinkingLevel = level
        saveLocalPrefs()
        guard isAuthenticated, !isDemoMode else { return }
        do {
            try await hub.updateSettings(defaultReasoningEffort: level.rawValue)
        } catch {
            prefs.defaultThinkingLevel = previous
            saveLocalPrefs()
            errorBanner = error.localizedDescription
        }
    }

    func refreshMCPServers() async {
        guard isAuthenticated, !isDemoMode else { return }
        do {
            mcpServers = try await hub.fetchMCPServers()
        } catch {
            // ignore non-fatal
        }
    }

    // MARK: - Conversations

    func addPendingQuote(_ snippet: String) {
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !pendingQuotes.contains(trimmed) {
            pendingQuotes.append(trimmed)
        }
    }

    func removePendingQuote(at index: Int) {
        guard pendingQuotes.indices.contains(index) else { return }
        pendingQuotes.remove(at: index)
    }

    func startNewChat() {
        selectionToken = UUID()
        loadConversationTask?.cancel()
        loadConversationTask = nil
        isLoadingConversation = false
        disconnectStreamLocally()
        rootMode = .chat
        currentConversation = nil
        pendingQuotes.removeAll()
        errorBanner = nil
        isStreaming = false
    }

    func selectConversation(_ id: String) {
        let token = UUID()
        selectionToken = token
        loadConversationTask?.cancel()
        loadConversationTask = nil
        disconnectStreamLocally()
        rootMode = .chat
        pendingQuotes.removeAll()
        errorBanner = nil
        if isDemoMode {
            isLoadingConversation = false
            if let existing = demoConversations.first(where: { $0.id == id }) {
                currentConversation = existing
                isStreaming = existing.streaming
            }
            return
        }
        isLoadingConversation = true
        loadConversationTask = Task { [weak self] in
            guard let self else { return }
            do {
                let detail = try await self.hub.fetchConversation(id: id)
                guard !Task.isCancelled, self.selectionToken == token else { return }
                self.currentConversation = detail
                self.isLoadingConversation = false
                if detail.streaming {
                    self.isStreaming = true
                    self.subscribeToStream(conversationId: id)
                } else {
                    self.isStreaming = false
                }
            } catch is CancellationError {
                if self.selectionToken == token {
                    self.isLoadingConversation = false
                }
            } catch {
                guard !Task.isCancelled, self.selectionToken == token else { return }
                self.isLoadingConversation = false
                self.errorBanner = error.localizedDescription
            }
        }
    }

    func reloadCurrentConversation() async {
        let token = selectionToken
        guard let id = currentConversation?.id, isAuthenticated, !isDemoMode else { return }
        do {
            let detail = try await hub.fetchConversation(id: id)
            guard selectionToken == token, currentConversation?.id == id else { return }
            currentConversation = detail
            if detail.streaming {
                isStreaming = true
                if streamTask == nil || streamingConversationId != id {
                    subscribeToStream(conversationId: id)
                }
            } else {
                isStreaming = false
            }
        } catch {
            // non-fatal
        }
    }

    func deleteConversation(_ id: String) {
        if currentConversation?.id == id {
            selectionToken = UUID()
            loadConversationTask?.cancel()
            loadConversationTask = nil
            isLoadingConversation = false
            disconnectStreamLocally()
            currentConversation = nil
            isStreaming = false
        }
        conversations.removeAll { $0.id == id }
        guard !isDemoMode else { return }
        Task {
            do {
                try await hub.deleteConversation(id: id)
            } catch {
                errorBanner = error.localizedDescription
                await refreshConversations()
            }
        }
    }

    func renameConversation(_ id: String, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = conversations.firstIndex(where: { $0.id == id }) {
            conversations[idx].title = trimmed
        }
        if currentConversation?.id == id {
            currentConversation?.title = trimmed
        }
        guard !isDemoMode else { return }
        Task {
            do {
                try await hub.updateConversation(id: id, title: trimmed)
            } catch {
                errorBanner = error.localizedDescription
                await refreshConversations()
            }
        }
    }

    func togglePinConversation(_ id: String) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        let previous = conversations[idx]
        guard !previous.isArchived else { return }
        let nextPinned = !previous.isPinned
        conversations[idx].pinned = nextPinned
        sortConversations()
        if currentConversation?.id == id {
            currentConversation?.pinned = nextPinned
        }
        guard !isDemoMode else { return }
        Task {
            do {
                try await hub.updateConversation(id: id, pinned: nextPinned)
            } catch {
                if let rIdx = conversations.firstIndex(where: { $0.id == id }) {
                    conversations[rIdx].pinned = previous.pinned
                    sortConversations()
                }
                if currentConversation?.id == id {
                    currentConversation?.pinned = previous.isPinned
                }
                errorBanner = error.localizedDescription
            }
        }
    }

    func toggleArchiveConversation(_ id: String) {
        guard let idx = conversations.firstIndex(where: { $0.id == id }) else { return }
        let previous = conversations[idx]
        let nextArchived = !previous.isArchived
        let nextPinned = nextArchived ? false : previous.isPinned
        conversations[idx].archived = nextArchived
        conversations[idx].pinned = nextPinned
        sortConversations()
        if currentConversation?.id == id {
            currentConversation?.archived = nextArchived
            currentConversation?.pinned = nextPinned
        }
        guard !isDemoMode else { return }
        Task {
            do {
                if nextArchived {
                    try await hub.updateConversation(id: id, pinned: false, archived: true)
                } else {
                    try await hub.updateConversation(id: id, archived: false)
                }
            } catch {
                if let rIdx = conversations.firstIndex(where: { $0.id == id }) {
                    conversations[rIdx].archived = previous.archived
                    conversations[rIdx].pinned = previous.pinned
                    sortConversations()
                }
                if currentConversation?.id == id {
                    currentConversation?.archived = previous.isArchived
                    currentConversation?.pinned = previous.isPinned
                }
                errorBanner = error.localizedDescription
            }
        }
    }

    func selectModel(_ model: HubModel) {
        prefs.selectedProviderId = model.providerId
        prefs.selectedModelId = model.id
        saveLocalPrefs()

        if var conv = currentConversation {
            conv.providerId = model.providerId
            conv.modelId = model.id
            currentConversation = conv
            if let idx = conversations.firstIndex(where: { $0.id == conv.id }) {
                conversations[idx].providerId = model.providerId
                conversations[idx].modelId = model.id
            }
            guard !isDemoMode else { return }
            Task {
                try? await hub.updateConversation(id: conv.id, providerId: model.providerId, modelId: model.id)
            }
        }
    }

    func updateChatSettings(systemPrompt: String, thinking: ThinkingLevel, mcpEnabled: Bool) {
        if var conv = currentConversation {
            conv.systemPrompt = systemPrompt
            conv.reasoningEffort = thinking.reasoningEffortValue
            conv.mcpEnabled = mcpEnabled
            currentConversation = conv
            guard !isDemoMode else { return }
            Task {
                do {
                    try await hub.updateConversation(
                        id: conv.id,
                        systemPrompt: systemPrompt,
                        reasoningEffort: .some(thinking.reasoningEffortValue),
                        mcpEnabled: mcpEnabled
                    )
                } catch {
                    errorBanner = error.localizedDescription
                }
            }
        } else {
            prefs.defaultThinkingLevel = thinking
            prefs.defaultMCPEnabled = mcpEnabled
            saveLocalPrefs()
        }
    }

    // MARK: - Search

    func searchConversations(query: String) async -> [SearchResult] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchError = nil
            return []
        }
        if isDemoMode {
            searchError = nil
            let low = trimmed.lowercased()
            return conversations
                .filter { $0.title.lowercased().contains(low) }
                .map { SearchResult(conversationId: $0.id, title: $0.title, updatedAt: $0.updatedAt, snippet: "Matched in demo conversation") }
        }
        do {
            let results = try await hub.search(query: trimmed)
            searchError = nil
            return results
        } catch {
            searchError = error.localizedDescription
            return []
        }
    }

    // MARK: - MCP Servers (Hub-backed)

    func addMCPServer(name: String, url: String, transport: MCPTransport, authHeader: String?) async throws {
        try await hub.createMCPServer(name: name, url: url, transport: transport, authHeader: authHeader, enabled: true)
        await refreshMCPServers()
    }

    func toggleMCPServer(_ id: String) {
        guard let idx = mcpServers.firstIndex(where: { $0.id == id }) else { return }
        let next = !mcpServers[idx].enabled
        mcpServers[idx].enabled = next
        guard !isDemoMode else { return }
        Task {
            do {
                try await hub.updateMCPServer(id: id, enabled: next)
            } catch {
                mcpServers[idx].enabled = !next
                errorBanner = error.localizedDescription
            }
        }
    }

    func refreshMCPServer(_ id: String) async {
        guard !isDemoMode else { return }
        do {
            try await hub.refreshMCPServer(id: id)
            await refreshMCPServers()
        } catch {
            errorBanner = error.localizedDescription
            await refreshMCPServers()
        }
    }

    func deleteMCPServer(_ id: String) {
        mcpServers.removeAll { $0.id == id }
        guard !isDemoMode else { return }
        Task {
            do {
                try await hub.deleteMCPServer(id: id)
            } catch {
                errorBanner = error.localizedDescription
                await refreshMCPServers()
            }
        }
    }

    // MARK: - Persistent Memories (Hub-backed)

    func refreshMemories(query: String? = nil) async {
        guard isAuthenticated, !isDemoMode else { return }
        do {
            let res = try await hub.fetchMemories(query: query)
            memories = res.memories
            if let total = res.total {
                memoryTotal = total
            } else if (query ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                memoryTotal = res.memories.count
            }
        } catch {
            // ignore non-fatal during background refresh
        }
    }

    func addMemory(content: String, scope: String = "global", tags: [String] = [], pinned: Bool = false) async throws {
        guard !isDemoMode else { return }
        _ = try await hub.createMemory(content: content, scope: scope, tags: tags, pinned: pinned)
        await refreshMemories()
    }

    func updateMemory(id: String, content: String, scope: String, tags: [String], pinned: Bool) async throws {
        guard !isDemoMode else { return }
        _ = try await hub.updateMemory(id: id, content: content, scope: scope, tags: tags, pinned: pinned)
        await refreshMemories()
    }

    func togglePinMemory(_ id: String) {
        guard let idx = memories.firstIndex(where: { $0.id == id }) else { return }
        let previous = memories[idx].pinned
        memories[idx].pinned = !previous
        memories.sort { a, b in
            if a.pinned != b.pinned { return a.pinned && !b.pinned }
            return (a.updatedAt ?? 0) > (b.updatedAt ?? 0)
        }
        guard !isDemoMode else { return }
        Task {
            do {
                _ = try await hub.updateMemory(id: id, pinned: !previous)
            } catch {
                errorBanner = error.localizedDescription
                await refreshMemories()
            }
        }
    }

    func deleteMemory(_ id: String) {
        memories.removeAll { $0.id == id }
        memoryTotal = max(0, memoryTotal - 1)
        guard !isDemoMode else { return }
        Task {
            do {
                try await hub.deleteMemory(id: id)
            } catch {
                errorBanner = error.localizedDescription
                await refreshMemories()
            }
        }
    }

    // MARK: - Image Uploads

    func uploadImageData(_ data: Data) async throws -> ImageAttachment {
        guard let ui = UIImage(data: data),
              let jpeg = ui.jpegData(compressionQuality: 0.85) else {
            throw HubError.invalidResponse("Could not process image.")
        }
        if isDemoMode {
            return ImageAttachment(id: "demo_\(UUID().uuidString)", mimeType: "image/jpeg", filename: "photo.jpg")
        }
        let att = try await hub.uploadImage(data: jpeg, filename: "photo.jpg", mimeType: "image/jpeg")
        AuthenticatedImageLoader.shared.storeLocalImage(ui, data: jpeg, baseURL: hubURL, uploadId: att.id)
        return att
    }

    // MARK: - Sending, Editing, Regenerating, Stopping

    func sendMessage(text: String, attachments: [ImageAttachment] = []) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        guard !isDemoMode else { return }
        guard let model = selectedModel else {
            activeSheet = .modelPicker
            return
        }

        let initialToken = selectionToken
        errorBanner = nil
        isSending = true

        Task {
            defer { isSending = false }
            var convId: String? = currentConversation?.id
            do {
                let resolvedConvId: String
                if let existing = currentConversation {
                    resolvedConvId = existing.id
                } else {
                    let created = try await hub.createConversation(
                        title: nil,
                        providerId: model.providerId,
                        modelId: model.id,
                        systemPrompt: nil,
                        reasoningEffort: prefs.defaultThinkingLevel.reasoningEffortValue,
                        sendReasoningEffort: true,
                        mcpEnabled: prefs.defaultMCPEnabled
                    )
                    resolvedConvId = created.id
                    let detail = ConversationDetail(
                        id: created.id,
                        title: created.title,
                        providerId: created.providerId ?? model.providerId,
                        modelId: created.modelId ?? model.id,
                        systemPrompt: "",
                        reasoningEffort: created.reasoningEffort ?? prefs.defaultThinkingLevel.reasoningEffortValue,
                        temperature: nil,
                        mcpEnabled: created.mcpEnabled ?? prefs.defaultMCPEnabled,
                        streaming: false,
                        createdAt: created.createdAt,
                        updatedAt: created.updatedAt,
                        messages: []
                    )
                    conversations.insert(detail.asSummary, at: 0)
                    guard selectionToken == initialToken, currentConversation == nil else {
                        // User switched chats while conversation was being created; do not clobber active chat.
                        return
                    }
                    currentConversation = detail
                }
                convId = resolvedConvId

                // Optimistically append user message + assistant placeholder
                let tempUserId = "tmp_u_\(UUID().uuidString)"
                let tempAsstId = "tmp_a_\(UUID().uuidString)"
                let nowMs = Date().timeIntervalSince1970 * 1000
                if var conv = currentConversation, conv.id == resolvedConvId {
                    conv.messages.append(ChatMessage(
                        id: tempUserId,
                        role: .user,
                        content: trimmed,
                        attachments: attachments.isEmpty ? nil : attachments,
                        status: "done",
                        createdAt: nowMs
                    ))
                    conv.messages.append(ChatMessage(
                        id: tempAsstId,
                        role: .assistant,
                        content: "",
                        status: "streaming",
                        createdAt: nowMs
                    ))
                    conv.streaming = true
                    currentConversation = conv
                }

                let res = try await hub.sendMessage(
                    conversationId: resolvedConvId,
                    content: trimmed,
                    providerId: model.providerId,
                    modelId: model.id,
                    attachments: attachments.isEmpty ? nil : attachments
                )

                setConversationStreamingFlag(resolvedConvId, true)

                guard currentConversation?.id == resolvedConvId else { return }

                // Replace temporary IDs with server IDs
                if var conv = currentConversation, conv.id == resolvedConvId {
                    if let uid = res.userMessageId, !uid.isEmpty,
                       let idx = conv.messages.firstIndex(where: { $0.id == tempUserId }) {
                        conv.messages[idx].id = uid
                    }
                    if let aid = res.assistantMessageId, !aid.isEmpty,
                       let idx = conv.messages.firstIndex(where: { $0.id == tempAsstId }) {
                        conv.messages[idx].id = aid
                    }
                    currentConversation = conv
                }

                isStreaming = true
                subscribeToStream(conversationId: resolvedConvId)
            } catch HubError.conflict {
                if let convId, currentConversation?.id == convId {
                    errorBanner = "A response is already generating for this chat."
                    await reloadCurrentConversation()
                }
            } catch {
                if convId == nil || currentConversation?.id == convId {
                    errorBanner = error.localizedDescription
                    if currentConversation?.id == convId {
                        await reloadCurrentConversation()
                    }
                }
            }
        }
    }

    func editMessage(messageId: String, content: String, attachments: [ImageAttachment]) async throws {
        guard let convId = currentConversation?.id else { return }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !attachments.isEmpty else { return }
        guard !isDemoMode else { return }

        disconnectStreamLocally()
        errorBanner = nil

        let model = selectedModel
        let _ = try await hub.editMessage(
            conversationId: convId,
            messageId: messageId,
            content: trimmed,
            providerId: model?.providerId,
            modelId: model?.id,
            attachments: attachments
        )
        setConversationStreamingFlag(convId, true)
        guard currentConversation?.id == convId else { return }
        await reloadCurrentConversation()
        guard currentConversation?.id == convId else { return }
        isStreaming = true
        if streamTask == nil || streamingConversationId != convId {
            subscribeToStream(conversationId: convId)
        }
    }

    func regenerateLast() {
        guard let convId = currentConversation?.id, !isStreaming else { return }
        guard !isDemoMode else { return }
        errorBanner = nil
        let model = selectedModel

        Task {
            do {
                let _ = try await hub.regenerate(
                    conversationId: convId,
                    providerId: model?.providerId,
                    modelId: model?.id
                )
                setConversationStreamingFlag(convId, true)
                guard currentConversation?.id == convId else { return }
                await reloadCurrentConversation()
                guard currentConversation?.id == convId else { return }
                isStreaming = true
                if streamTask == nil || streamingConversationId != convId {
                    subscribeToStream(conversationId: convId)
                }
            } catch HubError.conflict {
                if currentConversation?.id == convId {
                    await reloadCurrentConversation()
                }
            } catch {
                if currentConversation?.id == convId {
                    errorBanner = error.localizedDescription
                }
            }
        }
    }

    func stopGeneration() {
        guard let convId = currentConversation?.id else { return }
        guard !isDemoMode else { return }
        Task {
            do {
                try await hub.stopGeneration(conversationId: convId)
            } catch {
                // ignore
            }
            setConversationStreamingFlag(convId, false)
            guard currentConversation?.id == convId else { return }
            disconnectStreamLocally()
            isStreaming = false
            await reloadCurrentConversation()
        }
    }

    // MARK: - SSE Streaming (Disconnect NEVER cancels server generation!)

    private func disconnectStreamLocally() {
        flushPendingDeltas()
        flushTask?.cancel()
        flushTask = nil
        streamTask?.cancel()
        streamTask = nil
        streamingConversationId = nil
        pendingContentDelta = ""
        pendingReasoningDelta = ""
        pendingBlockDeltas.removeAll(keepingCapacity: true)
        pendingTargetMessageId = nil
    }

    private func subscribeToStream(conversationId: String) {
        disconnectStreamLocally()
        guard let token = hubToken, !token.isEmpty, !hubURL.isEmpty else { return }

        streamingConversationId = conversationId
        let baseURL = hubURL
        isStreaming = true

        streamTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.streamClient.subscribe(
                    baseURL: baseURL,
                    token: token,
                    conversationId: conversationId
                ) { [weak self] event in
                    guard let self else { return }
                    await self.handleStreamEvent(event, for: conversationId)
                }
                if !Task.isCancelled && self.streamingConversationId == conversationId {
                    self.flushPendingDeltas()
                    self.isStreaming = false
                    self.setConversationStreamingFlag(conversationId, false)
                    await self.reloadAfterStreamEnd(conversationId: conversationId)
                }
            } catch is CancellationError {
                // Local disconnect only (e.g. backgrounding or switching chat).
                // Do NOT call /stop on the server.
            } catch HubError.unauthorized {
                guard !Task.isCancelled, self.streamingConversationId == conversationId, self.isAuthenticated else { return }
                self.performLocalSignOut(message: "Session expired. Please sign in again.")
            } catch {
                if !Task.isCancelled && self.streamingConversationId == conversationId {
                    self.flushPendingDeltas()
                    self.isStreaming = false
                    self.setConversationStreamingFlag(conversationId, false)
                    await self.reloadAfterStreamEnd(conversationId: conversationId)
                }
            }
        }
    }

    private func handleStreamEvent(_ evt: StreamEventPayload, for conversationId: String) {
        guard currentConversation?.id == conversationId else { return }

        switch evt.type {
        case "snapshot":
            pendingContentDelta = ""
            pendingReasoningDelta = ""
            pendingBlockDeltas.removeAll(keepingCapacity: true)
            pendingTargetMessageId = evt.messageId
            let msgId = evt.messageId ?? ensureStreamingAssistantMessage()
            updateAssistantMessage(id: msgId) { msg in
                if let c = evt.content { msg.content = c }
                if let r = evt.reasoning { msg.reasoning = r.isEmpty ? nil : r }
                if let tcs = evt.toolCalls { msg.toolCalls = tcs }
                if let blks = evt.blocks { msg.blocks = blks.isEmpty ? nil : blks }
                if let s = evt.stats { msg.stats = s }
                msg.status = evt.status ?? "streaming"
            }

        case "content_delta":
            if let d = evt.delta, !d.isEmpty {
                pendingTargetMessageId = evt.messageId
                pendingContentDelta.append(d)
                enqueueBlockDelta(type: "text", delta: d)
                scheduleDeltaFlush()
            }

        case "reasoning_delta":
            if let d = evt.delta, !d.isEmpty {
                pendingTargetMessageId = evt.messageId
                pendingReasoningDelta.append(d)
                enqueueBlockDelta(type: "thinking", delta: d)
                scheduleDeltaFlush()
            }

        case "tool_start":
            flushPendingDeltas()
            guard let tc = evt.toolCall else { return }
            let msgId = evt.messageId ?? ensureStreamingAssistantMessage()
            updateAssistantMessage(id: msgId) { msg in
                if msg.blocks == nil || msg.blocks?.isEmpty == true {
                    let seeded = MessageBlock.seedLegacy(reasoning: msg.reasoning, toolCalls: msg.toolCalls, content: msg.content)
                    if !seeded.isEmpty { msg.blocks = seeded }
                }
                var list = msg.toolCalls ?? []
                if let idx = list.firstIndex(where: { $0.id == tc.id }) {
                    list[idx] = tc
                } else {
                    list.append(tc)
                }
                msg.toolCalls = list
                msg.blocks = MessageBlock.upserting(toolCall: tc, in: msg.blocks)
            }

        case "tool_done":
            flushPendingDeltas()
            guard let tc = evt.toolCall else { return }
            let msgId = evt.messageId ?? ensureStreamingAssistantMessage()
            updateAssistantMessage(id: msgId) { msg in
                if msg.blocks == nil || msg.blocks?.isEmpty == true {
                    let seeded = MessageBlock.seedLegacy(reasoning: msg.reasoning, toolCalls: msg.toolCalls, content: msg.content)
                    if !seeded.isEmpty { msg.blocks = seeded }
                }
                var list = msg.toolCalls ?? []
                if let idx = list.firstIndex(where: { $0.id == tc.id }) {
                    list[idx] = tc
                } else {
                    list.append(tc)
                }
                msg.toolCalls = list
                msg.blocks = MessageBlock.upserting(toolCall: tc, in: msg.blocks)
            }

        case "title":
            if let title = evt.title, !title.isEmpty {
                currentConversation?.title = title
                if let idx = conversations.firstIndex(where: { $0.id == conversationId }) {
                    conversations[idx].title = title
                }
            }

        case "stats":
            flushPendingDeltas()
            if let stats = evt.stats {
                let msgId = evt.messageId ?? ensureStreamingAssistantMessage()
                updateAssistantMessage(id: msgId) { msg in
                    msg.stats = stats
                }
            }

        case "error":
            flushPendingDeltas()
            if let err = evt.error, !err.isEmpty {
                errorBanner = err
            }
            isStreaming = false
            setConversationStreamingFlag(conversationId, false)
            Task { await reloadAfterStreamEnd(conversationId: conversationId) }

        case "done", "idle":
            flushPendingDeltas()
            isStreaming = false
            setConversationStreamingFlag(conversationId, false)
            Task { await reloadAfterStreamEnd(conversationId: conversationId) }

        default:
            break
        }
    }

    private func scheduleDeltaFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 50_000_000) // ~20fps
            guard let self else { return }
            self.flushTask = nil
            self.flushPendingDeltas()
        }
    }

    private func enqueueBlockDelta(type: String, delta: String) {
        if let lastIdx = pendingBlockDeltas.indices.last, pendingBlockDeltas[lastIdx].type == type {
            pendingBlockDeltas[lastIdx].delta.append(delta)
        } else {
            pendingBlockDeltas.append((type: type, delta: delta))
        }
    }

    private func flushPendingDeltas() {
        guard !pendingContentDelta.isEmpty || !pendingReasoningDelta.isEmpty || !pendingBlockDeltas.isEmpty else { return }
        let contentChunk = pendingContentDelta
        let reasoningChunk = pendingReasoningDelta
        let blockDeltas = pendingBlockDeltas
        let targetId = pendingTargetMessageId
        pendingContentDelta = ""
        pendingReasoningDelta = ""
        pendingBlockDeltas.removeAll(keepingCapacity: true)

        let msgId = targetId ?? ensureStreamingAssistantMessage()
        updateAssistantMessage(id: msgId) { msg in
            if msg.blocks == nil || msg.blocks?.isEmpty == true {
                let seeded = MessageBlock.seedLegacy(reasoning: msg.reasoning, toolCalls: msg.toolCalls, content: msg.content)
                if !seeded.isEmpty { msg.blocks = seeded }
            }
            if !contentChunk.isEmpty {
                msg.content.append(contentChunk)
            }
            if !reasoningChunk.isEmpty {
                msg.reasoning = (msg.reasoning ?? "") + reasoningChunk
            }
            if !blockDeltas.isEmpty {
                var nextBlocks = msg.blocks ?? []
                for entry in blockDeltas {
                    nextBlocks = MessageBlock.appending(entry.delta, type: entry.type, to: nextBlocks)
                }
                if !nextBlocks.isEmpty {
                    msg.blocks = nextBlocks
                }
            }
        }
    }

    private func ensureStreamingAssistantMessage() -> String {
        guard var conv = currentConversation else { return "" }
        if let last = conv.messages.last,
           last.role == .assistant,
           (last.status == "streaming" || last.id.hasPrefix("tmp_a_")) {
            return last.id
        }
        let id = "tmp_a_\(UUID().uuidString)"
        conv.messages.append(ChatMessage(id: id, role: .assistant, content: "", status: "streaming"))
        currentConversation = conv
        return id
    }

    private func updateAssistantMessage(id: String, mutate: (inout ChatMessage) -> Void) {
        guard var conv = currentConversation else { return }
        if !id.isEmpty, let idx = conv.messages.firstIndex(where: { $0.id == id }) {
            mutate(&conv.messages[idx])
        } else if let idx = conv.messages.lastIndex(where: { $0.role == .assistant }),
                  (conv.messages[idx].status == "streaming" || conv.messages[idx].id.hasPrefix("tmp_a_")) {
            if !id.isEmpty { conv.messages[idx].id = id }
            mutate(&conv.messages[idx])
        } else {
            var created = ChatMessage(id: id.isEmpty ? UUID().uuidString : id, role: .assistant, content: "", status: "streaming")
            mutate(&created)
            conv.messages.append(created)
        }
        currentConversation = conv
    }

    private func setConversationStreamingFlag(_ id: String, _ streaming: Bool) {
        if currentConversation?.id == id {
            currentConversation?.streaming = streaming
        }
        if let idx = conversations.firstIndex(where: { $0.id == id }) {
            conversations[idx].streaming = streaming
        }
    }

    private func reloadAfterStreamEnd(conversationId: String) async {
        if streamingConversationId == conversationId {
            streamTask = nil
            streamingConversationId = nil
        }
        if currentConversation?.id == conversationId {
            await reloadCurrentConversation()
        }
        await refreshConversations()
    }

    // MARK: - Scene Phase (Keep server generation running in background!)

    func handleScenePhase(_ phase: ScenePhase) {
        guard isAuthenticated, !isDemoMode else { return }
        code.handleScenePhase(phase)
        switch phase {
        case .background:
            // Only disconnect local SSE reader. Server continues generating!
            disconnectStreamLocally()
        case .active:
            Task {
                await refreshSettings()
                await refreshConversations()
                if currentConversation != nil {
                    await reloadCurrentConversation()
                }
            }
        default:
            break
        }
    }

    // MARK: - Legacy v0.1.8 state.json Detection & Migration

    private func detectLegacyStateFile() {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            candidates.append(appSupport.appendingPathComponent("Orbit/state.json"))
        }
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            candidates.append(docs.appendingPathComponent("state.json"))
        }

        for url in candidates where fm.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let convs = obj["conversations"] as? [[String: Any]],
               !convs.isEmpty {
                legacyStateURL = url
                legacyChatCount = convs.count
                return
            }
        }
        legacyStateURL = nil
        legacyChatCount = 0
    }

    private func convertAppleTimestampToUnixMs(_ raw: Any?) -> Int64 {
        let appleToUnix: Double = 978_307_200.0
        if let num = raw as? Double {
            if num > 1_000_000_000_000 { // already unix ms
                return Int64(num)
            }
            if num > 1_000_000_000 { // already unix seconds
                return Int64(num * 1000.0)
            }
            return Int64((num + appleToUnix) * 1000.0)
        }
        if let num = raw as? Int {
            return convertAppleTimestampToUnixMs(Double(num))
        }
        return Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private func buildLegacyImportPayloadData() -> Data? {
        guard let url = legacyStateURL,
              let rawData = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any],
              let rawConvs = root["conversations"] as? [[String: Any]] else {
            return nil
        }

        var exportConvs: [[String: Any]] = []
        for conv in rawConvs {
            let title = (conv["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Imported chat"
            let modelId = conv["modelId"] as? String
            let systemPrompt = (conv["systemPrompt"] as? String) ?? ""
            let createdAt = convertAppleTimestampToUnixMs(conv["createdAt"])
            let rawMsgs = (conv["messages"] as? [[String: Any]]) ?? []

            var exportMsgs: [[String: Any]] = []
            for m in rawMsgs {
                guard let role = m["role"] as? String else { continue }
                // Skip system and duplicate tool rows
                if role == "system" || role == "tool" { continue }
                guard let content = m["content"] as? String else { continue }
                var msgObj: [String: Any] = [
                    "role": role,
                    "content": content,
                    "createdAt": convertAppleTimestampToUnixMs(m["createdAt"])
                ]
                if let reasoning = m["reasoning"] as? String, !reasoning.isEmpty {
                    msgObj["reasoning"] = reasoning
                }
                exportMsgs.append(msgObj)
            }

            var convObj: [String: Any] = [
                "title": title.isEmpty ? "Imported chat" : title,
                "systemPrompt": systemPrompt,
                "createdAt": createdAt,
                "messages": exportMsgs
            ]
            if let modelId, !modelId.isEmpty {
                convObj["modelId"] = modelId
            }
            exportConvs.append(convObj)
        }

        let bundle: [String: Any] = [
            "version": 1,
            "source": "orbit-ios-0.1.8-migration",
            "exportedAt": Int64(Date().timeIntervalSince1970 * 1000.0),
            "conversations": exportConvs
        ]
        return try? JSONSerialization.data(withJSONObject: bundle, options: [.prettyPrinted, .sortedKeys])
    }

    func migrateLegacyStateToHub() async {
        guard !isMigratingLegacy, let url = legacyStateURL else { return }
        guard let payload = buildLegacyImportPayloadData() else {
            errorBanner = "Could not read legacy local chats."
            return
        }
        isMigratingLegacy = true
        defer { isMigratingLegacy = false }

        do {
            let res = try await hub.importLegacyIOS(payloadData: payload)
            let migratedURL = url.deletingLastPathComponent().appendingPathComponent("state.json.migrated")
            try? FileManager.default.removeItem(at: migratedURL)
            try? FileManager.default.moveItem(at: url, to: migratedURL)
            legacyStateURL = nil
            legacyChatCount = 0
            let chats = res.importedChats ?? 0
            infoBanner = "Migrated \(chats) \(chats == 1 ? "chat" : "chats") to your Hub."
            await refreshConversations()
        } catch {
            errorBanner = "Migration failed: \(error.localizedDescription)"
        }
    }

    func exportLegacyStateJSON() -> URL? {
        guard let data = buildLegacyImportPayloadData() else { return nil }
        let df = DateFormatter()
        df.dateFormat = "yyyy-MM-dd"
        let filename = "orbit-legacy-export-\(df.string(from: Date())).json"
        let outURL = FileManager.default.temporaryDirectory.appendingPathComponent(filename)
        do {
            try data.write(to: outURL, options: [.atomic])
            return outURL
        } catch {
            return nil
        }
    }

    // MARK: - Demo fixtures for Simulator CI screenshots only

    private var demoConversations: [ConversationDetail] = []

    private func loadDemoFixtures(args: [String]) {
        isAuthenticated = true
        hubURL = "https://hub.example.com"
        deviceId = "dev_demo_iphone"
        currentUser = AuthUser(id: "usr_demo", username: "alec", via: "bearer")
        globalSystemPrompt = "Be concise, clear, and direct."

        models = [
            HubModel(
                id: "gemma4-uncensored",
                providerId: "strata",
                providerName: "Strata PC",
                contextLength: 131072,
                alias: nil,
                displayName: "Gemma 4 26B",
                pinned: true,
                hidden: false,
                supportsVision: true,
                inputModalities: ["text", "image"]
            ),
            HubModel(
                id: "qwen4-35b-a3b-abliterated",
                providerId: "strata",
                providerName: "Strata PC",
                contextLength: 524288,
                alias: nil,
                displayName: "Qwen 4 35B-A3B",
                pinned: true,
                hidden: false,
                supportsVision: true,
                inputModalities: ["text", "image"]
            ),
            HubModel(
                id: "gemma-4-26b-a4b-qat-udmerge",
                providerId: "strata",
                providerName: "Strata PC",
                contextLength: 131072,
                alias: nil,
                displayName: "Gemma 4 QAT Merge",
                pinned: false,
                hidden: false,
                supportsVision: true,
                inputModalities: ["text", "image"]
            ),
            HubModel(
                id: "deepseek-r1-distill-32b",
                providerId: "ollama",
                providerName: "Ollama",
                contextLength: 65536,
                alias: nil,
                displayName: "DeepSeek R1 32B",
                pinned: false,
                hidden: false,
                supportsVision: false,
                inputModalities: ["text"]
            )
        ]
        prefs.selectedProviderId = "strata"
        prefs.selectedModelId = "gemma4-uncensored"

        mcpServers = [
            MCPServerConfig(
                id: "mcp_search",
                name: "Web Search",
                url: "https://mcp.example.com/search",
                transport: .streamableHTTP,
                enabled: true,
                hasAuth: true,
                tools: [
                    MCPTool(name: "web_search", description: "Search the web and return concise snippets"),
                    MCPTool(name: "fetch_url", description: "Fetch readable text from a URL")
                ]
            ),
            MCPServerConfig(
                id: "mcp_docs",
                name: "Strata Docs",
                url: "https://mcp.example.com/docs/sse",
                transport: .sse,
                enabled: true,
                hasAuth: false,
                tools: [
                    MCPTool(name: "search_docs", description: "Query PolyStrata / Strata documentation"),
                    MCPTool(name: "read_page", description: "Read a specific markdown doc page")
                ]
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
    let id: String
    let content: String
}
```

| Feature | Status | Notes |
| :--- | :---: | ---: |
| Hub Sync | Live | SSE events |
| MCP | Active | HTTP / SSE |
| Vision | On | Capability-gated |

Inline math $E = mc^2$ and block math:
$$
\\sum_{i=1}^{n} i = \\frac{n(n+1)}{2}
$$

---

A final short closing paragraph showcasing Orbit Hub's clean OLED typography.
"""

        let convMarkdown = ConversationDetail(
            id: "chat_demo_md",
            title: "Markdown formatting showcase",
            providerId: "strata",
            modelId: "gemma4-uncensored",
            systemPrompt: "",
            reasoningEffort: nil,
            temperature: nil,
            mcpEnabled: true,
            streaming: false,
            createdAt: Date().timeIntervalSince1970 * 1000,
            updatedAt: Date().timeIntervalSince1970 * 1000,
            messages: [
                ChatMessage(id: "m1", role: .user, content: "Reply with a compact Markdown formatting showcase."),
                ChatMessage(
                    id: "m2",
                    role: .assistant,
                    content: markdownSample,
                    stats: GenerationStats(tokPerSec: 82.7, ttftSec: 0.42, tokens: 325, durationSec: 3.9)
                )
            ]
        )

        let convMCP = ConversationDetail(
            id: "chat_demo_mcp",
            title: "Gemma 4 --kv int8 lookup (MCP)",
            providerId: "strata",
            modelId: "gemma4-uncensored",
            systemPrompt: "",
            reasoningEffort: "medium",
            temperature: nil,
            mcpEnabled: true,
            streaming: false,
            createdAt: Date().timeIntervalSince1970 * 1000 - 3600_000,
            updatedAt: Date().timeIntervalSince1970 * 1000 - 3600_000,
            messages: [
                ChatMessage(id: "m3", role: .user, content: "Check Strata docs for --kv int8 on Gemma 4 and tell me how much VRAM 128K uses."),
                ChatMessage(
                    id: "m4",
                    role: .assistant,
                    content: "I checked the Strata docs for `Q8_KV` — Gemma 4 uses int8/int8k (Q8_0 layout, 32-value blocks + fp16 scale) with cosine similarity `0.99995` vs FP16.\n\nOn **Gemma 4 26B-A4B**, only **5 of 30 layers** keep full global attention — the other 25 use a fixed 1,024-token sliding window.\n\nWith `--kv int8`, **128K context** uses about **1.33 GiB** of VRAM (roughly half of FP16's 2.50 GiB).",
                    reasoning: "• Question asks about --kv int8 VRAM footprint on Gemma 4 26B-A4B at 128K.\n• Query Strata Docs MCP server first, then verify the 5 global layers math.\n• Confirm 5 of 30 layers keep full global attention.",
                    toolCalls: [
                        HubToolCall(
                            id: "call_1",
                            name: "search_docs",
                            serverName: "Strata Docs",
                            args: "{\n  \"query\": \"gemma4 --kv int8 Q8_KV\"\n}",
                            result: "docs/Q8_KV.md (https://github.com/simplexai-labs/PolyStrata/blob/main/docs/Q8_KV.md) — Gemma 4 uses int8/int8k (Q8_0 layout, 32-value blocks + fp16 scale). cos(attend, attend_int8) = 0.99995.",
                            durationMs: 142,
                            error: nil
                        )
                    ],
                    blocks: [
                        .thinking("• Question asks about --kv int8 VRAM footprint on Gemma 4 26B-A4B at 128K.\n• Query Strata Docs MCP server first, then verify the 5 global layers math."),
                        .tool(HubToolCall(
                            id: "call_1",
                            name: "search_docs",
                            serverName: "Strata Docs",
                            args: "{\n  \"query\": \"gemma4 --kv int8 Q8_KV\"\n}",
                            result: "docs/Q8_KV.md (https://github.com/simplexai-labs/PolyStrata/blob/main/docs/Q8_KV.md) — Gemma 4 uses int8/int8k (Q8_0 layout, 32-value blocks + fp16 scale). cos(attend, attend_int8) = 0.99995.",
                            durationMs: 142,
                            error: nil
                        )),
                        .text("I checked the Strata docs for `Q8_KV` — Gemma 4 uses int8/int8k (Q8_0 layout, 32-value blocks + fp16 scale) with cosine similarity `0.99995` vs FP16."),
                        .thinking("• Confirm how many layers keep full global attention on 26B-A4B so the 128K VRAM estimate is accurate."),
                        .text("On **Gemma 4 26B-A4B**, only **5 of 30 layers** keep full global attention — the other 25 use a fixed 1,024-token sliding window.\n\nWith `--kv int8`, **128K context** uses about **1.33 GiB** of VRAM (roughly half of FP16's 2.50 GiB).")
                    ],
                    stats: GenerationStats(tokPerSec: 91.4, ttftSec: 0.51, tokens: 184, durationSec: 2.0)
                )
            ]
        )

        let convStreaming = ConversationDetail(
            id: "chat_demo_stream",
            title: "Live benchmark summary",
            providerId: "strata",
            modelId: "qwen4-35b-a3b-abliterated",
            systemPrompt: "",
            reasoningEffort: "low",
            temperature: nil,
            mcpEnabled: true,
            streaming: true,
            createdAt: Date().timeIntervalSince1970 * 1000 - 7200_000,
            updatedAt: Date().timeIntervalSince1970 * 1000 - 120_000,
            messages: []
        )

        demoConversations = [convMarkdown, convMCP, convStreaming]
        conversations = demoConversations.map { $0.asSummary }

        code.loadDemoFixtures(args: args)

        if args.contains("-orbit-screen-markdown") {
            currentConversation = convMarkdown
        } else if args.contains("-orbit-screen-mcp-chat") {
            currentConversation = convMCP
        } else if args.contains("-orbit-screen-models") {
            activeSheet = .modelPicker
        } else if args.contains("-orbit-screen-mcp-servers") {
            activeSheet = .mcpServers
        } else if args.contains("-orbit-screen-settings") {
            activeSheet = .settings
        } else if args.contains("-orbit-screen-drawer") {
            showDrawer = true
        } else if args.contains("-orbit-screen-code-runners") || args.contains("-orbit-screen-code-session") || args.contains("-orbit-screen-code-diff") {
            rootMode = .code
        }
    }
}
