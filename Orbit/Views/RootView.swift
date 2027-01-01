import SwiftUI
import PhotosUI

private enum DrawerDragMode {
    case undecided
    case opening
    case closing
    case ignored
}

private final class ScrollMetrics {
    var bottomMaxY: CGFloat? = nil
    var lastAutoScrollAt: TimeInterval = 0
}

struct RootView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    @StateObject private var speech = SpeechDictation()

    @State private var inputText = ""
    @State private var greeting = OrbitGreetings.pick()
    @State private var pendingPhotos: [PhotosPickerItem] = []
    @State private var pendingAttachments: [ImageAttachment] = []
    @State private var isUploadingImage = false
    @State private var showScrollToBottom = false
    @State private var autoFollow = true
    @State private var isUserDragging = false
    @State private var scrollMetrics = ScrollMetrics()
    @State private var bottomDockHeight: CGFloat = 108
    @State private var drawerOffsetOverride: CGFloat? = nil
    @State private var drawerDragMode: DrawerDragMode = .undecided
    @FocusState private var composerFocused: Bool

    private var isDraggingDrawer: Bool {
        drawerOffsetOverride != nil
    }

    private func drawerOffset(width: CGFloat) -> CGFloat {
        if let override = drawerOffsetOverride {
            return override
        }
        return store.showDrawer ? 0 : -width
    }

    private func drawerBackdropProgress(width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        let progress = (drawerOffset(width: width) + width) / width
        return max(0, min(1, progress))
    }

    private var canSwipeOpenDrawer: Bool {
        !store.showDrawer
            && !store.showSearch
            && store.activeSheet == nil
            && !(store.rootMode == .code && store.code.selectedSessionId != nil)
            && !SelectableUITextView.hasAnySelection
    }

    private func drawerGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                let dx = value.translation.width
                let dy = value.translation.height

                if drawerDragMode == .undecided {
                    if store.showDrawer {
                        if abs(dx) > abs(dy) * 1.15 && dx < 0 {
                            drawerDragMode = .closing
                        } else if abs(dy) > abs(dx) {
                            drawerDragMode = .ignored
                            return
                        } else {
                            return
                        }
                    } else if canSwipeOpenDrawer && value.startLocation.x <= 14 && dx > 0 && abs(dx) > abs(dy) * 1.8 {
                        drawerDragMode = .opening
                        composerFocused = false
                    } else {
                        if abs(dy) > 8 || value.startLocation.x > 14 {
                            drawerDragMode = .ignored
                        }
                        return
                    }
                }

                guard drawerDragMode == .opening || drawerDragMode == .closing else { return }

                let targetOffset: CGFloat = drawerDragMode == .opening
                    ? min(0, -width + max(0, dx))
                    : max(-width, min(0, dx))

                var txn = Transaction()
                txn.disablesAnimations = true
                withTransaction(txn) {
                    drawerOffsetOverride = targetOffset
                }
            }
            .onEnded { value in
                let mode = drawerDragMode
                drawerDragMode = .undecided

                guard mode == .opening || mode == .closing else {
                    if drawerOffsetOverride != nil {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                            drawerOffsetOverride = nil
                        }
                    }
                    return
                }

                let dx = value.translation.width
                let predicted = value.predictedEndTranslation.width
                let currentOffset = drawerOffsetOverride ?? (store.showDrawer ? 0 : -width)
                let shouldOpen: Bool
                if mode == .opening {
                    shouldOpen = currentOffset >= -width * 0.55 || dx > width * 0.30 || predicted > width * 0.50
                } else {
                    shouldOpen = !(currentOffset <= -width * 0.35 || dx < -width * 0.28 || predicted < -width * 0.45)
                }

                if shouldOpen {
                    composerFocused = false
                }

                // Clear the drag override and commit the target drawer state in the same animated
                // transaction so SwiftUI animates from the exact release position instead of jumping.
                withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                    store.showDrawer = shouldOpen
                    drawerOffsetOverride = nil
                }
            }
    }

    var body: some View {
        Group {
            if store.isCheckingAuth {
                ZStack {
                    OrbitColors.bg(scheme).ignoresSafeArea()
                    VStack(spacing: 16) {
                        OrbitMarkView(
                            color: scheme == .dark ? .white : OrbitColors.primaryText(scheme),
                            size: 86
                        )
                        ProgressView()
                            .tint(OrbitColors.secondaryText(scheme))
                    }
                }
            } else if !store.isAuthenticated {
                PairingView()
            } else {
                authenticatedWorkspace
            }
        }
    }

    private var authenticatedWorkspace: some View {
        GeometryReader { geo in
            let drawerWidth = min(336, geo.size.width * 0.83)
            let backdropAlpha = 0.46 * Double(drawerBackdropProgress(width: drawerWidth))

            ZStack(alignment: .leading) {
                OrbitColors.bg(scheme).ignoresSafeArea()

                // Main workspace (Chat or Orbit Code)
                if store.rootMode == .code {
                    CodeRunnersView(code: store.code)
                } else {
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
                }

                // Drawer backdrop (tracks interactive swipe opacity)
                if store.showDrawer || isDraggingDrawer {
                    Color.black.opacity(backdropAlpha)
                        .ignoresSafeArea()
                        .contentShape(Rectangle())
                        .onTapGesture {
                            withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                                store.showDrawer = false
                            }
                        }
                        .zIndex(20)
                }

                // Slide-over sidebar drawer (stays mounted for instant 120fps edge swipe)
                SidebarDrawer(code: store.code)
                    .offset(x: drawerOffset(width: drawerWidth))
                    .opacity(store.showDrawer || isDraggingDrawer ? 1 : 0)
                    .allowsHitTesting(store.showDrawer)
                    .accessibilityHidden(!store.showDrawer)
                    .zIndex(30)

                // Full-screen Claude-style search overlay
                if store.showSearch {
                    SearchView()
                        .transition(.opacity)
                        .zIndex(40)
                }
            }
            .simultaneousGesture(drawerGesture(width: drawerWidth))
            .animation(.spring(response: 0.30, dampingFraction: 0.88), value: store.showDrawer)
            .animation(.easeInOut(duration: 0.2), value: store.showSearch)
            .onChange(of: store.showDrawer) { _, isOpen in
                if isOpen && !store.isDemoMode {
                    Task { await store.code.refreshRunners(silent: true) }
                }
            }
            .onChange(of: store.currentConversation?.id) { oldId, newId in
                if oldId != nil && newId == nil {
                    greeting = OrbitGreetings.pick()
                }
            }
        }
        .sheet(item: $store.activeSheet) { sheet in
            sheetView(for: sheet)
        }
        .onChange(of: pendingPhotos) { _, items in
            guard !items.isEmpty else { return }
            Task {
                isUploadingImage = true
                defer {
                    isUploadingImage = false
                    pendingPhotos.removeAll()
                }
                for item in items {
                    do {
                        if let data = try await item.loadTransferable(type: Data.self) {
                            let att = try await store.uploadImageData(data)
                            pendingAttachments.append(att)
                        } else {
                            store.errorBanner = "Couldn't load the selected photo. Please try another image."
                        }
                    } catch {
                        store.errorBanner = error.localizedDescription
                    }
                }
            }
        }
        .onChange(of: store.selectedModelAllowsImages) { _, allowsImages in
            if !allowsImages && !pendingAttachments.isEmpty {
                let count = pendingAttachments.count
                pendingAttachments.removeAll()
                let label = store.selectedModelDisplayName
                store.infoBanner = "Removed \(count) \(count == 1 ? "image" : "images"): \(label) doesn't support images."
            }
        }
        .onChange(of: speech.errorMessage) { _, msg in
            if let msg {
                store.errorBanner = msg
                speech.errorMessage = nil
            }
        }
    }

    // MARK: - Top Bar

    private var floatingTopBar: some View {
        VStack(spacing: 6) {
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

                Spacer()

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

            if let info = store.infoBanner {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(OrbitColors.green)
                    Text(info)
                        .font(.system(size: 12.5))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .lineLimit(2)
                    Spacer()
                    Button {
                        store.infoBanner = nil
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
            }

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
            }

            if store.hasLegacyState && !store.dismissMigrationBanner && store.currentConversation == nil {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.doc")
                        .font(.system(size: 14))
                        .foregroundStyle(OrbitColors.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Import \(store.legacyChatCount) local v0.1.x \(store.legacyChatCount == 1 ? "chat" : "chats")")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                        Text("Move older on-device chats into Orbit Hub.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                    }
                    Spacer()
                    Button {
                        Task { await store.migrateLegacyStateToHub() }
                    } label: {
                        if store.isMigratingLegacy {
                            ProgressView().controlSize(.mini)
                        } else {
                            Text("Import")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(OrbitColors.accent))
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(store.isMigratingLegacy)
                    Button {
                        store.dismissMigrationBanner = true
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .orbitGlass(cornerRadius: 14)
                .padding(.horizontal, 14)
            }

            Spacer()
        }
    }

    // MARK: - Chat Content / Empty Home

    @ViewBuilder
    private var chatContent: some View {
        if store.isLoadingConversation {
            ProgressView()
                .tint(OrbitColors.secondaryText(scheme))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let conv = store.currentConversation, !conv.messages.isEmpty {
            let items = displayItems(from: conv.messages, isStreaming: store.isStreaming)
            GeometryReader { outerGeo in
                ScrollViewReader { proxy in
                    ZStack(alignment: .bottom) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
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
                                    .frame(height: max(150, bottomDockHeight + 36))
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
                                .onChanged { value in
                                    if !isUserDragging { isUserDragging = true }
                                    if value.translation.height > 4 && autoFollow {
                                        autoFollow = false
                                    }
                                }
                                .onEnded { _ in
                                    if isUserDragging { isUserDragging = false }
                                }
                        )
                        .onPreferenceChange(BottomOffsetKey.self) { maxY in
                            scrollMetrics.bottomMaxY = maxY
                            guard let maxY else {
                                if !autoFollow && !showScrollToBottom { showScrollToBottom = true }
                                return
                            }
                            let dist = maxY - outerGeo.size.height
                            let overflowing = dist > 2
                            let nearBottom = dist <= 40
                            let shouldShow = dist > 120
                            if showScrollToBottom != shouldShow {
                                showScrollToBottom = shouldShow
                            }
                            if !isUserDragging && !autoFollow && nearBottom && dist >= -24 {
                                autoFollow = true
                            } else if !overflowing && !autoFollow && !isUserDragging && showScrollToBottom {
                                showScrollToBottom = false
                            }
                        }
                        .onAppear {
                            autoFollow = true
                            showScrollToBottom = false
                            DispatchQueue.main.async {
                                if let maxY = scrollMetrics.bottomMaxY, maxY > outerGeo.size.height + 2 {
                                    scrollToBottomNoAnim(proxy)
                                }
                            }
                        }
                        .onChange(of: streamingScrollKey(conv.messages.last)) { _, _ in
                            guard store.isStreaming && autoFollow && !isUserDragging else { return }
                            guard let maxY = scrollMetrics.bottomMaxY, maxY > outerGeo.size.height + 2 else { return }
                            let now = Date().timeIntervalSinceReferenceDate
                            guard now - scrollMetrics.lastAutoScrollAt >= 0.12 else { return }
                            scrollMetrics.lastAutoScrollAt = now
                            scrollToBottomNoAnim(proxy)
                        }
                        .onChange(of: conv.id) { _, _ in
                            autoFollow = true
                            showScrollToBottom = false
                            scrollMetrics.lastAutoScrollAt = 0
                            DispatchQueue.main.async {
                                if let maxY = scrollMetrics.bottomMaxY, maxY > outerGeo.size.height + 2 {
                                    scrollToBottomNoAnim(proxy)
                                }
                            }
                        }

                        if showScrollToBottom {
                            Button {
                                autoFollow = true
                                isUserDragging = false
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
                            .padding(.bottom, bottomDockHeight + 10)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                        }
                    }
                }
            }
        } else {
            VStack(spacing: 16) {
                OrbitMarkView(
                    color: scheme == .dark ? .white : OrbitColors.primaryText(scheme),
                    size: 118
                )
                Text(store.isDemoMode ? "What can I help with?" : greeting)
                    .font(.system(size: 27, weight: .bold))
                    .tracking(-0.6)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                if let model = store.selectedModel {
                    let suffix = model.providerName.map { " · \($0)" } ?? ""
                    Text("\(model.resolvedDisplayName)\(suffix)")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                } else {
                    Button {
                        store.activeSheet = .modelPicker
                    } label: {
                        Text("Select a model to start chatting")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(OrbitColors.accent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, max(100, bottomDockHeight + 16))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { composerFocused = false }
        }
    }

    // MARK: - Bottom Composer Dock

    private var bottomDock: some View {
        VStack(spacing: 9) {
            Spacer()

            if store.currentConversation == nil && inputText.isEmpty && pendingAttachments.isEmpty && store.pendingQuotes.isEmpty {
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
                if !pendingAttachments.isEmpty || isUploadingImage {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(pendingAttachments) { att in
                                ZStack(alignment: .topTrailing) {
                                    AuthenticatedImageView(attachment: att, width: 56, height: 56, cornerRadius: 10)
                                    Button {
                                        pendingAttachments.removeAll { $0.id == att.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 16))
                                            .foregroundStyle(.white, .black.opacity(0.7))
                                    }
                                    .buttonStyle(.plain)
                                    .offset(x: 4, y: -4)
                                }
                            }
                            if isUploadingImage {
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(OrbitColors.surfaceElevated(scheme))
                                    .frame(width: 56, height: 56)
                                    .overlay(ProgressView().controlSize(.small))
                            }
                        }
                        .padding(.top, 2)
                    }
                }

                if !store.pendingQuotes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(store.pendingQuotes.enumerated()), id: \.offset) { idx, quote in
                            HStack(alignment: .top, spacing: 8) {
                                Text(quote)
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                                    .lineLimit(3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.leading, 10)
                                    .overlay(alignment: .leading) {
                                        RoundedRectangle(cornerRadius: 1)
                                            .fill(OrbitColors.secondaryText(scheme).opacity(0.55))
                                            .frame(width: 2)
                                    }
                                Button {
                                    store.removePendingQuote(at: idx)
                                } label: {
                                    Image(systemName: "xmark")
                                        .font(.system(size: 10.5, weight: .semibold))
                                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                        .padding(4)
                                }
                                .buttonStyle(.plain)
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.vertical, 2)
                        }
                    }
                    .padding(.top, 2)
                }

                TextField("Ask Orbit anything", text: $inputText, axis: .vertical)
                    .lineLimit(1...10)
                    .font(.system(size: 15.5))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                    .focused($composerFocused)
                    .submitLabel(.return)
                    .onChange(of: store.pendingQuotes.count) { oldCount, newCount in
                        if newCount > oldCount {
                            composerFocused = true
                        }
                    }

                HStack {
                    HStack(spacing: 8) {
                        if store.selectedModelAllowsImages {
                            PhotosPicker(selection: $pendingPhotos, maxSelectionCount: 4, matching: .images) {
                                Image(systemName: "plus")
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                    .frame(width: 32, height: 32)
                                    .background(Circle().fill(scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.06)))
                                    .overlay(Circle().strokeBorder(OrbitColors.border(scheme), lineWidth: 0.6))
                            }
                            .disabled(isUploadingImage)
                        }

                        Button {
                            composerFocused = false
                            store.activeSheet = .modelPicker
                        } label: {
                            HStack(spacing: 6) {
                                Text(store.selectedModelDisplayName)
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                            .frame(maxWidth: 205, alignment: .leading)
                            .padding(.horizontal, 4)
                            .frame(height: 32)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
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
                                store.stopGeneration()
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
                        .disabled(isUploadingImage || store.isSending)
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
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: DockHeightKey.self, value: geo.size.height)
                }
            )
        }
        .onPreferenceChange(DockHeightKey.self) { h in
            if h > 0 && abs(h - bottomDockHeight) > 0.5 {
                bottomDockHeight = h
            }
        }
    }

    private func scrollToBottomNoAnim(_ proxy: ScrollViewProxy) {
        var txn = Transaction()
        txn.disablesAnimations = true
        withTransaction(txn) {
            proxy.scrollTo("orbit-bottom", anchor: .bottom)
        }
    }

    private func streamingScrollKey(_ msg: ChatMessage?) -> String {
        guard let msg else { return "" }
        let blocksCount = msg.blocks?.count ?? 0
        let lastBlockLen = msg.blocks?.last?.text?.utf8.count ?? 0
        let reasoningLen = msg.reasoning?.utf8.count ?? 0
        return "\(msg.id):\(msg.content.utf8.count):\(reasoningLen):\(blocksCount):\(lastBlockLen)"
    }

    private enum DisplayItem: Identifiable {
        case user(ChatMessage)
        case assistant(AssistantTurn)

        var id: String {
            switch self {
            case .user(let m): return m.id
            case .assistant(let t): return t.id
            }
        }
    }

    private func displayItems(from messages: [ChatMessage], isStreaming: Bool) -> [DisplayItem] {
        var out: [DisplayItem] = []
        var reasoningParts: [String] = []
        var toolCalls: [HubToolCall] = []
        var contentParts: [String] = []
        var blocks: [MessageBlock] = []
        var allHaveBlocks = true
        var lastStats: GenerationStats?
        var turnId: String?

        func flushAssistant(isLast: Bool) {
            guard let id = turnId else { return }
            let reasoning = reasoningParts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            let content = contentParts.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(.assistant(AssistantTurn(
                id: id,
                reasoning: reasoning.isEmpty ? nil : reasoning,
                toolCalls: toolCalls,
                blocks: (allHaveBlocks && !blocks.isEmpty) ? blocks : nil,
                content: content,
                stats: lastStats,
                isLastAssistant: isLast,
                isStreaming: isLast && isStreaming
            )))
            reasoningParts.removeAll()
            toolCalls.removeAll()
            contentParts.removeAll()
            blocks.removeAll()
            allHaveBlocks = true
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
                if let blks = msg.blocks, !blks.isEmpty {
                    blocks.append(contentsOf: blks)
                } else {
                    allHaveBlocks = false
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
        let quotes = store.pendingQuotes
        let rawText = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        let atts = store.selectedModelAllowsImages ? pendingAttachments : []
        guard !rawText.isEmpty || !atts.isEmpty || !quotes.isEmpty else { return }
        let formatted: String = {
            var blocks = quotes.map { q in
                q.components(separatedBy: .newlines).map { "> \($0)" }.joined(separator: "\n")
            }
            if !rawText.isEmpty { blocks.append(rawText) }
            return blocks.joined(separator: "\n\n")
        }()
        speech.stop()
        inputText = ""
        store.pendingQuotes.removeAll()
        pendingAttachments.removeAll()
        composerFocused = false
        autoFollow = true
        showScrollToBottom = false
        store.sendMessage(text: formatted, attachments: atts)
    }

    @ViewBuilder
    private func sheetView(for sheet: ActiveSheet) -> some View {
        switch sheet {
        case .modelPicker:
            ModelPickerSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .chatSettings:
            ChatSettingsSheet()
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        case .mcpServers:
            MCPServersView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .memories:
            MemoriesView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .settings:
            SettingsView()
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        case .editMessage(let message):
            EditMessageSheet(message: message)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }
}

private struct BottomOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat? = nil
    static func reduce(value: inout CGFloat?, nextValue: () -> CGFloat?) {
        if let next = nextValue() {
            value = next
        }
    }
}

private struct DockHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 108
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}
