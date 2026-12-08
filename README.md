# AI Usage

A native macOS (SwiftUI + AppKit) floating notch app that sits cleanly along the top edge of your screen (or any edge you prefer), glides smoothly when dragged, expands on hover to show real-time AI usage limits, tracks historical usage trends, and supports **multiple Claude, ChatGPT, Gemini, Antigravity, and Grok subscriptions simultaneously**.

## Features

- **Smooth Draggable Notch Pill**: Hugs the top edge (with concave notch fillets) and slides smoothly at 120fps along any screen edge (`Top`, `Bottom`, `Left`, `Right`). Double-click anywhere on the pill to re-center.
- **Hover-to-Reveal Usage Card**: Automatically adapts its height to your display so 3–4+ accounts are visible at a glance without scrolling. Displays segmented radial gauges, per-window & per-model quota breakdowns (`5-hour session`, `Weekly · all models`, `Weekly · Fable / Sonnet / Opus`, `Claude and GPT`), exact reset countdowns, **Today's norm** markers, and **`On track` / `Full in X`** pace projections.
- **Multi-Account Subscriptions**:
  - **Claude**: Supports multiple subscriptions simultaneously (including verified Max/Ultra accounts without a 5-hour window).
  - **Antigravity**: Fetches real 5-hour & weekly Gemini and Claude/GPT quotas directly via the official `agy usage --json` CLI.
  - **ChatGPT, Gemini & Grok**: Supports **Shared Browser Session** (reuses existing persistent login) or **Isolated Session** (separate cookie container per account for multiple subscriptions), **Local CLI** import, and Keychain-stored **Cookie / Token** auth.
- **Usage History & Analytics**: Inline 7-day sparklines inside the hover popover plus a full **History** tab (`24H`, `7D`, `30D`, `All`) with Swift Charts, per-account filters, summary KPIs, activity log, and CSV/JSON export.
- **Customizable Appearance & General Settings**: `Always` / `Compact` pill modes, `Dial` / `Time left`, `Small` / `Medium` / `Large` sizes, `Weekly ring` (`Off` / `Inside` / `Outside`), `Black` / `Liquid Glass` card backgrounds, 4 accent palettes, Launch at Login, optional menu bar icon, and threshold notifications (`75%`, `90%`, and resets).

## Install

### Option 1: Download DMG Installer (Recommended)
1. Download `AI-Usage-v1.0.0-macOS.dmg` from [GitHub Releases](https://github.com/dxmone/AIUsage/releases/latest).
2. Open the `.dmg` and drag **AI Usage.app** into **Applications**.
3. Launch **AI Usage** from Applications.

### Option 2: One-Line Terminal Installer
```bash
curl -fsSL https://raw.githubusercontent.com/dxmone/AIUsage/main/install.sh | bash
```

### Option 3: Build from Source
```bash
# Build release .app bundle
./scripts/build_app.sh

# Install locally to /Applications and launch
./install.sh

# Or package .dmg + .zip release artifacts
./scripts/package_release.sh 1.0.0
```

## Run Unit Tests

```bash
swift test
```
