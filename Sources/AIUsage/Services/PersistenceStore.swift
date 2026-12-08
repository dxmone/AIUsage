import Foundation
import Security

final class PersistenceStore: @unchecked Sendable {
    static let shared = PersistenceStore()

    let baseDirectory: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder
    private let keychainService = "com.aiusage.app.credentials"

    init(baseDirectory: URL? = nil) {
        if let dir = baseDirectory {
            self.baseDirectory = dir
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            self.baseDirectory = appSupport.appendingPathComponent("AIUsage", isDirectory: true)
        }

        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        self.encoder = enc

        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        self.decoder = dec

        try? FileManager.default.createDirectory(at: self.baseDirectory, withIntermediateDirectories: true)
    }

    private var accountsURL: URL { baseDirectory.appendingPathComponent("accounts.json") }
    private var historyURL: URL { baseDirectory.appendingPathComponent("history.json") }
    private var settingsURL: URL { baseDirectory.appendingPathComponent("settings.json") }

    // MARK: - Accounts

    func loadAccounts() -> [AIAccount]? {
        guard FileManager.default.fileExists(atPath: accountsURL.path),
              let data = try? Data(contentsOf: accountsURL),
              let accounts = try? decoder.decode([AIAccount].self, from: data) else {
            return nil
        }
        return accounts
    }

    func saveAccounts(_ accounts: [AIAccount]) {
        guard let data = try? encoder.encode(accounts) else { return }
        try? data.write(to: accountsURL, options: .atomic)
    }

    // MARK: - History

    func loadHistory() -> [HistoryEntry]? {
        guard FileManager.default.fileExists(atPath: historyURL.path),
              let data = try? Data(contentsOf: historyURL),
              let history = try? decoder.decode([HistoryEntry].self, from: data) else {
            return nil
        }
        return history
    }

    func saveHistory(_ history: [HistoryEntry]) {
        // Keep up to 10,000 most recent entries to avoid unbounded growth
        let trimmed = history.count > 10_000 ? Array(history.suffix(10_000)) : history
        guard let data = try? encoder.encode(trimmed) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    // MARK: - Settings

    func loadSettings() -> AppSettings {
        guard FileManager.default.fileExists(atPath: settingsURL.path),
              let data = try? Data(contentsOf: settingsURL),
              let settings = try? decoder.decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    func saveSettings(_ settings: AppSettings) {
        guard let data = try? encoder.encode(settings) else { return }
        try? data.write(to: settingsURL, options: .atomic)
    }

    // MARK: - Keychain Credentials (Per Account)

    struct StoredCredential: Codable, Sendable {
        var tokenOrCookie: String
        var organizationId: String?
        var extraHeader: String?
    }

    func saveCredential(_ credential: StoredCredential, for accountId: UUID) {
        guard let data = try? encoder.encode(credential) else { return }
        let accountKey = accountId.uuidString

        let deleteQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: accountKey
        ]
        SecItemDelete(deleteQuery as CFDictionary)

        let addQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: accountKey,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock
        ]
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    func loadCredential(for accountId: UUID) -> StoredCredential? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: accountId.uuidString,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? decoder.decode(StoredCredential.self, from: data)
    }

    func deleteCredential(for accountId: UUID) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: accountId.uuidString
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - Export History

    func exportHistoryCSV(_ entries: [HistoryEntry]) -> String {
        var lines = ["Timestamp,Provider,Account,SessionPercent,WeeklyPercent,TodayNormPercent,Event,Note"]
        let iso = ISO8601DateFormatter()
        for entry in entries.sorted(by: { $0.timestamp > $1.timestamp }) {
            let weeklyStr = entry.weeklyPercent.map { String(format: "%.1f", $0) } ?? ""
            let safeNote = (entry.note ?? "").replacingOccurrences(of: "\"", with: "\"\"")
            let safeName = entry.accountName.replacingOccurrences(of: "\"", with: "\"\"")
            lines.append("\(iso.string(from: entry.timestamp)),\(entry.provider.displayName),\"\(safeName)\",\(String(format: "%.1f", entry.sessionPercent)),\(weeklyStr),\(String(format: "%.1f", entry.todayNormPercent)),\(entry.kind.rawValue),\"\(safeNote)\"")
        }
        return lines.joined(separator: "\n")
    }

    func exportHistoryJSON(_ entries: [HistoryEntry]) -> Data? {
        try? encoder.encode(entries.sorted(by: { $0.timestamp > $1.timestamp }))
    }

    // MARK: - Demo Seed Data

