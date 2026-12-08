import Foundation
import SwiftUI

// MARK: - AI Providers

enum AIProvider: String, CaseIterable, Codable, Identifiable, Sendable {
    case claude
    case chatgpt
    case gemini
    case antigravity
    case grok

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .chatgpt: return "ChatGPT"
        case .gemini: return "Gemini"
        case .antigravity: return "Antigravity"
        case .grok: return "Grok Build"
        }
    }

    var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .chatgpt: return "ChatGPT"
        case .gemini: return "Gemini"
        case .antigravity: return "Antigravity"
        case .grok: return "Grok"
        }
    }

    var loginURL: URL {
        switch self {
        case .claude: return URL(string: "https://claude.ai/settings/usage")!
        case .chatgpt: return URL(string: "https://chatgpt.com/")!
        case .gemini: return URL(string: "https://gemini.google.com/app")!
        case .antigravity: return URL(string: "https://antigravity.google/")!
        case .grok: return URL(string: "https://grok.com/")!
        }
    }

    var defaultPlans: [String] {
        switch self {
        case .claude: return ["Pro", "Max 5x", "Max 20x", "Team", "Enterprise", "Free"]
        case .chatgpt: return ["Plus", "Pro", "Team", "Business", "Free"]
        case .gemini: return ["AI Pro", "AI Ultra", "Workspace", "CLI / Code Assist", "Free"]
        case .antigravity: return ["Pro", "Ultra", "Individual", "Team", "Free"]
        case .grok: return ["SuperGrok", "Pro", "Premium+", "Free"]
        }
    }

    var defaultAuthMethod: AuthMethod {
        switch self {
        case .antigravity: return .localCLI
        default: return .webSession
        }
    }

    var defaultPeriodLabel: String {
        switch self {
        case .claude: return "Session"
        case .chatgpt: return "Session"
        case .gemini: return "Session"
        case .antigravity: return "Session"
        case .grok: return "Monthly"
        }
    }

    var brandTint: Color {
        switch self {
        case .claude: return Color(red: 0.89, green: 0.56, blue: 0.42)
        case .chatgpt: return Color(red: 0.45, green: 0.84, blue: 0.78)
        case .gemini: return Color(red: 0.50, green: 0.67, blue: 0.99)
        case .antigravity: return Color(red: 0.42, green: 0.68, blue: 1.0)
        case .grok: return Color(red: 0.85, green: 0.88, blue: 0.94)
        }
    }

    var iconBackground: Color {
        switch self {
        case .claude: return Color(red: 0.25, green: 0.17, blue: 0.14)
        case .chatgpt: return Color(red: 0.16, green: 0.19, blue: 0.21)
        case .gemini: return Color(red: 0.14, green: 0.17, blue: 0.28)
        case .antigravity: return Color(red: 0.12, green: 0.17, blue: 0.28)
        case .grok: return Color(red: 0.17, green: 0.18, blue: 0.22)
        }
    }
}

// MARK: - Auth & Browser Session Modes

enum BrowserSessionMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case shared = "Shared Session"
    case isolated = "Isolated (Multi-Account)"

    var id: String { rawValue }
}

enum AuthMethod: String, CaseIterable, Codable, Identifiable, Sendable {
    case webSession = "Browser Sign-In"
    case tokenOrCookie = "Cookie / Token"
    case localCLI = "Local CLI"
    case demo = "Demo"

    var id: String { rawValue }
}

enum DialDisplayMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case automatic = "Automatic"
    case session = "Session"
    case weekly = "Weekly"
    case monthly = "Monthly"

    var id: String { rawValue }
}

// MARK: - Per-Model / Per-Window Usage Bucket

struct UsageBucket: Codable, Identifiable, Equatable, Sendable {
    var id: String                  // e.g. "five_hour", "seven_day", "seven_day_sonnet"
    var title: String               // e.g. "5-hour session", "Weekly · all models", "Weekly · Sonnet"
    var usedPercent: Double         // 0...100
    var resetsAt: Date?
    var windowDurationSeconds: TimeInterval

