import SwiftUI
import AppKit

// MARK: - NSVisualEffectView Wrapper for Liquid Glass Background

struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.wantsLayer = true
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
    }
}

// MARK: - Usage Popover Card (Shown on Hover / Click of Notch Pill)

struct PopoverContentHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct UsagePopoverView: View {
    @ObservedObject var appState: AppState
    @State private var hoverAccountId: UUID? = nil
    @State private var usageContentHeight: CGFloat = 0
    @State private var historyContentHeight: CGFloat = 0

    private var accent: Color { appState.settings.accent.color }
    private var isLiquidGlass: Bool { appState.settings.cardBackground == .liquidGlass }

    var body: some View {
        VStack(spacing: 12) {
            headerBar

            if appState.popoverShowsHistory {
                inlineHistoryContent
            } else {
                usageCardsContent
            }
        }
        .padding(14)
        .frame(width: 436)
        .background(popoverBackground)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color.white.opacity(isLiquidGlass ? 0.24 : 0.12),
                            Color.white.opacity(isLiquidGlass ? 0.08 : 0.04)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1
                )
        )
        .shadow(color: .black.opacity(0.55), radius: 24, x: 0, y: 12)
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var popoverBackground: some View {
        if isLiquidGlass {
            ZStack {
                VisualEffectBackground(material: .hudWindow, blendingMode: .behindWindow)
                Color.black.opacity(0.32)
            }
        } else {
            Color(red: 0.035, green: 0.038, blue: 0.045)
        }
    }

    // MARK: - Header Bar (Screenshot 1)

    private var headerBar: some View {
        HStack(spacing: 8) {
            AppGaugeIconView(size: 24)

            Text("AI Usage")
                .font(.system(size: 14.5, weight: .bold))
                .foregroundStyle(.white)

            if appState.hasDemoAccounts {
                Text("Demo")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.72))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2.5)
                    .background(
                        Capsule()
                            .fill(Color.white.opacity(0.11))
                    )
            }

            Spacer(minLength: 4)

            Text("Updated \(RelativeTimeFormatter.string(from: appState.lastUpdated, now: appState.nowTick))")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(Color.white.opacity(0.48))
                .lineLimit(1)

            // Inline History Toggle Button
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    appState.popoverShowsHistory.toggle()
                }
            } label: {
                Image(systemName: appState.popoverShowsHistory ? "gauge.with.dots.needle.67percent" : "clock.arrow.circlepath")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(appState.popoverShowsHistory ? accent : Color.white.opacity(0.75))
                    .frame(width: 28, height: 28)
                    .background(
                        Circle()
                            .fill(appState.popoverShowsHistory ? accent.opacity(0.18) : Color.white.opacity(0.08))
                    )
            }
            .buttonStyle(.plain)
            .help(appState.popoverShowsHistory ? "Show live usage" : "Show usage history")

            // Refresh Button
            Button {
                Task { await appState.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .rotationEffect(.degrees(appState.isRefreshing ? 360 : 0))
                    .animation(
                        appState.isRefreshing
                            ? .linear(duration: 0.85).repeatForever(autoreverses: false)
                            : .default,
                        value: appState.isRefreshing
                    )
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Refresh all accounts")

            // Settings Gear Button
            Button {
                appState.isPopoverPinned = false
                appState.openSettings(tab: .accounts)
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color.white.opacity(0.08)))
            }
            .buttonStyle(.plain)
            .help("Open Settings")
        }
        .padding(.horizontal, 2)
    }

    // MARK: - Usage Cards List

    @ViewBuilder
    private var usageCardsContent: some View {
        if appState.accounts.isEmpty {
            VStack(spacing: 10) {
                AppGaugeIconView(size: 40)
                Text("No AI subscriptions connected")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.white)
                Text("Connect your Claude, ChatGPT, Gemini, or Grok accounts to monitor limits in real time.")
                    .font(.system(size: 12))
                    .foregroundStyle(Color.white.opacity(0.55))
                    .multilineTextAlignment(.center)
                HStack(spacing: 8) {
                    Button("+ Connect a service") {
                        appState.openSettings(tab: .accounts)
                    }
                    .buttonStyle(AccentPillButtonStyle(accent: accent))

                    Button("Load demo") {
                        appState.loadDemoData()
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                }
                .padding(.top, 4)
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(cardSurface)
        } else {
            let maxScrollHeight = max(320, appState.maxPopoverHeight - 68)
            let resolvedHeight = usageContentHeight > 0 ? min(usageContentHeight, maxScrollHeight) : min(CGFloat(appState.accounts.count) * 230, maxScrollHeight)
            let needsScroll = usageContentHeight > maxScrollHeight + 2

            ScrollView(.vertical, showsIndicators: needsScroll) {
                VStack(spacing: 9) {
                    ForEach(appState.accounts) { account in
                        AccountUsageCardView(
                            account: account,
                            accent: accent,
                            isLiquidGlass: isLiquidGlass,
                            isHovered: hoverAccountId == account.id,
                            onTapHistory: {
                                appState.openHistory(for: account.id)
                            },
                            onReconnect: {
                                appState.openSettings(tab: .accounts)
                            }
                        )
                        .onHover { hovering in
                            hoverAccountId = hovering ? account.id : (hoverAccountId == account.id ? nil : hoverAccountId)
                        }
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: PopoverContentHeightKey.self, value: geo.size.height)
                    }
                )
            }
            .onPreferenceChange(PopoverContentHeightKey.self) { measured in
                if measured > 0 && abs(usageContentHeight - measured) > 1 {
                    usageContentHeight = measured
                    appState.onPopoverContentResized?()
                }
            }
            .frame(height: resolvedHeight)
        }
    }

    // MARK: - Inline History View Inside Hover Popover

    private var inlineHistoryContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent Usage History (7 Days)")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.85))
                Spacer()
                Button {
                    appState.isPopoverPinned = false
                    appState.openHistory()
                } label: {
                    HStack(spacing: 4) {
                        Text("Full History")
                        Image(systemName: "arrow.up.right")
                    }
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }

            let cutoff = Date().addingTimeInterval(-7 * 86400)
            let maxHistHeight = max(300, appState.maxPopoverHeight - 96)
            let resolvedHistHeight = historyContentHeight > 0 ? min(historyContentHeight, maxHistHeight) : min(420, maxHistHeight)
            ScrollView(.vertical, showsIndicators: historyContentHeight > maxHistHeight + 2) {
                VStack(spacing: 8) {
                    ForEach(appState.accounts) { account in
                        let points = appState.history
                            .filter { $0.accountId == account.id && $0.timestamp >= cutoff }
                            .suffix(28)
                        InlineAccountSparklineCard(
                            account: account,
                            points: Array(points),
                            accent: accent,
                            isLiquidGlass: isLiquidGlass
                        )
                        .onTapGesture {
                            appState.isPopoverPinned = false
                            appState.openHistory(for: account.id)
                        }
                    }

                    // Recent notable events (resets / warnings)
                    let notable = appState.history
                        .filter { $0.kind != .snapshot }
                        .sorted(by: { $0.timestamp > $1.timestamp })
                        .prefix(4)

                    if !notable.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("RECENT EVENTS")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.white.opacity(0.45))
                                .padding(.top, 4)

                            ForEach(Array(notable)) { event in
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(eventColor(event.kind))
                                        .frame(width: 6, height: 6)
                                    Text(event.accountName)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text(event.note ?? event.kind.rawValue)
                                        .font(.system(size: 11))
                                        .foregroundStyle(Color.white.opacity(0.6))
                                        .lineLimit(1)
                                    Spacer()
                                    Text(RelativeTimeFormatter.string(from: event.timestamp, now: appState.nowTick))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(Color.white.opacity(0.42))
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.white.opacity(0.04))
                                )
                            }
                        }
                    }
                }
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(key: PopoverContentHeightKey.self, value: geo.size.height)
                    }
                )
            }
            .onPreferenceChange(PopoverContentHeightKey.self) { measured in
                if measured > 0 && abs(historyContentHeight - measured) > 1 {
                    historyContentHeight = measured
                    appState.onPopoverContentResized?()
                }
            }
            .frame(height: resolvedHistHeight)
        }
    }

    private func eventColor(_ kind: HistoryEventKind) -> Color {
        switch kind {
        case .reset: return Color(red: 0.45, green: 0.88, blue: 0.62)
        case .warning75: return UsageColorStyle.amber
        case .warning90: return UsageColorStyle.critical
        case .snapshot: return accent
        }
    }

    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: 15, style: .continuous)
            .fill(Color.white.opacity(isLiquidGlass ? 0.08 : 0.055))
    }
}

