import SwiftUI
import UIKit

struct CodeSessionView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    @ObservedObject var code: CodeStore

    @State private var composerText = ""
    @State private var uiInputText = ""
    @State private var expandApprovalMessage = false
    @State private var showPermissionsSheet = false
    @State private var showModelPickerSheet = false
    @State private var didScrollInitial = false
    @State private var autoFollow = true
    @State private var isUserDragging = false
    @State private var bottomOffsetMaxY: CGFloat? = nil
    @State private var lastAutoScrollAt: TimeInterval = 0
    @State private var showScrollToBottom = false
    @FocusState private var composerFocused: Bool

    private var lastTranscriptSignature: String {
        guard let last = code.transcript.last else { return "" }
        switch last {
        case .user(let id, let text, _):
            return "u:\(id):\(text.count)"
        case .assistant(let id, let text, let reasoning, let streaming, _):
            return "a:\(id):\(text.count):\(reasoning?.count ?? 0):\(streaming)"
        case .tool(let s):
            return "t:\(s.id):\(s.output?.count ?? 0):\(s.running)"
        case .diff(let d):
            return "d:\(d.id)"
        case .uiResolved(let id, _, _, _, _):
            return "ur:\(id)"
        case .note(let id, let text, _, _):
            return "n:\(id):\(text.count)"
        }
    }

    private var sessionTitle: String {
        code.selectedSession?.displayTitle ?? "Coding Session"
    }

    private var sessionSubtitle: String {
        let runner = code.selectedRunner?.name ?? "Runner"
        let path = CodePathHelpers.shortPath(code.selectedSession?.repo ?? code.selectedSession?.cwd)
        return "\(runner) · \(path)"
    }

    private var shortModelName: String {
        let raw = (code.activeModel ?? code.selectedSession?.model ?? "default")
        let last = raw.split(separator: "/").last.map(String.init) ?? raw
        return last.replacingOccurrences(of: "-uncensored", with: "")
    }

    var body: some View {
        ZStack {
            OrbitCodePalette.bg(scheme).ignoresSafeArea()

            // Transcript
            GeometryReader { outerGeo in
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottom) {
                        ScrollView(showsIndicators: false) {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                Color.clear.frame(height: 60)

                                if code.isLoadingSession {
                                    HStack(spacing: 8) {
                                        ProgressView().controlSize(.small).tint(OrbitCodePalette.text2(scheme))
                                        Text("Loading session history…")
                                            .font(.system(size: 13))
                                            .foregroundStyle(OrbitCodePalette.text3(scheme))
                                    }
                                    .padding(.vertical, 20)
                                    .frame(maxWidth: .infinity)
                                } else if code.transcript.isEmpty {
                                    VStack(spacing: 6) {
                                        Text("Connected to local session")
                                            .font(.system(size: 13.5, weight: .semibold))
                                            .foregroundStyle(OrbitCodePalette.text2(scheme))
                                        Text("Send an instruction below to start.")
                                            .font(.system(size: 12.5))
                                            .foregroundStyle(OrbitCodePalette.text3(scheme))
                                    }
                                    .padding(.vertical, 36)
                                    .frame(maxWidth: .infinity)
                                } else {
                                    ForEach(code.transcript) { item in
                                        transcriptRow(item)
                                            .id(item.id)
                                    }
                                }

                                Color.clear
                                    .frame(height: code.activePendingUiRequest != nil ? 236 : 112)
                                    .id("code-bottom")
                                    .background(
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: CodeBottomOffsetKey.self,
                                                value: geo.frame(in: .named("code-scroll")).maxY
                                            )
                                        }
                                    )
                            }
                            .padding(.horizontal, 14)
                            .transaction { txn in
                                if code.isStreaming { txn.animation = nil }
                            }
                        }
                        .coordinateSpace(name: "code-scroll")
                        .scrollDismissesKeyboard(.interactively)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 6)
                                .onChanged { value in
                                    isUserDragging = true
                                    if value.translation.height > 4 && autoFollow {
                                        autoFollow = false
                                    }
                                }
                                .onEnded { _ in
                                    isUserDragging = false
                                }
                        )
                        .onPreferenceChange(CodeBottomOffsetKey.self) { maxY in
                            bottomOffsetMaxY = maxY
                            guard let maxY else {
                                if !autoFollow { showScrollToBottom = true }
                                return
                            }
                            let dist = maxY - outerGeo.size.height
                            let overflowing = dist > 2
                            let nearBottom = dist <= 40
                            showScrollToBottom = dist > 120
                            if !isUserDragging && !autoFollow && nearBottom && dist >= -24 {
                                autoFollow = true
                            } else if !overflowing && !autoFollow && !isUserDragging {
                                showScrollToBottom = false
                            }
                        }
                        .onAppear {
                            if !code.transcript.isEmpty && !didScrollInitial {
                                didScrollInitial = true
                                autoFollow = true
                                showScrollToBottom = false
                                DispatchQueue.main.async {
                                    if let maxY = bottomOffsetMaxY, maxY > outerGeo.size.height + 2 {
                                        scrollCodeToBottomNoAnim(proxy)
                                    }
                                }
                            }
                        }
                        .onChange(of: code.selectedSessionId) { _, _ in
                            didScrollInitial = false
                            autoFollow = true
                            showScrollToBottom = false
                            lastAutoScrollAt = 0
                        }
                        .onChange(of: code.transcript.count) { _, newCount in
                            if newCount > 0 && !didScrollInitial {
                                didScrollInitial = true
                                autoFollow = true
                                showScrollToBottom = false
                                DispatchQueue.main.async {
                                    if let maxY = bottomOffsetMaxY, maxY > outerGeo.size.height + 2 {
                                        scrollCodeToBottomNoAnim(proxy)
                                    }
                                }
                            } else if autoFollow && !isUserDragging && (code.isStreaming || newCount > 0) {
                                guard let maxY = bottomOffsetMaxY, maxY > outerGeo.size.height + 2 else { return }
                                scrollCodeToBottomNoAnim(proxy)
                            }
                        }
                        .onChange(of: lastTranscriptSignature) { _, _ in
                            guard code.isStreaming && autoFollow && !isUserDragging else { return }
                            guard let maxY = bottomOffsetMaxY, maxY > outerGeo.size.height + 2 else { return }
                            let now = Date().timeIntervalSinceReferenceDate
                            guard now - lastAutoScrollAt >= 0.12 else { return }
                            lastAutoScrollAt = now
                            scrollCodeToBottomNoAnim(proxy)
                        }

                        // Edge scrims sit ABOVE the scrolling transcript and BELOW the floating bottom dock & top bar.
                        CodeEdgeScrims(
                            topHeight: 96,
                            bottomHeight: code.activePendingUiRequest != nil ? 220 : 126
                        )
                        .allowsHitTesting(false)

                        // Bottom dock: Jump-to-bottom + Approval Card + Follow-up Composer
                        VStack(spacing: 8) {
                            Spacer()

                            if showScrollToBottom {
                                Button {
                                    autoFollow = true
                                    showScrollToBottom = false
                                    withAnimation(.easeOut(duration: 0.22)) {
                                        proxy.scrollTo("code-bottom", anchor: .bottom)
                                    }
                                } label: {
                                    Image(systemName: "arrow.down")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(OrbitCodePalette.text(scheme))
                                        .frame(width: 34, height: 34)
                                        .background(Circle().fill(OrbitCodePalette.elev3(scheme).opacity(0.95)))
                                }
                                .buttonStyle(.plain)
                                .transition(.opacity.combined(with: .scale(scale: 0.9)))
                            }

                            if let req = code.activePendingUiRequest {
                                approvalCard(req)
                                    .transition(.move(edge: .bottom).combined(with: .opacity))
                            }

                            composerBar
                        }
                        .padding(.horizontal, 12)
                        .padding(.bottom, 10)
                        .animation(.spring(response: 0.28, dampingFraction: 0.88), value: code.activePendingUiRequest?.requestId)
                        .zIndex(2)
                    }
                }
            }

            // Floating top bar
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    CodeCircleButton(systemName: "chevron.left") {
                        composerFocused = false
                        code.closeSession()
                    }

                    Spacer(minLength: 4)

                    VStack(spacing: 1) {
                        Text(sessionTitle)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(OrbitCodePalette.text(scheme))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        HStack(spacing: 5) {
                            CodeStatusDot(style: code.streamOnline ? .online : .offline, size: 5.5)
                            Text(sessionSubtitle)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    Spacer(minLength: 4)

                    CodeCircleButton(
                        systemName: "arrow.down.to.line.compact",
                        badge: code.availableDiffs.count
                    ) {
                        composerFocused = false
                        code.openFirstAvailableDiff()
                    }
                    .opacity(code.availableDiffs.isEmpty ? 0.45 : 1)
                    .disabled(code.availableDiffs.isEmpty)
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)

                if let err = code.errorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(OrbitCodePalette.redText)
                        Text(err)
                            .font(.system(size: 12))
                            .foregroundStyle(OrbitCodePalette.redText)
                            .lineLimit(2)
                        Spacer()
                        Button { code.errorMessage = nil } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(OrbitCodePalette.redText.opacity(0.8))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.redSoft))
                    .padding(.horizontal, 14)
                }

                if let toast = code.statusToast {
                    Text(toast)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(OrbitCodePalette.elev3(scheme).opacity(0.96)))
                        .transition(.opacity.combined(with: .move(edge: .top)))
                }

                Spacer()
            }
        }
        .onChange(of: code.activePendingUiRequest?.requestId) { _, _ in
            uiInputText = ""
            expandApprovalMessage = false
        }
        .sheet(isPresented: $showPermissionsSheet) {
            permissionsSheet
                .presentationDetents([.height(320)])
                .presentationDragIndicator(.visible)
        }
        .sheet(isPresented: $showModelPickerSheet) {
            modelPickerSheet
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Model Picker Sheet

    private var modelPickerSheet: some View {
        let currentRaw = code.activeModel ?? code.selectedSession?.model ?? ""
        let currentShort = currentRaw.split(separator: "/").last.map(String.init) ?? currentRaw
        return VStack(alignment: .leading, spacing: 12) {
            Text("Model")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(OrbitCodePalette.text(scheme))
                .padding(.top, 6)

            if store.models.isEmpty {
                Text("No models loaded from Orbit Hub.")
                    .font(.system(size: 13))
                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                    .padding(.vertical, 20)
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(store.models) { model in
                            let fullId = "\(model.providerId)/\(model.id)"
                            let active = currentRaw == fullId
                                || currentRaw == "orbit-hub/\(fullId)"
                                || currentShort == model.id
                            Button {
                                code.setModel("orbit-hub/\(fullId)")
                                showModelPickerSheet = false
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(model.resolvedDisplayName)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(OrbitCodePalette.text(scheme))
                                            .lineLimit(1)
                                        if let provider = model.providerName, !provider.isEmpty {
                                            Text(provider)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                                        }
                                    }
                                    Spacer()
                                    if active {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundStyle(OrbitCodePalette.greenText)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(active ? OrbitCodePalette.surf2(scheme) : OrbitCodePalette.elev1(scheme))
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(OrbitCodePalette.sheetBg(scheme).ignoresSafeArea())
    }

    // MARK: - Permissions Sheet (opened via /permissions or /mode)

    private var permissionsSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Permissions")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(OrbitCodePalette.text(scheme))
                .padding(.top, 6)

            VStack(spacing: 6) {
                ForEach(ApprovalMode.allCases) { opt in
                    let active = code.approvalMode == opt
                    Button {
                        code.setMode(opt)
                        showPermissionsSheet = false
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(opt.label)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(opt == .yolo ? OrbitCodePalette.amberText : OrbitCodePalette.text(scheme))
                                Text(opt.description)
                                    .font(.system(size: 12))
                                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                                    .lineLimit(2)
                            }
                            Spacer()
                            if active {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(opt == .yolo ? OrbitCodePalette.amberText : OrbitCodePalette.greenText)
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(active ? OrbitCodePalette.surf2(scheme) : OrbitCodePalette.elev1(scheme))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(OrbitCodePalette.sheetBg(scheme).ignoresSafeArea())
    }

    // MARK: - Transcript Rows

    @ViewBuilder
    private func transcriptRow(_ item: CodeTranscriptItem) -> some View {
        switch item {
        case .user(_, let text, _):
            HStack {
                Spacer(minLength: 48)
                SelectableTextView(
                    attributedText: inlineMarkdownNS(
                        text,
                        size: 13.5,
                        color: UIColor(OrbitCodePalette.text(scheme)),
                        lineSpacing: 2
                    ),
                    hugWidth: true
                )
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(
                    UnevenRoundedRectangle(
                        topLeadingRadius: 18,
                        bottomLeadingRadius: 18,
                        bottomTrailingRadius: 5,
                        topTrailingRadius: 18,
                        style: .continuous
                    )
                    .fill(OrbitCodePalette.surf2(scheme))
                )
            }

        case .assistant(_, let text, let reasoning, let streaming, _):
            VStack(alignment: .leading, spacing: 8) {
                if let reasoning, !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    CodeThinkingDisclosure(text: reasoning, isStreaming: streaming && text.isEmpty)
                }
                if !text.isEmpty {
                    OrbitMarkdownView(text: text)
                } else if streaming {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini).tint(OrbitCodePalette.text3(scheme))
                        Text(reasoning != nil ? "Thinking…" : "Responding…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(OrbitCodePalette.text3(scheme))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

        case .tool(let step):
            VStack(alignment: .leading, spacing: 8) {
                CodeToolRowView(step: step)
                if let diff = step.diff, !diff.isEmpty {
                    let parsed = DiffParser.parse(diff)
                    CodeInlineDiffPreviewCard(parsed: parsed) {
                        code.openDiffSheet(file: parsed.file, diff: diff)
                    }
                }
            }

        case .diff(let diffItem):
            let parsed = diffItem.parsed
            CodeInlineDiffPreviewCard(parsed: parsed) {
                code.openDiffSheet(file: parsed.file, diff: diffItem.diff)
            }

        case .uiResolved(_, let title, let command, let resolution, _):
            HStack(spacing: 8) {
                Image(systemName: resolution.isDenied ? "xmark" : "checkmark")
                    .font(.system(size: 11, weight: .bold))
                Text(resolution.summaryLabel)
                    .font(.system(size: 11.5, weight: .semibold))
                if let cmd = command, !cmd.isEmpty {
                    Text(cmd)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(OrbitCodePalette.text3(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                } else {
                    Text(title)
                        .font(.system(size: 11))
                        .foregroundStyle(OrbitCodePalette.text3(scheme))
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if let by = resolution.resolvedBy, !by.isEmpty {
                    Text(by.replacingOccurrences(of: "web:", with: "").replacingOccurrences(of: "device:", with: ""))
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(OrbitCodePalette.text4(scheme))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(resolution.isDenied ? OrbitCodePalette.redText : OrbitCodePalette.greenText)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))

        case .note(_, let text, let isError, _):
            HStack(spacing: 7) {
                Text(text)
                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(isError ? OrbitCodePalette.redText : OrbitCodePalette.greenText)
                    .lineLimit(2)
                Spacer()
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
        }
    }

    // MARK: - Thumb-Friendly Bottom Approval Card

    private func approvalCard(_ req: CodeUiRequest) -> some View {
        let p = req.payload
        let isWarn = p.isHighRisk
        let options = p.options ?? []
        let isSubmitting = code.submittingRequestId == req.requestId

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 6) {
                Text(p.displayTitle)
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(OrbitCodePalette.text(scheme))
                    .lineLimit(1)
                Spacer(minLength: 6)
                if let badge = p.riskBadgeText {
                    CodeChip(
                        text: badge,
                        fg: isWarn ? OrbitCodePalette.amberText : OrbitCodePalette.greenText,
                        bg: isWarn ? OrbitCodePalette.amberSoft : OrbitCodePalette.greenSoft,
                        mono: true
                    )
                }
            }

            if let msg = p.message, !msg.isEmpty {
                let isLongMsg = msg.count > 140 || msg.components(separatedBy: "\n").count > 3
                VStack(alignment: .leading, spacing: 4) {
                    if expandApprovalMessage {
                        ScrollView(.vertical, showsIndicators: true) {
                            Text(msg)
                                .font(.system(size: 12))
                                .foregroundStyle(OrbitCodePalette.text2(scheme))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxHeight: 160)
                    } else {
                        Text(msg)
                            .font(.system(size: 12))
                            .foregroundStyle(OrbitCodePalette.text2(scheme))
                            .lineLimit(4)
                    }
                    if isLongMsg {
                        Button {
                            withAnimation(.easeInOut(duration: 0.16)) {
                                expandApprovalMessage.toggle()
                            }
                        } label: {
                            Text(expandApprovalMessage ? "Show less" : "Show more")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let cmd = p.command, !cmd.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text("$ \(cmd)")
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(OrbitCodePalette.cmdBg(scheme)))
            }

            if let diff = p.diff, !diff.isEmpty {
                let parsed = DiffParser.parse(diff)
                Button {
                    code.openDiffSheet(file: parsed.file, diff: diff)
                } label: {
                    HStack {
                        Text(parsed.file)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.text(scheme))
                            .lineLimit(1)
                        Text("+\(parsed.additions)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.greenText)
                        Text("−\(parsed.deletions)")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.redText)
                        Spacer()
                        Text("View diff ›")
                            .font(.system(size: 10.8, weight: .medium))
                            .foregroundStyle(OrbitCodePalette.text3(scheme))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(OrbitCodePalette.cmdBg(scheme)))
                }
                .buttonStyle(.plain)
            }

            if p.isInput {
                VStack(spacing: 8) {
                    TextField(p.placeholder ?? "Enter value…", text: $uiInputText)
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.cmdBg(scheme)))
                    HStack(spacing: 8) {
                        Button {
                            Task {
                                await code.respondToUiRequest(req, confirmed: false, cancelled: true)
                                uiInputText = ""
                            }
                        } label: {
                            Text("Cancel")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(OrbitCodePalette.redText)
                                .frame(maxWidth: .infinity)
                                .frame(height: 38)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.redSoft))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSubmitting)

                        Button {
                            let val = uiInputText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !val.isEmpty else { return }
                            Task {
                                await code.respondToUiRequest(req, value: val)
                                uiInputText = ""
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if isSubmitting {
                                    ProgressView().controlSize(.mini).tint(OrbitCodePalette.primaryInk(scheme))
                                }
                                Text("Send")
                                    .font(.system(size: 13, weight: .semibold))
                            }
                            .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.primary(scheme)))
                        }
                        .buttonStyle(.plain)
                        .disabled(isSubmitting || uiInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }

            if !options.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(options, id: \.self) { opt in
                            Button {
                                Task {
                                    await code.respondToUiRequest(req, confirmed: true, value: opt)
                                }
                            } label: {
                                Text(opt)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(OrbitCodePalette.text(scheme))
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.surf2(scheme)))
                            }
                            .buttonStyle(.plain)
                            .disabled(isSubmitting)
                        }
                    }
                }
                Button {
                    Task {
                        await code.respondToUiRequest(req, confirmed: false, cancelled: true)
                    }
                } label: {
                    Text("Deny")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(OrbitCodePalette.redText)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(OrbitCodePalette.redSoft))
                }
                .buttonStyle(.plain)
                .disabled(isSubmitting)
            } else if !p.isInput {
                HStack(spacing: 8) {
                    Button {
                        Task {
                            await code.respondToUiRequest(req, confirmed: false, cancelled: true)
                        }
                    } label: {
                        Text("Deny")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(OrbitCodePalette.redText)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(OrbitCodePalette.redSoft))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSubmitting)

                    Button {
                        Task {
                            await code.respondToUiRequest(req, confirmed: true)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isSubmitting {
                                ProgressView().controlSize(.mini).tint(OrbitCodePalette.primaryInk(scheme))
                            }
                            Text("Approve")
                                .font(.system(size: 13.5, weight: .semibold))
                        }
                        .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(OrbitCodePalette.primary(scheme)))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSubmitting)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(OrbitCodePalette.elev3(scheme).opacity(0.96))
        )
    }

    // MARK: - Follow-up Composer Bar

    private var composerBar: some View {
        HStack(spacing: 7) {
            Button {
                composerFocused = false
                showModelPickerSheet = true
            } label: {
                HStack(spacing: 4) {
                    Text(shortModelName)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(OrbitCodePalette.text3(scheme))
                }
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle(OrbitCodePalette.text(scheme))
                .padding(.horizontal, 9)
                .padding(.vertical, 5.5)
                .background(Capsule().fill(OrbitCodePalette.surf2(scheme)))
                .frame(maxWidth: 148, alignment: .leading)
            }
            .buttonStyle(.plain)

            TextField("Message runner…", text: $composerText, axis: .vertical)
                .lineLimit(1...8)
                .font(.system(size: 13))
                .foregroundStyle(OrbitCodePalette.text(scheme))
                .focused($composerFocused)
                .submitLabel(.send)
                .onSubmit { sendPrompt() }

            Button {
                if code.isStreaming {
                    code.abortCurrentTurn()
                } else {
                    sendPrompt()
                }
            } label: {
                ZStack {
                    Circle()
                        .fill(OrbitCodePalette.primary(scheme))
                        .frame(width: 32, height: 32)
                    if code.isStreaming {
                        RoundedRectangle(cornerRadius: 2.5)
                            .fill(OrbitCodePalette.primaryInk(scheme))
                            .frame(width: 10, height: 10)
                    } else {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                    }
                }
                .opacity(!code.isStreaming && composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.5 : 1)
            }
            .buttonStyle(.plain)
            .disabled(!code.isStreaming && composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.leading, 7)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(OrbitCodePalette.elev3(scheme).opacity(0.94)))
    }

    private func inlineMarkdownNS(_ text: String, size: CGFloat, color: UIColor, lineSpacing: CGFloat) -> NSAttributedString {
        let baseFont = UIFont.systemFont(ofSize: size, weight: .regular)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        let accentUI = UIColor(OrbitColors.accent)
        let codeFG: UIColor = scheme == .dark
            ? UIColor(red: 0.84, green: 0.90, blue: 1.0, alpha: 1.0)
            : UIColor(red: 0.11, green: 0.24, blue: 0.47, alpha: 1.0)

        guard let attr = try? AttributedString(
            markdown: text,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) else {
            return NSAttributedString(
                string: text,
                attributes: [.font: baseFont, .foregroundColor: color, .paragraphStyle: style]
            )
        }

        let result = NSMutableAttributedString()
        let baseTraits = baseFont.fontDescriptor.symbolicTraits
        for run in attr.runs {
            let piece = String(attr[run.range].characters)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: baseFont,
                .foregroundColor: color,
                .paragraphStyle: style
            ]
            if let intent = run.inlinePresentationIntent {
                var traits = baseTraits
                if intent.contains(.stronglyEmphasized) { traits.insert(.traitBold) }
                if intent.contains(.emphasized) { traits.insert(.traitItalic) }
                if traits != baseTraits,
                   let descriptor = baseFont.fontDescriptor.withSymbolicTraits(traits) {
                    attrs[.font] = UIFont(descriptor: descriptor, size: size)
                }
                if intent.contains(.strikethrough) {
                    attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                }
                if intent.contains(.code) {
                    attrs[.font] = UIFont.monospacedSystemFont(ofSize: max(11, size - 1), weight: .regular)
                    attrs[.backgroundColor] = accentUI.withAlphaComponent(0.15)
                    attrs[.foregroundColor] = codeFG
                }
            }
            if let link = run.link {
                attrs[.link] = link
                attrs[.foregroundColor] = accentUI
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: piece, attributes: attrs))
        }
        return result
    }

    private func sendPrompt() {
        let trimmed = composerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        // Handle /permissions and /mode slash commands locally.
        if trimmed.hasPrefix("/") {
            let parts = trimmed.split(maxSplits: 1, whereSeparator: { $0.isWhitespace }).map(String.init)
            let cmd = parts[0].lowercased()
            if cmd == "/permissions" || cmd == "/permission" || cmd == "/mode" {
                composerText = ""
                composerFocused = false
                if parts.count == 2 {
                    let arg = parts[1].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    if let parsed = ApprovalMode.parse(arg) {
                        code.setMode(parsed)
                        return
                    }
                }
                showPermissionsSheet = true
                return
            }
        }

        let txt = composerText
        composerText = ""
        composerFocused = false
        autoFollow = true
        showScrollToBottom = false
        code.sendPrompt(txt)
    }
}

