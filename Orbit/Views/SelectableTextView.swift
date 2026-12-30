import SwiftUI
import UIKit

/// Non-editable UITextView subclass that supports true native iOS drag-handle
/// substring selection (Copy / Look Up / Translate / Share) and native link taps.
final class SelectableUITextView: UITextView {
    override var canBecomeFirstResponder: Bool { true }
}

/// SwiftUI wrapper around `SelectableUITextView` for native character- and
/// word-level text highlighting on iOS 17+.
struct SelectableTextView: UIViewRepresentable {
    let attributedText: NSAttributedString
    var hugWidth: Bool = false
    var tintColor: Color = OrbitColors.accent

    init(
        attributedText: NSAttributedString,
        hugWidth: Bool = false,
        tintColor: Color = OrbitColors.accent
    ) {
        self.attributedText = attributedText
        self.hugWidth = hugWidth
        self.tintColor = tintColor
    }

    init(
        text: String,
        font: UIFont,
        color: UIColor,
        lineSpacing: CGFloat = 0,
        alignment: NSTextAlignment = .natural,
        hugWidth: Bool = false,
        tintColor: Color = OrbitColors.accent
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
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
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
        tv.setContentHuggingPriority(.required, for: .vertical)
        tv.attributedText = attributedText
        context.coordinator.lastApplied = attributedText
        return tv
    }

    func updateUIView(_ uiView: SelectableUITextView, context: Context) {
        let targetTint = UIColor(tintColor)
        if uiView.tintColor != targetTint {
            uiView.tintColor = targetTint
            uiView.linkTextAttributes = [
                .foregroundColor: targetTint,
                .underlineStyle: NSUnderlineStyle.single.rawValue
            ]
        }
        if let last = context.coordinator.lastApplied, last.isEqual(to: attributedText) {
            return
        }
        if let existing = uiView.attributedText, existing.isEqual(to: attributedText) {
            context.coordinator.lastApplied = attributedText
            return
        }
        context.coordinator.lastApplied = attributedText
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
                    return CGSize(width: max(1, ceil(min(wrapped.width, fitW))), height: max(1, ceil(wrapped.height)))
                }
                return CGSize(width: fitW, height: max(1, ceil(unconstrained.height)))
            }
            return CGSize(width: naturalW, height: max(1, ceil(unconstrained.height)))
        }

        if let maxW {
            let size = uiView.sizeThatFits(
                CGSize(width: maxW, height: CGFloat.greatestFiniteMagnitude)
            )
            return CGSize(width: max(1, ceil(min(size.width, maxW))), height: max(1, ceil(size.height)))
        }

        let natural = uiView.sizeThatFits(
            CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        )
        return CGSize(width: max(1, ceil(natural.width)), height: max(1, ceil(natural.height)))
    }

    final class Coordinator {
        var lastApplied: NSAttributedString?
    }
}
