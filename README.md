# Unload

**Every gigabyte explained. Nothing deleted without your yes.**

A free disk doctor and cleaner for macOS, made for developers. Unload finds what fills your Mac
(caches, build folders, old simulators, leftovers from apps you removed, apps you haven't opened in months),
explains each item, and lets **you** decide. Nothing is pre-selected, and nothing is removed until you
review your choice and confirm.

![Unload: scan results](docs/results.png)

## Get it

**Mac app** (macOS 14 or newer, Apple silicon or Intel). Paste in Terminal:

```
curl -fsSL https://raw.githubusercontent.com/DrPepper05/unload/main/get-app.sh | bash
```

It downloads the latest release into Applications and opens it.

**Command-line tool**, for the terminal:

```
curl -fsSL https://raw.githubusercontent.com/DrPepper05/unload/main/get.sh | bash
```

Then type `unload`. Not sure yet? `unload --dry-run` shows everything and changes nothing.
To remove it: `unload uninstall`.

Prefer to download by hand? Both zips are on [Releases](https://github.com/DrPepper05/unload/releases).
Unload isn't notarized by Apple yet, so a downloaded app is blocked the first time: open
**System Settings → Privacy & Security** and click **Open Anyway**.

## The Mac app

| | |
|---|---|
| ![Every tile is something on your disk](docs/cleanup.png) | ![Done](docs/done.png) |
| **Cleanup:** every tile is something on your disk, sized by its gigabytes. Click to choose. | **Done:** checked again right before removal; caches deleted, everything else to the Trash. |
| ![Intro](docs/intro.png) | ![Space explained](docs/space-explained.png) |
| **First launch:** a short intro, skippable with Esc. | **Space explained:** what "System Data" hides, and your biggest folders. |

The design follows a written rulebook built from HCI research on first impressions, UI animation
and perceived waiting time. No decorative glow, one accent color, motion only where it explains a change.

## The command-line tool

```
╭─ Unload ──────────────────────────────────────────────────────────────── by Maquette · v0.4.0 ─╮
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
```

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
scripts/dist.sh            # dist/unload-macos.zip (universal CLI + installer)
scripts/app.sh             # dist/Unload.app + dist/Unload-macos-app.zip
.build/debug/UnloadApp --snapshot /tmp/shots   # render every app screen to PNG
```

Found something it should know about, or something it got wrong?
[Open an issue](https://github.com/DrPepper05/unload/issues).

---

Free and open source (MIT), made by **[Maquette](https://maquette.ro)**: thoughtful, high-quality digital experiences
tailored to your brand. Want one? Start with a free, custom demo at [maquette.ro](https://maquette.ro).
