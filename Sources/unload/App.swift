import Foundation
import UnloadCore

/// Scan progress shared between the background scan and the screen.
final class ScanProgress: @unchecked Sendable {
    private let lock = NSLock()
    private var step = "Starting"
    private var steps = 0
    private var result: ScanResult?

    func update(_ s: String) { lock.lock(); step = s; steps += 1; lock.unlock() }
    func finish(_ r: ScanResult) { lock.lock(); result = r; lock.unlock() }
    var snapshot: (step: String, steps: Int, result: ScanResult?) {
        lock.lock(); defer { lock.unlock() }
        return (step, steps, result)
    }
}

/// The full-screen app: scanning → choose → review → cleaning → done.
/// Unload recommends; nothing is selected until the user chooses, and nothing is removed until they type "yes".
@MainActor
final class InteractiveApp {
    enum Screen { case scanning, list, help, review, cleaning, done, empty }
    private enum Row { case section(Risk), item(Int) }

    private let env: LiveEnvironment
    private let options: ScanOptions
    private let dryRun: Bool
    private let home: String

    private var screen = Screen.scanning
    private var result: ScanResult?
    private var findings: [Finding] = []
    private var blockers: [String?] = []
    private var rows: [Row] = []
    private var selected = Set<Int>()
    private var cursor = 0
    private var top = 0
    private var typed = ""
    private var flash: String?
    private var spin = 0
    private var scanStep = ""
    private var scanSteps = 0
    private var order: [Int] = []
    private var outcomes: [Int: CleanOutcome] = [:]
    private var current: Int?
    private var before: (total: Int64, available: Int64)?
    private var after: (total: Int64, available: Int64)?

    init(env: LiveEnvironment, options: ScanOptions, dryRun: Bool) {
        self.env = env
        self.options = options
        self.dryRun = dryRun
        self.home = env.home.path
    }

    /// Returns what happened to each chosen item (empty if nothing was chosen), or nil if the user quit.
    func run() -> (scan: ScanResult?, outcomes: [(Finding, CleanOutcome)])? {
        let raw = RawMode()
        defer { raw.restore() }
        before = env.volumeCapacity()

        // Scan in the background while the spinner turns.
        let progress = ScanProgress()
        var scanOptions = options
        scanOptions.onProgress = { progress.update($0) }
        let scanner = Scanner(env: env)
        let fixedOptions = scanOptions
        DispatchQueue.global(qos: .userInitiated).async { progress.finish(scanner.scan(fixedOptions)) }
        while true {
            let snap = progress.snapshot
            scanStep = snap.step
            scanSteps = snap.steps
            if let r = snap.result { load(r); break }
            draw()
            spin += 1
            if Key.readAll().contains(.interrupt) { return nil }
        }

        var lastSize = Term.size()
        draw()
        while true {
            let keys = Key.readAll()
            if keys.isEmpty {
                let size = Term.size()
                if size != lastSize { lastSize = size; draw() }   // follow window resizes
                continue
            }
            for key in keys {
                if key == .interrupt { return nil }
                switch screen {
                case .list: if handleList(key) == false { return nil }
                case .help: screen = .list
                case .review: handleReview(key)
                case .done, .empty:
                    return (result, order.map { (findings[$0], outcomes[$0] ?? .skipped("not run")) })
                case .scanning, .cleaning: break
                }
            }
            draw()
        }
    }

    private func load(_ r: ScanResult) {
        result = r
        findings = r.findings
        let running = env.runningProcessNames()
        let cleaner = Cleaner(env: env)
        blockers = findings.map { cleaner.blocker(for: $0, running: running) }
        rows = []
        for risk in Risk.allCases {
            let idx = findings.indices.filter { findings[$0].risk == risk }
            if idx.isEmpty { continue }
            rows.append(.section(risk))
            rows += idx.map { .item($0) }
        }
        screen = findings.isEmpty ? .empty : .list
    }

    // MARK: - Keys

    /// Returns false when the user quits.
    private func handleList(_ key: Key) -> Bool {
        flash = nil
        switch key {
        case .up, .char("k"): move(-1)
        case .down, .char("j"): move(1)
        case .pageUp: move(-10)
        case .pageDown: move(10)
        case .home, .char("g"): cursor = 0
        case .end, .char("G"): cursor = findings.count - 1
        case .space, .char("x"):
            if let why = blockers[cursor] { flash = "Can't select this one: \(why)." }
            else if selected.contains(cursor) { selected.remove(cursor) } else { selected.insert(cursor) }
        case .char("a"):
            let allowed = findings.indices.filter { findings[$0].risk == .safe && blockers[$0] == nil }
            selected.formUnion(allowed)
            flash = "Selected \(allowed.count) recommended item\(allowed.count == 1 ? "" : "s")."
        case .char("n"): selected.removeAll()
        case .char("?"): screen = .help
        case .enter:
            if selected.isEmpty { flash = "Nothing selected yet. Press space to select an item." }
            else { screen = .review; typed = "" }
        case .char("q"), .escape: return false
        default: break
        }
        return true
    }

