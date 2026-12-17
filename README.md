<div align="center">
  <img src="docs/icon.png" width="92" height="92" alt="Sidetuck app icon" />
  <h1>Sidetuck</h1>
  <p><strong>A lightweight, native macOS to-do drawer that tucks cleanly into your screen edge.</strong></p>
  <p>Always one click or shortcut away — without stealing focus from what you're doing.</p>

  <p>
    <img src="https://img.shields.io/badge/macOS-15%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="macOS 15+" />
    <img src="https://img.shields.io/badge/Swift-Native%20SwiftUI%20%2B%20AppKit-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift" />
    <img src="https://img.shields.io/badge/Dependencies-Zero-10B981?style=flat-square" alt="Zero Dependencies" />
    <img src="https://img.shields.io/badge/Storage-100%25%20Local%20JSON-6366F1?style=flat-square" alt="Local JSON" />
    <img src="https://img.shields.io/badge/License-MIT-blue?style=flat-square" alt="MIT License" />
  </p>

  <p>
    <a href="#install">Install</a> ·
    <a href="#features">Features</a> ·
    <a href="#make-it-yours">Customize</a> ·
    <a href="#quick-guide">Quick Guide</a> ·
    <a href="#data--privacy">Data &amp; Privacy</a>
  </p>
</div>

<br />

<p align="center">
  <img src="docs/hero.png" alt="Sidetuck floating drawer in Dark Mode (Persimmon accent, right edge) and Light Mode (Indigo accent, left edge) with slim edge tabs" width="100%" />
</p>

<br />

## Why Sidetuck?

Most to-do apps ask you to switch windows, sign into a cloud workspace, or run a 400 MB Electron browser just to jot down three quick tasks.

**Sidetuck** lives quietly at the edge of your Mac's screen as a slim translucent pull-tab. Press **`⌥⇧ Space`** (or click/hover the tab), type a task, hit **`Return`**, and click back to work — it tucks itself right back out of sight.

- **Truly lightweight:** Pure SwiftUI + AppKit, zero third-party packages, zero WebViews, ~13 MB memory footprint tucked (~31 MB open), and 0% idle CPU.
- **Non-activating floating panel:** Opens across all Spaces and full-screen apps without taking focus away from your editor, browser, or terminal.
- **No Accessibility permission required:** Global shortcut uses macOS Carbon hotkeys out of the box.
- **Local-first by design:** No accounts, no telemetry, no network calls — just clean human-readable JSON on your Mac.

---

## Features

- **Edge Tab & Global Hotkey** — Click the slim edge tab, optionally hover to peek, drag it vertically to your favorite spot along the edge, or toggle from anywhere with `⌥⇧ Space` (customizable).
- **Instant Quick-Add** — Auto-focused the moment the drawer opens. Hit `Return` to add, `Esc` to tuck away.
- **Smart `#tags`** — Type `#work`, `#home`, or any `#tag` inline. Filter tabs appear automatically for the tags you use (and smartly ignore non-tags like `PR #111`, URLs, or `C#`).
- **Multi-Line Paste Splitting** — Copy a bulleted or numbered list from Notes, Slack, or WhatsApp and paste it once — Sidetuck strips `- `, `* `, `• `, `1. ` prefixes and adds each line as its own task.
- **Focus Next** — Pin one task to the top with a subtle accent highlight so your next move is unmistakable.
- **Effortless Organizing** — Drag to reorder, double-click to edit inline, check off with a graceful transition into a collapsible `Completed` section, and undo accidental deletes.
- **Markdown Ready** — Copy all tasks to your clipboard or export to a `.md` file grouped by tag.

---

## Make It Yours

Open Settings from the gear icon at the bottom-right corner of the drawer (or the menu bar icon). Appearance changes preview live. Select **Manage Tags** to organize your filters.

<p align="center">
  <img src="docs/customize.png" alt="Sidetuck Settings pane in Dark Mode (Persimmon) and Light Mode (Emerald, Slim) showing accent colors, theme, left/right screen edge, drawer widths, and shortcut recorder" width="90%" />
</p>

| Setting | Options |
| --- | --- |
| **Accent** | 6 curated swatches: **Indigo**, **Persimmon**, **Sky**, **Emerald**, **Amber**, **Rose** |
| **Theme** | **Auto** (follows macOS), **Light**, or **Dark** native vibrancy |
| **Edge** | **Left** or **Right** screen edge (flips tab, drawer, and slide direction) |
| **Width** | **Slim** (`300 pt`), **Normal** (`340 pt`), or **Wide** (`400 pt`) |
| **Edge Tab** | Show/hide the floating edge tab, toggle **Hover tab to peek** |
| **Shortcut** | Built-in live shortcut recorder — click and press any `⌃` or `⌥` combo |
| **Manage Tags** | Create or rename tags, choose from eight colors, and pin filters even when empty |
| **Housekeeping** | Toggle **Clear completed after 24h** and **Launch at Login** |

