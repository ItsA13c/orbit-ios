import Foundation

// MARK: - Approval Mode

enum ApprovalMode: String, Codable, CaseIterable, Identifiable, Equatable {
    case manual = "manual"
    case autoEdit = "auto-edit"
    case auto = "auto"
    case yolo = "yolo"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .manual: return "Manual"
        case .autoEdit: return "Auto-edit"
        case .auto: return "Auto"
        case .yolo: return "YOLO"
        }
    }

    var shortLabel: String {
        switch self {
        case .manual: return "MANUAL"
        case .autoEdit: return "EDIT"
        case .auto: return "AUTO"
        case .yolo: return "YOLO"
        }
    }

    var description: String {
        switch self {
        case .manual:
            return "Every edit and shell command pauses for your explicit approval."
        case .autoEdit:
            return "File edits apply automatically; shell commands ask before running."
        case .auto:
            return "Low-risk reads and edits run automatically; sensitive actions ask first."
        case .yolo:
            return "All commands and edits run without prompting on this device."
        }
    }

    static func parse(_ raw: String?) -> ApprovalMode? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else { return nil }
        return ApprovalMode(rawValue: raw)
    }

    init(from decoder: Decoder) throws {
        let raw = (try? decoder.singleValueContainer().decode(String.self)) ?? "auto"
        self = ApprovalMode.parse(raw) ?? .auto
    }
}

// MARK: - Flexible JSON helper

enum JSONValue: Codable, Equatable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let b = try? container.decode(Bool.self) {
            self = .bool(b)
        } else if let n = try? container.decode(Double.self) {
            self = .number(n)
        } else if let s = try? container.decode(String.self) {
            self = .string(s)
        } else if let arr = try? container.decode([JSONValue].self) {
            self = .array(arr)
        } else if let obj = try? container.decode([String: JSONValue].self) {
            self = .object(obj)
        } else {
            self = .null
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let s): try container.encode(s)
        case .number(let n): try container.encode(n)
        case .bool(let b): try container.encode(b)
        case .object(let o): try container.encode(o)
        case .array(let a): try container.encode(a)
        case .null: try container.encodeNil()
        }
    }

    var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    var doubleValue: Double? {
        if case .number(let n) = self { return n }
        return nil
    }

    var intValue: Int? {
        if case .number(let n) = self { return Int(n) }
        return nil
    }

    var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    var objectValue: [String: JSONValue]? {
        if case .object(let o) = self { return o }
        return nil
    }

    var arrayValue: [JSONValue]? {
        if case .array(let a) = self { return a }
        return nil
    }

    func prettyJSON() -> String {
        let obj = toAny()
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return stringValue ?? ""
        }
        return str
    }

    func toAny() -> Any {
        switch self {
        case .string(let s): return s
        case .number(let n): return n
        case .bool(let b): return b
        case .object(let o): return o.mapValues { $0.toAny() }
        case .array(let a): return a.map { $0.toAny() }
        case .null: return NSNull()
        }
    }

    static func from(any: Any?) -> JSONValue {
        guard let any else { return .null }
        if any is NSNull { return .null }
        if let b = any as? Bool { return .bool(b) }
        if let n = any as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return .bool(n.boolValue)
            }
            return .number(n.doubleValue)
        }
        if let s = any as? String { return .string(s) }
        if let arr = any as? [Any] { return .array(arr.map { from(any: $0) }) }
        if let dict = any as? [String: Any] { return .object(dict.mapValues { from(any: $0) }) }
        return .string(String(describing: any))
    }
}

// MARK: - Defensive decoding helpers

private func parseISODateMs(_ raw: String) -> Double? {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return nil }
    if let num = Double(trimmed) { return num }
    let withFrac = ISO8601DateFormatter()
    withFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = withFrac.date(from: trimmed) {
        return date.timeIntervalSince1970 * 1000
    }
    let standard = ISO8601DateFormatter()
    standard.formatOptions = [.withInternetDateTime]
    if let date = standard.date(from: trimmed) {
        return date.timeIntervalSince1970 * 1000
    }
    return nil
}

private extension KeyedDecodingContainer {
    func decodeLossyDouble(forKey key: Key) -> Double? {
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return d }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return Double(i) }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return parseISODateMs(s) }
        return nil
    }

    func decodeLossyInt(forKey key: Key) -> Int? {
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i }
        if let d = try? decodeIfPresent(Double.self, forKey: key) { return Int(d) }
        if let s = try? decodeIfPresent(String.self, forKey: key) { return Int(s) }
        return nil
    }

    func decodeLossyBool(forKey key: Key) -> Bool? {
        if let b = try? decodeIfPresent(Bool.self, forKey: key) { return b }
        if let i = try? decodeIfPresent(Int.self, forKey: key) { return i != 0 }
        return nil
    }
}

// MARK: - Runners & Sessions DTOs