    private func handleReview(_ key: Key) {
        flash = nil
        switch key {
        case .escape: screen = .list
        case .backspace: if !typed.isEmpty { typed.removeLast() }
        case .char(let c): if typed.count < 12 { typed.append(c) }
        case .space: if typed.count < 12 { typed.append(" ") }
        case .enter:
            if dryRun || typed.trimmingCharacters(in: .whitespaces).lowercased() == "yes" { clean() }
            else { flash = "Type yes and press enter to remove these items, or press esc to go back." }
        default: break
        }
    }

    private func move(_ delta: Int) {
        cursor = min(max(0, cursor + delta), findings.count - 1)
    }

    /// Removes the chosen items one by one, redrawing after each so progress is visible.
    private func clean() {
        screen = .cleaning
        order = selected.sorted()
        let cleaner = Cleaner(env: env)
        for i in order {
            current = i
            draw()
            outcomes[i] = cleaner.clean([findings[i]], dryRun: dryRun)[0].1
        }
        current = nil
        after = env.volumeCapacity()
        screen = .done
    }

    // MARK: - Drawing

    private func draw() {
        let (w, h) = Term.size()
        guard w >= 60, h >= 17 else {
            Term.frame(["", " " + Style.bold("Unload") + " needs a bigger window.",
                        " At least 60×17, now \(w)×\(h).", "", Style.fg(Style.gray, " Resize the terminal, or press q to quit.")])
            return
        }
        var lines = header(w)
        switch screen {
        case .scanning: lines += scanning(w)
        case .list: lines += list(w, h - lines.count)
        case .help: lines += help(w)
        case .review: lines += review(w, h - lines.count)
        case .cleaning, .done: lines += cleaning(w, h - lines.count)
        case .empty: lines += emptyScreen(w)
        }
        Term.frame(Array(lines.prefix(h)))
    }

    private func header(_ w: Int) -> [String] {
        let tagline = dryRun
            ? Style.bold(Style.fg(Style.yellow, "DRY RUN")) + Style.fg(Style.gray, "  ·  nothing will be changed")
            : Style.fg(Style.gray, "Every gigabyte explained. Nothing deleted without your yes.")
        let c = after ?? before
        return Draw.box("Unload", right: Style.fg(Style.faint, "by Maquette · v\(Unload.version)"),
                        [Draw.diskLine(c, width: w - 4), tagline], width: w, border: Style.accent)
    }

    private static let spinner = Array("⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏")

    private func scanning(_ w: Int) -> [String] {
        let s = Self.spinner[spin % Self.spinner.count]
        return ["",
                "  " + Style.fg(Style.accent, String(s)) + "  " + Style.bold("Scanning your Mac") + Style.fg(Style.gray, "  ·  "
                    + Text.truncate(scanStep, w - 30)),
                "     " + Style.fg(Style.faint, "\(scanSteps) checks done · read-only, nothing is changed · ctrl-c to stop")]
    }

    // The table: pointer, mark, size, bar, item, note.
    private func columns(_ w: Int) -> (bar: Int, title: Int, note: Int) {
        let bar = w >= 90 ? 12 : 0
        let note = w >= 80 ? 18 : 13
        let fixed = 2 + 2 + 8 + 2 + (bar > 0 ? bar + 2 : 0) + 2 + note + 1
        return (bar, min(60, max(10, w - fixed)), note)
    }

