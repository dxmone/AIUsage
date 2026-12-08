import SwiftUI
import Charts
import AppKit
import UniformTypeIdentifiers

enum HistoryTimeRange: String, CaseIterable, Identifiable {
    case day = "24H"
    case week = "7D"
    case month = "30D"
    case all = "All"

    var id: String { rawValue }

    var interval: TimeInterval? {
        switch self {
        case .day: return 24 * 3600
        case .week: return 7 * 86400
        case .month: return 30 * 86400
        case .all: return nil
        }
    }
}

enum HistoryMetricMode: String, CaseIterable, Identifiable {
    case session = "Session %"
    case weekly = "Weekly %"
    var id: String { rawValue }
}

struct HistoryView: View {
    @ObservedObject var appState: AppState

    @State private var timeRange: HistoryTimeRange = .week
    @State private var metricMode: HistoryMetricMode = .session
    @State private var hoveredDate: Date? = nil

    private var accent: Color { appState.settings.accent.color }

    private var filteredEntries: [HistoryEntry] {
        let now = Date()
        let cutoff = timeRange.interval.map { now.addingTimeInterval(-$0) }
        return appState.history.filter { entry in
            if let cutoff, entry.timestamp < cutoff { return false }
            if let selectedId = appState.selectedHistoryAccountId, entry.accountId != selectedId {
                return false
            }
            return true
        }.sorted(by: { $0.timestamp < $1.timestamp })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("History")
                        .font(.system(size: 26, weight: .bold))
                    Text("Track usage trends, daily norms, warnings, and limit resets across your subscriptions.")
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
                Spacer()

                Menu {
                    Button("Export as CSV…") { exportCSV() }
                    Button("Export as JSON…") { exportJSON() }
                    Divider()
                    Button("Clear Filtered History", role: .destructive) {
                        appState.clearHistory(for: appState.selectedHistoryAccountId)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "square.and.arrow.up")
                        Text("Export")
                    }
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(accent.opacity(0.15)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            // Filter Bar: Account Chips + Time Range + Metric
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        accountFilterChip(title: "All Accounts", provider: nil, accountId: nil)
                        ForEach(appState.accounts) { account in
                            accountFilterChip(
                                title: account.fullDisplayName,
                                provider: account.provider,
                                accountId: account.id
                            )
                        }
                    }
                }

