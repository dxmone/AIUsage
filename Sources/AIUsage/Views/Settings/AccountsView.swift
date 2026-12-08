import SwiftUI

struct AccountsView: View {
    @ObservedObject var appState: AppState
    @State private var showingConnectSheet = false
    @State private var editingAccount: AIAccount? = nil
    @State private var webLoginAccount: AIAccount? = nil

    private var accent: Color { appState.settings.accent.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Accounts")
                    .font(.system(size: 26, weight: .bold))
                Text("\(appState.accounts.count) \(appState.accounts.count == 1 ? "service" : "services") connected")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            if appState.accounts.isEmpty {
                SettingsCard {
                    VStack(spacing: 10) {
                        AppGaugeIconView(size: 42)
                        Text("No subscriptions connected yet")
                            .font(.system(size: 14.5, weight: .semibold))
                        Text("Connect multiple Claude, ChatGPT, Gemini, or Grok accounts to monitor all of your usage limits side by side.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 380)
                    }
                    .padding(28)
                    .frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: 12) {
                    ForEach(appState.accounts) { account in
                        AccountSettingsRowCard(
                            account: account,
                            appState: appState,
                            accent: accent,
                            onEdit: { editingAccount = account },
                            onReSignIn: { webLoginAccount = account },
                            onRefresh: { Task { await appState.refreshAccount(id: account.id) } },
                            onDelete: { appState.deleteAccount(id: account.id) }
                        )
                    }
                }
            }

            // Bottom Action Bar (Screenshot 6)
            HStack(spacing: 12) {
                Button {
                    showingConnectSheet = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "plus")
                            .font(.system(size: 12, weight: .bold))
                        Text("Connect a service")
                    }
                }
                .buttonStyle(AccentPillButtonStyle(accent: accent))

                if appState.hasDemoAccounts {
                    Button {
                        appState.removeDemoData()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Remove demo data")
                        }
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                } else {
                    Button {
                        appState.loadDemoData()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Load demo data")
                        }
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                }

                Spacer()
            }
            .padding(.top, 4)
        }
        .sheet(isPresented: $showingConnectSheet) {
            ConnectServiceSheet(appState: appState)
        }
        .sheet(item: $editingAccount) { account in
            EditAccountSheet(account: account, appState: appState)
        }
        .sheet(item: $webLoginAccount) { account in
            WebLoginSheetView(
                accountId: account.id,
                provider: account.provider,
                sessionMode: account.effectiveBrowserSessionMode,
                label: account.label,
                fallbackPlan: account.planName,
                onFinish: { result in
                    let id = account.id
                    webLoginAccount = nil
                    if let result {
                        appState.applyFetchedResult(result, for: id)
                    } else {
                        Task { await appState.refreshAccount(id: id) }
                    }
                },
                onCancel: { webLoginAccount = nil }
            )
        }
    }
}

// MARK: - Individual Account Card (Matches Screenshot 6)

