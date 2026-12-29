import SwiftUI

struct CodeNewSessionSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var store: AppStore
    @ObservedObject var code: CodeStore

    @State private var runnerId: String = ""
    @State private var cwd: String = ""
    @State private var model: String = ""
    @State private var mode: ApprovalMode = .auto
    @State private var prompt: String = ""
    @State private var creating = false
    @State private var localError: String? = nil

    private var selectedRunner: CodeRunner? {
        code.runners.first { $0.id == runnerId }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let err = localError {
                        Text(err)
                            .font(.system(size: 12.5))
                            .foregroundStyle(OrbitCodePalette.redText)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.redSoft))
                    }

                    // Runner picker
                    VStack(alignment: .leading, spacing: 8) {
                        label("Runner")
                        VStack(spacing: 6) {
                            ForEach(code.runners) { r in
                                let active = runnerId == r.id
                                Button {
                                    guard r.online else { return }
                                    runnerId = r.id
                                    if let firstRoot = r.cwdRoots.first { cwd = firstRoot }
                                } label: {
                                    HStack(spacing: 10) {
                                        CodeStatusDot(style: r.online ? .online : .offline)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(r.name)
                                                .font(.system(size: 13.5, weight: .semibold))
                                                .foregroundStyle(OrbitCodePalette.text(scheme))
                                            Text(r.online ? r.osLabel : "Offline")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                                        }
                                        Spacer()
                                        if active {
                                            Image(systemName: "checkmark")
                                                .font(.system(size: 12, weight: .bold))
                                                .foregroundStyle(OrbitCodePalette.text(scheme))
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(active ? OrbitCodePalette.surf3(scheme) : OrbitCodePalette.surf1(scheme)))
                                    .opacity(r.online ? 1 : 0.45)
                                }
                                .buttonStyle(.plain)
                                .disabled(!r.online)
                            }
                        }
                    }

                    // Workspace path
                    VStack(alignment: .leading, spacing: 8) {
                        label("Workspace path")
                        TextField("/home/user/dev/my-app", text: $cwd)
                            .font(.system(size: 13, design: .monospaced))
                            .foregroundStyle(OrbitCodePalette.text(scheme))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.surf1(scheme)))

                        if let roots = selectedRunner?.cwdRoots, !roots.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(roots, id: \.self) { root in
                                        let isPicked = cwd == root
                                        Button {
                                            cwd = root
                                        } label: {
                                            Text(CodePathHelpers.shortPath(root))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(isPicked ? OrbitCodePalette.primaryInk(scheme) : OrbitCodePalette.text2(scheme))
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 6)
                                                .background(Capsule().fill(isPicked ? OrbitCodePalette.primary(scheme) : OrbitCodePalette.surf1(scheme)))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }

                    // Approval mode
                    VStack(alignment: .leading, spacing: 8) {
                        label("Approval mode")
                        HStack(spacing: 3) {
                            ForEach(ApprovalMode.allCases) { opt in
                                let active = mode == opt
                                Button {
                                    mode = opt
                                } label: {
                                    Text(opt.label)
                                        .font(.system(size: 12, weight: .semibold))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .foregroundStyle(
                                            active
                                                ? (opt == .yolo ? Color(red: 0.035, green: 0.035, blue: 0.043) : OrbitCodePalette.primaryInk(scheme))
                                                : OrbitCodePalette.text2(scheme)
                                        )
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            Capsule().fill(
                                                active
                                                    ? (opt == .yolo ? OrbitCodePalette.amber : OrbitCodePalette.primary(scheme))
                                                    : .clear
                                            )
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(3)
                        .background(Capsule().fill(OrbitCodePalette.surf1(scheme)))
                        Text(mode.description)
                            .font(.system(size: 11.5))
                            .foregroundStyle(OrbitCodePalette.text3(scheme))
                    }

                    // Model picker
                    VStack(alignment: .leading, spacing: 8) {
                        label("Model")
                        Menu {
                            Button("Runner default") { model = "" }
                            ForEach(store.visibleModels) { m in
                                let key = "\(m.providerId)/\(m.id)"
                                Button("\(m.resolvedDisplayName) (\(m.providerName ?? m.providerId))") {
                                    model = key
                                }
                            }
                        } label: {
                            HStack {
                                Text(model.isEmpty ? "Runner default" : model)
                                    .font(.system(size: 13, design: model.isEmpty ? .default : .monospaced))
                                    .foregroundStyle(OrbitCodePalette.text(scheme))
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(OrbitCodePalette.text3(scheme))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.surf1(scheme)))
                        }
                    }

                    // Initial prompt
                    VStack(alignment: .leading, spacing: 8) {
                        label("Initial prompt (optional)")
                        TextField("Inspect failing tests and propose a minimal fix…", text: $prompt, axis: .vertical)
                            .lineLimit(3...6)
                            .font(.system(size: 13.5))
                            .foregroundStyle(OrbitCodePalette.text(scheme))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OrbitCodePalette.surf1(scheme)))
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if creating {
                                ProgressView()
                                    .controlSize(.small)
                                    .tint(OrbitCodePalette.primaryInk(scheme))
                            }
                            Text(creating ? "Starting…" : "Start session")
                                .font(.system(size: 14, weight: .semibold))
                        }
                        .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(OrbitCodePalette.primary(scheme)))
                        .opacity(canSubmit ? 1 : 0.45)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canSubmit || creating)

                    Text("Sessions stay locally on your runner device.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(OrbitCodePalette.text3(scheme))
                        .frame(maxWidth: .infinity)
                }
                .padding(18)
            }
            .background(OrbitCodePalette.sheetBg(scheme).ignoresSafeArea())
            .navigationTitle("New Session")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { dismiss() }
                        .foregroundStyle(OrbitCodePalette.text2(scheme))
                }
            }
            .onAppear {
                let initial = code.selectedRunner?.online == true
                    ? code.selectedRunner
                    : code.runners.first(where: { $0.online })
                runnerId = initial?.id ?? ""
                cwd = initial?.cwdRoots.first ?? "~/"
                if let m = store.selectedModel {
                    model = "\(m.providerId)/\(m.id)"
                }
            }
        }
    }

    private var canSubmit: Bool {
        !runnerId.isEmpty && !cwd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.system(size: 10.5, weight: .semibold))
            .tracking(0.5)
            .foregroundStyle(OrbitCodePalette.text3(scheme))
    }

    private func submit() async {
        creating = true
        localError = nil
        defer { creating = false }
        do {
            try await code.createSession(
                runnerId: runnerId,
                cwd: cwd.trimmingCharacters(in: .whitespacesAndNewlines),
                model: model.isEmpty ? nil : model,
                mode: mode,
                prompt: prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        } catch {
            localError = error.localizedDescription
        }
    }
}