    var normPercent: Double {
        guard let resetsAt, windowDurationSeconds > 0 else { return 0 }
        let remaining = max(0, resetsAt.timeIntervalSinceNow)
        let elapsed = max(0, windowDurationSeconds - remaining)
        return min(100, max(0, (elapsed / windowDurationSeconds) * 100.0))
    }

    var resetCountdownString: String {
        guard let resetsAt else { return "Updates with next reading" }
        let remaining = resetsAt.timeIntervalSinceNow
        if remaining <= 0 { return "Reset. Updates with next reading." }
        return "Resets in \(Self.formatDuration(remaining))"
    }

    /// Computes pace status: "On track" if at/under expected window pace,
    /// or "Full in Xd Yh" if current burn rate will hit 100% before reset.
    var paceStatus: (text: String, isWarning: Bool) {
        guard let resetsAt, windowDurationSeconds > 0 else {
            return ("On track", false)
        }
        let remaining = resetsAt.timeIntervalSinceNow
        guard remaining > 60 else { return ("On track", false) }
        if usedPercent >= 100 {
            return ("Limit reached", true)
        }
        let elapsed = max(60, windowDurationSeconds - remaining)
        let expectedPct = (elapsed / windowDurationSeconds) * 100.0
        guard usedPercent > max(5, expectedPct + 2.0) else {
            return ("On track", false)
        }
        let ratePerSec = usedPercent / elapsed
        guard ratePerSec > 0 else { return ("On track", false) }
        let timeToFull = (100.0 - usedPercent) / ratePerSec
        if timeToFull < remaining {
            return ("Full in \(Self.formatDuration(timeToFull))", true)
        }
        return ("On track", false)
    }

    static func formatDuration(_ seconds: TimeInterval) -> String {
        let totalMinutes = max(1, Int(seconds / 60))
        let days = totalMinutes / (60 * 24)
        let hours = (totalMinutes % (60 * 24)) / 60
        let minutes = totalMinutes % 60
        if days >= 1 {
            return hours > 0 ? "\(days)d \(hours)h" : "\(days)d"
        } else if hours >= 1 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        } else {
            return "\(minutes)m"
        }
    }
}

// MARK: - Usage Snapshot

struct UsageSnapshot: Codable, Equatable, Sendable {
    var sessionPercent: Double          // 0...100
    var sessionResetsAt: Date?
    var sessionWindowHours: Double      // e.g. 5 for Claude/ChatGPT, 24 for Gemini, 720 for Monthly
    var periodLabel: String             // "Session" or "Monthly"

    var weeklyPercent: Double?          // 0...100, optional if provider only has monthly
    var weeklyResetsAt: Date?
    var todayNormPercent: Double        // Expected usage % by now in the week/month (0...100)

    var buckets: [UsageBucket]?         // Detailed per-window & per-model limits (5h, Weekly all, Sonnet/Opus/Fable, etc.)
    var extraUsageSummary: String?      // e.g. "Extra usage off" or "Extra usage: $4.20 / $50"

    var lastUpdated: Date
    var statusMessage: String?

    /// True when this account actually has a separate short session window (e.g. 5-hour window).
    /// Verified Claude Max/Ultra accounts without a 5-hour limit only have weekly buckets.
    var hasSessionWindow: Bool {
        if let buckets, !buckets.isEmpty {
            return buckets.contains(where: {
                $0.id == "five_hour" || $0.id == "primary" || $0.windowDurationSeconds < 2 * 86400
            })
        }
        return sessionResetsAt != nil || weeklyPercent == nil
    }

    var primaryPercentForAutomatic: Double {
        if !hasSessionWindow, let weekly = weeklyPercent {
            return weekly
        }
        if let weekly = weeklyPercent {
            return max(sessionPercent, weekly)
        }
        return sessionPercent
    }

    func displayPercent(for mode: DialDisplayMode) -> Double {
        switch mode {
        case .automatic:
            return primaryPercentForAutomatic
        case .session:
            if !hasSessionWindow, let weekly = weeklyPercent {
                return weekly
            }
            return sessionPercent
        case .weekly:
            return weeklyPercent ?? sessionPercent
        case .monthly:
            return hasSessionWindow ? sessionPercent : (weeklyPercent ?? sessionPercent)
        }
    }

