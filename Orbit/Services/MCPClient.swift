import Foundation

enum MCPError: LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case protocolError(String)
    case timeout

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid MCP server URL."
        case .httpError(let code, let body): return "MCP HTTP \(code): \(body.prefix(200))"
        case .protocolError(let msg): return msg
        case .timeout: return "MCP server timed out."
        }
    }
}

final class MCPClient {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: cfg)
    }

    func discoverTools(server: MCPServerConfig, authHeader: String?) async throws -> [MCPTool] {
        guard let url = URL(string: server.url.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw MCPError.invalidURL
        }
        switch server.transport {
        case .streamableHTTP:
            return try await discoverStreamableHTTP(url: url, authHeader: authHeader, existing: server.tools)
        case .sse:
            return try await discoverSSE(url: url, authHeader: authHeader, existing: server.tools)
        }
    }

    func callTool(server: MCPServerConfig, authHeader: String?, name: String, argumentsJSON: String) async throws -> (text: String, isError: Bool) {
        guard let url = URL(string: server.url.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw MCPError.invalidURL
        }
        let argsObj: Any = (try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8))) ?? [String: Any]()
        let callParams: [String: Any] = ["name": name, "arguments": argsObj]

        switch server.transport {
        case .streamableHTTP:
            var sessionId: String? = nil
            _ = try? await postJSONRPC(url: url, method: "initialize", params: initParams, id: 1, authHeader: authHeader, sessionId: &sessionId)
            try? await notifyJSONRPC(url: url, method: "notifications/initialized", authHeader: authHeader, sessionId: sessionId)
            let result = try await postJSONRPC(url: url, method: "tools/call", params: callParams, id: 2, authHeader: authHeader, sessionId: &sessionId)
            return parseToolResult(result)
        case .sse:
            let ctx = try await openSSEAndInitialize(url: url, authHeader: authHeader)
            defer { ctx.streamTask.cancel() }
            let result = try await postSSECall(ctx: ctx, method: "tools/call", params: callParams, id: 2, authHeader: authHeader)
            return parseToolResult(result)
        }
    }

    private var initParams: [String: Any] {
        [
            "protocolVersion": "2025-03-26",
            "capabilities": [String: Any](),
            "clientInfo": ["name": "Orbit", "version": "0.1.0"]
        ]
    }

    // MARK: - Streamable HTTP

    private func discoverStreamableHTTP(url: URL, authHeader: String?, existing: [MCPTool]) async throws -> [MCPTool] {
        var sessionId: String? = nil
        _ = try await postJSONRPC(url: url, method: "initialize", params: initParams, id: 1, authHeader: authHeader, sessionId: &sessionId)
        try? await notifyJSONRPC(url: url, method: "notifications/initialized", authHeader: authHeader, sessionId: sessionId)
        let listResult = try await postJSONRPC(url: url, method: "tools/list", params: [String: Any](), id: 2, authHeader: authHeader, sessionId: &sessionId)
        return parseToolsList(listResult, existing: existing)
    }

    private func postJSONRPC(
        url: URL,
        method: String,
        params: [String: Any],
        id: Int,
        authHeader: String?,
        sessionId: inout String?
    ) async throws -> [String: Any] {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json, text/event-stream", forHTTPHeaderField: "Accept")
        applyAuth(authHeader, to: &req)
        if let sid = sessionId, !sid.isEmpty {
            req.setValue(sid, forHTTPHeaderField: "Mcp-Session-Id")
        }
        let body: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method, "params": params]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else {
            throw MCPError.protocolError("No HTTP response")
        }
        if let sid = http.value(forHTTPHeaderField: "Mcp-Session-Id") ?? http.value(forHTTPHeaderField: "mcp-session-id") {
            sessionId = sid
        }
        guard (200...299).contains(http.statusCode) else {
            throw MCPError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let json: [String: Any]?
        if ctype.contains("text/event-stream") {
            json = extractJSONRPCFromSSE(String(data: data, encoding: .utf8) ?? "", matchingId: id)
        } else {
            json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        }
        guard let obj = json else {
            throw MCPError.protocolError("Malformed JSON-RPC response from \(method)")
        }
        if let err = obj["error"] as? [String: Any] {
            throw MCPError.protocolError((err["message"] as? String) ?? "MCP error")
        }
        return (obj["result"] as? [String: Any]) ?? [:]
    }

    private func notifyJSONRPC(url: URL, method: String, authHeader: String?, sessionId: String?) async throws {
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(authHeader, to: &req)
        if let sid = sessionId, !sid.isEmpty {
            req.setValue(sid, forHTTPHeaderField: "Mcp-Session-Id")
        }
        let body: [String: Any] = ["jsonrpc": "2.0", "method": method]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        _ = try await session.data(for: req)
    }

    // MARK: - Legacy SSE transport

    private final class SSEContext {
        let postURL: URL
        let streamTask: Task<Void, Never>
        let queue: SSEMessageQueue
        init(postURL: URL, streamTask: Task<Void, Never>, queue: SSEMessageQueue) {
            self.postURL = postURL
            self.streamTask = streamTask
            self.queue = queue
        }
    }

    private actor SSEMessageQueue {
        private var responses: [Int: [String: Any]] = [:]
        private var waiters: [Int: CheckedContinuation<[String: Any], Error>] = [:]
        private var endpointWaiter: CheckedContinuation<URL, Error>?
        private var endpoint: URL?

        func setEndpoint(_ url: URL) {
            endpoint = url
            if let w = endpointWaiter {
                endpointWaiter = nil
                w.resume(returning: url)
            }
        }

        func waitForEndpoint() async throws -> URL {
            if let ep = endpoint { return ep }
            return try await withCheckedThrowingContinuation { cont in
                self.endpointWaiter = cont
            }
        }

        func pushMessage(_ obj: [String: Any]) {
            guard let id = obj["id"] as? Int else { return }
            if let w = waiters.removeValue(forKey: id) {
                w.resume(returning: obj)
            } else {
                responses[id] = obj
            }
        }

        func waitForResponse(id: Int) async throws -> [String: Any] {
            if let obj = responses.removeValue(forKey: id) { return obj }
            return try await withCheckedThrowingContinuation { cont in
                self.waiters[id] = cont
            }
        }

        func failAll(_ error: Error) {
            if let ew = endpointWaiter {
                endpointWaiter = nil
                ew.resume(throwing: error)
            }
            for (_, w) in waiters {
                w.resume(throwing: error)
            }
            waiters.removeAll()
        }
    }

    private func discoverSSE(url: URL, authHeader: String?, existing: [MCPTool]) async throws -> [MCPTool] {
        let ctx = try await openSSEAndInitialize(url: url, authHeader: authHeader)
        defer { ctx.streamTask.cancel() }
        let listResult = try await postSSECall(ctx: ctx, method: "tools/list", params: [String: Any](), id: 2, authHeader: authHeader)
        return parseToolsList(listResult, existing: existing)
    }

    private func openSSEAndInitialize(url: URL, authHeader: String?) async throws -> SSEContext {
        let queue = SSEMessageQueue()
        var req = URLRequest(url: url)
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        applyAuth(authHeader, to: &req)

        let task = Task {
            do {
                let (bytes, resp) = try await session.bytes(for: req)
                if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    await queue.failAll(MCPError.httpError(http.statusCode, "SSE connection failed"))
                    return
                }
                var eventName = "message"
                var dataLines: [String] = []
                for try await line in bytes.lines {
                    if Task.isCancelled { break }
                    if line.isEmpty {
                        let payload = dataLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !payload.isEmpty {
                            if eventName == "endpoint" {
                                if let resolved = URL(string: payload, relativeTo: url)?.absoluteURL {
                                    await queue.setEndpoint(resolved)
                                }
                            } else if let obj = (try? JSONSerialization.jsonObject(with: Data(payload.utf8))) as? [String: Any] {
                                await queue.pushMessage(obj)
                            }
                        }
                        eventName = "message"
                        dataLines.removeAll()
                    } else if line.hasPrefix("event:") {
                        eventName = line.dropFirst(6).trimmingCharacters(in: .whitespaces)
                    } else if line.hasPrefix("data:") {
                        dataLines.append(String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces))
                    }
                }
            } catch {
                await queue.failAll(error)
            }
        }

        let endpoint = try await withTimeout(seconds: 12) {
            try await queue.waitForEndpoint()
        }
        let ctx = SSEContext(postURL: endpoint, streamTask: task, queue: queue)
        _ = try await postSSECall(ctx: ctx, method: "initialize", params: initParams, id: 1, authHeader: authHeader)
        try? await notifyJSONRPC(url: endpoint, method: "notifications/initialized", authHeader: authHeader, sessionId: nil)
        return ctx
    }

    private func postSSECall(ctx: SSEContext, method: String, params: [String: Any], id: Int, authHeader: String?) async throws -> [String: Any] {
        var req = URLRequest(url: ctx.postURL)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyAuth(authHeader, to: &req)
        req.httpBody = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": id, "method": method, "params": params])
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw MCPError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        // Some servers return JSON directly on POST; otherwise wait on SSE stream
        if let direct = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], direct["id"] != nil {
            if let err = direct["error"] as? [String: Any] {
                throw MCPError.protocolError((err["message"] as? String) ?? "MCP error")
            }
            return (direct["result"] as? [String: Any]) ?? [:]
        }
        let obj = try await withTimeout(seconds: 25) {
            try await ctx.queue.waitForResponse(id: id)
        }
        if let err = obj["error"] as? [String: Any] {
            throw MCPError.protocolError((err["message"] as? String) ?? "MCP error")
        }
        return (obj["result"] as? [String: Any]) ?? [:]
    }

    // MARK: - Helpers

    private func applyAuth(_ authHeader: String?, to req: inout URLRequest) {
        guard let raw = authHeader?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return }
        if raw.contains(":") {
            let parts = raw.split(separator: ":", maxSplits: 1)
            if parts.count == 2 {
                req.setValue(parts[1].trimmingCharacters(in: .whitespaces), forHTTPHeaderField: String(parts[0]).trimmingCharacters(in: .whitespaces))
                return
            }
        }
        let value = raw.lowercased().hasPrefix("bearer ") ? raw : "Bearer \(raw)"
        req.setValue(value, forHTTPHeaderField: "Authorization")
    }

    private func extractJSONRPCFromSSE(_ text: String, matchingId id: Int) -> [String: Any]? {
        var fallback: [String: Any]? = nil
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("data:") else { continue }
            let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            guard let data = payload.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }
            fallback = obj
            if (obj["id"] as? Int) == id { return obj }
        }
        return fallback
    }

    private func parseToolsList(_ result: [String: Any], existing: [MCPTool]) -> [MCPTool] {
        let enabledMap = Dictionary(uniqueKeysWithValues: existing.map { ($0.name, $0.isEnabled) })
        let items = (result["tools"] as? [[String: Any]]) ?? []
        return items.compactMap { item in
            guard let name = item["name"] as? String else { return nil }
            let desc = (item["description"] as? String) ?? ""
            let schemaObj = item["inputSchema"] ?? ["type": "object", "properties": [String: Any]()]
            let schemaData = (try? JSONSerialization.data(withJSONObject: schemaObj)) ?? Data("{\"type\":\"object\"}".utf8)
            let schemaJSON = String(data: schemaData, encoding: .utf8) ?? "{\"type\":\"object\"}"
            return MCPTool(name: name, description: desc, inputSchemaJSON: schemaJSON, isEnabled: enabledMap[name] ?? true)
        }
    }

    private func parseToolResult(_ result: [String: Any]) -> (String, Bool) {
        let isError = (result["isError"] as? Bool) ?? false
        if let content = result["content"] as? [[String: Any]] {
            let parts = content.compactMap { entry -> String? in
                if let text = entry["text"] as? String { return text }
                if let data = try? JSONSerialization.data(withJSONObject: entry, options: [.prettyPrinted]) {
                    return String(data: data, encoding: .utf8)
                }
                return nil
            }
            if !parts.isEmpty { return (parts.joined(separator: "\n"), isError) }
        }
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted]),
           let str = String(data: data, encoding: .utf8) {
            return (str, isError)
        }
        return ("(empty tool result)", isError)
    }

    private func withTimeout<T>(seconds: Double, operation: @escaping () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw MCPError.timeout
            }
            guard let first = try await group.next() else { throw MCPError.timeout }
            group.cancelAll()
            return first
        }
    }
}