struct CodeRunner: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var name: String
    var kind: String? = "runner"
    var platform: String? = nil
    var online: Bool = false
    var hostname: String? = nil
    var os: String? = nil
    var version: String? = nil
    var cwdRoots: [String] = []
    var activeSessions: Int = 0
    var connectedAt: Double? = nil
    var lastPingAt: Double? = nil
    var lastSeenAt: Double? = nil
    var createdAt: Double? = nil

    var osLabel: String {
        let raw = (os ?? platform ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? "runner" : raw
    }

    init(
        id: String,
        name: String,
        kind: String? = "runner",
        platform: String? = nil,
        online: Bool = false,
        hostname: String? = nil,
        os: String? = nil,
        version: String? = nil,
        cwdRoots: [String] = [],
        activeSessions: Int = 0,
        connectedAt: Double? = nil,
        lastPingAt: Double? = nil,
        lastSeenAt: Double? = nil,
        createdAt: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.platform = platform
        self.online = online
        self.hostname = hostname
        self.os = os
        self.version = version
        self.cwdRoots = cwdRoots
        self.activeSessions = activeSessions
        self.connectedAt = connectedAt
        self.lastPingAt = lastPingAt
        self.lastSeenAt = lastSeenAt
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey {
        case id, name, kind, platform, online, hostname, os, version
        case cwdRoots, activeSessions, connectedAt, lastPingAt, lastSeenAt, createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        let decodedHostname = try? c.decodeIfPresent(String.self, forKey: .hostname)
        hostname = decodedHostname
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? decodedHostname ?? "Runner"
        kind = (try? c.decodeIfPresent(String.self, forKey: .kind)) ?? "runner"
        platform = try? c.decodeIfPresent(String.self, forKey: .platform)
        online = c.decodeLossyBool(forKey: .online) ?? false
        os = try? c.decodeIfPresent(String.self, forKey: .os)
        version = try? c.decodeIfPresent(String.self, forKey: .version)
        cwdRoots = (try? c.decodeIfPresent([String].self, forKey: .cwdRoots)) ?? []
        activeSessions = c.decodeLossyInt(forKey: .activeSessions) ?? 0
        connectedAt = c.decodeLossyDouble(forKey: .connectedAt)
        lastPingAt = c.decodeLossyDouble(forKey: .lastPingAt)
        lastSeenAt = c.decodeLossyDouble(forKey: .lastSeenAt)
        createdAt = c.decodeLossyDouble(forKey: .createdAt)
    }
}

struct CodeRunnersResponse: Codable {
    var runners: [CodeRunner] = []

    enum CodingKeys: String, CodingKey {
        case runners
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runners = (try? c.decodeIfPresent([CodeRunner].self, forKey: .runners)) ?? []
    }
}

struct CodeSessionSummary: Identifiable, Codable, Equatable, Hashable {
    var id: String
    var title: String? = nil
    var cwd: String? = nil
    var repo: String? = nil
    var model: String? = nil
    var approvalMode: ApprovalMode? = nil
    var status: String? = nil
    var active: Bool? = nil
    var updatedAt: Double? = nil
    var createdAt: Double? = nil
    var messageCount: Int? = nil
    var hasPendingApproval: Bool? = nil

    var displayTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return t
        }
        return "New session"
    }

    var isLive: Bool {
        if active == true { return true }
        let s = (status ?? "").lowercased()
        return s == "running" || s == "active" || s == "live"
    }

    var isAwaitingApproval: Bool {
        if hasPendingApproval == true { return true }
        let s = (status ?? "").lowercased()
        return s == "approval" || s == "awaiting_approval" || s == "pending"
    }

    init(
        id: String,
        title: String? = nil,
        cwd: String? = nil,
        repo: String? = nil,
        model: String? = nil,
        approvalMode: ApprovalMode? = nil,
        status: String? = nil,
        active: Bool? = nil,
        updatedAt: Double? = nil,
        createdAt: Double? = nil,
        messageCount: Int? = nil,
        hasPendingApproval: Bool? = nil
    ) {
        self.id = id
        self.title = title
        self.cwd = cwd
        self.repo = repo
        self.model = model
        self.approvalMode = approvalMode
        self.status = status
        self.active = active
        self.updatedAt = updatedAt
        self.createdAt = createdAt
        self.messageCount = messageCount
        self.hasPendingApproval = hasPendingApproval
    }

    enum CodingKeys: String, CodingKey {
        case id, sessionId, title, cwd, repo, model, approvalMode
        case status, active, updatedAt, createdAt, messageCount, hasPendingApproval
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let primaryId = try? c.decodeIfPresent(String.self, forKey: .id)
        let fallbackId = try? c.decodeIfPresent(String.self, forKey: .sessionId)
        id = primaryId ?? fallbackId ?? UUID().uuidString
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
        repo = try? c.decodeIfPresent(String.self, forKey: .repo)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
        approvalMode = ApprovalMode.parse(try? c.decodeIfPresent(String.self, forKey: .approvalMode))
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        active = c.decodeLossyBool(forKey: .active)
        updatedAt = c.decodeLossyDouble(forKey: .updatedAt)
        createdAt = c.decodeLossyDouble(forKey: .createdAt)
        messageCount = c.decodeLossyInt(forKey: .messageCount)
        hasPendingApproval = c.decodeLossyBool(forKey: .hasPendingApproval)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(title, forKey: .title)
        try c.encodeIfPresent(cwd, forKey: .cwd)
        try c.encodeIfPresent(repo, forKey: .repo)
        try c.encodeIfPresent(model, forKey: .model)
        try c.encodeIfPresent(approvalMode?.rawValue, forKey: .approvalMode)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encodeIfPresent(active, forKey: .active)
        try c.encodeIfPresent(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(createdAt, forKey: .createdAt)
        try c.encodeIfPresent(messageCount, forKey: .messageCount)
        try c.encodeIfPresent(hasPendingApproval, forKey: .hasPendingApproval)
    }
}

