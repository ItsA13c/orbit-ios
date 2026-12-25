import SwiftUI

struct OrbitMarkView: View {
    var color: Color = .primary
    var size: CGFloat = 44

    var body: some View {
        Canvas { ctx, sz in
            let s = min(sz.width, sz.height) / 1024.0
            ctx.translateBy(x: sz.width / 2, y: sz.height / 2)
            ctx.rotate(by: .degrees(-28))
            ctx.scaleBy(x: s, y: s)

            let rx: CGFloat = 328
            let ry: CGFloat = 200
            var path = Path()
            let steps = 120
            let startDeg = -16.0
            let endDeg = 300.0
            for i in 0...steps {
                let deg = startDeg + (endDeg - startDeg) * Double(i) / Double(steps)
                let rad = deg * .pi / 180.0
                let pt = CGPoint(x: rx * cos(rad), y: ry * sin(rad))
                if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
            }
            ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 64, lineCap: .round))

            let satRad = -38.0 * .pi / 180.0
            let satCenter = CGPoint(x: rx * cos(satRad), y: ry * sin(satRad))
            ctx.fill(Path(ellipseIn: CGRect(x: satCenter.x - 56, y: satCenter.y - 56, width: 112, height: 112)), with: .color(color))
            ctx.fill(Path(ellipseIn: CGRect(x: -90, y: -90, width: 180, height: 180)), with: .color(color))
        }
        .frame(width: size, height: size)
    }
}

struct OrbitTileView: View {
    @Environment(\.colorScheme) private var scheme
    var size: CGFloat = 72

    var body: some View {
        let bg = scheme == .dark ? Color(red: 0.949, green: 0.949, blue: 0.941) : Color(red: 0.067, green: 0.067, blue: 0.075)
        let fg = scheme == .dark ? Color(red: 0.067, green: 0.067, blue: 0.075) : Color(red: 0.961, green: 0.961, blue: 0.953)
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
            .fill(bg)
            .frame(width: size, height: size)
            .overlay(OrbitMarkView(color: fg, size: size * 0.68))
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                    .strokeBorder(Color.white.opacity(scheme == .dark ? 0.16 : 0.08), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.16), radius: 16, y: 8)
    }
}
