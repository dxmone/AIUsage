import SwiftUI

enum UsageColorStyle {
    static let amber = Color(red: 0.96, green: 0.67, blue: 0.20)
    static let orange = Color(red: 0.96, green: 0.49, blue: 0.22)
    static let critical = Color(red: 0.98, green: 0.36, blue: 0.28)

    static func primaryColor(for percent: Double, accent: Color) -> Color {
        if percent >= 90 {
            return critical
        } else if percent >= 75 {
            return amber
        }
        return accent
    }

    static func unfilledColor(for percent: Double) -> Color {
        if percent >= 90 {
            return Color(red: 0.34, green: 0.16, blue: 0.14)
        } else if percent >= 75 {
            return Color(red: 0.35, green: 0.24, blue: 0.14)
        }
        return Color(red: 0.19, green: 0.27, blue: 0.30)
    }
}

// MARK: - Large Segmented Radial Gauge (Popover Card)

struct LargeSegmentedGauge: View {
    let percent: Double
    var accent: Color
    var size: CGFloat = 68
    var tickCount: Int = 28
    var subtitle: String? = nil

    private var clampedPercent: Double {
        min(100, max(0, percent))
    }

    var body: some View {
        ZStack {
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let outerR = min(canvasSize.width, canvasSize.height) * 0.48
                let innerR = outerR * 0.72
                let startAngle = 135.0
                let totalSweep = 270.0
                let activeTicks = Int(round((clampedPercent / 100.0) * Double(tickCount)))

                let activeColor = UsageColorStyle.primaryColor(for: clampedPercent, accent: accent)
                let inactiveColor = UsageColorStyle.unfilledColor(for: clampedPercent)

                for i in 0..<tickCount {
                    let fraction = Double(i) / Double(tickCount - 1)
                    let deg = startAngle + fraction * totalSweep
                    let rad = deg * .pi / 180.0

                    var path = Path()
                    path.move(to: CGPoint(
                        x: center.x + cos(rad) * innerR,
                        y: center.y + sin(rad) * innerR
                    ))
                    path.addLine(to: CGPoint(
                        x: center.x + cos(rad) * outerR,
                        y: center.y + sin(rad) * outerR
                    ))

                    let isFilled = i < activeTicks
                    context.stroke(
                        path,
                        with: .color(isFilled ? activeColor : inactiveColor),
                        style: StrokeStyle(lineWidth: max(2.2, size * 0.038), lineCap: .round)
                    )
                }
            }

            VStack(spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(Int(round(clampedPercent)))")
                        .font(.system(size: size * 0.28, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    Text("%")
                        .font(.system(size: size * 0.14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle.uppercased())
                        .font(.system(size: max(7.5, size * 0.115), weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.45))
                        .padding(.top, 1)
                }
            }
            .offset(y: subtitle == nil ? 1 : 4)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Mini Pill Gauge (Top Notch Pill & Accounts Row — Matches Screenshot 2)

struct MiniPillGauge: View {
    let provider: AIProvider
    let percent: Double
    let weeklyPercent: Double?
    let weeklyRingStyle: WeeklyRingStyle
    let accent: Color
    var diameter: CGFloat = 27

    private var clampedPercent: Double {
        min(100, max(0, percent))
    }

    var body: some View {
        ZStack {
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                let maxR = min(canvasSize.width, canvasSize.height) * 0.49
                let startAngle = 132.0
                let totalSweep = 276.0
                let hasWeeklyRing = weeklyPercent != nil && weeklyRingStyle != .off

                let mainOuterR: CGFloat
                let mainInnerR: CGFloat
                let weeklyOuterR: CGFloat
                let weeklyInnerR: CGFloat

                switch (weeklyRingStyle, hasWeeklyRing) {
                case (.outside, true):
                    // Matches Screenshot 2: bold inner session ticks + crisp outer weekly ticks
                    weeklyOuterR = maxR * 0.99
                    weeklyInnerR = maxR * 0.84
                    mainOuterR = maxR * 0.74
                    mainInnerR = maxR * 0.50
                case (.inside, true):
                    mainOuterR = maxR * 0.99
                    mainInnerR = maxR * 0.74
                    weeklyOuterR = maxR * 0.64
                    weeklyInnerR = maxR * 0.48
                default:
                    mainOuterR = maxR * 0.98
                    mainInnerR = maxR * 0.62
                    weeklyOuterR = 0
                    weeklyInnerR = 0
                }

                // Primary segmented radial ticks (always clearly visible even at 0%)
                let tickCount = 18
                let activeTicks = Int(round((clampedPercent / 100.0) * Double(tickCount)))
                let activeColor = UsageColorStyle.primaryColor(for: clampedPercent, accent: accent)
                let inactiveColor: Color = clampedPercent >= 75
                    ? Color(red: 0.42, green: 0.29, blue: 0.16)
                    : Color(red: 0.24, green: 0.34, blue: 0.38)

                for i in 0..<tickCount {
                    let frac = Double(i) / Double(tickCount - 1)
                    let rad = (startAngle + frac * totalSweep) * .pi / 180.0
                    var path = Path()
                    path.move(to: CGPoint(x: center.x + cos(rad) * mainInnerR, y: center.y + sin(rad) * mainInnerR))
                    path.addLine(to: CGPoint(x: center.x + cos(rad) * mainOuterR, y: center.y + sin(rad) * mainOuterR))
                    context.stroke(
                        path,
                        with: .color(i < activeTicks ? activeColor : inactiveColor),
                        style: StrokeStyle(lineWidth: max(1.5, diameter * 0.068), lineCap: .round)
                    )
                }

                // Secondary weekly ring drawn as crisp radial tick dashes (matching Screenshot 2)
                if let weekly = weeklyPercent, hasWeeklyRing {
                    let wClamped = min(100, max(0, weekly))
                    let wCount = 24
                    let wActive = Int(round((wClamped / 100.0) * Double(wCount)))
                    let wActiveColor = wClamped >= 80 ? UsageColorStyle.orange : accent
                    let wInactiveColor = Color(red: 0.20, green: 0.26, blue: 0.30)

                    for i in 0..<wCount {
                        let frac = Double(i) / Double(wCount - 1)
                        let rad = (startAngle + frac * totalSweep) * .pi / 180.0
                        var wPath = Path()
                        wPath.move(to: CGPoint(x: center.x + cos(rad) * weeklyInnerR, y: center.y + sin(rad) * weeklyInnerR))
                        wPath.addLine(to: CGPoint(x: center.x + cos(rad) * weeklyOuterR, y: center.y + sin(rad) * weeklyOuterR))
                        context.stroke(
                            wPath,
                            with: .color(i < wActive ? wActiveColor : wInactiveColor),
                            style: StrokeStyle(lineWidth: max(1.2, diameter * 0.048), lineCap: .round)
                        )
                    }
                }
            }

            // Compact provider glyph cleanly centered inside the circular dial
            ProviderIconView(provider: provider, size: diameter * 0.33, showBadgeBackground: false)
        }
        .frame(width: diameter, height: diameter)
    }
}

// MARK: - Weekly Segmented Bar with Today's Norm Marker (Screenshot 1)

struct WeeklyNormBarView: View {
    let weeklyPercent: Double
    let todayNormPercent: Double
    let accent: Color
    var segments: Int = 24

    private var clampedWeekly: Double { min(100, max(0, weeklyPercent)) }
    private var clampedNorm: Double { min(100, max(0, todayNormPercent)) }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text("Weekly")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.58))
                .frame(width: 44, alignment: .leading)

            VStack(spacing: 3) {
                GeometryReader { geo in
                    let totalWidth = geo.size.width
                    let spacing: CGFloat = 2.5
                    let segWidth = max(2, (totalWidth - spacing * CGFloat(segments - 1)) / CGFloat(segments))
                    let filledCount = Int(round((clampedWeekly / 100.0) * Double(segments)))
                    let normIndex = Int(round((clampedNorm / 100.0) * Double(segments)))
                    let normX = min(totalWidth - 1, max(1, totalWidth * CGFloat(clampedNorm / 100.0)))

                    ZStack(alignment: .leading) {
                        HStack(spacing: spacing) {
                            ForEach(0..<segments, id: \.self) { idx in
                                let isFilled = idx < filledCount
                                let isOverNorm = idx >= normIndex
                                let fillColor: Color = {
                                    if !isFilled {
                                        return Color.white.opacity(0.12)
                                    }
                                    return isOverNorm ? UsageColorStyle.orange : accent
                                }()

                                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                                    .fill(fillColor)
                                    .frame(width: segWidth, height: 10)
                            }
                        }

                        // Crisp white vertical "Today's norm" indicator line
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.white)
                            .frame(width: 2, height: 15)
                            .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 0)
                            .offset(x: normX - 1)
                    }
                    .frame(height: 15)
                }
                .frame(height: 15)