struct CodeSessionsResponse: Codable {
    var runnerId: String? = nil
    var sessions: [CodeSessionSummary] = []

    enum CodingKeys: String, CodingKey {
        case runnerId, sessions
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        runnerId = try? c.decodeIfPresent(String.self, forKey: .runnerId)
        sessions = (try? c.decodeIfPresent([CodeSessionSummary].self, forKey: .sessions)) ?? []
    }
}

struct CodeSessionCreateResponse: Codable {
    var ok: Bool? = nil
    var runnerId: String? = nil
    var sessionId: String? = nil
    var id: String? = nil
    var cwd: String? = nil
    var model: String? = nil
    var approvalMode: ApprovalMode? = nil

    var resolvedSessionId: String? {
        sessionId ?? id
    }

    enum CodingKeys: String, CodingKey {
        case ok, runnerId, sessionId, id, cwd, model, approvalMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ok = c.decodeLossyBool(forKey: .ok)
        runnerId = try? c.decodeIfPresent(String.self, forKey: .runnerId)
        sessionId = try? c.decodeIfPresent(String.self, forKey: .sessionId)
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        cwd = try? c.decodeIfPresent(String.self, forKey: .cwd)
        model = try? c.decodeIfPresent(String.self, forKey: .model)
        approvalMode = ApprovalMode.parse(try? c.decodeIfPresent(String.self, forKey: .approvalMode))
    }
}

// MARK: - UI Requests (Approvals, Inputs, Selects)

struct CodeUiCheck: Codable, Equatable, Hashable {
    var label: String
    var detail: String
    var status: String? = nil
    var latencyMs: Double? = nil

    init(label: String, detail: String, status: String? = nil, latencyMs: Double? = nil) {
        self.label = label
        self.detail = detail
        self.status = status
        self.latencyMs = latencyMs
    }

    enum CodingKeys: String, CodingKey {
        case label, detail, status, latencyMs
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        label = (try? c.decodeIfPresent(String.self, forKey: .label)) ?? "Check"
        detail = (try? c.decodeIfPresent(String.self, forKey: .detail)) ?? ""
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        latencyMs = c.decodeLossyDouble(forKey: .latencyMs)
    }
}

struct CodeUiResolution: Codable, Equatable {
    var confirmed: Bool? = nil
    var value: String? = nil
    var cancelled: Bool? = nil
    var resolvedBy: String? = nil
    var resolvedAt: Double? = nil

    var isDenied: Bool {
        cancelled == true || confirmed == false
    }

    var summaryLabel: String {
        if let v = value, !v.isEmpty {
            return "Selected: \(v)"
        }
        return isDenied ? "Denied" : "Approved"
    }

    init(
        confirmed: Bool? = nil,
        value: String? = nil,
        cancelled: Bool? = nil,
        resolvedBy: String? = nil,
        resolvedAt: Double? = nil
    ) {
        self.confirmed = confirmed
        self.value = value
        self.cancelled = cancelled
        self.resolvedBy = resolvedBy
        self.resolvedAt = resolvedAt
    }

    enum CodingKeys: String, CodingKey {
        case confirmed, value, cancelled, resolvedBy, resolvedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        confirmed = c.decodeLossyBool(forKey: .confirmed)
        value = try? c.decodeIfPresent(String.self, forKey: .value)
        cancelled = c.decodeLossyBool(forKey: .cancelled)
        resolvedBy = try? c.decodeIfPresent(String.self, forKey: .resolvedBy)
        resolvedAt = c.decodeLossyDouble(forKey: .resolvedAt)
    }
}

struct CodeUiRequestPayload: Codable, Equatable {
    var requestId: String? = nil
    var method: String? = nil
    var title: String? = nil
    var message: String? = nil
    var command: String? = nil
    var tool: String? = nil
    var risk: String? = nil
    var options: [String]? = nil
    var placeholder: String? = nil
    var diff: String? = nil
    var checks: [CodeUiCheck]? = nil

