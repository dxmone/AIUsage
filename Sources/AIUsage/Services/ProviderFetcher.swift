import Foundation
import WebKit
import AppKit
import UserNotifications

enum ProviderFetchError: LocalizedError {
    case missingCredentials(String)
    case unauthorized(String)
    case cloudflareBlocked(String)
    case rateLimited(retryAfter: TimeInterval)
    case invalidResponse(String)
    case networkError(String)

    var errorDescription: String? {
        switch self {
        case .missingCredentials(let msg): return msg
        case .unauthorized(let msg): return msg
        case .cloudflareBlocked(let msg): return msg
        case .rateLimited(let retry): return "Rate limited. Paused for \(max(1, Int(retry / 60)))m."
        case .invalidResponse(let msg): return msg
        case .networkError(let msg): return msg
        }
    }
}

enum UsageDateParser {
    static func parseISO8601(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = isoFrac.date(from: value) { return d }

        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]
        if let d = isoPlain.date(from: value) { return d }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        for fmt in [
            "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ssXXXXX"
        ] {
            df.dateFormat = fmt
            if let d = df.date(from: value) { return d }
        }
        return nil
    }
}

struct UsageNormCalculator {
    static func todayNormPercent(resetsAt: Date?, windowDurationSeconds: TimeInterval, now: Date = Date()) -> Double {
        guard let resetsAt, windowDurationSeconds > 0 else {
            let cal = Calendar.current
            let weekday = cal.component(.weekday, from: now)
            let mondayBased = Double((weekday + 5) % 7)
            let hour = Double(cal.component(.hour, from: now))
            let fraction = (mondayBased * 24.0 + hour) / (7.0 * 24.0)
            return min(100, max(1, (fraction * 100).rounded()))
        }
        let remaining = max(0, resetsAt.timeIntervalSince(now))
        let elapsed = max(0, windowDurationSeconds - remaining)
        let pct = (elapsed / windowDurationSeconds) * 100.0
        return min(100, max(1, pct.rounded()))
    }
}

// MARK: - Diagnostic Logger (No secrets logged)

enum UsageDebugLog {
    private static let logURL: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("AIUsage", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("debug.log")
    }()

    static func write(_ message: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: logURL.path),
           let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            try? data.write(to: logURL)
        }
    }
}

// MARK: - Persistent Offscreen WKWebView Pool (One Isolated Container Per Account)

/// Keeps each account's `WKWebView` (backed by its own `WKWebsiteDataStore(forIdentifier:)`)
/// hosted inside a hidden offscreen `NSWindow` when not visible in the login sheet.
/// This ensures macOS WebKit treats the session as a real active browser tab, preserves
/// Cloudflare clearance and cookies across refreshes, and allows multiple accounts of the
/// same provider (e.g. 2+ Claude accounts) to stay signed in simultaneously.
@MainActor
final class WebSessionPool: NSObject, WKUIDelegate {
    static let shared = WebSessionPool()

    static let safariUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.3 Safari/605.1.15"

    private var webViews: [UUID: WKWebView] = [:]
    private var webViewModes: [UUID: BrowserSessionMode] = [:]
    private let parkingWindow: NSWindow

    private override init() {
        let win = NSWindow(
            contentRect: NSRect(x: -16000, y: -16000, width: 1024, height: 768),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        win.isOpaque = false
        win.alphaValue = 0.0
        win.ignoresMouseEvents = true
        win.isReleasedWhenClosed = false
        win.collectionBehavior = [.canJoinAllSpaces, .ignoresCycle, .stationary]
        win.orderBack(nil)
        self.parkingWindow = win
        super.init()
    }

    static let captureUserScriptSource: String = """
    (function() {
        if (window.__aiUsageHookInstalled) return;
        window.__aiUsageHookInstalled = true;
        window.__aiUsageCapture = {
            claudeUsage: null,
            claudeOrgId: null,
            claudeOrgs: null,
            claudeCapturedAt: 0,
            chatgptUsage: null,
            chatgptCapturedAt: 0,
            grokUsage: null,
            grokCapturedAt: 0
        };
        const origFetch = window.fetch;
        window.fetch = async function(...args) {
            const resp = await origFetch.apply(this, args);
            try {
                const reqUrl = typeof args[0] === 'string' ? args[0] : (args[0] && args[0].url) || '';
                if (resp && resp.ok && reqUrl) {
                    const claudeUsageMatch = reqUrl.match(/\\/api\\/organizations\\/([^\\/?#]+)\\/usage(?:\\?|$)/);
                    if (claudeUsageMatch) {
                        const cloned = resp.clone();
                        cloned.json().then(data => {
                            window.__aiUsageCapture.claudeUsage = data;
                            window.__aiUsageCapture.claudeOrgId = claudeUsageMatch[1];
                            window.__aiUsageCapture.claudeCapturedAt = Date.now();
                        }).catch(() => {});
                    } else if (/\\/api\\/organizations(?:\\?|$)/.test(reqUrl)) {
                        const cloned = resp.clone();
                        cloned.json().then(data => {
                            if (Array.isArray(data)) {
                                window.__aiUsageCapture.claudeOrgs = data;
                            }
                        }).catch(() => {});
                    } else if (reqUrl.includes('/backend-api/wham/usage')) {
                        const cloned = resp.clone();
                        cloned.json().then(data => {
                            window.__aiUsageCapture.chatgptUsage = data;
                            window.__aiUsageCapture.chatgptCapturedAt = Date.now();
                        }).catch(() => {});
                    } else if (reqUrl.includes('/rest/rate-limits')) {
                        const cloned = resp.clone();
                        cloned.json().then(data => {
                            window.__aiUsageCapture.grokUsage = data;
                            window.__aiUsageCapture.grokCapturedAt = Date.now();
                        }).catch(() => {});
                    }
                }
            } catch (_) {}
            return resp;
        };
    })();
    """

    func webView(for accountId: UUID, sessionMode: BrowserSessionMode = .isolated) -> WKWebView {
        if let existing = webViews[accountId], webViewModes[accountId] == sessionMode {
            return existing
        }
        if let old = webViews.removeValue(forKey: accountId) {
            old.removeFromSuperview()
        }
        let config = WKWebViewConfiguration()
        switch sessionMode {
        case .shared:
            // Uses the standard persistent browser session (NOT a private/isolated container)
            config.websiteDataStore = WKWebsiteDataStore.default()
        case .isolated:
            // Separate per-account cookie store for running multiple accounts of the same provider
            config.websiteDataStore = WKWebsiteDataStore(forIdentifier: accountId)
        }
        config.preferences.javaScriptCanOpenWindowsAutomatically = true

        let captureScript = WKUserScript(
            source: Self.captureUserScriptSource,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        )
        config.userContentController.addUserScript(captureScript)

        let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1024, height: 768), configuration: config)
        wv.customUserAgent = Self.safariUserAgent
        wv.allowsBackForwardNavigationGestures = true
        wv.uiDelegate = self
        webViews[accountId] = wv
        webViewModes[accountId] = sessionMode
        park(webView: wv)
        return wv
    }

    /// Re-attaches a WebView to the hidden offscreen backing window after a login sheet closes.
    func park(accountId: UUID) {
        guard let wv = webViews[accountId] else { return }
        park(webView: wv)
    }

    private func park(webView: WKWebView) {
        if webView.superview !== parkingWindow.contentView {
            webView.removeFromSuperview()
            webView.frame = NSRect(x: 0, y: 0, width: 1024, height: 768)
            parkingWindow.contentView?.addSubview(webView)
        }
    }

    func clear(accountId: UUID) {
        let mode = webViewModes.removeValue(forKey: accountId)
        if let wv = webViews.removeValue(forKey: accountId) {
            wv.removeFromSuperview()
        }
        // Only wipe isolated per-account data stores; never wipe the shared default browser session
        if mode != .shared {
            WKWebsiteDataStore.remove(forIdentifier: accountId) { _ in }
        }
    }

    // Handle OAuth popups (e.g. Google/Apple sign-in via window.open) inside the same WebView
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url {
            webView.load(URLRequest(url: url))
        }
        return nil
    }
}

