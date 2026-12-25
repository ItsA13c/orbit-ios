import Foundation

enum ChatClientError: LocalizedError {
    case invalidURL
    case httpError(Int, String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "Invalid provider Base URL."
        case .httpError(let code, let body):
            if let data = body.data(using: .utf8),
               let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let err = obj["error"] as? [String: Any],
               let msg = err["message"] as? String {
                return "HTTP \(code): \(msg)"
            }
            return "HTTP \(code): \(body.prefix(240))"
        case .emptyResponse: return "Server returned an empty response."
        }
    }
}

struct StreamedToolCallDelta {
    var id: String
    var name: String
    var arguments: String
}

struct StreamTurnResult {
    var content: String
    var reasoning: String
    var toolCalls: [StreamedToolCallDelta]
    var stats: GenerationStats?
}

final class ChatClient {
    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 180
        cfg.timeoutIntervalForResource = 600
        cfg.waitsForConnectivity = true
        self.session = URLSession(configuration: cfg)
    }

    func fetchModels(provider: ProviderConfig, apiKey: String?) async throws -> [ModelEntry] {
        guard let url = provider.modelsURL else { throw ChatClientError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        if let key = apiKey, !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }
        let (data, resp) = try await session.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ChatClientError.emptyResponse }
        guard (200...299).contains(http.statusCode) else {
            throw ChatClientError.httpError(http.statusCode, String(data: data, encoding: .utf8) ?? "")
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = obj["data"] as? [[String: Any]] else {
            throw ChatClientError.emptyResponse
        }
        var seen = Set<String>()
        var out: [ModelEntry] = []
        for item in list {
            guard let id = item["id"] as? String, !seen.contains(id) else { continue }
            seen.insert(id)
            let ctx = (item["context_length"] as? Int) ?? (item["max_model_len"] as? Int) ?? (item["max_context_length"] as? Int)
            var vision = false
            if let arch = item["architecture"] as? [String: Any],
               let mods = arch["input_modalities"] as? [String] {
                vision = mods.contains("image")
            }
            out.append(ModelEntry(id: id, contextLength: ctx, supportsVision: vision))
        }
        return out
    }

    func streamCompletion(
        provider: ProviderConfig,
        apiKey: String?,
        model: String,
        modelContextLength: Int?,
        messages: [[String: Any]],
        tools: [[String: Any]],
        settings: AppSettings,
        thinkingLevel: ThinkingLevel,
        onUpdate: @escaping (_ content: String, _ reasoning: String) -> Void
    ) async throws -> StreamTurnResult {
        guard let url = provider.chatCompletionsURL else { throw ChatClientError.invalidURL }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        if let key = apiKey, !key.isEmpty {
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        }

        let effectiveMaxTokens: Int
        if let ctx = modelContextLength, ctx > 0 {
            effectiveMaxTokens = ctx
        } else {
            effectiveMaxTokens = settings.maxTokens
        }

        var body: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": true,
            "stream_options": ["include_usage": true],
            "temperature": settings.temperature,
            "top_p": settings.topP,
            "max_tokens": effectiveMaxTokens,
            "reasoning_effort": thinkingLevel.rawValue
        ]
        if !tools.isEmpty {
            body["tools"] = tools
            body["tool_choice"] = "auto"
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let start = Date()
        var firstTokenAt: Date?
        var fullContent = ""
        var fullReasoning = ""
        var inThinkTag = false
        var pendingTag = ""
        var toolAccum: [Int: StreamedToolCallDelta] = [:]
        var completionTokens: Int?
        var approxTokens = 0
        var lastEmit = Date.distantPast
        let emitInterval: TimeInterval = 0.055

        let (bytes, resp) = try await session.bytes(for: req)
        guard let http = resp as? HTTPURLResponse else { throw ChatClientError.emptyResponse }
        if !(200...299).contains(http.statusCode) {
            var errBody = ""
            for try await line in bytes.lines { errBody += line + "\n" }
            throw ChatClientError.httpError(http.statusCode, errBody)
        }

        func ingestContent(_ piece: String) {
            pendingTag += piece
            while !pendingTag.isEmpty {
                if inThinkTag {
                    if let range = pendingTag.range(of: "</think>") {
                        fullReasoning += String(pendingTag[..<range.lowerBound])
                        pendingTag = String(pendingTag[range.upperBound...])
                        inThinkTag = false
                    } else if pendingTag.hasSuffix("<") || pendingTag.hasSuffix("</") || pendingTag.hasSuffix("</t") || pendingTag.hasSuffix("</th") || pendingTag.hasSuffix("</thi") || pendingTag.hasSuffix("</thin") || pendingTag.hasSuffix("</think") {
                        break
                    } else {
                        fullReasoning += pendingTag
                        pendingTag = ""
                    }
                } else {
                    if let range = pendingTag.range(of: "<think>") {
                        fullContent += String(pendingTag[..<range.lowerBound])
                        pendingTag = String(pendingTag[range.upperBound...])
                        inThinkTag = true
                    } else if pendingTag.hasSuffix("<") || pendingTag.hasSuffix("<t") || pendingTag.hasSuffix("<th") || pendingTag.hasSuffix("<thi") || pendingTag.hasSuffix("<thin") || pendingTag.hasSuffix("<think") {
                        break
                    } else {
                        fullContent += pendingTag
                        pendingTag = ""
                    }
                }
            }
        }

        for try await rawLine in bytes.lines {
            if Task.isCancelled { break }
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("data:") else { continue }
            let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if payload == "[DONE]" { break }
            guard let data = payload.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { continue }

            if let usage = obj["usage"] as? [String: Any],
               let comp = usage["completion_tokens"] as? Int {
                completionTokens = comp
            }

            guard let choices = obj["choices"] as? [[String: Any]],
                  let first = choices.first,
                  let delta = first["delta"] as? [String: Any] else { continue }

            var changed = false
            if let rc = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String), !rc.isEmpty {
                if firstTokenAt == nil { firstTokenAt = Date() }
                fullReasoning += rc
                approxTokens += max(1, rc.count / 4)
                changed = true
            }
            if let c = delta["content"] as? String, !c.isEmpty {
                if firstTokenAt == nil { firstTokenAt = Date() }
                ingestContent(c)
                approxTokens += max(1, c.count / 4)
                changed = true
            }
            if let tcs = delta["tool_calls"] as? [[String: Any]] {
                for tc in tcs {
                    if firstTokenAt == nil { firstTokenAt = Date() }
                    let idx = (tc["index"] as? Int) ?? 0
                    var entry = toolAccum[idx] ?? StreamedToolCallDelta(id: UUID().uuidString, name: "", arguments: "")
                    if let id = tc["id"] as? String, !id.isEmpty { entry.id = id }
                    if let fn = tc["function"] as? [String: Any] {
                        if let name = fn["name"] as? String { entry.name += name }
                        if let args = fn["arguments"] as? String { entry.arguments += args }
                    }
                    toolAccum[idx] = entry
                }
            }

            if changed && Date().timeIntervalSince(lastEmit) >= emitInterval {
                lastEmit = Date()
                onUpdate(fullContent, fullReasoning)
            }
        }

        // Flush any partial non-tag tail
        if !pendingTag.isEmpty {
            if inThinkTag { fullReasoning += pendingTag } else { fullContent += pendingTag }
        }
        onUpdate(fullContent, fullReasoning)

        let end = Date()
        let ttft = (firstTokenAt ?? end).timeIntervalSince(start)
        let genTime = max(0.05, end.timeIntervalSince(firstTokenAt ?? start))
        let tokCount = completionTokens ?? max(0, approxTokens)
        let stats = tokCount > 0 ? GenerationStats(tokensPerSecond: Double(tokCount) / genTime, ttftSeconds: ttft, tokenCount: tokCount) : nil
        let sortedTools = toolAccum.keys.sorted().compactMap { toolAccum[$0] }
        return StreamTurnResult(content: fullContent, reasoning: fullReasoning, toolCalls: sortedTools, stats: stats)
    }
}
