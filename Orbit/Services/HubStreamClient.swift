import Foundation

final class HubStreamClient: @unchecked Sendable {
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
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
        onEvent: @escaping @Sendable (StreamEventPayload) -> Void
    ) async throws {
        let normalized = HubClient.normalizeBaseURL(baseURL)
        let encoded = conversationId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? conversationId
        guard let url = URL(string: "\(normalized)/api/conversations/\(encoded)/stream") else {
            throw HubError.invalidURL
        }

        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.timeoutInterval = 3600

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

        func flushEvent() {
            guard !dataLines.isEmpty else { return }
            let joined = dataLines.joined(separator: "\n")
            dataLines.removeAll(keepingCapacity: true)
            guard let jsonData = joined.data(using: .utf8),
                  let evt = try? decoder.decode(StreamEventPayload.self, from: jsonData) else {
                return
            }
            onEvent(evt)
        }

        for try await byte in bytes {
            try Task.checkCancellation()
            if byte == 0x0A { // \n
                if let last = lineBuffer.last, last == 0x0D { // strip \r
                    lineBuffer.removeLast()
                }
                if lineBuffer.isEmpty {
                    flushEvent()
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
        flushEvent()
    }
}