// MARK: - Individual Account Card (Combines Segmented Gauge + Per-Bucket Reset & Pace Rows)

struct AccountUsageCardView: View {
    let account: AIAccount
    let accent: Color
    let isLiquidGlass: Bool
    let isHovered: Bool
    let onTapHistory: () -> Void
    let onReconnect: () -> Void

    private var displayPercent: Double {
        account.usage.displayPercent(for: account.dialShows)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 13) {
                LargeSegmentedGauge(
                    percent: displayPercent,
                    accent: accent,
                    size: 62,
                    subtitle: account.usage.displayLabel(for: account.dialShows)
                )

                VStack(alignment: .leading, spacing: 5) {
                    // Top Row: Provider icon + Name + Plan badge + Label + High Usage Pill
                    HStack(spacing: 6) {
                        ProviderIconView(provider: account.provider, size: 20, showBadgeBackground: true)

                        Text(account.displayTitle)
                            .font(.system(size: 14.5, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        Text(account.planName)
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(Color.white.opacity(0.75))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.10)))

                        if !account.label.isEmpty {
                            Text(account.label)
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(accent)
                                .lineLimit(1)
                        } else if account.isDemo {
                            Text("Demo")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color.white.opacity(0.45))
                        }

                        Spacer(minLength: 4)

                        if account.usage.isCriticalUsage {
                            statusBadge(text: "Near limit", color: UsageColorStyle.critical)
                        } else if account.usage.isHighUsage {
                            statusBadge(text: "High usage", color: UsageColorStyle.amber)
                        }
                    }

