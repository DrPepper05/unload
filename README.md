# Unload

**Every gigabyte explained. Nothing deleted without your yes.**

A free disk doctor and cleaner for macOS, made for developers. Unload finds what fills your Mac
(caches, build folders, old simulators, leftovers from apps you removed, apps you haven't opened in months),
explains each item, and lets **you** decide. Nothing is pre-selected, and nothing is removed until you
review your choice and type `yes`.

```
╭─ Unload ──────────────────────────────────────────────────────────────── by Maquette · v0.3.0 ─╮
│ Disk ██████████████████████████░░░░░░░░░░░░░░  157.6 GB used · 87.5 GB free of 245.1 GB        │
│ Every gigabyte explained. Nothing deleted without your yes.                                    │
╰────────────────────────────────────────────────────────────────────────────────────────────────╯
        SIZE                ITEM                                                      NOTE  2/18 ▼
 RECOMMENDED  safe to remove · rebuildable, nothing personal                        1.5 GB
  ○   738 MB  ▊             Discord cache                                      recommended
❯ ●   382 MB  ▍             Maven repository                                   recommended
  ○   308 MB  ▍             npm cache                                          recommended
  ⊘    56 MB  ▏             Chrome cache                                quit Google Chrome
 REVIEW  probably unused · your call                                               15.0 GB
  ○  10.9 GB  ████████████  VirtualBox virtual machines                            → Trash
  ○   1.4 GB  █▌            Leftovers from VS Code (not installed)                 → Trash
╭─ Maven repository ─────────────────────────────────────────────────────────── recommended ─╮
│ Downloaded Java libraries. Maven downloads them again when needed.                         │
│ Where   ~/.m2/repository                                                                   │
│ Action  delete (rebuildable)                                                               │
╰────────────────────────────────────────────────────────────────────────────────────────────╯
 ● 1 selected · 382 MB   free space after ≈ 87.8 GB
 ↑↓ move   space select   a all recommended   enter review   n none   ? help   q quit
```

## Install

Paste this in Terminal (macOS 14 or newer, Apple silicon or Intel):

```
curl -fsSL https://raw.githubusercontent.com/DrPepper05/unload/main/get.sh | bash
```

Then type `unload`. Not sure yet? `unload --dry-run` shows everything and changes nothing.

Prefer a download? Get `unload-macos.zip` from [Releases](https://github.com/DrPepper05/unload/releases),
double-click it in Downloads, then run `bash ~/Downloads/unload/install.sh`.

To remove it: `unload uninstall`.

## What it does

```
unload               full-screen app: scan → pick from a table → review → type "yes" → live progress
unload doctor        disk health, what "System Data" hides, biggest folders (read-only)
unload scan          numbered list of what can go (read-only)
unload clean 1 3 5   remove those items from the last scan, after confirming
unload rules         every rule Unload knows
  --dry-run  --yes  --json  --min <MB>  --no-projects
```

It knows about Xcode (DerivedData, simulators, device support), npm, pnpm, Yarn, Bun, Gradle, Maven,
Cargo, Go, pip/uv, Homebrew, CocoaPods, Flutter, Android SDK and emulators, VirtualBox, app caches
(VS Code, Cursor, Chrome, Spotify, Discord, Slack), and build folders inside your projects
(`node_modules`, `target`, `.next`, `.venv`, `Pods`, `.build`… only next to the file that proves it,
such as `target/` beside `Cargo.toml`).

## How it keeps your files safe

- **Recommended** items are caches and build folders: they rebuild themselves when needed.
  They're deleted. Everything else goes to the **Trash**, so you can put it back.
- Items are checked again right before removal and skipped if the app is open, if they changed since
  the scan, if they're a link, or if they're outside your home folder, /Applications or /Users/Shared.
- Your own files are never offered. Inside Desktop, Documents and other personal folders, Unload only
  looks for build folders in code projects, and those folders themselves are protected.
- An app is only called unused if it isn't running, has no active system extension, and macOS has a
  last-opened date for it. Items that need an admin password are shown but can't be selected.
- Scans only read. Nothing leaves your Mac: no network, no tracking.

## How it stays predictable

- **Rules are data** (`Sources/UnloadCore/Catalog.swift`): where to look, what proves it, the risk level
  and how it's removed. The same disk always gives the same list, in the same order.
- **Sizes are measured like `du`**: links are never followed, hard links count once.
- **Everything outside the code** (clock, running apps, Spotlight dates) comes through one interface,
  so the tests run on a fake disk.

## Build it yourself

```
swift build -c release && .build/release/unload --dry-run
swift test                 # tests on a fake disk in a temp folder
scripts/dist.sh            # dist/unload-macos.zip (universal binary + installer)
```

Found something it should know about, or something it got wrong?
[Open an issue](https://github.com/DrPepper05/unload/issues).

---

Free and open source (MIT), made by **[Maquette](https://maquette.ro)**: thoughtful, high-quality digital experiences
tailored to your brand. Want one? Start with a free, custom demo at [maquette.ro](https://maquette.ro).