    var displayTitle: String {
        if let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
            return t
        }
        switch method?.lowercased() {
        case "select": return "Choose an option"
        case "input": return "Input requested"
        default:
            if let cmd = command, !cmd.isEmpty { return "Run shell cmd?" }
            return "Approval required"
        }
    }

    var isInput: Bool {
        method?.lowercased() == "input"
    }

    var isSelect: Bool {
        if let opts = options, !opts.isEmpty { return true }
        return method?.lowercased() == "select"
    }

    var riskBadgeText: String? {
        if let chk = checks?.first {
            if let ms = chk.latencyMs {
                let formatted = ms < 1 ? String(format: "%.1fms", ms) : "\(Int(ms.rounded()))ms"
                return "\(formatted) · \(chk.detail)"
            }
            return chk.detail.isEmpty ? chk.label : chk.detail
        }
        if let r = risk?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
            return r.uppercased()
        }
        if let tool = tool?.trimmingCharacters(in: .whitespacesAndNewlines), !tool.isEmpty {
            return tool
        }
        return nil
    }

    var isHighRisk: Bool {
        let r = (risk ?? "").lowercased()
        if r == "high" || r == "critical" || r == "danger" || r == "warn" || r == "warning" {
            return true
        }
        if let chk = checks?.first {
            let s = (chk.status ?? "").lowercased()
            if s == "warn" || s == "warning" || s == "block" || s == "deny" {
                return true
            }
        }
        if let cmd = command?.lowercased(), cmd.contains("rm -rf") || cmd.contains("sudo ") || cmd.contains("git push --force") {
            return true
        }
        return false
    }

    init(
        requestId: String? = nil,
        method: String? = nil,
        title: String? = nil,
        message: String? = nil,
        command: String? = nil,
        tool: String? = nil,
        risk: String? = nil,
        options: [String]? = nil,
        placeholder: String? = nil,
        diff: String? = nil,
        checks: [CodeUiCheck]? = nil
    ) {
        self.requestId = requestId
        self.method = method
        self.title = title
        self.message = message
        self.command = command
        self.tool = tool
        self.risk = risk
        self.options = options
        self.placeholder = placeholder
        self.diff = diff
        self.checks = checks
    }

    enum CodingKeys: String, CodingKey {
        case requestId, method, title, message, command, tool, risk, options, placeholder, diff, checks
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        requestId = try? c.decodeIfPresent(String.self, forKey: .requestId)
        method = try? c.decodeIfPresent(String.self, forKey: .method)
        title = try? c.decodeIfPresent(String.self, forKey: .title)
        message = try? c.decodeIfPresent(String.self, forKey: .message)
        command = try? c.decodeIfPresent(String.self, forKey: .command)
        tool = try? c.decodeIfPresent(String.self, forKey: .tool)
        risk = try? c.decodeIfPresent(String.self, forKey: .risk)
        options = try? c.decodeIfPresent([String].self, forKey: .options)
        placeholder = try? c.decodeIfPresent(String.self, forKey: .placeholder)
        diff = try? c.decodeIfPresent(String.self, forKey: .diff)
        checks = try? c.decodeIfPresent([CodeUiCheck].self, forKey: .checks)
    }

    static func from(jsonObject dict: [String: JSONValue]) -> CodeUiRequestPayload {
        let options = dict["options"]?.arrayValue?.compactMap { $0.stringValue }
        var checks: [CodeUiCheck]? = nil
        if let arr = dict["checks"]?.arrayValue {
            checks = arr.compactMap { item -> CodeUiCheck? in
                guard let o = item.objectValue else { return nil }
                return CodeUiCheck(
                    label: o["label"]?.stringValue ?? "Check",
                    detail: o["detail"]?.stringValue ?? "",
                    status: o["status"]?.stringValue,
                    latencyMs: o["latencyMs"]?.doubleValue
                )
            }
        }
        return CodeUiRequestPayload(
            requestId: dict["requestId"]?.stringValue,
            method: dict["method"]?.stringValue,
            title: dict["title"]?.stringValue,
            message: dict["message"]?.stringValue,
            command: dict["command"]?.stringValue,
            tool: dict["tool"]?.stringValue,
            risk: dict["risk"]?.stringValue,
            options: options,
            placeholder: dict["placeholder"]?.stringValue,
            diff: dict["diff"]?.stringValue,
            checks: checks
        )
    }
}

struct CodeUiRequest: Identifiable, Codable, Equatable {
    var id: String { requestId }
    var requestId: String
    var runnerId: String
    var sessionId: String
    var payload: CodeUiRequestPayload
    var ts: Double
    var resolved: Bool = false
    var resolution: CodeUiResolution? = nil

    init(
        requestId: String,
        runnerId: String,
        sessionId: String,
        payload: CodeUiRequestPayload,
        ts: Double = Date().timeIntervalSince1970 * 1000,
        resolved: Bool = false,
        resolution: CodeUiResolution? = nil
    ) {
        self.requestId = requestId
        self.runnerId = runnerId
        self.sessionId = sessionId
        self.payload = payload
        self.ts = ts
        self.resolved = resolved
        self.resolution = resolution
    }

