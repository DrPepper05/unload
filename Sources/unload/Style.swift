import Darwin
import Foundation
import UnloadCore

/// Colors (256-color palette, works in Terminal.app, iTerm2, Ghostty, VS Code…).
/// Turned off when output isn't a terminal or NO_COLOR is set.
enum Style {
    static let enabled: Bool = isatty(STDOUT_FILENO) == 1 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil

    static let accent = 209   // warm orange
    static let green = 114
    static let yellow = 221
    static let red = 203
    static let blue = 110
    static let gray = 248
    static let faint = 241
    static let rowBackground = 236

    static func fg(_ color: Int, _ s: String) -> String { enabled ? "\u{1B}[38;5;\(color)m\(s)\u{1B}[39m" : s }
    static func bg(_ color: Int, _ s: String) -> String { enabled ? "\u{1B}[48;5;\(color)m\(s)\u{1B}[49m" : s }
    static func bold(_ s: String) -> String { enabled ? "\u{1B}[1m\(s)\u{1B}[22m" : s }
    static func dim(_ s: String) -> String { enabled ? "\u{1B}[2m\(s)\u{1B}[22m" : s }
}

/// Text measured by what's visible on screen: color codes take no space.
enum Text {
    static func width(_ s: String) -> Int {
        var n = 0, state = 0   // 0 text, 1 after ESC, 2 inside CSI
        for u in s.unicodeScalars {
            switch state {
            case 1: state = u == "[" ? 2 : 0
            case 2: if (0x40...0x7E).contains(u.value) { state = 0 }
            default:
                if u == "\u{1B}" { state = 1 } else if u.properties.generalCategory != .nonspacingMark { n += 1 }
            }
        }
        return n
    }

    /// Shortens plain text (no color codes) to `w` characters, with "…".
    static func truncate(_ s: String, _ w: Int) -> String {
        guard w > 0 else { return "" }
        return s.count <= w ? s : String(s.prefix(max(0, w - 1))) + "…"
    }

    static func pad(_ s: String, _ w: Int) -> String {
        s + String(repeating: " ", count: max(0, w - width(s)))
    }

    static func padLeft(_ s: String, _ w: Int) -> String {
        String(repeating: " ", count: max(0, w - width(s))) + s
    }

    static func wrap(_ s: String, _ w: Int) -> [String] {
        var lines: [String] = [], line = ""
        for word in s.split(separator: " ") {
            if !line.isEmpty && line.count + 1 + word.count > w { lines.append(line); line = "" }
            line += (line.isEmpty ? "" : " ") + word
        }
        if !line.isEmpty { lines.append(line) }
        return lines.map { truncate($0, w) }
    }

    static func shortPath(_ path: String, home: String) -> String {
        path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

enum Draw {
    /// A rounded box. Lines are padded (or must already fit) to the inner width.
    static func box(_ title: String?, right: String? = nil, _ lines: [String], width: Int, border: Int = Style.faint) -> [String] {
        let inner = width - 4
        var top = Style.fg(border, "╭─")
        var used = 2
        if let title {
            let t = " " + Style.bold(Text.truncate(title, max(1, inner - 12))) + " "
            top += t
            used += Text.width(t)
        }
        let r = right.map { " " + $0 + " " } ?? ""
        let fill = max(0, width - used - Text.width(r) - 2)
        top += Style.fg(border, String(repeating: "─", count: fill)) + r + Style.fg(border, "─╮")
        var out = [top]
        for line in lines {
            out.append(Style.fg(border, "│ ") + Text.pad(line, inner) + Style.fg(border, " │"))
        }
        out.append(Style.fg(border, "╰" + String(repeating: "─", count: max(0, width - 2)) + "╯"))
        return out
    }

    /// A full-width gauge: █ for the used part, ░ for the rest.
    static func gauge(_ fraction: Double, width: Int, color: Int) -> String {
        let filled = min(width, max(0, Int((fraction * Double(width)).rounded())))
        return Style.fg(color, String(repeating: "█", count: filled))
            + Style.fg(Style.faint, String(repeating: "░", count: width - filled))
    }

    /// A proportional bar with 1/8 precision, padded to `width`.
    static func bar(_ fraction: Double, width: Int, color: Int = Style.blue) -> String {
        let eighths = max(fraction > 0 ? 1 : 0, Int((fraction * Double(width) * 8).rounded()))
        let partial = ["", "▏", "▎", "▍", "▌", "▋", "▊", "▉"]
        let s = String(repeating: "█", count: min(width, eighths / 8)) + (eighths / 8 < width ? partial[eighths % 8] : "")
        return Style.fg(color, s) + String(repeating: " ", count: max(0, width - Text.width(s)))
    }

    /// Key hints like "↑↓ move  space select", dropping hints from the end until they fit.
    static func hints(_ pairs: [(String, String)], width: Int) -> String {
        var shown = pairs
        func render(_ p: [(String, String)]) -> String {
            p.map { Style.bold(Style.fg(Style.accent, $0.0)) + " " + Style.fg(Style.gray, $0.1) }.joined(separator: "   ")
        }
        while shown.count > 1 && Text.width(render(shown)) > width { shown.removeLast() }
        return render(shown)
    }

    static func diskColor(total: Int64, available: Int64) -> Int {
        switch Doctor.level((total, available)) {
        case .ok: return Style.green
        case .low: return Style.yellow
        case .critical: return Style.red
        }
    }

    /// "Disk ███████░░░  157 GB used · 88.1 GB free of 245 GB", fitted to `width`.
    static func diskLine(_ c: (total: Int64, available: Int64)?, width: Int) -> String {
        guard let c, c.total > 0 else { return Style.fg(Style.gray, "Disk size unknown") }
        let used = c.total - c.available
        let long = "\(ByteFormat.string(used)) used · \(ByteFormat.string(c.available)) free of \(ByteFormat.string(c.total))"
        let short = "\(ByteFormat.string(c.available)) free"
        let info = width >= Text.width(long) + 20 ? long : short
        let gaugeWidth = min(40, max(6, width - Text.width(info) - 8))
        return Style.fg(Style.gray, "Disk ") + gauge(Double(used) / Double(c.total), width: gaugeWidth,
                                                     color: diskColor(total: c.total, available: c.available))
            + "  " + info
    }
}