                HStack {
                    PillSegmentedControl(options: HistoryTimeRange.allCases, selection: $timeRange, accent: accent)
                    Spacer()
                    PillSegmentedControl(options: HistoryMetricMode.allCases, selection: $metricMode, accent: accent)
                }
            }

            // KPI Summary Cards
            summaryMetricsRow

            // Main Interactive Usage Trend Chart
            chartCard

            // Chronological Activity & Reset Log
            SettingsSectionHeader(title: "Recorded Snapshots & Events")
            eventsLogCard
        }
    }

    // MARK: - Account Filter Chip

    private func accountFilterChip(title: String, provider: AIProvider?, accountId: UUID?) -> some View {
        let isSelected = appState.selectedHistoryAccountId == accountId
        return Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                appState.selectedHistoryAccountId = accountId
            }
        } label: {
            HStack(spacing: 6) {
                if let provider {
                    ProviderIconView(provider: provider, size: 15, showBadgeBackground: false)
                }
                Text(title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
            }
            .foregroundStyle(isSelected ? accent : .secondary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isSelected ? accent.opacity(0.18) : Color.primary.opacity(0.06))
            )
            .overlay(
                Capsule()
                    .strokeBorder(isSelected ? accent.opacity(0.5) : Color.clear, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - KPI Summary Row

    private var summaryMetricsRow: some View {
        let values = filteredEntries.compactMap { metricValue(for: $0) }
        let avg = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
        let peak = values.max() ?? 0
        let resets = filteredEntries.filter { $0.kind == .reset }.count
        let alerts = filteredEntries.filter { $0.kind == .warning75 || $0.kind == .warning90 }.count

        return HStack(spacing: 12) {
            kpiBox(title: "AVERAGE", value: "\(Int(round(avg)))%", subtitle: metricMode.rawValue, tint: accent)
            kpiBox(title: "PEAK", value: "\(Int(round(peak)))%", subtitle: peak >= 90 ? "Near limit" : (peak >= 75 ? "High usage" : "Healthy"), tint: UsageColorStyle.primaryColor(for: peak, accent: accent))
            kpiBox(title: "RESETS", value: "\(resets)", subtitle: "Window cycles", tint: Color(red: 0.48, green: 0.88, blue: 0.65))
            kpiBox(title: "ALERTS", value: "\(alerts)", subtitle: "75%+ warnings", tint: UsageColorStyle.amber)
        }
    }

    private func kpiBox(title: String, value: String, subtitle: String, tint: Color) -> some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .foregroundStyle(tint)
                    .monospacedDigit()
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    // MARK: - Interactive Swift Chart

    private var chartCard: some View {
        SettingsCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("\(metricMode.rawValue) Over Time")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                    if let hovered = hoveredEntry {
                        HStack(spacing: 8) {
                            Text(hovered.accountName)
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("\(Int(round(metricValue(for: hovered) ?? hovered.sessionPercent)))%")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(accent)
                            Text(hovered.timestamp.formatted(date: .abbreviated, time: .shortened))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                    }
                }

                if filteredEntries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "chart.xyaxis.line")
                            .font(.system(size: 26))
                            .foregroundStyle(.secondary)
                        Text("No history recorded for this time range yet.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 210)
                } else {
                    Chart {
                        // 75% High Usage threshold guide line
                        RuleMark(y: .value("High usage", 75))
                            .foregroundStyle(UsageColorStyle.amber.opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        ForEach(filteredEntries) { entry in
                            if let val = metricValue(for: entry) {
                                LineMark(
                                    x: .value("Time", entry.timestamp),
                                    y: .value("Usage", val),
                                    series: .value("Account", entry.accountName)
                                )
                                .foregroundStyle(by: .value("Account", entry.accountName))
                                .interpolationMethod(.monotone)
                                .lineStyle(StrokeStyle(lineWidth: 2))

                                if appState.selectedHistoryAccountId != nil {
                                    AreaMark(
                                        x: .value("Time", entry.timestamp),
                                        y: .value("Usage", val)
                                    )
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [accent.opacity(0.28), accent.opacity(0.01)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .interpolationMethod(.monotone)
                                }
                            }
                        }

                        if let hovered = hoveredEntry {
                            RuleMark(x: .value("Selected", hovered.timestamp))
                                .foregroundStyle(Color.white.opacity(0.35))
                                .lineStyle(StrokeStyle(lineWidth: 1))
                        }
                    }
                    .chartYScale(domain: 0...100)
                    .chartYAxis {
                        AxisMarks(values: [0, 25, 50, 75, 100]) { val in
                            AxisGridLine().foregroundStyle(Color.primary.opacity(0.08))
                            AxisValueLabel {
                                if let intVal = val.as(Int.self) {
                                    Text("\(intVal)%")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .chartOverlay { proxy in
                        GeometryReader { geo in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let location):
                                        if let date: Date = proxy.value(atX: location.x) {
                                            hoveredDate = date
                                        }
                                    case .ended:
                                        hoveredDate = nil
                                    }
                                }
                        }
                    }
                    .frame(height: 220)
                }
            }
            .padding(18)
        }
    }

    private var hoveredEntry: HistoryEntry? {
        guard let hoveredDate, !filteredEntries.isEmpty else { return nil }
        return filteredEntries.min(by: {
            abs($0.timestamp.timeIntervalSince(hoveredDate)) < abs($1.timestamp.timeIntervalSince(hoveredDate))
        })
    }

    // MARK: - Activity Log Table

    private var eventsLogCard: some View {
        let recent = Array(filteredEntries.reversed().prefix(40))
        return SettingsCard {
            if recent.isEmpty {
                Text("Snapshots will appear here automatically as AI Usage refreshes your subscriptions.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(recent.enumerated()), id: \.element.id) { idx, entry in
                        if idx > 0 { SettingsDivider() }
                        HStack(spacing: 12) {
                            ProviderIconView(provider: entry.provider, size: 22)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(entry.accountName)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    if entry.kind != .snapshot {
                                        eventBadge(entry.kind)
                                    }
                                }
                                Text(entry.note ?? "Usage snapshot recorded")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            HStack(spacing: 14) {
                                VStack(alignment: .trailing, spacing: 1) {
                                    Text("Session \(Int(round(entry.sessionPercent)))%")
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .foregroundStyle(UsageColorStyle.primaryColor(for: entry.sessionPercent, accent: accent))
                                        .monospacedDigit()
                                    if let weekly = entry.weeklyPercent {
                                        Text("Weekly \(Int(round(weekly)))% (norm \(Int(round(entry.todayNormPercent)))%)")
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .monospacedDigit()
                                    }
                                }

                                Text(entry.timestamp.formatted(date: .abbreviated, time: .shortened))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 118, alignment: .trailing)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                    }
                }
            }
        }
    }

    private func eventBadge(_ kind: HistoryEventKind) -> some View {
        let (label, color): (String, Color) = {
            switch kind {
            case .reset: return ("Reset", Color(red: 0.48, green: 0.88, blue: 0.65))
            case .warning75: return ("75% Alert", UsageColorStyle.amber)
            case .warning90: return ("90% Alert", UsageColorStyle.critical)
            case .snapshot: return ("Snapshot", accent)
            }
        }()
        return Text(label)
            .font(.system(size: 10, weight: .bold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.16)))
    }

    private func metricValue(for entry: HistoryEntry) -> Double? {
        switch metricMode {
        case .session: return entry.sessionPercent
        case .weekly: return entry.weeklyPercent ?? entry.sessionPercent
        }
    }

    // MARK: - Export Helpers

    private func exportCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "ai-usage-history.csv"
        if panel.runModal() == .OK, let url = panel.url {
            let csv = appState.exportHistoryCSV(entries: filteredEntries)
            try? csv.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "ai-usage-history.json"
        if panel.runModal() == .OK, let url = panel.url,
           let data = appState.exportHistoryJSON(entries: filteredEntries) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