    func displayLabel(for mode: DialDisplayMode) -> String {
        switch mode {
        case .weekly:
            return "Weekly"
        case .monthly:
            return "Monthly"
        case .session:
            return hasSessionWindow ? periodLabel : "Weekly"
        case .automatic:
            if !hasSessionWindow, weeklyPercent != nil {
                return "Weekly"
            }
            if let weekly = weeklyPercent, weekly > sessionPercent {
                return "Weekly"
            }
            return periodLabel
        }
    }

    func activeResetsAt(for mode: DialDisplayMode) -> Date? {
        switch mode {
        case .weekly:
            return weeklyResetsAt ?? sessionResetsAt
        case .session:
            return hasSessionWindow ? sessionResetsAt : (weeklyResetsAt ?? sessionResetsAt)
        case .monthly:
            return sessionResetsAt ?? weeklyResetsAt
        case .automatic:
            if !hasSessionWindow {
                return weeklyResetsAt ?? sessionResetsAt
            }
            if let weekly = weeklyPercent, weekly > sessionPercent {
                return weeklyResetsAt ?? sessionResetsAt
            }
            return sessionResetsAt ?? weeklyResetsAt
        }
    }

    var normDelta: Double {
        let reference = weeklyPercent ?? sessionPercent
        return reference - todayNormPercent
    }

    var isHighUsage: Bool {
        let primary = primaryPercentForAutomatic
        return primary >= 75 || (weeklyPercent ?? 0) >= 80
    }

    var isCriticalUsage: Bool {
        let primary = primaryPercentForAutomatic
        return primary >= 90 || (weeklyPercent ?? 0) >= 92
    }

    var resetCountdownString: String {
        resetCountdownString(for: .automatic)
    }

    func resetCountdownString(for mode: DialDisplayMode) -> String {
        guard let resetsAt = activeResetsAt(for: mode) else {
            return "No reset scheduled"
        }
        let remaining = resetsAt.timeIntervalSinceNow
        if remaining <= 0 {
            return "Resetting now"
        }
        return "Resets in \(UsageBucket.formatDuration(remaining))"
    }

    func compactTimeLeftString(for mode: DialDisplayMode = .automatic) -> String {
        guard let resetsAt = activeResetsAt(for: mode) else { return "—" }
        let remaining = resetsAt.timeIntervalSinceNow
        if remaining <= 0 { return "0m" }
        return UsageBucket.formatDuration(remaining)
    }

    var compactTimeLeftString: String {
        compactTimeLeftString(for: .automatic)
    }
}

// MARK: - AI Account (Supports Multiple Accounts per Provider!)

struct AIAccount: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var provider: AIProvider
    var label: String               // e.g. "Work", "Personal", "Team", or ""
    var planName: String            // e.g. "Max 5x", "Plus", "AI Pro", "Pro"
    var authMethod: AuthMethod
    var browserSessionMode: BrowserSessionMode? // nil defaults to .isolated for backward compat with existing accounts
    var isDemo: Bool
    var showInPill: Bool
    var dialShows: DialDisplayMode
    var usage: UsageSnapshot
    var lastError: String?
    var backoffUntil: Date?
    var lastNotifiedThreshold: Int  // 0, 75, or 90
    var createdAt: Date

    var effectiveBrowserSessionMode: BrowserSessionMode {
        browserSessionMode ?? .isolated
    }

    var displayTitle: String {
        provider.displayName
    }

    var fullDisplayName: String {
        if label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return provider.displayName
        }
        return "\(provider.shortName) · \(label)"
    }

    var pillShortTag: String? {
        let trimmed = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return String(trimmed.prefix(2)).uppercased()
    }
}

// MARK: - History Entry

enum HistoryEventKind: String, Codable, Sendable {
    case snapshot
    case warning75
    case warning90
    case reset
}

struct HistoryEntry: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var accountId: UUID
    var provider: AIProvider
    var accountName: String
    var timestamp: Date
    var sessionPercent: Double
    var weeklyPercent: Double?
    var todayNormPercent: Double
    var kind: HistoryEventKind
    var note: String?
}

// MARK: - Appearance & General Settings

enum PillShowMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case always = "Always"
    case compact = "Compact"
    var id: String { rawValue }
}

