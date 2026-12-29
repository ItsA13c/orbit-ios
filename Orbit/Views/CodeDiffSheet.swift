import SwiftUI
import UIKit

struct CodeDiffSheet: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss

    let target: CodeDiffSheetTarget
    var runnerName: String? = nil
    var pendingApproval: CodeUiRequest? = nil
    var onApprovePending: (() -> Void)? = nil

    @State private var wrapLines = false
    @State private var copied = false

    private var parsed: ParsedDiff {
        DiffParser.parse(target.diff, fallbackFile: target.file)
    }

    private var matchingPendingApproval: CodeUiRequest? {
        guard let req = pendingApproval, !req.resolved else { return nil }
        let payload = req.payload
        guard !payload.isInput && !payload.isSelect else { return nil }
        if let reqDiff = payload.diff, !reqDiff.isEmpty, reqDiff == target.diff {
            return req
        }
        let filePath = parsed.file.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let baseName = (filePath as NSString).lastPathComponent
        let ignored = Set(["changes", "diff", "patch", "file"])
        var candidates: [String] = []
        if filePath.count >= 3 && !ignored.contains(filePath) {
            candidates.append(filePath)
        }
        if baseName.count >= 3 && baseName != filePath && !ignored.contains(baseName) {
            candidates.append(baseName)
        }
        guard !candidates.isEmpty else { return nil }
        let haystack = [payload.command, payload.message, payload.title]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        guard !haystack.isEmpty else { return nil }
        return candidates.contains(where: { haystack.contains($0) }) ? req : nil
    }

    var body: some View {
        let p = parsed
        VStack(spacing: 0) {
            Capsule()
                .fill(OrbitCodePalette.text(scheme).opacity(0.22))
                .frame(width: 38, height: 4)
                .padding(.top, 10)
                .padding(.bottom, 12)

            // Header
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(p.file)
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 6) {
                        Text("+\(p.additions)")
                            .foregroundStyle(OrbitCodePalette.greenText)
                        Text("−\(p.deletions)")
                            .foregroundStyle(OrbitCodePalette.redText)
                        if let runnerName {
                            Text("· \(runnerName)")
                                .foregroundStyle(OrbitCodePalette.text3(scheme))
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                }
                Spacer(minLength: 8)
                Button {
                    wrapLines.toggle()
                } label: {
                    Text("Wrap")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(wrapLines ? OrbitCodePalette.primaryInk(scheme) : OrbitCodePalette.text2(scheme))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(wrapLines ? OrbitCodePalette.primary(scheme) : OrbitCodePalette.surf1(scheme)))
                }
                .buttonStyle(.plain)

                Button {
                    UIPasteboard.general.string = target.diff
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_200_000_000)
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(copied ? OrbitCodePalette.greenText : OrbitCodePalette.text2(scheme))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(OrbitCodePalette.surf1(scheme)))
                }
                .buttonStyle(.plain)

                Button { dismiss() } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(OrbitCodePalette.text2(scheme))
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(OrbitCodePalette.surf1(scheme)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            // Scrollable tonal diff lines (zero borders)
            GeometryReader { geo in
                ScrollView(wrapLines ? .vertical : [.vertical, .horizontal], showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(p.lines) { line in
                            diffLineRow(line)
                        }
                    }
                    .frame(
                        width: wrapLines ? geo.size.width : nil,
                        alignment: .leading
                    )
                    .frame(
                        minWidth: wrapLines ? nil : geo.size.width,
                        alignment: .leading
                    )
                    .padding(.vertical, 6)
                }
            }
            .background(OrbitCodePalette.cmdBg(scheme))

            // Footer
            HStack(spacing: 8) {
                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(OrbitCodePalette.text(scheme))
                        .frame(maxWidth: matchingPendingApproval != nil && onApprovePending != nil ? 116 : .infinity)
                        .frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(OrbitCodePalette.surf2(scheme)))
                }
                .buttonStyle(.plain)

                if matchingPendingApproval != nil, let onApprovePending {
                    Button {
                        onApprovePending()
                        dismiss()
                    } label: {
                        Text("Approve pending cmd")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(OrbitCodePalette.primary(scheme)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .background(OrbitCodePalette.sheetBg(scheme).ignoresSafeArea())
    }

    @ViewBuilder
    private func diffLineRow(_ line: DiffLine) -> some View {
        switch line.kind {
        case .hunk:
            Text(line.text)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(OrbitCodePalette.text3(scheme))
                .padding(.horizontal, 14)
                .padding(.vertical, 4)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(OrbitCodePalette.surf1(scheme))
        case .meta:
            Text(line.text)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(OrbitCodePalette.text4(scheme))
                .padding(.horizontal, 14)
                .padding(.vertical, 1)
                .frame(maxWidth: .infinity, alignment: .leading)
        case .add, .del, .ctx:
            let bg: Color = {
                switch line.kind {
                case .add: return OrbitCodePalette.greenSoft
                case .del: return OrbitCodePalette.redSoft
                default: return .clear
                }
            }()
            let fg: Color = {
                switch line.kind {
                case .add: return OrbitCodePalette.greenText
                case .del: return OrbitCodePalette.redText
                default: return OrbitCodePalette.text2(scheme)
                }
            }()
            HStack(alignment: .top, spacing: 0) {
                Text(line.lineNumber)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(OrbitCodePalette.text4(scheme))
                    .frame(width: 34, alignment: .trailing)
                    .padding(.trailing, 8)
                Text(line.sign)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(fg.opacity(0.85))
                    .frame(width: 14, alignment: .center)
                Text(line.text.isEmpty ? " " : line.text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(fg)
                    .fixedSize(horizontal: !wrapLines, vertical: true)
                    .padding(.trailing, 16)
            }
            .padding(.vertical, 1.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(bg)
        }
    }
}