// MARK: - Subcomponents

private struct CodeThinkingDisclosure: View {
    @Environment(\.colorScheme) private var scheme
    let text: String
    var isStreaming: Bool = false
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { expanded.toggle() }
            } label: {
                HStack(spacing: 6) {
                    if isStreaming {
                        ProgressView().controlSize(.mini).tint(OrbitCodePalette.text3(scheme))
                    }
                    Text("Thought process")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(OrbitCodePalette.text2(scheme))
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(OrbitCodePalette.text3(scheme))
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                HStack(alignment: .top, spacing: 0) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(OrbitCodePalette.surf3(scheme))
                        .frame(width: 2)
                    OrbitMarkdownView(text: text, muted: true)
                        .padding(.leading, 11)
                }
            }
        }
    }
}

private struct CodeToolRowView: View {
    @Environment(\.colorScheme) private var scheme
    let step: CodeToolStep
    @State private var expanded = false
    @State private var copied = false

    private var headerSummary: String? {
        let s = step.summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let lowS = s.lowercased()
        let lowVerb = step.shortVerb.lowercased()
        let lowName = step.name.lowercased()
        // Never duplicate "read read", "edit edit", or "exec bash".
        if lowS == lowVerb || lowS == lowName { return nil }
        return s
    }

    private var showArgsBlock: Bool {
        guard let args = step.args?.trimmingCharacters(in: .whitespacesAndNewlines), !args.isEmpty else {
            return false
        }
        // Skip redundant JSON args for read/edit when the target path is already in the header.
        if (step.verbKind == .read || step.verbKind == .edit), headerSummary != nil, args.count < 160 {
            return false
        }
        return true
    }