    private func list(_ w: Int, _ avail: Int) -> [String] {
        let col = columns(w)
        let detailHeight = 6, footerHeight = 2
        let listHeight = max(3, avail - 1 - detailHeight - footerHeight)

        // Keep the cursor visible.
        let cursorRow = rows.firstIndex { if case .item(let i) = $0 { return i == cursor }; return false } ?? 0
        if cursorRow < top + 1 { top = max(0, cursorRow - 1) }
        if cursorRow >= top + listHeight { top = cursorRow - listHeight + 1 }

        let hiddenBelow = rows.count - top - listHeight
        let position = Style.fg(Style.faint, (top > 0 ? "▲ " : "  ") + "\(cursor + 1)/\(findings.count)")
            + Style.fg(hiddenBelow > 0 ? Style.accent : Style.faint, hiddenBelow > 0 ? " ▼" : "  ")
        var head = "    " + Text.padLeft("SIZE", 8) + "  " + (col.bar > 0 ? Text.pad("", col.bar) + "  " : "")
            + Text.pad("ITEM", col.title) + "  " + Text.padLeft("NOTE", col.note)
        head = Style.fg(Style.faint, head)
        var out = [Text.pad(head, w - Text.width(position) - 1) + position]

        let maxBytes = Double(findings.map(\.bytes).max() ?? 1)
        for row in rows.dropFirst(top).prefix(listHeight) {
            switch row {
            case .section(let risk): out.append(sectionLine(risk, w))
            case .item(let i): out.append(itemLine(i, col: col, maxBytes: maxBytes, w: w))
            }
        }
        while out.count < 1 + listHeight { out.append("") }

        out += details(w)
        let chosen = selected.reduce(Int64(0)) { $0 + findings[$1].bytes }
        var status = Style.fg(Style.green, "●") + " " + Style.bold("\(selected.count) selected · \(ByteFormat.string(chosen))")
        if let c = before, !selected.isEmpty {
            status += Style.fg(Style.gray, "   free space after ≈ \(ByteFormat.string(c.available + freedNow()))")
        }
        out.append(" " + (flash.map { Style.fg(Style.yellow, $0) } ?? status))
        out.append(" " + Draw.hints([("↑↓", "move"), ("space", "select"), ("a", "all recommended"), ("enter", "review"),
                                    ("n", "none"), ("?", "help"), ("q", "quit")], width: w - 2))
        return out
    }

    /// Space freed right away (not counting what goes to the Trash).
    private func freedNow() -> Int64 {
        selected.reduce(Int64(0)) { sum, i in findings[i].removal == .trash ? sum : sum + findings[i].bytes }
    }

    private func sectionLine(_ risk: Risk, _ w: Int) -> String {
        let total = findings.filter { $0.risk == risk }.reduce(Int64(0)) { $0 + $1.bytes }
        let (name, note) = risk == .safe
            ? ("RECOMMENDED", "safe to remove · rebuildable, nothing personal")
            : ("REVIEW", "probably unused · your call")
        let left = " " + Style.bold(Style.fg(Style.accent, name)) + Style.fg(Style.gray, "  " + Text.truncate(note, w - 30))
        return Text.pad(left, w - 10) + Style.bold(Text.padLeft(ByteFormat.string(total), 9))
    }

    private func itemLine(_ i: Int, col: (bar: Int, title: Int, note: Int), maxBytes: Double, w: Int) -> String {
        let f = findings[i]
        let isCursor = i == cursor, isSelected = selected.contains(i), blocked = blockers[i] != nil
        let pointer = isCursor ? Style.fg(Style.accent, "❯ ") : "  "
        let mark = blocked ? Style.fg(Style.yellow, "⊘ ") : isSelected ? Style.fg(Style.green, "● ") : Style.fg(Style.faint, "○ ")
        var size = Text.padLeft(ByteFormat.string(f.bytes), 8)
        size = isSelected ? Style.bold(size) : size
        let bar = col.bar > 0 ? Draw.bar(Double(f.bytes) / maxBytes, width: col.bar) + "  " : ""
        var title = Text.pad(Text.truncate(f.title, col.title), col.title)
        if blocked { title = Style.fg(Style.gray, title) } else if isSelected { title = Style.bold(title) }
        let note: String
        if let why = blockers[i] {
            note = Style.fg(Style.yellow, Text.truncate(f.needsAdmin ? "needs admin" : why.replacingOccurrences(of: " first", with: ""), col.note))
        } else if f.removal == .trash {
            note = Style.fg(Style.faint, "→ Trash")
        } else if f.risk == .safe {
            note = Style.fg(Style.green, "recommended")
        } else {
            note = ""
        }
        let line = pointer + mark + size + "  " + bar + title + "  " + Text.padLeft(note, col.note) + " "
        return isCursor ? Style.bg(Style.rowBackground, Text.pad(line, w)) : line
    }

