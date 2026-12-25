import SwiftUI

struct MCPServersView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @State private var showAdd = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        Toggle(isOn: $store.settings.globalMCPEnabled) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Enable MCP tools")
                                    .font(.system(size: 15, weight: .medium))
                                Text("Remote Streamable HTTP & SSE")
                                    .font(.system(size: 12))
                                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            }
                        }
                        .tint(OrbitColors.green)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .onChange(of: store.settings.globalMCPEnabled) { _, _ in store.save() }
                    }
                    .orbitCard(cornerRadius: 16)

                    Text("Configured servers")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        .padding(.horizontal, 4)

                    if store.mcpServers.isEmpty {
                        VStack(spacing: 8) {
                            Image(systemName: "puzzlepiece.extension")
                                .font(.system(size: 26))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            Text("No MCP servers added yet")
                                .font(.system(size: 14.5, weight: .semibold))
                            Text("Add a remote Streamable HTTP or SSE server to expose its tools to your models.")
                                .font(.system(size: 12.5))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(24)
                        .orbitCard(cornerRadius: 16)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(store.mcpServers.enumerated()), id: \.element.id) { idx, srv in
                                NavigationLink {
                                    MCPServerDetailView(serverId: srv.id)
                                } label: {
                                    HStack(spacing: 11) {
                                        Circle()
                                            .fill(srv.isEnabled ? OrbitColors.green : OrbitColors.tertiaryText(scheme))
                                            .frame(width: 8, height: 8)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(srv.name)
                                                .font(.system(size: 15, weight: .medium))
                                                .foregroundStyle(OrbitColors.primaryText(scheme))
                                            Text("\(srv.transport.label) · \(srv.tools.count) tools\(srv.hasAuthHeader ? " · Auth" : "")")
                                                .font(.system(size: 12))
                                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                        }
                                        Spacer()
                                        Toggle("", isOn: Binding(
                                            get: { srv.isEnabled },
                                            set: { _ in store.toggleMCPServer(srv.id) }
                                        ))
                                        .labelsHidden()
                                        .tint(OrbitColors.green)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 11)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if idx < store.mcpServers.count - 1 {
                                    Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
                                }
                            }
                        }
                        .orbitCard(cornerRadius: 16)
                    }

                    Button {
                        showAdd = true
                    } label: {
                        Text("+ Add MCP Server")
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
            .navigationTitle("MCP Servers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showAdd) {
                AddMCPServerSheet()
            }
        }
    }
}

struct MCPServerDetailView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    let serverId: UUID
    @State private var refreshing = false

    private var server: MCPServerConfig? {
        store.mcpServers.first { $0.id == serverId }
    }

    var body: some View {
        ScrollView {
            if let srv = server {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        infoRow("URL", srv.url)
                        Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
                        infoRow("Transport", srv.transport.label)
                        if let st = srv.lastStatus {
                            Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
                            infoRow("Status", st)
                        }
                    }
                    .orbitCard(cornerRadius: 16)

                    Text("Discovered tools (\(srv.tools.count))")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        ForEach(Array(srv.tools.enumerated()), id: \.element.name) { idx, tool in
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tool.name)
                                        .font(.system(size: 13.5, weight: .semibold, design: .monospaced))
                                        .foregroundStyle(OrbitColors.primaryText(scheme))
                                    if !tool.description.isEmpty {
                                        Text(tool.description)
                                            .font(.system(size: 12))
                                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                    }
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { tool.isEnabled },
                                    set: { _ in store.toggleMCPTool(serverId: srv.id, toolName: tool.name) }
                                ))
                                .labelsHidden()
                                .tint(OrbitColors.green)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            if idx < srv.tools.count - 1 {
                                Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
                            }
                        }
                    }
                    .orbitCard(cornerRadius: 16)

                    Button {
                        refreshing = true
                        Task {
                            await store.refreshMCPServer(srv.id)
                            refreshing = false
                        }
                    } label: {
                        HStack {
                            if refreshing { ProgressView().controlSize(.small) }
                            Text(refreshing ? "Refreshing…" : "Refresh tools")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 42)
                        .orbitCard(cornerRadius: 999)
                    }
                    .buttonStyle(.plain)

                    Button(role: .destructive) {
                        store.deleteMCPServer(srv.id)
                        dismiss()
                    } label: {
                        Text("Delete server")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(OrbitColors.red)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .orbitCard(cornerRadius: 999)
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
        }
        .background(OrbitColors.bg(scheme).ignoresSafeArea())
        .navigationTitle(server?.name ?? "Server")
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(OrbitColors.tertiaryText(scheme))
            Text(value)
                .font(.system(size: 13.5))
                .foregroundStyle(OrbitColors.primaryText(scheme))
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

struct AddMCPServerSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore

    @State private var name = ""
    @State private var url = ""
    @State private var transport: MCPTransport = .streamableHTTP
    @State private var authHeader = ""
    @State private var busy = false
    @State private var errorMsg: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Name").font(.system(size: 12.5, weight: .medium)).foregroundStyle(OrbitColors.secondaryText(scheme))
                        TextField("My MCP Server", text: $name)
                            .padding(12).orbitCard(cornerRadius: 12)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Server URL").font(.system(size: 12.5, weight: .medium)).foregroundStyle(OrbitColors.secondaryText(scheme))
                        TextField("https://mcp.example.com/mcp", text: $url)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .keyboardType(.URL)
                            .padding(12).orbitCard(cornerRadius: 12)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Transport").font(.system(size: 12.5, weight: .medium)).foregroundStyle(OrbitColors.secondaryText(scheme))
                        Picker("Transport", selection: $transport) {
                            ForEach(MCPTransport.allCases) { t in
                                Text(t.label).tag(t)
                            }
                        }
                        .pickerStyle(.segmented)
                    }
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Auth header (optional, Keychain)").font(.system(size: 12.5, weight: .medium)).foregroundStyle(OrbitColors.secondaryText(scheme))
                        SecureField("Bearer ... or X-Api-Key: ...", text: $authHeader)
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .padding(12).orbitCard(cornerRadius: 12)
                    }

                    if let errorMsg {
                        Text(errorMsg)
                            .font(.system(size: 12.5))
                            .foregroundStyle(OrbitColors.red)
                    }

                    Button {
                        busy = true
                        errorMsg = nil
                        let srv = MCPServerConfig(
                            name: name.trimmingCharacters(in: .whitespaces).isEmpty ? "MCP Server" : name.trimmingCharacters(in: .whitespaces),
                            url: url.trimmingCharacters(in: .whitespaces),
                            transport: transport
                        )
                        Task {
                            do {
                                try await store.saveMCPServer(srv, authHeader: authHeader)
                                busy = false
                                dismiss()
                            } catch {
                                busy = false
                                errorMsg = error.localizedDescription
                            }
                        }
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(scheme == .dark ? .black : .white) }
                            Text(busy ? "Discovering tools…" : "Connect & save")
                                .font(.system(size: 15, weight: .semibold))
                        }
                        .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(Capsule().fill(scheme == .dark ? Color(red: 0.96, green: 0.96, blue: 0.95) : Color(red: 0.07, green: 0.07, blue: 0.08)))
                    }
                    .disabled(busy || url.trimmingCharacters(in: .whitespaces).isEmpty)
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .padding(16)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Add MCP Server")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}
