import SwiftUI
import WebKit
import AppKit

/// Hosts the account's persistent `WKWebView` from `WebSessionPool` inside a SwiftUI view.
/// When dismissed, `WebSessionPool.shared.park(accountId:)` moves the exact same WebView
/// (with all cookies & Cloudflare clearance intact) back to the hidden offscreen window.
struct PooledWebViewContainer: NSViewRepresentable {
    let accountId: UUID
    let sessionMode: BrowserSessionMode
    let initialURL: URL

    func makeNSView(context: Context) -> NSView {
        let container = NSView(frame: .zero)
        let webView = WebSessionPool.shared.webView(for: accountId, sessionMode: sessionMode)
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        if webView.url == nil || webView.url?.host != initialURL.host {
            webView.load(URLRequest(url: initialURL))
        }
        return container
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    static func dismantleNSView(_ nsView: NSView, coordinator: ()) {
        for sub in nsView.subviews {
            if sub is WKWebView {
                sub.removeFromSuperview()
            }
        }
    }
}

struct WebLoginSheetView: View {
    let accountId: UUID
    let provider: AIProvider
    let sessionMode: BrowserSessionMode
    let label: String
    let fallbackPlan: String
    let onFinish: (ProviderFetchResult?) -> Void
    let onCancel: () -> Void

    @State private var fetchedResult: ProviderFetchResult? = nil
    @State private var statusText: String = "Sign in below — usage will be detected automatically."
    @State private var isChecking: Bool = false
    @State private var pollTask: Task<Void, Never>? = nil

    var body: some View {
        VStack(spacing: 0) {
            // Top Toolbar
            HStack(spacing: 10) {
                ProviderIconView(provider: provider, size: 24)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Sign in to \(provider.displayName)\(label.isEmpty ? "" : " (\(label))")")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(sessionMode == .shared ? "Shared Session" : "Isolated")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                    }
                    HStack(spacing: 6) {
                        if let res = fetchedResult {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(Color(red: 0.42, green: 0.90, blue: 0.62))
                                .font(.system(size: 11))
                            Text(verifiedSummary(res))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(Color(red: 0.42, green: 0.90, blue: 0.62))
                        } else {
                            if isChecking {
                                ProgressView()
                                    .controlSize(.mini)
                            }
                            Text(statusText)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()

                Button {
                    Task { await probeLiveUsage(manual: true) }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.clockwise")
                        Text("Check Now")
                    }
                    .font(.system(size: 11.5, weight: .medium))
                }
                .disabled(isChecking)

                Button("Cancel") {
                    stopPolling()
                    WebSessionPool.shared.park(accountId: accountId)
                    onCancel()
                }
                .keyboardShortcut(.cancelAction)

                Button(fetchedResult != nil ? "Save & Close" : "Done") {
                    Task {
                        if fetchedResult == nil {
                            await probeLiveUsage(manual: true)
                        }
                        stopPolling()
                        let result = fetchedResult
                        WebSessionPool.shared.park(accountId: accountId)
                        onFinish(result)
                    }
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)

            Divider()

            PooledWebViewContainer(accountId: accountId, sessionMode: sessionMode, initialURL: provider.loginURL)
                .frame(minWidth: 780, minHeight: 560)
        }
        .frame(width: 860, height: 660)
        .onAppear {
            startLivePolling()
        }
        .onDisappear {
            stopPolling()
            WebSessionPool.shared.park(accountId: accountId)
        }
    }

    private func verifiedSummary(_ result: ProviderFetchResult) -> String {
        var parts = ["Connected! Session \(Int(round(result.snapshot.sessionPercent)))%"]
        if let weekly = result.snapshot.weeklyPercent {
            parts.append("Weekly \(Int(round(weekly)))%")
        }
        if let plan = result.detectedPlan {
            parts.append(plan)
        }
        return parts.joined(separator: " · ")
    }

    private func startLivePolling() {
        stopPolling()
        pollTask = Task {
            // Wait a moment for initial page load
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            while !Task.isCancelled {
                await probeLiveUsage(manual: false)
                if fetchedResult != nil {
                    // Keep checking less frequently once verified
                    try? await Task.sleep(nanoseconds: 6_000_000_000)
                } else {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                }
            }
        }
    }

    private func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }

    private func probeLiveUsage(manual: Bool) async {
        let webView = WebSessionPool.shared.webView(for: accountId, sessionMode: sessionMode)
        guard let host = webView.url?.host?.lowercased(),
              let targetHost = provider.loginURL.host?.lowercased(),
              host == targetHost || host.hasSuffix(".\(targetHost)") else {
            if manual {
                statusText = "Waiting for \(provider.displayName) page to finish loading…"
            }
            return
        }

        // Skip auto-probe while still clearly on /login page (unless manual click)
        let path = webView.url?.path.lowercased() ?? ""
        if !manual && (path.contains("/login") || path.contains("/auth")) {
            return
        }

        isChecking = true
        defer { isChecking = false }

        do {
            let result = try await ProviderFetcher.shared.fetchViaLiveWebView(
                accountId: accountId,
                provider: provider,
                sessionMode: sessionMode,
                fallbackPlan: fallbackPlan,
                navigateIfNeeded: false
            )
            fetchedResult = result
            statusText = verifiedSummary(result)
        } catch {
            if manual {
                statusText = error.localizedDescription
            }
        }
    }
}
