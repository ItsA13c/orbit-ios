import Foundation
import UIKit

enum HubError: LocalizedError {
    case invalidURL
    case unauthorized(String)
    case conflict(String)
    case httpError(Int, String)
    case invalidResponse(String)
    case notAuthenticated

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Please enter a valid Hub URL."
        case .unauthorized(let msg):
            return msg.isEmpty ? "Session expired. Please sign in again." : msg
        case .conflict(let msg):
            return msg.isEmpty ? "A response is already generating for this chat." : msg
        case .httpError(let code, let msg):
            return msg.isEmpty ? "Server returned HTTP \(code)." : msg
        case .invalidResponse(let msg):
            return msg.isEmpty ? "Unexpected response from Hub." : msg
        case .notAuthenticated:
            return "Not connected to an Orbit Hub."
        }
    }
}

struct PairClaimResponse: Codable {
    var ok: Bool
    var deviceId: String
    var token: String
}

struct LoginResponse: Codable {
    var ok: Bool
    var user: AuthUser?
    var deviceId: String?
    var token: String?
}

struct CreateConversationResponse: Codable {
    var id: String
    var title: String
    var providerId: String?
    var modelId: String?
    var reasoningEffort: String?
    var mcpEnabled: Bool?
    var createdAt: Double?
    var updatedAt: Double?
}

struct SendMessageResponse: Codable {
    var ok: Bool
    var userMessageId: String?
    var assistantMessageId: String?
}

struct UploadResponse: Codable {
    var id: String
    var mimeType: String
    var filename: String?
    var sizeBytes: Int?
}

struct ImportIOSResponse: Codable {
    var ok: Bool
    var importedChats: Int?
    var importedMessages: Int?
}

struct MCPServersResponse: Codable {
    var servers: [MCPServerConfig]
}

struct SearchResponse: Codable {
    var results: [SearchResult]
}

struct ConversationsListResponse: Codable {
    var conversations: [ConversationSummary]
}

private struct RawConversationDetailResponse: Codable {
    var conversation: ConversationSummary
    var messages: [ChatMessage]
}

private struct APIErrorBody: Codable {
    var error: String?
}

final class HubClient: @unchecked Sendable {
    var baseURL: String
    var token: String?
    var onUnauthorized: (() -> Void)?

    private let session: URLSession