                    // Period + Reset Countdown (automatically shows Weekly when no 5h session exists)
                    Text("\(account.usage.displayLabel(for: account.dialShows)) · \(account.usage.resetCountdownString(for: account.dialShows))")
                        .font(.system(size: 12, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.62))
                        .lineLimit(1)

                    // Weekly Segmented Bar (when available)
                    if let weekly = account.usage.weeklyPercent {
                        WeeklyNormBarView(
                            weeklyPercent: weekly,
                            todayNormPercent: account.usage.todayNormPercent,
                            accent: accent
                        )
                        .padding(.top, 1)
                    }

                    // Norm Status Row
                    NormStatusRow(
                        todayNormPercent: account.usage.todayNormPercent,
                        normDelta: account.usage.normDelta,
                        accent: accent
                    )
                }
            }

            // Detailed Per-Window / Per-Model Buckets with Exact Reset & "Full in" Pace
            if let buckets = account.usage.buckets, !buckets.isEmpty {
                Divider()
                    .background(Color.white.opacity(0.10))

                VStack(spacing: 6) {
                    ForEach(buckets) { bucket in
                        UsageBucketRowView(bucket: bucket, accent: accent)
                    }
                }
            }

            if let extra = account.usage.extraUsageSummary {
                Text(extra)
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Color.white.opacity(0.44))
            }

            // Optional status or error banner
            if let err = account.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(UsageColorStyle.amber)
                    Text(err)
                        .font(.system(size: 11))
                        .foregroundStyle(UsageColorStyle.amber.opacity(0.95))
                        .lineLimit(2)
                    Spacer()
                    Button("Fix") { onReconnect() }
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(accent.opacity(0.16)))
                        .buttonStyle(.plain)
                }
                .padding(.top, 2)
            } else if let statusMsg = account.usage.statusMessage {
                Text(statusMsg)
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.white.opacity(0.45))
                    .lineLimit(2)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.white.opacity(isHovered ? (isLiquidGlass ? 0.13 : 0.085) : (isLiquidGlass ? 0.08 : 0.055)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(Color.white.opacity(isHovered ? 0.14 : 0.05), lineWidth: 0.75)
        )
        .contentShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .onTapGesture {
            onTapHistory()
        }
    }

    private func statusBadge(text: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "circle.lefthalf.filled")
                .font(.system(size: 10))
            Text(text)
                .font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7.5)
        .padding(.vertical, 3)
        .background(
            Capsule()
                .fill(color.opacity(0.16))
        )
    }
}

