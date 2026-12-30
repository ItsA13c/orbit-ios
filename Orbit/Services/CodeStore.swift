import Foundation
import SwiftUI

@MainActor
final class CodeStore: ObservableObject {
    // Connection (mirrored from AppStore)
    private var baseURL: String = ""
    private var token: String? = nil
    private var hub = HubClient()
    private let streamClient = HubStreamClient()
    var isDemoMode: Bool = false
    var onUnauthorized: (() -> Void)?

    // Runners & Sessions
    @Published var runners: [CodeRunner] = []
    @Published var isLoadingRunners = false
    @Published var selectedRunnerId: String? = nil
    @Published var sessions: [CodeSessionSummary] = []
    @Published var isLoadingSessions = false
    @Published var selectedSessionId: String? = nil

    // Live session state
    @Published var transcript: [CodeTranscriptItem] = []
    @Published var pendingUiRequests: [CodeUiRequest] = []
    @Published var submittingRequestId: String? = nil
    var isSubmittingUi: Bool { submittingRequestId != nil }
    @Published var approvalMode: ApprovalMode = .auto
    @Published var activeModel: String? = nil
    @Published var isStreaming = false
    @Published var isLoadingSession = false
    @Published var streamOnline = false
    @Published var errorMessage: String? = nil
    @Published var statusToast: String? = nil
    @Published var activeDiffSheet: CodeDiffSheetTarget? = nil
    @Published var showNewSessionSheet = false

    // Background polling & SSE
    private var pollTask: Task<Void, Never>?
    private var loadSessionTask: Task<Void, Never>?
    private var streamTask: Task<Void, Never>?
    private var lastSeq: Int = 0
    private var appIsActive = true
    private var pendingAssistantDelta = ""
    private var pendingReasoningDelta = ""
    private var flushTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var demoSessionsByRunner: [String: [CodeSessionSummary]] = [:]

    var onlineRunnerCount: Int {
        runners.filter { $0.online }.count
    }

    var selectedRunner: CodeRunner? {
        runners.first { $0.id == selectedRunnerId }
    }

    var selectedSession: CodeSessionSummary? {
        sessions.first { $0.id == selectedSessionId }
    }

    var activePendingUiRequest: CodeUiRequest? {
        pendingUiRequests.first { !$0.resolved }
    }

    var availableDiffs: [CodeDiffItem] {
        var out: [CodeDiffItem] = []
        for item in transcript {
            switch item {
            case .diff(let d):
                out.append(d)
            case .tool(let t):
                if let diff = t.diff, !diff.isEmpty {
                    let parsed = DiffParser.parse(diff)
                    out.append(CodeDiffItem(id: t.id, file: parsed.file, diff: diff, ts: t.ts))
                }
            default:
                break
            }
        }
        return out
    }

    // MARK: - Auth Configuration

    func configure(baseURL: String, token: String?, isDemoMode: Bool) {
        self.baseURL = HubClient.normalizeBaseURL(baseURL)
        self.token = token
        self.isDemoMode = isDemoMode
        self.hub.baseURL = self.baseURL
        self.hub.token = token
        self.hub.onUnauthorized = { [weak self] in
            Task { @MainActor [weak self] in
                self?.onUnauthorized?()
            }
        }

        if isDemoMode {
            stopPolling()
            return
        }

        if token != nil && !self.baseURL.isEmpty {
            startPolling()
            Task { await refreshRunners() }
        } else {
            reset()
        }
    }

    func reset() {
        stopPolling()
        loadSessionTask?.cancel()
        loadSessionTask = nil
        toastTask?.cancel()
        toastTask = nil
        disconnectStream()
        runners = []
        sessions = []
        selectedRunnerId = nil
        selectedSessionId = nil
        transcript = []
        pendingUiRequests = []
        submittingRequestId = nil
        approvalMode = .auto
        activeModel = nil
        isLoadingRunners = false
        isLoadingSessions = false
        isLoadingSession = false
        isStreaming = false
        streamOnline = false
        errorMessage = nil
        statusToast = nil
        activeDiffSheet = nil
        showNewSessionSheet = false
        lastSeq = 0
    }

    func handleScenePhase(_ phase: ScenePhase) {
        guard !isDemoMode else { return }
        switch phase {
        case .background:
            appIsActive = false
            stopPolling()
            disconnectStream()
        case .active:
            appIsActive = true
            guard token != nil, !baseURL.isEmpty else { return }
            startPolling()
            Task {
                await refreshRunners()
                if let rid = selectedRunnerId, let sid = selectedSessionId,
                   runners.first(where: { $0.id == rid })?.online == true {
                    connectStream(runnerId: rid, sessionId: sid)
                }
            }
        default:
            break
        }
    }