    enum CodingKeys: String, CodingKey {
        case requestId, runnerId, sessionId, payload, ts, resolved, resolution
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedReqId = try? c.decodeIfPresent(String.self, forKey: .requestId)
        let decodedPayload = (try? c.decodeIfPresent(CodeUiRequestPayload.self, forKey: .payload)) ?? CodeUiRequestPayload()
        requestId = decodedReqId ?? decodedPayload.requestId ?? UUID().uuidString
        runnerId = (try? c.decodeIfPresent(String.self, forKey: .runnerId)) ?? ""
        sessionId = (try? c.decodeIfPresent(String.self, forKey: .sessionId)) ?? ""
        payload = decodedPayload
        ts = c.decodeLossyDouble(forKey: .ts) ?? Date().timeIntervalSince1970 * 1000
        resolved = c.decodeLossyBool(forKey: .resolved) ?? false
        resolution = try? c.decodeIfPresent(CodeUiResolution.self, forKey: .resolution)
    }
}

// MARK: - Relay Envelope

struct CodeRelayEnvelope: Codable, Sendable {
    var v: Int? = 1
    var type: String
    var id: String? = nil
    var runnerId: String? = nil
    var sessionId: String? = nil
    var seq: Int? = nil
    var ts: Double? = nil
    var payload: [String: JSONValue]? = nil

    enum CodingKeys: String, CodingKey {
        case v, type, id, runnerId, sessionId, seq, ts, payload
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        v = c.decodeLossyInt(forKey: .v)
        type = (try? c.decodeIfPresent(String.self, forKey: .type)) ?? ""
        id = try? c.decodeIfPresent(String.self, forKey: .id)
        runnerId = try? c.decodeIfPresent(String.self, forKey: .runnerId)
        sessionId = try? c.decodeIfPresent(String.self, forKey: .sessionId)
        seq = c.decodeLossyInt(forKey: .seq)
        ts = c.decodeLossyDouble(forKey: .ts)
        payload = try? c.decodeIfPresent([String: JSONValue].self, forKey: .payload)
    }
}

// MARK: - Session Detail Response

struct CodeSessionDetailResponse {
    var runnerId: String
    var sessionId: String
    var model: String?
    var approvalMode: ApprovalMode
    var pendingUiRequests: [CodeUiRequest]
    var lastSeq: Int
    var online: Bool
    var transcript: [CodeTranscriptItem]
}

// MARK: - Transcript Items

enum CodeTranscriptItem: Identifiable, Equatable {
    case user(id: String, text: String, ts: Double)
    case assistant(id: String, text: String, reasoning: String?, streaming: Bool, ts: Double)
    case tool(CodeToolStep)
    case diff(CodeDiffItem)
    case uiResolved(id: String, title: String, command: String?, resolution: CodeUiResolution, ts: Double)
    case note(id: String, text: String, isError: Bool, ts: Double)

    var id: String {
        switch self {
        case .user(let id, _, _): return "u_\(id)"
        case .assistant(let id, _, _, _, _): return "a_\(id)"
        case .tool(let t): return "t_\(t.id)"
        case .diff(let d): return "d_\(d.id)"
        case .uiResolved(let id, _, _, _, _): return "ur_\(id)"
        case .note(let id, _, _, _): return "n_\(id)"
        }
    }
}

struct CodeToolStep: Identifiable, Equatable {
    var id: String
    var name: String
    var summary: String
    var args: String? = nil
    var output: String? = nil
    var diff: String? = nil
    var durationMs: Int? = nil
    var isError: Bool = false
    var running: Bool = false
    var ts: Double = Date().timeIntervalSince1970 * 1000

    var shortVerb: String {
        let low = name.lowercased()
        if low.contains("read") || low.contains("cat") || low.contains("view") { return "read" }
        if low.contains("edit") || low.contains("write") || low.contains("patch") { return "edit" }
        if low.contains("bash") || low.contains("exec") || low.contains("run") || low.contains("shell") { return "exec" }
        if low.contains("search") || low.contains("grep") || low.contains("find") || low.contains("glob") { return "find" }
        return name
    }

    var verbKind: CodeToolVerbKind {
        let low = name.lowercased()
        if low.contains("edit") || low.contains("write") || low.contains("patch") { return .edit }
        if low.contains("bash") || low.contains("exec") || low.contains("run") || low.contains("shell") { return .exec }
        return .read
    }
}

enum CodeToolVerbKind {
    case read, edit, exec
}

struct CodeDiffItem: Identifiable, Equatable {
    var id: String
    var file: String?
    var diff: String
    var ts: Double

    var parsed: ParsedDiff {
        DiffParser.parse(diff, fallbackFile: file)
    }
}

// MARK: - Unified Diff Parser

enum DiffLineKind: Equatable {
    case hunk, meta, add, del, ctx
}

struct DiffLine: Identifiable, Equatable {
    let id: Int
    let kind: DiffLineKind
    let text: String
    let sign: String
    let lineNumber: String
}

struct ParsedDiff: Equatable {
    let file: String
    let additions: Int
    let deletions: Int
    let lines: [DiffLine]
}