    private var displayOutput: String? {
        guard let out = step.output?.trimmingCharacters(in: .whitespacesAndNewlines), !out.isEmpty else {
            return nil
        }
        if step.diff != nil { return nil }
        return String(out.prefix(4000))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.15)) { expanded.toggle() }
            } label: {
                HStack(spacing: 8) {
                    Text(step.shortVerb)
                        .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(verbColors.fg)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(verbColors.bg))

                    if let summary = headerSummary {
                        Text(summary)
                            .font(.system(size: 11.2, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.text2(scheme))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }

                    Spacer(minLength: 6)

                    if step.running {
                        ProgressView().controlSize(.mini).tint(OrbitCodePalette.text3(scheme))
                    } else if step.isError {
                        Text("err")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.redText)
                    } else if let ms = step.durationMs {
                        Text("\(ms)ms")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.text3(scheme))
                    }

                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(OrbitCodePalette.text4(scheme))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 8.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded && (showArgsBlock || displayOutput != nil) {
                VStack(alignment: .leading, spacing: 6) {
                    if showArgsBlock, let args = step.args {
                        ScrollView(.vertical, showsIndicators: true) {
                            SelectableTextView(
                                text: args,
                                font: .monospacedSystemFont(ofSize: 10.8, weight: .regular),
                                color: UIColor(OrbitCodePalette.text2(scheme))
                            )
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 140)
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(OrbitCodePalette.cmdBg(scheme)))
                    }
                    if let out = displayOutput {
                        VStack(alignment: .trailing, spacing: 4) {
                            ScrollView(.vertical, showsIndicators: true) {
                                SelectableTextView(
                                    text: out,
                                    font: .monospacedSystemFont(ofSize: 10.8, weight: .regular),
                                    color: UIColor(step.isError ? OrbitCodePalette.redText : OrbitCodePalette.text2(scheme))
                                )
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .frame(maxHeight: 240)
                            Button {
                                UIPasteboard.general.string = out
                                copied = true
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { copied = false }
                            } label: {
                                Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(OrbitCodePalette.cmdBg(scheme)))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 9)
            }
        }
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
    }

    private var verbColors: (fg: Color, bg: Color) {
        switch step.verbKind {
        case .edit: return (OrbitCodePalette.blueText, OrbitCodePalette.blueSoft)
        case .exec: return (OrbitCodePalette.amberText, OrbitCodePalette.amberSoft)
        case .read: return (OrbitCodePalette.text2(scheme), OrbitCodePalette.surf2(scheme))
        }
    }
}

