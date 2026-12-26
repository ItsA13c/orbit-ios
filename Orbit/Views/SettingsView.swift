import SwiftUI

struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sectionLabel("AI & Models")
                    VStack(spacing: 0) {
                        navButton(icon: "cloud", title: "API providers", detail: store.providers.first?.name ?? "None") {
                            store.activeSheet = .providers
                        }
                        divider
                        navButton(
                            icon: "puzzlepiece.extension",
                            title: "MCP Servers",
                            detail: "\(store.activeMCPServerCount) active",
                            detailColor: store.activeMCPServerCount > 0 ? OrbitColors.green : OrbitColors.tertiaryText(scheme)
                        ) {
                            store.activeSheet = .mcpServers
                        }
                        divider
                        NavigationLink {
                            GlobalSystemPromptView()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "text.bubble")
                                    .font(.system(size: 15))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                    .frame(width: 22)
                                Text("Global system prompt")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                Spacer()
                                Text(store.settings.defaultSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Off" : "On")
                                    .font(.system(size: 13))
                                    .foregroundStyle(store.settings.defaultSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? OrbitColors.tertiaryText(scheme) : OrbitColors.green)
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        divider
                        NavigationLink {
                            InferenceDefaultsView()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 15))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                    .frame(width: 22)
                                Text("Inference defaults")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .orbitCard(cornerRadius: 16)

                    sectionLabel("App")
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Image(systemName: "sun.max")
                                .font(.system(size: 15))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .frame(width: 22)
                            Text("Theme")
                                .font(.system(size: 15, weight: .medium))
                            Spacer()
                            Picker("", selection: $store.settings.theme) {
                                ForEach(ThemeMode.allCases) { mode in
                                    Text(mode.label).tag(mode)
                                }
                            }
                            .pickerStyle(.menu)
                            .onChange(of: store.settings.theme) { _, _ in store.save() }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                        divider

                        Toggle(isOn: $store.settings.showTokenStats) {
                            HStack(spacing: 12) {
                                Image(systemName: "speedometer")
                                    .font(.system(size: 15))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                    .frame(width: 22)
                                Text("Show token stats")
                                    .font(.system(size: 15, weight: .medium))
                            }
                        }
                        .tint(OrbitColors.green)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .onChange(of: store.settings.showTokenStats) { _, _ in store.save() }
                    }
                    .orbitCard(cornerRadius: 16)

                    sectionLabel("App Icon (iOS 18+ Light / Dark / Tinted)")
                    HStack(spacing: 10) {
                        iconCard(bg: AnyShapeStyle(Color(red: 0.949, green: 0.949, blue: 0.941)), fg: Color(red: 0.067, green: 0.067, blue: 0.075), label: "Light")
                        iconCard(bg: AnyShapeStyle(Color(red: 0.067, green: 0.067, blue: 0.075)), fg: Color(red: 0.961, green: 0.961, blue: 0.953), label: "Dark")
                        iconCard(bg: AnyShapeStyle(LinearGradient(colors: [.blue, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)), fg: .white, label: "Tinted")
                    }

                    Text("Orbit · v0.1.6")
                        .font(.system(size: 12))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 10)
                }
                .padding(16)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private func iconCard(bg: AnyShapeStyle, fg: Color, label: String) -> some View {
        VStack(spacing: 7) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(bg)
                .frame(width: 54, height: 54)
                .overlay(OrbitMarkView(color: fg, size: 38))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(OrbitColors.border(scheme), lineWidth: 0.6))
            Text(label)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(OrbitColors.secondaryText(scheme))
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .orbitCard(cornerRadius: 16)
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(OrbitColors.tertiaryText(scheme))
            .padding(.horizontal, 4)
            .padding(.top, 2)
    }

    private var divider: some View {
        Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
    }

    private func navButton(icon: String, title: String, detail: String, detailColor: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                Spacer()
                Text(detail)
                    .font(.system(size: 13))
                    .foregroundStyle(detailColor ?? OrbitColors.tertiaryText(scheme))
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct InferenceDefaultsView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 12) {
                    sliderRow("Temperature", value: $store.settings.temperature, range: 0...2, format: "%.2f")
                    sliderRow("Top P", value: $store.settings.topP, range: 0.05...1, format: "%.2f")
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text("Fallback max tokens").font(.system(size: 14.5, weight: .medium))
                            Spacer()
                            Stepper("\(store.settings.maxTokens)", value: $store.settings.maxTokens, in: 256...32768, step: 256)
                                .labelsHidden()
                            Text("\(store.settings.maxTokens)")
                                .font(.system(size: 14, design: .monospaced))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                                .frame(width: 60, alignment: .trailing)
                        }
                        Text("When a model reports a context window, Orbit sends that as max_tokens and lets the server clamp it.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    }
                    HStack {
                        Text("Default thinking").font(.system(size: 14.5, weight: .medium))
                        Spacer()
                        Picker("", selection: $store.settings.defaultThinkingLevel) {
                            ForEach(ThinkingLevel.allCases) { lvl in
                                Text(lvl.label).tag(lvl)
                            }
                        }
                        .pickerStyle(.menu)
                    }
                    Toggle(isOn: $store.settings.injectDateContext) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Inject date & time").font(.system(size: 14.5, weight: .medium))
                            Text("Frozen at chat start to preserve KV cache")
                                .font(.system(size: 11.5))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        }
                    }
                    .tint(OrbitColors.green)
                }
                .padding(14)
                .orbitCard(cornerRadius: 16)
                .onChange(of: store.settings) { _, _ in store.save() }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Global system prompt")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                        .padding(.horizontal, 4)
                    TextEditor(text: $store.settings.defaultSystemPrompt)
                        .scrollContentBackground(.hidden)
                        .font(.system(size: 14))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .frame(minHeight: 110)
                        .padding(10)
                        .orbitCard(cornerRadius: 14)
                    Text("Sent at the start of every conversation (right after the date/time line).")
                        .font(.system(size: 11.5))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        .padding(.horizontal, 4)
                }
                .onChange(of: store.settings.defaultSystemPrompt) { _, _ in store.save() }
            }
            .padding(16)
        }
        .background(OrbitColors.bg(scheme).ignoresSafeArea())
        .navigationTitle("Inference defaults")
    }

    private func sliderRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, format: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 14.5, weight: .medium))
                Spacer()
                Text(String(format: format, value.wrappedValue))
                    .font(.system(size: 13.5, design: .monospaced))
                    .foregroundStyle(OrbitColors.secondaryText(scheme))
            }
            Slider(value: value, in: range)
                .tint(OrbitColors.accent)
        }
    }
}