// MARK: - Fetch Result

struct ProviderFetchResult: Sendable {
    var snapshot: UsageSnapshot
    var detectedPlan: String?
    var detectedOrgId: String?
}

// MARK: - Provider Fetcher

@MainActor
final class ProviderFetcher {
    static let shared = ProviderFetcher()

    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func fetchUsage(for account: AIAccount, store: PersistenceStore = .shared) async throws -> ProviderFetchResult {
        if let backoff = account.backoffUntil, backoff > Date() {
            throw ProviderFetchError.rateLimited(retryAfter: backoff.timeIntervalSinceNow)
        }

        switch account.authMethod {
        case .demo:
            let snap = simulateDemoRefresh(current: account.usage, provider: account.provider)
            return ProviderFetchResult(snapshot: snap, detectedPlan: nil, detectedOrgId: nil)

        case .webSession:
            if account.provider == .antigravity {
                let snap = try await fetchAntigravityCLI()
                return ProviderFetchResult(snapshot: snap, detectedPlan: nil, detectedOrgId: nil)
            }
            return try await fetchViaLiveWebView(
                accountId: account.id,
                provider: account.provider,
                sessionMode: account.effectiveBrowserSessionMode,
                fallbackPlan: account.planName,
                navigateIfNeeded: true
            )

        case .tokenOrCookie:
            guard let cred = store.loadCredential(for: account.id), !cred.tokenOrCookie.isEmpty else {
                throw ProviderFetchError.missingCredentials("No cookie or token saved. Edit this account to add one.")
            }
            let snap = try await fetchWithCredential(account: account, credential: cred)
            return ProviderFetchResult(snapshot: snap, detectedPlan: nil, detectedOrgId: nil)

        case .localCLI:
            let snap = try await fetchFromLocalCLI(account: account)
            return ProviderFetchResult(snapshot: snap, detectedPlan: nil, detectedOrgId: nil)
        }
    }

    /// Probes usage directly inside an already-open WebView (used both by the Login Sheet for live verification
    /// and by background refreshes via the persistent offscreen WebView pool).
    func fetchViaLiveWebView(
        accountId: UUID,
        provider: AIProvider,
        sessionMode: BrowserSessionMode = .isolated,
        fallbackPlan: String,
        navigateIfNeeded: Bool
    ) async throws -> ProviderFetchResult {
        if provider == .antigravity {
            let snap = try await fetchAntigravityCLI()
            return ProviderFetchResult(snapshot: snap, detectedPlan: nil, detectedOrgId: nil)
        }
        let webView = WebSessionPool.shared.webView(for: accountId, sessionMode: sessionMode)
        let targetURL = Self.homeURL(for: provider)

        if navigateIfNeeded {
            let currentHost = webView.url?.host?.lowercased() ?? ""
            let desiredHost = targetURL.host?.lowercased() ?? ""
            let isOnTargetHost = currentHost == desiredHost || currentHost.hasSuffix(".\(desiredHost)")
            let isLoginPath = (webView.url?.path.lowercased() ?? "").contains("/login")

            if !isOnTargetHost || isLoginPath || webView.url == nil {
                try await loadAndSettle(webView: webView, url: targetURL)
            } else if webView.isLoading {
                try await waitUntilLoaded(webView: webView, timeoutSeconds: 10)
            }
        }

        // Wait briefly if a Cloudflare JS check page is settling
        for _ in 0..<8 {
            let title = (try? await webView.evaluateJavaScript("document.title") as? String) ?? ""
            if title.localizedCaseInsensitiveContains("just a moment") || title.localizedCaseInsensitiveContains("attention required") {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
            } else {
                break
            }
        }

        switch provider {
        case .claude:
            return try await evalClaudeUsage(in: webView, allowReload: navigateIfNeeded)
        case .chatgpt:
            return try await evalChatGPTUsage(in: webView)
        case .grok:
            return try await evalGrokUsage(in: webView)
        case .gemini:
            return try await evalGeminiUsage(in: webView, fallbackPlan: fallbackPlan)
        case .antigravity:
            let snap = try await fetchAntigravityCLI()
            return ProviderFetchResult(snapshot: snap, detectedPlan: nil, detectedOrgId: nil)
        }
    }

    func clearWebSession(for accountId: UUID) {
        WebSessionPool.shared.clear(accountId: accountId)
    }

    private static func homeURL(for provider: AIProvider) -> URL {
        switch provider {
        case .claude: return URL(string: "https://claude.ai/settings/usage")!
        case .chatgpt: return URL(string: "https://chatgpt.com/")!
        case .gemini: return URL(string: "https://gemini.google.com/app")!
        case .antigravity: return URL(string: "https://antigravity.google/")!
        case .grok: return URL(string: "https://grok.com/")!
        }
    }

    private func loadAndSettle(webView: WKWebView, url: URL) async throws {
        webView.load(URLRequest(url: url))
        try await waitUntilLoaded(webView: webView, timeoutSeconds: 14)
        // Give SPA routers / cookies a brief moment to settle
        try? await Task.sleep(nanoseconds: 600_000_000)
    }