private struct CodeInlineDiffPreviewCard: View {
    @Environment(\.colorScheme) private var scheme
    let parsed: ParsedDiff
    var onTap: () -> Void

    private var previewLines: [DiffLine] {
        let dels = parsed.lines.filter { $0.kind == .del }
        let adds = parsed.lines.filter { $0.kind == .add }
        if !dels.isEmpty && !adds.isEmpty {
            return Array(dels.prefix(2)) + Array(adds.prefix(2))
        }
        return Array((dels + adds).prefix(4))
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    Text(parsed.file)
                        .font(.system(size: 11.4, weight: .semibold, design: .monospaced))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    Text("Inspect diff ›")
                        .font(.system(size: 10.8))
                        .foregroundStyle(OrbitCodePalette.text3(scheme))
                }

                if !previewLines.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(previewLines) { line in
                            Text("\(line.sign)  \(line.text)")
                                .font(.system(size: 10.2, design: .monospaced))
                                .foregroundStyle(line.kind == .add ? OrbitCodePalette.greenText : OrbitCodePalette.redText)
                                .lineLimit(1)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(line.kind == .add ? OrbitCodePalette.greenSoft : OrbitCodePalette.redSoft)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private func scrollCodeToBottomNoAnim(_ proxy: ScrollViewProxy) {
    var txn = Transaction()
    txn.disablesAnimations = true
    withTransaction(txn) {
        proxy.scrollTo("code-bottom", anchor: .bottom)
    }
}

private struct CodeBottomOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        if let next = nextValue() {
            value = next
        }
    }
}
