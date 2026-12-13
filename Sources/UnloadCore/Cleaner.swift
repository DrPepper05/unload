import Foundation

/// What happened to one item.
public enum CleanOutcome: Sendable, Equatable {
    /// Deleted: the space is free now.
    case deleted(Int64)
    /// Moved to the Trash: the space is freed when the Trash is emptied.
    case trashed(Int64)
    /// Removed by the vendor's tool (e.g. Xcode for simulators).
    case ranCommand(Int64)
    /// Left alone, with the reason.
    case skipped(String)
    /// Tried and failed, with the reason.
    case failed(String)
    /// Dry run: what would have happened.
    case wouldRemove(String)

    public var freedNow: Int64 {
        switch self {
        case .deleted(let b), .ranCommand(let b): return b
        default: return 0
        }
    }

    public var inTrash: Int64 {
        if case .trashed(let b) = self { return b }
        return 0
    }
}

/// Removes only the items the user chose, after checking each one again right before acting.
/// When in doubt, it skips: a skipped item is cheap, a wrong deletion is not.
public struct Cleaner: Sendable {
    let env: any SystemEnvironment

    public init(env: any SystemEnvironment) { self.env = env }

    /// Fast check for the picker: can this item be chosen right now? (No re-measuring.)
    public func blocker(for f: Finding, running: Set<String>) -> String? {
        if f.needsAdmin { return "needs your admin password (not supported yet)" }
        let open = f.quitFirst.filter { running.contains($0) }
        if !open.isEmpty { return "quit \(open.joined(separator: ", ")) first" }
        return nil
    }

    /// Full check right before removal. Returns why the item must be skipped, or nil if it's safe to go.
    public func problem(with f: Finding, running: Set<String>) -> String? {
        if let b = blocker(for: f, running: running) { return b }
        if case .command = f.removal { return nil }
        for path in f.paths {
            if let p = pathProblem(path) { return p }
        }
        let existing = f.paths.map { URL(fileURLWithPath: $0) }.filter { DiskUsage.exists($0) }
        if existing.isEmpty { return "already gone" }
        let now = existing.reduce(Int64(0)) { $0 + DiskUsage.size(of: $1) }
        let tolerance = max(f.bytes / 10, 10_000_000)
        if abs(now - f.bytes) > tolerance {
            return "changed since the scan (\(ByteFormat.string(f.bytes)) → \(ByteFormat.string(now))); scan again"
        }
        return nil
    }

    /// Unload only ever touches things inside your home folder, /Applications or /Users/Shared,
    /// never those folders themselves or the main personal folders, and never through a link.
    func pathProblem(_ path: String) -> String? {
        let p = URL(fileURLWithPath: path).standardizedFileURL.path
        let home = env.home.standardizedFileURL.path
        let applications = env.resolve("/Applications").standardizedFileURL.path
        let shared = env.resolve("/Users/Shared").standardizedFileURL.path
        guard [home, applications, shared].contains(where: { p.hasPrefix($0 + "/") }) else {
            return "outside the folders Unload may touch"
        }
        let protected = ["", "/Library", "/Desktop", "/Documents", "/Downloads", "/Pictures", "/Movies", "/Music",
                         "/Library/Application Support", "/Library/Caches", "/Library/Containers"].map { home + $0 }
        if protected.contains(p) { return "a main folder that must never be removed" }
        var st = stat()
        if lstat(p, &st) == 0 && (st.st_mode & S_IFMT) == S_IFLNK { return "is a link; not following it" }
        return nil
    }

    public func clean(_ findings: [Finding], dryRun: Bool = false) -> [(Finding, CleanOutcome)] {
        let running = env.runningProcessNames()
        return findings.map { f in
            if let reason = problem(with: f, running: running) { return (f, .skipped(reason)) }
            if dryRun { return (f, .wouldRemove(Self.describe(f.removal))) }
            return (f, perform(f))
        }
    }

    func perform(_ f: Finding) -> CleanOutcome {
        let urls = f.paths.map { URL(fileURLWithPath: $0) }.filter { DiskUsage.exists($0) }
        let bytes = urls.reduce(Int64(0)) { $0 + DiskUsage.size(of: $1) }
        let fm = FileManager.default
        do {
            switch f.removal {
            case .command(let argv):
                guard env.run(argv) != nil else { return .failed("`\(argv.joined(separator: " "))` did not succeed") }
                return .ranCommand(f.bytes)
            case .delete:
                for url in urls { try fm.removeItem(at: url) }
                return .deleted(bytes)
            case .deleteContents:
                for url in urls {
                    for child in DiskUsage.children(of: url) { try fm.removeItem(at: child) }
                }
                return .deleted(bytes)
            case .trash:
                for url in urls { try env.moveToTrash(url) }
                return .trashed(bytes)
            }
        } catch {
            return .failed("\(error.localizedDescription) (part of it may already be removed)")
        }
    }

    public static func describe(_ r: Removal) -> String {
        switch r {
        case .delete: return "delete (rebuildable)"
        case .deleteContents: return "empty it"
        case .trash: return "move to the Trash"
        case .command(let argv): return "run `\(argv.joined(separator: " "))`"
        }
    }
}