    private func waitUntilLoaded(webView: WKWebView, timeoutSeconds: Double) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        // Wait briefly for navigation to start
        try? await Task.sleep(nanoseconds: 250_000_000)
        while webView.isLoading && Date() < deadline {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    // MARK: - Live WebView JS Evaluators

    private func evalClaudeUsage(in webView: WKWebView, allowReload: Bool = true) async throws -> ProviderFetchResult {
        // 1. Check if Claude's own page already fetched /api/organizations/{id}/usage
        if let captured = await waitForCapturedClaudeUsage(in: webView, maxAgeMs: 45_000, waitSeconds: allowReload ? 4.5 : 0.6) {
            return captured
        }

        // 2. Try direct same-origin fetch using captured orgId or lastActiveOrg cookie + Claude web headers
        let directScript = """
        const res = { href: window.location.href, title: document.title };
        try {
            const cap = window.__aiUsageCapture || {};
            const cookieMatch = document.cookie.match(/(?:^|;\\s*)lastActiveOrg=([^;]+)/);
            const activeOrgCookie = cookieMatch ? decodeURIComponent(cookieMatch[1]) : null;
            const candidateIds = [];
            if (cap.claudeOrgId) candidateIds.push(cap.claudeOrgId);
            if (activeOrgCookie && !candidateIds.includes(activeOrgCookie)) candidateIds.push(activeOrgCookie);

            const headers = {
                'Accept': 'application/json',
                'anthropic-client-platform': 'web_claude_ai'
            };

            if (candidateIds.length === 0) {
                const orgsResp = await fetch('/api/organizations', { credentials: 'include', headers });
                res.orgsStatus = orgsResp.status;
                if (orgsResp.ok) {
                    const orgs = await orgsResp.json();
                    if (Array.isArray(orgs)) {
                        cap.claudeOrgs = orgs;
                        for (const o of orgs) {
                            if (o && o.uuid && !candidateIds.includes(o.uuid)) candidateIds.push(o.uuid);
                        }
                    }
                }
            }

            for (const orgId of candidateIds) {
                const uResp = await fetch('/api/organizations/' + orgId + '/usage', { credentials: 'include', headers });
                res.usageStatus = uResp.status;
                if (uResp.ok) {
                    const usageObj = await uResp.json();
                    let tier = '', caps = [];
                    if (Array.isArray(cap.claudeOrgs)) {
                        const matched = cap.claudeOrgs.find(o => o && o.uuid === orgId);
                        if (matched) {
                            tier = matched.rate_limit_tier || '';
                            caps = matched.capabilities || [];
                        }
                    }
                    res.ok = true;
                    res.orgId = orgId;
                    res.rateLimitTier = tier;
                    res.capabilities = caps;
                    res.usage = usageObj;
                    return JSON.stringify(res);
                }
            }
            res.error = 'http_' + (res.usageStatus || res.orgsStatus || 0);
            return JSON.stringify(res);
        } catch (e) {
            res.error = 'js_exception: ' + String(e);
            return JSON.stringify(res);
        }
        """

        if let raw = try? await evalAsyncJS(directScript, in: webView),
           let data = raw.data(using: .utf8),
           let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (envelope["ok"] as? Bool) == true,
           let usageDict = envelope["usage"] as? [String: Any],
           let usageData = try? JSONSerialization.data(withJSONObject: usageDict) {
            let snapshot = try Self.parseClaudeUsageJSON(usageData)
            let tier = (envelope["rateLimitTier"] as? String) ?? ""
            let caps = (envelope["capabilities"] as? [String]) ?? []
            let plan = Self.inferClaudePlan(rateLimitTier: tier, capabilities: caps)
            let orgId = envelope["orgId"] as? String
            UsageDebugLog.write("Claude direct OK: session=\(snapshot.sessionPercent)% weekly=\(snapshot.weeklyPercent ?? -1)% buckets=\(snapshot.buckets?.count ?? 0)")
            return ProviderFetchResult(snapshot: snapshot, detectedPlan: plan, detectedOrgId: orgId)
        }

        // 3. Reload https://claude.ai/settings/usage so Claude's own SPA fetches fresh usage and our hook captures it!
        if allowReload {
            try await loadAndSettle(webView: webView, url: URL(string: "https://claude.ai/settings/usage")!)
            if let captured = await waitForCapturedClaudeUsage(in: webView, maxAgeMs: 60_000, waitSeconds: 6.0) {
                return captured
            }
        }

        let diagRaw = (try? await webView.evaluateJavaScript("JSON.stringify({ href: window.location.href, title: document.title, hasHook: !!window.__aiUsageHookInstalled })") as? String) ?? "{}"
        UsageDebugLog.write("Claude capture timed out: \(diagRaw)")

        if diagRaw.contains("/login") {
            throw ProviderFetchError.unauthorized("Claude sign-in required. Click Sign In / Verify in Accounts.")
        }
        if diagRaw.localizedCaseInsensitiveContains("just a moment") {
            throw ProviderFetchError.cloudflareBlocked("Cloudflare check active. Click Sign In / Verify in Accounts.")
        }
        throw ProviderFetchError.invalidResponse("Could not read Claude usage yet. Click Sign In / Verify in Accounts.")
    }

    private func waitForCapturedClaudeUsage(in webView: WKWebView, maxAgeMs: Double, waitSeconds: Double) async -> ProviderFetchResult? {
        let deadline = Date().addingTimeInterval(waitSeconds)
        let readScript = """
        (() => {
            const cap = window.__aiUsageCapture;
            if (!cap || !cap.claudeUsage) return null;
            const age = Date.now() - (cap.claudeCapturedAt || 0);
            let tier = '', caps = [];
            if (Array.isArray(cap.claudeOrgs) && cap.claudeOrgId) {
                const m = cap.claudeOrgs.find(o => o && o.uuid === cap.claudeOrgId);
                if (m) {
                    tier = m.rate_limit_tier || '';
                    caps = m.capabilities || [];
                }
            }
            return JSON.stringify({
                age: age,
                orgId: cap.claudeOrgId || '',
                rateLimitTier: tier,
                capabilities: caps,
                usage: cap.claudeUsage
            });
        })()
        """

        while Date() < deadline {
            if let str = try? await webView.evaluateJavaScript(readScript) as? String,
               let data = str.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let age = obj["age"] as? Double, age <= maxAgeMs,
               let usageDict = obj["usage"] as? [String: Any],
               let usageData = try? JSONSerialization.data(withJSONObject: usageDict),
               let snapshot = try? Self.parseClaudeUsageJSON(usageData) {
                let tier = (obj["rateLimitTier"] as? String) ?? ""
                let caps = (obj["capabilities"] as? [String]) ?? []
                let plan = Self.inferClaudePlan(rateLimitTier: tier, capabilities: caps)
                let orgId = obj["orgId"] as? String
                UsageDebugLog.write("Claude captured OK: session=\(snapshot.sessionPercent)% weekly=\(snapshot.weeklyPercent ?? -1)% buckets=\(snapshot.buckets?.count ?? 0) plan=\(plan ?? "-")")
                return ProviderFetchResult(snapshot: snapshot, detectedPlan: plan, detectedOrgId: orgId)
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
        }
        return nil
    }

    private func evalChatGPTUsage(in webView: WKWebView) async throws -> ProviderFetchResult {
        let script = """
        const res = { href: window.location.href, title: document.title };
        try {
            const cap = window.__aiUsageCapture || {};
            if (cap.chatgptUsage && (Date.now() - (cap.chatgptCapturedAt || 0)) < 45000) {
                res.ok = true;
                res.usage = cap.chatgptUsage;
                res.planType = cap.chatgptUsage.plan_type || '';
                return JSON.stringify(res);
            }
            const sessResp = await fetch('/api/auth/session', {
                credentials: 'include',
                headers: { 'Accept': 'application/json' }
            });
            res.sessionStatus = sessResp.status;
            if (!sessResp.ok) {
                res.error = 'session_http_' + sessResp.status;
                return JSON.stringify(res);
            }
            const sess = await sessResp.json();
            if (!sess || !sess.accessToken) {
                res.error = 'not_signed_in';
                return JSON.stringify(res);
            }
            const usageResp = await fetch('/backend-api/wham/usage', {
                credentials: 'include',
                headers: {
                    'Accept': 'application/json',
                    'Authorization': 'Bearer ' + sess.accessToken
                }
            });
            res.usageStatus = usageResp.status;
            if (!usageResp.ok) {
                res.error = 'usage_http_' + usageResp.status;
                return JSON.stringify(res);
            }
            const usageObj = await usageResp.json();
            res.ok = true;
            res.usage = usageObj;
            res.planType = usageObj.plan_type || (sess.account && sess.account.planType) || '';
            return JSON.stringify(res);
        } catch (e) {
            res.error = 'js_exception: ' + String(e);
            return JSON.stringify(res);
        }
        """

        let raw = try await evalAsyncJS(script, in: webView)
        let data = Data(raw.utf8)
        guard let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderFetchError.invalidResponse("Unexpected response from chatgpt.com")
        }

        if (envelope["ok"] as? Bool) == true,
           let usageDict = envelope["usage"] as? [String: Any],
           let usageData = try? JSONSerialization.data(withJSONObject: usageDict) {
            let snapshot = try Self.parseChatGPTUsageJSON(usageData)
            let rawPlan = (envelope["planType"] as? String) ?? ""
            let plan = rawPlan.isEmpty ? nil : rawPlan.capitalized
            UsageDebugLog.write("ChatGPT OK: session=\(snapshot.sessionPercent)% weekly=\(snapshot.weeklyPercent ?? -1)%")
            return ProviderFetchResult(snapshot: snapshot, detectedPlan: plan, detectedOrgId: nil)
        }

        let errCode = (envelope["error"] as? String) ?? "unknown"
        let status = (envelope["usageStatus"] as? Int) ?? (envelope["sessionStatus"] as? Int) ?? 0
        UsageDebugLog.write("ChatGPT error=\(errCode) status=\(status)")
        if errCode == "not_signed_in" || status == 401 {
            throw ProviderFetchError.unauthorized("ChatGPT sign-in required. Click the key icon in Accounts.")
        }
        if status == 429 {
            throw ProviderFetchError.rateLimited(retryAfter: 300)
        }
        throw ProviderFetchError.invalidResponse("ChatGPT fetch failed (\(errCode)).")
    }

    private func evalGrokUsage(in webView: WKWebView) async throws -> ProviderFetchResult {
        let script = """
        const res = { href: window.location.href };
        try {
            const resp = await fetch('/rest/rate-limits', {
                method: 'POST',
                credentials: 'include',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ requestKind: 'DEFAULT', modelName: 'grok-3' })
            });
            res.status = resp.status;
            if (!resp.ok) {
                res.error = 'http_' + resp.status;
                return JSON.stringify(res);
            }
            res.ok = true;
            res.usage = await resp.json();
            return JSON.stringify(res);
        } catch (e) {
            res.error = String(e);
            return JSON.stringify(res);
        }
        """

        let raw = try await evalAsyncJS(script, in: webView)
        let data = Data(raw.utf8)
        guard let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderFetchError.invalidResponse("Unexpected response from grok.com")
        }
        if (envelope["ok"] as? Bool) == true,
           let usageDict = envelope["usage"] as? [String: Any],
           let usageData = try? JSONSerialization.data(withJSONObject: usageDict) {
            let snapshot = try Self.parseGrokUsageJSON(usageData)
            return ProviderFetchResult(snapshot: snapshot, detectedPlan: nil, detectedOrgId: nil)
        }
        let status = envelope["status"] as? Int ?? 0
        if status == 401 || status == 403 {
            throw ProviderFetchError.unauthorized("Grok sign-in required.")
        }
        throw ProviderFetchError.invalidResponse("Grok fetch failed (\(envelope["error"] as? String ?? "unknown")).")
    }