    private func startPolling() {
        guard pollTask == nil, !isDemoMode else { return }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, let self, self.appIsActive else { continue }
                await self.refreshRunners(silent: true)
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    // MARK: - Runners & Sessions

    func refreshRunners(silent: Bool = false) async {
        guard !isDemoMode else { return }
        guard let token, !token.isEmpty, !baseURL.isEmpty else { return }
        if !silent && runners.isEmpty { isLoadingRunners = true }
        defer { isLoadingRunners = false }
        do {
            let fetched = try await hub.fetchCodeRunners()
            runners = fetched
            if let current = selectedRunnerId, fetched.contains(where: { $0.id == current }) {
                // keep selection
            } else {
                selectedRunnerId = fetched.first(where: { $0.online })?.id ?? fetched.first?.id
            }
        } catch HubError.unauthorized {
            onUnauthorized?()
        } catch {
            if !silent {
                errorMessage = error.localizedDescription
            }
        }
    }

    func selectRunner(_ runnerId: String) {
        selectedRunnerId = runnerId
        if isDemoMode {
            sessions = demoSessionsByRunner[runnerId] ?? []
            return
        }
        guard let r = runners.first(where: { $0.id == runnerId }), r.online else {
            sessions = []
            return
        }
        Task { await refreshSessions(for: runnerId) }
    }

    func refreshSessions(for runnerId: String) async {
        if isDemoMode {
            sessions = demoSessionsByRunner[runnerId] ?? []
            return
        }
        guard let runner = runners.first(where: { $0.id == runnerId }), runner.online else {
            sessions = []
            return
        }
        isLoadingSessions = true
        errorMessage = nil
        defer { isLoadingSessions = false }
        do {
            let list = try await hub.fetchCodeSessions(runnerId: runnerId)
            if selectedRunnerId == runnerId {
                sessions = list
            }
        } catch HubError.unauthorized {
            onUnauthorized?()
        } catch {
            if selectedRunnerId == runnerId {
                sessions = []
                errorMessage = error.localizedDescription
            }
        }
    }

    func openSession(runnerId: String, sessionId: String) {
        selectedRunnerId = runnerId
        selectedSessionId = sessionId
        errorMessage = nil

        if isDemoMode {
            return
        }

        loadSessionTask?.cancel()
        loadSessionTask = nil
        disconnectStream()
        lastSeq = 0
        isStreaming = false
        isLoadingSession = true
        transcript = []
        pendingUiRequests = []

        loadSessionTask = Task { [weak self] in
            guard let self else { return }
            do {
                let detail = try await self.hub.fetchCodeSessionDetail(runnerId: runnerId, sessionId: sessionId)
                guard !Task.isCancelled, self.selectedSessionId == sessionId else { return }
                self.transcript = detail.transcript
                self.pendingUiRequests = detail.pendingUiRequests
                self.approvalMode = detail.approvalMode
                self.activeModel = detail.model ?? self.selectedSession?.model
                self.lastSeq = detail.lastSeq
                self.streamOnline = detail.online
                self.isLoadingSession = false
                self.connectStream(runnerId: runnerId, sessionId: sessionId)
            } catch is CancellationError {
                if self.selectedSessionId == sessionId {
                    self.isLoadingSession = false
                }
            } catch HubError.unauthorized {
                guard !Task.isCancelled, self.selectedSessionId == sessionId else { return }
                self.isLoadingSession = false
                self.onUnauthorized?()
            } catch {
                guard !Task.isCancelled, self.selectedSessionId == sessionId else { return }
                self.isLoadingSession = false
                self.errorMessage = error.localizedDescription
                // Still attempt SSE stream in case history fetch timed out transiently
                self.connectStream(runnerId: runnerId, sessionId: sessionId)
            }
        }
    }

    func closeSession() {
        loadSessionTask?.cancel()
        loadSessionTask = nil
        disconnectStream()
        selectedSessionId = nil
        isLoadingSession = false
        isStreaming = false
        errorMessage = nil
    }

    func createSession(
        runnerId: String,
        cwd: String,
        model: String?,
        mode: ApprovalMode,
        prompt: String?
    ) async throws {
        if isDemoMode {
            let newId = "demo_\(UUID().uuidString.prefix(8))"
            let summary = CodeSessionSummary(
                id: newId,
                title: (prompt?.isEmpty == false ? prompt : nil) ?? CodePathHelpers.repoLabel(repo: nil, cwd: cwd),
                cwd: cwd,
                model: model,
                approvalMode: mode,
                status: "running",
                active: true,
                updatedAt: Date().timeIntervalSince1970 * 1000
            )
            sessions.insert(summary, at: 0)
            showNewSessionSheet = false
            selectedRunnerId = runnerId
            selectedSessionId = newId
            approvalMode = mode
            activeModel = model
            transcript = prompt.flatMap { p in p.isEmpty ? nil : [.user(id: "u1", text: p, ts: Date().timeIntervalSince1970 * 1000)] } ?? []
            pendingUiRequests = []
            showToast("Created demo session")
            return
        }

        let created = try await hub.createCodeSession(
            runnerId: runnerId,
            cwd: cwd,
            model: model,
            approvalMode: mode,
            prompt: prompt
        )
        showNewSessionSheet = false
        selectedRunnerId = runnerId
        await refreshSessions(for: runnerId)
        if let sid = created.resolvedSessionId {
            openSession(runnerId: runnerId, sessionId: sid)
        }
    }

    // MARK: - Live Actions

    func setMode(_ mode: ApprovalMode) {
        let prev = approvalMode
        approvalMode = mode
        if isDemoMode {
            showToast("Approval mode → \(mode.label)")
            return
        }
        guard let rid = selectedRunnerId, let sid = selectedSessionId else { return }
        Task {
            do {
                try await hub.setCodeApprovalMode(runnerId: rid, sessionId: sid, mode: mode)
                showToast("Mode → \(mode.label)")
            } catch HubError.unauthorized {
                onUnauthorized?()
            } catch {
                approvalMode = prev
                errorMessage = error.localizedDescription
            }
        }
    }

    func setModel(_ modelId: String) {
        let prev = activeModel
        activeModel = modelId
        let short = modelId.split(separator: "/").last.map(String.init) ?? modelId
        if isDemoMode {
            showToast("Model → \(short)")
            return
        }
        guard let rid = selectedRunnerId, let sid = selectedSessionId else { return }
        Task {
            do {
                try await hub.sendCodeCommand(
                    runnerId: rid,
                    sessionId: sid,
                    command: ["type": "set_model", "model": modelId]
                )
                showToast("Model → \(short)")
            } catch HubError.unauthorized {
                onUnauthorized?()
            } catch {
                activeModel = prev
                errorMessage = error.localizedDescription
            }
        }
    }

    func respondToUiRequest(
        _ request: CodeUiRequest,
        confirmed: Bool? = nil,
        value: String? = nil,
        cancelled: Bool? = nil
    ) async {
        guard submittingRequestId != request.requestId else { return }
        submittingRequestId = request.requestId
        defer {
            if submittingRequestId == request.requestId {
                submittingRequestId = nil
            }
        }

        if isDemoMode {
            let res = CodeUiResolution(
                confirmed: confirmed,
                value: value,
                cancelled: cancelled,
                resolvedBy: "iPhone",
                resolvedAt: Date().timeIntervalSince1970 * 1000
            )
            markUiResolved(requestId: request.requestId, resolution: res, fallbackTitle: request.payload.displayTitle, fallbackCommand: request.payload.command)
            if res.isDenied {
                transcript.append(.note(id: "n_\(UUID().uuidString)", text: "✕ Denied · kept .auth-cache intact", isError: true, ts: Date().timeIntervalSince1970 * 1000))
            } else {
                transcript.append(.note(id: "n_\(UUID().uuidString)", text: "✓ Tests passed · 6/6 in 118 ms", isError: false, ts: Date().timeIntervalSince1970 * 1000))
            }
            showToast(res.isDenied ? "Action denied" : "Action approved")
            return
        }

        guard let rid = selectedRunnerId, let sid = selectedSessionId else { return }
        do {
            try await hub.resolveCodeUiRequest(
                runnerId: rid,
                sessionId: sid,
                requestId: request.requestId,
                confirmed: confirmed,
                value: value,
                cancelled: cancelled
            )
            guard selectedRunnerId == rid, selectedSessionId == sid else { return }
            // Optimistically mark resolved; SSE `ui.resolved` will also arrive idempotently.
            let res = CodeUiResolution(
                confirmed: confirmed,
                value: value,
                cancelled: cancelled,
                resolvedBy: "this device",
                resolvedAt: Date().timeIntervalSince1970 * 1000
            )
            markUiResolved(requestId: request.requestId, resolution: res, fallbackTitle: request.payload.displayTitle, fallbackCommand: request.payload.command)
        } catch HubError.conflict {
            guard selectedRunnerId == rid, selectedSessionId == sid else { return }
            // Already resolved elsewhere (e.g., desktop/web) — dismiss cleanly.
            pendingUiRequests.removeAll { $0.requestId == request.requestId }
            showToast("Already resolved on another device")
        } catch HubError.httpError(let code, _) where code == 404 {
            guard selectedRunnerId == rid, selectedSessionId == sid else { return }
            // Request was pruned or expired on Hub/runner — dismiss cleanly.
            pendingUiRequests.removeAll { $0.requestId == request.requestId }
            showToast("Request expired or already resolved")
        } catch HubError.unauthorized {
            onUnauthorized?()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func sendPrompt(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let ts = Date().timeIntervalSince1970 * 1000
        transcript.append(.user(id: "local_\(UUID().uuidString)", text: trimmed, ts: ts))

        if isDemoMode {
            showToast("Sent to \(selectedRunner?.name ?? "runner")")
            return
        }

        guard let rid = selectedRunnerId, let sid = selectedSessionId else { return }
        errorMessage = nil
        Task {
            do {
                try await hub.sendCodeCommand(runnerId: rid, sessionId: sid, command: ["type": "prompt", "message": trimmed])
            } catch HubError.unauthorized {
                onUnauthorized?()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func abortCurrentTurn() {
        if isDemoMode {
            isStreaming = false
            return
        }
        guard let rid = selectedRunnerId, let sid = selectedSessionId else { return }
        Task {
            do {
                try await hub.sendCodeCommand(runnerId: rid, sessionId: sid, command: ["type": "abort"])
                isStreaming = false
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func openDiffSheet(file: String, diff: String) {
        activeDiffSheet = CodeDiffSheetTarget(id: UUID().uuidString, file: file, diff: diff)
    }

    func openFirstAvailableDiff() {
        if let first = availableDiffs.last {
            activeDiffSheet = CodeDiffSheetTarget(id: first.id, file: first.parsed.file, diff: first.diff)
        }
    }

    private func showToast(_ text: String) {
        toastTask?.cancel()
        statusToast = text
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_200_000_000)
            guard !Task.isCancelled else { return }
            self?.statusToast = nil
        }
    }

    // MARK: - SSE Streaming with ?afterSeq= Replay & Reconnect

    private func disconnectStream() {
        flushPendingDeltas()
        flushTask?.cancel()
        flushTask = nil
        streamTask?.cancel()
        streamTask = nil
        pendingAssistantDelta = ""
        pendingReasoningDelta = ""
    }

    private func connectStream(runnerId: String, sessionId: String) {
        disconnectStream()
        guard let token, !token.isEmpty, !baseURL.isEmpty, !isDemoMode else { return }
        let baseURL = self.baseURL

        streamTask = Task { [weak self] in
            guard let self else { return }
            var backoffNs: UInt64 = 1_000_000_000
            while !Task.isCancelled && self.selectedRunnerId == runnerId && self.selectedSessionId == sessionId {
                do {
                    try await self.streamClient.subscribeCodeSession(
                        baseURL: baseURL,
                        token: token,
                        runnerId: runnerId,
                        sessionId: sessionId,
                        afterSeq: self.lastSeq
                    ) { [weak self] env in
                        guard let self else { return }
                        await self.applyRelayEvent(env)
                    }
                    backoffNs = 1_000_000_000
                    if !Task.isCancelled {
                        self.streamOnline = false
                        try? await Task.sleep(nanoseconds: backoffNs)
                    }
                } catch is CancellationError {
                    break
                } catch HubError.unauthorized {
                    if !Task.isCancelled {
                        self.onUnauthorized?()
                    }
                    break
                } catch {
                    self.streamOnline = false
                    if Task.isCancelled { break }
                    try? await Task.sleep(nanoseconds: backoffNs)
                    backoffNs = min(backoffNs * 2, 15_000_000_000)
                }
            }
        }
    }

    private func applyRelayEvent(_ evt: CodeRelayEnvelope) {
        if let seq = evt.seq, seq > lastSeq {
            lastSeq = seq
        }
        let p = evt.payload ?? [:]
        let ts = evt.ts ?? (Date().timeIntervalSince1970 * 1000)

        switch evt.type {
        case "runner.status":
            if let online = p["online"]?.boolValue {
                streamOnline = online
            }
            if let modeStr = p["approvalMode"]?.stringValue, let mode = ApprovalMode.parse(modeStr) {
                approvalMode = mode
            }
            if let remoteLastSeq = p["lastSeq"]?.intValue, remoteLastSeq > lastSeq {
                lastSeq = remoteLastSeq
            }

        case "approval_mode.changed":
            if let modeStr = p["mode"]?.stringValue, let mode = ApprovalMode.parse(modeStr) {
                approvalMode = mode
            }

        case "ui.request":
            let requestId = evt.id ?? p["requestId"]?.stringValue ?? "ui_\(Int(ts))"
            let payload = CodeUiRequestPayload.from(jsonObject: p)
            if !pendingUiRequests.contains(where: { $0.requestId == requestId }) {
                let req = CodeUiRequest(
                    requestId: requestId,
                    runnerId: evt.runnerId ?? selectedRunnerId ?? "",
                    sessionId: evt.sessionId ?? selectedSessionId ?? "",
                    payload: payload,
                    ts: ts,
                    resolved: false
                )
                pendingUiRequests.append(req)
            }

        case "ui.resolved":
            let requestId = evt.id ?? p["requestId"]?.stringValue ?? ""
            guard !requestId.isEmpty else { return }
            let res = CodeUiResolution(
                confirmed: p["confirmed"]?.boolValue,
                value: p["value"]?.stringValue,
                cancelled: p["cancelled"]?.boolValue,
                resolvedBy: p["resolvedBy"]?.stringValue,
                resolvedAt: p["resolvedAt"]?.doubleValue ?? ts
            )
            let existing = pendingUiRequests.first { $0.requestId == requestId }
            markUiResolved(
                requestId: requestId,
                resolution: res,
                fallbackTitle: existing?.payload.displayTitle ?? "Approval",
                fallbackCommand: existing?.payload.command
            )

        case "rpc.event":
            handleRpcEvent(p: p, sessionId: evt.sessionId, seq: evt.seq, ts: ts)

        default:
            break
        }
    }

    private func markUiResolved(
        requestId: String,
        resolution: CodeUiResolution,
        fallbackTitle: String,
        fallbackCommand: String?
    ) {
        let hadPending = pendingUiRequests.contains { $0.requestId == requestId }
        pendingUiRequests.removeAll { $0.requestId == requestId }
        let alreadyLogged = transcript.contains {
            if case .uiResolved(let id, _, _, _, _) = $0 { return id == requestId }
            return false
        }
        if !alreadyLogged && (hadPending || !requestId.isEmpty) {
            transcript.append(.uiResolved(
                id: requestId,
                title: fallbackTitle,
                command: fallbackCommand,
                resolution: resolution,
                ts: resolution.resolvedAt ?? Date().timeIntervalSince1970 * 1000
            ))
        }
    }

    private func handleRpcEvent(p: [String: JSONValue], sessionId: String?, seq: Int?, ts: Double) {
        let innerType = p["type"]?.stringValue ?? ""

        switch innerType {
        case "agent_start":
            isStreaming = true

        case "agent_end", "turn_end":
            flushPendingDeltas()
            isStreaming = false
            finalizeStreamingAssistant()

        case "message_start":
            if let msg = p["message"]?.objectValue, msg["role"]?.stringValue == "user" {
                let text = CodeHistoryNormalizer.extractText(from: msg["content"] ?? msg["text"])
                if !text.isEmpty {
                    let alreadyLast: Bool
                    if case .user(_, let lastText, _) = transcript.last {
                        alreadyLast = (lastText == text)
                    } else {
                        alreadyLast = false
                    }
                    if !alreadyLast {
                        transcript.append(.user(id: "usr_\(seq ?? Int(ts))", text: text, ts: ts))
                    }
                }
            }

        case "session_info_changed":
            let rawName = p["name"]?.stringValue ?? p["title"]?.stringValue
            if let name = rawName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                let targetSessionId = sessionId ?? selectedSessionId
                if let targetSessionId,
                   let idx = sessions.firstIndex(where: { $0.id == targetSessionId }) {
                    sessions[idx].title = name
                }
            }

        case "model_select":
            if let model = p["model"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines), !model.isEmpty {
                activeModel = model
                if let targetSessionId = sessionId ?? selectedSessionId,
                   let idx = sessions.firstIndex(where: { $0.id == targetSessionId }) {
                    sessions[idx].model = model
                }
            }

        case "approval_mode_changed":
            if let modeStr = p["mode"]?.stringValue, let mode = ApprovalMode.parse(modeStr) {
                approvalMode = mode
            }

        case "message_update":
            let ame = p["assistantMessageEvent"]?.objectValue
            let ameType = ame?["type"]?.stringValue ?? ""
            if ameType.contains("thinking") {
                if let delta = ame?["delta"]?.stringValue, !delta.isEmpty {
                    isStreaming = true
                    pendingReasoningDelta.append(delta)
                    scheduleDeltaFlush()
                }
                return
            }
            if !ameType.isEmpty && ameType != "text_delta" {
                return
            }
            let delta = ame?["delta"]?.stringValue ?? p["delta"]?.stringValue ?? ""
            if !delta.isEmpty {
                isStreaming = true
                pendingAssistantDelta.append(delta)
                scheduleDeltaFlush()
            }

        case "message_end":
            flushPendingDeltas()
            if let msg = p["message"]?.objectValue, msg["role"]?.stringValue == "assistant" {
                let fullText = CodeHistoryNormalizer.extractText(from: msg["content"] ?? msg["text"])
                let fullReasoning = CodeHistoryNormalizer.extractReasoning(from: msg["content"]?.toAny())
                if !fullText.isEmpty || fullReasoning != nil {
                    if let idx = transcript.lastIndex(where: {
                        if case .assistant(_, _, _, true, _) = $0 { return true }
                        return false
                    }), case .assistant(let id, let existingText, let existingReasoning, _, let itemTs) = transcript[idx] {
                        let resolvedText = existingText.isEmpty ? fullText : existingText
                        let resolvedReasoning = (existingReasoning?.isEmpty != false) ? fullReasoning : existingReasoning
                        transcript[idx] = .assistant(
                            id: id,
                            text: resolvedText,
                            reasoning: resolvedReasoning,
                            streaming: false,
                            ts: itemTs
                        )
                    } else {
                        let lastMatchesText: Bool
                        if case .assistant(_, let lastText, _, _, _) = transcript.last {
                            lastMatchesText = (lastText == fullText)
                        } else {
                            lastMatchesText = false
                        }
                        if !lastMatchesText {
                            transcript.append(.assistant(
                                id: "asst_\(seq ?? Int(ts))",
                                text: fullText,
                                reasoning: fullReasoning,
                                streaming: false,
                                ts: ts
                            ))
                        }
                    }
                }
            }
            finalizeStreamingAssistant()

        case "tool_execution_start":
            flushPendingDeltas()
            finalizeStreamingAssistant()
            let tcId = p["toolCallId"]?.stringValue ?? "tc_\(seq ?? Int(ts))"
            let toolName = p["toolName"]?.stringValue ?? "tool"
            let argsObj = p["args"]?.toAny()
            let argsStr = p["args"].map { $0.prettyJSON() }
            let step = CodeToolStep(
                id: tcId,
                name: toolName,
                summary: CodeHistoryNormalizer.extractToolSummary(name: toolName, args: argsObj),
                args: argsStr,
                running: true,
                ts: ts
            )
            if let existingIdx = transcript.firstIndex(where: {
                if case .tool(let t) = $0 { return t.id == tcId }
                return false
            }) {
                transcript[existingIdx] = .tool(step)
            } else {
                transcript.append(.tool(step))
            }

        case "tool_execution_end":
            flushPendingDeltas()
            let tcId = p["toolCallId"]?.stringValue ?? ""
            let resultObj = p["result"]?.objectValue
            let resultText = CodeHistoryNormalizer.extractText(from: resultObj?["content"] ?? p["result"] ?? p["output"])
            let explicitDiff = p["diff"]?.stringValue
            let diff = explicitDiff ?? (DiffParser.looksLikeDiff(resultText) ? resultText : nil)
            let isError = p["isError"]?.boolValue ?? false
            let durationMs = p["durationMs"]?.intValue

            if let idx = transcript.firstIndex(where: {
                if case .tool(let t) = $0 { return t.id == tcId }
                return false
            }), case .tool(var existing) = transcript[idx] {
                existing.running = false
                if !resultText.isEmpty { existing.output = resultText }
                if let diff { existing.diff = diff }
                existing.isError = isError
                if let durationMs { existing.durationMs = durationMs }
                transcript[idx] = .tool(existing)
            } else {
                let toolName = p["toolName"]?.stringValue ?? "tool"
                transcript.append(.tool(CodeToolStep(
                    id: tcId.isEmpty ? "tc_end_\(seq ?? Int(ts))" : tcId,
                    name: toolName,
                    summary: toolName,
                    output: resultText.isEmpty ? nil : resultText,
                    diff: diff,
                    durationMs: durationMs,
                    isError: isError,
                    running: false,
                    ts: ts
                )))
            }

        case "status":
            if let msg = p["message"]?.stringValue, !msg.isEmpty {
                transcript.append(.note(id: "note_\(seq ?? Int(ts))", text: msg, isError: false, ts: ts))
            }

        default:
            if let diff = p["diff"]?.stringValue, !diff.isEmpty {
                transcript.append(.diff(CodeDiffItem(
                    id: "diff_\(seq ?? Int(ts))",
                    file: p["file"]?.stringValue,
                    diff: diff,
                    ts: ts
                )))
            } else if let chunk = p["delta"]?.stringValue ?? p["text"]?.stringValue, !chunk.isEmpty {
                isStreaming = true
                pendingAssistantDelta.append(chunk)
                scheduleDeltaFlush()
            }
        }
    }

    private func scheduleDeltaFlush() {
        guard flushTask == nil else { return }
        flushTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 33_000_000)
            guard let self else { return }
            self.flushTask = nil
            self.flushPendingDeltas()
        }
    }

    private func flushPendingDeltas() {
        guard !pendingAssistantDelta.isEmpty || !pendingReasoningDelta.isEmpty else { return }
        let textChunk = pendingAssistantDelta
        let reasoningChunk = pendingReasoningDelta
        pendingAssistantDelta = ""
        pendingReasoningDelta = ""

        if let last = transcript.last,
           case .assistant(let id, let existingText, let existingReasoning, true, let ts) = last {
            let nextReasoning = reasoningChunk.isEmpty ? existingReasoning : ((existingReasoning ?? "") + reasoningChunk)
            transcript[transcript.count - 1] = .assistant(
                id: id,
                text: existingText + textChunk,
                reasoning: nextReasoning,
                streaming: true,
                ts: ts
            )
        } else {
            transcript.append(.assistant(
                id: "asst_\(UUID().uuidString)",
                text: textChunk,
                reasoning: reasoningChunk.isEmpty ? nil : reasoningChunk,
                streaming: true,
                ts: Date().timeIntervalSince1970 * 1000
            ))
        }
    }

    private func finalizeStreamingAssistant() {
        for idx in transcript.indices {
            if case .assistant(let id, let text, let reasoning, true, let ts) = transcript[idx] {
                transcript[idx] = .assistant(id: id, text: text, reasoning: reasoning, streaming: false, ts: ts)
            }
        }
    }

    // MARK: - Demo Fixtures for Simulator CI Screenshots

    static let sampleDiff = """
diff --git a/src/middleware/auth.ts b/src/middleware/auth.ts
index 4a2c89f..9d11e04 100644
--- a/src/middleware/auth.ts
+++ b/src/middleware/auth.ts
@@ -42,14 +42,22 @@ export async function requireAuth(req: Request, res: Response, next: NextFn) {
   const token = extractBearer(req.headers.authorization);
   if (!token) return res.status(401).json({ error: "Unauthorized" });
 
-  const session = await loadSession(token);
-  if (isExpired(session)) {
-    const refreshed = await refreshSession(session.refreshToken);
-    await saveSession(refreshed);
-    req.user = refreshed.user;
+  let session = await loadSession(token);
+  if (isExpired(session)) {
+    const key = session.refreshId;
+    let inflight = refreshFlights.get(key);
+    if (!inflight) {
+      inflight = refreshSession(session.refreshToken)
+        .then(async (next) => {
+          await saveSession(next);
+          return next;
+        })
+        .finally(() => refreshFlights.delete(key));
+      refreshFlights.set(key, inflight);
+    }
+    session = await inflight;
   }
-  req.user = session.user;
+  req.user = session.user;
   return next();
 }
"""

    func loadDemoFixtures(args: [String]) {
        isDemoMode = true
        let now = Date().timeIntervalSince1970 * 1000

        let mac = CodeRunner(
            id: "run_macbook",
            name: "MacBook Pro",
            platform: "darwin",
            online: true,
            hostname: "alecs-mbp.local",
            os: "macOS 15",
            version: "0.3.0",
            cwdRoots: ["~/dev/my-app", "~/dev/orbit-code", "~/dev/orbit-ios"],
            activeSessions: 3,
            connectedAt: now - 3_600_000,
            lastPingAt: now - 5_000,
            lastSeenAt: now - 5_000
        )
        let linux = CodeRunner(
            id: "run_tower",
            name: "Linux Tower",
            platform: "linux",
            online: true,
            hostname: "tower.lan",
            os: "Ubuntu 24",
            version: "0.3.0",
            cwdRoots: ["~/srv/inference", "~/srv/orbit-relay"],
            activeSessions: 2,
            connectedAt: now - 7_200_000,
            lastPingAt: now - 12_000,
            lastSeenAt: now - 12_000
        )
        let mini = CodeRunner(
            id: "run_mini",
            name: "Mac Mini",
            platform: "darwin",
            online: false,
            hostname: "mini.local",
            os: "macOS 15",
            version: "0.2.9",
            cwdRoots: ["~/dev/evals"],
            activeSessions: 0,
            lastSeenAt: now - 7_200_000
        )
        runners = [mac, linux, mini]
        selectedRunnerId = mac.id

        let s1 = CodeSessionSummary(
            id: "sess_jwt",
            title: "JWT refresh race",
            cwd: "~/dev/my-app",
            repo: "~/dev/my-app",
            model: "strata/gemma4-uncensored",
            approvalMode: .auto,
            status: "approval",
            active: true,
            updatedAt: now - 30_000,
            hasPendingApproval: true
        )
        let s2 = CodeSessionSummary(
            id: "sess_wal",
            title: "Harden SQLite WAL checkpoint",
            cwd: "~/dev/orbit-code",
            repo: "~/dev/orbit-code",
            model: "strata/gemma4-uncensored",
            approvalMode: .autoEdit,
            status: "idle",
            active: true,
            updatedAt: now - 840_000
        )
        let s3 = CodeSessionSummary(
            id: "sess_ios",
            title: "SwiftUI diff sheet wrap toggle",
            cwd: "~/dev/orbit-ios",
            repo: "~/dev/orbit-ios",
            model: "strata/qwen4-35b-a3b-abliterated",
            approvalMode: .auto,
            status: "done",
            active: false,
            updatedAt: now - 3_600_000
        )
        let s4 = CodeSessionSummary(
            id: "sess_kv",
            title: "Tune llama.cpp KV prefix cache",
            cwd: "~/srv/inference",
            repo: "~/srv/inference",
            model: "strata/gemma4-uncensored",
            approvalMode: .auto,
            status: "running",
            active: true,
            updatedAt: now - 60_000
        )
        demoSessionsByRunner = [
            mac.id: [s1, s2, s3],
            linux.id: [s4],
            mini.id: []
        ]
        sessions = [s1, s2, s3]

        let demoTranscript: [CodeTranscriptItem] = [
            .user(
                id: "du1",
                text: "Fix the concurrent JWT refresh race in `requireAuth`, clear `.auth-cache`, and run auth tests.",
                ts: now - 120_000
            ),
            .assistant(
                id: "da1",
                text: "Added an in-flight promise map keyed by `refreshId` so concurrent requests share a single refresh call.",
                reasoning: "Concurrent requests with an expired access token each hit `refreshSession` independently and invalidate the rotated refresh token. Coalescing by `refreshId` in a Map eliminates the race with zero external locks.",
                streaming: false,
                ts: now - 100_000
            ),
            .tool(CodeToolStep(
                id: "dt1",
                name: "read",
                summary: "src/middleware/auth.ts",
                args: "{\n  \"path\": \"src/middleware/auth.ts\",\n  \"offset\": 1,\n  \"limit\": 120\n}",
                output: "Loaded 118 lines from src/middleware/auth.ts",
                durationMs: 11,
                isError: false,
                running: false,
                ts: now - 95_000
            )),
            .tool(CodeToolStep(
                id: "dt2",
                name: "edit",
                summary: "src/middleware/auth.ts",
                args: "{\n  \"path\": \"src/middleware/auth.ts\",\n  \"mode\": \"patch\"\n}",
                output: "Applied 1 hunk (+14 -6)",
                diff: Self.sampleDiff,
                durationMs: 19,
                isError: false,
                running: false,
                ts: now - 80_000
            ))
        ]

        let demoApproval = CodeUiRequest(
            requestId: "req_demo_auth",
            runnerId: mac.id,
            sessionId: s1.id,
            payload: CodeUiRequestPayload(
                requestId: "req_demo_auth",
                method: "confirm",
                title: "Run shell cmd?",
                message: "Clears local auth cache before verifying concurrent refresh tests.",
                command: "rm -rf .auth-cache && pnpm test auth",
                tool: "bash",
                risk: "low",
                checks: [
                    CodeUiCheck(label: "Supervisor", detail: "98.4% hit · Allow", status: "allow", latencyMs: 0.4)
                ]
            ),
            ts: now - 20_000,
            resolved: false
        )

        if args.contains("-orbit-screen-code-session") || args.contains("-orbit-screen-code-diff") {
            selectedSessionId = s1.id
            approvalMode = .auto
            activeModel = "strata/gemma4-uncensored"
            transcript = demoTranscript
            pendingUiRequests = [demoApproval]
            streamOnline = true
            if args.contains("-orbit-screen-code-diff") {
                activeDiffSheet = CodeDiffSheetTarget(
                    id: "dt2",
                    file: "src/middleware/auth.ts",
                    diff: Self.sampleDiff
                )
            }
        }
    }
}

struct CodeDiffSheetTarget: Identifiable, Equatable {
    var id: String
    var file: String
    var diff: String
}
