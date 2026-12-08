import SwiftUI

/// Custom crisp vector icons for Claude, ChatGPT, Gemini, Grok, and the App Gauge icon.
struct ProviderIconView: View {
    let provider: AIProvider
    var size: CGFloat = 20
    var showBadgeBackground: Bool = true

    var body: some View {
        ZStack {
            if showBadgeBackground {
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(provider.iconBackground)
                    .overlay(
                        RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.08), lineWidth: 0.75)
                    )
            }
            glyph
                .frame(width: showBadgeBackground ? size * 0.64 : size,
                       height: showBadgeBackground ? size * 0.64 : size)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private var glyph: some View {
        switch provider {
        case .claude:
            ClaudeStarburstIcon()
                .foregroundStyle(Color(red: 0.90, green: 0.56, blue: 0.42))
        case .chatgpt:
            ChatGPTKnotIcon()
                .foregroundStyle(Color.white.opacity(0.92))
        case .gemini:
            GeminiSparkleIcon()
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color(red: 0.42, green: 0.72, blue: 1.0),
                            Color(red: 0.68, green: 0.55, blue: 1.0)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        case .antigravity:
            AntigravityOrbitIcon()
                .foregroundStyle(
                    LinearGradient(
                        colors: [
                            Color(red: 0.36, green: 0.74, blue: 1.0),
                            Color(red: 0.55, green: 0.58, blue: 1.0)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
        case .grok:
            GrokCubeIcon()
                .foregroundStyle(Color.white.opacity(0.92))
        }
    }
}

/// 12-ray starburst inspired by Claude
struct ClaudeStarburstIcon: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = min(size.width, size.height) / 2
            let rays = 12
            for i in 0..<rays {
                let angle = (Double(i) / Double(rays)) * 2 * .pi
                let innerR = radius * 0.14
                let outerR = (i % 2 == 0) ? radius * 0.95 : radius * 0.76
                var path = Path()
                path.move(to: CGPoint(
                    x: center.x + cos(angle) * innerR,
                    y: center.y + sin(angle) * innerR
                ))
                path.addLine(to: CGPoint(
                    x: center.x + cos(angle) * outerR,
                    y: center.y + sin(angle) * outerR
                ))
                context.stroke(
                    path,
                    with: .foreground,
                    style: StrokeStyle(lineWidth: max(1.0, radius * 0.17), lineCap: .round)
                )
            }
        }
    }
}

/// 6-petal interlocking hexagonal knot inspired by ChatGPT
struct ChatGPTKnotIcon: View {
    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let r = min(size.width, size.height) / 2
            let strokeWidth = max(1.0, r * 0.17)
            for i in 0..<6 {
                let angle = Double(i) * (.pi / 3.0) - .pi / 6.0
                let petalCenter = CGPoint(
                    x: center.x + cos(angle) * r * 0.34,
                    y: center.y + sin(angle) * r * 0.34
                )
                let rect = CGRect(
                    x: petalCenter.x - r * 0.44,
                    y: petalCenter.y - r * 0.44,
                    width: r * 0.88,
                    height: r * 0.88
                )
                let path = Path(ellipseIn: rect)
                context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: strokeWidth))
            }
        }
    }
}

/// 4-point concave diamond star inspired by Gemini
struct GeminiSparkleIcon: View {
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let cx = w / 2
            let cy = h / 2
            Path { path in
                path.move(to: CGPoint(x: cx, y: 0))
                path.addQuadCurve(to: CGPoint(x: w, y: cy), control: CGPoint(x: cx, y: cy))
                path.addQuadCurve(to: CGPoint(x: cx, y: h), control: CGPoint(x: cx, y: cy))
                path.addQuadCurve(to: CGPoint(x: 0, y: cy), control: CGPoint(x: cx, y: cy))
                path.addQuadCurve(to: CGPoint(x: cx, y: 0), control: CGPoint(x: cx, y: cy))
                path.closeSubpath()
            }
            .fill(.foreground)
        }
    }
}