    private func evalGeminiUsage(in webView: WKWebView, fallbackPlan: String) async throws -> ProviderFetchResult {
        let script = """
        const href = window.location.href;
        const signedIn = href.includes('gemini.google.com') && !href.includes('accounts.google.com');
        return JSON.stringify({ signedIn, href });
        """
        let raw = try await evalAsyncJS(script, in: webView)
        let data = Data(raw.utf8)
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (obj["signedIn"] as? Bool) == false {
            throw ProviderFetchError.unauthorized("Gemini sign-in required. Use Local CLI for exact Gemini quota %.")
        }
        let snap = UsageSnapshot(
            sessionPercent: 0,
            sessionResetsAt: Date().addingTimeInterval(24 * 3600),
            sessionWindowHours: 24,
            periodLabel: "Session",
            weeklyPercent: nil,
            weeklyResetsAt: nil,
            todayNormPercent: UsageNormCalculator.todayNormPercent(resetsAt: nil, windowDurationSeconds: 24 * 3600),
            lastUpdated: Date(),
            statusMessage: "Signed in (\(fallbackPlan)). Connect Gemini CLI OAuth for exact quota %."
        )
        return ProviderFetchResult(snapshot: snap, detectedPlan: nil, detectedOrgId: nil)
    }

    private func evalAsyncJS(_ body: String, in webView: WKWebView) async throws -> String {
        do {
            let result = try await webView.callAsyncJavaScript(
                body,
                arguments: [:],
                in: nil,
                contentWorld: .page
            )
            if let str = result as? String {
                return str
            }
            throw ProviderFetchError.invalidResponse("Empty response from browser session.")
        } catch let err as ProviderFetchError {
            throw err
        } catch {
            throw ProviderFetchError.networkError(error.localizedDescription)
        }
    }

    // MARK: - Demo Simulation

    private func simulateDemoRefresh(current: UsageSnapshot, provider: AIProvider) -> UsageSnapshot {
        var next = current
        let delta = Double.random(in: -0.6...1.4)
        var newSession = current.sessionPercent + delta
        if newSession > 96 { newSession = Double.random(in: 8...18) }
        next.sessionPercent = min(99, max(2, newSession.rounded()))

        if let weekly = current.weeklyPercent {
            let weeklyDelta = delta > 0 ? delta * 0.25 : 0
            next.weeklyPercent = min(99, max(2, (weekly + weeklyDelta).rounded()))
        }

        if let resetsAt = current.sessionResetsAt, resetsAt <= Date() {
            next.sessionResetsAt = Date().addingTimeInterval(current.sessionWindowHours * 3600)
            next.sessionPercent = Double.random(in: 4...12).rounded()
        }
        next.lastUpdated = Date()
        return next
    }

