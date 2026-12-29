import SwiftUI

struct CodeRunnersView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    @ObservedObject var code: CodeStore

    var body: some View {
        ZStack {
            OrbitCodePalette.bg(scheme).ignoresSafeArea()

            if code.selectedSessionId != nil {
                CodeSessionView(code: code)
                    .transition(.opacity.combined(with: .move(edge: .trailing)))
            } else {
                runnersListView
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: code.selectedSessionId)
        .sheet(isPresented: $code.showNewSessionSheet) {
            CodeNewSessionSheet(code: code)
                .presentationDetents([.large])
                .presentationDragIndicator(.visible)
        }
        .sheet(item: $code.activeDiffSheet) { target in
            CodeDiffSheet(
                target: target,
                runnerName: code.selectedRunner?.name,
                pendingApproval: code.activePendingUiRequest,
                onApprovePending: code.activePendingUiRequest.map { req in
                    {
                        Task { await code.respondToUiRequest(req, confirmed: true) }
                    }
                }
            )
            .presentationDetents([.large])
            .presentationDragIndicator(.hidden)
        }
        .onAppear {
            if !store.isDemoMode {
                Task {
                    await code.refreshRunners()
                    if let rid = code.selectedRunnerId,
                       code.runners.first(where: { $0.id == rid })?.online == true {
                        await code.refreshSessions(for: rid)
                    }
                }
            }
        }
    }

    private var hubHostLabel: String {
        guard let url = URL(string: store.hubURL), let host = url.host else {
            return "Orbit Hub"
        }
        return host
    }

    private var runnersListView: some View {
        ZStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 10) {
                    Color.clear.frame(height: 60)

                    if let err = code.errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(OrbitCodePalette.redText)
                            Text(err)
                                .font(.system(size: 12.5))
                                .foregroundStyle(OrbitCodePalette.redText)
                                .lineLimit(2)
                            Spacer()
                            Button { code.errorMessage = nil } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundStyle(OrbitCodePalette.redText.opacity(0.8))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(OrbitCodePalette.redSoft))
                    }

                    sectionLabel("Paired Runners")

                    if code.isLoadingRunners && code.runners.isEmpty {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small).tint(OrbitCodePalette.text2(scheme))
                            Text("Checking paired runners…")
                                .font(.system(size: 13))
                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 12)
                    } else if code.runners.isEmpty {
                        emptyRunnersCard
                    } else {
                        VStack(spacing: 8) {
                            ForEach(code.runners) { runner in
                                runnerCard(runner)
                            }
                        }
                    }

                    if let selected = code.selectedRunner {
                        sectionLabel("Recent on \(selected.name)")
                            .padding(.top, 8)

                        if !selected.online {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(selected.name) is offline")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(OrbitCodePalette.text(scheme))
                                Text("Sessions remain stored locally on device. Last seen \(CodePathHelpers.relativeTime(from: selected.lastSeenAt)).")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                                Text("$ orbit code login")
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(OrbitCodePalette.text2(scheme))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(OrbitCodePalette.cmdBg(scheme)))
                                    .padding(.top, 2)
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
                        } else if code.isLoadingSessions && code.sessions.isEmpty {
                            HStack(spacing: 8) {
                                ProgressView().controlSize(.small).tint(OrbitCodePalette.text2(scheme))
                                Text("Loading local sessions…")
                                    .font(.system(size: 13))
                                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 12)
                        } else if code.sessions.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("No local sessions yet")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(OrbitCodePalette.text(scheme))
                                Text("Start a new coding session on \(selected.name) below.")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                            }
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
                        } else {
                            VStack(spacing: 8) {
                                ForEach(code.sessions) { session in
                                    sessionCard(session, runner: selected)
                                }
                            }
                        }
                    }

                    Color.clear.frame(height: 112)
                }
                .padding(.horizontal, 14)
            }
            .refreshable {
                await code.refreshRunners()
                if let rid = code.selectedRunnerId,
                   code.runners.first(where: { $0.id == rid })?.online == true {
                    await code.refreshSessions(for: rid)
                }
            }

            CodeEdgeScrims(topHeight: 108, bottomHeight: 120)

            // Floating top bar
            VStack {
                HStack(spacing: 10) {
                    CodeCircleButton(systemName: "line.3.horizontal") {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.88)) {
                            store.showDrawer = true
                        }
                    }

                    Spacer()

                    VStack(spacing: 1) {
                        Text("Orbit Code")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(OrbitCodePalette.text(scheme))
                        Text("\(hubHostLabel) · \(code.onlineRunnerCount) online")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.text3(scheme))
                            .lineLimit(1)
                    }

                    Spacer()

                    CodeCircleButton(systemName: "arrow.clockwise") {
                        Task {
                            await code.refreshRunners()
                            if let rid = code.selectedRunnerId,
                               code.runners.first(where: { $0.id == rid })?.online == true {
                                await code.refreshSessions(for: rid)
                            }
                        }
                    }
                }
                .padding(.horizontal, 14)
                .padding(.top, 6)

                Spacer()
            }

            // Bottom dock primary CTA
            VStack {
                Spacer()
                Button {
                    code.showNewSessionSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 13.5, weight: .bold))
                        Text("New Session on Runner")
                            .font(.system(size: 13.5, weight: .semibold))
                    }
                    .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(OrbitCodePalette.primary(scheme)))
                    .opacity(code.onlineRunnerCount > 0 ? 1 : 0.42)
                }
                .buttonStyle(.plain)
                .disabled(code.onlineRunnerCount == 0)
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
    }

    private func runnerCard(_ runner: CodeRunner) -> some View {
        let isSelected = code.selectedRunnerId == runner.id
        return VStack(alignment: .leading, spacing: 6) {
            Button {
                code.selectRunner(runner.id)
            } label: {
                HStack(spacing: 11) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(OrbitCodePalette.surf1(scheme))
                            .frame(width: 34, height: 34)
                        CodeStatusDot(style: runner.online ? .online : .offline, size: 7.5)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(runner.name)
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(OrbitCodePalette.text(scheme))
                                .lineLimit(1)
                            Text(runner.osLabel)
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                                .lineLimit(1)
                        }
                        if runner.online {
                            let rootCount = runner.cwdRoots.count
                            let sessText = "\(runner.activeSessions) \(runner.activeSessions == 1 ? "session" : "sessions")"
                            let meta = rootCount > 0 ? "Online · \(sessText) · \(rootCount) \(rootCount == 1 ? "workspace" : "workspaces")" : "Online · \(sessText)"
                            Text(meta)
                                .font(.system(size: 11.2))
                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                                .lineLimit(1)
                        } else {
                            Text("Offline · seen \(CodePathHelpers.relativeTime(from: runner.lastSeenAt))")
                                .font(.system(size: 11.2))
                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                                .lineLimit(1)
                        }
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(OrbitCodePalette.text3(scheme))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if !runner.cwdRoots.isEmpty && isSelected {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(runner.cwdRoots.prefix(4), id: \.self) { root in
                            Text(CodePathHelpers.shortPath(root))
                                .font(.system(size: 9.8, design: .monospaced))
                                .foregroundStyle(OrbitCodePalette.text2(scheme))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(OrbitCodePalette.surf1(scheme)))
                        }
                    }
                }
                .padding(.leading, 45)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(isSelected ? OrbitCodePalette.surf2(scheme) : OrbitCodePalette.elev1(scheme))
        )
    }

    private func sessionCard(_ session: CodeSessionSummary, runner: CodeRunner) -> some View {
        Button {
            code.openSession(runnerId: runner.id, sessionId: session.id)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text(session.displayTitle)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: 6)
                    sessionStatusChip(session)
                }

                HStack {
                    Text(CodePathHelpers.shortPath(session.repo ?? session.cwd))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(runner.name)
                        .lineLimit(1)
                }
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(OrbitCodePalette.text3(scheme))
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func sessionStatusChip(_ session: CodeSessionSummary) -> some View {
        if session.isAwaitingApproval {
            CodeChip(text: "Approve", fg: OrbitCodePalette.amberText, bg: OrbitCodePalette.amberSoft)
        } else if session.isLive {
            CodeChip(text: "Live", fg: OrbitCodePalette.greenText, bg: OrbitCodePalette.greenSoft)
        } else if let updated = session.updatedAt {
            CodeChip(text: CodePathHelpers.relativeTime(from: updated), fg: OrbitCodePalette.text3(scheme), bg: OrbitCodePalette.surf1(scheme))
        } else {
            CodeChip(text: session.status?.capitalized ?? "Idle", fg: OrbitCodePalette.text3(scheme), bg: OrbitCodePalette.surf1(scheme))
        }
    }

    private var emptyRunnersCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "terminal")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(OrbitCodePalette.text(scheme))
                Text("Pair your first runner")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(OrbitCodePalette.text(scheme))
            }
            Text("Sessions stay strictly on your laptop or workstation — Orbit Hub only relays live events and approvals.")
                .font(.system(size: 12.5))
                .foregroundStyle(OrbitCodePalette.text2(scheme))
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 3) {
                Text("$ orbit pair runner")
                    .foregroundStyle(OrbitCodePalette.text(scheme))
                Text("# then on your dev machine:")
                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                Text("$ orbit code login")
                    .foregroundStyle(OrbitCodePalette.text(scheme))
            }
            .font(.system(size: 11.5, design: .monospaced))
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(OrbitCodePalette.cmdBg(scheme)))
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(OrbitCodePalette.elev1(scheme)))
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.system(size: 10.8, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(OrbitCodePalette.text3(scheme))
            .padding(.horizontal, 6)
            .padding(.top, 4)
    }
}
