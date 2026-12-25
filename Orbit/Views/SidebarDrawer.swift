import SwiftUI

struct SidebarDrawer: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    @State private var renamingId: UUID?
    @State private var renameText = ""

    var body: some View {
        GeometryReader { geo in
            let width = min(336, geo.size.width * 0.83)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    OrbitTileView(size: 28)
                    Text("Orbit")
                        .font(.system(size: 20, weight: .bold))
                        .tracking(-0.4)
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                    Spacer()
                    Button {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                            store.showDrawer = false
                        }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(OrbitColors.primaryText(scheme))
                            .frame(width: 32, height: 32)
                            .orbitCard(cornerRadius: 16)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 18)
                .padding(.bottom, 18)

                drawerRow(icon: "plus", title: "New chat") {
                    store.startNewChat()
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

                drawerRow(icon: "photo.on.rectangle", title: "Images") {
                    store.showDrawer = false
                    store.activeSheet = .images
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
                                    HStack {
                                        Text(conv.title)
                                            .font(.system(size: 14.5))
                                            .foregroundStyle(OrbitColors.primaryText(scheme))
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                        Spacer()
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
        .alert("Rename chat", isPresented: Binding(get: { renamingId != nil }, set: { if !$0 { renamingId = nil } })) {
            TextField("Title", text: $renameText)
            Button("Cancel", role: .cancel) { renamingId = nil }
            Button("Save") {
                if let id = renamingId { store.renameConversation(id, title: renameText) }
                renamingId = nil
            }
        }
    }

    private func drawerRow(icon: String, title: String, trailing: String? = nil, trailingColor: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15.5, weight: .medium))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundStyle(OrbitColors.primaryText(scheme))
                Spacer()
                if let trailing {
                    Text(trailing)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(trailingColor ?? OrbitColors.tertiaryText(scheme))
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