    private func details(_ w: Int) -> [String] {
        let f = findings[cursor]
        let inner = w - 4
        var lines = Text.wrap(f.detail, inner).prefix(2).map { $0 }
        while lines.count < 2 { lines.append("") }
        if let path = f.paths.first {
            let more = f.paths.count > 1 ? "  (+\(f.paths.count - 1) more)" : ""
            lines.append(Style.fg(Style.gray, "Where   ") + Text.truncate(Text.shortPath(path, home: home) + more, inner - 8))
        } else {
            lines.append(Style.fg(Style.gray, "Where   ") + "managed by Xcode")
        }
        if let why = blockers[cursor] {
            lines.append(Style.fg(Style.gray, "Status  ") + Style.fg(Style.yellow, "can't select: " + why))
        } else {
            lines.append(Style.fg(Style.gray, "Action  ") + Cleaner.describe(f.removal))
        }
        let label = f.risk == .safe ? Style.fg(Style.green, "recommended") : Style.fg(Style.yellow, "review")
        return Draw.box(f.title, right: label, lines, width: w)
    }

    private func review(_ w: Int, _ avail: Int) -> [String] {
        let chosen = selected.sorted().map { findings[$0] }
        let total = chosen.reduce(Int64(0)) { $0 + $1.bytes }
        let groups: [(String, (Finding) -> Bool)] = [
            ("Delete · rebuildable, comes back when needed", { if case .delete = $0.removal { return true }; return false }),
            ("Empty", { $0.removal == .deleteContents }),
            ("Move to the Trash · you can put it back", { $0.removal == .trash }),
            ("Remove with the vendor's own tool", { if case .command = $0.removal { return true }; return false }),
        ]
        var body: [String] = []
        for (heading, belongs) in groups {
            let items = chosen.filter(belongs)
            if items.isEmpty { continue }
            if !body.isEmpty { body.append("") }
            body.append(Style.bold(heading))
            for f in items {
                body.append("  " + Text.padLeft(ByteFormat.string(f.bytes), 8) + "  " + Text.truncate(f.title, w - 18))
            }
        }
        let room = max(3, avail - 2 - 6)
        if body.count > room {
            let hidden = body.count - room + 1
            body = Array(body.prefix(room - 1)) + [Style.fg(Style.faint, "  … and \(hidden) more line\(hidden == 1 ? "" : "s")")]
        }
        var out = Draw.box("Review", right: Style.bold("\(chosen.count) item\(chosen.count == 1 ? "" : "s") · \(ByteFormat.string(total))"),
                           body, width: w, border: Style.accent)
        if let c = before {
            let trash = chosen.filter { $0.removal == .trash }.reduce(Int64(0)) { $0 + $1.bytes }
            var line = Style.fg(Style.gray, "Free space  ") + ByteFormat.string(c.available) + Style.fg(Style.gray, "  →  ")
                + Style.bold(Style.fg(Style.green, "≈ " + ByteFormat.string(c.available + freedNow())))
            if trash > 0 { line += Style.fg(Style.gray, "   (+\(ByteFormat.string(trash)) once you empty the Trash)") }
            out.append(" " + line)
        }
        out.append("")
        if dryRun {
            out.append(" " + Style.bold(Style.fg(Style.yellow, "DRY RUN")) + "  Press enter to check these items. Nothing will be changed.")
        } else {
            let cursorMark = Style.fg(Style.accent, "▏")
            out.append(" Type " + Style.bold("yes") + " to remove these items  " + Style.fg(Style.accent, "❯ ")
                       + Style.bold(typed) + cursorMark)
        }
        out.append(" " + (flash.map { Style.fg(Style.yellow, $0) } ?? ""))
        out.append(" " + Draw.hints([("enter", dryRun ? "check" : "confirm"), ("esc", "back"), ("ctrl-c", "quit")], width: w - 2))
        return out
    }