    init(baseURL: String = "", token: String? = nil) {
        self.baseURL = Self.normalizeBaseURL(baseURL)
        self.token = token
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: config)
    }

    private static let pathSegmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#%")
        return set
    }()

    private static func encodePathSegment(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? raw
    }

    static func normalizeBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        if !trimmed.lowercased().hasPrefix("http://") && !trimmed.lowercased().hasPrefix("https://") {
            let lower = trimmed.lowercased()
            let isLocal = lower.hasPrefix("localhost")
                || lower.hasPrefix("127.")
                || lower.hasPrefix("192.168.")
                || lower.hasPrefix("10.")
                || lower.hasPrefix("172.")
                || lower.contains(".local")
            trimmed = (isLocal ? "http://" : "https://") + trimmed
        }
        return trimmed
    }

    static func parsePairURL(_ url: URL) -> (baseURL: String, code: String)? {
        guard let scheme = url.scheme?.lowercased(), scheme == "orbit" else { return nil }
        let host = url.host?.lowercased() ?? ""
        let path = url.path.lowercased()
        guard host == "pair" || path.contains("pair") else { return nil }
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = components.queryItems else { return nil }
        let rawURL = items.first(where: { $0.name == "url" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawCode = items.first(where: { $0.name == "code" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let rawURL, !rawURL.isEmpty, let rawCode, !rawCode.isEmpty else { return nil }
        let normalized = normalizeBaseURL(rawURL)
        guard !normalized.isEmpty else { return nil }
        return (normalized, rawCode)
    }

    private func makeURL(base: String? = nil, path: String, queryItems: [URLQueryItem]? = nil) throws -> URL {
        let resolvedBase = Self.normalizeBaseURL(base ?? baseURL)
        guard !resolvedBase.isEmpty else { throw HubError.invalidURL }
        let full = resolvedBase + (path.hasPrefix("/") ? path : "/\(path)")
        guard var components = URLComponents(string: full) else { throw HubError.invalidURL }
        if let queryItems, !queryItems.isEmpty {
            components.queryItems = queryItems
        }
        guard let url = components.url else { throw HubError.invalidURL }
        return url
    }

    private func makeRequest(
        base: String? = nil,
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem]? = nil,
        jsonBody: Any? = nil,
        authenticated: Bool = true
    ) throws -> URLRequest {
        let url = try makeURL(base: base, path: path, queryItems: queryItems)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if authenticated {
            guard let token, !token.isEmpty else { throw HubError.notAuthenticated }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let jsonBody {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: jsonBody)
        }
        return req
    }

    private func performData(_ req: URLRequest, authenticated: Bool) async throws -> Data {
        let (data, response) = try await session.data(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw HubError.invalidResponse("Invalid HTTP response.")
        }
        if (200...299).contains(http.statusCode) {
            return data
        }
        let errText = (try? JSONDecoder().decode(APIErrorBody.self, from: data).error)
            ?? String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        if http.statusCode == 401 {
            if authenticated {
                onUnauthorized?()
            }
            throw HubError.unauthorized(errText)
        }
        if http.statusCode == 409 {
            throw HubError.conflict(errText)
        }
        throw HubError.httpError(http.statusCode, errText)
    }

    private func performDecode<T: Decodable>(_ type: T.Type, _ req: URLRequest, authenticated: Bool = true) async throws -> T {
        let data = try await performData(req, authenticated: authenticated)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw HubError.invalidResponse("Failed to decode response: \(error.localizedDescription)")
        }
    }

    // MARK: - Health & Auth

    func probeHealth(baseURL: String) async throws -> HealthResponse {
        let req = try makeRequest(base: baseURL, path: "/api/health", authenticated: false)
        return try await performDecode(HealthResponse.self, req, authenticated: false)
    }

    func claimPairingCode(baseURL: String, code: String, deviceName: String) async throws -> PairClaimResponse {
        let body: [String: Any] = [
            "code": code.trimmingCharacters(in: .whitespacesAndNewlines),
            "name": deviceName,
            "kind": "client",
            "platform": "ios"
        ]
        let req = try makeRequest(base: baseURL, path: "/api/auth/pair/claim", method: "POST", jsonBody: body, authenticated: false)
        return try await performDecode(PairClaimResponse.self, req, authenticated: false)
    }

    func login(baseURL: String, username: String, password: String, deviceName: String) async throws -> LoginResponse {
        let body: [String: Any] = [
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "issueDeviceToken": true,
            "deviceName": deviceName,
            "kind": "client",
            "platform": "ios"
        ]
        let req = try makeRequest(base: baseURL, path: "/api/auth/login", method: "POST", jsonBody: body, authenticated: false)
        return try await performDecode(LoginResponse.self, req, authenticated: false)
    }

    func fetchMe() async throws -> AuthMeResponse {
        let req = try makeRequest(path: "/api/auth/me", authenticated: true)
        return try await performDecode(AuthMeResponse.self, req, authenticated: true)
    }

    func revokeDevice(id: String) async throws {
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/devices/\(encoded)", method: "DELETE", authenticated: true)
        _ = try await performData(req, authenticated: false)
    }

    // MARK: - Models

    func fetchModels() async throws -> HubModelsResponse {
        let req = try makeRequest(path: "/api/models")
        return try await performDecode(HubModelsResponse.self, req)
    }

    // MARK: - Conversations

    func fetchConversations() async throws -> [ConversationSummary] {
        let req = try makeRequest(
            path: "/api/conversations",
            queryItems: [URLQueryItem(name: "includeArchived", value: "true")]
        )
        let res = try await performDecode(ConversationsListResponse.self, req)
        return res.conversations
    }

    func createConversation(
        title: String? = nil,
        providerId: String? = nil,
        modelId: String? = nil,
        systemPrompt: String? = nil,
        reasoningEffort: String? = nil,
        sendReasoningEffort: Bool = true,
        mcpEnabled: Bool? = nil
    ) async throws -> CreateConversationResponse {
        var body: [String: Any] = [:]
        if let title { body["title"] = title }
        if let providerId { body["providerId"] = providerId }
        if let modelId { body["modelId"] = modelId }
        if let systemPrompt { body["systemPrompt"] = systemPrompt }
        if sendReasoningEffort {
            body["reasoningEffort"] = reasoningEffort ?? NSNull()
        } else if let reasoningEffort {
            body["reasoningEffort"] = reasoningEffort
        }
        if let mcpEnabled { body["mcpEnabled"] = mcpEnabled }
        let req = try makeRequest(path: "/api/conversations", method: "POST", jsonBody: body)
        return try await performDecode(CreateConversationResponse.self, req)
    }

    func fetchConversation(id: String) async throws -> ConversationDetail {
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/conversations/\(encoded)")
        let raw = try await performDecode(RawConversationDetailResponse.self, req)
        return ConversationDetail(
            id: raw.conversation.id,
            title: raw.conversation.title,
            providerId: raw.conversation.providerId,
            modelId: raw.conversation.modelId,
            systemPrompt: raw.conversation.systemPrompt ?? "",
            reasoningEffort: raw.conversation.reasoningEffort,
            temperature: raw.conversation.temperature,
            mcpEnabled: raw.conversation.mcpEnabled ?? true,
            streaming: raw.conversation.streaming ?? false,
            pinned: raw.conversation.isPinned,
            archived: raw.conversation.isArchived,
            createdAt: raw.conversation.createdAt,
            updatedAt: raw.conversation.updatedAt,
            messages: raw.messages
        )
    }

    func updateConversation(
        id: String,
        title: String? = nil,
        providerId: String? = nil,
        modelId: String? = nil,
        systemPrompt: String? = nil,
        reasoningEffort: String?? = nil,
        temperature: Double?? = nil,
        mcpEnabled: Bool? = nil,
        pinned: Bool? = nil,
        archived: Bool? = nil
    ) async throws {
        var body: [String: Any] = [:]
        if let title { body["title"] = title }
        if let providerId { body["providerId"] = providerId }
        if let modelId { body["modelId"] = modelId }
        if let systemPrompt { body["systemPrompt"] = systemPrompt }
        if let reasoningEffort {
            body["reasoningEffort"] = reasoningEffort ?? NSNull()
        }
        if let temperature {
            body["temperature"] = temperature ?? NSNull()
        }
        if let mcpEnabled { body["mcpEnabled"] = mcpEnabled }
        if let pinned { body["pinned"] = pinned }
        if let archived { body["archived"] = archived }
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/conversations/\(encoded)", method: "PATCH", jsonBody: body)
        _ = try await performData(req, authenticated: true)
    }

    func deleteConversation(id: String) async throws {
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/conversations/\(encoded)", method: "DELETE")
        _ = try await performData(req, authenticated: true)
    }

    // MARK: - Messages & Streaming Control

    func sendMessage(
        conversationId: String,
        content: String,
        providerId: String? = nil,
        modelId: String? = nil,
        attachments: [ImageAttachment]? = nil
    ) async throws -> SendMessageResponse {
        var body: [String: Any] = ["content": content]
        if let providerId { body["providerId"] = providerId }
        if let modelId { body["modelId"] = modelId }
        if let attachments, !attachments.isEmpty {
            body["attachments"] = attachments.map { att -> [String: Any] in
                var obj: [String: Any] = ["id": att.id, "mimeType": att.mimeType]
                if let fn = att.filename { obj["filename"] = fn }
                return obj
            }
        }
        let encoded = Self.encodePathSegment(conversationId)
        let req = try makeRequest(path: "/api/conversations/\(encoded)/messages", method: "POST", jsonBody: body)
        return try await performDecode(SendMessageResponse.self, req)
    }

    func editMessage(
        conversationId: String,
        messageId: String,
        content: String,
        providerId: String? = nil,
        modelId: String? = nil,
        attachments: [ImageAttachment]? = nil
    ) async throws -> SendMessageResponse {
        var body: [String: Any] = ["content": content]
        if let providerId { body["providerId"] = providerId }
        if let modelId { body["modelId"] = modelId }
        if let attachments {
            body["attachments"] = attachments.map { att -> [String: Any] in
                var obj: [String: Any] = ["id": att.id, "mimeType": att.mimeType]
                if let fn = att.filename { obj["filename"] = fn }
                return obj
            }
        }
        let cid = Self.encodePathSegment(conversationId)
        let mid = Self.encodePathSegment(messageId)
        let req = try makeRequest(path: "/api/conversations/\(cid)/messages/\(mid)/edit", method: "POST", jsonBody: body)
        return try await performDecode(SendMessageResponse.self, req)
    }

    func regenerate(conversationId: String, providerId: String? = nil, modelId: String? = nil) async throws -> SendMessageResponse {
        var body: [String: Any] = [:]
        if let providerId { body["providerId"] = providerId }
        if let modelId { body["modelId"] = modelId }
        let cid = Self.encodePathSegment(conversationId)
        let req = try makeRequest(path: "/api/conversations/\(cid)/regenerate", method: "POST", jsonBody: body)
        return try await performDecode(SendMessageResponse.self, req)
    }

    func stopGeneration(conversationId: String) async throws {
        let cid = Self.encodePathSegment(conversationId)
        let req = try makeRequest(path: "/api/conversations/\(cid)/stop", method: "POST", jsonBody: [:])
        _ = try await performData(req, authenticated: true)
    }

    // MARK: - Uploads

    func uploadImage(data: Data, filename: String = "image.jpg", mimeType: String = "image/jpeg") async throws -> ImageAttachment {
        guard let token, !token.isEmpty else { throw HubError.notAuthenticated }
        let url = try makeURL(path: "/api/uploads")
        let boundary = "OrbitBoundary-\(UUID().uuidString)"
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")

        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)
        req.httpBody = body

        let res = try await performDecode(UploadResponse.self, req)
        return ImageAttachment(id: res.id, mimeType: res.mimeType, filename: res.filename ?? filename)
    }

    func uploadURL(for id: String) -> URL? {
        let safe = Self.encodePathSegment(id)
        return try? makeURL(path: "/api/uploads/\(safe)")
    }

    // MARK: - Search

    func search(query: String) async throws -> [SearchResult] {
        let req = try makeRequest(path: "/api/search", queryItems: [URLQueryItem(name: "q", value: query)])
        let res = try await performDecode(SearchResponse.self, req)
        return res.results
    }

    // MARK: - Settings

    func fetchSettings() async throws -> HubSettingsResponse {
        let req = try makeRequest(path: "/api/settings")
        return try await performDecode(HubSettingsResponse.self, req)
    }

    func updateSettings(globalSystemPrompt: String) async throws {
        let body: [String: Any] = ["globalSystemPrompt": globalSystemPrompt]
        let req = try makeRequest(path: "/api/settings", method: "PATCH", jsonBody: body)
        _ = try await performData(req, authenticated: true)
    }

    func updateSettings(defaultReasoningEffort: String) async throws {
        let body: [String: Any] = ["defaultReasoningEffort": defaultReasoningEffort]
        let req = try makeRequest(path: "/api/settings", method: "PATCH", jsonBody: body)
        _ = try await performData(req, authenticated: true)
    }

    // MARK: - MCP

    func fetchMCPServers() async throws -> [MCPServerConfig] {
        let req = try makeRequest(path: "/api/mcp")
        let res = try await performDecode(MCPServersResponse.self, req)
        return res.servers
    }

    func createMCPServer(name: String, url: String, transport: MCPTransport, authHeader: String?, enabled: Bool = true) async throws {
        var body: [String: Any] = [
            "name": name,
            "url": url,
            "transport": transport.rawValue,
            "enabled": enabled
        ]
        if let auth = authHeader?.trimmingCharacters(in: .whitespacesAndNewlines), !auth.isEmpty {
            body["authHeader"] = auth
        }
        let req = try makeRequest(path: "/api/mcp", method: "POST", jsonBody: body)
        _ = try await performData(req, authenticated: true)
    }

    func updateMCPServer(id: String, enabled: Bool? = nil, name: String? = nil) async throws {
        var body: [String: Any] = [:]
        if let enabled { body["enabled"] = enabled }
        if let name { body["name"] = name }
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/mcp/\(encoded)", method: "PATCH", jsonBody: body)
        _ = try await performData(req, authenticated: true)
    }

    func refreshMCPServer(id: String) async throws {
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/mcp/\(encoded)/refresh", method: "POST", jsonBody: [:])
        _ = try await performData(req, authenticated: true)
    }

    func deleteMCPServer(id: String) async throws {
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/mcp/\(encoded)", method: "DELETE")
        _ = try await performData(req, authenticated: true)
    }

    // MARK: - Persistent Memories

    func fetchMemories(query: String? = nil, scope: String = "all", limit: Int = 100) async throws -> MemoriesResponse {
        var items = [
            URLQueryItem(name: "scope", value: scope),
            URLQueryItem(name: "limit", value: String(limit)),
        ]
        if let q = query?.trimmingCharacters(in: .whitespacesAndNewlines), !q.isEmpty {
            items.append(URLQueryItem(name: "q", value: q))
        }
        let req = try makeRequest(path: "/api/memories", queryItems: items)
        return try await performDecode(MemoriesResponse.self, req)
    }

    func createMemory(content: String, scope: String = "global", tags: [String] = [], pinned: Bool = false) async throws -> MemoryMutationResponse {
        let body: [String: Any] = [
            "content": content,
            "scope": scope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "global" : scope.trimmingCharacters(in: .whitespacesAndNewlines),
            "tags": tags,
            "pinned": pinned,
            "source": "ios",
        ]
        let req = try makeRequest(path: "/api/memories", method: "POST", jsonBody: body)
        return try await performDecode(MemoryMutationResponse.self, req)
    }

    func updateMemory(
        id: String,
        content: String? = nil,
        scope: String? = nil,
        tags: [String]? = nil,
        pinned: Bool? = nil
    ) async throws -> MemoryMutationResponse {
        var body: [String: Any] = [:]
        if let content { body["content"] = content }
        if let scope { body["scope"] = scope }
        if let tags { body["tags"] = tags }
        if let pinned { body["pinned"] = pinned }
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/memories/\(encoded)", method: "PATCH", jsonBody: body)
        return try await performDecode(MemoryMutationResponse.self, req)
    }

    func deleteMemory(id: String) async throws {
        let encoded = Self.encodePathSegment(id)
        let req = try makeRequest(path: "/api/memories/\(encoded)", method: "DELETE")
        _ = try await performData(req, authenticated: true)
    }

    // MARK: - Legacy iOS Import

    func importLegacyIOS(payloadData: Data) async throws -> ImportIOSResponse {
        var req = try makeRequest(path: "/api/import/ios", method: "POST")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = payloadData
        return try await performDecode(ImportIOSResponse.self, req)
    }

    // MARK: - Orbit Code (Remote Runner Relay)

    func fetchCodeRunners() async throws -> [CodeRunner] {
        let req = try makeRequest(path: "/api/code/runners")
        let res = try await performDecode(CodeRunnersResponse.self, req)
        return res.runners
    }

    func fetchCodeSessions(runnerId: String) async throws -> [CodeSessionSummary] {
        let rid = Self.encodePathSegment(runnerId)
        let req = try makeRequest(path: "/api/code/runners/\(rid)/sessions")
        let res = try await performDecode(CodeSessionsResponse.self, req)
        return res.sessions
    }

    func createCodeSession(
        runnerId: String,
        cwd: String,
        model: String? = nil,
        approvalMode: ApprovalMode? = nil,
        prompt: String? = nil
    ) async throws -> CodeSessionCreateResponse {
        let rid = Self.encodePathSegment(runnerId)
        var body: [String: Any] = ["cwd": cwd]
        if let model = model?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
            body["model"] = model
        }
        if let approvalMode {
            body["approvalMode"] = approvalMode.rawValue
        }
        if let prompt = prompt?.trimmingCharacters(in: .whitespacesAndNewlines), !prompt.isEmpty {
            body["prompt"] = prompt
        }
        let req = try makeRequest(path: "/api/code/runners/\(rid)/sessions", method: "POST", jsonBody: body)
        return try await performDecode(CodeSessionCreateResponse.self, req)
    }

    func fetchCodeSessionDetail(runnerId: String, sessionId: String) async throws -> CodeSessionDetailResponse {
        let rid = Self.encodePathSegment(runnerId)
        let sid = Self.encodePathSegment(sessionId)
        let req = try makeRequest(path: "/api/code/runners/\(rid)/sessions/\(sid)")
        let data = try await performData(req, authenticated: true)
        return try CodeHistoryNormalizer.parseSessionDetailResponse(data: data, runnerId: runnerId, sessionId: sessionId)
    }

    func sendCodeCommand(runnerId: String, sessionId: String, command: [String: Any]) async throws {
        let rid = Self.encodePathSegment(runnerId)
        let sid = Self.encodePathSegment(sessionId)
        let req = try makeRequest(path: "/api/code/runners/\(rid)/sessions/\(sid)/command", method: "POST", jsonBody: command)
        _ = try await performData(req, authenticated: true)
    }

    func setCodeApprovalMode(runnerId: String, sessionId: String, mode: ApprovalMode) async throws {
        let rid = Self.encodePathSegment(runnerId)
        let sid = Self.encodePathSegment(sessionId)
        let req = try makeRequest(path: "/api/code/runners/\(rid)/sessions/\(sid)/mode", method: "POST", jsonBody: ["mode": mode.rawValue])
        _ = try await performData(req, authenticated: true)
    }

    func resolveCodeUiRequest(
        runnerId: String,
        sessionId: String,
        requestId: String,
        confirmed: Bool? = nil,
        value: String? = nil,
        cancelled: Bool? = nil
    ) async throws {
        let rid = Self.encodePathSegment(runnerId)
        let sid = Self.encodePathSegment(sessionId)
        let qid = Self.encodePathSegment(requestId)
        var body: [String: Any] = [:]
        if let confirmed { body["confirmed"] = confirmed }
        if let value { body["value"] = value }
        if let cancelled { body["cancelled"] = cancelled }
        let req = try makeRequest(path: "/api/code/runners/\(rid)/sessions/\(sid)/ui/\(qid)", method: "POST", jsonBody: body)
        _ = try await performData(req, authenticated: true)
    }
}
