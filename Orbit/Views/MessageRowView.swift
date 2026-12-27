import SwiftUI
import UIKit

struct ExtractedSource: Identifiable, Hashable {
    var id: String { url }
    var title: String
    var domain: String
    var url: String
}

struct AssistantTurn: Identifiable {
    var id: String
    var reasoning: String?
    var toolCalls: [HubToolCall]
    var content: String
    var stats: GenerationStats?
    var isLastAssistant: Bool
    var isStreaming: Bool
}

struct MessageRowView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    let message: ChatMessage

    var body: some View {
        HStack {
            Spacer(minLength: 52)
            VStack(alignment: .trailing, spacing: 6) {
                if let atts = message.attachments, !atts.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(atts) { att in
                                AuthenticatedImageView(attachment: att, width: 120, height: 120, cornerRadius: 14)
                            }
                        }
                    }
                }
                if !message.content.isEmpty {
                    Text(message.content)
                        .font(.system(size: 15))
                        .foregroundStyle(OrbitColors.primaryText(scheme))
                        .padding(.horizontal, 15)
                        .padding(.vertical, 11)
                        .background(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(OrbitColors.surfaceElevated(scheme))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .strokeBorder(OrbitColors.border(scheme), lineWidth: 0.7)
                        )
                        .textSelection(.enabled)
                        .contextMenu {
                            Button {
                                UIPasteboard.general.string = message.content
                            } label: {
                                Label("Copy", systemImage: "doc.on.doc")
                            }
                            Button {
                                store.activeSheet = .editMessage(message)
                            } label: {
                                Label("Edit", systemImage: "pencil")
                            }
                        }
                }

                // Subtle inline edit action for easy discovery on touch
                Button {
                    store.activeSheet = .editMessage(message)
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme).opacity(0.8))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Edit message")
            }
        }
    }
}

