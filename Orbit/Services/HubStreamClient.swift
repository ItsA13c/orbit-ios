import Foundation

final class HubStreamClient: @unchecked Sendable {
    private let session: URLSession

    private static let pathSegmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#%")
        return set
    }()

    private static func encodePathSegment(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? raw
    }

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 90
        config.timeoutIntervalForResource = 3600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        self.session = URLSession(configuration: config)
    }

    /// Subscribes to `GET /api/conversations/:id/stream`.
    /// Cancelling the enclosing Task only disconnects this local SSE reader;
    /// it NEVER cancels server-side generation.
    func subscribe(
        baseURL: String,
        token: String,
        conversationId: String,
        onEvent: @escaping @Sendable (StreamEventPayload) async -> Void
    ) async throws {
        let normalized = HubClient.normalizeBaseURL(baseURL)
        let encoded = Self.encodePathSegment(conversationId)
        guard let url = URL(string: "\(normalized)/api/conversations/\(encoded)/stream") else {
            throw HubError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.timeoutInterval = 90

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw HubError.invalidResponse("Invalid stream response.")
        }
        if http.statusCode == 401 {
            throw HubError.unauthorized("Session expired.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw HubError.httpError(http.statusCode, "Stream HTTP \(http.statusCode)")
        }

        let decoder = JSONDecoder()
        var lineBuffer = Data()
        var dataLines: [String] = []

        func flushEvent() async {
            guard !dataLines.isEmpty else { return }
            let joined = dataLines.joined(separator: "\n")
            dataLines.removeAll(keepingCapacity: true)
            guard let jsonData = joined.data(using: .utf8) else {
                NSLog("[OrbitStream] Failed to encode chat SSE payload as UTF-8")
                return
            }
            do {
                let evt = try decoder.decode(StreamEventPayload.self, from: jsonData)
                await onEvent(evt)
            } catch {
                NSLog("[OrbitStream] Failed to decode StreamEventPayload: %@ | payload: %@", String(describing: error), joined)
            }
        }

        for try await byte in bytes {
            try Task.checkCancellation()
            if byte == 0x0A { // \n
                if let last = lineBuffer.last, last == 0x0D { // strip \r
                    lineBuffer.removeLast()
                }
                if lineBuffer.isEmpty {
                    await flushEvent()
                } else if let line = String(data: lineBuffer, encoding: .utf8) {
                    if line.hasPrefix("data:") {
                        var payload = String(line.dropFirst(5))
                        if payload.hasPrefix(" ") { payload.removeFirst() }
                        dataLines.append(payload)
                    }
                }
                lineBuffer.removeAll(keepingCapacity: true)
            } else {
                lineBuffer.append(byte)
            }
        }

        // Flush any trailing line if stream closed without final blank line
        if !lineBuffer.isEmpty, let line = String(data: lineBuffer, encoding: .utf8), line.hasPrefix("data:") {
            var payload = String(line.dropFirst(5))
            if payload.hasPrefix(" ") { payload.removeFirst() }
            dataLines.append(payload)
        }
        await flushEvent()
    }

    /// Subscribes to `GET /api/code/runners/:runnerId/sessions/:sessionId/stream?afterSeq=...`.
    /// Cancelling the enclosing Task only disconnects this local SSE reader; the runner session keeps running.
    func subscribeCodeSession(
        baseURL: String,
        token: String,
        runnerId: String,
        sessionId: String,
        afterSeq: Int,
        onEvent: @escaping @Sendable (CodeRelayEnvelope) async -> Void
    ) async throws {
        let normalized = HubClient.normalizeBaseURL(baseURL)
        let rid = Self.encodePathSegment(runnerId)
        let sid = Self.encodePathSegment(sessionId)
        var urlString = "\(normalized)/api/code/runners/\(rid)/sessions/\(sid)/stream"
        if afterSeq > 0 {
            urlString += "?afterSeq=\(afterSeq)"
        }
        guard let url = URL(string: urlString) else {
            throw HubError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        if afterSeq > 0 {
            req.setValue("\(afterSeq)", forHTTPHeaderField: "Last-Event-ID")
        }
        req.timeoutInterval = 60

        let (bytes, response) = try await session.bytes(for: req)
        guard let http = response as? HTTPURLResponse else {
            throw HubError.invalidResponse("Invalid stream response.")
        }
        if http.statusCode == 401 {
            throw HubError.unauthorized("Session expired.")
        }
        guard (200...299).contains(http.statusCode) else {
            throw HubError.httpError(http.statusCode, "Code stream HTTP \(http.statusCode)")
        }

        let decoder = JSONDecoder()
        var lineBuffer = Data()
        var dataLines: [String] = []
        var lastEventId: Int? = nil

        func flushEvent() async {
            guard !dataLines.isEmpty else {
                lastEventId = nil
                return
            }
            let joined = dataLines.joined(separator: "\n")
            let eventId = lastEventId
            dataLines.removeAll(keepingCapacity: true)
            lastEventId = nil
            guard let jsonData = joined.data(using: .utf8) else {
                NSLog("[OrbitStream] Failed to encode code SSE payload as UTF-8")
                return
            }
            do {
                var evt = try decoder.decode(CodeRelayEnvelope.self, from: jsonData)
                guard !evt.type.isEmpty else {
                    NSLog("[OrbitStream] Dropped CodeRelayEnvelope with empty type | payload: %@", joined)
                    return
                }
                if evt.seq == nil, let eventId {
                    evt.seq = eventId
                }
                await onEvent(evt)
            } catch {
                NSLog("[OrbitStream] Failed to decode CodeRelayEnvelope: %@ | payload: %@", String(describing: error), joined)
            }
        }

        for try await byte in bytes {
            try Task.checkCancellation()
            if byte == 0x0A { // \n
                if let last = lineBuffer.last, last == 0x0D { // strip \r
                    lineBuffer.removeLast()
                }
                if lineBuffer.isEmpty {
                    await flushEvent()
                } else if let line = String(data: lineBuffer, encoding: .utf8) {
                    if line.hasPrefix(":") {
                        // SSE keepalive comment
                    } else if line.hasPrefix("id:") {
                        let idStr = line.dropFirst(3).trimmingCharacters(in: .whitespaces)
                        lastEventId = Int(idStr)
                    } else if line.hasPrefix("data:") {
                        var payload = String(line.dropFirst(5))
                        if payload.hasPrefix(" ") { payload.removeFirst() }
                        dataLines.append(payload)
                    }
                }
                lineBuffer.removeAll(keepingCapacity: true)
            } else {
                lineBuffer.append(byte)
            }
        }

        if !lineBuffer.isEmpty, let line = String(data: lineBuffer, encoding: .utf8), line.hasPrefix("data:") {
            var payload = String(line.dropFirst(5))
            if payload.hasPrefix(" ") { payload.removeFirst() }
            dataLines.append(payload)
        }
        await flushEvent()
    }
}