    // MARK: - Direct Token / Cookie Fetching

    private func fetchWithCredential(account: AIAccount, credential: PersistenceStore.StoredCredential) async throws -> UsageSnapshot {
        switch account.provider {
        case .claude:
            return try await fetchClaudeDirect(tokenOrCookie: credential.tokenOrCookie, orgId: credential.organizationId)
        case .chatgpt:
            return try await fetchChatGPTDirect(tokenOrCookie: credential.tokenOrCookie)
        case .gemini:
            return try await fetchGeminiDirect(oauthToken: credential.tokenOrCookie)
        case .antigravity:
            return try await fetchAntigravityCLI()
        case .grok:
            return try await fetchGrokDirect(cookie: credential.tokenOrCookie)
        }
    }

    // MARK: - Local CLI Fetching (Explicit User-Initiated Opt-In)

    private func fetchFromLocalCLI(account: AIAccount) async throws -> UsageSnapshot {
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch account.provider {
        case .claude:
            let credURL = home.appendingPathComponent(".claude/.credentials.json")
            guard let data = try? Data(contentsOf: credURL),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let oauth = json["claudeAiOauth"] as? [String: Any],
                  let accessToken = oauth["accessToken"] as? String, !accessToken.isEmpty else {
                throw ProviderFetchError.missingCredentials("Claude CLI credentials not found at ~/.claude/.credentials.json")
            }
            return try await fetchClaudeOAuth(accessToken: accessToken)

        case .chatgpt:
            let authURL = home.appendingPathComponent(".codex/auth.json")
            guard let data = try? Data(contentsOf: authURL),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tokens = json["tokens"] as? [String: Any],
                  let accessToken = tokens["access_token"] as? String, !accessToken.isEmpty else {
                throw ProviderFetchError.missingCredentials("Codex CLI credentials not found at ~/.codex/auth.json")
            }
            return try await fetchChatGPTDirect(tokenOrCookie: "Bearer \(accessToken)")

        case .gemini:
            let credURL = home.appendingPathComponent(".gemini/oauth_creds.json")
            guard let data = try? Data(contentsOf: credURL),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let accessToken = json["access_token"] as? String, !accessToken.isEmpty else {
                throw ProviderFetchError.missingCredentials("Gemini CLI credentials not found at ~/.gemini/oauth_creds.json")
            }
            return try await fetchGeminiDirect(oauthToken: accessToken)

        case .antigravity:
            return try await fetchAntigravityCLI()

        case .grok:
            throw ProviderFetchError.missingCredentials("Grok does not provide a local CLI token. Use Browser Sign-In or Cookie.")
        }
    }

    // MARK: - Antigravity Official CLI (`agy usage --json`)

