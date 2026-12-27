import SwiftUI

struct SidebarDrawer: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    @ObservedObject var code: CodeStore
    @State private var renamingId: String?
    @State private var renameText = ""

    var body: some View {
        GeometryReader { geo in
            let width = min(336, geo.size.width * 0.83)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Text("Orbit")
                        .font(.system(size: 27, weight: .bold))
                        .tracking(-0.5)
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .padding(.leading, 10)
                    Spacer()
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            store.showSearch = true
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .frame(width: 34, height: 34)
                            .orbitCard(cornerRadius: 17)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 18)
                .padding(.bottom, 30)

                drawerRow(icon: "plus", title: "New chat") {
                    store.startNewChat()
                    store.showDrawer = false
                }

                drawerRow(
                    icon: "chevron.left.forwardslash.chevron.right",
                    title: "Code",
                    trailing: codeBadgeText,
                    trailingColor: code.onlineRunnerCount > 0 ? OrbitCodePalette.greenText : OrbitColors.tertiaryText(scheme),
                    trailingPillBackground: code.onlineRunnerCount > 0 ? OrbitCodePalette.greenSoft : OrbitCodePalette.surf1(scheme),
                    isSelected: store.rootMode == .code
                ) {
                    store.rootMode = .code
                    store.showDrawer = false
                }

                drawerRow(
                    icon: "puzzlepiece.extension",
                    title: "MCP Servers",
                    trailing: store.activeMCPServerCount > 0 ? "\(store.activeMCPServerCount) on" : "off",
                    trailingColor: store.activeMCPServerCount > 0 ? OrbitColors.green : OrbitColors.tertiaryText(scheme)
                ) {
                    store.showDrawer = false
                    store.activeSheet = .mcpServers
                }

                Text("History")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    .padding(.top, 18)
                    .padding(.bottom, 6)
                    .padding(.horizontal, 10)

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if store.conversations.isEmpty {
                            Text("No conversations yet")
                                .font(.system(size: 13))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(store.conversations) { conv in
                                let active = store.currentConversationId == conv.id
                                Button {
                                    store.selectConversation(conv.id)
                                    store.showDrawer = false
                                } label: {
                                    HStack(spacing: 8) {
                                        Text(conv.title)
                                            .font(.system(size: 14.5))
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
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                                            .fill(active ? (scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)) : Color.clear)
                                    )
                                }
                                .buttonStyle(.plain)
                                .contextMenu {
                                    Button {
                                        renameText = conv.title
                                        renamingId = conv.id
                                    } label: {
                                        Label("Rename", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        store.deleteConversation(conv.id)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle()
                    .fill(OrbitColors.border(scheme).opacity(0.7))
                    .frame(height: 0.7)
                    .padding(.vertical, 8)

                drawerRow(icon: "gearshape", title: "Settings") {
                    store.showDrawer = false
                    store.activeSheet = .settings
                }
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 16)
            .frame(width: width, height: geo.size.height)
            .background(.ultraThinMaterial)
            .background(scheme == .dark ? Color.black.opacity(0.68) : Color.white.opacity(0.82))
            .overlay(alignment: .trailing) {
                Rectangle().fill(OrbitColors.border(scheme)).frame(width: 0.8)
            }
            .shadow(color: .black.opacity(0.5), radius: 28, x: 8, y: 0)
        }
        .onAppear {
            if !store.isDemoMode {
                Task { await code.refreshRunners(silent: true) }
            }
        }
        .alert("Rename chat", isPresented: Binding(get: { renamingId != nil }, set: { if !$0 { renamingId = nil } })) {
            TextField("Title", text: $renameText)
            Button("Cancel", role: .cancel) { renamingId = nil }
            Button("Save") {
                if let id = renamingId { store.renameConversation(id, title: renameText) }
                renamingId = nil
            }
        }
    }

    private var codeBadgeText: String? {
        if code.onlineRunnerCount > 0 {
            return "\(code.onlineRunnerCount) online"
        }
        if !code.runners.isEmpty {
            return "offline"
        }
        return nil
    }

    private func drawerRow(
        icon: String,
        title: String,
        trailing: String? = nil,
        trailingColor: Color? = nil,
        trailingPillBackground: Color? = nil,
        isSelected: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 14.5, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                Spacer()
                if let trailing {
                    if let bg = trailingPillBackground {
                        Text(trailing)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(trailingColor ?? OrbitColors.tertiaryText(scheme))
                            .padding(.horizontal, 7.5)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(bg))
                    } else {
                        Text(trailing)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(trailingColor ?? OrbitColors.tertiaryText(scheme))
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(isSelected ? (scheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