struct AssistantTurnView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    let turn: AssistantTurn

    @State private var expanded = false
    @State private var showSources = false
    @State private var copied = false

    private var hasReasoning: Bool {
        !(turn.reasoning ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasActivity: Bool {
        hasReasoning || !turn.toolCalls.isEmpty
    }

    private var anyToolRunning: Bool {
        turn.toolCalls.contains { !$0.isCompleted }
    }

    private var sources: [ExtractedSource] {
        extractSources(from: turn.toolCalls)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if hasActivity {
                activityDisclosure
            }

            if !turn.content.isEmpty {
                OrbitMarkdownView(text: turn.content)
                    .textSelection(.enabled)
            } else if turn.isStreaming && !anyToolRunning {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(hasReasoning ? "Thinking…" : "Responding…")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                }
                .padding(.vertical, 2)
            }

            if !turn.isStreaming && (!turn.content.isEmpty || turn.stats != nil || !sources.isEmpty) {
                footerRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $showSources) {
            SourcesSheetView(sources: sources)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    // MARK: - Claude-style single minimal inline activity line

    private var activityDisclosure: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                withAnimation(.easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: 7) {
                    if anyToolRunning {
                        ProgressView()
                            .controlSize(.mini)
                            .tint(OrbitColors.secondaryText(scheme))
                    } else if !turn.toolCalls.isEmpty {
                        Image(systemName: turn.toolCalls.contains(where: { $0.isError }) ? "exclamationmark.circle" : "globe")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(turn.toolCalls.contains(where: { $0.isError }) ? OrbitColors.red : OrbitColors.secondaryText(scheme))
                    }

                    Text(activitySummary)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if let dur = totalDurationLabel {
                        Text(dur)
                            .font(.system(size: 12.5))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            .monospacedDigit()
                    }

                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                }
                .padding(.vertical, 2)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                HStack(alignment: .top, spacing: 0) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(OrbitColors.border(scheme).opacity(1.6))
                        .frame(width: 2)
                        .padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 10) {
                        if let reasoning = turn.reasoning, !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            OrbitMarkdownView(text: reasoning, muted: true)
                        }
                        ForEach(turn.toolCalls) { tc in
                            InlineToolStepView(record: tc)
                        }
                    }
                    .padding(.leading, 12)
                }
                .padding(.bottom, 2)
            }
        }
    }

    private var activitySummary: String {
        if let active = turn.toolCalls.last(where: { !$0.isCompleted }) {
            return "Using \(active.serverName): \(humanToolName(active.name))"
        }
        if !turn.toolCalls.isEmpty {
            let servers = Array(NSOrderedSet(array: turn.toolCalls.map { $0.serverName })) as? [String] ?? []
            let actions = Array(NSOrderedSet(array: turn.toolCalls.map { pastTenseAction($0.name) })) as? [String] ?? []
            let serverPart = servers.first.map { "Used \($0)" } ?? "Used tools"
            let actionPart = actions.prefix(2).joined(separator: ", ")
            return actionPart.isEmpty ? serverPart : "\(serverPart), \(actionPart)"
        }
        return "Thought process"
    }

    private var totalDurationLabel: String? {
        let total = turn.toolCalls.compactMap { $0.durationMs }.reduce(0, +)
        guard total > 0 else { return nil }
        if total >= 1000 {
            return String(format: "%.1fs", Double(total) / 1000.0)
        }
        return "\(total)ms"
    }

    private func humanToolName(_ raw: String) -> String {
        raw.replacingOccurrences(of: "_", with: " ").capitalized
    }

    private func pastTenseAction(_ raw: String) -> String {
        let low = raw.lowercased()
        if low.contains("web_search") || low.contains("search") { return "searched the web" }
        if low.contains("fetch") || low.contains("read") || low.contains("get") { return "read pages" }
        if low.contains("write") || low.contains("save") || low.contains("create") { return "updated notes" }
        return raw.replacingOccurrences(of: "_", with: " ")
    }

    // MARK: - Footer (Actions + Sources stack + Token stats)

    private var footerRow: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 14) {
                Button {
                    let av = UIActivityViewController(activityItems: [turn.content], applicationActivities: nil)
                    UIApplication.shared.connectedScenes
                        .compactMap { $0 as? UIWindowScene }
                        .first?.windows.first?.rootViewController?
                        .present(av, animated: true)
                } label: {
                    Image(systemName: "square.and.arrow.up")
                        .font(.system(size: 13.5))
                }

                Button {
                    UIPasteboard.general.string = turn.content
                    copied = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copied = false
                    }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 13))
                }

                if turn.isLastAssistant {
                    Button {
                        store.regenerateLast()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 13))
                    }
                }

                if !sources.isEmpty {
                    Spacer(minLength: 8)
                    Button {
                        showSources = true
                    } label: {
                        HStack(spacing: 6) {
                            HStack(spacing: -6) {
                                ForEach(Array(sources.prefix(3).enumerated()), id: \.element.id) { _, src in
                                    SourceFaviconView(domain: src.domain, size: 18)
                                        .overlay(Circle().strokeBorder(OrbitColors.bg(scheme), lineWidth: 1.5))
                                }
                            }
                            Text("\(sources.count) \(sources.count == 1 ? "source" : "sources")")
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(OrbitColors.secondaryText(scheme))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .foregroundStyle(OrbitColors.tertiaryText(scheme))
            .buttonStyle(.plain)

            if store.prefs.showTokenStats, let stats = turn.stats, !stats.formatted.isEmpty {
                Text(stats.formatted)
                    .font(.system(size: 11.5))
                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    .monospacedDigit()
            }
        }
        .padding(.top, 2)
    }

    private func extractSources(from calls: [HubToolCall]) -> [ExtractedSource] {
        var seen = Set<String>()
        var out: [ExtractedSource] = []
        guard let regex = try? NSRegularExpression(pattern: "https?://[^\\s\"'\\)\\]>]+", options: []) else { return out }
        for call in calls {
            guard let text = call.result else { continue }
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                var urlStr = ns.substring(with: match.range)
                while urlStr.hasSuffix(".") || urlStr.hasSuffix(",") || urlStr.hasSuffix(";") { urlStr.removeLast() }
                guard !seen.contains(urlStr), let url = URL(string: urlStr), let host = url.host else { continue }
                seen.insert(urlStr)
                let cleanDomain = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
                let pathLabel = url.lastPathComponent.isEmpty || url.lastPathComponent == "/" ? cleanDomain : url.lastPathComponent.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
                out.append(ExtractedSource(title: pathLabel, domain: cleanDomain, url: urlStr))
                if out.count >= 40 { return out }
            }
        }
        return out
    }
}

