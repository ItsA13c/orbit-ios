import SwiftUI

enum OrbitColors {
    static func bg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : Color(red: 0.957, green: 0.957, blue: 0.965)
    }
    static func surface(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.094, green: 0.094, blue: 0.106) : .white
    }
    static func surfaceElevated(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.125, green: 0.125, blue: 0.137) : Color(red: 0.93, green: 0.93, blue: 0.945)
    }
    static func codeBG(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.063, green: 0.082, blue: 0.125) : Color(red: 0.953, green: 0.961, blue: 0.976)
    }
    static func codeBorder(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.145, green: 0.176, blue: 0.239) : Color(red: 0.847, green: 0.871, blue: 0.914)
    }
    static func border(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.11) : Color.black.opacity(0.10)
    }
    static func glassHighlight(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.22) : Color.white.opacity(0.85)
    }
    static func primaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.961, green: 0.961, blue: 0.969) : Color(red: 0.067, green: 0.067, blue: 0.075)
    }
    static func secondaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.631, green: 0.631, blue: 0.667) : Color(red: 0.353, green: 0.353, blue: 0.376)
    }
    static func tertiaryText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.431, green: 0.431, blue: 0.451) : Color(red: 0.541, green: 0.541, blue: 0.573)
    }
    static let accent = Color(red: 0.310, green: 0.557, blue: 0.969) // #4F8EF7
    static let green = Color(red: 0.188, green: 0.820, blue: 0.345)
    static let red = Color(red: 1.0, green: 0.271, blue: 0.227)
}

struct OrbitGlassModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 24
    var isCircle: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        let strokeGrad = LinearGradient(
            colors: [
                OrbitColors.glassHighlight(scheme),
                OrbitColors.border(scheme),
                scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.04)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        let tint = scheme == .dark ? Color.black.opacity(0.26) : Color.white.opacity(0.32)
        if isCircle {
            content
                .background(.ultraThinMaterial, in: Circle())
                .background(tint, in: Circle())
                .overlay(Circle().strokeBorder(strokeGrad, lineWidth: 0.9))
                .shadow(color: .black.opacity(scheme == .dark ? 0.42 : 0.10), radius: 14, x: 0, y: 6)
        } else {
            let rr = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            content
                .background(.ultraThinMaterial, in: rr)
                .background(tint, in: rr)
                .overlay(rr.strokeBorder(strokeGrad, lineWidth: 0.9))
                .shadow(color: .black.opacity(scheme == .dark ? 0.42 : 0.10), radius: 14, x: 0, y: 6)
        }
    }
}

struct OrbitCardModifier: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var cornerRadius: CGFloat = 16

    @ViewBuilder
    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.92))
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(OrbitColors.border(scheme), lineWidth: 0.8)
            )
    }
}

extension View {
    func orbitGlass(cornerRadius: CGFloat = 24) -> some View {
        modifier(OrbitGlassModifier(cornerRadius: cornerRadius, isCircle: false))
    }
    func orbitGlassCircle() -> some View {
        modifier(OrbitGlassModifier(isCircle: true))
    }
    func orbitCard(cornerRadius: CGFloat = 16) -> some View {
        modifier(OrbitCardModifier(cornerRadius: cornerRadius))
    }
}
