import SwiftUI

struct SearchView: View {
    enum SortOrder: String, CaseIterable, Identifiable {
        case recent = "Most recent"
        case title = "Title (A–Z)"
        var id: String { rawValue }
    }

    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore

    @State private var query = ""
    @State private var results: [SearchResult] = []
    @State private var isSearching = false
    @State private var sortOrder: SortOrder = .recent
    @State private var debounceTask: Task<Void, Never>?
    @FocusState private var fieldFocused: Bool

    private var trimmedQuery: String {
        query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var sortedRecents: [ConversationSummary] {
        switch sortOrder {
        case .recent:
            return store.conversations
        case .title:
            return store.conversations.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    private var sortedResults: [SearchResult] {
        switch sortOrder {
        case .recent:
            return results
        case .title:
            return results.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
        }
    }

    var body: some View {
        ZStack {
            OrbitColors.bg(scheme).ignoresSafeArea()

            VStack(spacing: 0) {
                // Top bar: circular sort/filter menu + rounded pill search field + circular close button
                HStack(spacing: 10) {
                    Menu {
                        ForEach(SortOrder.allCases) { order in
                            Button {
                                sortOrder = order
                            } label: {
                                if sortOrder == order {
                                    Label(order.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(order.rawValue)
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .frame(width: 40, height: 40)
                            .orbitCard(cornerRadius: 20)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        TextField("Search chats", text: $query)
                            .font(.system(size: 15))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .focused($fieldFocused)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                        if !query.isEmpty {
                            Button {
                                query = ""
                                results = []
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 40)
                    .orbitCard(cornerRadius: 20)

                    Button {
                        fieldFocused = false
                        withAnimation(.easeInOut(duration: 0.2)) {
                            store.showSearch = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .frame(width: 40, height: 40)
                            .orbitCard(cornerRadius: 20)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 12)

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if trimmedQuery.isEmpty {
                            Text("Recents")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                .padding(.horizontal, 18)
                                .padding(.top, 8)
                                .padding(.bottom, 6)

                            if sortedRecents.isEmpty {
                                emptyState(text: "No recent conversations")
                            } else {
                                ForEach(sortedRecents) { conv in
                                    Button {
                                        openConversation(conv.id)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Image(systemName: "bubble.left")
                                                .font(.system(size: 15))
                                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                                .frame(width: 22)
                                            Text(conv.title)
                                                .font(.system(size: 15))
                                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                                .lineLimit(1)
                                                .truncationMode(.tail)
                                            Spacer()
                                            if conv.streaming == true {
                                                Circle()
                                                    .fill(OrbitColors.accent)
                                                    .frame(width: 7, height: 7)
                                            }
                                        }
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 12)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        } else {
                            HStack {
                                Text("Results")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                if isSearching {
                                    ProgressView().controlSize(.mini).padding(.leading, 4)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 18)
                            .padding(.top, 8)
                            .padding(.bottom, 6)

                            if !isSearching, let searchError = store.searchError, !searchError.isEmpty {
                                HStack(spacing: 8) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.system(size: 12.5))
                                        .foregroundStyle(OrbitColors.red)
                                    Text(searchError)
                                        .font(.system(size: 13.5))
                                        .foregroundStyle(OrbitColors.red)
                                }
                                .padding(.horizontal, 18)
                                .padding(.vertical, 14)
                            } else if !isSearching && sortedResults.isEmpty {
                                emptyState(text: "No matches for \"\(trimmedQuery)\"")
                            } else {
                                ForEach(sortedResults) { item in
                                    Button {
                                        openConversation(item.conversationId)
                                    } label: {
                                        HStack(alignment: .top, spacing: 12) {
                                            Image(systemName: "bubble.left")
                                                .font(.system(size: 15))
                                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                                .frame(width: 22)
                                                .padding(.top, 2)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(item.title)
                                                    .font(.system(size: 15, weight: .medium))
                                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                                    .lineLimit(1)
                                                if let snippet = item.snippet, !snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                                    Text(snippet)
                                                        .font(.system(size: 13))
                                                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                                        .lineLimit(2)
                                                }
                                            }
                                            Spacer()
                                        }
                                        .padding(.horizontal, 18)
                                        .padding(.vertical, 11)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(.bottom, 32)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                fieldFocused = true
            }
        }
        .onDisappear {
            debounceTask?.cancel()
            debounceTask = nil
        }
        .onChange(of: query) { _, newValue in
            debounceTask?.cancel()
            let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                isSearching = false
                results = []
                store.searchError = nil
                return
            }
            isSearching = true
            store.searchError = nil
            debounceTask = Task {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard !Task.isCancelled else { return }
                let found = await store.searchConversations(query: trimmed)
                guard !Task.isCancelled else { return }
                results = found
                isSearching = false
            }
        }
    }

    private func emptyState(text: String) -> some View {
        Text(text)
            .font(.system(size: 14))
            .foregroundStyle(OrbitColors.tertiaryText(scheme))
            .padding(.horizontal, 18)
            .padding(.vertical, 16)
    }

    private func openConversation(_ id: String) {
        fieldFocused = false
        store.selectConversation(id)
        withAnimation(.easeInOut(duration: 0.2)) {
            store.showSearch = false
            store.showDrawer = false
        }
    }
}
