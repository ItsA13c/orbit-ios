import SwiftUI

struct ModelPickerSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @State private var refreshing = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if store.providers.isEmpty {
                        VStack(spacing: 12) {
                            Image(systemName: "cloud")
                                .font(.system(size: 28))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            Text("No endpoints connected")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Add Strata or any OpenAI-compatible API endpoint to start chatting.")
                                .font(.system(size: 13.5))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .orbitCard(cornerRadius: 18)
                    } else {
                        ForEach(store.providers) { provider in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(provider.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                                    Spacer()
                                    Button {
                                        refreshing = true
                                        Task {
                                            await store.refreshModels(for: provider.id)
                                            refreshing = false
                                        }
                                    } label: {
                                        if refreshing {
                                            ProgressView().controlSize(.mini)
                                        } else {
                                            Image(systemName: "arrow.clockwise")
                                                .font(.system(size: 12))
                                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 4)

                                VStack(spacing: 0) {
                                    let preview = Array(provider.cachedModels.prefix(4))
                                    ForEach(Array(preview.enumerated()), id: \.element.id) { idx, model in
                                        modelRow(model, provider: provider)
                                        if idx < preview.count - 1 {
                                            Rectangle().fill(OrbitColors.border(scheme).opacity(0.65)).frame(height: 0.6)
                                        }
                                    }
                                }
                                .orbitCard(cornerRadius: 16)

                                if provider.cachedModels.count > 4 {
                                    NavigationLink {
                                        AllModelsListView(provider: provider)
                                    } label: {
                                        HStack {
                                            Text("View all \(provider.cachedModels.count) models")
                                                .font(.system(size: 14, weight: .medium))
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                        }
                                        .foregroundStyle(OrbitColors.primaryText(scheme))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 12)
                                        .orbitCard(cornerRadius: 14)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    Button {
                        store.activeSheet = .providers
                    } label: {
                        Text("Browse providers")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Capsule().fill(scheme == .dark ? Color(red: 0.96, green: 0.96, blue: 0.95) : Color(red: 0.07, green: 0.07, blue: 0.08)))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
                .padding(16)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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

    private func modelRow(_ model: ModelEntry, provider: ProviderConfig) -> some View {
        let selected = store.selectedModelId == model.id && store.selectedProvider?.id == provider.id
        return Button {
            store.selectModel(model.id, provider: provider)
            dismiss()
        } label: {
            HStack(spacing: 11) {
                Image(systemName: "cloud")
                    .font(.system(size: 15))
                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.id)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .lineLimit(1)
                    if let ctx = model.contextLabel {
                        Text(ctx)
                            .font(.system(size: 11.5))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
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

struct AllModelsListView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    let provider: ProviderConfig
    @State private var query = ""

    private var filtered: [ModelEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return provider.cachedModels }
        return provider.cachedModels.filter { $0.id.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, model in
                    let selected = store.selectedModelId == model.id && store.selectedProvider?.id == provider.id
                    Button {
                        store.selectModel(model.id, provider: provider)
                        store.activeSheet = nil
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(model.id)
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                if let ctx = model.contextLabel {
                                    Text(ctx)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                }
                            }
                            Spacer()
                            if selected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if idx < filtered.count - 1 {
                        Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
                    }
                }
            }
            .orbitCard(cornerRadius: 16)
            .padding(16)
        }
        .background(OrbitColors.bg(scheme).ignoresSafeArea())
        .navigationTitle(provider.name)
        .searchable(text: $query, prompt: "Search models")
    }
}

struct ProvidersSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !store.providers.isEmpty {
                        Text("Connected providers")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            .padding(.horizontal, 4)
                        VStack(spacing: 0) {
                            ForEach(Array(store.providers.enumerated()), id: \.element.id) { idx, p in
                                HStack(spacing: 11) {
                                    Circle().fill(OrbitColors.green).frame(width: 8, height: 8)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(p.name)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(OrbitColors.primaryText(scheme))
                                        Text("\(p.normalizedBaseURL) · \(p.cachedModels.count) models")
                                            .font(.system(size: 12))
                                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Button(role: .destructive) {
                                        store.deleteProvider(p.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13))
                                            .foregroundStyle(OrbitColors.red)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                if idx < store.providers.count - 1 {
                                    Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
                                }
                            }
                        }
                        .orbitCard(cornerRadius: 16)
                    }

                    Text("Add endpoint")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        .padding(.horizontal, 4)

                    NavigationLink {
                        CustomEndpointFormView()
                    } label: {
                        HStack {
                            Image(systemName: "server.rack")
                                .font(.system(size: 16))
                                .foregroundStyle(OrbitColors.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Custom endpoint")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                Text("Connect Strata or any OpenAI-compatible server")
                                    .font(.system(size: 12))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 13)
                        .orbitCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("API providers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct CustomEndpointSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            CustomEndpointFormView()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
    }
}

struct CustomEndpointFormView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    @State private var name = "PC"
    @State private var baseURL = "https://strata.itsa13c.cc/v1"
    @State private var apiKey = ""
    @State private var busy = false
    @State private var errorMsg: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 10) {
                    OrbitMarkView(
                        color: scheme == .dark ? .white : OrbitColors.primaryText(scheme),
                        size: 72
                    )
                    Text("Custom endpoint")
                        .font(.system(size: 20, weight: .bold))
                    Text("Connect an OpenAI-compatible server. API keys are stored only in iOS Keychain.")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)

                fieldBlock("Name", placeholder: "PC (optional)", text: $name)
                fieldBlock("Base URL", placeholder: "https://strata.itsa13c.cc/v1", text: $baseURL, urlKeyboard: true)
                VStack(alignment: .leading, spacing: 5) {
                    Text("API key (optional)")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                    SecureField("Paste API key", text: $apiKey)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .padding(12)
                        .orbitCard(cornerRadius: 12)
                }

                if let errorMsg {
                    Text(errorMsg)
                        .font(.system(size: 12.5))
                        .foregroundStyle(OrbitColors.red)
                }

                Button {
                    busy = true
                    errorMsg = nil
                    Task {
                        do {
                            _ = try await store.addOrUpdateProvider(name: name, baseURL: baseURL, apiKey: apiKey)
                            busy = false
                            store.activeSheet = nil
                            dismiss()
                        } catch {
                            busy = false
                            errorMsg = error.localizedDescription
                        }
                    }
                } label: {
                    HStack {
                        if busy { ProgressView().tint(scheme == .dark ? .black : .white) }
                        Text(busy ? "Connecting…" : "Connect")
                            .font(.system(size: 15, weight: .semibold))
                    }
                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(Capsule().fill(scheme == .dark ? Color(red: 0.96, green: 0.96, blue: 0.95) : Color(red: 0.07, green: 0.07, blue: 0.08)))
                }
                .disabled(busy || baseURL.trimmingCharacters(in: .whitespaces).isEmpty)
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            .padding(16)
        }
        .background(OrbitColors.bg(scheme).ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
    }

    private func fieldBlock(_ label: String, placeholder: String, text: Binding<String>, urlKeyboard: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(OrbitColors.secondaryText(scheme))
            TextField(placeholder, text: text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(urlKeyboard ? .URL : .default)
                .padding(12)
                .orbitCard(cornerRadius: 12)
        }
    }
}