enum DiffParser {
    static func looksLikeDiff(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        if lines.contains(where: { $0.hasPrefix("@@ ") || $0.hasPrefix("diff --git ") }) {
            return true
        }
        var add = 0
        var del = 0
        for l in lines {
            if l.hasPrefix("+") && !l.hasPrefix("+++") { add += 1 }
            if l.hasPrefix("-") && !l.hasPrefix("---") { del += 1 }
        }
        return add > 0 && del > 0 && (add + del >= 2)
    }

    static func parse(_ diff: String, fallbackFile: String? = nil) -> ParsedDiff {
        let rawLines = diff.components(separatedBy: "\n")
        var add = 0
        var del = 0
        var detectedFile: String? = nil
        var oldLn = 0
        var newLn = 0
        var parsedLines: [DiffLine] = []
        parsedLines.reserveCapacity(rawLines.count)

        for (idx, raw) in rawLines.enumerated() {
            if raw.hasPrefix("@@") {
                if let range = raw.range(of: #"@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@"#, options: .regularExpression) {
                    let header = String(raw[range])
                    let parts = header.split(separator: " ")
                    if parts.count >= 3 {
                        oldLn = Int(parts[1].dropFirst().split(separator: ",").first ?? "") ?? 0
                        newLn = Int(parts[2].dropFirst().split(separator: ",").first ?? "") ?? 0
                    }
                }
                parsedLines.append(DiffLine(id: idx, kind: .hunk, text: raw, sign: "", lineNumber: ""))
            } else if raw.hasPrefix("+++ b/") {
                detectedFile = String(raw.dropFirst(6)).trimmingCharacters(in: .whitespaces)
                parsedLines.append(DiffLine(id: idx, kind: .meta, text: raw, sign: "", lineNumber: ""))
            } else if raw.hasPrefix("+++ ") && !raw.contains("/dev/null") {
                detectedFile = String(raw.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                parsedLines.append(DiffLine(id: idx, kind: .meta, text: raw, sign: "", lineNumber: ""))
            } else if raw.hasPrefix("diff --git") || raw.hasPrefix("index ") || raw.hasPrefix("---") {
                parsedLines.append(DiffLine(id: idx, kind: .meta, text: raw, sign: "", lineNumber: ""))
            } else if raw.hasPrefix("+") {
                add += 1
                let ln = newLn > 0 ? "\(newLn)" : ""
                if newLn > 0 { newLn += 1 }
                parsedLines.append(DiffLine(id: idx, kind: .add, text: String(raw.dropFirst()), sign: "+", lineNumber: ln))
            } else if raw.hasPrefix("-") {
                del += 1
                let ln = oldLn > 0 ? "\(oldLn)" : ""
                if oldLn > 0 { oldLn += 1 }
                parsedLines.append(DiffLine(id: idx, kind: .del, text: String(raw.dropFirst()), sign: "−", lineNumber: ln))
            } else {
                let ln = newLn > 0 ? "\(newLn)" : (oldLn > 0 ? "\(oldLn)" : "")
                if oldLn > 0 { oldLn += 1 }
                if newLn > 0 { newLn += 1 }
                let text = raw.hasPrefix(" ") ? String(raw.dropFirst()) : raw
                parsedLines.append(DiffLine(id: idx, kind: .ctx, text: text, sign: " ", lineNumber: ln))
            }
        }

        let resolvedFile = (fallbackFile?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? detectedFile
            ?? "patch.diff"
        return ParsedDiff(file: resolvedFile, additions: add, deletions: del, lines: parsedLines)
    }
}

// MARK: - History Normalizer

enum CodeHistoryNormalizer {
    static func parseSessionDetailResponse(data: Data, runnerId: String, sessionId: String) throws -> CodeSessionDetailResponse {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HubError.invalidResponse("Unexpected session history format.")
        }

        let rawList = (root["messages"] as? [Any])
            ?? (root["entries"] as? [Any])
            ?? (root["history"] as? [Any])
            ?? []

        var items: [CodeTranscriptItem] = []
        var toolIndexById: [String: Int] = [:]
        var seenIds = Set<String>()
        for (idx, raw) in rawList.enumerated() {
            for parsed in normalizeItem(raw, index: idx) {
                switch parsed {
                case .tool(let step):
                    if let existingIdx = toolIndexById[step.id],
                       case .tool(var existing) = items[existingIdx] {
                        // Merge toolResult into its matching toolCall without creating duplicate IDs.
                        existing.running = false
                        if let output = step.output, !output.isEmpty { existing.output = output }
                        if let diff = step.diff, !diff.isEmpty { existing.diff = diff }
                        if let dur = step.durationMs { existing.durationMs = dur }
                        if step.isError { existing.isError = true }
                        if let args = step.args, !args.isEmpty, (existing.args?.isEmpty ?? true) {
                            existing.args = args
                        }
                        if existing.summary.isEmpty || existing.summary == existing.name {
                            if !step.summary.isEmpty && step.summary != step.name {
                                existing.summary = step.summary
                            }
                        }
                        items[existingIdx] = .tool(existing)
                    } else {
                        var uniqueStep = step
                        if seenIds.contains(uniqueStep.id) {
                            uniqueStep = CodeToolStep(
                                id: "\(uniqueStep.id)_\(idx)",
                                name: uniqueStep.name,
                                summary: uniqueStep.summary,
                                args: uniqueStep.args,
                                output: uniqueStep.output,
                                diff: uniqueStep.diff,
                                durationMs: uniqueStep.durationMs,
                                isError: uniqueStep.isError,
                                running: uniqueStep.running,
                                ts: uniqueStep.ts
                            )
                        }
                        seenIds.insert(uniqueStep.id)
                        toolIndexById[uniqueStep.id] = items.count
                        items.append(.tool(uniqueStep))
                    }
                case .assistant(_, let text, let reasoning, _, _):
                    if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                       (reasoning?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) {
                        continue
                    }
                    if !seenIds.contains(parsed.id) {
                        seenIds.insert(parsed.id)
                        items.append(parsed)
                    }
                default:
                    if !seenIds.contains(parsed.id) {
                        seenIds.insert(parsed.id)
                        items.append(parsed)
                    }
                }
            }
        }

        var pendingUi: [CodeUiRequest] = []
        if let uiArray = root["pendingUiRequests"] as? [[String: Any]] {
            let decoder = JSONDecoder()
            for uiObj in uiArray {
                if let uiData = try? JSONSerialization.data(withJSONObject: uiObj),
                   let decoded = try? decoder.decode(CodeUiRequest.self, from: uiData),
                   !decoded.resolved {
                    pendingUi.append(decoded)
                }
            }
        }

        let mode = ApprovalMode.parse(root["approvalMode"] as? String) ?? .auto
        let model = root["model"] as? String
        let lastSeq = (root["lastSeq"] as? NSNumber)?.intValue ?? 0
        let online = (root["online"] as? Bool) ?? false

        return CodeSessionDetailResponse(
            runnerId: (root["runnerId"] as? String) ?? runnerId,
            sessionId: (root["sessionId"] as? String) ?? sessionId,
            model: model,
            approvalMode: mode,
            pendingUiRequests: pendingUi,
            lastSeq: lastSeq,
            online: online,
            transcript: items
        )
    }

    static func extractText(from value: Any?) -> String {
        if let s = value as? String { return s }
        if let arr = value as? [Any] {
            return arr.compactMap { part -> String? in
                if let s = part as? String { return s }
                if let obj = part as? [String: Any], let t = obj["text"] as? String { return t }
                return nil
            }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        }
        return ""
    }

    static func extractText(from json: JSONValue?) -> String {
        guard let json else { return "" }
        return extractText(from: json.toAny())
    }

    static func extractReasoning(from value: Any?) -> String? {
        guard let arr = value as? [Any] else { return nil }
        let parts = arr.compactMap { part -> String? in
            guard let obj = part as? [String: Any],
                  let type = obj["type"] as? String,
                  type == "thinking" || type == "reasoning" else { return nil }
            return (obj["thinking"] as? String) ?? (obj["text"] as? String)
        }
        let joined = parts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
    }

    static func extractToolSummary(name: String, args: Any?) -> String {
        if let dict = args as? [String: Any] {
            if let cmd = dict["command"] as? String, !cmd.isEmpty { return cmd }
            if let p = dict["path"] as? String, !p.isEmpty { return CodePathHelpers.shortPath(p) }
            if let p = dict["file_path"] as? String, !p.isEmpty { return CodePathHelpers.shortPath(p) }
            if let p = dict["file"] as? String, !p.isEmpty { return CodePathHelpers.shortPath(p) }
            if let q = dict["query"] as? String, !q.isEmpty { return q }
        }
        return name
    }

    private static func parseTimestampMs(_ value: Any?) -> Double? {
        if value == nil || value is Bool { return nil }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return parseISODateMs(s) }
        return nil
    }

