<p align="center">
  <img src="Zap/Assets.xcassets/AppIcon.appiconset/icon_128x128@2x.png" width="110" height="110" alt="Zap App Icon" />
</p>

<h1 align="center">Zap</h1>

<p align="center">
  <strong>A fast, lightweight, free &amp; open-source Alfred alternative for macOS.</strong><br/>
  Built with pure native Swift, SwiftUI &amp; AppKit — zero third-party dependencies, zero subscription, zero Powerpack paywall.
</p>

<p align="center">
  <a href="https://github.com/zwsn/Zap/releases/latest">
    <img src="https://img.shields.io/github/v/release/zwsn/Zap?style=flat-square&logo=apple&label=Download" alt="Latest Release" />
  </a>
  <img src="https://img.shields.io/badge/macOS-14.0%2B-000000?style=flat-square&logo=apple" alt="macOS 14.0+" />
  <img src="https://img.shields.io/badge/Swift-Native-F05138?style=flat-square&logo=swift&logoColor=white" alt="Native Swift" />
  <a href="LICENSE">
    <img src="https://img.shields.io/github/license/zwsn/Zap?style=flat-square" alt="GPL-3.0 License" />
  </a>
  <a href="https://github.com/zwsn/Zap/stargazers">
    <img src="https://img.shields.io/github/stars/zwsn/Zap?style=flat-square" alt="GitHub Stars" />
  </a>
</p>

---

## Why Zap?

If you love **Alfred**'s minimalist speed and focused workflow, but don't want to pay for Powerpack just to get **Clipboard History**, **Custom Web Searches**, or **smooth visual polish** — **Zap** is built for you.

| Feature | Zap (Free & Open Source) | Alfred (Free) | Alfred Powerpack (Paid) |
| :--- | :---: | :---: | :---: |
| Fast Fuzzy App Launcher (Acronyms + Pinyin + Frecency) | ✅ | ✅ | ✅ |
| **Clipboard History (Text + Image Preview + SQLite)** | ✅ | ❌ | ✅ |
| Built-in Precision Calculator | ✅ | ✅ | ✅ |
| Custom Web Search Keywords (`gg`, `gh`, `bd`, `amz`, ...) | ✅ | Basic | ✅ |
| Unmatched Query Fallback (Google Search in Chrome) | ✅ | ✅ | ✅ |
| Smart Schemeless URL Detection (`github.com`, `localhost:3000`) | ✅ | ❌ | ✅ |
| Real-Time USD / USDT ↔ CNY Currency Converter | ✅ | ❌ | Workflow |
| Auto-Switch to English Input on Summon (incl. Rime / Squirrel) | ✅ | ❌ | ❌ |
| Recent Session Memory (Keep Last Query Within Configurable Timeout) | ✅ | ✅ | ✅ |
| Scalable Alfred-Style UI, Custom Font & Weight | ✅ | ❌ | ✅ |
| Zero Third-Party Dependencies / 100% Native Swift | ✅ | Closed Source | Closed Source |

---

## Features & Screenshots

### ⚡ Instant App Launcher
Fuzzy search across `/Applications`, `/System/Applications`, `~/Applications`, and CoreServices with **word acronyms** (e.g. `vsc` → Visual Studio Code), **Chinese Pinyin & initials** (e.g. `wx` → WeChat), and **frecency ranking** that adapts to your habits.

<p align="center">
  <img src="docs/screenshots/launcher-apps.png" width="560" alt="Zap App Launcher" />
</p>

- **`↩`** — Launch the selected application
- **`⌘↩`** — Reveal the application in Finder
- **Recent Session Memory**: Enabled by default (`5s`, configurable `1–60s` in Preferences) — reopening the launcher or clipboard panel shortly after hiding restores your previous query and results with text auto-selected so you can either overwrite immediately or continue editing.
- Automatically resets to **English / ASCII input mode** every time the panel opens (compatible with both macOS built-in input sources and bilingual IMEs like Rime / Squirrel), while letting you manually switch back to Chinese after opening.

---

### 📋 Clipboard History (Text & Images)
A full-featured, local-first clipboard manager backed by **SQLite (WAL mode)** with SHA-256 deduplication, async thumbnail & full-resolution image preview, relevance-ranked real-time debounced search (prioritizing exact, prefix, and word-boundary matches over mid-string matches), pagination, and automatic exclusion of password managers and Finder file copies.

<p align="center">
  <img src="docs/screenshots/clipboard-history.png" width="760" alt="Zap Clipboard History" />
</p>

- Default shortcut: **`⌥⌘C`** (customizable)
- Filter by **All / Text / Images**, search instantly, browse with **`↑` / `↓`**
- **`↩`** or double-click to copy back to the pasteboard (lazy TIFF generation for instant image copy)
- **`⌃⌫`** (or **`⌘⌫`** when the search box is empty) to delete a record
- Configurable retention policy: **7 Days / 1 Month / Forever**

---

### 🧮 Zero-Crash Decimal Calculator
Type any arithmetic expression directly into the launcher — powered by a custom `Decimal` recursive-descent parser supporting parentheses, operator precedence, percentages, thousands separators, and full-width math symbols (`× ÷ ＋ － （ ）`).

