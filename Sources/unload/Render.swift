import Foundation
import UnloadCore

/// Styled, width-aware tables for `unload scan` and `unload doctor` in a terminal.
/// (When output goes to a file or pipe, main.swift uses the plain TextReport instead.)
enum Render {
    static func width() -> Int { min(Term.size().cols, 120) }

    static func scan(_ r: ScanResult, capacity: (total: Int64, available: Int64)?, home: String) -> String {
        let w = width()
        var out = Draw.box("Unload scan", right: Style.fg(Style.gray, "\(r.findings.count) items"),
                           [Draw.diskLine(capacity, width: w - 4)], width: w, border: Style.accent)
        if r.findings.isEmpty {
            out.append(" " + Style.fg(Style.green, "✓") + " Nothing big enough to remove. Your disk is in good shape.")
            return out.joined(separator: "\n") + "\n"
        }
        let bar = w >= 90 ? 12 : 0
        let note = w >= 80 ? 18 : 13
        let titleWidth = min(60, max(10, w - (2 + 4 + 2 + 8 + 2 + (bar > 0 ? bar + 2 : 0) + 2 + note + 1)))
        let maxBytes = Double(r.findings.map(\.bytes).max() ?? 1)

        for risk in Risk.allCases {
            let items = r.findings.filter { $0.risk == risk }
            if items.isEmpty { continue }
            let total = items.reduce(Int64(0)) { $0 + $1.bytes }
            let (name, desc) = risk == .safe ? ("RECOMMENDED", "safe to remove · rebuildable") : ("REVIEW", "probably unused · your call")
            out.append("")
            out.append(Text.pad(" " + Style.bold(Style.fg(Style.accent, name)) + Style.fg(Style.gray, "  " + desc), w - 10)
                       + Style.bold(Text.padLeft(ByteFormat.string(total), 9)))
            out.append(Style.fg(Style.faint, "  " + Text.padLeft("#", 4) + "  " + Text.padLeft("SIZE", 8) + "  "
                                + (bar > 0 ? Text.pad("", bar) + "  " : "") + Text.pad("ITEM", titleWidth) + "  " + Text.padLeft("NOTE", note)))
            for f in items {
                let noteText: String
                if f.needsAdmin { noteText = Style.fg(Style.yellow, "needs admin") }
                else if !f.blockedBy.isEmpty { noteText = Style.fg(Style.yellow, Text.truncate("quit " + f.blockedBy.joined(separator: ", "), note)) }
                else if f.removal == .trash { noteText = Style.fg(Style.faint, "→ Trash") }
                else if f.risk == .safe { noteText = Style.fg(Style.green, "recommended") }
                else { noteText = "" }
                out.append("  " + Style.fg(Style.gray, Text.padLeft(String(f.number), 4)) + "  "
                           + Text.padLeft(ByteFormat.string(f.bytes), 8) + "  "
                           + (bar > 0 ? Draw.bar(Double(f.bytes) / maxBytes, width: bar) + "  " : "")
                           + Text.pad(Text.truncate(f.title, titleWidth), titleWidth) + "  " + Text.padLeft(noteText, note))
            }
        }
        out.append("")
        out += Draw.box(nil, [
            Style.bold("Could free ") + Style.bold(Style.fg(Style.green, ByteFormat.string(r.safeBytes))) + " safe"
                + Style.fg(Style.gray, "  +  ") + Style.bold(ByteFormat.string(r.reviewBytes)) + " to review",
            Style.fg(Style.gray, "Nothing was deleted. Pick items with ") + Style.bold("unload")
                + Style.fg(Style.gray, ", or remove by number: ") + Style.bold("unload clean 1 3 5"),
        ], width: w)
        return out.joined(separator: "\n") + "\n"
    }

