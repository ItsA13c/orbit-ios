import SwiftUI
import UIKit

enum MDBlock: Identifiable {
    case heading(level: Int, text: String)
    case paragraph(text: String)
    case blockquote(lines: [String])
    case code(language: String, code: String)
    case bullet(indent: Int, text: String)
    case numbered(indent: Int, index: String, text: String)
    case checkbox(checked: Bool, text: String)
    case table(headers: [String], alignments: [TextAlignment], rows: [[String]])
    case mathBlock(latex: String)
    case divider

    var id: String {
        switch self {
        case .heading(let l, let t): return "h\(l):\(t.prefix(32)):\(t.hashValue)"
        case .paragraph(let t): return "p:\(t.prefix(24)):\(t.hashValue)"
        case .blockquote(let l): return "q:\(l.joined().hashValue)"
        case .code(let lang, let c): return "c:\(lang):\(c.hashValue)"
        case .bullet(let i, let t): return "b\(i):\(t.hashValue)"
        case .numbered(let i, let n, let t): return "n\(i).\(n):\(t.hashValue)"
        case .checkbox(let c, let t): return "x\(c):\(t.hashValue)"
        case .table(let h, _, let r): return "t:\(h.joined().hashValue):\(r.count)"
        case .mathBlock(let l): return "m:\(l.hashValue)"
        case .divider: return "hr"
        }
    }
}

private final class BlocksCacheBox {
    let blocks: [MDBlock]
    init(_ blocks: [MDBlock]) { self.blocks = blocks }
}

private enum OrbitMarkdownCache {
    static let blocks: NSCache<NSString, BlocksCacheBox> = {
        let cache = NSCache<NSString, BlocksCacheBox>()
        cache.countLimit = 256
        return cache
    }()

    static let inline: NSCache<NSString, NSAttributedString> = {
        let cache = NSCache<NSString, NSAttributedString>()
        cache.countLimit = 512
        return cache
    }()

    static let code: NSCache<NSString, NSAttributedString> = {
        let cache = NSCache<NSString, NSAttributedString>()
        cache.countLimit = 256
        return cache
    }()

    static let keywordRegex = try? NSRegularExpression(
        pattern: "\\b(struct|class|enum|func|let|var|return|if|else|for|in|while|import|guard|async|await|try|catch|def|const|function|export|from|curl|true|false|nil|null)\\b",
        options: []
    )
    static let typeRegex = try? NSRegularExpression(
        pattern: "\\b[A-Z][A-Za-z0-9_]+\\b",
        options: []
    )
    static let stringOrCommentRegex = try? NSRegularExpression(
        pattern: "(\"([^\"\\\\]|\\\\.)*\")|(//[^\\n]*|#[^\\n]*)",
        options: []
    )
}

struct OrbitMarkdownView: View, Equatable {
    @Environment(\.colorScheme) private var scheme
    let text: String
    var muted: Bool = false
    var onQuote: ((String) -> Void)? = nil

    @State private var toggledChecks: Set<String> = []
    @State private var copiedBlockId: String?

    static func == (lhs: OrbitMarkdownView, rhs: OrbitMarkdownView) -> Bool {
        lhs.text == rhs.text && lhs.muted == rhs.muted
    }

