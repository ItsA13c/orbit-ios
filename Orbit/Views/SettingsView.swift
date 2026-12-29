import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    @State private var confirmSignOut = false
    @State private var signingOut = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Hub-synced settings
                    sectionLabel("Hub")
                    VStack(spacing: 0) {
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
                                Text(store.globalSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Off" : "On")
                                    .font(.system(size: 13))
                                    .foregroundStyle(store.globalSystemPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? OrbitColors.tertiaryText(scheme) : OrbitColors.green)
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

                        HStack(spacing: 12) {
                            Image(systemName: "brain")
                                .font(.system(size: 15))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .frame(width: 22)
                            Text("Default reasoning")
                                .font(.system(size: 15, weight: .medium))
                            Spacer()
                            Picker(
                                "",
                                selection: Binding(
                                    get: { store.prefs.defaultThinkingLevel },
                                    set: { level in
                                        Task { await store.updateDefaultReasoningEffort(level) }
                                    }
                                )
                            ) {
                                ForEach(ThinkingLevel.allCases) { level in
                                    Text(level.label).tag(level)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                        divider

                        navButton(
                            icon: "puzzlepiece.extension",
                            title: "MCP Servers",
                            detail: "\(store.activeMCPServerCount) active",
                            detailColor: store.activeMCPServerCount > 0 ? OrbitColors.green : OrbitColors.tertiaryText(scheme)
                        ) {
                            store.activeSheet = .mcpServers
                        }
                    }
                    .orbitCard(cornerRadius: 16)

                    // Device-local App settings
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
                            Picker("", selection: $store.prefs.theme) {
                                ForEach(ThemeMode.allCases) { mode in
                                    Text(mode.label).tag(mode)
                                }
                            }
                            .pickerStyle(.menu)
                            .onChange(of: store.prefs.theme) { _, _ in store.saveLocalPrefs() }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)

                        divider

                        Toggle(isOn: $store.prefs.showTokenStats) {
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
                        .onChange(of: store.prefs.showTokenStats) { _, _ in store.saveLocalPrefs() }
                    }
                    .orbitCard(cornerRadius: 16)

                    // Legacy v0.1.8 migration (only if state.json exists on device)
                    if store.hasLegacyState {
                        sectionLabel("Migration")
                        VStack(spacing: 0) {
                            Button {
                                Task { await store.migrateLegacyStateToHub() }
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "arrow.up.doc")
                                        .font(.system(size: 15))
                                        .foregroundStyle(OrbitColors.accent)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Migrate local chats to Hub")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(OrbitColors.primaryText(scheme))
                                        Text("\(store.legacyChatCount) chats found in legacy v0.1.x storage")
                                            .font(.system(size: 12))
                                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                    }
                                    Spacer()
                                    if store.isMigratingLegacy {
                                        ProgressView().controlSize(.small)
                                    } else {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(store.isMigratingLegacy)

                            divider

                            Button {
                                guard let fileURL = store.exportLegacyStateJSON() else { return }
                                let av = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
                                UIApplication.shared.connectedScenes
                                    .compactMap { $0 as? UIWindowScene }
                                    .first?.windows.first?.rootViewController?
                                    .present(av, animated: true)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "square.and.arrow.up")
                                        .font(.system(size: 15))
                                        .foregroundStyle(OrbitColors.primaryText(scheme))
                                        .frame(width: 22)
                                    Text("Export legacy chats (JSON)")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(OrbitColors.primaryText(scheme))
                                    Spacer()
                                    Text("\(store.legacyChatCount)")
                                        .font(.system(size: 13))
                                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .orbitCard(cornerRadius: 16)
                    }

                    // Connection info & Sign Out
                    sectionLabel("Connection")
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Circle()
                                .fill(OrbitColors.green)
                                .frame(width: 8, height: 8)
                                .padding(.horizontal, 7)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.currentUser?.username ?? "Paired device")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(OrbitColors.primaryText(scheme))
                                Text(store.hubURL)
                                    .font(.system(size: 12))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)

                        divider

                        Button(role: .destructive) {
                            confirmSignOut = true
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "rectangle.portrait.and.arrow.right")
                                    .font(.system(size: 15))
                                    .foregroundStyle(OrbitColors.red)
                                    .frame(width: 22)
                                Text(signingOut ? "Signing out…" : "Sign out")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(OrbitColors.red)
                                Spacer()
                                if signingOut {
                                    ProgressView().controlSize(.small)
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(signingOut)
                    }
                    .orbitCard(cornerRadius: 16)

                    Text("Orbit · v0.3.1.1")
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
            .confirmationDialog("Sign out of Orbit Hub?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Sign out & revoke device", role: .destructive) {
                    signingOut = true
                    Task {
                        await store.signOut()
                        signingOut = false
                        dismiss()
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This clears your Hub token on this iPhone and revokes this device on your Hub.")
            }
        }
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

struct GlobalSystemPromptView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    @State private var draft = ""
    @State private var saving = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("Synced with your Orbit Hub and applied to every conversation across all your devices.")
                    .font(.system(size: 13))
                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                    .padding(.horizontal, 4)

                TextEditor(text: $draft)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 14.5))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                    .frame(minHeight: 220)
                    .padding(12)
                    .orbitCard(cornerRadius: 16)

                Button {
                    saving = true
                    Task {
                        await store.updateGlobalSystemPrompt(draft)
                        saving = false
                        dismiss()
                    }
                } label: {
                    HStack {
                        if saving { ProgressView().tint(scheme == .dark ? .black : .white) }
                        Text(saving ? "Saving…" : "Save to Hub")
                            .font(.system(size: 14.5, weight: .semibold))
                    }
                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Capsule().fill(scheme == .dark ? Color(red: 0.96, green: 0.96, blue: 0.95) : Color(red: 0.07, green: 0.07, blue: 0.08)))
                }
                .buttonStyle(.plain)
                .disabled(saving)

                if !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button(role: .destructive) {
                        draft = ""
                        saving = true
                        Task {
                            await store.updateGlobalSystemPrompt("")
                            saving = false
                            dismiss()
                        }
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
        .onAppear {
            draft = store.globalSystemPrompt
        }
    }
}