struct GlobalSystemPromptView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Applied immediately to every conversation (existing and new), right after the date/time line and before any per-chat system prompt.")
                    .font(.system(size: 13))
                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                    .padding(.horizontal, 4)

                TextEditor(text: $store.settings.defaultSystemPrompt)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 14.5))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                    .frame(minHeight: 220)
                    .padding(12)
                    .orbitCard(cornerRadius: 16)
                    .onChange(of: store.settings.defaultSystemPrompt) { _, _ in store.save() }

                Toggle(isOn: $store.settings.injectDateContext) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Inject date & time").font(.system(size: 14.5, weight: .medium))
                        Text("Frozen at chat start to preserve KV cache")
                            .font(.system(size: 11.5))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    }
                }
                .tint(OrbitColors.green)
                .padding(14)
                .orbitCard(cornerRadius: 16)
                .onChange(of: store.settings.injectDateContext) { _, _ in store.save() }

                if !store.settings.defaultSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(role: .destructive) {
                        store.settings.defaultSystemPrompt = ""
                        store.save()
                    } label: {
                        Text("Clear global prompt")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(OrbitColors.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .orbitCard(cornerRadius: 999)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .background(OrbitColors.bg(scheme).ignoresSafeArea())
        .navigationTitle("Global system prompt")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct ImagesGalleryView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    private let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        NavigationStack {
            ScrollView {
                let items = store.allAttachments
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 28))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        Text("No images yet")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Images you attach to chats appear here.")
                            .font(.system(size: 13))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 80)
                } else {
                    LazyVGrid(columns: cols, spacing: 8) {
                        ForEach(items) { att in
                            if let ui = UIImage(contentsOfFile: store.imageURL(for: att).path) {
                                Image(uiImage: ui)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(height: 110)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                        }
                    }
                    .padding(14)
                }
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Images")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