    var body: some View {
        let blocks = cachedParseBlocks(text)
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { offset, block in
                renderBlock(block, index: offset)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cachedParseBlocks(_ input: String) -> [MDBlock] {
        let key = input as NSString
        if let hit = OrbitMarkdownCache.blocks.object(forKey: key) {
            return hit.blocks
        }
        let parsed = parseBlocks(input)
        OrbitMarkdownCache.blocks.setObject(BlocksCacheBox(parsed), forKey: key)
        return parsed
    }

    @ViewBuilder
    private func renderBlock(_ block: MDBlock, index: Int) -> some View {
        switch block {
        case .heading(let level, let t):
            let size: CGFloat = {
                switch level {
                case 1: return 23
                case 2: return 19
                case 3: return 16.5
                case 4: return 15.5
                case 5: return 14.5
                default: return 13.5
                }
            }()
            inlineText(t, size: size, weight: .bold)
                .padding(.top, level == 1 ? 4 : 6)

        case .paragraph(let t):
            inlineText(t, size: muted ? 13 : 15, weight: .regular, lineSpacing: 3.2)

        case .blockquote(let lines):
            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(OrbitColors.secondaryText(scheme).opacity(0.65))
                    .frame(width: 3)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        inlineText(line, size: 14, weight: .regular, forceMuted: true)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                Spacer(minLength: 0)
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.04))
            )
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

        case .code(let lang, let code):
            let key = "\(lang):\(code.hashValue)"
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(lang.isEmpty ? "code" : lang)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(OrbitColors.tertiaryText(scheme))
                    Spacer()
                    Button {
                        UIPasteboard.general.string = code
                        copiedBlockId = key
                        Task {
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            if copiedBlockId == key { copiedBlockId = nil }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: copiedBlockId == key ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 10))
                            Text(copiedBlockId == key ? "Copied" : "Copy")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(OrbitColors.secondaryText(scheme))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .overlay(alignment: .bottom) {
                    Rectangle().fill(OrbitColors.codeBorder(scheme)).frame(height: 0.7)
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    SelectableTextView(
                        attributedText: highlightCodeNS(code, language: lang, scheme: scheme),
                        hugWidth: true,
                        onQuote: onQuote
                    )
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(OrbitColors.codeBG(scheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(OrbitColors.codeBorder(scheme), lineWidth: 0.9)
            )

        case .bullet(let indent, let t):
            HStack(alignment: .top, spacing: 8) {
                Text(indent > 0 ? "◦" : "•")
                    .font(.system(size: indent > 0 ? 15 : 14, weight: .semibold))
                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                    .frame(width: 12, alignment: .center)
                    .fixedSize()
                inlineText(t, size: muted ? 13 : 15, weight: .regular, lineSpacing: 2.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, CGFloat(indent) * 16 + 2)

        case .numbered(let indent, let num, let t):
            HStack(alignment: .top, spacing: 7) {
                Text("\(num).")
                    .font(.system(size: muted ? 13 : 14.5, weight: .medium))
                    .foregroundStyle(OrbitColors.secondaryText(scheme))
                    .monospacedDigit()
                    .fixedSize()
                inlineText(t, size: muted ? 13 : 15, weight: .regular, lineSpacing: 2.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, CGFloat(indent) * 16 + 2)

        case .checkbox(let checked, let t):
            let key = "\(index):\(t)"
            let isOn = toggledChecks.contains(key) ? !checked : checked
            HStack(alignment: .top, spacing: 9) {
                Button {
                    if toggledChecks.contains(key) { toggledChecks.remove(key) } else { toggledChecks.insert(key) }
                } label: {
                    ZStack {
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(isOn ? OrbitColors.accent : Color.clear)
                            .frame(width: 17, height: 17)
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(isOn ? OrbitColors.accent : OrbitColors.tertiaryText(scheme), lineWidth: 1.4)
                            )
                        if isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.top, 1)
                }
                .buttonStyle(.plain)
                .fixedSize()
                inlineText(t, size: 15, weight: .regular, lineSpacing: 2.8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 2)

        case .table(let headers, let alignments, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(headers.indices, id: \.self) { ci in
                            let align = ci < alignments.count ? alignments[ci] : .leading
                            inlineText(headers[ci], size: 13, weight: .semibold, alignment: nsTextAlign(align), hugWidth: true)
                                .frame(alignment: frameAlign(align))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 8)
                                .background(scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.05))
                        }
                    }
                    Rectangle().fill(OrbitColors.border(scheme)).frame(height: 0.8)
                    ForEach(rows.indices, id: \.self) { ri in
                        GridRow {
                            ForEach(headers.indices, id: \.self) { ci in
                                let cell = ci < rows[ri].count ? rows[ri][ci] : ""
                                let align = ci < alignments.count ? alignments[ci] : .leading
                                inlineText(cell, size: 13, weight: .regular, forceMuted: true, alignment: nsTextAlign(align), hugWidth: true)
                                    .frame(alignment: frameAlign(align))
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                            }
                        }
                        if ri < rows.count - 1 {
                            Rectangle().fill(OrbitColors.border(scheme).opacity(0.65)).frame(height: 0.6)
                        }
                    }
                }
                .background(scheme == .dark ? Color.white.opacity(0.02) : Color.white)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(OrbitColors.border(scheme), lineWidth: 0.9)
                )
            }

