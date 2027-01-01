import SwiftUI
import UIKit

struct MemoriesView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    @State private var query = ""
    @State private var showComposer = false
    @State private var editingMemory: MemoryItem?
    @State private var errorMessage: String?
    @State private var searchTask: Task<Void, Never>?

    private var pinnedMemories: [MemoryItem] {
        store.memories.filter { $0.pinned }
    }

    private var otherMemories: [MemoryItem] {
        store.memories.filter { !$0.pinned }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Search bar
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        TextField("Search memories…", text: $query)
                            .font(.system(size: 14.5))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                        if !query.isEmpty {
                            Button {
                                query = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .orbitCard(cornerRadius: 14)

                    if let errorMessage {
                        Text(errorMessage)
                            .font(.system(size: 12.5))
                            .foregroundStyle(OrbitColors.red)
                            .padding(.horizontal, 4)
                    }

                    if store.memories.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "brain.head.profile")
                                .font(.system(size: 30))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            Text(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "No memories yet" : "No matching memories")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                            Text(
                                query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? "Pinned facts stay in the system prompt across Chat, iOS, and Orbit Code. Others are recalled automatically."
                                    : "Try a different keyword."
                            )
                            .font(.system(size: 13))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 44)
                    } else {
                        if !pinnedMemories.isEmpty {
                            sectionHeader("Pinned")
                            memoryCard(pinnedMemories)
                        }
                        if !otherMemories.isEmpty {
                            sectionHeader(pinnedMemories.isEmpty ? "Memories" : "Stored")
                            memoryCard(otherMemories)
                        }
                    }
                }
                .padding(16)
            }
            .refreshable {
                await store.refreshMemories(query: query)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Memories (\(store.memoryTotal))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showComposer = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                await store.refreshMemories(query: query)
            }
            .onChange(of: query) { _, newValue in
                searchTask?.cancel()
                searchTask = Task {
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    guard !Task.isCancelled else { return }
                    await store.refreshMemories(query: newValue)
                }
            }
            .sheet(isPresented: $showComposer) {
                MemoryEditorSheet(existing: nil) { content, scope, tags, pinned in
                    do {
                        try await store.addMemory(content: content, scope: scope, tags: tags, pinned: pinned)
                        errorMessage = nil
                    } catch {
                        errorMessage = error.localizedDescription
                        throw error
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            .sheet(item: $editingMemory) { mem in
                MemoryEditorSheet(existing: mem) { content, scope, tags, pinned in
                    do {
                        try await store.updateMemory(id: mem.id, content: content, scope: scope, tags: tags, pinned: pinned)
                        errorMessage = nil
                    } catch {
                        errorMessage = error.localizedDescription
                        throw error
                    }
                }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
        }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(OrbitColors.tertiaryText(scheme))
            .padding(.horizontal, 4)
            .padding(.top, 2)
    }

    private func memoryCard(_ items: [MemoryItem]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { idx, mem in
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(mem.content)
                            .font(.system(size: 14.5))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .lineSpacing(1.5)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 6) {
                            chip(mem.scope, mono: true)
                            chip(mem.source, mono: false)
                            ForEach(mem.tags.prefix(3), id: \.self) { tag in
                                chip("#\(tag)", mono: false)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        editingMemory = mem
                    }

                    VStack(spacing: 10) {
                        Button {
                            store.togglePinMemory(mem.id)
                        } label: {
                            Image(systemName: mem.pinned ? "pin.fill" : "pin")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(mem.pinned ? OrbitColors.primaryText(scheme) : OrbitColors.tertiaryText(scheme))
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(mem.pinned ? "Unpin memory" : "Pin memory")

                        Button {
                            store.deleteMemory(mem.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                .frame(width: 28, height: 28)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Delete memory")
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = mem.content
                    } label: {
                        Label("Copy", systemImage: "doc.on.doc")
                    }
                    Button {
                        editingMemory = mem
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    Button {
                        store.togglePinMemory(mem.id)
                    } label: {
                        Label(mem.pinned ? "Unpin" : "Pin", systemImage: mem.pinned ? "pin.slash" : "pin")
                    }
                    Button(role: .destructive) {
                        store.deleteMemory(mem.id)
                    } label: {
                        Label("Delete", systemImage: "trash")
                    }
                }

                if idx < items.count - 1 {
                    Rectangle()
                        .fill(OrbitColors.border(scheme).opacity(0.6))
                        .frame(height: 0.6)
                        .padding(.leading, 14)
                }
            }
        }
        .orbitCard(cornerRadius: 16)
    }

    private func chip(_ label: String, mono: Bool) -> some View {
        Text(label)
            .font(.system(size: 10.5, weight: .medium, design: mono ? .monospaced : .default))
            .foregroundStyle(OrbitColors.secondaryText(scheme))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05))
            )
    }
}

private struct MemoryEditorSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    let existing: MemoryItem?
    let onSave: (String, String, [String], Bool) async throws -> Void

    @State private var content: String
    @State private var scope: String
    @State private var tagsText: String
    @State private var pinned: Bool
    @State private var saving = false
    @State private var localError: String?

    init(existing: MemoryItem?, onSave: @escaping (String, String, [String], Bool) async throws -> Void) {
        self.existing = existing
        self.onSave = onSave
        _content = State(initialValue: existing?.content ?? "")
        _scope = State(initialValue: existing?.scope ?? "global")
        _tagsText = State(initialValue: existing?.tags.joined(separator: ", ") ?? "")
        _pinned = State(initialValue: existing?.pinned ?? false)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Memory") {
                    TextEditor(text: $content)
                        .frame(minHeight: 110)
                        .font(.system(size: 15))
                }
                Section("Options") {
                    TextField("Scope (global or project:name)", text: $scope)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Tags (comma-separated)", text: $tagsText)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("Pin to system prompt", isOn: $pinned)
                }
                if let localError {
                    Section {
                        Text(localError)
                            .font(.system(size: 13))
                            .foregroundStyle(OrbitColors.red)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle(existing == nil ? "New Memory" : "Edit Memory")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(saving ? "Saving…" : "Save") {
                        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else {
                            localError = "Memory text can't be empty."
                            return
                        }
                        let parsedTags = tagsText
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        let cleanScope = scope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "global" : scope.trimmingCharacters(in: .whitespacesAndNewlines)
                        saving = true
                        Task {
                            do {
                                try await onSave(trimmed, cleanScope, parsedTags, pinned)
                                dismiss()
                            } catch {
                                localError = error.localizedDescription
                                saving = false
                            }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(saving)
                }
            }
        }
    }
}