    static func makeDemoAccounts(now: Date = Date()) -> [AIAccount] {
        let claudeWorkId = UUID(uuidString: "11111111-1111-4111-8111-111111111101")!
        let chatgptId = UUID(uuidString: "11111111-1111-4111-8111-111111111102")!
        let geminiId = UUID(uuidString: "11111111-1111-4111-8111-111111111103")!

        return [
            AIAccount(
                id: claudeWorkId,
                provider: .claude,
                label: "Work",
                planName: "Max 5x",
                authMethod: .demo,
                isDemo: true,
                showInPill: true,
                dialShows: .automatic,
                usage: UsageSnapshot(
                    sessionPercent: 76,
                    sessionResetsAt: now.addingTimeInterval(2 * 3600 + 14 * 60),
                    sessionWindowHours: 5,
                    periodLabel: "Session",
                    weeklyPercent: 41,
                    weeklyResetsAt: now.addingTimeInterval(5 * 24 * 3600),
                    todayNormPercent: 14,
                    buckets: [
                        UsageBucket(id: "five_hour", title: "5-hour session", usedPercent: 76, resetsAt: now.addingTimeInterval(2 * 3600 + 14 * 60), windowDurationSeconds: 5 * 3600),
                        UsageBucket(id: "seven_day", title: "Weekly · all models", usedPercent: 41, resetsAt: now.addingTimeInterval(5 * 24 * 3600 + 21 * 3600), windowDurationSeconds: 7 * 86400),
                        UsageBucket(id: "seven_day_sonnet", title: "Weekly · Sonnet", usedPercent: 29, resetsAt: now.addingTimeInterval(5 * 24 * 3600 + 21 * 3600), windowDurationSeconds: 7 * 86400)
                    ],
                    extraUsageSummary: "Extra usage off",
                    lastUpdated: now,
                    statusMessage: nil
                ),
                lastError: nil,
                backoffUntil: nil,
                lastNotifiedThreshold: 75,
                createdAt: now.addingTimeInterval(-14 * 86400)
            ),
            AIAccount(
                id: chatgptId,
                provider: .chatgpt,
                label: "Plus",
                planName: "Plus",
                authMethod: .demo,
                isDemo: true,
                showInPill: true,
                dialShows: .automatic,
                usage: UsageSnapshot(
                    sessionPercent: 43,
                    sessionResetsAt: now.addingTimeInterval(3 * 3600 + 38 * 60),
                    sessionWindowHours: 5,
                    periodLabel: "Session",
                    weeklyPercent: 28,
                    weeklyResetsAt: now.addingTimeInterval(2.3 * 24 * 3600),
                    todayNormPercent: 66,
                    lastUpdated: now.addingTimeInterval(-60),
                    statusMessage: nil
                ),
                lastError: nil,
                backoffUntil: nil,
                lastNotifiedThreshold: 0,
                createdAt: now.addingTimeInterval(-14 * 86400)
            ),
            AIAccount(
                id: geminiId,
                provider: .gemini,
                label: "Pro",
                planName: "AI Pro",
                authMethod: .demo,
                isDemo: true,
                showInPill: true,
                dialShows: .automatic,
                usage: UsageSnapshot(
                    sessionPercent: 65,
                    sessionResetsAt: now.addingTimeInterval(18 * 3600 + 20 * 60),
                    sessionWindowHours: 24,
                    periodLabel: "Session",
                    weeklyPercent: 52,
                    weeklyResetsAt: now.addingTimeInterval(4 * 24 * 3600),
                    todayNormPercent: 23,
                    lastUpdated: now,
                    statusMessage: nil
                ),
                lastError: nil,
                backoffUntil: nil,
                lastNotifiedThreshold: 0,
                createdAt: now.addingTimeInterval(-14 * 86400)
            )
        ]
    }

    static func makeDemoHistory(for accounts: [AIAccount], now: Date = Date()) -> [HistoryEntry] {
        var entries: [HistoryEntry] = []
        // Generate 14 days of realistic 3-hour snapshots + warning/reset events
        let hoursBack = 14 * 24
        for account in accounts {
            let seed = abs(account.id.hashValue % 97) + 7
            var prevSession: Double = 10

            for offset in stride(from: hoursBack, through: 0, by: -3) {
                let timestamp = now.addingTimeInterval(-Double(offset) * 3600)
                let progress = Double(hoursBack - offset) / Double(hoursBack)
                let wave = sin(Double(offset) * 0.45 + Double(seed)) * 28.0 + cos(Double(offset) * 0.17) * 18.0

                let baseSession: Double
                switch account.provider {
                case .claude: baseSession = 52
                case .chatgpt: baseSession = 36
                case .gemini: baseSession = 46
                case .antigravity: baseSession = 28
                case .grok: baseSession = 40
                }

                let sessionPct: Double
                if offset == 0 {
                    sessionPct = account.usage.sessionPercent
                } else {
                    sessionPct = min(98, max(4, baseSession + wave))
                }

                let dayInWeek = (hoursBack - offset) % (7 * 24)
                let normPct = min(100, max(5, (Double(dayInWeek) / Double(7 * 24)) * 100.0))
                let weeklyBase = account.usage.weeklyPercent ?? 35
                let weeklyPct: Double? = account.usage.weeklyPercent == nil ? nil : (
                    offset == 0 ? weeklyBase : min(96, max(4, normPct * (0.75 + 0.45 * progress) + sin(Double(seed + offset)) * 8))
                )

                var kind: HistoryEventKind = .snapshot
                var note: String? = nil
                if prevSession >= 78 && sessionPct <= 18 {
                    kind = .reset
                    note = "Session window reset"
                } else if prevSession < 90 && sessionPct >= 90 {
                    kind = .warning90
                    note = "Reached 90% usage threshold"
                } else if prevSession < 75 && sessionPct >= 75 && offset % 12 == 0 {
                    kind = .warning75
                    note = "Reached 75% usage threshold"
                }

                entries.append(HistoryEntry(
                    id: UUID(),
                    accountId: account.id,
                    provider: account.provider,
                    accountName: account.fullDisplayName,
                    timestamp: timestamp,
                    sessionPercent: (sessionPct * 10).rounded() / 10,
                    weeklyPercent: weeklyPct.map { ($0 * 10).rounded() / 10 },
                    todayNormPercent: (normPct * 10).rounded() / 10,
                    kind: kind,
                    note: note
                ))
                prevSession = sessionPct
            }
        }
        return entries.sorted(by: { $0.timestamp < $1.timestamp })
    }
}