        case .mathBlock(let latex):
            Text(prettyLatex(latex))
                .font(.system(size: 18, design: .serif))
                .italic()
                .foregroundStyle(OrbitColors.primaryText(scheme))
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.vertical, 10)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(scheme == .dark ? Color.white.opacity(0.03) : Color.black.opacity(0.03))
                )

        case .divider:
            Rectangle()
                .fill(OrbitColors.border(scheme))
                .frame(height: 0.8)
                .padding(.vertical, 4)
        }
    }

    private func frameAlign(_ a: TextAlignment) -> Alignment {
        switch a {
        case .center: return .center
        case .trailing: return .trailing
        default: return .leading
        }
    }

    private func nsTextAlign(_ a: TextAlignment) -> NSTextAlignment {
        switch a {
        case .center: return .center
        case .trailing: return .right
        default: return .left
        }
    }

    private func inlineText(
        _ raw: String,
        size: CGFloat,
        weight: UIFont.Weight,
        forceMuted: Bool = false,
        lineSpacing: CGFloat = 0,
        alignment: NSTextAlignment = .natural,
        hugWidth: Bool = false
    ) -> some View {
        SelectableTextView(
            attributedText: buildInlineNSAttributedString(
                raw,
                size: size,
                weight: weight,
                forceMuted: forceMuted,
                lineSpacing: lineSpacing,
                alignment: alignment
            ),
            hugWidth: hugWidth,
            onQuote: onQuote
        )
    }

    private func buildInlineNSAttributedString(
        _ raw: String,
        size: CGFloat,
        weight: UIFont.Weight,
        forceMuted: Bool = false,
        lineSpacing: CGFloat = 0,
        alignment: NSTextAlignment = .natural
    ) -> NSAttributedString {
        let cacheKey = "\(scheme == .dark ? "d" : "l")|\(muted ? 1 : 0)|\(forceMuted ? 1 : 0)|\(size)|\(weight.rawValue)|\(lineSpacing)|\(alignment.rawValue)|\(raw)" as NSString
        if let cached = OrbitMarkdownCache.inline.object(forKey: cacheKey) {
            return cached
        }

        let converted = convertInlineMath(raw)
        let fgColor = UIColor((muted || forceMuted) ? OrbitColors.secondaryText(scheme) : OrbitColors.primaryText(scheme))
        let baseFont = UIFont.systemFont(ofSize: size, weight: weight)
        let codeFG: UIColor = scheme == .dark
            ? UIColor(red: 0.84, green: 0.90, blue: 1.0, alpha: 1.0)
            : UIColor(red: 0.11, green: 0.24, blue: 0.47, alpha: 1.0)
        let accentUI = UIColor(OrbitColors.accent)
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing
        paragraphStyle.alignment = alignment

        guard let attr = try? AttributedString(
            markdown: converted,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) else {
            let fallback = NSAttributedString(
                string: converted,
                attributes: [
                    .font: baseFont,
                    .foregroundColor: fgColor,
                    .paragraphStyle: paragraphStyle
                ]
            )
            OrbitMarkdownCache.inline.setObject(fallback, forKey: cacheKey)
            return fallback
        }

        let result = NSMutableAttributedString()
        let baseTraits = baseFont.fontDescriptor.symbolicTraits
        for run in attr.runs {
            let piece = String(attr[run.range].characters)
            var attrs: [NSAttributedString.Key: Any] = [
                .font: baseFont,
                .foregroundColor: fgColor,
                .paragraphStyle: paragraphStyle
            ]
            if let intent = run.inlinePresentationIntent {
                var traits = baseTraits
                if intent.contains(.stronglyEmphasized) {
                    traits.insert(.traitBold)
                }
                if intent.contains(.emphasized) {
                    traits.insert(.traitItalic)
                }
                if traits != baseTraits,
                   let descriptor = baseFont.fontDescriptor.withSymbolicTraits(traits) {
                    attrs[.font] = UIFont(descriptor: descriptor, size: size)
                }
                if intent.contains(.strikethrough) {
                    attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
                }
                if intent.contains(.code) {
                    attrs[.font] = UIFont.monospacedSystemFont(ofSize: max(12, size - 1.5), weight: .regular)
                    attrs[.backgroundColor] = accentUI.withAlphaComponent(0.15)
                    attrs[.foregroundColor] = codeFG
                }
            }
            if let link = run.link {
                attrs[.link] = link
                attrs[.foregroundColor] = accentUI
                attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue
            }
            result.append(NSAttributedString(string: piece, attributes: attrs))
        }
        OrbitMarkdownCache.inline.setObject(result, forKey: cacheKey)
        return result
    }

    // MARK: - Block Parser

    private func parseBlocks(_ input: String) -> [MDBlock] {
        let lines = input.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [MDBlock] = []
        var i = 0
        var para: [String] = []

        func flushPara() {
            let joined = para.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty { blocks.append(.paragraph(text: joined)) }
            para.removeAll()
        }

        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                flushPara()
                let lang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                var codeLines: [String] = []
                i += 1
                while i < lines.count && !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    codeLines.append(lines[i])
                    i += 1
                }
                blocks.append(.code(language: lang, code: codeLines.joined(separator: "\n")))
                i += 1
                continue
            }

            if trimmed == "$$" || (trimmed.hasPrefix("$$") && trimmed.hasSuffix("$$") && trimmed.count > 4) {
                flushPara()
                if trimmed != "$$" {
                    let inner = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                    blocks.append(.mathBlock(latex: inner))
                    i += 1
                } else {
                    var mathLines: [String] = []
                    i += 1
                    while i < lines.count && lines[i].trimmingCharacters(in: .whitespaces) != "$$" {
                        mathLines.append(lines[i])
                        i += 1
                    }
                    blocks.append(.mathBlock(latex: mathLines.joined(separator: " ")))
                    i += 1
                }
                continue
            }

            if trimmed.isEmpty {
                flushPara()
                i += 1
                continue
            }

            if isHorizontalRule(trimmed) {
                flushPara()
                blocks.append(.divider)
                i += 1
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushPara()
                blocks.append(.heading(level: heading.level, text: heading.text))
                i += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushPara()
                var qLines: [String] = []
                while i < lines.count && lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(">") {
                    var ql = lines[i].trimmingCharacters(in: .whitespaces)
                    ql.removeFirst()
                    qLines.append(ql.trimmingCharacters(in: .whitespaces))
                    i += 1
                }
                blocks.append(.blockquote(lines: qLines))
                continue
            }

            if trimmed.contains("|") && i + 1 < lines.count && isTableDivider(lines[i + 1]) {
                flushPara()
                let headers = splitTableRow(trimmed)
                let alignments = parseAlignments(lines[i + 1])
                var rows: [[String]] = []
                i += 2
                while i < lines.count && lines[i].contains("|") && !lines[i].trimmingCharacters(in: .whitespaces).isEmpty {
                    rows.append(splitTableRow(lines[i]))
                    i += 1
                }
                blocks.append(.table(headers: headers, alignments: alignments, rows: rows))
                continue
            }

            if let match = parseCheckbox(trimmed) {
                flushPara()
                blocks.append(.checkbox(checked: match.checked, text: match.text))
                i += 1
                continue
            }

            let leadingSpaces = line.prefix(while: { $0 == " " || $0 == "\t" }).count
            let indent = leadingSpaces / 2

            if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                flushPara()
                blocks.append(.bullet(indent: indent, text: String(trimmed.dropFirst(2))))
                i += 1
                continue
            }

            if let dot = trimmed.range(of: ". "),
               let _ = Int(trimmed[..<dot.lowerBound]),
               trimmed[..<dot.lowerBound].count <= 3 {
                flushPara()
                let num = String(trimmed[..<dot.lowerBound])
                let rest = String(trimmed[dot.upperBound...])
                blocks.append(.numbered(indent: indent, index: num, text: rest))
                i += 1
                continue
            }

            para.append(line)
            i += 1
        }
        flushPara()
        return blocks
    }

    private func isHorizontalRule(_ trimmed: String) -> Bool {
        let stripped = trimmed.filter { !$0.isWhitespace }
        guard stripped.count >= 3, let ch = stripped.first else { return false }
        guard ch == "-" || ch == "*" || ch == "_" else { return false }
        return stripped.allSatisfy { $0 == ch }
    }

    private func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        let hashes = trimmed.prefix(while: { $0 == "#" }).count
        guard hashes >= 1 && hashes <= 6 else { return nil }
        let idx = trimmed.index(trimmed.startIndex, offsetBy: hashes)
        guard idx < trimmed.endIndex, trimmed[idx] == " " else { return nil }
        let text = String(trimmed[trimmed.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        return (hashes, text)
    }

    private func isTableDivider(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.contains("-") && t.contains("|") && t.allSatisfy { "-|: ".contains($0) }
    }

    private func splitTableRow(_ line: String) -> [String] {
        var t = line.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("|") { t.removeFirst() }
        if t.hasSuffix("|") && !t.hasSuffix("\\|") { t.removeLast() }

        var cells: [String] = []
        var current = ""
        var i = t.startIndex
        var codeFenceCount = 0

        while i < t.endIndex {
            let ch = t[i]
            if ch == "`" {
                var j = i
                var count = 0
                while j < t.endIndex && t[j] == "`" {
                    count += 1
                    j = t.index(after: j)
                }
                if codeFenceCount == 0 {
                    codeFenceCount = count
                } else if count == codeFenceCount {
                    codeFenceCount = 0
                }
                current.append(contentsOf: t[i..<j])
                i = j
                continue
            }
            if codeFenceCount == 0 && ch == "\\" {
                let next = t.index(after: i)
                if next < t.endIndex && t[next] == "|" {
                    current.append("|")
                    i = t.index(after: next)
                    continue
                }
            }
            if codeFenceCount == 0 && ch == "|" {
                cells.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
                i = t.index(after: i)
                continue
            }
            current.append(ch)
            i = t.index(after: i)
        }
        cells.append(current.trimmingCharacters(in: .whitespaces))
        return cells
    }

    private func parseAlignments(_ line: String) -> [TextAlignment] {
        splitTableRow(line).map { cell in
            let l = cell.hasPrefix(":")
            let r = cell.hasSuffix(":")
            if l && r { return .center }
            if r { return .trailing }
            return .leading
        }
    }

    private func parseCheckbox(_ trimmed: String) -> (checked: Bool, text: String)? {
        if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ") {
            return (true, String(trimmed.dropFirst(6)))
        }
        if trimmed.hasPrefix("- [ ] ") {
            return (false, String(trimmed.dropFirst(6)))
        }
        return nil
    }

    // MARK: - Math Formatting

    private func looksLikeInlineMath(_ expr: String, afterClose: Character?) -> Bool {
        guard !expr.isEmpty else { return false }
        // Real inline LaTeX never starts/ends with whitespace or contains line breaks.
        if expr.first?.isWhitespace == true || expr.last?.isWhitespace == true { return false }
        if expr.contains("\n") { return false }
        // If closing `$` is immediately followed by a digit or letter, it's likely currency/concatenated prose (e.g. "$10-$20", "$A+$B").
        if let afterClose, afterClose.isNumber || afterClose.isLetter { return false }
        // Never treat trailing binary operators like "A+" as standalone inline math.
        if let last = expr.last, "+-*/".contains(last) { return false }
        // Require explicit math syntax OR a single short identifier (e.g. $x$, $n$), never currency prose.
        let mathChars = Set("\\^_{}=<>+*/±×·≈≠≤≥∑∏∫√")
        let hasMathSyntax = expr.contains(where: { mathChars.contains($0) })
        if hasMathSyntax {
            // Still guard against "$15/mo" style currency fragments.
            if expr.first?.isNumber == true && expr.contains("/") { return false }
            return true
        }
        // Reject currency ranges/amounts like "$100—$200" or "$50".
        if expr.first?.isNumber == true { return false }
        // Single short variable/symbol like "$x$" or "$N$".
        if expr.count <= 3 && expr.allSatisfy({ $0.isLetter }) { return true }
        return false
    }

    private func convertInlineMath(_ s: String) -> String {
        guard s.contains("$") else { return s }
        var out = ""
        var i = s.startIndex
        var codeFenceCount = 0
        while i < s.endIndex {
            let ch = s[i]
            if ch == "`" {
                var j = i
                var count = 0
                while j < s.endIndex && s[j] == "`" {
                    count += 1
                    j = s.index(after: j)
                }
                if codeFenceCount == 0 {
                    codeFenceCount = count
                } else if count == codeFenceCount {
                    codeFenceCount = 0
                }
                out.append(contentsOf: s[i..<j])
                i = j
                continue
            }
            // Respect escaped `\$` outside inline code spans.
            if codeFenceCount == 0 && ch == "\\" {
                let next = s.index(after: i)
                if next < s.endIndex && s[next] == "$" {
                    out.append("$")
                    i = s.index(after: next)
                    continue
                }
            }
            if codeFenceCount == 0 && ch == "$" {
                let next = s.index(after: i)
                if next < s.endIndex && !s[next].isWhitespace, let close = s[next...].firstIndex(of: "$") {
                    let expr = String(s[next..<close])
                    let afterIdx = s.index(after: close)
                    let afterClose: Character? = afterIdx < s.endIndex ? s[afterIdx] : nil
                    if looksLikeInlineMath(expr, afterClose: afterClose) {
                        out += prettyLatex(expr)
                        i = afterIdx
                        continue
                    }
                }
            }
            out.append(ch)
            i = s.index(after: i)
        }
        return out
    }

    private func prettyLatex(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let replacements: [(String, String)] = [
            ("\\sum_{i=1}^{n}", "∑ᵢ₌₁ⁿ"),
            ("\\sum", "∑"), ("\\prod", "∏"), ("\\int", "∫"),
            ("\\alpha", "α"), ("\\beta", "β"), ("\\gamma", "γ"), ("\\delta", "δ"),
            ("\\pi", "π"), ("\\theta", "θ"), ("\\lambda", "λ"), ("\\sigma", "σ"),
            ("\\infty", "∞"), ("\\cdot", "·"), ("\\times", "×"), ("\\pm", "±"),
            ("\\leq", "≤"), ("\\geq", "≥"), ("\\neq", "≠"), ("\\approx", "≈"),
            ("\\rightarrow", "→"), ("\\to", "→"), ("\\sqrt", "√"),
            ("^2", "²"), ("^3", "³"), ("^n", "ⁿ"), ("_i", "ᵢ"), ("_0", "₀"), ("_1", "₁")
        ]
        if let fracRange = s.range(of: "\\frac{") {
            let after = s[fracRange.upperBound...]
            if let numEnd = after.firstIndex(of: "}"),
               after[after.index(after: numEnd)...].hasPrefix("{") {
                let num = String(after[..<numEnd])
                let denStart = after.index(numEnd, offsetBy: 2)
                if let denEnd = after[denStart...].firstIndex(of: "}") {
                    let den = String(after[denStart..<denEnd])
                    let rebuilt = String(s[..<fracRange.lowerBound]) + "(\(num)) / (\(den))" + String(after[after.index(after: denEnd)...])
                    s = rebuilt
                }
            }
        }
        for (k, v) in replacements { s = s.replacingOccurrences(of: k, with: v) }
        s = s.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")
        return s
    }

    // MARK: - Lightweight Syntax Highlighting

    private func highlightCodeNS(_ code: String, language: String, scheme: ColorScheme) -> NSAttributedString {
        let cacheKey = "\(scheme == .dark ? "d" : "l")|\(language)|\(code)" as NSString
        if let cached = OrbitMarkdownCache.code.object(forKey: cacheKey) {
            return cached
        }

        let baseColor: UIColor = scheme == .dark
            ? UIColor(red: 0.886, green: 0.910, blue: 0.941, alpha: 1.0)
            : UIColor(red: 0.118, green: 0.161, blue: 0.231, alpha: 1.0)
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 3.5
        let attr = NSMutableAttributedString(
            string: code,
            attributes: [
                .font: UIFont.monospacedSystemFont(ofSize: 12.5, weight: .regular),
                .foregroundColor: baseColor,
                .paragraphStyle: style
            ]
        )

        let kwColor: UIColor = scheme == .dark
            ? UIColor(red: 0.78, green: 0.57, blue: 0.92, alpha: 1.0)
            : UIColor(red: 0.49, green: 0.23, blue: 0.93, alpha: 1.0)
        let strColor: UIColor = scheme == .dark
            ? UIColor(red: 0.76, green: 0.91, blue: 0.55, alpha: 1.0)
            : UIColor(red: 0.08, green: 0.50, blue: 0.24, alpha: 1.0)
        let typeColor: UIColor = scheme == .dark
            ? UIColor(red: 0.51, green: 0.67, blue: 1.0, alpha: 1.0)
            : UIColor(red: 0.15, green: 0.39, blue: 0.92, alpha: 1.0)
        let commentColor: UIColor = scheme == .dark
            ? UIColor(red: 0.45, green: 0.50, blue: 0.58, alpha: 1.0)
            : UIColor(red: 0.45, green: 0.50, blue: 0.56, alpha: 1.0)

        let ns = code as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        if let regex = OrbitMarkdownCache.keywordRegex {
            for match in regex.matches(in: code, range: fullRange) {
                attr.addAttribute(.foregroundColor, value: kwColor, range: match.range)
            }
        }
        if let regex = OrbitMarkdownCache.typeRegex {
            for match in regex.matches(in: code, range: fullRange) {
                attr.addAttribute(.foregroundColor, value: typeColor, range: match.range)
            }
        }
        // Match strings and comments in one combined pass so `//` or `#` inside strings are never recolored as comments.
        if let regex = OrbitMarkdownCache.stringOrCommentRegex {
            for match in regex.matches(in: code, range: fullRange) {
                let isString = match.range(at: 1).location != NSNotFound
                attr.addAttribute(.foregroundColor, value: isString ? strColor : commentColor, range: match.range)
            }
        }
        OrbitMarkdownCache.code.setObject(attr, forKey: cacheKey)
        return attr
    }
}
