import Foundation
import SwiftUI
import ServiceManagement
import Combine

enum SettingsTab: String, CaseIterable, Identifiable {
    case accounts = "Accounts"
    case history = "History"
    case appearance = "Appearance"
    case general = "General"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .accounts: return "person.circle"
        case .history: return "chart.xyaxis.line"
        case .appearance: return "paintbrush"
        case .general: return "gearshape"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var accounts: [AIAccount] = []
    @Published var history: [HistoryEntry] = []
    @Published var settings: AppSettings {
        didSet {
            store.saveSettings(settings)
            onSettingsChanged?(settings, oldValue)
        }
    }

    @Published var isRefreshing: Bool = false
    @Published var lastUpdated: Date = Date()
    @Published var selectedSettingsTab: SettingsTab = .accounts
    @Published var isHoveringPill: Bool = false
    @Published var isHoveringPopover: Bool = false
    @Published var isPopoverPinned: Bool = false
    @Published var popoverShowsHistory: Bool = false
    @Published var selectedHistoryAccountId: UUID? = nil
    @Published var maxPopoverHeight: CGFloat = 880
    @Published var menuBarHeight: CGFloat = 25

    // Callbacks wired by WindowManager
    var onSettingsChanged: ((AppSettings, AppSettings) -> Void)?
    var onAccountsChanged: (() -> Void)?
    var onPopoverContentResized: (() -> Void)?
    var onOpenSettingsRequested: ((SettingsTab) -> Void)?
    var onResetPillPositionRequested: (() -> Void)?

    private let store: PersistenceStore
    private let fetcher: ProviderFetcher
    private var pollingTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    @Published var nowTick: Date = Date()

    var hasDemoAccounts: Bool {
        accounts.contains(where: { $0.isDemo })
    }

    var pillAccounts: [AIAccount] {
        accounts.filter { $0.showInPill }
    }

    var providerCountsInPill: [AIProvider: Int] {
        var counts: [AIProvider: Int] = [:]
        for acc in pillAccounts {
            counts[acc.provider, default: 0] += 1
        }
        return counts
    }

