import SwiftUI

struct NotchPillView: View {
    @ObservedObject var appState: AppState
    var isPreview: Bool = false

    private var settings: AppSettings { appState.settings }
    private var visibleAccounts: [AIAccount] { appState.pillAccounts }
    private var providerCounts: [AIProvider: Int] { appState.providerCountsInPill }

    private var isCompactCollapsed: Bool {
        !isPreview && settings.pillShowMode == .compact && !appState.isHoveringPill && !appState.isHoveringPopover && !appState.isPopoverPinned
    }

    private var targetHorizontalHeight: CGFloat {
        if isCompactCollapsed { return 12 }
        if isPreview { return settings.pillSize.pillHeight(forMenuBarHeight: 26) }
        return settings.pillSize.pillHeight(forMenuBarHeight: appState.menuBarHeight)
    }

    private var effectiveGaugeDiameter: CGFloat {
        if settings.edge.isHorizontal {
            return min(settings.pillSize.gaugeDiameter, max(16, targetHorizontalHeight - 4))
        }
        return settings.pillSize.gaugeDiameter
    }

    var body: some View {
        let hHeight = targetHorizontalHeight
        let shape = NotchPillShape(
            edge: settings.edge,
            earRadius: isCompactCollapsed ? 5 : min(8, hHeight * 0.32),
            cornerRadius: isCompactCollapsed ? 7 : min(10, hHeight * 0.40)
        )

        Group {
            if settings.edge.isHorizontal {
                horizontalContent
            } else {
                verticalContent
            }
        }
        .padding(.horizontal, settings.edge.isHorizontal ? (isCompactCollapsed ? 14 : 15) : 7)
        .padding(.vertical, settings.edge.isHorizontal ? (isCompactCollapsed ? 2 : 1) : 14)
        .frame(
            minWidth: settings.edge.isHorizontal ? nil : (isCompactCollapsed ? 14 : settings.pillSize.gaugeDiameter + 18),
            minHeight: settings.edge.isHorizontal ? hHeight : nil,
            maxHeight: settings.edge.isHorizontal ? hHeight : nil
        )
        .background(
            shape
                .fill(Color.black)
                .shadow(color: .black.opacity(0.38), radius: 5, x: 0, y: 1)
        )
        .overlay(
            shape
                .stroke(Color.white.opacity(0.08), lineWidth: 0.75)
        )
        .contentShape(shape)
        .animation(.spring(response: 0.28, dampingFraction: 0.82), value: isCompactCollapsed)
    }

    // MARK: - Horizontal Layout (Top / Bottom)

    @ViewBuilder
    private var horizontalContent: some View {
        if isCompactCollapsed {
            HStack(spacing: 6) {
                ForEach(visibleAccounts.prefix(5)) { account in
                    let pct = account.usage.displayPercent(for: account.dialShows)
                    Circle()
                        .fill(UsageColorStyle.primaryColor(for: pct, accent: settings.accent.color))
                        .frame(width: 6, height: 6)
                }
                if visibleAccounts.isEmpty {
                    Capsule()
                        .fill(Color.white.opacity(0.35))
                        .frame(width: 24, height: 4)
                }
            }
        } else {
            HStack(spacing: itemSpacing) {
                if settings.showMoveHandle && !isPreview {
                    moveHandleView(horizontal: true)
                }

                if visibleAccounts.isEmpty {
                    HStack(spacing: 6) {
                        AppGaugeIconView(size: settings.pillSize.gaugeDiameter * 0.85)
                        Text("AI Usage")
                            .font(.system(size: settings.pillSize.fontSize - 1, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.85))
                    }
                } else {
                    ForEach(visibleAccounts) { account in
                        pillItem(for: account)
                    }
                }
            }
        }
    }

    // MARK: - Vertical Layout (Left / Right)

