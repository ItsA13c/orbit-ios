import SwiftUI

struct ChatSettingsSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    @State private var systemPrompt = ""
    @State private var thinking: ThinkingLevel = .none
    @State private var mcpEnabled = true

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Thinking level")
                                    .font(.system(size: 14.5, weight: .medium))
                                Text("Sent as reasoning_effort")
                                    .font(.system(size: 12))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                            Spacer()
                            Picker("", selection: $thinking) {
                                ForEach(ThinkingLevel.allCases) { lvl in
                                    Text(lvl.label).tag(lvl)
                                }
                            }
                            .pickerStyle(.menu)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)

                        Rectangle().fill(OrbitColors.border(scheme).opacity(0.65)).frame(height: 0.6)

                        Toggle(isOn: $mcpEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("MCP tools in this chat")
                                    .font(.system(size: 14.5, weight: .medium))
                                Text("Use enabled Hub MCP servers")
                                    .font(.system(size: 12))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                        }
                        .tint(OrbitColors.green)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                    }
                    .orbitCard(cornerRadius: 16)

                    if store.currentConversation != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("System prompt for this chat")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                                .padding(.horizontal, 4)
                            TextEditor(text: $systemPrompt)
                                .scrollContentBackground(.hidden)
                                .font(.system(size: 14.5))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                .frame(minHeight: 140)
                                .padding(10)
                                .orbitCard(cornerRadius: 14)
                            Text("Optional instructions for this chat only (appended after your Hub Global system prompt).")
                                .font(.system(size: 12))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                .padding(.horizontal, 4)
                        }
                    }

                    Button {
                        store.updateChatSettings(systemPrompt: systemPrompt, thinking: thinking, mcpEnabled: mcpEnabled)
                        dismiss()
                    } label: {
                        Text("Return to chat")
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
            .navigationTitle("Chat settings")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                if let conv = store.currentConversation {
                    systemPrompt = conv.systemPrompt
                    thinking = conv.thinkingLevel
                    mcpEnabled = conv.mcpEnabled
                } else {
                    systemPrompt = ""
                    thinking = store.prefs.defaultThinkingLevel
                    mcpEnabled = store.prefs.defaultMCPEnabled
                }
            }
        }
    }
}
