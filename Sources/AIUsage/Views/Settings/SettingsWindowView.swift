import SwiftUI

struct SettingsWindowView: View {
    @ObservedObject var appState: AppState
    @Environment(\.colorScheme) private var systemScheme

    private var accent: Color { appState.settings.accent.color }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
                .opacity(0.2)
            contentArea
        }
        .frame(minWidth: 740, minHeight: 540)
        .background(windowBackground)
        .preferredColorScheme(appState.settings.theme.colorScheme)
    }

    private var windowBackground: Color {
        switch appState.settings.theme {
        case .dark: return Color(red: 0.03, green: 0.032, blue: 0.04)
        case .light: return Color(nsColor: .windowBackgroundColor)
        case .system: return systemScheme == .dark ? Color(red: 0.03, green: 0.032, blue: 0.04) : Color(nsColor: .windowBackgroundColor)
        }
    }

    private var sidebarBackground: Color {
        switch appState.settings.theme {
        case .dark: return Color(red: 0.075, green: 0.08, blue: 0.095)
        case .light: return Color(nsColor: .controlBackgroundColor)
        case .system: return systemScheme == .dark ? Color(red: 0.075, green: 0.08, blue: 0.095) : Color(nsColor: .controlBackgroundColor)
        }
    }

    // MARK: - Left Sidebar (Matches Screenshots 3-6)

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                AppGaugeIconView(size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text("AI Usage")
                        .font(.system(size: 14, weight: .bold))
                    Text("\(appState.accounts.count) \(appState.accounts.count == 1 ? "account" : "accounts")")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 18)
            .padding(.bottom, 16)

            ForEach(SettingsTab.allCases) { tab in
                let isSelected = appState.selectedSettingsTab == tab
                Button {
                    appState.selectedSettingsTab = tab
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 14, weight: .medium))
                            .frame(width: 20)
                        Text(tab.rawValue)
                            .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                        Spacer()
                    }
                    .foregroundStyle(isSelected ? accent : .secondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(
                        Capsule()
                            .fill(isSelected ? accent.opacity(0.16) : Color.clear)
                    )
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            Spacer()

            // Quick refresh status pill at bottom of sidebar
            Button {
                Task { await appState.refreshAll() }
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .semibold))
                        .rotationEffect(.degrees(appState.isRefreshing ? 360 : 0))
                        .animation(
                            appState.isRefreshing ? .linear(duration: 0.85).repeatForever(autoreverses: false) : .default,
                            value: appState.isRefreshing
                        )
                    Text(appState.isRefreshing ? "Refreshing…" : "Refresh all")
                        .font(.system(size: 12.5, weight: .semibold))
                }
                .foregroundStyle(accent)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    Capsule()
                        .fill(accent.opacity(0.14))
                )
            }
            .buttonStyle(.plain)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 12)
        .frame(width: 204)
        .background(sidebarBackground)
    }

    @ViewBuilder
    private var contentArea: some View {
        ScrollView {
            Group {
                switch appState.selectedSettingsTab {
                case .accounts:
                    AccountsView(appState: appState)
                case .history:
                    HistoryView(appState: appState)
                case .appearance:
                    AppearanceView(appState: appState)
                case .general:
                    GeneralView(appState: appState)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 24)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - Shared Settings Components (Matching Screenshots 3-6)

struct SettingsSectionHeader: View {
    let title: String
    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 11, weight: .bold))
            .tracking(0.6)
            .foregroundStyle(.secondary)
            .padding(.top, 8)
            .padding(.bottom, 2)
    }
}

struct SettingsCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(colorScheme == .dark ? Color.white.opacity(0.055) : Color.black.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(colorScheme == .dark ? Color.white.opacity(0.07) : Color.black.opacity(0.06), lineWidth: 0.75)
        )
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 13.5, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }
}

struct SettingsDivider: View {
    var body: some View {
        Divider()
            .opacity(0.18)
            .padding(.horizontal, 18)
    }
}

/// Custom pill segmented control matching Screenshots 3, 4 & 5
struct PillSegmentedControl<T: Identifiable & Equatable & RawRepresentable>: View where T.RawValue == String {
    let options: [T]
    @Binding var selection: T
    let accent: Color
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                let isSelected = option == selection
                Button {
                    withAnimation(.easeInOut(duration: 0.16)) {
                        selection = option
                    }
                } label: {
                    Text(option.rawValue)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(isSelected ? accent : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            Capsule()
                                .fill(isSelected ? accent.opacity(0.18) : Color.clear)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            Capsule()
                .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06))
        )
    }
}
