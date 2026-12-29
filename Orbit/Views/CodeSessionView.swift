import SwiftUI

struct CodeSessionView: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var code: CodeStore

    @State private var composerText = ""
    @State private var uiInputText = ""
    @State private var isSubmittingUi = false
    @State private var didScrollInitial = false
    private let showModeBar = true
    @FocusState private var composerFocused: Bool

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
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        Color.clear.frame(height: showModeBar ? 102 : 60)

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
                        }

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
                    }
                    .padding(.horizontal, 14)
                }
                .scrollDismissesKeyboard(.interactively)
                .onAppear {
                    if !code.transcript.isEmpty && !didScrollInitial {
                        didScrollInitial = true
                        DispatchQueue.main.async {
                            proxy.scrollTo("code-bottom", anchor: .bottom)
                        }
                    }
                }
                .onChange(of: code.selectedSessionId) { _, _ in
                    didScrollInitial = false
                }
                .onChange(of: code.transcript.count) { _, newCount in
                    if newCount > 0 && !didScrollInitial {
                        didScrollInitial = true
                        DispatchQueue.main.async {
                            proxy.scrollTo("code-bottom", anchor: .bottom)
                        }
                    } else if code.isStreaming {
                        proxy.scrollTo("code-bottom", anchor: .bottom)
                    }
                }
            }

            CodeEdgeScrims(
                topHeight: showModeBar ? 142 : 108,
                bottomHeight: code.activePendingUiRequest != nil ? 220 : 120
            )

            // Floating top bar + tonal approval mode switcher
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

                if showModeBar {
                    modeSwitcherBar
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

            // Bottom dock: Approval Card + Follow-up Composer
            VStack(spacing: 8) {
                Spacer()

                if let req = code.activePendingUiRequest {
                    approvalCard(req)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                composerBar
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
            .animation(.spring(response: 0.28, dampingFraction: 0.88), value: code.activePendingUiRequest?.requestId)
        }
    }

    // MARK: - Approval Mode Segmented Control

    private var modeSwitcherBar: some View {
        HStack(spacing: 2) {
            ForEach(ApprovalMode.allCases) { opt in
                let active = code.approvalMode == opt
                Button {
                    code.setMode(opt)
                } label: {
                    Text(opt.label)
                        .font(.system(size: 11.2, weight: .semibold))
                        .foregroundStyle(active ? Color(red: 0.035, green: 0.035, blue: 0.043) : OrbitCodePalette.text2(scheme))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(
                                active
                                    ? (opt == .yolo ? OrbitCodePalette.amber : OrbitCodePalette.primary(scheme))
                                    : .clear
                            )
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(OrbitCodePalette.elev2(scheme).opacity(0.92)))
    }

    // MARK: - Transcript Rows

    @ViewBuilder
    private func transcriptRow(_ item: CodeTranscriptItem) -> some View {
        switch item {
        case .user(_, let text, _):
            HStack {
                Spacer(minLength: 48)
                Text(inlineMarkdown(text))
                    .font(.system(size: 13.5))
                    .foregroundStyle(OrbitCodePalette.text(scheme))
                    .lineSpacing(2)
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
                    .textSelection(.enabled)
            }

        case .assistant(_, let text, let reasoning, let streaming, _):
            VStack(alignment: .leading, spacing: 8) {
                if let reasoning, !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    CodeThinkingDisclosure(text: reasoning, isStreaming: streaming && text.isEmpty)
                }
                if !text.isEmpty {
                    OrbitMarkdownView(text: text)
                        .textSelection(.enabled)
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
                Text(msg)
                    .font(.system(size: 12))
                    .foregroundStyle(OrbitCodePalette.text2(scheme))
                    .lineLimit(3)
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
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(OrbitCodePalette.cmdBg))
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
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(OrbitCodePalette.cmdBg))
                }
                .buttonStyle(.plain)
            }

            if p.isInput {
                HStack(spacing: 8) {
                    TextField(p.placeholder ?? "Enter value…", text: $uiInputText)
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.cmdBg))
                    Button {
                        let val = uiInputText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !val.isEmpty else { return }
                        isSubmittingUi = true
                        Task {
                            await code.respondToUiRequest(req, value: val)
                            uiInputText = ""
                            isSubmittingUi = false
                        }
                    } label: {
                        Text("Send")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.primary(scheme)))
                    }
                    .buttonStyle(.plain)
                    .disabled(isSubmittingUi || uiInputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            if !options.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(options, id: \.self) { opt in
                            Button {
                                isSubmittingUi = true
                                Task {
                                    await code.respondToUiRequest(req, confirmed: true, value: opt)
                                    isSubmittingUi = false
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
                            .disabled(isSubmittingUi)
                        }
                    }
                }
                Button {
                    isSubmittingUi = true
                    Task {
                        await code.respondToUiRequest(req, confirmed: false, cancelled: true)
                        isSubmittingUi = false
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
                .disabled(isSubmittingUi)
            } else if !p.isInput {
                HStack(spacing: 8) {
                    Button {
                        isSubmittingUi = true
                        Task {
                            await code.respondToUiRequest(req, confirmed: false, cancelled: true)
                            isSubmittingUi = false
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
                    .disabled(isSubmittingUi)

                    Button {
                        isSubmittingUi = true
                        Task {
                            await code.respondToUiRequest(req, confirmed: true)
                            isSubmittingUi = false
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if isSubmittingUi {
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
                    .disabled(isSubmittingUi)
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
                let order = ApprovalMode.allCases
                if let idx = order.firstIndex(of: code.approvalMode) {
                    let next = order[(idx + 1) % order.count]
                    code.setMode(next)
                }
            } label: {
                Text("\(code.approvalMode.shortLabel) · \(shortModelName)")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(code.approvalMode == .yolo ? OrbitCodePalette.amberText : OrbitCodePalette.text(scheme))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5.5)
                    .background(
                        Capsule().fill(
                            code.approvalMode == .yolo ? OrbitCodePalette.amberSoft : OrbitCodePalette.surf2(scheme)
                        )
                    )
                    .lineLimit(1)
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

    private func inlineMarkdown(_ text: String) -> AttributedString {
        if let attr = try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return attr
        }
        return AttributedString(text)
    }

    private func sendPrompt() {
        let txt = composerText
        guard !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        composerText = ""
        composerFocused = false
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

                    Text(step.summary)
                        .font(.system(size: 11.2, design: .monospaced))
                        .foregroundStyle(OrbitCodePalette.text2(scheme))
                        .lineLimit(1)
                        .truncationMode(.middle)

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
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 6) {
                    if let args = step.args, !args.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(args)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(OrbitCodePalette.text2(scheme))
                                .textSelection(.enabled)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(OrbitCodePalette.cmdBg))
                    }
                    if let out = step.output, !out.isEmpty, step.diff == nil {
                        ScrollView(.horizontal, showsIndicators: false) {
                            Text(String(out.prefix(2400)))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(step.isError ? OrbitCodePalette.redText : OrbitCodePalette.text2(scheme))
                                .textSelection(.enabled)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(OrbitCodePalette.cmdBg))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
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