                // Subtle 7-day tick marks beneath the segmented bar
                HStack {
                    ForEach(0..<7, id: \.self) { idx in
                        if idx > 0 { Spacer() }
                        Rectangle()
                            .fill(Color.white.opacity(0.24))
                            .frame(width: 1, height: 3.5)
                    }
                }
                .padding(.horizontal, 10)
            }

            Text("\(Int(round(clampedWeekly)))%")
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
                .frame(width: 34, alignment: .trailing)
        }
    }
}

// MARK: - Norm Status Summary Row

struct NormStatusRow: View {
    let todayNormPercent: Double
    let normDelta: Double
    let accent: Color

    private var isOverNorm: Bool { normDelta > 0.5 }
    private var absDeltaInt: Int { Int(round(abs(normDelta))) }

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(isOverNorm ? UsageColorStyle.orange : accent)
                .frame(width: 6.5, height: 6.5)

            HStack(spacing: 4) {
                Text("Today's norm: \(Int(round(todayNormPercent)))% ·")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.55))

                if isOverNorm {
                    Text("+\(absDeltaInt)% over the norm")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(UsageColorStyle.orange)
                } else if absDeltaInt == 0 {
                    Text("Right on the norm")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.9))
                } else {
                    Text("−\(absDeltaInt)% to spare")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.white.opacity(0.92))
                }
            }
            .lineLimit(1)
        }
    }
}