private struct InlineToolStepView: View {
    @Environment(\.colorScheme) private var scheme
    let record: HubToolCall
    @State private var showDetail = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.14)) { showDetail.toggle() }
            } label: {
                HStack(spacing: 6) {
                    if !record.isCompleted {
                        ProgressView().controlSize(.mini).tint(OrbitColors.secondaryText(scheme))
                    } else {
                        Image(systemName: record.isError ? "xmark.circle" : "magnifyingglass")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(record.isError ? OrbitColors.red : OrbitColors.tertiaryText(scheme))
                    }
                    Text(stepLabel)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                    if let ms = record.durationMs {
                        Text("\(ms) ms")
                            .font(.system(size: 11))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            .monospacedDigit()
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showDetail {
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.args)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        .textSelection(.enabled)
                    if let err = record.error, !err.isEmpty {
                        Text(String(err.prefix(900)))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(OrbitColors.red)
                            .textSelection(.enabled)
                    } else if let res = record.result {
                        Text(String(res.prefix(900)))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                            .textSelection(.enabled)
                    }
                }
                .padding(.top, 2)
                .padding(.leading, 18)
            }
        }
    }

    private var stepLabel: String {
        if let data = record.args.data(using: .utf8),
           let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            if let q = obj["query"] as? String ?? obj["objective"] as? String {
                return "\(record.name): \(q)"
            }
            if let qs = obj["search_queries"] as? [String], let first = qs.first {
                return "\(record.name): \(first)"
            }
            if let u = obj["url"] as? String {
                return "\(record.name): \(u)"
            }
        }
        return "\(record.serverName) · \(record.name)"
    }
}

private struct SourcesSheetView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dismiss) private var dismiss
    let sources: [ExtractedSource]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(sources.enumerated()), id: \.element.id) { idx, src in
                        if let link = URL(string: src.url) {
                            Link(destination: link) {
                                HStack(spacing: 11) {
                                    SourceFaviconView(domain: src.domain, size: 28, isRoundedRect: true)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(src.title)
                                            .font(.system(size: 14, weight: .medium))
                                            .foregroundStyle(OrbitColors.primaryText(scheme))
                                            .lineLimit(1)
                                        Text(src.domain)
                                            .font(.system(size: 12))
                                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                    }
                                    Spacer()
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 11)
                            }
                            if idx < sources.count - 1 {
                                Rectangle().fill(OrbitColors.border(scheme).opacity(0.6)).frame(height: 0.6)
                            }
                        }
                    }
                }
                .orbitCard(cornerRadius: 16)
                .padding(16)
            }
            .background(OrbitColors.bg(scheme).ignoresSafeArea())
            .navigationTitle("Sources (\(sources.count))")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct SourceFaviconView: View {
    @Environment(\.colorScheme) private var scheme
    let domain: String
    var size: CGFloat = 18
    var isRoundedRect: Bool = false

    private var faviconURL: URL? {
        guard let encoded = domain.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "https://www.google.com/s2/favicons?domain=\(encoded)&sz=64")
    }

    var body: some View {
        let content = Group {
            if let url = faviconURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        fallback
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .background(OrbitColors.surfaceElevated(scheme))

        if isRoundedRect {
            content.clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
        } else {
            content.clipShape(Circle())
        }
    }

    private var fallback: some View {
        Text(String(domain.prefix(1)).uppercased())
            .font(.system(size: max(9, size * 0.48), weight: .bold))
            .foregroundStyle(OrbitColors.primaryText(scheme))
            .frame(width: size, height: size)
            .background(OrbitColors.surfaceElevated(scheme))
    }
}