<p align="center">
  <img src="docs/screenshots/launcher-calculator.png" width="560" alt="Zap Calculator" />
</p>

- **`↩`** — Copy the pure numeric result (e.g. `2`)
- **`⌘↩`** — Copy the full expression & result (e.g. `1+1 = 2`)

---

### 🌐 Custom Web Search, Direct URLs & Chrome Fallback
Search your favorite sites with short keyword prefixes (`gg`, `gh`, `bd`, `amz`, `yh`, or add your own custom rules):

<p align="center">
  <img src="docs/screenshots/launcher-google.png" width="48%" alt="Google Web Search" />
  <img src="docs/screenshots/launcher-github.png" width="48%" alt="GitHub Web Search" />
</p>

- **Direct URL Launch**: Type `github.com/zwsn/Zap`, `claude.ai`, `localhost:3000`, or `192.168.1.1:8080` without `https://` — press **`↩`** to open in your default browser or **`⌘↩`** to copy the full URL.
- **Zero-Friction Fallback Search**: Forget to type `gg`? When your query doesn't match any local app, URL, expression, or keyword, Zap automatically offers a **Google Search opened directly in Google Chrome** (falling back to your default browser if Chrome isn't installed).

---

### 💱 Live USD & USDT ↔ CNY Converter
Type `usd 10000` or `usdt 500` to view real-time exchange rates with simultaneous **× rate** and **÷ rate** two-way conversions, backed by parallel primary/fallback APIs and local offline caching.

<p align="center">
  <img src="docs/screenshots/launcher-currency.png" width="560" alt="USD/USDT Converter" />
</p>

- Press **`↩`** on any row to copy the clean unformatted number (no grouping commas) straight to your clipboard.

---

### ⚙️ Clean Native Preferences & Built-in Update Checker
Customize global hotkeys (with conflict detection), recent session memory timeout (`1–60s`, default `5s`), launcher zoom scale (`0.70×` – `1.50×`), font family & weight with live preview, clipboard retention, custom web search engines, launch at login, and automatic **GitHub Release update checking**.

<p align="center">
  <img src="docs/screenshots/settings-general.png" width="48%" alt="General & Hotkeys Settings" />
  <img src="docs/screenshots/settings-appearance.png" width="48%" alt="Appearance Settings" />
</p>
<p align="center">
  <img src="docs/screenshots/settings-clipboard.png" width="48%" alt="Clipboard Settings" />
  <img src="docs/screenshots/settings-web-search.png" width="48%" alt="Web Search Settings" />
</p>

---

## Keyboard Shortcuts

| Shortcut | Action |
| :--- | :--- |
| **`⌘ Space`** | Toggle Launcher panel *(customizable; disable Spotlight's `⌘ Space` or rebind in Preferences)* |
| **`⌥⌘C`** | Toggle Clipboard History panel *(customizable)* |
| **`↑` / `↓`** | Navigate results / preview clipboard items |
| **`↩`** | Launch app / Open URL or search / Copy calculator or currency result / Copy clipboard item |
| **`⌘↩`** | Reveal app in Finder / Copy URL / Copy full calculator equation (`expr = result`) |
| **`⌃⌫`** *(or **`⌘⌫`** when search is empty)* | Delete selected clipboard history item |
| **`Esc`** | Dismiss panel |
| **`⌘,`** | Open Preferences |

---

## Installation

### Download Prebuilt DMG (Apple Silicon)
1. Download the latest `release_<version>.dmg` from [**GitHub Releases**](https://github.com/zwsn/Zap/releases/latest).
2. Open the DMG and drag **Zap.app** into your **Applications** folder.
3. Launch **Zap** from Applications.

> **First-launch note (macOS Gatekeeper):** Zap is currently self-signed without Apple notarization. If macOS shows *"Zap cannot be opened"* or *"Zap is damaged"*, run:
> ```bash
> xattr -cr /Applications/Zap.app
> ```
> Then open Zap normally.

### Build from Source
Requirements: **macOS 14.0+** and **Xcode**.

```bash
git clone https://github.com/zwsn/Zap.git
cd Zap

# Run unit tests
xcodebuild -project Zap.xcodeproj -scheme Zap -configuration Debug -destination "platform=macOS,arch=arm64" test

# Build Release DMG into dist/release_<version>.dmg
./scripts/build_release_dmg.sh
```

---

## Privacy & Architecture

- **100% Local Data**: Clipboard history is stored locally at `~/Library/Application Support/Zap/clipboard.sqlite` and `images/` — nothing is ever synced to any cloud server.
- **Password Manager Safe**: Automatically ignores transient / concealed pasteboard types (`org.nspasteboard.TransientType`, `org.nspasteboard.ConcealedType`, `com.agilebits.onepassword`).
- **Zero Dependencies**: Built purely with Apple system frameworks (`SwiftUI`, `AppKit`, `Carbon.HIToolbox`, `SQLite3`, `CryptoKit`, `ImageIO`, `ServiceManagement`, `OSLog`).

---

## License

Zap is free software licensed under the **GNU General Public License v3.0 (GPL-3.0)** — see the [LICENSE](LICENSE) file for details.