    private func cleaning(_ w: Int, _ avail: Int) -> [String] {
        var body: [String] = []
        let titleWidth = max(10, w - 4 - 2 - 9 - 2 - 30)
        for i in order {
            let f = findings[i]
            let icon: String, note: String
            switch outcomes[i] {
            case nil where current == i:
                icon = Style.fg(Style.accent, String(Self.spinner[spin % Self.spinner.count]))
                note = Style.fg(Style.accent, dryRun ? "checking…" : "removing…")
            case nil: icon = Style.fg(Style.faint, "·"); note = Style.fg(Style.faint, "waiting")
            case .deleted(let b)?, .ranCommand(let b)?: icon = Style.fg(Style.green, "✓"); note = Style.fg(Style.green, "freed \(ByteFormat.string(b))")
            case .trashed(let b)?: icon = Style.fg(Style.green, "✓"); note = Style.fg(Style.green, "\(ByteFormat.string(b)) → Trash")
            case .wouldRemove(let how)?: icon = Style.fg(Style.gray, "·"); note = Style.fg(Style.gray, "would " + how)
            case .skipped(let why)?: icon = Style.fg(Style.yellow, "↷"); note = Style.fg(Style.yellow, "skipped: " + why)
            case .failed(let why)?: icon = Style.fg(Style.red, "✗"); note = Style.fg(Style.red, "failed: " + why)
            }
            let plainNote = Text.truncate(note, 200)
            let left = icon + " " + Text.padLeft(ByteFormat.string(f.bytes), 8) + "  " + Text.pad(Text.truncate(f.title, titleWidth), titleWidth) + "  "
            let noteRoom = w - 4 - Text.width(left)
            body.append(left + (Text.width(plainNote) > noteRoom ? Style.fg(Style.gray, Text.truncate(stripped(note), noteRoom)) : note))
        }
        let room = max(3, avail - 2 - 5)
        if body.count > room {
            let focus = order.firstIndex { $0 == current } ?? order.count - 1
            let start = min(max(0, focus - room / 2), body.count - room)
            body = Array(body[start..<(start + room)])
        }
        let title = screen == .done ? (dryRun ? "Dry run finished" : "Done") : (dryRun ? "Checking" : "Cleaning")
        var out = Draw.box(title, body, width: w, border: screen == .done ? Style.green : Style.accent)
        if screen == .done {
            let all = order.compactMap { outcomes[$0] }
            let freed = all.reduce(Int64(0)) { $0 + $1.freedNow }
            let trashed = all.reduce(Int64(0)) { $0 + $1.inTrash }
            let skipped = all.filter { if case .skipped = $0 { return true }; return false }.count
            if dryRun {
                out.append(" " + Style.bold("Nothing was changed.") + Style.fg(Style.gray, " Run without --dry-run to remove them."))
            } else {
                var line = " " + Style.bold(Style.fg(Style.green, "Freed \(ByteFormat.string(freed)) now"))
                if trashed > 0 { line += Style.fg(Style.gray, " · \(ByteFormat.string(trashed)) in the Trash (empty it to free that too)") }
                if skipped > 0 { line += Style.fg(Style.yellow, " · \(skipped) skipped") }
                out.append(line)
                if let b = before, let a = after {
                    out.append(" " + Style.fg(Style.gray, "Free space  ") + ByteFormat.string(b.available)
                               + Style.fg(Style.gray, "  →  ") + Style.bold(ByteFormat.string(a.available)))
                }
            }
            out.append("")
            out.append(" " + Draw.hints([("any key", "exit")], width: w - 2))
            out.append("")
            out.append(" " + Style.fg(Style.faint, "Unload is free, made by Maquette · maquette.ro"))
        }
        return out
    }

    private func stripped(_ s: String) -> String {
        var out = "", state = 0
        for u in s.unicodeScalars {
            switch state {
            case 1: state = u == "[" ? 2 : 0
            case 2: if (0x40...0x7E).contains(u.value) { state = 0 }
            default: if u == "\u{1B}" { state = 1 } else { out.unicodeScalars.append(u) }
            }
        }
        return out
    }

    private func help(_ w: Int) -> [String] {
        let k = { (key: String, text: String) in Style.bold(Style.fg(Style.accent, Text.pad(key, 12))) + text }
        let body = [
            k("↑ ↓  j k", "move"), k("pgup pgdn", "move faster"), k("g  G", "first / last"),
            k("space  x", "select or unselect the highlighted item"),
            k("a", "select every recommended item"), k("n", "select none"),
            k("enter", "review your selection (nothing is removed yet)"), k("q  esc", "quit without changing anything"),
            "",
            Style.fg(Style.green, "●") + " selected   " + Style.fg(Style.faint, "○") + " not selected   "
                + Style.fg(Style.yellow, "⊘") + " can't be selected now (app is open, or needs admin)",
            Style.fg(Style.green, "recommended") + "  rebuildable: caches and build folders, comes back when needed",
            Style.fg(Style.faint, "→ Trash") + "      moved to the Trash, so you can put it back",
        ]
        return Draw.box("Help", body.map { Text.truncate(stripped($0), w - 4) == stripped($0) ? $0 : Text.truncate(stripped($0), w - 4) },
                        width: w) + ["", " " + Draw.hints([("any key", "back")], width: w - 2)]
    }

    private func emptyScreen(_ w: Int) -> [String] {
        ["", "  " + Style.fg(Style.green, "✓") + "  " + Style.bold("Nothing big enough to remove."),
         "     " + Style.fg(Style.gray, "Your disk is in good shape."), "", " " + Draw.hints([("any key", "exit")], width: w - 2)]
    }
}
