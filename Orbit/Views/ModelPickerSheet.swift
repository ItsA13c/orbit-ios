import SwiftUI

struct ModelPickerSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    @State private var query = ""
    @State private var refreshing = false

    private var filteredPinned: [HubModel] {
        filterModels(store.pinnedModels)
    }

    private var filteredOther: [HubModel] {
        filterModels(store.nonPinnedModels)
    }

    private func filterModels(_ list: [HubModel]) -> [HubModel] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter {
            $0.resolvedDisplayName.lowercased().contains(q)
            || $0.id.lowercased().contains(q)
            || ($0.providerName ?? "").lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if store.visibleModels.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "cube")
                                .font(.system(size: 28))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            Text("No models available")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                            Text("Add or enable providers in your Orbit Hub Web UI, then refresh.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                                .multilineTextAlignment(.center)
                            Button {
                                refreshing = true
                                Task {
                                    await store.refreshModels()
                                    refreshing = false
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if refreshing { ProgressView().controlSize(.small) }
                                    Text("Refresh models")
                                        .font(.system(size: 14, weight: .semibold))
                                }
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .padding(.horizontal, 18)
                                .frame(height: 38)
                                .orbitCard(cornerRadius: 999)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .orbitCard(cornerRadius: 18)
                    } else {
                        if !filteredPinned.isEmpty {
                            modelSection(title: "Pinned", icon: "pin.fill", models: filteredPinned)
                        }
                        if !filteredOther.isEmpty {
                            modelSection(title: filteredPinned.isEmpty ? "Models" : "All models", icon: nil, models: filteredOther)
                        }
                        if filteredPinned.isEmpty && filteredOther.isEmpty {
                            Text("No models match \"\(query)\"")
                                .font(.system(size: 14))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 24)
                        }
                    }
                }
                .padding(16)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search models")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        refreshing = true
                        Task {
                            await store.refreshModels()
                            refreshing = false
                        }
                    } label: {
                        if refreshing {
                            ProgressView().controlSize(.small)
                        } else {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                        }
                    }
                    .disabled(refreshing)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                    }
                }
            }
        }
    }

    private func modelSection(title: String, icon: String?, models: [HubModel]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 10.5))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                }
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(OrbitColors.secondaryText(scheme))
            }
            .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(models.enumerated()), id: \.element.uniqueKey) { idx, model in
                    modelRow(model)
                    if idx < models.count - 1 {
                        Rectangle().fill(OrbitColors.border(scheme).opacity(0.65)).frame(height: 0.6)
                    }
                }
            }
            .orbitCard(cornerRadius: 16)
        }
    }

    private func modelRow(_ model: HubModel) -> some View {
        let selected = store.selectedModel?.uniqueKey == model.uniqueKey
        var metaParts: [String] = []
        if let pn = model.providerName, !pn.isEmpty { metaParts.append(pn) }
        if let ctx = model.contextLabel { metaParts.append(ctx) }
        let metaText = metaParts.joined(separator: " · ")

        return Button {
            store.selectModel(model)
            dismiss()
        } label: {
            HStack(spacing: 11) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(model.resolvedDisplayName)
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .lineLimit(1)
                        if model.allowsImages {
                            Image(systemName: "eye")
                                .font(.system(size: 11))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        }
                    }
                    if !metaText.isEmpty {
                        Text(metaText)
                            .font(.system(size: 11.5))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            .lineLimit(1)
                    }
                }
                Spacer()
                ZStack {
                    Circle()
                        .strokeBorder(selected ? OrbitColors.primaryText(scheme) : OrbitColors.border(scheme), lineWidth: 1.5)
                        .frame(width: 22, height: 22)
                    if selected {
                        Image(systemName: "checkmark")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
