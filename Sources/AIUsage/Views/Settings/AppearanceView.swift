import SwiftUI
import AppKit

struct AppearanceView: View {
    @ObservedObject var appState: AppState

    private var accent: Color { appState.settings.accent.color }

    private var availableScreens: [String] {
        var names = ["Automatic"]
        for (idx, screen) in NSScreen.screens.enumerated() {
            let name = screen.localizedName.isEmpty ? "Display \(idx + 1)" : screen.localizedName
            if !names.contains(name) {
                names.append(name)
            }
        }
        return names
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Appearance")
                    .font(.system(size: 26, weight: .bold))
                Text("How the pill by the notch looks and where it sits.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }

            // Live Interactive Desktop + Notch Pill Preview (Matches Screenshot 5)
            livePreviewBanner

            // PILL SECTION (Matches Screenshot 5)
            SettingsSectionHeader(title: "Pill")
            SettingsCard {
                SettingsRow(
                    title: "Show the pill",
                    subtitle: "Always on screen. Hover to open the card."
                ) {
                    PillSegmentedControl(
                        options: PillShowMode.allCases,
                        selection: $appState.settings.pillShowMode,
                        accent: accent
                    )
                }

                SettingsDivider()

                SettingsRow(
                    title: "Pill shows",
                    subtitle: "A dial with how much of the limit is used."
                ) {
                    PillSegmentedControl(
                        options: PillContentMode.allCases,
                        selection: $appState.settings.pillContentMode,
                        accent: accent
                    )
                }

                SettingsDivider()

                SettingsRow(title: "Size") {
                    PillSegmentedControl(
                        options: PillSize.allCases,
                        selection: $appState.settings.pillSize,
                        accent: accent
                    )
                }

                SettingsDivider()

                SettingsRow(
                    title: "Weekly ring",
                    subtitle: "The weekly limit as a second ring on each dial, around it or inside it."
                ) {
                    PillSegmentedControl(
                        options: WeeklyRingStyle.allCases,
                        selection: $appState.settings.weeklyRingStyle,
                        accent: accent
                    )
                }
            }

            // POSITION SECTION (Matches Screenshot 4)
            SettingsSectionHeader(title: "Position")
            SettingsCard {
                SettingsRow(
                    title: "Edge",
                    subtitle: "On the top edge the pill wraps around the notch."
                ) {
                    PillSegmentedControl(
                        options: ScreenEdge.allCases,
                        selection: $appState.settings.edge,
                        accent: accent
                    )
                }

                SettingsDivider()

                SettingsRow(
                    title: "Move handle",
                    subtitle: "Drag the pill along its edge. Double-click the handle to centre it."
                ) {
                    HStack(spacing: 10) {
                        if abs(appState.settings.edgeOffsetFraction) > 0.01 {
                            Button("Centre") {
                                appState.settings.edgeOffsetFraction = 0
                                appState.onResetPillPositionRequested?()
                            }
                            .buttonStyle(SubtlePillButtonStyle())
                        }
                        Toggle("", isOn: $appState.settings.showMoveHandle)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .tint(accent)
                    }
                }

                SettingsDivider()

                SettingsRow(
                    title: "Screen",
                    subtitle: "Which display the pill lives on."
                ) {
                    Picker("", selection: $appState.settings.screenIdentifier) {
                        ForEach(availableScreens, id: \.self) { name in
                            Text(name).tag(name)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 160)
                }
            }

            // COLOURS SECTION (Matches Screenshot 4)
            SettingsSectionHeader(title: "Colours")
            SettingsCard {
                SettingsRow(
                    title: "Theme",
                    subtitle: "For this window. The pill stays black, like the notch."
                ) {
                    PillSegmentedControl(
                        options: AppTheme.allCases,
                        selection: $appState.settings.theme,
                        accent: accent
                    )
                }

                SettingsDivider()

                SettingsRow(
                    title: "Card background",
                    subtitle: "Liquid Glass lets your desktop show through the card. By the notch the closed pill stays black, so it blends in."
                ) {
                    PillSegmentedControl(
                        options: CardBackgroundStyle.allCases,
                        selection: $appState.settings.cardBackground,
                        accent: accent
                    )
                }

                SettingsDivider()

                SettingsRow(title: "Accent") {
                    HStack(spacing: 10) {
                        ForEach(AccentPalette.allCases) { palette in
                            let isSelected = appState.settings.accent == palette
                            Button {
                                withAnimation(.easeInOut(duration: 0.15)) {
                                    appState.settings.accent = palette
                                }
                            } label: {
                                Circle()
                                    .fill(palette.color)
                                    .frame(width: 22, height: 22)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: isSelected ? 2.5 : 0)
                                            .padding(-3)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.trailing, 4)
                }
            }
        }
    }

    // MARK: - Live Desktop Preview Banner (Screenshot 5)

    private var livePreviewBanner: some View {
        ZStack(alignment: previewAlignment) {
            // Subtle macOS wallpaper gradient
            LinearGradient(
                colors: [
                    Color(red: 0.10, green: 0.15, blue: 0.22),
                    Color(red: 0.19, green: 0.22, blue: 0.30),
                    Color(red: 0.33, green: 0.25, blue: 0.33)
                ],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )

            // Simulated macOS menu bar strip on top
            VStack(spacing: 0) {
                Rectangle()
                    .fill(Color.white.opacity(0.08))
                    .frame(height: 24)
                Spacer()
            }

            // Live pill preview matching current edge, size, accent, and weekly ring!
            NotchPillView(appState: appState, isPreview: true)
                .scaleEffect(appState.settings.edge.isHorizontal ? 0.92 : 0.72)
                .padding(appState.settings.edge == .top || appState.settings.edge == .bottom ? 0 : 0)
        }
        .frame(height: 128)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var previewAlignment: Alignment {
        switch appState.settings.edge {
        case .top: return .top
        case .bottom: return .bottom
        case .left: return .leading
        case .right: return .trailing
        }
    }
}
