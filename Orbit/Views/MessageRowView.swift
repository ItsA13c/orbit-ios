import SwiftUI
import UIKit

struct MessageRowView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var store: AppStore
    let message: ChatMessage
    let isLastAssistant: Bool
    let isStreaming: Bool

    @State private var showThought = false
    @State private var copied = false

    var body: some View {
        switch message.role {
        case .user:
            userBubble
        case .assistant:
            assistantBlock
        case .tool, .system:
            EmptyView()
        }
    }

    private var userBubble: some View {
        HStack {
            Spacer(minLength: 52)
            VStack(alignment: .trailing, spacing: 8) {
                if let atts = message.attachments, !atts.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(atts) { att in
                            if let ui = UIImage(contentsOfFile: store.imageURL(for: att).path) {
                                Image(uiImage: ui)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 120, height: 120)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                }
            }
        }
    }

    private var assistantBlock: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reasoning = message.reasoning, !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.18)) { showThought.toggle() }
                    } label: {
                        HStack(spacing: 5) {
                            Text("Thought process")
                                .font(.system(size: 13, weight: .medium))
                            Image(systemName: showThought ? "chevron.down" : "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                    }
                    .buttonStyle(.plain)

                    if showThought {
                        HStack(alignment: .top, spacing: 0) {
                            RoundedRectangle(cornerRadius: 2)
                                .fill(OrbitColors.border(scheme).opacity(1.8))
                                .frame(width: 2)
                            OrbitMarkdownView(text: reasoning, muted: true)
                                .padding(.leading, 12)
                        }
                    }
                }
            }

            if let calls = message.toolCalls, !calls.isEmpty {
                VStack(spacing: 7) {
                    ForEach(calls) { tc in
                        ToolCallCardView(record: tc)
                    }
                }
            }

            if !message.content.isEmpty {
                OrbitMarkdownView(text: message.content)
                    .textSelection(.enabled)
            } else if isStreaming {
                HStack(spacing: 5) {
                    ProgressView().controlSize(.small)
                    Text("Thinking…")
                        .font(.system(size: 13))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                }
                .padding(.vertical, 2)
            }

            if !isStreaming && (!message.content.isEmpty || message.stats != nil) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 14) {
                        Button {
                            let av = UIActivityViewController(activityItems: [message.content], applicationActivities: nil)
                            UIApplication.shared.connectedScenes
                                .compactMap { $0 as? UIWindowScene }
                                .first?.windows.first?.rootViewController?
                                .present(av, animated: true)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 13.5))
                        }

                        Button {
                            UIPasteboard.general.string = message.content
                            copied = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                copied = false
                            }
                        } label: {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 13))
                        }

                        if isLastAssistant {
                            Button {
                                store.regenerateLast()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 13))
                            }
                        }
                    }
                    .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    .buttonStyle(.plain)

                    if store.settings.showTokenStats, let stats = message.stats {
                        Text(stats.formatted)
                            .font(.system(size: 11.5))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                            .monospacedDigit()
                    }
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ToolCallCardView: View {
    @Environment(\.colorScheme) private var scheme
    let record: ToolCallRecord
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.16)) { expanded.toggle() }
            } label: {
                HStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(badgeColor.opacity(0.16))
                            .frame(width: 24, height: 24)
                        if !record.isCompleted {
                            ProgressView().controlSize(.mini).tint(badgeColor)
                        } else {
                            Image(systemName: record.isError ? "exclamationmark.triangle" : "checkmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundStyle(badgeColor)
                        }
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 4) {
                            Text(record.toolName)
                                .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(OrbitColors.primaryText(scheme))
                            Text("· \(record.serverName)")
                                .font(.system(size: 12))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        }
                        Text(statusText)
                            .font(.system(size: 11))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    }
                    Spacer()
                    Image(systemName: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 9)
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    Rectangle().fill(OrbitColors.border(scheme).opacity(0.7)).frame(height: 0.6)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Arguments")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(OrbitColors.tertiaryText(scheme))
                        Text(record.argumentsJSON)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(OrbitColors.secondaryText(scheme))
                            .textSelection(.enabled)
                        if let res = record.resultText {
                            Text("Result")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(OrbitColors.tertiaryText(scheme))
                                .padding(.top, 2)
                            Text(String(res.prefix(1200)))
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(record.isError ? OrbitColors.red : OrbitColors.secondaryText(scheme))
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.horizontal, 11)
                    .padding(.bottom, 10)
                }
            }
        }
        .orbitCard(cornerRadius: 14)
    }

    private var badgeColor: Color {
        if !record.isCompleted { return OrbitColors.accent }
        return record.isError ? OrbitColors.red : OrbitColors.green
    }

    private var statusText: String {
        if !record.isCompleted { return "Running…" }
        if record.isError { return "Failed" }
        if let ms = record.durationMs { return "Completed · \(ms) ms" }
        return "Completed"
    }
}