    @ViewBuilder
    private var verticalContent: some View {
        if isCompactCollapsed {
            VStack(spacing: 6) {
                ForEach(visibleAccounts.prefix(5)) { account in
                    let pct = account.usage.displayPercent(for: account.dialShows)
                    Circle()
                        .fill(UsageColorStyle.primaryColor(for: pct, accent: settings.accent.color))
                        .frame(width: 6, height: 6)
                }
            }
        } else {
            VStack(spacing: 10) {
                if settings.showMoveHandle && !isPreview {
                    moveHandleView(horizontal: false)
                }

                if visibleAccounts.isEmpty {
                    AppGaugeIconView(size: settings.pillSize.gaugeDiameter)
                } else {
                    ForEach(visibleAccounts) { account in
                        VStack(spacing: 3) {
                            MiniPillGauge(
                                provider: account.provider,
                                percent: account.usage.displayPercent(for: account.dialShows),
                                weeklyPercent: secondaryRingPercent(for: account),
                                weeklyRingStyle: settings.weeklyRingStyle,
                                accent: settings.accent.color,
                                diameter: settings.pillSize.gaugeDiameter
                            )
                            Text(pillValueText(for: account))
                                .font(.system(size: settings.pillSize.fontSize - 2, weight: .bold, design: .rounded))
                                .foregroundStyle(valueColor(for: account))
                                .monospacedDigit()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Pill Account Item

    @ViewBuilder
    private func pillItem(for account: AIAccount) -> some View {
        let pct = account.usage.displayPercent(for: account.dialShows)
        let showSubLabel = (providerCounts[account.provider] ?? 0) > 1 && !account.label.isEmpty

        HStack(spacing: 4.5) {
            MiniPillGauge(
                provider: account.provider,
                percent: pct,
                weeklyPercent: secondaryRingPercent(for: account),
                weeklyRingStyle: settings.weeklyRingStyle,
                accent: settings.accent.color,
                diameter: effectiveGaugeDiameter
            )

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(pillValueText(for: account))
                    .font(.system(size: settings.pillSize.fontSize, weight: .bold, design: .rounded))
                    .foregroundStyle(valueColor(for: account))
                    .monospacedDigit()
                    .fixedSize()

                if showSubLabel {
                    Text(account.label)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.50))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
    }

    /// Only draw a secondary ring when the account genuinely has BOTH a session window and a weekly window.
    /// Single-window accounts (e.g. verified Claude Max/Ultra without 5h limit) draw one bold full-size ring.
    private func secondaryRingPercent(for account: AIAccount) -> Double? {
        guard account.usage.hasSessionWindow, let weekly = account.usage.weeklyPercent else {
            return nil
        }
        // If the primary dial is currently displaying Weekly, show the 5h session in the companion ring (and vice versa)
        let label = account.usage.displayLabel(for: account.dialShows)
        return label == "Weekly" ? account.usage.sessionPercent : weekly
    }

    private func pillValueText(for account: AIAccount) -> String {
        switch settings.pillContentMode {
        case .dial:
            let pct = Int(round(account.usage.displayPercent(for: account.dialShows)))
            return "\(pct)%"
        case .timeLeft:
            return account.usage.compactTimeLeftString(for: account.dialShows)
        }
    }

    private func valueColor(for account: AIAccount) -> Color {
        let pct = account.usage.displayPercent(for: account.dialShows)
        if pct >= 90 {
            return UsageColorStyle.critical
        } else if pct >= 75 {
            return UsageColorStyle.amber
        }
        return .white
    }

    private var itemSpacing: CGFloat {
        switch settings.pillSize {
        case .small: return 8
        case .medium: return 10
        case .large: return 13
        }
    }

    // MARK: - Move Handle (Drag along edge; Double-click to center)

    @ViewBuilder
    private func moveHandleView(horizontal: Bool) -> some View {
        Group {
            if horizontal {
                VStack(spacing: 2) {
                    ForEach(0..<3, id: \.self) { _ in
                        HStack(spacing: 2) {
                            Circle().fill(Color.white.opacity(0.32)).frame(width: 2, height: 2)
                            Circle().fill(Color.white.opacity(0.32)).frame(width: 2, height: 2)
                        }
                    }
                }
                .padding(.trailing, 1)
            } else {
                HStack(spacing: 2.5) {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(spacing: 2.5) {
                            Circle().fill(Color.white.opacity(0.32)).frame(width: 2.5, height: 2.5)
                            Circle().fill(Color.white.opacity(0.32)).frame(width: 2.5, height: 2.5)
                        }
                    }
                }
                .padding(.bottom, 2)
            }
        }
        .help("Drag to move pill along edge. Double-click to center.")
    }
}