    static func normalizeItem(_ raw: Any, index: Int) -> [CodeTranscriptItem] {
        guard let rec = raw as? [String: Any] else { return [] }
        let ts = parseTimestampMs(rec["ts"])
            ?? parseTimestampMs(rec["timestamp"])
            ?? parseTimestampMs(rec["createdAt"])
            ?? Date().timeIntervalSince1970 * 1000
        let baseId = (rec["id"] as? String) ?? "hist_\(index)"

        // Pi JSONL wrapper: { type: "message", message: { role, content, ... } }
        let msg: [String: Any]
        if (rec["type"] as? String) == "message", let inner = rec["message"] as? [String: Any] {
            msg = inner
        } else {
            msg = rec
        }

        let role = (msg["role"] as? String) ?? (rec["role"] as? String)

        if role == "user" {
            let text = extractText(from: msg["content"] ?? msg["text"] ?? msg["message"])
            return text.isEmpty ? [] : [.user(id: baseId, text: text, ts: ts)]
        }

        if role == "assistant" {
            var items: [CodeTranscriptItem] = []
            let reasoning = extractReasoning(from: msg["content"])
            let text = extractText(from: msg["content"] ?? msg["text"] ?? msg["message"])
            if !text.isEmpty || reasoning != nil {
                items.append(.assistant(id: baseId, text: text, reasoning: reasoning, streaming: false, ts: ts))
            }
            if let contentArr = msg["content"] as? [Any] {
                for (pIdx, part) in contentArr.enumerated() {
                    guard let p = part as? [String: Any],
                          let type = p["type"] as? String,
                          type == "toolCall" || type == "tool_use" else { continue }
                    let name = (p["name"] as? String) ?? "tool"
                    let argsObj = p["arguments"] ?? p["input"]
                    let argsStr: String?
                    if let s = argsObj as? String {
                        argsStr = s
                    } else if let obj = argsObj, JSONSerialization.isValidJSONObject(obj),
                              let d = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
                        argsStr = String(data: d, encoding: .utf8)
                    } else {
                        argsStr = nil
                    }
                    let summary = extractToolSummary(name: name, args: argsObj)
                    let tcId = (p["id"] as? String) ?? "\(baseId)_tc_\(pIdx)"
                    items.append(.tool(CodeToolStep(
                        id: tcId,
                        name: name,
                        summary: summary,
                        args: argsStr,
                        ts: ts
                    )))
                }
            }
            return items
        }