### Organize your tags

- Click a task’s tag or hover over an untagged task and click the tag icon. Choose an existing tag, **New Tag**, or **Remove Tag**. Each task can have one tag.
- Right-click a filter and choose **Edit Tag** to rename it or change its color. **Settings → Manage Tags** also lists tags with no open tasks.
- Pin a tag to keep its filter visible. Select that filter before adding a task to apply the tag automatically.
- **Delete Tag** removes the label from active and completed tasks after confirmation. Tasks stay in place. Archived records keep their original tags.

---

## Install

### Homebrew (recommended)

```sh
brew install --cask andreedyson/tap/sidetuck
```

> **Unsigned open-source build:** If macOS Gatekeeper blocks launch, run `xattr -dr com.apple.quarantine /Applications/Sidetuck.app` (or install with `brew install --cask --no-quarantine andreedyson/tap/sidetuck`).

To update later, run `brew upgrade --cask sidetuck`.

### Requirements (build from source)
- **macOS 15 (Sequoia)** or later
- **Xcode Command Line Tools** — full Xcode is **not** required:
  ```sh
  xcode-select --install
  ```

### Build & Install to `/Applications`
```sh
git clone https://github.com/andreedyson/sidetuck.git
cd sidetuck
scripts/build-app.sh --install
```

That compiles a release binary, generates the app icon, bundles `build/Sidetuck.app`, copies it to `/Applications/Sidetuck.app`, and launches it immediately.

- Want to test without installing to `/Applications`? Run `scripts/build-app.sh` and open `build/Sidetuck.app`.
- Want Sidetuck to start automatically after restarting your Mac? Open **Settings → Launch at Login** (macOS may prompt once in *System Settings → General → Login Items* for self-signed builds).

---

## Quick Guide

| Action | Result |
| --- | --- |
| `⌥⇧ Space` or click edge tab | Toggle drawer open/closed, cursor ready to type |
| `Return` | Add task |
| `Esc` (or click outside) | Tuck drawer back to the edge |
| Pin icon in header | Keep drawer open while working side-by-side |
| Type `#tag` anywhere in a task | Categorize it (filter pill appears automatically) |
| Paste multi-line text / bullet list | Splits into one task per line |
| Right-click a task → Tag | Assign, change, or remove its tag |
| Click **Completed** when the chevron appears | Switch between all completed tasks and a preview that fits below open tasks |
| Double-click a task | Edit inline (adding `#newtag` updates its tag) |
| Drag a task | Reorder smoothly |
| Drag the edge tab up / down | Reposition along the screen edge |

> **Shortcut conflict?** If `⌥⇧ Space` triggers another launcher on your Mac, open **Settings**, click the current shortcut pill, and press any new combination with `⌃` or `⌥`.

---

## Data & Privacy

Everything is stored locally in `~/Library/Application Support/Sidetuck/`:

- **`tasks.json`** — Active and recently completed tasks, saved tag colors, and pinned filters. Sidetuck saves changes automatically with atomic writes and flushes pending changes when you tuck the drawer or quit.
- **`archive.json`** — When **Clear completed after 24h** is enabled (on by default), finished tasks older than 24 hours are moved here instead of being deleted. Turn the toggle off in Settings to keep completed tasks in the drawer indefinitely.
- **Preferences** — Stored in standard macOS `UserDefaults`.

Sidetuck makes **zero network requests**.

---

## Develop

```sh
# Run unit tests (tag parser, paste splitter, JSON store, archiving)
swift test

# Build release bundle, launch against a throwaway data folder, and print RSS/footprint/CPU
scripts/build-app.sh --verify
```

### Project Layout
- `Sources/SidetuckCore/` — Pure Foundation model, `#tag` parser, bullet-list paste splitter, and atomic JSON store (`TaskItem`, `TaskParser`, `TaskStore`).
- `Sources/Sidetuck/` — AppKit floating edge handle & slide-out `NSPanel`, Carbon global hotkey, SwiftUI drawer & settings UI.
- `Tests/SidetuckCoreTests/` — Swift Testing suite for core logic and persistence edge cases.
- `scripts/` — `build-app.sh` (release build, `.app` packaging, ad-hoc signing, verification) and `make-icon.swift` (SVG → `.icns`).
- `design/logo/` — Vector app icon concepts and menu bar glyph source files.

> **Tip:** Set `SIDETUCK_DATA_DIR=/tmp/sidetuck-dev` when developing so you don't touch your real task list.

---

## Contributing

Contributions, bug reports, and small polish PRs are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

[MIT](LICENSE) © 2026 Andre Edyson
