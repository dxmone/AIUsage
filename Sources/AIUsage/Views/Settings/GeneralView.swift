import SwiftUI
import AppKit

struct GeneralView: View {
    @ObservedObject var appState: AppState

    private var accent: Color { appState.settings.accent.color }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("General")
                .font(.system(size: 26, weight: .bold))

            SettingsCard {
                SettingsRow(
                    title: "Launch at login",
                    subtitle: "AI Usage starts with your Mac and waits by the notch."
                ) {
                    Toggle("", isOn: Binding(
                        get: { appState.settings.launchAtLogin },
                        set: { appState.setLaunchAtLogin($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(accent)
                }

                SettingsDivider()

                SettingsRow(
                    title: "Menu bar icon",
                    subtitle: "A small gauge in the menu bar with refresh, settings and quit. Hidden, settings open from the gear on the card."
                ) {
                    PillSegmentedControl(
                        options: MenuBarMode.allCases,
                        selection: $appState.settings.menuBarMode,
                        accent: accent
                    )
                }

                SettingsDivider()

                SettingsRow(
                    title: "Notifications",
                    subtitle: "AI Usage can tell you at 75% and 90%, and when a limit resets."
                ) {
                    Toggle("", isOn: Binding(
                        get: { appState.settings.notificationsEnabled },
                        set: { appState.setNotificationsEnabled($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(accent)
                }
            }

            // REFRESH SECTION (Matches Screenshot 3)
            SettingsSectionHeader(title: "Refresh")
            SettingsCard {
                SettingsRow(
                    title: "Automatic",
                    subtitle: "Every minute while usage is rising, every 5 minutes when it's quiet. A service that asks to slow down gets a pause."
                ) {
                    HStack(spacing: 10) {
                        Toggle("", isOn: $appState.settings.autoRefreshEnabled)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(accent)

                        Button {
                            Task { await appState.refreshAll() }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .rotationEffect(.degrees(appState.isRefreshing ? 360 : 0))
                                    .animation(
                                        appState.isRefreshing
                                            ? .linear(duration: 0.85).repeatForever(autoreverses: false)
                                            : .default,
                                        value: appState.isRefreshing
                                    )
                                Text("Refresh now")
                                    .font(.system(size: 12.5, weight: .semibold))
                            }
                            .foregroundStyle(accent)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(accent.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                    }
                }

                SettingsDivider()

                SettingsRow(title: "Last updated") {
                    Text(RelativeTimeFormatter.string(from: appState.lastUpdated, now: appState.nowTick))
                        .font(.system(size: 13))
                        .foregroundStyle(.secondary)
                }
            }

            // ABOUT SECTION (Matches Screenshot 3)
            SettingsSectionHeader(title: "About")
            SettingsCard {
                SettingsRow(
                    title: "AI Usage for macOS",
                    subtitle: "Version 1.0 · Multi-account tracker for Claude, ChatGPT, Gemini, and Grok."
                ) {
                    Button("Quit AI Usage") {
                        NSApplication.shared.terminate(nil)
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                }

                SettingsDivider()

                SettingsRow(
                    title: "Local data & history",
                    subtitle: PersistenceStore.shared.baseDirectory.path
                ) {
                    Button("Reveal in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([PersistenceStore.shared.baseDirectory])
                    }
                    .buttonStyle(SubtlePillButtonStyle())
                }
            }
        }
    }
}