    private nonisolated static func findAgyExecutable() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "/Applications/Antigravity.app/Contents/Resources/app/bin/agy"
        ]
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        return nil
    }

    private func fetchAntigravityCLI() async throws -> UsageSnapshot {
        guard let agyPath = Self.findAgyExecutable() else {
            throw ProviderFetchError.missingCredentials("Antigravity CLI (agy) not found in ~/.local/bin or /opt/homebrew/bin.")
        }

        let outputData: Data = try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: agyPath)
            process.arguments = ["usage", "--json"]

            var env = ProcessInfo.processInfo.environment
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            env["HOME"] = home
            let extraPaths = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
            env["PATH"] = extraPaths + (env["PATH"].map { ":\($0)" } ?? "")
            process.environment = env

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            try process.run()
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            if process.terminationStatus != 0 && data.isEmpty {
                let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
                let errMsg = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "exit \(process.terminationStatus)"
                throw ProviderFetchError.invalidResponse("agy usage failed: \(errMsg)")
            }
            return data
        }.value

        let snapshot = try Self.parseAntigravityUsageJSON(outputData)
        UsageDebugLog.write("Antigravity CLI OK: session=\(snapshot.sessionPercent)% weekly=\(snapshot.weeklyPercent ?? -1)% buckets=\(snapshot.buckets?.count ?? 0)")
        return snapshot
    }

    nonisolated static func parseAntigravityUsageJSON(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        // agy may emit non-JSON prefix lines if warnings occur; locate the JSON object cleanly
        var jsonData = data
        if let str = String(data: data, encoding: .utf8),
           let braceRange = str.range(of: "{") {
            let trimmed = String(str[braceRange.lowerBound...])
            if let d = trimmed.data(using: .utf8) {
                jsonData = d
            }
        }

        guard let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
              let command = root["command"] as? [String: Any],
              let cmdData = command["data"] as? [String: Any],
              let groups = cmdData["groups"] as? [[String: Any]] else {
            throw ProviderFetchError.invalidResponse("Unexpected JSON output from `agy usage --json`.")
        }

        var fiveHourBuckets: [UsageBucket] = []
        var weeklyBuckets: [UsageBucket] = []

        var primary5hUsed: Double? = nil
        var primary5hReset: Date? = nil
        var primaryWeeklyUsed: Double? = nil
        var primaryWeeklyReset: Date? = nil

        for group in groups {
            let groupName = (group["name"] as? String) ?? ""
            let isThirdParty = groupName.localizedCaseInsensitiveContains("claude") || groupName.localizedCaseInsensitiveContains("gpt")
            guard let buckets = group["buckets"] as? [[String: Any]] else { continue }

            for b in buckets {
                let id = (b["id"] as? String) ?? UUID().uuidString
                let window = ((b["window"] as? String) ?? "").lowercased()
                let remaining = extractDouble(b, key: "remaining_fraction") ?? 1.0
                let usedPct = min(100, max(0, ((1.0 - remaining) * 100.0).rounded()))

                let rawReset = UsageDateParser.parseISO8601(b["reset_time"] as? String)
                // Treat 1970-01-01 epoch placeholder (unused 0% buckets) as nil
                let resetsAt = (rawReset != nil && rawReset!.timeIntervalSince1970 > 1_000_000_000) ? rawReset : nil

                if window == "5h" || id.contains("5h") {
                    let title = isThirdParty ? "5-hour · Claude and GPT" : "5-hour session"
                    let bucket = UsageBucket(
                        id: id,
                        title: title,
                        usedPercent: usedPct,
                        resetsAt: resetsAt,
                        windowDurationSeconds: 5 * 3600
                    )
                    fiveHourBuckets.append(bucket)
                    if !isThirdParty {
                        primary5hUsed = usedPct
                        primary5hReset = resetsAt
                    }
                } else {
                    let title = isThirdParty ? "Weekly · Claude and GPT" : "Weekly · all models"
                    let bucket = UsageBucket(
                        id: id,
                        title: title,
                        usedPercent: usedPct,
                        resetsAt: resetsAt,
                        windowDurationSeconds: 7 * 86400
                    )
                    weeklyBuckets.append(bucket)
                    if !isThirdParty {
                        primaryWeeklyUsed = usedPct
                        primaryWeeklyReset = resetsAt
                    }
                }
            }
        }

        // Order cleanly like screenshot: 5-hour session, 5-hour Claude & GPT, Weekly all models, Weekly Claude & GPT
        let orderedBuckets = fiveHourBuckets + weeklyBuckets
        let sessionPct = primary5hUsed ?? fiveHourBuckets.first?.usedPercent ?? 0
        let sessionReset = primary5hReset ?? fiveHourBuckets.first?.resetsAt
        let weeklyPct = primaryWeeklyUsed ?? weeklyBuckets.first?.usedPercent
        let weeklyReset = primaryWeeklyReset ?? weeklyBuckets.first?.resetsAt

        let norm = UsageNormCalculator.todayNormPercent(
            resetsAt: weeklyReset,
            windowDurationSeconds: 7 * 86400,
            now: now
        )

        return UsageSnapshot(
            sessionPercent: sessionPct,
            sessionResetsAt: sessionReset,
            sessionWindowHours: 5,
            periodLabel: "Session",
            weeklyPercent: weeklyPct,
            weeklyResetsAt: weeklyReset,
            todayNormPercent: norm,
            buckets: orderedBuckets.isEmpty ? nil : orderedBuckets,
            extraUsageSummary: nil,
            lastUpdated: now,
            statusMessage: nil
        )
    }

    // MARK: - Claude API Parsers

    private static func inferClaudePlan(rateLimitTier: String, capabilities: [String]) -> String? {
        let combined = (rateLimitTier + " " + capabilities.joined(separator: " ")).lowercased()
        if combined.contains("max_20x") || combined.contains("20x") { return "Max 20x" }
        if combined.contains("max_5x") || combined.contains("5x") { return "Max 5x" }
        if combined.contains("claude_max") || combined.contains("max") { return "Max" }
        if combined.contains("team") { return "Team" }
        if combined.contains("enterprise") { return "Enterprise" }
        if combined.contains("claude_pro") || combined.contains("pro") { return "Pro" }
        return nil
    }

    private func fetchClaudeOAuth(accessToken: String) async throws -> UsageSnapshot {
        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.httpMethod = "GET"
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15

        let (data, response) = try await performRequest(req)
        try validateHTTP(response, providerName: "Claude")
        return try Self.parseClaudeUsageJSON(data)
    }

    private func fetchClaudeDirect(tokenOrCookie: String, orgId: String?) async throws -> UsageSnapshot {
        let trimmed = tokenOrCookie.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("sk-ant-oat") || trimmed.lowercased().hasPrefix("bearer ") {
            let token = trimmed.replacingOccurrences(of: "Bearer ", with: "", options: .caseInsensitive)
            return try await fetchClaudeOAuth(accessToken: token)
        }

        let cookieHeader = trimmed.contains("sessionKey=") ? trimmed : "sessionKey=\(trimmed)"
        var resolvedOrgId = orgId

        if resolvedOrgId == nil || resolvedOrgId?.isEmpty == true {
            var orgReq = URLRequest(url: URL(string: "https://claude.ai/api/organizations")!)
            orgReq.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            orgReq.setValue(WebSessionPool.safariUserAgent, forHTTPHeaderField: "User-Agent")
            orgReq.setValue("application/json", forHTTPHeaderField: "Accept")
            orgReq.timeoutInterval = 15
            let (orgData, orgResp) = try await performRequest(orgReq)
            try validateHTTP(orgResp, providerName: "Claude")
            if let arr = try? JSONSerialization.jsonObject(with: orgData) as? [[String: Any]] {
                let best = arr.first(where: { ($0["capabilities"] as? [String])?.contains("chat") == true }) ?? arr.first
                resolvedOrgId = best?["uuid"] as? String
            }
        }

        guard let finalOrg = resolvedOrgId else {
            throw ProviderFetchError.invalidResponse("Could not resolve Claude organization ID. Try Browser Sign-In.")
        }

        var usageReq = URLRequest(url: URL(string: "https://claude.ai/api/organizations/\(finalOrg)/usage")!)
        usageReq.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        usageReq.setValue(WebSessionPool.safariUserAgent, forHTTPHeaderField: "User-Agent")
        usageReq.setValue("application/json", forHTTPHeaderField: "Accept")
        usageReq.timeoutInterval = 15

        let (data, resp) = try await performRequest(usageReq)
        try validateHTTP(resp, providerName: "Claude")
        return try Self.parseClaudeUsageJSON(data)
    }

    nonisolated private static func extractDouble(_ dict: [String: Any]?, key: String) -> Double? {
        guard let raw = dict?[key] else { return nil }
        if let num = raw as? NSNumber {
            return num.doubleValue
        }
        if let str = raw as? String, let val = Double(str) {
            return val
        }
        return nil
    }

    nonisolated private static func normalizePercent(_ value: Double) -> Double {
        // Claude API returns 0..100 (e.g. 42.0), but safeguard against 0..1 decimal formats
        let pct = (value > 0 && value < 1.0) ? value * 100.0 : value
        return min(100, max(0, pct))
    }

    nonisolated static func parseClaudeUsageJSON(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderFetchError.invalidResponse("Invalid JSON from Claude usage endpoint.")
        }

        let fiveHour = json["five_hour"] as? [String: Any]
        let sevenDay = (json["seven_day"] as? [String: Any])
            ?? (json["seven_day_sonnet"] as? [String: Any])
            ?? (json["seven_day_opus"] as? [String: Any])

        let rawFiveHour = extractDouble(fiveHour, key: "utilization")
        let hasFiveHour = rawFiveHour != nil
        let fiveHourResetsAt = UsageDateParser.parseISO8601(fiveHour?["resets_at"] as? String)

        let rawWeekly = extractDouble(sevenDay, key: "utilization")
        let weeklyPct = rawWeekly.map { normalizePercent($0) }
        let weeklyResetsAt = UsageDateParser.parseISO8601(sevenDay?["resets_at"] as? String)

        // When a verified Claude Max/Ultra plan has no 5-hour session limit, promote weekly as primary!
        let sessionPct = hasFiveHour ? normalizePercent(rawFiveHour!) : (weeklyPct ?? 0)
        let sessionResetsAt = hasFiveHour ? fiveHourResetsAt : weeklyResetsAt
        let periodLabel = hasFiveHour ? "Session" : "Weekly"
        let sessionWindowHours: Double = hasFiveHour ? 5 : 168

        // Build full per-window / per-model buckets (5-hour session, Weekly all models, Fable, Sonnet, Opus, etc.)
        var buckets: [UsageBucket] = []

        if let util = rawFiveHour {
            buckets.append(UsageBucket(
                id: "five_hour",
                title: "5-hour session",
                usedPercent: normalizePercent(util),
                resetsAt: fiveHourResetsAt,
                windowDurationSeconds: 5 * 3600
            ))
        }

        if let sd = json["seven_day"] as? [String: Any], let util = extractDouble(sd, key: "utilization") {
            buckets.append(UsageBucket(
                id: "seven_day",
                title: "Weekly · all models",
                usedPercent: normalizePercent(util),
                resetsAt: UsageDateParser.parseISO8601(sd["resets_at"] as? String),
                windowDurationSeconds: 7 * 86400
            ))
        }

        // Include all additional model/app buckets returned by Claude (including iguana_necktie -> Weekly · Fable!)
        let skipKeys: Set<String> = ["five_hour", "seven_day", "extra_usage"]
        let friendlyTitles: [String: String] = [
            "iguana_necktie": "Weekly · Fable",
            "seven_day_fable": "Weekly · Fable",
            "seven_day_sonnet": "Weekly · Sonnet",
            "seven_day_opus": "Weekly · Opus",
            "seven_day_cowork": "Weekly · Cowork",
            "seven_day_oauth_apps": "Weekly · OAuth apps"
        ]
        for key in json.keys.sorted() where !skipKeys.contains(key) {
            guard let dict = json[key] as? [String: Any],
                  let util = extractDouble(dict, key: "utilization") else { continue }
            let isFiveHour = key.hasPrefix("five_hour")
            let title: String
            if let mapped = friendlyTitles[key] {
                title = mapped
            } else {
                let suffix = key
                    .replacingOccurrences(of: "seven_day_", with: "")
                    .replacingOccurrences(of: "five_hour_", with: "")
                    .replacingOccurrences(of: "_", with: " ")
                    .capitalized
                title = isFiveHour ? "5-hour · \(suffix)" : "Weekly · \(suffix)"
            }
            buckets.append(UsageBucket(
                id: key,
                title: title,
                usedPercent: normalizePercent(util),
                resetsAt: UsageDateParser.parseISO8601(dict["resets_at"] as? String),
                windowDurationSeconds: isFiveHour ? 5 * 3600 : 7 * 86400
            ))
        }

        var extraSummary: String? = nil
        if let extra = json["extra_usage"] as? [String: Any] {
            let enabled = (extra["is_enabled"] as? Bool) ?? false
            if !enabled {
                extraSummary = "Extra usage off"
            } else if let used = extractDouble(extra, key: "used_credits"),
                      let limit = extractDouble(extra, key: "monthly_limit"), limit > 0 {
                extraSummary = String(format: "Extra usage: $%.2f / $%.0f", used / 100.0, limit / 100.0)
            } else {
                extraSummary = "Extra usage on"
            }
        }

        let norm = UsageNormCalculator.todayNormPercent(
            resetsAt: weeklyResetsAt,
            windowDurationSeconds: 7 * 86400,
            now: now
        )

        return UsageSnapshot(
            sessionPercent: sessionPct,
            sessionResetsAt: sessionResetsAt,
            sessionWindowHours: sessionWindowHours,
            periodLabel: periodLabel,
            weeklyPercent: weeklyPct,
            weeklyResetsAt: weeklyResetsAt,
            todayNormPercent: norm,
            buckets: buckets.isEmpty ? nil : buckets,
            extraUsageSummary: extraSummary,
            lastUpdated: now,
            statusMessage: nil
        )
    }

    // MARK: - ChatGPT API Parsers

    private func fetchChatGPTDirect(tokenOrCookie: String) async throws -> UsageSnapshot {
        let trimmed = tokenOrCookie.trimmingCharacters(in: .whitespacesAndNewlines)
        var accessToken: String

        if trimmed.lowercased().hasPrefix("bearer ") || trimmed.hasPrefix("eyJ") {
            accessToken = trimmed.replacingOccurrences(of: "Bearer ", with: "", options: .caseInsensitive)
        } else {
            var sessionReq = URLRequest(url: URL(string: "https://chatgpt.com/api/auth/session")!)
            let cookieHeader = trimmed.contains("=") ? trimmed : "__Secure-next-auth.session-token=\(trimmed)"
            sessionReq.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
            sessionReq.setValue(WebSessionPool.safariUserAgent, forHTTPHeaderField: "User-Agent")
            sessionReq.setValue("application/json", forHTTPHeaderField: "Accept")
            sessionReq.timeoutInterval = 15

            let (sessionData, sessionResp) = try await performRequest(sessionReq)
            try validateHTTP(sessionResp, providerName: "ChatGPT")
            guard let json = try? JSONSerialization.jsonObject(with: sessionData) as? [String: Any],
                  let token = json["accessToken"] as? String, !token.isEmpty else {
                throw ProviderFetchError.unauthorized("ChatGPT session expired. Please sign in again.")
            }
            accessToken = token
        }

        var req = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        req.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        req.setValue(WebSessionPool.safariUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15

        let (data, resp) = try await performRequest(req)
        try validateHTTP(resp, providerName: "ChatGPT")
        return try Self.parseChatGPTUsageJSON(data)
    }

    nonisolated static func parseChatGPTUsageJSON(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderFetchError.invalidResponse("Invalid JSON from ChatGPT usage endpoint.")
        }
        let rateLimit = json["rate_limit"] as? [String: Any]
        let primary = rateLimit?["primary_window"] as? [String: Any]
        let secondary = rateLimit?["secondary_window"] as? [String: Any]

        let sessionPct = normalizePercent(extractDouble(primary, key: "used_percent") ?? 0)
        let sessionResetTs = extractDouble(primary, key: "reset_at") ?? 0
        let sessionResetsAt = sessionResetTs > 0 ? Date(timeIntervalSince1970: sessionResetTs) : nil
        let primaryWindowSec = extractDouble(primary, key: "limit_window_seconds") ?? (5 * 3600)

        let weeklyPct = extractDouble(secondary, key: "used_percent").map { normalizePercent($0) }
        let weeklyResetTs = extractDouble(secondary, key: "reset_at") ?? 0
        let weeklyResetsAt = weeklyResetTs > 0 ? Date(timeIntervalSince1970: weeklyResetTs) : nil
        let secondaryWindowSec = extractDouble(secondary, key: "limit_window_seconds") ?? (7 * 86400)

        var buckets: [UsageBucket] = []
        if primary != nil {
            buckets.append(UsageBucket(
                id: "primary",
                title: "5-hour session",
                usedPercent: sessionPct,
                resetsAt: sessionResetsAt,
                windowDurationSeconds: primaryWindowSec
            ))
        }
        if let weeklyPct {
            buckets.append(UsageBucket(
                id: "secondary",
                title: "Weekly · all models",
                usedPercent: weeklyPct,
                resetsAt: weeklyResetsAt,
                windowDurationSeconds: secondaryWindowSec
            ))
        }
        if let codeReview = json["code_review_rate_limit"] as? [String: Any],
           let crPrimary = codeReview["primary_window"] as? [String: Any],
           let crUsed = extractDouble(crPrimary, key: "used_percent") {
            let crResetTs = extractDouble(crPrimary, key: "reset_at") ?? 0
            buckets.append(UsageBucket(
                id: "code_review",
                title: "Code review",
                usedPercent: normalizePercent(crUsed),
                resetsAt: crResetTs > 0 ? Date(timeIntervalSince1970: crResetTs) : nil,
                windowDurationSeconds: extractDouble(crPrimary, key: "limit_window_seconds") ?? (7 * 86400)
            ))
        }

        let norm = UsageNormCalculator.todayNormPercent(
            resetsAt: weeklyResetsAt,
            windowDurationSeconds: secondaryWindowSec,
            now: now
        )

        return UsageSnapshot(
            sessionPercent: sessionPct,
            sessionResetsAt: sessionResetsAt,
            sessionWindowHours: primaryWindowSec / 3600,
            periodLabel: "Session",
            weeklyPercent: weeklyPct,
            weeklyResetsAt: weeklyResetsAt,
            todayNormPercent: norm,
            buckets: buckets.isEmpty ? nil : buckets,
            extraUsageSummary: nil,
            lastUpdated: now,
            statusMessage: nil
        )
    }

    // MARK: - Gemini API Parsers

    private func fetchGeminiDirect(oauthToken: String) async throws -> UsageSnapshot {
        let token = oauthToken
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "Bearer ", with: "", options: .caseInsensitive)

        var req = URLRequest(url: URL(string: "https://cloudcode-pa.googleapis.com/v1internal:retrieveUserQuota")!)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = "{}".data(using: .utf8)
        req.timeoutInterval = 15

        let (data, resp) = try await performRequest(req)
        try validateHTTP(resp, providerName: "Gemini")
        return try Self.parseGeminiQuotaJSON(data)
    }

    nonisolated static func parseGeminiQuotaJSON(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let buckets = json["buckets"] as? [[String: Any]] else {
            throw ProviderFetchError.invalidResponse("Unexpected response from Gemini quota endpoint.")
        }

        var highestUsed: Double = 0
        var earliestReset: Date?
        var parsedBuckets: [UsageBucket] = []

        for (idx, bucket) in buckets.enumerated() {
            if let remaining = extractDouble(bucket, key: "remainingFraction") {
                let used = min(100, max(0, ((1.0 - remaining) * 100.0).rounded()))
                let resetDate = UsageDateParser.parseISO8601(bucket["resetTime"] as? String)
                let modelId = (bucket["modelId"] as? String) ?? "Model \(idx + 1)"
                parsedBuckets.append(UsageBucket(
                    id: modelId,
                    title: modelId.replacingOccurrences(of: "-", with: " ").capitalized,
                    usedPercent: used,
                    resetsAt: resetDate,
                    windowDurationSeconds: 24 * 3600
                ))
                if used >= highestUsed {
                    highestUsed = used
                    earliestReset = resetDate
                }
            }
        }

        let norm = UsageNormCalculator.todayNormPercent(
            resetsAt: earliestReset,
            windowDurationSeconds: 24 * 3600,
            now: now
        )

        return UsageSnapshot(
            sessionPercent: min(100, max(0, highestUsed.rounded())),
            sessionResetsAt: earliestReset,
            sessionWindowHours: 24,
            periodLabel: "Session",
            weeklyPercent: nil,
            weeklyResetsAt: nil,
            todayNormPercent: norm,
            buckets: parsedBuckets.isEmpty ? nil : parsedBuckets,
            extraUsageSummary: nil,
            lastUpdated: now,
            statusMessage: nil
        )
    }

    // MARK: - Grok API Parser

    private func fetchGrokDirect(cookie: String) async throws -> UsageSnapshot {
        var req = URLRequest(url: URL(string: "https://grok.com/rest/rate-limits")!)
        req.httpMethod = "POST"
        req.setValue(cookie, forHTTPHeaderField: "Cookie")
        req.setValue(WebSessionPool.safariUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = #"{"requestKind":"DEFAULT","modelName":"grok-3"}"#.data(using: .utf8)
        req.timeoutInterval = 15

        let (data, resp) = try await performRequest(req)
        try validateHTTP(resp, providerName: "Grok")
        return try Self.parseGrokUsageJSON(data)
    }

    nonisolated static func parseGrokUsageJSON(_ data: Data, now: Date = Date()) throws -> UsageSnapshot {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ProviderFetchError.invalidResponse("Invalid JSON from Grok endpoint.")
        }
        let total = extractDouble(json, key: "totalQueries") ?? 100
        let remaining = extractDouble(json, key: "remainingQueries") ?? total
        let usedPct = total > 0 ? ((total - remaining) / total) * 100.0 : 0
        let windowSec = extractDouble(json, key: "windowSizeSeconds") ?? 7200
        let resetsAt = now.addingTimeInterval(windowSec)

        return UsageSnapshot(
            sessionPercent: min(100, max(0, usedPct.rounded())),
            sessionResetsAt: resetsAt,
            sessionWindowHours: windowSec / 3600,
            periodLabel: windowSec >= 86400 * 7 ? "Monthly" : "Session",
            weeklyPercent: nil,
            weeklyResetsAt: nil,
            todayNormPercent: UsageNormCalculator.todayNormPercent(resetsAt: resetsAt, windowDurationSeconds: windowSec, now: now),
            lastUpdated: now,
            statusMessage: nil
        )
    }

    // MARK: - HTTP Helpers

    private func performRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch {
            throw ProviderFetchError.networkError(error.localizedDescription)
        }
    }

    private func validateHTTP(_ response: URLResponse, providerName: String) throws {
        guard let http = response as? HTTPURLResponse else { return }
        switch http.statusCode {
        case 200...299:
            return
        case 401, 403:
            throw ProviderFetchError.unauthorized("\(providerName) session expired (HTTP \(http.statusCode)). Sign in again.")
        case 429:
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap(Double.init) ?? 300
            throw ProviderFetchError.rateLimited(retryAfter: max(60, retry))
        default:
            throw ProviderFetchError.invalidResponse("\(providerName) returned HTTP \(http.statusCode).")
        }
    }
}

// MARK: - Notification Helper

@MainActor
final class UsageNotificationManager {
    static let shared = UsageNotificationManager()
    private var hasRequestedAuth = false

    func requestAuthorizationIfNeeded() {
        guard !hasRequestedAuth else { return }
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        hasRequestedAuth = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func sendNotification(title: String, body: String) {
        guard Bundle.main.bundleURL.pathExtension == "app" else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request)
    }
}