    static func doctor(_ r: DoctorReport, home: String) -> String {
        let w = width()
        let capacity = r.totalBytes.flatMap { t in r.availableBytes.map { (total: t, available: $0) } }
        let badge: String
        switch r.level {
        case .ok: badge = Style.bold(Style.fg(Style.green, "● HEALTHY"))
        case .low: badge = Style.bold(Style.fg(Style.yellow, "● LOW ON SPACE"))
        case .critical: badge = Style.bold(Style.fg(Style.red, "● CRITICAL"))
        }
        let advice: String
        switch r.level {
        case .ok: advice = "Plenty of room. macOS runs best with at least 20 GB free."
        case .low: advice = "Getting tight: below 20 GB free, your Mac starts to slow down."
        case .critical: advice = "macOS needs free space for memory and updates. Free some space soon."
        }
        var out = Draw.box("Unload doctor", right: badge,
                           [Draw.diskLine(capacity, width: w - 4), Style.fg(Style.gray, Text.truncate(advice, w - 4))],
                           width: w, border: Style.accent)

        if !r.hidden.isEmpty {
            out.append("")
            out.append(" " + Style.bold("Hidden in \"System Data\"") + Style.fg(Style.gray, "  ·  what Finder doesn't show you"))
            for h in r.hidden {
                let size = h.bytes.map { ByteFormat.string($0) } ?? "varies"
                out.append("  " + Text.padLeft(size, 8) + "  " + Style.bold(Text.truncate(h.title, 36)))
                out.append("            " + Style.fg(Style.gray, Text.truncate(h.explanation, w - 13)))
            }
        }

        if !r.biggestFolders.isEmpty {
            out.append("")
            out.append(" " + Style.bold("Biggest folders in your home"))
            let maxBytes = Double(r.biggestFolders.first?.bytes ?? 1)
            let bar = w >= 80 ? 24 : 12
            for f in r.biggestFolders {
                out.append("  " + Text.padLeft(ByteFormat.string(f.bytes), 8) + "  " + Draw.bar(Double(f.bytes) / maxBytes, width: bar)
                           + "  " + Text.truncate(Text.shortPath(f.path, home: home), w - bar - 16))
            }
        }

        out.append("")
        let n = r.scan.findings.count
        out += Draw.box(nil, [
            "Found \(n) item\(n == 1 ? "" : "s"): " + Style.bold(Style.fg(Style.green, ByteFormat.string(r.scan.safeBytes)))
                + " safe to remove" + Style.fg(Style.gray, "  +  ") + Style.bold(ByteFormat.string(r.scan.reviewBytes)) + " to review",
            Style.fg(Style.gray, "Run ") + Style.bold("unload") + Style.fg(Style.gray, " to pick what to remove. Nothing is deleted without your yes."),
        ], width: w)
        return out.joined(separator: "\n") + "\n"
    }

    /// The lines left in the terminal after the full-screen app closes, so the result stays in scrollback.
    static func summary(_ outcomes: [(Finding, CleanOutcome)], before: (total: Int64, available: Int64)?, dryRun: Bool) -> String {
        guard !outcomes.isEmpty else { return "Nothing was selected. Nothing was changed.\n" }
        var out: [String] = []
        for (f, o) in outcomes {
            let line: String
            switch o {
            case .deleted(let b), .ranCommand(let b): line = Style.fg(Style.green, "✓ ") + "\(f.title): freed \(ByteFormat.string(b))"
            case .trashed(let b): line = Style.fg(Style.green, "✓ ") + "\(f.title): \(ByteFormat.string(b)) moved to the Trash"
            case .wouldRemove(let how): line = Style.fg(Style.gray, "· ") + "\(f.title): would \(how)"
            case .skipped(let why): line = Style.fg(Style.yellow, "↷ ") + "\(f.title): skipped, \(why)"
            case .failed(let why): line = Style.fg(Style.red, "✗ ") + "\(f.title): failed, \(why)"
            }
            out.append(line)
        }
        if dryRun {
            out.append(Style.bold("Dry run: nothing was changed."))
        } else {
            let freed = outcomes.reduce(Int64(0)) { $0 + $1.1.freedNow }
            let trashed = outcomes.reduce(Int64(0)) { $0 + $1.1.inTrash }
            out.append(Style.bold(Style.fg(Style.green, "Freed \(ByteFormat.string(freed)) now."))
                       + (trashed > 0 ? " \(ByteFormat.string(trashed)) is in the Trash: empty it to free that too." : ""))
        }
        return out.joined(separator: "\n") + "\n"
    }
}