enum PillContentMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case dial = "Dial"
    case timeLeft = "Time left"
    var id: String { rawValue }
}

enum PillSize: String, CaseIterable, Codable, Identifiable, Sendable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"
    var id: String { rawValue }

    var gaugeDiameter: CGFloat {
        switch self {
        case .small: return 17
        case .medium: return 20
        case .large: return 24
        }
    }

    var fontSize: CGFloat {
        switch self {
        case .small: return 11
        case .medium: return 12
        case .large: return 13.5
        }
    }

    func pillHeight(forMenuBarHeight menuBarHeight: CGFloat) -> CGFloat {
        let bar = max(24, menuBarHeight)
        switch self {
        case .small: return max(22, bar - 2)
        case .medium: return bar
        case .large: return bar + 5
        }
    }

    var pillHeight: CGFloat {
        pillHeight(forMenuBarHeight: 25)
    }
}

enum WeeklyRingStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case off = "Off"
    case inside = "Inside"
    case outside = "Outside"
    var id: String { rawValue }
}

enum ScreenEdge: String, CaseIterable, Codable, Identifiable, Sendable {
    case top = "Top"
    case bottom = "Bottom"
    case left = "Left"
    case right = "Right"
    var id: String { rawValue }

    var isHorizontal: Bool {
        self == .top || self == .bottom
    }
}

enum AppTheme: String, CaseIterable, Codable, Identifiable, Sendable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    var id: String { rawValue }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum CardBackgroundStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case black = "Black"
    case liquidGlass = "Liquid Glass"
    var id: String { rawValue }
}

enum AccentPalette: String, CaseIterable, Codable, Identifiable, Sendable {
    case cyan
    case mint
    case periwinkle
    case silver

    var id: String { rawValue }

    var color: Color {
        switch self {
        case .cyan: return Color(red: 0.42, green: 0.85, blue: 0.92)
        case .mint: return Color(red: 0.50, green: 0.90, blue: 0.66)
        case .periwinkle: return Color(red: 0.61, green: 0.66, blue: 0.98)
        case .silver: return Color(red: 0.88, green: 0.89, blue: 0.92)
        }
    }

    var nsColor: NSColor {
        switch self {
        case .cyan: return NSColor(red: 0.42, green: 0.85, blue: 0.92, alpha: 1)
        case .mint: return NSColor(red: 0.50, green: 0.90, blue: 0.66, alpha: 1)
        case .periwinkle: return NSColor(red: 0.61, green: 0.66, blue: 0.98, alpha: 1)
        case .silver: return NSColor(red: 0.88, green: 0.89, blue: 0.92, alpha: 1)
        }
    }
}

enum MenuBarMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case menuBar = "Menu bar"
    case hidden = "Hidden"
    var id: String { rawValue }
}

struct AppSettings: Codable, Equatable, Sendable {
    // Pill
    var pillShowMode: PillShowMode = .always
    var pillContentMode: PillContentMode = .dial
    var pillSize: PillSize = .medium
    var weeklyRingStyle: WeeklyRingStyle = .outside

    // Position
    var edge: ScreenEdge = .top
    var showMoveHandle: Bool = true
    var screenIdentifier: String = "Automatic"
    var edgeOffsetFraction: Double = 0.0 // -0.5 ... +0.5 relative to center of edge

    // Colours
    var theme: AppTheme = .dark
    var cardBackground: CardBackgroundStyle = .black
    var accent: AccentPalette = .cyan

    // General
    var launchAtLogin: Bool = false
    var menuBarMode: MenuBarMode = .menuBar
    var notificationsEnabled: Bool = true
    var autoRefreshEnabled: Bool = true
}

// MARK: - Helper Formatters

enum RelativeTimeFormatter {
    static func string(from date: Date, now: Date = Date()) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        if seconds < 45 {
            return "just now"
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return minutes == 1 ? "1 min ago" : "\(minutes) min ago"
        }
        let hours = minutes / 60
        if hours < 24 {
            return hours == 1 ? "1h ago" : "\(hours)h ago"
        }
        let days = hours / 24
        return days == 1 ? "1d ago" : "\(days)d ago"
    }
}