/// Orbiting A-chevron / gravity ring icon inspired by Google Antigravity
struct AntigravityOrbitIcon: View {
    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let cx = w / 2
            let cy = h / 2
            let lw = max(1.2, min(w, h) * 0.13)

            // Upward chevron / floating peak
            var peak = Path()
            peak.move(to: CGPoint(x: cx - w * 0.28, y: cy + h * 0.28))
            peak.addLine(to: CGPoint(x: cx, y: cy - h * 0.34))
            peak.addLine(to: CGPoint(x: cx + w * 0.28, y: cy + h * 0.28))
            context.stroke(peak, with: .foreground, style: StrokeStyle(lineWidth: lw, lineCap: .round, lineJoin: .round))

            // Orbital ring around center
            let orbitRect = CGRect(x: cx - w * 0.44, y: cy - h * 0.12, width: w * 0.88, height: h * 0.34)
            let orbit = Path(ellipseIn: orbitRect)
            context.stroke(orbit, with: .foreground, style: StrokeStyle(lineWidth: max(1.0, lw * 0.85)))
        }
    }
}

/// Isometric cube badge inspired by Grok Build
struct GrokCubeIcon: View {
    var body: some View {
        Canvas { context, size in
            let cx = size.width / 2
            let cy = size.height / 2
            let r = min(size.width, size.height) * 0.46

            var hex = Path()
            for i in 0..<6 {
                let angle = Double(i) * .pi / 3.0 - .pi / 2.0
                let pt = CGPoint(x: cx + cos(angle) * r, y: cy + sin(angle) * r)
                if i == 0 { hex.move(to: pt) } else { hex.addLine(to: pt) }
            }
            hex.closeSubpath()

            context.stroke(hex, with: .foreground, style: StrokeStyle(lineWidth: max(1.1, r * 0.24), lineJoin: .round))

            // Inner Y lines
            var inner = Path()
            for i in [0, 2, 4] {
                let angle = Double(i) * .pi / 3.0 - .pi / 2.0
                inner.move(to: CGPoint(x: cx, y: cy))
                inner.addLine(to: CGPoint(x: cx + cos(angle) * r * 0.92, y: cy + sin(angle) * r * 0.92))
            }
            context.stroke(inner, with: .foreground, style: StrokeStyle(lineWidth: max(1.0, r * 0.2), lineCap: .round))
        }
    }
}

/// App brand icon: dark squircle with a multi-color segmented gauge inside (matches screenshots)
struct AppGaugeIconView: View {
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.14), Color(white: 0.06)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), lineWidth: max(0.75, size * 0.03))
                )

            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2 + canvasSize.height * 0.04)
                let outerR = min(canvasSize.width, canvasSize.height) * 0.38
                let innerR = outerR * 0.62
                let count = 16
                let startDeg = 140.0
                let sweepDeg = 260.0

                for i in 0..<count {
                    let frac = Double(i) / Double(count - 1)
                    let deg = startDeg + frac * sweepDeg
                    let rad = deg * .pi / 180.0

                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + cos(rad) * innerR, y: center.y + sin(rad) * innerR))
                    tick.addLine(to: CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR))

                    let color: Color
                    if frac < 0.45 {
                        color = Color(red: 0.36, green: 0.84, blue: 0.92)
                    } else if frac < 0.72 {
                        color = Color(red: 0.96, green: 0.68, blue: 0.22)
                    } else {
                        color = Color(white: 0.28)
                    }

                    context.stroke(
                        tick,
                        with: .color(color),
                        style: StrokeStyle(lineWidth: max(1.1, size * 0.055), lineCap: .round)
                    )
                }

                // Tiny needle dot
                let dotR = size * 0.07
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - dotR, y: center.y - dotR, width: dotR * 2, height: dotR * 2)),
                    with: .color(.white.opacity(0.85))
                )
            }
        }
        .frame(width: size, height: size)
    }
}