private struct AccountSettingsRowCard: View {
    let account: AIAccount
    @ObservedObject var appState: AppState
    let accent: Color
    let onEdit: () -> Void
    let onReSignIn: () -> Void
    let onRefresh: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        SettingsCard {
            VStack(spacing: 0) {
                // Top Row: Icon, Name, Plan + Updated, Mini Gauge + %, Refresh, Trash
                HStack(spacing: 14) {
                    ProviderIconView(provider: account.provider, size: 38)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 7) {
                            Text(account.displayTitle)
                                .font(.system(size: 15, weight: .bold))

                            if !account.label.isEmpty {
                                Text(account.label)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(accent)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(accent.opacity(0.15)))
                            }

                            if account.isDemo {
                                Text("Demo")
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(spacing: 5) {
                            Text("\(account.planName) · \(account.authMethod.rawValue) · Updated \(RelativeTimeFormatter.string(from: account.usage.lastUpdated, now: appState.nowTick))")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        MiniPillGauge(
                            provider: account.provider,
                            percent: account.usage.displayPercent(for: account.dialShows),
                            weeklyPercent: account.usage.hasSessionWindow ? account.usage.weeklyPercent : nil,
                            weeklyRingStyle: appState.settings.weeklyRingStyle,
                            accent: accent,
                            diameter: 26
                        )
                        Text("\(Int(round(account.usage.displayPercent(for: account.dialShows))))%")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .frame(minWidth: 36, alignment: .trailing)
                    }

                    HStack(spacing: 6) {
                        if account.authMethod == .webSession {
                            Button(action: onReSignIn) {
                                Image(systemName: "person.badge.key")
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(Color.primary.opacity(0.06)))
                            }
                            .buttonStyle(.plain)
                            .help("Sign in again in isolated browser")
                        }

                        Button(action: onEdit) {
                            Image(systemName: "pencil")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("Edit account")

                        Button(action: onRefresh) {
                            Image(systemName: "arrow.clockwise")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("Refresh usage")

                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                                .frame(width: 28, height: 28)
                                .background(Circle().fill(Color.primary.opacity(0.06)))
                        }
                        .buttonStyle(.plain)
                        .help("Remove account")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                if let err = account.lastError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(UsageColorStyle.amber)
                        Text(err)
                            .font(.system(size: 11.5))
                            .foregroundStyle(UsageColorStyle.amber)
                        Spacer()
                        if account.authMethod == .webSession {
                            Button("Sign In / Verify") {
                                onReSignIn()
                            }
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(accent.opacity(0.16)))
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 10)
                }

                SettingsDivider()

                // Bottom Row: "In the pill" toggle + "Dial shows" picker
                HStack {
                    HStack(spacing: 10) {
                        Text("In the pill")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Toggle("", isOn: Binding(
                            get: { account.showInPill },
                            set: { appState.toggleShowInPill(for: account.id, show: $0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .tint(accent)
                    }

                    Spacer()

                    HStack(spacing: 10) {
                        Text("Dial shows")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)

                        Picker("", selection: Binding(
                            get: { account.dialShows },
                            set: { appState.updateDialMode(for: account.id, mode: $0) }
                        )) {
                            ForEach(DialDisplayMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 120)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 11)
            }
        }
    }
}

// MARK: - Connect a Service Sheet (Multi-Account Claude, ChatGPT, Gemini, Antigravity, Grok)

struct ConnectServiceSheet: View {
    @ObservedObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var selectedProvider: AIProvider = .antigravity
    @State private var accountLabel: String = ""
    @State private var selectedPlan: String = "Pro"
    @State private var authMethod: AuthMethod = .localCLI
    @State private var browserSessionMode: BrowserSessionMode = .shared
    @State private var credentialText: String = ""
    @State private var organizationId: String = ""
    @State private var pendingAccountId: UUID = UUID()
    @State private var showingBrowserLogin = false

    private var accent: Color { appState.settings.accent.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text("Connect an AI Subscription")
                    .font(.system(size: 18, weight: .bold))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            // Provider Grid
            VStack(alignment: .leading, spacing: 8) {
                Text("PROVIDER")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    ForEach(AIProvider.allCases) { provider in
                        let isSelected = selectedProvider == provider
                        Button {
                            selectedProvider = provider
                            selectedPlan = provider.defaultPlans.first ?? "Pro"
                            authMethod = provider.defaultAuthMethod
                            // Default to isolated if the user already has an account of this provider
                            let alreadyHasProvider = appState.accounts.contains { $0.provider == provider && !$0.isDemo }
                            browserSessionMode = alreadyHasProvider ? .isolated : .shared
                        } label: {
                            VStack(spacing: 6) {
                                ProviderIconView(provider: provider, size: 30)
                                Text(provider.shortName)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(isSelected ? accent.opacity(0.16) : Color.primary.opacity(0.05))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(isSelected ? accent : Color.clear, lineWidth: 1.5)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            // Multi-account Label + Plan
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    Text("ACCOUNT LABEL (FOR MULTIPLE SUBSCRIPTIONS)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. Work, Personal, This Mac…", text: $accountLabel)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("PLAN")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $selectedPlan) {
                        ForEach(selectedProvider.defaultPlans, id: \.self) { plan in
                            Text(plan).tag(plan)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
            }

            // Connection Method
            VStack(alignment: .leading, spacing: 8) {
                Text("CONNECTION METHOD")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)

                Picker("", selection: $authMethod) {
                    ForEach(AuthMethod.allCases) { method in
                        Text(method.rawValue).tag(method)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                methodDetailsBox
            }

            Spacer(minLength: 4)

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()

                if authMethod == .webSession && selectedProvider != .antigravity {
                    Button {
                        pendingAccountId = UUID()
                        showingBrowserLogin = true
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "safari")
                            Text(browserSessionMode == .shared ? "Open Shared Browser Session" : "Open Isolated Sign-In")
                        }
                    }
                    .buttonStyle(AccentPillButtonStyle(accent: accent))
                } else {
                    Button("Add Account") {
                        let cred: PersistenceStore.StoredCredential? = (authMethod == .tokenOrCookie && !credentialText.isEmpty)
                            ? PersistenceStore.StoredCredential(
                                tokenOrCookie: credentialText,
                                organizationId: organizationId.isEmpty ? nil : organizationId,
                                extraHeader: nil
                            )
                            : nil

                        _ = appState.addAccount(
                            provider: selectedProvider,
                            label: accountLabel,
                            planName: selectedPlan,
                            authMethod: selectedProvider == .antigravity && authMethod == .webSession ? .localCLI : authMethod,
                            browserSessionMode: browserSessionMode,
                            credential: cred
                        )
                        dismiss()
                    }
                    .buttonStyle(AccentPillButtonStyle(accent: accent))
                    .disabled(authMethod == .tokenOrCookie && credentialText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .padding(22)
        .frame(width: 560, height: 500)
        .sheet(isPresented: $showingBrowserLogin) {
            WebLoginSheetView(
                accountId: pendingAccountId,
                provider: selectedProvider,
                sessionMode: browserSessionMode,
                label: accountLabel,
                fallbackPlan: selectedPlan,
                onFinish: { result in
                    showingBrowserLogin = false
                    let added = appState.addAccount(
                        provider: selectedProvider,
                        label: accountLabel,
                        planName: result?.detectedPlan ?? selectedPlan,
                        authMethod: .webSession,
                        browserSessionMode: browserSessionMode,
                        initialUsage: result?.snapshot,
                        id: pendingAccountId
                    )
                    if let result {
                        appState.applyFetchedResult(result, for: added.id)
                    }
                    dismiss()
                },
                onCancel: {
                    showingBrowserLogin = false
                }
            )
        }
    }

    @ViewBuilder
    private var methodDetailsBox: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch authMethod {
            case .webSession:
                if selectedProvider == .antigravity {
                    Label(
                        "Antigravity reads your real quota directly via your signed-in local `agy usage --json` CLI — click Add Account to connect immediately.",
                        systemImage: "terminal"
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                } else {
                    HStack {
                        Text("Browser Session")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer()
                        Picker("", selection: $browserSessionMode) {
                            ForEach(BrowserSessionMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 280)
                    }

                    if browserSessionMode == .shared {
                        Label(
                            "Uses the standard shared browser session (not private/incognito). If you are already signed in to \(selectedProvider.shortName), your existing session is reused automatically.",
                            systemImage: "globe"
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    } else {
                        Label(
                            "Opens a dedicated isolated container just for this account so you can stay signed into multiple \(selectedProvider.shortName) accounts at the same time.",
                            systemImage: "lock.shield"
                        )
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }
                }

            case .tokenOrCookie:
                Text(credentialPlaceholderHint)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                SecureField("Paste session cookie or OAuth bearer token…", text: $credentialText)
                    .textFieldStyle(.roundedBorder)
                if selectedProvider == .claude {
                    TextField("Organization UUID (optional — auto-detected)", text: $organizationId)
                        .textFieldStyle(.roundedBorder)
                }

            case .localCLI:
                Label(localCLIHint, systemImage: "terminal")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)

            case .demo:
                Label(
                    "Adds a simulated \(selectedProvider.shortName) subscription with sample 14-day history so you can test multi-account layouts.",
                    systemImage: "sparkles"
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }

    private var credentialPlaceholderHint: String {
        switch selectedProvider {
        case .claude: return "Paste your Claude sessionKey cookie or Claude Code OAuth token (stored in macOS Keychain)."
        case .chatgpt: return "Paste your ChatGPT session token or Bearer accessToken (stored in macOS Keychain)."
        case .gemini: return "Paste your Google OAuth access token for Gemini quota retrieval (stored in macOS Keychain)."
        case .antigravity: return "Antigravity uses your signed-in local `agy` CLI directly — no manual token needed."
        case .grok: return "Paste your grok.com Cookie header (stored in macOS Keychain)."
        }
    }

    private var localCLIHint: String {
        switch selectedProvider {
        case .claude: return "Reads your existing Claude Code login from ~/.claude/.credentials.json."
        case .chatgpt: return "Reads your existing Codex CLI login from ~/.codex/auth.json."
        case .gemini: return "Reads your existing Gemini CLI OAuth token from ~/.gemini/oauth_creds.json."
        case .antigravity: return "Uses the official Antigravity CLI (`agy usage --json`) to fetch live 5-hour & weekly quotas for Gemini and Claude/GPT models."
        case .grok: return "Grok does not use a local CLI token. Switch to Browser Sign-In or Cookie/Token."
        }
    }
}

// MARK: - Edit Account Sheet

struct EditAccountSheet: View {
    let account: AIAccount
    @ObservedObject var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var label: String
    @State private var planName: String
    @State private var dialShows: DialDisplayMode
    @State private var browserSessionMode: BrowserSessionMode
    @State private var newToken: String = ""

    init(account: AIAccount, appState: AppState) {
        self.account = account
        self.appState = appState
        _label = State(initialValue: account.label)
        _planName = State(initialValue: account.planName)
        _dialShows = State(initialValue: account.dialShows)
        _browserSessionMode = State(initialValue: account.effectiveBrowserSessionMode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                ProviderIconView(provider: account.provider, size: 28)
                Text("Edit \(account.provider.displayName)")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("ACCOUNT LABEL")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                TextField("Work, Personal, Team…", text: $label)
                    .textFieldStyle(.roundedBorder)
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("SUBSCRIPTION PLAN")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Picker("", selection: $planName) {
                    ForEach(account.provider.defaultPlans, id: \.self) { plan in
                        Text(plan).tag(plan)
                    }
                }
                .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("DIAL DISPLAY")
                    .font(.system(size: 10.5, weight: .bold))
                    .foregroundStyle(.secondary)
                Picker("", selection: $dialShows) {
                    ForEach(DialDisplayMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            if account.authMethod == .webSession && account.provider != .antigravity {
                VStack(alignment: .leading, spacing: 5) {
                    Text("BROWSER SESSION")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    Picker("", selection: $browserSessionMode) {
                        ForEach(BrowserSessionMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }
            }

            if account.authMethod == .tokenOrCookie {
                VStack(alignment: .leading, spacing: 5) {
                    Text("UPDATE COOKIE / TOKEN (LEAVE BLANK TO KEEP EXISTING)")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    SecureField("New cookie or token…", text: $newToken)
                        .textFieldStyle(.roundedBorder)
                }
            }

            Spacer()

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save Changes") {
                    var updated = account
                    updated.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
                    updated.planName = planName
                    updated.dialShows = dialShows
                    updated.browserSessionMode = browserSessionMode
                    let cred: PersistenceStore.StoredCredential? = newToken.isEmpty
                        ? nil
                        : PersistenceStore.StoredCredential(tokenOrCookie: newToken, organizationId: nil, extraHeader: nil)
                    appState.updateAccount(updated, credential: cred)
                    dismiss()
                }
                .buttonStyle(AccentPillButtonStyle(accent: appState.settings.accent.color))
            }
        }
        .padding(22)
        .frame(width: 440, height: 390)
    }
}
