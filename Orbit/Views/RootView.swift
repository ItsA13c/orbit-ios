import SwiftUI
import PhotosUI

struct RootView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    @StateObject private var speech = SpeechDictation()

    @State private var inputText = ""
    @State private var pendingPhotos: [PhotosPickerItem] = []
    @State private var pendingAttachments: [ImageAttachment] = []
    @State private var showScrollToBottom = false
    @State private var autoFollow = true
    @FocusState private var composerFocused: Bool

    var body: some View {
        ZStack(alignment: .leading) {
            OrbitColors.bg(scheme).ignoresSafeArea()

            // Main chat area
            ZStack {
                chatContent

                // Full-bleed top & bottom frosted blur + OLED fade scrims
                VStack(spacing: 0) {
                    ZStack {
                        Rectangle()
                            .fill(.ultraThinMaterial)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .white, location: 0.0),
                                        .init(color: .white, location: 0.56),
                                        .init(color: .clear, location: 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        LinearGradient(
                            stops: [
                                .init(color: OrbitColors.bg(scheme).opacity(0.96), location: 0.0),
                                .init(color: OrbitColors.bg(scheme).opacity(0.82), location: 0.52),
                                .init(color: OrbitColors.bg(scheme).opacity(0.0), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .frame(height: 150)

                    Spacer()

                    ZStack {
                        Rectangle()
                            .fill(.ultraThinMaterial)
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.0),
                                        .init(color: .white, location: 0.36),
                                        .init(color: .white, location: 1.0)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                        LinearGradient(
                            stops: [
                                .init(color: OrbitColors.bg(scheme).opacity(0.0), location: 0.0),
                                .init(color: OrbitColors.bg(scheme).opacity(0.84), location: 0.44),
                                .init(color: OrbitColors.bg(scheme), location: 0.72),
                                .init(color: OrbitColors.bg(scheme), location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }
                    .frame(height: 200)
                }
                .ignoresSafeArea(edges: .vertical)
                .allowsHitTesting(false)

                floatingTopBar
                bottomDock
            }

            // Drawer backdrop
            if store.showDrawer {
                Color.black.opacity(0.46)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                            store.showDrawer = false
                        }
                    }
                    .transition(.opacity)
                    .zIndex(20)
            }

            // Slide-over sidebar drawer
            if store.showDrawer {
                SidebarDrawer()
                    .transition(.move(edge: .leading))
                    .zIndex(30)
            }
        }
        .animation(.spring(response: 0.30, dampingFraction: 0.88), value: store.showDrawer)
        .sheet(item: $store.activeSheet) { sheet in
            sheetView(for: sheet)
        }
        .onChange(of: pendingPhotos) { _, items in
            Task {
                for item in items {
                    if let data = try? await item.loadTransferable(type: Data.self),
                       let att = store.saveImageData(data) {
                        pendingAttachments.append(att)
                    }
                }
                pendingPhotos.removeAll()
            }
        }
        .onChange(of: speech.errorMessage) { _, msg in
            if let msg { store.errorBanner = msg }
        }
    }

    // MARK: - Top Bar

    private var floatingTopBar: some View {
        VStack {
            HStack(spacing: 8) {
                Button {
                    composerFocused = false
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                        store.showDrawer = true
                    }
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .frame(width: 38, height: 38)
                        .orbitGlassCircle()
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                Button {
                    composerFocused = false
                    store.activeSheet = .modelPicker
                } label: {
                    HStack(spacing: 7) {
                        if store.settings.globalMCPEnabled && store.activeMCPServerCount > 0 {
                            Circle()
                                .fill(OrbitColors.green)
                                .frame(width: 7, height: 7)
                        } else {
                            Image(systemName: "cloud")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                        }
                    Text(store.selectedModelId)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                }
                .padding(.horizontal, 12)
                .frame(height: 38)
                .frame(maxWidth: 228)
                .orbitGlass(cornerRadius: 19)
                }
                .buttonStyle(.plain)

                Spacer(minLength: 4)

                HStack(spacing: 6) {
                    Button {
                        composerFocused = false
                        store.activeSheet = .chatSettings
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .frame(width: 38, height: 38)
                            .orbitGlassCircle()
                    }
                    .buttonStyle(.plain)

                    if store.currentConversation != nil {
                        Button {
                            store.startNewChat()
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .frame(width: 38, height: 38)
                                .orbitGlassCircle()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)

            if let err = store.errorBanner {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(OrbitColors.red)
                    Text(err)
                        .font(.system(size: 12.5))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .lineLimit(2)
                    Spacer()
                    Button {
                        store.errorBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .orbitGlass(cornerRadius: 14)
                .padding(.horizontal, 14)
                .padding(.top, 4)
            }

            Spacer()
        }
    }

    // MARK: - Chat Content / Empty Home

    @ViewBuilder
    private var chatContent: some View {
        if let conv = store.currentConversation, !conv.messages.isEmpty {
            let items = displayItems(from: conv.messages, isStreaming: store.isStreaming)
            GeometryReader { outerGeo in
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottom) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 18) {
                                Color.clear.frame(height: 54)
                                ForEach(items) { item in
                                    switch item {
                                    case .user(let msg):
                                        MessageRowView(message: msg)
                                            .id(msg.id)
                                    case .assistant(let turn):
                                        AssistantTurnView(turn: turn)
                                            .id(turn.id)
                                    }
                                }
                                Color.clear
                                    .frame(height: 150)
                                    .id("orbit-bottom")
                                    .background(
                                        GeometryReader { geo in
                                            Color.clear.preference(
                                                key: BottomOffsetKey.self,
                                                value: geo.frame(in: .named("orbit-scroll")).maxY
                                            )
                                        }
                                    )
                            }
                            .padding(.horizontal, 16)
                            .transaction { txn in
                                if store.isStreaming { txn.animation = nil }
                            }
                        }
                        .coordinateSpace(name: "orbit-scroll")
                        .scrollDismissesKeyboard(.interactively)
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 6)
                                .onChanged { _ in
                                    if autoFollow { autoFollow = false }
                                }
                        )
                        .onPreferenceChange(BottomOffsetKey.self) { maxY in
                            let dist = maxY - outerGeo.size.height
                            let near = dist < 120
                            showScrollToBottom = !near
                            if near && !autoFollow && !store.isStreaming {
                                autoFollow = true
                            }
                        }
                        .onChange(of: conv.messages.last?.content) { _, _ in
                            if store.isStreaming && autoFollow {
                                proxy.scrollTo("orbit-bottom", anchor: .bottom)
                            }
                        }
                        .onChange(of: conv.id) { _, _ in
                            autoFollow = true
                            showScrollToBottom = false
                            proxy.scrollTo("orbit-bottom", anchor: .bottom)
                        }

                        if showScrollToBottom {
                            Button {
                                autoFollow = true
                                showScrollToBottom = false
                                withAnimation(.easeOut(duration: 0.22)) {
                                    proxy.scrollTo("orbit-bottom", anchor: .bottom)
                                }
                            } label: {
                                Image(systemName: "arrow.down")
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                    .frame(width: 34, height: 34)
                                    .orbitGlassCircle()
                            }
                            .buttonStyle(.plain)
                            .padding(.bottom, 108)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 18) {
                OrbitTileView(size: 74)
                Text("What can I help with?")
                    .font(.system(size: 27, weight: .bold))
                    .tracking(-0.6)
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                if let prov = store.selectedProvider {
                    Text("\(store.selectedModelId) · \(prov.name)")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                } else {
                    Button {
                        store.activeSheet = .customEndpoint
                    } label: {
                        Text("Connect an OpenAI-compatible endpoint")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(OrbitColors.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 100)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { composerFocused = false }
        }
    }

    // MARK: - Bottom Composer Dock

    private var bottomDock: some View {
        VStack(spacing: 9) {
            Spacer()

            if store.currentConversation == nil {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 7) {
                        suggestionChip("Write professionally")
                        suggestionChip("Surprise me")
                        suggestionChip("Summarize a topic")
                        suggestionChip("Explain with code")
                    }
                    .padding(.horizontal, 14)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                if !pendingAttachments.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(pendingAttachments) { att in
                                ZStack(alignment: .topTrailing) {
                                    if let ui = UIImage(contentsOfFile: store.imageURL(for: att).path) {
                                        Image(uiImage: ui)
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 56, height: 56)
                                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                    Button {
                                        pendingAttachments.removeAll { $0.id == att.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 16))
                                            .foregroundStyle(.white, .black.opacity(0.7))
                                    }
                                    .offset(x: 4, y: -4)
                                }
                            }
                        }
                        .padding(.top, 2)
                    }
                }

                TextField("Ask Orbit anything", text: $inputText, axis: .vertical)
                    .lineLimit(1...5)
                    .font(.system(size: 15.5))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                    .focused($composerFocused)
                    .submitLabel(.return)

                HStack {
                    HStack(spacing: 7) {
                        PhotosPicker(selection: $pendingPhotos, maxSelectionCount: 4, matching: .images) {
                            Image(systemName: "plus")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)))
                                .overlay(Circle().strokeBorder(OrbitColors.border(scheme), lineWidth: 0.6))
                        }
                    }

                    Spacer()

                    HStack(spacing: 7) {
                        Button {
                            speech.toggle { text in
                                inputText = text
                            }
                        } label: {
                            Image(systemName: speech.isRecording ? "waveform" : "mic")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(speech.isRecording ? OrbitColors.red : OrbitColors.primaryText(scheme))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(speech.isRecording ? OrbitColors.red.opacity(0.16) : (scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06))))
                                .overlay(Circle().strokeBorder(OrbitColors.border(scheme), lineWidth: 0.6))
                        }
                        .buttonStyle(.plain)

                        Button {
                            if store.isStreaming {
                                store.stopStreaming()
                            } else {
                                send()
                            }
                        } label: {
                            ZStack {
                                Circle()
                                    .fill(scheme == .dark ? Color(red: 0.96, green: 0.96, blue: 0.95) : Color(red: 0.07, green: 0.07, blue: 0.08))
                                    .frame(width: 34, height: 34)
                                if store.isStreaming {
                                    RoundedRectangle(cornerRadius: 2.5)
                                        .fill(scheme == .dark ? Color.black : Color.white)
                                        .frame(width: 11, height: 11)
                                } else {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 10)
            .padding(.top, 10)
            .padding(.bottom, 9)
            .orbitGlass(cornerRadius: 26)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }

    private enum DisplayItem: Identifiable {
        case user(ChatMessage)
        case assistant(AssistantTurn)

        var id: UUID {
            switch self {
            case .user(let m): return m.id
            case .assistant(let t): return t.id
            }
        }
    }

    private func displayItems(from messages: [ChatMessage], isStreaming: Bool) -> [DisplayItem] {
        var out: [DisplayItem] = []
        var reasoningParts: [String] = []
        var toolCalls: [ToolCallRecord] = []
        var contentParts: [String] = []
        var lastStats: GenerationStats?
        var turnId: UUID?

        func flushAssistant(isLast: Bool) {
            guard let id = turnId else { return }
            let reasoning = reasoningParts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let content = contentParts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(.assistant(AssistantTurn(
                id: id,
                reasoning: reasoning.isEmpty ? nil : reasoning,
                toolCalls: toolCalls,
                content: content,
                stats: lastStats,
                isLastAssistant: isLast,
                isStreaming: isLast && isStreaming
            )))
            reasoningParts.removeAll()
            toolCalls.removeAll()
            contentParts.removeAll()
            lastStats = nil
            turnId = nil
        }

        for msg in messages {
            switch msg.role {
            case .user:
                flushAssistant(isLast: false)
                out.append(.user(msg))
            case .assistant:
                if turnId == nil { turnId = msg.id }
                if let r = msg.reasoning, !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    reasoningParts.append(r)
                }
                if let tcs = msg.toolCalls {
                    toolCalls.append(contentsOf: tcs)
                }
                if !msg.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    contentParts.append(msg.content)
                }
                if let s = msg.stats { lastStats = s }
            case .tool, .system:
                continue
            }
        }
        flushAssistant(isLast: true)
        return out
    }

    private func suggestionChip(_ title: String) -> some View {
        Button {
            inputText = title
            send()
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(OrbitColors.primaryText(scheme))
                .padding(.horizontal, 13)
                .padding(.vertical, 8)
                .orbitCard(cornerRadius: 999)
        }
        .buttonStyle(.plain)
    }

    private func send() {
        let text = inputText
        let atts = pendingAttachments
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !atts.isEmpty else { return }
        speech.stop()
        inputText = ""
        pendingAttachments.removeAll()
        composerFocused = false
        autoFollow = true
        showScrollToBottom = false
        store.sendMessage(text: text, attachments: atts)
    }

    @ViewBuilder
    private func sheetView(for sheet: ActiveSheet) -> some View {
        switch sheet {
        case .modelPicker:
            ModelPickerSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .providers:
            ProvidersSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .customEndpoint:
            CustomEndpointSheet()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .chatSettings:
            ChatSettingsSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .mcpServers:
            MCPServersView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .settings:
            SettingsView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .images:
            ImagesGalleryView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
    }
}

private struct BottomOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}
