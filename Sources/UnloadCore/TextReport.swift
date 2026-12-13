import Foundation

/// Plain-text output for the terminal. The app will draw the same data with SwiftUI.
public enum TextReport {
    public static func scan(_ result: ScanResult, home: String) -> String {
        var lines: [String] = []
        if result.findings.isEmpty {
            return "Nothing big enough to remove was found. Your disk is in good shape.\n"
        }
        for risk in Risk.allCases {
            let items = result.findings.filter { $0.risk == risk }
            guard !items.isEmpty else { continue }
            let total = items.reduce(Int64(0)) { $0 + $1.bytes }
            let heading = risk == .safe
                ? "SAFE TO REMOVE: rebuildable, nothing personal"
                : "REVIEW: probably unused, your call"
            lines.append("")
            lines.append("\(heading)  (\(ByteFormat.string(total)))")
            for f in items { lines += finding(f, home: home) }
        }
        lines.append("")
        lines.append("Could free: \(ByteFormat.string(result.safeBytes)) safe + \(ByteFormat.string(result.reviewBytes)) to review.")
        lines.append("Nothing was deleted. To remove items: unload clean <numbers>, or just run `unload` to pick them.")
        return lines.joined(separator: "\n") + "\n"
    }

    static func finding(_ f: Finding, home: String) -> [String] {
        let num = String(f.number).leftPad(4)
        let size = ByteFormat.string(f.bytes).leftPad(9)
        var out = ["\(num)  \(size)  \(f.title)"]
        let indent = String(repeating: " ", count: 17)
        out.append(indent + f.detail)
        if let first = f.paths.first {
            let more = f.paths.count > 1 ? "  (+\(f.paths.count - 1) more)" : ""
            out.append(indent + shorten(first, home: home) + more)
        }
        if !f.blockedBy.isEmpty { out.append(indent + "⚠ Quit \(f.blockedBy.joined(separator: ", ")) first.") }
        if f.needsAdmin { out.append(indent + "🔒 Needs your admin password.") }
        return out
    }

    public static func doctor(_ r: DoctorReport, home: String) -> String {
        var lines: [String] = ["Unload doctor", ""]
        if let total = r.totalBytes, let free = r.availableBytes {
            let pct = Int((Double(free) / Double(total) * 100).rounded())
            let verdict: String
            switch r.level {
            case .ok: verdict = "OK"
            case .low: verdict = "LOW: your Mac will start to slow down"
            case .critical: verdict = "CRITICAL: macOS needs free space to run well"
            }
            lines.append("Disk: \(ByteFormat.string(free)) free of \(ByteFormat.string(total)) (\(pct)%)  →  \(verdict)")
        }
        if !r.hidden.isEmpty {
            lines.append("")
            lines.append("Hidden in \"System Data\":")
            for h in r.hidden {
                let size = h.bytes.map { ByteFormat.string($0) } ?? "size varies"
                lines.append("  • \(h.title): \(size). \(h.explanation)")
            }
        }
        if !r.biggestFolders.isEmpty {
            lines.append("")
            lines.append("Biggest folders in your home:")
            for f in r.biggestFolders {
                lines.append("  " + ByteFormat.string(f.bytes).leftPad(9) + "  " + shorten(f.path, home: home))
            }
        }
        lines.append("")
        let n = r.scan.findings.count
        lines.append("A scan found \(n) item\(n == 1 ? "" : "s"): \(ByteFormat.string(r.scan.safeBytes)) safe to remove, "
                     + "\(ByteFormat.string(r.scan.reviewBytes)) to review.")
        lines.append("Run `unload scan` to see the numbered list.")
        return lines.joined(separator: "\n") + "\n"
    }

    static func shorten(_ path: String, home: String) -> String {
        path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

extension String {
    func leftPad(_ width: Int) -> String {
        count >= width ? self : String(repeating: " ", count: width - count) + self
    }
}
