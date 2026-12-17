# 🪐 Google AI Monitor (Gemini & Antigravity Usage Menu Bar)

<p align="center">
  <img src="assets/app_icon.png" alt="Google AI Monitor App Icon" width="128" />
  <br />
  <img src="https://img.shields.io/badge/Platform-macOS%2014.0%2B-black?style=for-the-badge&logo=apple" alt="Platform macOS" />
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?style=for-the-badge&logo=swift&logoColor=white" alt="Swift 5.9+" />
  <img src="https://img.shields.io/badge/SwiftUI-Native-0071e3?style=for-the-badge" alt="SwiftUI Native" />
  <img src="https://img.shields.io/badge/License-MIT-green?style=for-the-badge" alt="License MIT" />
</p>

A lightweight, native macOS menu bar app and popover HUD for tracking live **5-hour** and **weekly** `% used` quotas across **Google Antigravity** and **Gemini**.

Built completely with **SwiftUI**, **AppKit**, **WebKit**, and native vector drawing—rendering twin monochrome circular gauges that blend into your macOS menu bar with zero third-party dependencies.

---

## ✨ Features

- **Circular Menu Bar Gauges**:
  - Dual circular progress rings drawn directly in the status bar with centered vector logos (Antigravity emblem & Google Gemini 4-point sparkle star).
  - Native macOS template icon that matches system menu bar appearance and dims unavailable providers.
- **Antigravity Quota Pools (`Gemini` & `Claude`)**:
  - Discovers Antigravity's local Language Server via `~/.gemini/*/daemon/hub_*.json`, running `language_server` / `agy` processes, or `agy usage --json`.
  - Reads live quota data from `RetrieveUserQuotaSummary` (with `GetUserStatus` fallback) and never touches macOS Keychain items belonging to other apps.
  - Displays separate **5-Hour** and **Weekly** `% used` bars with reset countdowns for both **Gemini** and **Claude**.
- **Gemini Subscription Limits (`5-Hour` & `Weekly`)**:
  - Signs in through an in-app `WKWebView` directly at Google's sign-in page, then probes `https://gemini.google.com/usage` using your local WebKit session cookies.
  - Displays **5-Hour** and **Weekly** `% used` limits and reset countdowns, with a **Sign out** button right in the section header.
  - Falls back to valid Cloud Code Assist OAuth credentials (`~/.gemini/oauth_creds.json`) or local Gemini CLI session logs (`~/.gemini/tmp/*/chats/`) if needed.
- **On-Click Refresh with 60-Second Cooldown**:
  - Refreshes automatically when you left-click the menu bar icon (at most once per minute), showing a live spinner while fetching and a countdown timer (`Updated <time> · <N>s`) in the header.
  - Right-click the icon and select **Refresh Usage Data** (`⌘R`) to force an immediate refresh.
- **In-App Updater**:
  - Checks `releases/latest` on your GitHub repository, downloads the `.zip` asset, replaces `/Applications/GeminiUsageBar.app`, and relaunches cleanly.
- **Built-in Launch at Login & Zero Dock Clutter**:
  - Toggle auto-start directly from the popover footer. Runs purely as an `LSUIElement` accessory app.

---

## 📸 Overview

<p align="center">
  <img src="assets/preview.png" alt="Google AI Monitor Preview" width="460" />
</p>

```
Menu Bar:
  [ (🪐) (✦) ]   <-- Left-click opens HUD & refreshes | Right-click opens menu

Popover HUD:
┌────────────────────────────────────────────────────────┐
│  Google AI Monitor  v1.0.5      ● Updated 5:24 AM · 51s│
├────────────────────────────────────────────────────────┤
│  ANTIGRAVITY                                     [Pro] │
│  Quota Pools                                           │
│  Gemini (5-Hour)          Resets in 4h 55m     0% used │
│  Gemini (Weekly)          Resets in 1d 22h    92% used │
│  Claude (5-Hour)                               0% used │
│  Claude (Weekly)          Resets in 4d 9h     50% used │
│                                                        │
│  GEMINI                                 Sign out [PRO] │
│  Usage Limits                                          │
│  5-Hour                   Resets in 1h 18m    28% used │
│  Weekly                   Resets in 5d 9h      6% used │
├────────────────────────────────────────────────────────┤
│  ☑ Launch at Login        Right-click icon for options │
└────────────────────────────────────────────────────────┘
```

---

## 🚀 Quick Start

### Prerequisites
- macOS Sonoma (14.0) or later
- Swift 5.9+ / Xcode Command Line Tools (`xcode-select --install`)

### Installation & Run

#### Option A: Download Pre-built Release
1. Download the latest `.zip` release from the repository's **Releases** page.
2. Unzip and move `GeminiUsageBar.app` into `/Applications`.
3. Because this app is unsigned/ad-hoc signed, if macOS Gatekeeper warns that it cannot be opened, clear the quarantine attribute:
   ```bash
   xattr -cr /Applications/GeminiUsageBar.app
   ```
4. Launch the app and the gauges will appear in your menu bar.

#### Option B: Build from Source
1. **Build, install to `/Applications`, and launch:**
   ```bash
   ./build.sh --launch
   ```
   *(or `make run`)*

2. **Sign in to Gemini:**
   Click the menu bar icon and press **Sign in** in the **GEMINI** section. After signing in, the window auto-closes once Google session cookies are set and immediately fetches your usage limits.

---

## 📁 Architecture & File Layout

```
gemini_usage_menubar/
├── Package.swift                          # Swift package specification (macOS 14+, Swift 5.9+)
├── build.sh                               # Release build, Info.plist generation, ad-hoc signing & install
└── Sources/
    └── GeminiUsageBar/
        ├── GeminiUsageBar.swift           # Application entrypoint, single-instance lock & NSApplicationDelegate
        ├── StatusBarController.swift      # NSStatusItem, auto-sizing NSPopover & context menu
        ├── PopoverContentView.swift       # Main SwiftUI popover HUD, cooldown timer & sign-in cards
        ├── ModelProgressBarCardView.swift # Progress bar card rows with % used and reset countdowns
        ├── MenuBarGaugeRenderer.swift     # Vector renderer for status bar circular rings
        ├── BrandLogos.swift               # Vector bezier definitions for Antigravity & Gemini
        ├── UsageStore.swift               # Reactive state store with on-click refresh & 60s cooldown
        ├── AntigravityUsageProvider.swift # Local hub/LanguageServer RPC & agy CLI quota provider
        ├── GeminiUsageProvider.swift      # Gemini web session, OAuth fallback & local token scanner
        ├── GeminiWebSessionManager.swift  # WKWebView sign-in window & /usage probe/parser
        ├── UpdateChecker.swift            # GitHub Releases checker & in-app zip updater
        └── Models.swift                   # QuotaBucket, QuotaGroup, TokenUsageSummary & ProviderStatus
```

---

## 📄 License

Distributed under the MIT License. See `LICENSE` for more information.
