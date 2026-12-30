import SwiftUI
import UIKit

/// Tonal OLED-dark palette matching `orbit-code-m2-mockup.html` strictly:
/// pure `#000000` background, zero borders, zero glow, soft `#ededf0` primary buttons.
enum OrbitCodePalette {
    static func bg(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? .black : Color(red: 0.957, green: 0.957, blue: 0.965)
    }

    static func elev1(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.035, green: 0.035, blue: 0.043) : .white // #09090b
    }

    static func elev2(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.055, green: 0.055, blue: 0.071) : Color(red: 0.95, green: 0.95, blue: 0.96) // #0e0e12
    }

    static func elev3(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.078, green: 0.078, blue: 0.098) : Color(red: 0.92, green: 0.92, blue: 0.94) // #141419
    }

    static func surf1(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.04)
    }

    static func surf2(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.08) : Color.black.opacity(0.07)
    }

    static func surf3(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.12) : Color.black.opacity(0.11)
    }

    static func primary(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.929, green: 0.929, blue: 0.941) : Color(red: 0.035, green: 0.035, blue: 0.043) // #ededf0
    }

    static func primaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.035, green: 0.035, blue: 0.043) : .white // #09090b
    }

    static func text(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.929, green: 0.929, blue: 0.941) : Color(red: 0.067, green: 0.067, blue: 0.075)
    }

    static func text2(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.929, green: 0.929, blue: 0.941).opacity(0.68) : Color(red: 0.25, green: 0.25, blue: 0.28)
    }

    static func text3(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.929, green: 0.929, blue: 0.941).opacity(0.42) : Color(red: 0.45, green: 0.45, blue: 0.48)
    }

    static func text4(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.929, green: 0.929, blue: 0.941).opacity(0.28) : Color(red: 0.58, green: 0.58, blue: 0.62)
    }

    static let green = Color(red: 0.204, green: 0.827, blue: 0.600)       // #34d399
    static let greenSoft = Color(red: 0.204, green: 0.827, blue: 0.600).opacity(0.11)
    static let greenText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.455, green: 0.902, blue: 0.737, alpha: 1)    // #74e6bc
            : UIColor(red: 0.016, green: 0.471, blue: 0.341, alpha: 1)    // #047857
    })

    static let red = Color(red: 0.973, green: 0.443, blue: 0.443)         // #f87171
    static let redSoft = Color(red: 0.973, green: 0.443, blue: 0.443).opacity(0.11)
    static let redText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.988, green: 0.647, blue: 0.647, alpha: 1)    // #fca5a5
            : UIColor(red: 0.725, green: 0.110, blue: 0.110, alpha: 1)    // #b91c1c
    })

    static let amber = Color(red: 0.961, green: 0.725, blue: 0.259)       // #f5b942
    static let amberSoft = Color(red: 0.961, green: 0.725, blue: 0.259).opacity(0.12)
    static let amberText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.969, green: 0.804, blue: 0.463, alpha: 1)    // #f7cd76
            : UIColor(red: 0.573, green: 0.251, blue: 0.055, alpha: 1)    // #92400e
    })

    static let blueSoft = Color(red: 0.576, green: 0.773, blue: 0.992).opacity(0.12)
    static let blueText = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.616, green: 0.773, blue: 0.973, alpha: 1)    // #9dc5f8
            : UIColor(red: 0.114, green: 0.306, blue: 0.847, alpha: 1)    // #1d4ed8
    })

    static func cmdBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.020, green: 0.020, blue: 0.027)       // #050507
            : Color(red: 0.925, green: 0.925, blue: 0.941)       // #ececf0
    }

    static func sheetBg(_ scheme: ColorScheme) -> Color {
        scheme == .dark
            ? Color(red: 0.043, green: 0.043, blue: 0.055)       // #0b0b0e
            : Color(red: 0.961, green: 0.961, blue: 0.969)       // #f5f5f7
    }
}

/// Strictly flat status dot with ZERO glow or shadow.
struct CodeStatusDot: View {
    @Environment(\.colorScheme) private var scheme
    enum Style { case online, offline, amber }
    let style: Style
    var size: CGFloat = 7

    var body: some View {
        Circle()
            .fill(fillColor)
            .frame(width: size, height: size)
    }

    private var fillColor: Color {
        switch style {
        case .online: return OrbitCodePalette.green
        case .offline: return OrbitCodePalette.text4(scheme)
        case .amber: return OrbitCodePalette.amber
        }
    }
}

/// Top & bottom frosted fade scrims matching Orbit iOS v0.2.0 and the v0.3.0 mockup.
struct CodeEdgeScrims: View {
    @Environment(\.colorScheme) private var scheme
    var topHeight: CGFloat = 108
    var bottomHeight: CGFloat = 140

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .white, location: 0.0),
                                .init(color: .white, location: 0.56),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                LinearGradient(
                    stops: [
                        .init(color: OrbitCodePalette.bg(scheme).opacity(0.94), location: 0.0),
                        .init(color: OrbitCodePalette.bg(scheme).opacity(0.56), location: 0.65),
                        .init(color: OrbitCodePalette.bg(scheme).opacity(0.0), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: topHeight)

            Spacer()

            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white, location: 0.40),
                                .init(color: .white, location: 1.0)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                LinearGradient(
                    stops: [
                        .init(color: OrbitCodePalette.bg(scheme).opacity(0.0), location: 0.0),
                        .init(color: OrbitCodePalette.bg(scheme).opacity(0.68), location: 0.45),
                        .init(color: OrbitCodePalette.bg(scheme).opacity(0.96), location: 0.80),
                        .init(color: OrbitCodePalette.bg(scheme), location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .frame(height: bottomHeight)
        }
        .ignoresSafeArea(edges: .vertical)
        .allowsHitTesting(false)
    }
}

/// Borderless tonal circular bar button matching `ios-circle-btn`.
struct CodeCircleButton: View {
    @Environment(\.colorScheme) private var scheme
    let systemName: String
    var badge: Int = 0
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: systemName)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundStyle(OrbitCodePalette.text(scheme))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(OrbitCodePalette.surf2(scheme)))
                if badge > 0 {
                    Text("\(min(badge, 9))")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(OrbitCodePalette.primaryInk(scheme))
                        .frame(minWidth: 15, minHeight: 15)
                        .background(Circle().fill(OrbitCodePalette.primary(scheme)))
                        .offset(x: 3, y: -3)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct CodeChip: View {
    let text: String
    let fg: Color
    let bg: Color
    var mono: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold, design: mono ? .monospaced : .default))
            .foregroundStyle(fg)
            .padding(.horizontal, 7.5)
            .padding(.vertical, 3)
            .background(Capsule().fill(bg))
            .lineLimit(1)
    }
}