    init(store: PersistenceStore = .shared, fetcher: ProviderFetcher? = nil) {
        self.store = store
        self.fetcher = fetcher ?? ProviderFetcher.shared
        self.settings = store.loadSettings()

        if let savedAccounts = store.loadAccounts() {
            self.accounts = savedAccounts
            self.history = store.loadHistory() ?? []
        } else {
            // First launch: seed realistic demo accounts & 14-day history
            let demoAccounts = PersistenceStore.makeDemoAccounts()
            let demoHistory = PersistenceStore.makeDemoHistory(for: demoAccounts)
            self.accounts = demoAccounts
            self.history = demoHistory
            store.saveAccounts(demoAccounts)
            store.saveHistory(demoHistory)
        }

        if let latest = accounts.map(\.usage.lastUpdated).max() {
            self.lastUpdated = latest
        }

        startClockTick()
        startAdaptivePolling()
        if settings.notificationsEnabled {
            UsageNotificationManager.shared.requestAuthorizationIfNeeded()
        }

        // Automatically refresh live accounts shortly after launch
        if accounts.contains(where: { !$0.isDemo }) {
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                guard let self else { return }
                for acc in self.accounts where !acc.isDemo {
                    await self.refreshAccount(id: acc.id)
                }
            }
        }
    }

    // MARK: - Window / Navigation Helpers

    func openSettings(tab: SettingsTab = .accounts) {
        selectedSettingsTab = tab
        onOpenSettingsRequested?(tab)
    }

    func openHistory(for accountId: UUID? = nil) {
        selectedHistoryAccountId = accountId
        openSettings(tab: .history)
    }

    // MARK: - Account Management (Multi-Account!)

    func addAccount(
        provider: AIProvider,
        label: String,
        planName: String,
        authMethod: AuthMethod,
        browserSessionMode: BrowserSessionMode = .shared,
        credential: PersistenceStore.StoredCredential? = nil,
        initialUsage: UsageSnapshot? = nil,
        id: UUID = UUID()
    ) -> AIAccount {
        let now = Date()
        let usage = initialUsage ?? UsageSnapshot(
            sessionPercent: authMethod == .demo ? Double.random(in: 22...78).rounded() : 0,
            sessionResetsAt: now.addingTimeInterval(provider == .grok ? 24 * 86400 : 5 * 3600),
            sessionWindowHours: provider == .grok ? 720 : (provider == .gemini ? 24 : 5),
            periodLabel: provider.defaultPeriodLabel,
            weeklyPercent: provider == .grok ? nil : (authMethod == .demo ? Double.random(in: 18...65).rounded() : 0),
            weeklyResetsAt: provider == .grok ? nil : now.addingTimeInterval(4 * 86400),
            todayNormPercent: UsageNormCalculator.todayNormPercent(resetsAt: now.addingTimeInterval(4 * 86400), windowDurationSeconds: 7 * 86400, now: now),
            lastUpdated: now,
            statusMessage: nil
        )

        let account = AIAccount(
            id: id,
            provider: provider,
            label: label.trimmingCharacters(in: .whitespacesAndNewlines),
            planName: planName,
            authMethod: authMethod,
            browserSessionMode: browserSessionMode,
            isDemo: authMethod == .demo,
            showInPill: true,
            dialShows: .automatic,
            usage: usage,
            lastError: nil,
            backoffUntil: nil,
            lastNotifiedThreshold: 0,
            createdAt: now
        )

        if let credential {
            store.saveCredential(credential, for: account.id)
        }

        accounts.append(account)
        store.saveAccounts(accounts)

        if authMethod == .demo {
            let demoHist = PersistenceStore.makeDemoHistory(for: [account], now: now)
            history.append(contentsOf: demoHist)
            history.sort(by: { $0.timestamp < $1.timestamp })
            store.saveHistory(history)
        } else {
            appendHistorySnapshot(for: account, kind: .snapshot, note: "Account connected")
        }

        onAccountsChanged?()

        if authMethod != .demo {
            Task { await refreshAccount(id: account.id) }
        }
        return account
    }

    func updateAccount(_ updated: AIAccount, credential: PersistenceStore.StoredCredential? = nil) {
        guard let idx = accounts.firstIndex(where: { $0.id == updated.id }) else { return }
        accounts[idx] = updated
        if let credential {
            store.saveCredential(credential, for: updated.id)
        }
        store.saveAccounts(accounts)
        onAccountsChanged?()
    }

    func toggleShowInPill(for accountId: UUID, show: Bool) {
        guard let idx = accounts.firstIndex(where: { $0.id == accountId }) else { return }
        accounts[idx].showInPill = show
        store.saveAccounts(accounts)
        onAccountsChanged?()
    }

    func updateDialMode(for accountId: UUID, mode: DialDisplayMode) {
        guard let idx = accounts.firstIndex(where: { $0.id == accountId }) else { return }
        accounts[idx].dialShows = mode
        store.saveAccounts(accounts)
        onAccountsChanged?()
    }

    func deleteAccount(id: UUID) {
        accounts.removeAll(where: { $0.id == id })
        store.deleteCredential(for: id)
        fetcher.clearWebSession(for: id)
        store.saveAccounts(accounts)
        onAccountsChanged?()
    }

    func removeDemoData() {
        let demoIds = Set(accounts.filter(\.isDemo).map(\.id))
        accounts.removeAll(where: { $0.isDemo })
        history.removeAll(where: { demoIds.contains($0.accountId) })
        store.saveAccounts(accounts)
        store.saveHistory(history)
        onAccountsChanged?()
    }

    func loadDemoData() {
        let existingIds = Set(accounts.map(\.id))
        let demoAccounts = PersistenceStore.makeDemoAccounts().filter { !existingIds.contains($0.id) }
        guard !demoAccounts.isEmpty else { return }
        accounts.append(contentsOf: demoAccounts)
        let demoHistory = PersistenceStore.makeDemoHistory(for: demoAccounts)
        history.append(contentsOf: demoHistory)
        history.sort(by: { $0.timestamp < $1.timestamp })
        store.saveAccounts(accounts)
        store.saveHistory(history)
        onAccountsChanged?()
    }

    func clearHistory(for accountId: UUID? = nil) {
        if let accountId {
            history.removeAll(where: { $0.accountId == accountId })
        } else {
            history.removeAll()
        }
        store.saveHistory(history)
    }

    // MARK: - Refresh & Adaptive Polling

    func refreshAll() async {
        guard !accounts.isEmpty else { return }
        isRefreshing = true
        defer {
            isRefreshing = false
            lastUpdated = Date()
        }

        let ids = accounts.map(\.id)
        for id in ids {
            await refreshAccount(id: id)
        }
    }

    func refreshAccount(id: UUID) async {
        guard let idx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let account = accounts[idx]

        do {
            let result = try await fetcher.fetchUsage(for: account, store: store)
            applyFetchedResult(result, for: id)
        } catch let err as ProviderFetchError {
            guard let liveIdx = accounts.firstIndex(where: { $0.id == id }) else { return }
            accounts[liveIdx].lastError = err.localizedDescription
            if case .rateLimited(let retry) = err {
                accounts[liveIdx].backoffUntil = Date().addingTimeInterval(retry)
            }
            store.saveAccounts(accounts)
        } catch {
            guard let liveIdx = accounts.firstIndex(where: { $0.id == id }) else { return }
            accounts[liveIdx].lastError = error.localizedDescription
            store.saveAccounts(accounts)
        }
    }

    func applyFetchedResult(_ result: ProviderFetchResult, for id: UUID) {
        guard let liveIdx = accounts.firstIndex(where: { $0.id == id }) else { return }
        let previous = accounts[liveIdx].usage
        let newSnapshot = result.snapshot

        accounts[liveIdx].usage = newSnapshot
        if let plan = result.detectedPlan, !plan.isEmpty {
            accounts[liveIdx].planName = plan
        }
        accounts[liveIdx].lastError = nil
        accounts[liveIdx].backoffUntil = nil

        var eventKind: HistoryEventKind = .snapshot
        var eventNote: String? = nil

        if previous.sessionPercent >= 65 && newSnapshot.sessionPercent <= 15 {
            eventKind = .reset
            eventNote = "Session limit reset"
            accounts[liveIdx].lastNotifiedThreshold = 0
            if settings.notificationsEnabled {
                UsageNotificationManager.shared.sendNotification(
                    title: "\(accounts[liveIdx].fullDisplayName) Reset",
                    body: "Your session limit has reset and is ready to use."
                )
            }
        } else if newSnapshot.sessionPercent >= 90 && accounts[liveIdx].lastNotifiedThreshold < 90 {
            eventKind = .warning90
            eventNote = "Reached \(Int(newSnapshot.sessionPercent))% usage"
            accounts[liveIdx].lastNotifiedThreshold = 90
            if settings.notificationsEnabled {
                UsageNotificationManager.shared.sendNotification(
                    title: "\(accounts[liveIdx].fullDisplayName) at \(Int(newSnapshot.sessionPercent))%",
                    body: "Near limit — \(newSnapshot.resetCountdownString)."
                )
            }
        } else if newSnapshot.sessionPercent >= 75 && accounts[liveIdx].lastNotifiedThreshold < 75 {
            eventKind = .warning75
            eventNote = "Reached \(Int(newSnapshot.sessionPercent))% usage"
            accounts[liveIdx].lastNotifiedThreshold = 75
            if settings.notificationsEnabled {
                UsageNotificationManager.shared.sendNotification(
                    title: "\(accounts[liveIdx].fullDisplayName) at \(Int(newSnapshot.sessionPercent))%",
                    body: "High usage — \(newSnapshot.resetCountdownString)."
                )
            }
        }

        appendHistorySnapshot(for: accounts[liveIdx], kind: eventKind, note: eventNote)
        store.saveAccounts(accounts)
        lastUpdated = Date()
        onAccountsChanged?()
    }

    private func appendHistorySnapshot(for account: AIAccount, kind: HistoryEventKind, note: String?) {
        let entry = HistoryEntry(
            id: UUID(),
            accountId: account.id,
            provider: account.provider,
            accountName: account.fullDisplayName,
            timestamp: Date(),
            sessionPercent: account.usage.sessionPercent,
            weeklyPercent: account.usage.weeklyPercent,
            todayNormPercent: account.usage.todayNormPercent,
            kind: kind,
            note: note
        )
        history.append(entry)
        store.saveHistory(history)
    }

    private func startAdaptivePolling() {
        pollingTask?.cancel()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { break }
                // Adaptive cadence: 1 minute when any account is rising/high usage, 5 minutes when quiet
                let isActive = self.accounts.contains { !$0.isDemo && $0.usage.sessionPercent >= 50 }
                let intervalSeconds: UInt64 = isActive ? 60 : 300
                try? await Task.sleep(nanoseconds: intervalSeconds * 1_000_000_000)
                if Task.isCancelled { break }
                if self.settings.autoRefreshEnabled {
                    // Auto-refresh non-demo accounts in background
                    let liveIds = self.accounts.filter { !$0.isDemo }.map(\.id)
                    for id in liveIds {
                        await self.refreshAccount(id: id)
                    }
                }
            }
        }
    }

    private func startClockTick() {
        tickTask?.cancel()
        tickTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 30_000_000_000)
                if Task.isCancelled { break }
                self?.nowTick = Date()
            }
        }
    }

    // MARK: - Launch at Login

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Silently ignore in ad-hoc dev builds where SMAppService may require signed bundle
        }
    }

    func setNotificationsEnabled(_ enabled: Bool) {
        settings.notificationsEnabled = enabled
        if enabled {
            UsageNotificationManager.shared.requestAuthorizationIfNeeded()
        }
    }

    // MARK: - Export

    func exportHistoryCSV(entries: [HistoryEntry]) -> String {
        store.exportHistoryCSV(entries)
    }

    func exportHistoryJSON(entries: [HistoryEntry]) -> Data? {
        store.exportHistoryJSON(entries)
    }
}
