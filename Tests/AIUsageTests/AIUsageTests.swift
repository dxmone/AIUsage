import XCTest
@testable import AIUsage

@MainActor
final class AIUsageTests: XCTestCase {
    func testClaudeUsageJSONParsing() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let fiveHourReset = ISO8601DateFormatter().string(from: now.addingTimeInterval(2 * 3600))
        let sevenDayReset = ISO8601DateFormatter().string(from: now.addingTimeInterval(5 * 86400))

        let json = """
        {
          "five_hour": { "utilization": 76.0, "resets_at": "\(fiveHourReset)" },
          "seven_day": { "utilization": 71.0, "resets_at": "\(sevenDayReset)" },
          "seven_day_sonnet": { "utilization": 29.0, "resets_at": "\(sevenDayReset)" },
          "extra_usage": { "is_enabled": false }
        }
        """.data(using: .utf8)!

        let snapshot = try ProviderFetcher.parseClaudeUsageJSON(json, now: now)
        XCTAssertEqual(snapshot.sessionPercent, 76.0)
        XCTAssertEqual(snapshot.weeklyPercent, 71.0)
        XCTAssertTrue(snapshot.isHighUsage)
        XCTAssertFalse(snapshot.isCriticalUsage)
        // 2 days elapsed out of 7 = ~29%
        XCTAssertEqual(snapshot.todayNormPercent, 29.0, accuracy: 2.0)
        XCTAssertEqual(snapshot.buckets?.count, 3)
        XCTAssertEqual(snapshot.buckets?[0].title, "5-hour session")
        XCTAssertEqual(snapshot.buckets?[1].title, "Weekly · all models")
        XCTAssertEqual(snapshot.buckets?[2].title, "Weekly · Sonnet")
        XCTAssertEqual(snapshot.extraUsageSummary, "Extra usage off")
    }

    func testClaudeVerifiedWeeklyOnlyWithoutFiveHourWindow() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let sevenDayReset = ISO8601DateFormatter().string(from: now.addingTimeInterval(3 * 86400 + 21 * 3600))

        // Verified Claude Max/Ultra plan with NO five_hour window + iguana_necktie (Fable)
        let json = """
        {
          "five_hour": null,
          "seven_day": { "utilization": 72.0, "resets_at": "\(sevenDayReset)" },
          "iguana_necktie": { "utilization": 29.0, "resets_at": "\(sevenDayReset)" },
          "extra_usage": { "is_enabled": false }
        }
        """.data(using: .utf8)!

        let snapshot = try ProviderFetcher.parseClaudeUsageJSON(json, now: now)
        XCTAssertFalse(snapshot.hasSessionWindow)
        XCTAssertEqual(snapshot.displayPercent(for: .automatic), 72.0)
        XCTAssertEqual(snapshot.displayPercent(for: .session), 72.0)
        XCTAssertEqual(snapshot.displayLabel(for: .automatic), "Weekly")
        XCTAssertEqual(snapshot.buckets?.count, 2)
        XCTAssertEqual(snapshot.buckets?[0].title, "Weekly · all models")
        XCTAssertEqual(snapshot.buckets?[1].title, "Weekly · Fable")
        XCTAssertEqual(snapshot.buckets?[1].usedPercent, 29.0)
        XCTAssertNotNil(snapshot.activeResetsAt(for: .automatic))
    }

    func testClaudeDualWindowAutomaticUsesHighestActiveUsage() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let fiveHourReset = ISO8601DateFormatter().string(from: now.addingTimeInterval(4 * 3600))
        let sevenDayReset = ISO8601DateFormatter().string(from: now.addingTimeInterval(5 * 86400))

        let json = """
        {
          "five_hour": { "utilization": 3.0, "resets_at": "\(fiveHourReset)" },
          "seven_day": { "utilization": 14.0, "resets_at": "\(sevenDayReset)" }
        }
        """.data(using: .utf8)!

        let snapshot = try ProviderFetcher.parseClaudeUsageJSON(json, now: now)
        XCTAssertTrue(snapshot.hasSessionWindow)
        XCTAssertEqual(snapshot.displayPercent(for: .automatic), 14.0)
        XCTAssertEqual(snapshot.displayLabel(for: .automatic), "Weekly")
        XCTAssertEqual(snapshot.displayPercent(for: .session), 3.0)
        XCTAssertEqual(snapshot.displayLabel(for: .session), "Session")
    }

    func testChatGPTUsageJSONParsing() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let primaryReset = now.addingTimeInterval(3 * 3600 + 38 * 60).timeIntervalSince1970
        let secondaryReset = now.addingTimeInterval(2 * 86400).timeIntervalSince1970

        let json = """
        {
          "plan_type": "plus",
          "rate_limit": {
            "primary_window": { "used_percent": 43, "reset_at": \(primaryReset) },
            "secondary_window": { "used_percent": 28, "reset_at": \(secondaryReset) }
          }
        }
        """.data(using: .utf8)!

        let snapshot = try ProviderFetcher.parseChatGPTUsageJSON(json, now: now)
        XCTAssertEqual(snapshot.sessionPercent, 43.0)
        XCTAssertEqual(snapshot.weeklyPercent, 28.0)
        XCTAssertFalse(snapshot.isHighUsage)
        // 5 days elapsed out of 7 = ~71%
        XCTAssertEqual(snapshot.todayNormPercent, 71.0, accuracy: 2.0)
        XCTAssertLessThan(snapshot.normDelta, 0)
    }

    func testGeminiQuotaJSONParsing() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let reset = ISO8601DateFormatter().string(from: now.addingTimeInterval(12 * 3600))
        let json = """
        {
          "buckets": [
            { "modelId": "gemini-2.5-pro", "remainingFraction": 0.35, "resetTime": "\(reset)" },
            { "modelId": "gemini-2.5-flash", "remainingFraction": 0.80, "resetTime": "\(reset)" }
          ]
        }
        """.data(using: .utf8)!

        let snapshot = try ProviderFetcher.parseGeminiQuotaJSON(json, now: now)
        XCTAssertEqual(snapshot.sessionPercent, 65.0)
        XCTAssertEqual(snapshot.todayNormPercent, 50.0, accuracy: 2.0)
    }

    func testGrokUsageJSONParsing() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let json = """
        { "totalQueries": 100, "remainingQueries": 35, "windowSizeSeconds": 7200 }
        """.data(using: .utf8)!

        let snapshot = try ProviderFetcher.parseGrokUsageJSON(json, now: now)
        XCTAssertEqual(snapshot.sessionPercent, 65.0)
    }

    func testAntigravityCLIUsageJSONParsing() throws {
        let now = Date(timeIntervalSince1970: 1_760_000_000)
        let fiveHourReset = ISO8601DateFormatter().string(from: now.addingTimeInterval(4 * 3600 + 30 * 60))
        let weeklyReset = ISO8601DateFormatter().string(from: now.addingTimeInterval(5 * 86400 + 16 * 3600))

        let json = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    { "id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.8801, "reset_time": "\(weeklyReset)" },
                    { "id": "gemini-5h", "window": "5h", "remaining_fraction": 0.9695, "reset_time": "\(fiveHourReset)" }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    { "id": "3p-weekly", "window": "weekly", "remaining_fraction": 1.0, "reset_time": "1970-01-01T00:00:00Z" },
                    { "id": "3p-5h", "window": "5h", "remaining_fraction": 1.0, "reset_time": "1970-01-01T00:00:00Z" }
                  ]
                }
              ]
            }
          }
        }
        """.data(using: .utf8)!

        let snapshot = try ProviderFetcher.parseAntigravityUsageJSON(json, now: now)
        XCTAssertEqual(snapshot.sessionPercent, 3.0)
        XCTAssertEqual(snapshot.weeklyPercent, 12.0)
        XCTAssertEqual(snapshot.displayPercent(for: .automatic), 12.0)
        XCTAssertEqual(snapshot.buckets?.count, 4)
        XCTAssertEqual(snapshot.buckets?[0].title, "5-hour session")
        XCTAssertEqual(snapshot.buckets?[1].title, "5-hour · Claude and GPT")
        XCTAssertNil(snapshot.buckets?[1].resetsAt)
        XCTAssertEqual(snapshot.buckets?[2].title, "Weekly · all models")
        XCTAssertEqual(snapshot.buckets?[3].title, "Weekly · Claude and GPT")
        XCTAssertNil(snapshot.buckets?[3].resetsAt)
    }

    @MainActor
    func testMultiAccountPersistenceAndCSVExport() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("aiusage-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = PersistenceStore(baseDirectory: tempDir)
        let state = AppState(store: store)
        state.removeDemoData()
        XCTAssertTrue(state.accounts.isEmpty)

        // Add 2 Claude accounts, 2 ChatGPT accounts, 2 Gemini accounts!
        let c1 = state.addAccount(provider: .claude, label: "Work", planName: "Max 5x", authMethod: .demo)
        let c2 = state.addAccount(provider: .claude, label: "Personal", planName: "Pro", authMethod: .demo)
        let g1 = state.addAccount(provider: .chatgpt, label: "Plus", planName: "Plus", authMethod: .demo)
        let g2 = state.addAccount(provider: .chatgpt, label: "Team", planName: "Team", authMethod: .demo)
        let m1 = state.addAccount(provider: .gemini, label: "Personal", planName: "AI Pro", authMethod: .demo)
        let m2 = state.addAccount(provider: .gemini, label: "Work", planName: "Workspace", authMethod: .demo)

        XCTAssertEqual(state.accounts.count, 6)
        XCTAssertEqual(state.providerCountsInPill[.claude], 2)
        XCTAssertEqual(state.providerCountsInPill[.chatgpt], 2)
        XCTAssertEqual(state.providerCountsInPill[.gemini], 2)
        XCTAssertEqual(c1.pillShortTag, "WO")
        XCTAssertEqual(c2.pillShortTag, "PE")
        XCTAssertNotEqual(g1.id, g2.id)
        XCTAssertNotEqual(m1.id, m2.id)

        // Reload from disk
        let reloaded = store.loadAccounts()
        XCTAssertEqual(reloaded?.count, 6)

        let csv = state.exportHistoryCSV(entries: state.history)
        XCTAssertTrue(csv.hasPrefix("Timestamp,Provider,Account,SessionPercent"))
        XCTAssertTrue(csv.contains("Claude · Work"))
        XCTAssertTrue(csv.contains("Gemini · Work"))
    }
}