// MARK: - Per-Model / Per-Window Bucket Row (Resets in X + On track / Full in X)

struct UsageBucketRowView: View {
    let bucket: UsageBucket
    let accent: Color

    var body: some View {
        let clamped = min(100, max(0, bucket.usedPercent))
        let norm = min(100, max(0, bucket.normPercent))
        let pace = bucket.paceStatus

        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(bucket.title)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.92))
                Spacer()
                Text("\(Int(round(clamped)))% used")
                    .font(.system(size: 11.5, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.70))
                    .monospacedDigit()
            }

            // Slim bar with vertical norm tick mark
            GeometryReader { geo in
                let w = geo.size.width
                let fillW = max(clamped > 0 ? 4 : 0, w * CGFloat(clamped / 100.0))
                let normX = min(w - 1, max(1, w * CGFloat(norm / 100.0)))

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.white.opacity(0.12))
                        .frame(height: 5)

                    Capsule()
                        .fill(pace.isWarning ? UsageColorStyle.orange : Color.white.opacity(0.84))
                        .frame(width: fillW, height: 5)

                    if norm > 0 && norm < 100 {
                        RoundedRectangle(cornerRadius: 0.75)
                            .fill(Color.white.opacity(0.85))
                            .frame(width: 1.5, height: 11)
                            .offset(x: normX - 0.75)
                    }
                }
                .frame(height: 11)
            }
            .frame(height: 11)

            if bucket.resetsAt != nil {
                HStack {
                    Text(bucket.resetCountdownString)
                        .font(.system(size: 11, weight: .regular))
                        .foregroundStyle(Color.white.opacity(0.50))
                    Spacer()
                    Text(pace.text)
                        .font(.system(size: 11, weight: pace.isWarning ? .semibold : .regular))
                        .foregroundStyle(pace.isWarning ? UsageColorStyle.critical : Color.white.opacity(0.50))
                }
            }
        }
    }
}

// MARK: - Inline Sparkline Card (Popover History Mode)

private struct InlineAccountSparklineCard: View {
    let account: AIAccount
    let points: [HistoryEntry]
    let accent: Color
    let isLiquidGlass: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                ProviderIconView(provider: account.provider, size: 18)
                Text(account.fullDisplayName)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.white)
                Text(account.planName)
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.45))
                Spacer()
                let peak = Int(round(points.map(\.sessionPercent).max() ?? account.usage.sessionPercent))
                let avg = points.isEmpty ? Int(round(account.usage.sessionPercent)) : Int(round(points.map(\.sessionPercent).reduce(0, +) / Double(points.count)))
                Text("Avg \(avg)% · Peak \(peak)%")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.white.opacity(0.65))
                    .monospacedDigit()
            }

            // Mini segmented sparkline bars
            HStack(alignment: .bottom, spacing: 3) {
                let displayPoints = points.isEmpty ? [account.usage.sessionPercent] : points.map(\.sessionPercent)
                ForEach(Array(displayPoints.enumerated()), id: \.offset) { _, val in
                    let h = max(3, CGFloat(min(100, max(0, val)) / 100.0) * 34.0)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(UsageColorStyle.primaryColor(for: val, accent: accent).opacity(0.88))
                        .frame(maxWidth: .infinity)
                        .frame(height: h)
                }
            }
            .frame(height: 36, alignment: .bottom)
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Color.white.opacity(isLiquidGlass ? 0.08 : 0.055))
        )
    }
}

// MARK: - Reusable Pill Button Styles

struct AccentPillButtonStyle: ButtonStyle {
    var accent: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(.black)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(accent.opacity(configuration.isPressed ? 0.78 : 1.0))
            )
    }
}

struct SubtlePillButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(Color.white.opacity(0.82))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                Capsule()
                    .fill(Color.white.opacity(configuration.isPressed ? 0.14 : 0.08))
            )
    }
}
