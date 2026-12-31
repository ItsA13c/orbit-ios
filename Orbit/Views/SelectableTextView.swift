import SwiftUI
import UIKit

/// Non-editable UITextView subclass that supports true native iOS drag-handle
/// substring selection (Copy / Look Up / Translate / Share) and native link taps.
final class SelectableUITextView: UITextView {
    private static var activeSelections = Set<ObjectIdentifier>()
    static var hasAnySelection: Bool { !activeSelections.isEmpty }

    override var canBecomeFirstResponder: Bool { true }

    func updateSelectionTracking() {
        let key = ObjectIdentifier(self)
        if selectedRange.length > 0 {
            Self.activeSelections.insert(key)
        } else {
            Self.activeSelections.remove(key)
        }
    }

    deinit {
        Self.activeSelections.remove(ObjectIdentifier(self))
    }
}

/// SwiftUI wrapper around `SelectableUITextView` for native character- and
/// word-level text highlighting on iOS 17+.
struct SelectableTextView: UIViewRepresentable {
    let attributedText: NSAttributedString
    var hugWidth: Bool = false
    var tintColor: Color = OrbitColors.accent
    var onQuote: ((String) -> Void)? = nil

    init(
        attributedText: NSAttributedString,
        hugWidth: Bool = false,
        tintColor: Color = OrbitColors.accent,
        onQuote: ((String) -> Void)? = nil
    ) {
        self.attributedText = attributedText
        self.hugWidth = hugWidth
        self.tintColor = tintColor
        self.onQuote = onQuote
    }

    init(
        text: String,
        font: UIFont,
        color: UIColor,
        lineSpacing: CGFloat = 0,
        alignment: NSTextAlignment = .natural,
        hugWidth: Bool = false,
        tintColor: Color = OrbitColors.accent,
        onQuote: ((String) -> Void)? = nil
    ) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = lineSpacing
        style.alignment = alignment
        self.attributedText = NSAttributedString(
            string: text,
            attributes: [
                .font: font,
                .foregroundColor: color,
                .paragraphStyle: style
            ]
        )
        self.hugWidth = hugWidth
        self.tintColor = tintColor
        self.onQuote = onQuote
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onQuote: onQuote)
    }

    func makeUIView(context: Context) -> SelectableUITextView {
        let tv = SelectableUITextView()
        tv.isEditable = false
        tv.isSelectable = true
        tv.isScrollEnabled = false
        tv.showsHorizontalScrollIndicator = false
        tv.showsVerticalScrollIndicator = false
        tv.backgroundColor = .clear
        tv.clipsToBounds = false
        tv.textContainerInset = .zero
        tv.textContainer.lineFragmentPadding = 0
        tv.textContainer.lineBreakMode = .byWordWrapping
        tv.dataDetectorTypes = []
        tv.adjustsFontForContentSizeCategory = false
        let accentUI = UIColor(tintColor)
        tv.tintColor = accentUI
        tv.linkTextAttributes = [
            .foregroundColor: accentUI,
            .underlineStyle: NSUnderlineStyle.single.rawValue
        ]
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(hugWidth ? .required : .defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.required, for: .vertical)
        tv.delegate = context.coordinator
        tv.attributedText = attributedText
        context.coordinator.lastApplied = attributedText
        return tv
    }

    func updateUIView(_ uiView: SelectableUITextView, context: Context) {
        context.coordinator.onQuote = onQuote
        let targetTint = UIColor(tintColor)
        if uiView.tintColor != targetTint {
            uiView.tintColor = targetTint
            uiView.linkTextAttributes = [
                .foregroundColor: targetTint,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
        }
        if let last = context.coordinator.lastApplied, last === attributedText {
            return
        }
        if let last = context.coordinator.lastApplied, last.isEqual(to: attributedText) {
            return
        }
        if let existing = uiView.attributedText, existing.isEqual(to: attributedText) {
            context.coordinator.lastApplied = attributedText
            return
        }
        context.coordinator.lastApplied = attributedText
        context.coordinator.cachedSize = nil
        uiView.attributedText = attributedText
        uiView.invalidateIntrinsicContentSize()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SelectableUITextView, context: Context) -> CGSize? {
        let maxW: CGFloat? = {
            if let w = proposal.width, w > 0, w.isFinite {
                return w
            }
            return nil
        }()

        let textId = context.coordinator.lastApplied.map(ObjectIdentifier.init)
        let widthKey: CGFloat = maxW.map { ($0 * 2).rounded() / 2 } ?? -1
        if let textId,
           let cached = context.coordinator.cachedSize,
           cached.textId == textId,
           cached.widthKey == widthKey,
           cached.hugWidth == hugWidth {
            return cached.size
        }

        let result: CGSize
        if hugWidth {
            let unconstrained = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            let naturalW = max(1, ceil(unconstrained.width))
            if let maxW {
                let fitW = min(naturalW, maxW)
                if fitW < naturalW {
                    let wrapped = uiView.sizeThatFits(
                        CGSize(width: fitW, height: CGFloat.greatestFiniteMagnitude)
                    )
                    result = CGSize(width: max(1, ceil(min(wrapped.width, fitW))), height: max(1, ceil(wrapped.height)))
                } else {
                    result = CGSize(width: fitW, height: max(1, ceil(unconstrained.height)))
                }
            } else {
                result = CGSize(width: naturalW, height: max(1, ceil(unconstrained.height)))
            }
        } else if let maxW {
            let size = uiView.sizeThatFits(
                CGSize(width: maxW, height: CGFloat.greatestFiniteMagnitude)
            )
            result = CGSize(width: maxW, height: max(1, ceil(size.height)))
        } else {
            let natural = uiView.sizeThatFits(
                CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
            )
            result = CGSize(width: max(1, ceil(natural.width)), height: max(1, ceil(natural.height)))
        }

        if let textId {
            context.coordinator.cachedSize = CachedSize(
                textId: textId,
                widthKey: widthKey,
                hugWidth: hugWidth,
                size: result
            )
        }
        return result
    }

    struct CachedSize {
        let textId: ObjectIdentifier
        let widthKey: CGFloat
        let hugWidth: Bool
        let size: CGSize
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var lastApplied: NSAttributedString?
        var cachedSize: CachedSize?
        var onQuote: ((String) -> Void)?

        init(onQuote: ((String) -> Void)?) {
            self.onQuote = onQuote
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            if let stv = textView as? SelectableUITextView {
                stv.updateSelectionTracking()
            }
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextIn range: NSRange,
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard let onQuote, range.length > 0 else {
                return UIMenu(children: suggestedActions)
            }
            let nsText = (textView.text ?? "") as NSString
            guard range.location >= 0, range.location + range.length <= nsText.length else {
                return UIMenu(children: suggestedActions)
            }
            let snippet = nsText.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !snippet.isEmpty else {
                return UIMenu(children: suggestedActions)
            }
            let quoteAction = UIAction(
                title: "Quote",
                image: UIImage(systemName: "text.quote")
            ) { _ in
                onQuote(snippet)
                textView.selectedRange = NSRange(location: 0, length: 0)
            }
            return UIMenu(children: [quoteAction] + suggestedActions)
        }
    }
}