        if role == "toolResult" || role == "tool" {
            let name = (msg["toolName"] as? String) ?? (msg["name"] as? String) ?? "tool"
            let output = extractText(from: msg["content"] ?? msg["output"] ?? msg["result"])
            let explicitDiff = msg["diff"] as? String
            let diff = explicitDiff ?? (DiffParser.looksLikeDiff(output) ? output : nil)
            let tcId = (msg["toolCallId"] as? String) ?? baseId
            let summary = (msg["summary"] as? String) ?? name
            let isErr = (msg["isError"] as? Bool) ?? (msg["error"] != nil)
            let dur = (msg["durationMs"] as? NSNumber)?.intValue
            return [.tool(CodeToolStep(
                id: tcId,
                name: name,
                summary: summary,
                output: output.isEmpty ? nil : output,
                diff: diff,
                durationMs: dur,
                isError: isErr,
                running: false,
                ts: ts
            ))]
        }

        if (rec["type"] as? String) == "tool" {
            let name = (rec["name"] as? String) ?? "tool"
            let output = rec["output"] as? String
            let explicitDiff = rec["diff"] as? String
            let diff = explicitDiff ?? (output.flatMap { DiffParser.looksLikeDiff($0) ? $0 : nil })
            let dur = (rec["durationMs"] as? NSNumber)?.intValue
            return [.tool(CodeToolStep(
                id: baseId,
                name: name,
                summary: (rec["summary"] as? String) ?? name,
                args: rec["args"] as? String,
                output: output,
                diff: diff,
                durationMs: dur,
                isError: (rec["isError"] as? Bool) ?? false,
                running: false,
                ts: ts
            ))]
        }

        if (rec["type"] as? String) == "diff", let diffStr = rec["diff"] as? String, !diffStr.isEmpty {
            return [.diff(CodeDiffItem(id: baseId, file: rec["file"] as? String, diff: diffStr, ts: ts))]
        }

        return []
    }
}

// MARK: - Path & Time Helpers

enum CodePathHelpers {
    static func shortPath(_ path: String?) -> String {
        guard let p = path?.trimmingCharacters(in: .whitespacesAndNewlines), !p.isEmpty else { return "~" }
        var out = p
        if let range = out.range(of: #"^/home/[^/]+"#, options: .regularExpression) {
            out.replaceSubrange(range, with: "~")
        } else if let range = out.range(of: #"^/Users/[^/]+"#, options: .regularExpression) {
            out.replaceSubrange(range, with: "~")
        }
        return out
    }

    static func repoLabel(repo: String?, cwd: String?) -> String {
        if let r = repo?.trimmingCharacters(in: .whitespacesAndNewlines), !r.isEmpty {
            return r
        }
        guard let cwd = cwd?.trimmingCharacters(in: .whitespacesAndNewlines), !cwd.isEmpty else {
            return "local workspace"
        }
        let cleaned = cwd.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let parts = cleaned.split(separator: "/").map(String.init)
        if parts.count >= 2 {
            return parts.suffix(2).joined(separator: "/")
        }
        return cwd
    }

    static func relativeTime(from timestampMs: Double?) -> String {
        guard let ts = timestampMs, ts > 0 else { return "never" }
        let nowMs = Date().timeIntervalSince1970 * 1000
        let sec = max(0, Int((nowMs - ts) / 1000))
        if sec < 45 { return "just now" }
        let min = sec / 60
        if min < 60 { return "\(min)m ago" }
        let hr = min / 60
        if hr < 24 { return "\(hr)h ago" }
        let day = hr / 24
        if day == 1 { return "yesterday" }
        return "\(day)d ago"
    }
}
